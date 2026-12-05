#!/usr/bin/env bash
# scripts/look-back-counts.sh (#1145) with a fake `gh` that answers from JSON
# fixtures, its --jq filter run through jq, so the script's own filters are
# tested. Each case says which INFO lines are printed, that a zero is not, and
# that a read that fails says "not read", never a zero. The fake logs every
# call, so the case for read-only checks that no call writes.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/look-back-counts.sh"
command -v jq >/dev/null || { echo "  FAIL  jq is needed to run the fake gh's filters"; exit 1; }
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

work="$(mktemp -d)" || { echo "look-back-counts-cases: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Fake gh: each read answers $FX/<kind>.json, or fails when $FX/fail-<kind>
# exists. Every call is appended to $FX/calls, one line each.
fx="$FX"; jqf=""; args=("$@")
for ((i=0; i<${#args[@]}; i++)); do [ "${args[$i]}" = --jq ] && jqf="${args[$((i+1))]}"; done
printf '%s\n' "$(tr '\n' ' ' <<<"$*")" >>"$fx/calls"
case "$1 $2" in
  "repo view") kind=repo ;;
  "issue list") kind=lookback ;;
  "pr list") kind=merged ;;
  "api --paginate")
    case "$3" in
      *issues*) kind=issues ;;
      *releases*) kind=releases ;;
      *) echo "fake gh: unexpected: $*" >&2; exit 1 ;;
    esac ;;
  "api repos/"*)
    # The runs, a page at a time: runs-<page>.json, else runs.json for page 1.
    [[ "$2" == *actions/runs*page=* ]] || { echo "fake gh: unexpected: $*" >&2; exit 1; }
    page="${2#*&page=}"; page="${page%%&*}"; kind=runs
    if [ -f "$fx/runs-$page.json" ]; then kind="runs-$page"; elif [ "$page" != 1 ]; then kind=none; fi ;;
  *) echo "fake gh: unexpected: $*" >&2; exit 1 ;;
esac
[ ! -f "$fx/fail-$kind" ] || { echo "HTTP 502: Bad Gateway" >&2; exit 1; }
f="$fx/$kind.json"; [ -f "$f" ] || f="$fx/empty-${kind%%-*}.json"; [ "$kind" != none ] || f="$fx/empty-runs.json"
if [ -n "$jqf" ]; then jq -r "$jqf" "$f"; else cat "$f"; fi
EOF
chmod +x "$work/bin/gh"

ago() { jq -nr --argjson s "$1" 'now - $s | floor | todate'; }
day=86400
# fixture <name>: a folder with an empty answer for every read.
fixture() {
  local d="$work/$1"; mkdir -p "$d"
  echo '{"nameWithOwner":"o/r"}' >"$d/empty-repo.json"
  echo '[]' >"$d/empty-lookback.json"; echo '[]' >"$d/empty-merged.json"; echo '[]' >"$d/empty-releases.json"
  echo '{"workflow_runs":[]}' >"$d/empty-runs.json"; echo '[]' >"$d/empty-issues.json"
  : >"$d/calls"; printf '%s' "$d"
}
pr() { # <number> <title> <changed lines> <[owner/repo:]branch> <merged seconds ago> <files...>
  local n="$1" t="$2" c="$3" b="$4" m="$5" from="o/r"; shift 5
  [[ "$b" != *:* ]] || { from="${b%%:*}"; b="${b#*:}"; }
  local files; files="$(printf '%s\n' "$@" | jq -R '{path: .}' | jq -sc .)"
  jq -nc --argjson n "$n" --arg t "$t" --argjson c "$c" --arg b "$b" --arg m "$(ago "$m")" --arg o "$(ago $((m + day)))" --argjson f "$files" --arg from "$from" \
    '{number: $n, title: $t, additions: $c, deletions: 0, changedFiles: ($f | length), headRefName: $b, headRepositoryOwner: {login: ($from | split("/")[0])},
      headRepository: {name: ($from | split("/")[1])}, mergedAt: $m, createdAt: $o, files: $f}'
}
run_it() { FX="$1" PATH="$work/bin:$PATH" "$script" 2>&1; }
# expect <case> <output> <line>...: each line is in the output, whole; a line
# starting with "!" is in no line of it.
expect() {
  local name="$1" out="$2" miss="" l; shift 2
  for l in "$@"; do
    case "$l" in
      '!'*) grep -qF -- "${l#!}" <<<"$out" && miss="$miss
        has: ${l#!}" ;;
      *) grep -qxF -- "$l" <<<"$out" || miss="$miss
        no line: $l" ;;
    esac
  done
  if [ -z "$miss" ]; then ok "$name"; else bad "$name:$miss"; sed 's/^/        /' <<<"$out"; fi
}

