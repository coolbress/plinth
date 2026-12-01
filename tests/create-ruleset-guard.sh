#!/usr/bin/env bash
# The guards of `scripts/create-ruleset.sh` (#1107). No network: `gh` is mocked.
#
# One property: the main ruleset is created only when it cannot lock the
# repository. Each stop creates nothing (no POST) and says why; only a
# repository where every required name has reported, ci.yml's pull_request
# runs are not filtered and CodeQL is set up gets it, read back after.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "create-ruleset-guard: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

# The fixture: environment switches pick each case's state. POSTs are logged.
cat > "$work/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -u
d="$MOCK_DIR"
jqmaybe() { case "$*" in *" --jq "*) jq -r "${@: -1}" ;; *) cat ;; esac; }
case "$*" in
  *"rulesets"*"-X POST"*) echo "POST" >> "$d/posts"; cp "${@: -3:1}" "$d/created.json" 2>/dev/null
                          printf '{"id":9}' | jqmaybe "$@" ;;
  *"/rulesets/9"*)        jq '. + {id: 9, _links: {}}' "$d/created.json" | jqmaybe "$@" ;;
  *"/rulesets/"[0-9]*)    all="$*"; id="${all##*/rulesets/}"; id="${id%% *}"
                          [ -f "$d/ruleset-$id.json" ] || { echo "HTTP 404" >&2; exit 1; }
                          jqmaybe "$@" < "$d/ruleset-$id.json" ;;
  *"/rulesets?"*)         [ -z "${LIST_FAIL:-}" ] || exit 1; cat "$d/rulesets.json" | jqmaybe "$@" ;;
  *"/contents/.github/workflows/ci.yml"*)
                          [ -f "$d/ci.yml" ] || { echo "HTTP 404" >&2; exit 1; }
                          # The blob: main's is fixed; a pull request head's is HEAD_BLOB, else the same file.
                          case "$*" in *"ref=main"*) b=1111111111111111111111111111111111111111 ;;
                                       *) b="${HEAD_BLOB:-1111111111111111111111111111111111111111}" ;; esac
                          jq -n --arg c "$(base64 < "$d/ci.yml")" --arg b "$b" '{content: $c, sha: $b}' | jqmaybe "$@" ;;
  *"/code-scanning/default-setup"*) printf '{"state":"%s"}' "${SETUP:-configured}" | jqmaybe "$@" ;;
  *"/commits?sha="*"path=.github/workflows/ci.yml"*)
                          printf '[{"commit":{"committer":{"date":"%s"}}}]' "${CI_CHANGED:-2026-11-01T00:00:00Z}" | jqmaybe "$@" ;;
  *"/commits?sha="*)      printf '[{"sha":"s1"}]' | jqmaybe "$@" ;;
  *"/pulls?state=closed"*) jqmaybe "$@" < "$d/pulls.json" ;;
  *"/commits/s1/check-runs"*) jqmaybe "$@" < "$d/runs-main.json" ;;
  *"/commits/s2/check-runs"*) jqmaybe "$@" < "$d/runs.json" ;;
  *"/commits/s3/check-runs"*) jqmaybe "$@" < "$d/runs.json" ;;
  *"repos/o/r "*|*"repos/o/r")
                          printf '{"private":%s,"default_branch":"main","allow_squash_merge":%s}' "${PRIVATE:-false}" "${SQUASH:-true}" | jqmaybe "$@" ;;
  *) echo "mock gh: unexpected: $*" >&2; exit 1 ;;
esac
MOCK
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH" MOCK_DIR="$work/d"

pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$work/out"; }

all_names="$(python3 "$root/scripts/floor-check.py" --print-ruleset --ruleset "$root/ruleset.json" --archetype cli \
  | jq -c '[.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context]')"
# The rendered template's trigger block, comments included (plinth-template's ci.yml).
good_ci='name: CI
on:
  push:
    branches: [main]
  # No branches filter on pull requests.
  pull_request:
    types: [opened, synchronize, reopened, edited]
  # A review re-runs CI without a push.
  pull_request_review:
    types: [submitted, dismissed]

jobs:
  ci:
    uses: coolbress/plinth/.github/workflows/python-ci.yml@0000000000000000000000000000000000000000'