# ── every line, from a look back ten days ago ──────────────────────────────
d="$(fixture full)"
lb="$(ago $((10 * day)))"
jq -n --arg at "$lb" --arg old "$(ago $((40 * day)))" '[
  {number: 40, title: "Look back \($at[0:10])", createdAt: $at, body: "(4) src/app.py has grown; split it"},
  {number: 30, title: "Look back older", createdAt: $old, body: ""},
  {number: 41, title: "fix: the Look back link", createdAt: $at, body: ""}]' >"$d/lookback.json"
{
  pr 1 "feat: totals" 120 feat/totals 3600 src/app.py tests/test_app.py
  pr 2 "feat(ui): chart" 40 feat/chart 7200 src/app.py src/chart.py
  pr 3 "fix: rounding" 10 fix/round 7200 src/app.py tests/test_round.py
  pr 4 "fix(api): a header" 6 fix/header 7200 src/api.py docs/api.md
  pr 5 "refactor: split" 300 refactor/split 7200 src/app.py src/util.py
  pr 6 "Revert \"feat(ui): chart\"" 40 revert-2 7200 src/chart.py
  pr 7 "chore(deps): bump x" 2 dependabot/x 7200 uv.lock
  pr 8 "feat: before the look back" 999 feat/old $((20 * day)) src/old.py
  pr 9 "docs: from a fork" 4 someone/r:main 7200 README.md
} | jq -s . >"$d/merged.json"
jq -n --arg a "$(ago $day)" --arg old "$(ago $((20 * day)))" '[
  {tag_name: "v1.2.1", published_at: $a, draft: false},
  {tag_name: "v1.3.0", published_at: $a, draft: false},
  {tag_name: "v1.3.1", published_at: $a, draft: true},
  {tag_name: "v1.1.1", published_at: $old, draft: false}]' >"$d/releases.json"
# Run again: fix/round here; main in this repository, which the pull request
# #9 from a fork's main is not.
echo '{"workflow_runs":[{"run_attempt":2,"head_branch":"fix/round","head_repository":{"full_name":"o/r"}},{"run_attempt":1,"head_branch":"feat/totals","head_repository":{"full_name":"o/r"}},
  {"run_attempt":3,"head_branch":"other/branch","head_repository":{"full_name":"o/r"}},{"run_attempt":2,"head_branch":"main","head_repository":{"full_name":"o/r"}}]}' >"$d/runs.json"
jq -n --arg a40 "$(ago $((40 * day + 60)))" --arg a3 "$(ago $((3 * day)))" '[
  {number: 50, user: {type: "User"}, author_association: "NONE", comments: 0, created_at: $a40},
  {number: 51, user: {type: "User"}, author_association: "CONTRIBUTOR", comments: 0, created_at: $a3},
  {number: 52, user: {type: "User"}, author_association: "OWNER", comments: 0, created_at: $a40},
  {number: 53, user: {type: "Bot"}, author_association: "NONE", comments: 0, created_at: $a40},
  {number: 54, user: {type: "User"}, author_association: "NONE", comments: 2, created_at: $a40},
  {number: 55, user: {type: "User"}, author_association: "NONE", comments: 0, created_at: $a40, pull_request: {url: "x"}}]' >"$d/issues.json"
out="$(run_it "$d")"
expect "a look back ten days ago: every line, counted since it" "$out" \
  "since: the last look back, #40, opened ${lb:0:10}" \
  "INFO merges by type: feat 2, fix 2, refactor 1, other 3" \
  "INFO reverts: 1 (#6)" \
  "INFO median changed lines of a merged pull request: 25, over 8" \
  "INFO fix: merges that touched no test file: 1 (#4)" \
  "INFO most-changed source files, by merged pull requests: src/app.py (4; also in the last look back: /improve-codebase-architecture), src/chart.py (2), src/api.py (1), src/util.py (1)" \
  "INFO checks run again: on 1 of 8 merged pull requests (13%)" \
  "INFO fix releases: 1 (v1.2.1)" \
  "INFO open issues opened by others with no reply: 2, the oldest opened 40 days ago" \
  "!src/old.py" "!uv.lock" "!docs/api.md" "!tests/test_" "!#8"
grep -q -- '--search merged:>=' "$d/calls" && ok "  the merged read asks for merges since the look back" || bad "  the merged read: $(grep 'pr list' "$d/calls")"
# Read-only: every call is a view, a list or a GET.
writes="$(grep -E -- '(^| )(-X|--method|-f|-F|--field|--raw-field|--input)( |$)|(^| )(create|edit|close|delete|comment|merge)( |$)' "$d/calls")"
[ -z "$writes" ] && ok "read-only: $(grep -c . "$d/calls") gh calls, each a view, a list or a GET" || bad "a call that writes: $writes"

# ── zeros are not printed ───────────────────────────────────────────────────
d="$(fixture quiet)"
lb="$(ago $((3 * day)))"
jq -n --arg at "$lb" '[{number: 40, title: "Look back \($at[0:10])", createdAt: $at, body: ""}]' >"$d/lookback.json"
pr 1 "docs: a typo" 0 docs/typo 3600 README.md | jq -s . >"$d/merged.json"
out="$(run_it "$d")"
expect "one merge of a markdown file: only the type line; no zero line" "$out" \
  "since: the last look back, #40, opened ${lb:0:10}" "INFO merges by type: other 1" \
  "!reverts" "!median" "!most-changed" "!run again" "!fix releases" "!no reply" "!fix: merges"
[ "$(grep -c '^INFO' <<<"$out")" = 1 ] && ok "  one INFO line in all" || bad "  INFO lines: $(grep -c '^INFO' <<<"$out")"
d="$(fixture nothing)"
jq -n --arg at "$(ago $day)" '[{number: 40, title: "Look back", createdAt: $at, body: ""}]' >"$d/lookback.json"
out="$(run_it "$d")"
[ "$(grep -c '^INFO' <<<"$out")" = 0 ] && ok "nothing since the look back: no INFO line at all" || bad "nothing since: $out"

# ── no look back yet ────────────────────────────────────────────────────────
d="$(fixture first)"
pr 1 "feat: one" 5 feat/one $((90 * day)) src/a.py | jq -s . >"$d/merged.json"
out="$(run_it "$d")"
expect "no look back yet: every merge read counts" "$out" \
  "since: no look back yet; every merge read counts" "INFO merges by type: feat 1"
grep 'pr list' "$d/calls" | grep -q -- '--search' && bad "  no look back: the merged read was cut by a search" || ok "  no look back: the merged read is not cut by a date"
d="$(fixture crowded)"
jq -n '[range(100) | {number: (100 + .), title: "fix: look back follow-up", createdAt: "2026-11-01T00:00:00Z", body: ""}]' >"$d/lookback.json"
out="$(run_it "$d")"
expect "a hundred other titles name it, none starts with it: not read, not none" "$out" \
  "since: not read (100 issue titles name \"Look back\", and none starts with it); nothing counted" "!INFO"

# ── a read that fails says so, never a zero ─────────────────────────────────
for kind in merged runs releases issues; do cp -R "$work/full" "$work/fail-$kind"; : >"$work/fail-$kind/calls"; touch "$work/fail-$kind/fail-$kind"; done
out="$(run_it "$work/fail-merged")"
expect "the merged read failing: one not read line for what it feeds; the rest unchanged" "$out" \
  "INFO merged pull requests: not read (HTTP 502: Bad Gateway); merges by type, reverts, changed lines, checks run again, most-changed files and fix: merges without a test not counted" \
  "INFO fix releases: 1 (v1.2.1)" "INFO open issues opened by others with no reply: 2, the oldest opened 40 days ago" "!merges by type: " "!median"
out="$(run_it "$work/fail-runs")"
expect "the runs read failing: not read, the rest unchanged" "$out" \
  "INFO checks run again: not read (HTTP 502: Bad Gateway)" "INFO merges by type: feat 2, fix 2, refactor 1, other 3"
out="$(run_it "$work/fail-releases")"
expect "the releases read failing: not read" "$out" "INFO fix releases: not read (HTTP 502: Bad Gateway)" "INFO reverts: 1 (#6)"
out="$(run_it "$work/fail-issues")"
expect "the issues read failing: not read" "$out" "INFO open issues opened by others with no reply: not read (HTTP 502: Bad Gateway)"
d="$(fixture fail-lookback)"; touch "$d/fail-lookback"
out="$(run_it "$d")"; rc=$?
expect "the look back read failing: nothing counted, no INFO" "$out" "since: not read (HTTP 502: Bad Gateway); nothing counted" "!INFO"
[ "$rc" = 0 ] && ok "  exit 0" || bad "  exit $rc"
d="$(fixture fail-repo)"; touch "$d/fail-repo"
out="$(run_it "$d")"; rc=$?
expect "the repository not read: said, exit 1" "$out" "repository: not read (HTTP 502: Bad Gateway); the counts read GitHub only"
[ "$rc" = 1 ] && ok "  exit 1" || bad "  exit $rc"