reset() { # a repository ready for the wall: no ruleset, every name reported, CodeQL set up
  rm -rf "$work/d"; mkdir -p "$work/d"; : > "$work/d/posts"
  printf '[]' > "$work/d/rulesets.json"
  printf '%s\n' "$good_ci" > "$work/d/ci.yml"
  # Every name on the head of a pull request merged into main (s2); main's own commit (s1) has none.
  jq -n --argjson n "$all_names" '{check_runs: [$n[] | {name: ., app: {id: 15368}}]}' > "$work/d/runs.json"
  printf '{"check_runs":[]}' > "$work/d/runs-main.json"
  printf '[{"merged_at":"2026-11-30T00:00:00Z","head":{"sha":"s2"}}]' > "$work/d/pulls.json"
}
run() { "$root/scripts/create-ruleset.sh" "$@" >"$work/out" 2>&1; }
stops() { # <description> <said> [env assignments...]: exit 1, no POST, the reason printed
  local desc="$1" said="$2"; shift 2
  env "$@" "$root/scripts/create-ruleset.sh" --archetype cli o/r >"$work/out" 2>&1; local rc=$?
  if [ "$rc" = 1 ] && [ ! -s "$work/d/posts" ] && grep -qF "$said" "$work/out" && grep -qF "nothing created" "$work/out"; then ok "$desc"
  else bad "$desc (exit $rc, posts $(wc -l < "$work/d/posts" | tr -d ' '))"; fi
}

reset; jq '.check_runs |= map(select(.name != "ci / deps"))' "$work/d/runs.json" > "$work/d/r" && mv "$work/d/r" "$work/d/runs.json"
stops "a required name that has not reported stops it, naming the name" "since ci.yml last changed (2026-11-01T00:00:00Z): ci / deps"
# Only a pull request merged into main counts: an open or unmerged one may carry a ci.yml main does not have.
reset; printf '[{"merged_at":null,"head":{"sha":"s3"}}]' > "$work/d/pulls.json"
stops "names seen only on a pull request not merged do not count" "no pull request has merged into main since ci.yml last changed"
# Only GitHub Actions' runs count: the ruleset pins its app (15368).
reset; jq '.check_runs |= map(.app.id = 99)' "$work/d/runs.json" > "$work/d/r" && mv "$work/d/r" "$work/d/runs.json"
stops "names reported by another app do not count" "have not reported from GitHub Actions"

reset; printf '%s\n' "${good_ci/types: \[opened, synchronize, reopened, edited\]/paths: ['src/**']}" > "$work/d/ci.yml"
stops "ci.yml filtering its pull_request runs by paths stops it" "ci.yml filters its pull_request runs (paths:)"
reset; printf '%s\n' "${good_ci/types: \[opened, synchronize, reopened, edited\]/branches: [main]}" > "$work/d/ci.yml"
stops "ci.yml filtering its pull_request runs by branches stops it" "ci.yml filters its pull_request runs (branches:)"
reset; rm "$work/d/ci.yml"
stops "ci.yml that cannot be read stops it" "ci.yml on main could not be read"
reset; printf 'name: CI\non:\n  push:\n    branches: [main]\n  workflow_dispatch:\njobs:\n  ci:\n    uses: x\n' > "$work/d/ci.yml"
stops "ci.yml with no pull_request trigger stops it" "ci.yml has no pull_request trigger"
reset; printf 'name: CI\non:\n    pull_request:\n        paths: [src]\njobs:\n  ci:\n    uses: x\n' > "$work/d/ci.yml"
stops "ci.yml at four-space indentation is a form not read: it stops" "in a form this script does not read for certain"
reset; printf 'name: CI\non:\n  push:\n  pull_request: {branches: [release]}\njobs:\n  ci:\n    uses: x\n' > "$work/d/ci.yml"
stops "a flow mapping on pull_request is a form not read: it stops" "in a form this script does not read for certain"
reset; printf '%s\n' "${good_ci/types: \[opened, synchronize, reopened, edited\]/types: [opened, labeled]}" > "$work/d/ci.yml"
stops "pull_request types without synchronize stop it" "ci.yml filters its pull_request runs (types without synchronize)"