# ── a read cut at 300, and runs past GitHub's 1000 ─────────────────────────
d="$(fixture cut)"
for i in $(seq 1 300); do pr "$i" "feat: change $i" 3 "feat/c$i" 3600 src/a.py; done | jq -s . >"$d/merged.json"
for p in $(seq 1 10); do
  jq -n --argjson p "$p" '{workflow_runs: [range(100) | {run_attempt: (if $p == 1 and . == 0 then 2 else 1 end), head_branch: "feat/c1", head_repository: {full_name: "o/r"}}]}' >"$d/runs-$p.json"
done
echo '{"workflow_runs":[{"run_attempt":2,"head_branch":"feat/c2","head_repository":{"full_name":"o/r"}}]}' >"$d/runs-11.json"
out="$(run_it "$d")"
expect "300 merges read: each line says the read was cut; ten full pages of runs: the 11th not read, said" "$out" \
  "INFO merges by type: feat 300 (the newest 300 merged read, no older)" \
  "INFO checks run again: on 1 of 300 merged pull requests (under 1%) (the newest 300 merged read, no older); 1000 runs or more, the newest 1000 read"
[ "$(grep -c 'actions/runs' "$d/calls")" = 10 ] && ok "  ten pages of runs read, no more" || bad "  pages of runs read: $(grep -c 'actions/runs' "$d/calls")"
d="$(fixture runs-short)"
pr 1 "feat: one" 5 feat/one 3600 src/a.py | jq -s . >"$d/merged.json"
echo '{"workflow_runs":[{"run_attempt":1,"head_branch":"feat/one","head_repository":{"full_name":"o/r"}}]}' >"$d/runs.json"
run_it "$d" >/dev/null
[ "$(grep -c 'actions/runs' "$d/calls")" = 1 ] && ok "a page of runs under 100: no second page read" || bad "pages of runs read: $(grep -c 'actions/runs' "$d/calls")"

# ── a pull request of more than 100 files (review of #1476) ───────────────
# gh lists the first 100 files only: a fix: with no test among them is not
# judged, and the files line says how many it counted by their first 100.
d="$(fixture big)"
{
  pr 1 "fix: a wide rename" 900 fix/wide 3600 src/a.py src/b.py | jq '.changedFiles = 250'
  pr 2 "fix: narrow" 3 fix/narrow 3600 src/a.py
  pr 3 "fix: wide with a test seen" 900 fix/seen 3600 src/a.py tests/test_a.py | jq '.changedFiles = 180'
} | jq -s . >"$d/merged.json"
out="$(run_it "$d")"
expect "a fix: of 250 files, no test in the first 100: not judged; one with a test seen: judged" "$out" \
  "INFO fix: merges that touched no test file: 1 (#2); #1 not judged: more than 100 files, the first 100 read" \
  "INFO most-changed source files, by merged pull requests: src/a.py (3), src/b.py (1); 2 pull requests of more than 100 files counted by their first 100"
d="$(fixture big-only)"
pr 1 "fix: a wide rename" 900 fix/wide 3600 src/a.py | jq '.changedFiles = 250' | jq -s . >"$d/merged.json"
out="$(run_it "$d")"
expect "only a fix: not judged: the line says so, no count of none" "$out" \
  "INFO fix: merges that touched no test file: #1 not judged: more than 100 files, the first 100 read" \
  "INFO most-changed source files, by merged pull requests: src/a.py (1); 1 pull request of more than 100 files counted by their first 100"

# ── more than 100 releases (review of #1476) ──────────────────────────────
d="$(fixture releases)"
jq -n '[range(150) | {tag_name: "v1.\(.).1", published_at: "2026-01-01T00:00:00Z", draft: false}]' >"$d/releases.json"
out="$(run_it "$d")"
expect "150 fix releases: all counted, every page read" "$out" "INFO fix releases: 150 (v1.0.1, v1.1.1, v1.2.1, v1.3.1, v1.4.1, and 145 more)"
grep -q 'api --paginate repos/o/r/releases' "$d/calls" && ok "  the releases are read with --paginate, not a limit" || bad "  the releases read: $(grep releases "$d/calls")"

# ── a path the last look back names only as part of a longer one ──────────
d="$(fixture whole-path)"
lb="$(ago $((10 * day)))"
jq -n --arg at "$lb" '[{number: 40, title: "Look back", createdAt: $at, body: "src/app.pyi and lib/src/app.py grew; src/app.py.bak too; see src/b.py."}]' >"$d/lookback.json"
{ pr 1 "feat: a" 5 feat/a 3600 src/app.py src/b.py; } | jq -s . >"$d/merged.json"
out="$(run_it "$d")"
expect "a path named only inside a longer one is not marked; one named whole, before a full stop, is" "$out" \
  "INFO most-changed source files, by merged pull requests: src/app.py (1), src/b.py (1; also in the last look back: /improve-codebase-architecture)"

echo "-- $pass passed, $fail failed"
[ "$fail" -eq 0 ]