reset; printf '[{"id":1,"target":"branch"}]' > "$work/d/rulesets.json"; printf '{"rules":[{"type":"deletion"},{"type":"pull_request"}]}' > "$work/d/ruleset-1.json"
stops "a branch ruleset that already carries pull_request stops it: never a second wall" "ruleset 1 already carries"
reset; printf '[{"id":3,"target":"branch"}]' > "$work/d/rulesets.json"; printf '{"rules":[{"type":"merge_queue"}]}' > "$work/d/ruleset-3.json"
stops "a merge queue with no merge_group trigger in ci.yml stops it" "has no merge_group trigger"
reset; stops "a private repository stops it" "a private repository" PRIVATE=true
# Review round 2 (#1372): each a path that could create a ruleset that locks the repository.
reset; stops "squash merging off (the ruleset allows only squash) stops it" "allows none of the merge methods the ruleset allows (squash)" SQUASH=false
reset; printf '%s\n' "${good_ci/  ci:/  canary:}" > "$work/d/ci.yml"
stops "a caller job not named ci stops it, whatever older runs reported" "ci.yml has no caller job named ci"
reset; stops "names seen only before ci.yml last changed do not count" "no pull request has merged into main since ci.yml last changed (2026-12-01T00:00:00Z)" CI_CHANGED=2026-12-01T00:00:00Z
# Review round 3 (#1372): what ran on pull requests is the evidence, not the default branch.
reset; cp "$work/d/runs.json" "$work/d/runs-main.json"; printf '{"check_runs":[]}' > "$work/d/runs.json"
stops "names reported on the default branch alone do not count: pull requests may never run them" "have not reported from GitHub Actions on a pull request merged into main"
reset; printf '%s\n' "${good_ci/  ci:/  ci:
    if: github.event_name == 'push'}" > "$work/d/ci.yml"
stops "an if: on the ci caller job stops it" "ci.yml's ci job carries an if: condition"
# Review round 4 (#1372): evidence bound to the workflow file main holds now.
reset; stops "a merged pull request that ran an older ci.yml does not count" "no pull request merged into main ran the ci.yml it holds now" \
  HEAD_BLOB=2222222222222222222222222222222222222222
reset; printf '%s\n' "${good_ci/  ci:/  ci:
    name: canary}" > "$work/d/ci.yml"
stops "a name: on the ci caller job stops it: it renames every check" "ci.yml's ci job carries a name:"
reset; printf '%s\n' "${good_ci/types: \[opened, synchronize, reopened, edited\]/types: [closed] # no synchronize event}" > "$work/d/ci.yml"
stops "synchronize named in a comment, not in the types list, stops it" "ci.yml filters its pull_request runs (types without synchronize)"
reset; stops "CodeQL not set up stops it" "CodeQL's default setup is not-configured" SETUP=not-configured
reset; stops "rulesets that cannot be listed stop it" "its rulesets could not be listed" LIST_FAIL=1

reset; printf '[{"id":3,"target":"branch"}]' > "$work/d/rulesets.json"; printf '{"rules":[{"type":"merge_queue"}]}' > "$work/d/ruleset-3.json"
printf '%s\n  merge_group:\n' "$(sed -n '1,10p' <<<"$good_ci")" > "$work/d/ci.yml"; sed -n '11,$p' <<<"$good_ci" >> "$work/d/ci.yml"
run --dry-run --archetype cli o/r; rc=$?
if [ "$rc" = 0 ] && grep -qF "would create 'main protection'" "$work/out" && [ ! -s "$work/d/posts" ]; then ok "a merge queue with a merge_group trigger passes (dry run: nothing written)"
else bad "merge queue with merge_group"; fi

reset; run --dry-run --archetype cli o/r; rc=$?
if [ "$rc" = 0 ] && grep -qF "would create 'main protection'" "$work/out" && [ ! -s "$work/d/posts" ] \
   && grep -qF "these become required on main (GitHub Actions): ci / pr-title, " "$work/out" \
   && grep -qF "evidence: they reported on the heads of pull requests merged into main that ran today's ci.yml (s2; ci.yml blob 1111111)" "$work/out"; then
  ok "every name reported: --dry-run says which checks become required and on what evidence, and writes nothing"
else bad "dry run"; fi
reset; run --archetype cli o/r; rc=$?
if [ "$rc" = 0 ] && [ "$(wc -l < "$work/d/posts" | tr -d ' ')" = 1 ] && grep -qF "created ruleset 9" "$work/out" \
   && [ "$(tail -1 "$work/out")" = "   undo, if a required check never reports on the next pull request (a login that administers the repository): gh api -X DELETE repos/o/r/rulesets/9" ] \
   && [ "$(jq -c '[.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context]' "$work/d/created.json")" = "$all_names" ]; then
  ok "every name reported: one POST of the archetype's ruleset, read back, and the undo command with its id as the last line"
else bad "create"; fi

if grep -qE '^# .*needs repository administration' "$root/scripts/create-ruleset.sh"; then ok "its header says it needs repository administration"
else : > "$work/out"; bad "header"; fi

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
