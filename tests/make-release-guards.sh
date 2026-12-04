#!/usr/bin/env bash
# The guards of `scripts/make-release.sh`. No network: the script runs in a
# throwaway clone of this repository's release files with a bare `origin`,
# and `gh` is mocked; the verdict is what changed and what `gh` was asked.
#
# One property: no release goes out without its *why*, the template tag it
# was tested with, and a green `e2e` run on the very commit being tagged or on
# a commit with its tree (#855). Run 1 writes the why into the version's
# CHANGELOG.md section; run 2 publishes that section of the merged main and
# reads nothing else.
# Everything else (tag format, both manifests moving together, main only, no
# duplicate) is a wall around that property. One more input of run 1's why
# (#700): when the template pin moved and the move touches what a new
# project's agent reads, the eval suite's table or the reason it was not run.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "make-release-guards: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

cat > "$work/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -u
printf 'gh %s\n' "$*" >> "$GH_LOG"
case "$*" in
  "release view"*)   case "${VIEW_RC:-1}" in 0) ;; 1) echo "release not found" >&2 ;; *) echo "error connecting to api.github.com" >&2 ;; esac
                     exit "${VIEW_RC:-1}" ;;   # default: no release yet, as gh reports it
  # The Release text arrives on stdin (`--notes-file -`); keep it to compare.
  "release create"*) case " $* " in *" --notes-file - "*) cat > "$GH_LOG.body" ;; esac
                     exit 0 ;;
  # The template's diff between two tags, as the script's --jq prints it: the
  # file count, then one name per line.
  "api repos/"*"/compare/"*)
    [ "${COMPARE_RC:-0}" = 0 ] || { echo "error connecting to api.github.com" >&2; exit "$COMPARE_RC"; }
    printf '%s\n' "${COMPARE_OUT:-0}"
    exit 0 ;;
  # The e2e runs on one commit. GitHub filters on head_sha server-side; the
  # mock does the same, so a green run on another commit is simply not listed.
  "api -X GET repos/"*"/actions/workflows/e2e.yml/runs "*"head_sha="*)
    [ "${E2E_RC:-0}" = 0 ] || { echo "error connecting to api.github.com" >&2; exit "$E2E_RC"; }
    all="$*"; sha="${all#*head_sha=}"; sha="${sha%% *}"
    [ "$sha" = "${E2E_SHA:-}" ] && [ -n "${E2E_RUNS:-}" ] && printf '%s\n' "$E2E_RUNS"
    exit 0 ;;
  # The newest e2e runs on any commit, as the script's --jq prints them:
  # `<conclusion> <head_sha> <url>`, one a line.
  "api -X GET repos/"*"/actions/workflows/e2e.yml/runs "*)
    [ "${E2E_LIST_RC:-0}" = 0 ] || { echo "error connecting to api.github.com" >&2; exit "$E2E_LIST_RC"; }
    [ -z "${E2E_LIST:-}" ] || printf '%s\n' "$E2E_LIST"
    exit 0 ;;
  # The pull requests a commit belongs to, as the script's --jq prints them:
  # the release pull request's description (#1134).
  "api repos/"*"/commits/"*"/pulls "*)
    [ "${PULLS_RC:-0}" = 0 ] || { echo "error connecting to api.github.com" >&2; exit "$PULLS_RC"; }
    [ -z "${RELEASE_PR_BODY:-}" ] || printf '%s\n' "$RELEASE_PR_BODY"
    exit 0 ;;
  # A decisions-page marker's issue (#1221): MARKER_STATE, open by default;
  # MARKER_RC fails the read.
  "issue view"*)
    [ "${MARKER_RC:-0}" = 0 ] || { echo "error connecting to api.github.com" >&2; exit "$MARKER_RC"; }
    printf '%s\n' "${MARKER_STATE:-OPEN:}"
    exit 0 ;;
  # The comment a `train exception:` line names, as the script's --jq prints
  # its body: EXC_RC fails the read, EXC_BODY= is an empty body.
  "api repos/"*"/issues/comments/"*)
    [ "${EXC_RC:-0}" = 0 ] || { echo "HTTP 404: Not Found" >&2; exit "$EXC_RC"; }
    printf '%s\n' "${EXC_BODY-Decision (2026-11-27): one exception to the weekly train.}"
    exit 0 ;;
  # A commit's tree, read from a real repository: the mock answers with the
  # tree that commit has, not with one a case says it has.
  "api repos/"*"/git/commits/"*)
    all="$*"; sha="${all#*/git/commits/}"; sha="${sha%% *}"
    [ "$sha" != "${E2E_TREE_UNREADABLE:-}" ] || { echo "error connecting to api.github.com" >&2; exit 4; }
    git -C "$E2E_TREES" rev-parse "$sha^{tree}"
    exit ;;
esac
exit 0
MOCK
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH"

# A repository with exactly the files the release touches or reads, and a bare
# origin so that pushes and fetches are real.
repo="$work/repo"; origin="$work/origin.git"
mkdir -p "$repo/.claude-plugin" "$repo/scripts/lib"
cp "$root"/.claude-plugin/plugin.json "$root"/.claude-plugin/marketplace.json "$repo/.claude-plugin/"
cp "$root"/CHANGELOG.md "$repo/"
cp "$root"/scripts/make-release.sh "$root"/scripts/new-project.sh "$root"/scripts/changelog-fragments.py "$root"/scripts/stale-decision-markers.sh "$repo/scripts/"
# A decisions page with one marker, whatever the real page holds today (#1221).
mkdir -p "$repo/docs/reference"
printf -- '- A decision being built. 2026-11-25, #1 (decided; not built yet: #1)\n' > "$repo/docs/reference/decisions-in-force.md"
cp "$root"/scripts/lib/template-reads.sh "$repo/scripts/lib/"
cp "$root"/scripts/retired-entries.py "$root"/scripts/retired-items.py "$repo/scripts/"
# The retired-items list (#1450): no item, whatever the real list holds today.
printf '{"items": []}\n' > "$repo/scripts/retired-items.json"
mkdir -p "$repo/docs/reference"; cp "$root"/docs/reference/dependency-entries.md "$repo/docs/reference/"
# Nothing under Unreleased and two known fragments, whatever the real files
# hold today (#1136): one lists Fixed before Added, and a name later in the
# order holds the other Fixed entry, so the section's order is the script's.
python3 - "$repo/CHANGELOG.md" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
p.write_text(re.sub(r"(?ms)^## \[Unreleased\]\n.*?^(?=## \[)", "## [Unreleased]\n\n", p.read_text(), count=1))
PY
mkdir -p "$repo/changelog.d"
cp "$root"/changelog.d/.markdownlint.jsonc "$repo/changelog.d/"
printf '### Fixed\n\n- A second fix.\n\n### Added\n\n- A new thing.\n' > "$repo/changelog.d/aa-other.md"
printf '### Fixed\n\n- An entry waiting for the release.\n' > "$repo/changelog.d/zz-fixed.md"
# The pin the release before was tested with, whatever the real pin is today:
# a pull request that raises the pin would otherwise read as a moved pin here.
tested_ref="$(sed -nE 's/^tested with plinth-template (v[^ ]+)$/\1/p' "$repo/CHANGELOG.md" | head -1)"
[ -n "$tested_ref" ] || { echo "no 'tested with plinth-template <tag>' line in CHANGELOG.md" >&2; exit 1; }
sed -i.bak -E "s/^template_ref=\"[^\"]+\"$/template_ref=\"$tested_ref\"/" "$repo/scripts/new-project.sh"; rm "$repo/scripts/new-project.sh.bak"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
g() { git -C "$repo" "$@"; }
g init -q -b main; g add -A; g commit -q -m "fixture"
git clone -q --bare "$repo" "$origin"
g remote add origin "$origin"; g fetch -q origin; g branch -q -u origin/main

current="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$repo/.claude-plugin/plugin.json")"
next="${current%%.*}.$(( $(cut -d. -f2 <<<"$current") + 1 )).0"
base="$(sed -nE 's|^\[Unreleased\]: (.+)/compare/v[^.]+\.[^.]+\.[^.]+\.\.\.HEAD$|\1|p' "$repo/CHANGELOG.md")"
template="$(sed -nE 's/^template_repo="[^"]*\/([^"]+)"$/\1/p' "$repo/scripts/new-project.sh") $(sed -nE 's/^template_ref="([^"]+)"$/\1/p' "$repo/scripts/new-project.sh")"

pass=0; fail=0
check() { # <name> <expected ok|no> <actual exit code>
  if { [ "$2" = ok ] && [ "$3" = 0 ]; } || { [ "$2" = no ] && [ "$3" != 0 ]; }
  then pass=$((pass+1)); echo "  PASS  $1"
  else fail=$((fail+1)); echo "  FAIL  $1 (exit $3, expected $2)"; fi
}
is() { # <name> <condition...>
  local name="$1"; shift
  if "$@"; then pass=$((pass+1)); echo "  PASS  $name"
  else fail=$((fail+1)); echo "  FAIL  $name"; fi
}
not() { ! "$@"; }
version_in() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("version"))' "$repo/.claude-plugin/$1"; }
# The lines under a heading, to the next `## [` heading or the link references.
section_of() {
  awk -v h="## [$1]" 'index($0, h) == 1 { on = 1; next }
    on && (index($0, "## [") == 1 || index($0, "[Unreleased]: ") == 1) { exit }
    on' "$repo/CHANGELOG.md" | sed -e '/./,$!d'
}
says() { grep -qF -- "$1" "$work/out"; }
untouched() { [ -z "$(g status --porcelain --untracked-files=no)" ] && [ "$(g rev-parse --abbrev-ref HEAD)" = main ]; }

# Numbered, not $RANDOM: a reused name would hand one case another's Release text.
n=0
run_in() { local dir="$1"; shift; n=$((n+1)); export GH_LOG="$work/log.$n"; : > "$GH_LOG"; (cd "$dir" && "$dir/scripts/make-release.sh" "$@") >"$work/out" 2>&1; }
run() { run_in "$repo" "$@"; }

printf '\nA reason a person wrote.\n\ntested with %s\n\n' "$template" > "$work/why.md"
printf 'tested with %s\n' "$template" > "$work/only-tested.md"
printf -- '---\n\ntested with %s\n' "$template" > "$work/markup-only.md"
printf '## Why\n\ntested with %s\n' "$template" > "$work/heading-only.md"
printf 'A reason.\n' > "$work/no-tested.md"
printf 'A reason.\n\ntested with %s v0.0.0-not-the-pin\n' "${template%% *}" > "$work/wrong-tested.md"
printf 'A reason.\n\nnot tested with %s (failed)\n' "$template" > "$work/padded-tested.md"
printf 'A reason.\n\n## More\n\ntested with %s\n' "$template" > "$work/h2.md"
printf 'A reason.\n\n### Fixed\n\ntested with %s\n' "$template" > "$work/h3.md"
printf 'A reason.\n\n   ## More\n\ntested with %s\n' "$template" > "$work/h2-indented.md"
: > "$work/empty.md"
# What run 1 makes of why.md and the fixture's fragments, and what run 2 publishes.
expected="$(printf 'A reason a person wrote.\n\ntested with %s\n\n### Added\n\n- A new thing.\n\n### Fixed\n\n- A second fix.\n\n- An entry waiting for the release.' "$template")"

echo "-- tag format"
run "$next" "$work/why.md";        check "a tag without the v prefix is refused"       no $?
run "v${next%.*}" "$work/why.md";  check "a tag that is not vX.Y.Z is refused"         no $?
is "nothing changed" untouched

echo "-- the why-file, run 1's input"
run "v$next";                         check "run 1 without a why-file is refused"                   no $?
run "v$next" "$work/missing.md";      check "a missing why-file is refused"                         no $?
run "v$next" "$work/empty.md";        check "an empty why-file is refused"                          no $?
run "v$next" "$work/no-tested.md";    check "a why without the tested-template line is refused"     no $?
run "v$next" "$work/wrong-tested.md"; check "a tested-template line naming another tag is refused"  no $?
run "v$next" "$work/padded-tested.md"; check "the tested-template line must be the whole line"  no $?
run "v$next" "$work/only-tested.md";  check "the tested-template line alone is not a why"           no $?
run "v$next" "$work/markup-only.md";  check "a rule over the tested line is not a why either"       no $?
run "v$next" "$work/heading-only.md"; check "a heading over the tested line is not a why either"    no $?
# The why goes under the version heading as prose; a heading in it would cut the section.
run "v$next" "$work/h2.md";           check "a why with a '## ' line is refused"                    no $?
is "  and the refusal names the heading" says "heading"
run "v$next" "$work/h3.md";           check "a why with a '### ' line is refused"                   no $?
is "  and the refusal names the heading" says "heading"
run "v$next" "$work/h2-indented.md";  check "a heading indented by three spaces is a heading too"   no $?
is "nothing changed" untouched
is "gh release create was never called" not grep -q "release create" "$work"/log.*

echo "-- where it runs"
echo x >> "$repo/CHANGELOG.md"
run "v$next" "$work/why.md";       check "an uncommitted change to a tracked file is refused" no $?
g checkout -q -- CHANGELOG.md
g branch -q "release/v$next"
run "v$next" "$work/why.md";       check "a leftover release/v$next branch is refused"  no $?
is "the manifests were not rewritten first" [ "$(version_in plugin.json)" = "$current" ]
g branch -q -D "release/v$next"
# The same leftover on origin only (a fresh clone): caught before the files change, not at the push.
git -C "$origin" branch -q "release/v$next" main
run "v$next" "$work/why.md";       check "a release/v$next branch on origin only is refused"  no $?
is "the manifests were not rewritten first (origin-only leftover)" [ "$(version_in plugin.json)" = "$current" ]
is "still on main (origin-only leftover)" [ "$(g rev-parse --abbrev-ref HEAD)" = main ]
git -C "$origin" branch -q -D "release/v$next"
# Run 1 moves the [Unreleased] compare link; without one there is nothing to move.
is "CHANGELOG.md has an [Unreleased] compare link" [ -n "$base" ]
grep -v '^\[Unreleased\]: ' "$repo/CHANGELOG.md" > "$work/changelog"; cp "$work/changelog" "$repo/CHANGELOG.md"
g commit -q -am "docs: drop the compare link"; g push -q origin main
run "v$next" "$work/why.md";       check "a CHANGELOG.md without the [Unreleased] compare link is refused" no $?
is "  before the release branch"   not g rev-parse -q --verify "refs/heads/release/v$next"
is "  and on main, unchanged"      untouched
g reset -q --hard HEAD~1; g push -q -f origin main
g remote set-url origin "$work/nowhere.git"
run "v$next" "$work/why.md";       check "an origin that cannot be reached stops it (the fetch), nothing is read as 'no tag'" no $?
g remote set-url origin "$origin"
g switch -q -c other
run "v$next" "$work/why.md";       check "a branch other than main is refused"        no $?
g switch -q main; g branch -q -D other
g commit -q --allow-empty -m "ahead"; g push -q origin main; g reset -q --hard HEAD~1
run "v$next" "$work/why.md";       check "a main behind origin/main is refused"       no $?
g merge -q --ff-only origin/main
g commit -q --allow-empty -m "local only"
run "v$next" "$work/why.md";       check "a main ahead of origin/main is refused"     no $?
g reset -q --hard origin/main
is "nothing changed" untouched

echo "-- the eval suite, when the pinned template changed what the agent reads"
# The pin moves to a tag the release before was not tested with; the mock
# answers for the template's diff between the two.
prev_ref="${template##* }"; moved_ref="v0.0.0-moved"; before_move="$(g rev-parse HEAD)"
sed -i.bak -E "s/^template_ref=\"[^\"]+\"$/template_ref=\"$moved_ref\"/" "$repo/scripts/new-project.sh"; rm "$repo/scripts/new-project.sh.bak"
g commit -q -am "chore: move the template pin"; g push -q origin main
moved="${template% *} $moved_ref"
suite_link="https://github.com/o/r/issues/647#issuecomment-123"
printf 'A reason.\n\ntested with %s\n' "$moved" > "$work/moved.md"
printf 'A reason.\n\ntested with %s\n\neval suite: <%s>\n' "$moved" "$suite_link" > "$work/moved-link.md"
printf 'A reason.\n\ntested with %s\n\neval suite not run: only the README line changed in AGENTS.md.\n' "$moved" > "$work/moved-reason.md"
printf 'A reason.\n\ntested with %s\n\neval suite: %s\n' "$moved" "$suite_link" > "$work/moved-bare-link.md"
printf 'A reason.\n\ntested with %s\n\neval suite: <https://example.com/table>\n' "$moved" > "$work/moved-other-link.md"
printf 'A reason.\n\ntested with %s\n\neval suite not run:  \n' "$moved" > "$work/moved-no-reason.md"
printf 'A reason.\n\ntested with %s\n\neval suite: <%s>\neval suite not run: both.\n' "$moved" "$suite_link" > "$work/moved-two.md"
printf 'A reason.\n\ntested with %s\n\neval suite: on the release candidate\n' "$moved" > "$work/moved-candidate.md"
undo_bump() { g switch -q main; g branch -q -D "release/v$next"; }
export COMPARE_OUT=$'3\nREADME.md\ntemplate/AGENTS.md.jinja\ntemplate/.claude/output-styles/new-name.md.jinja\ntemplate/.claude/output-styles/beginner-or-non-engineer.md.jinja'
run "v$next" "$work/moved.md";     check "a moved pin that changes what the agent reads, without a suite line, is refused" no $?
is "  and the refusal names the files" says "template/AGENTS.md.jinja"
is "  and the old name of a renamed one" says "beginner-or-non-engineer.md.jinja"
is "  and the two lines it takes" bash -c 'grep -qF "eval suite: <https://" "$1" && grep -qF "eval suite not run: <why>" "$1"' _ "$work/out"
is "  and the run a release uses, the release run (#876)" grep -qF "scripts/eval-suite.sh --release" "$work/out"
is "  after asking the template's diff between the two tags" grep -qF "compare/$prev_ref...$moved_ref" "$GH_LOG"
is "  and nothing changed" untouched
run "v$next" "$work/moved-bare-link.md";  check "a bare link (markdownlint's MD034 in the section) is refused" no $?
run "v$next" "$work/moved-other-link.md"; check "a link that is not a GitHub comment is refused" no $?
run "v$next" "$work/moved-no-reason.md";  check "'eval suite not run:' with no reason is refused" no $?
run "v$next" "$work/moved-two.md";        check "two suite lines are refused" no $?
is "nothing changed" untouched
export COMPARE_RC=4
run "v$next" "$work/moved.md";     check "a template diff that cannot be read is refused, not read as 'no change'" no $?
is "  and nothing changed" untouched
run "v$next" "$work/moved-link.md"; check "  even with a suite line: the query ran first" no $?
unset COMPARE_RC
export COMPARE_OUT=300
run "v$next" "$work/moved.md";     check "a diff cut at 300 files asks, whatever it lists" no $?
export COMPARE_OUT=$'3\nREADME.md\ntemplate/AGENTS.md.jinja\ntemplate/.claude/skills/verify/SKILL.md.jinja'
run "v$next" "$work/moved-link.md"; check "with the table's link it bumps" ok $?
is "  and the section carries the link" grep -qxF "eval suite: <$suite_link>" <(section_of "$next")
undo_bump
run "v$next" "$work/moved-reason.md"; check "with a stated reason it bumps" ok $?
is "  and the section carries the reason" grep -qxF "eval suite not run: only the README line changed in AGENTS.md." <(section_of "$next")
undo_bump
run "v$next" "$work/moved-candidate.md"; check "with 'eval suite: on the release candidate' it bumps (#1134)" ok $?
is "  and the section carries that line" grep -qxF "eval suite: on the release candidate" <(section_of "$next")
is "  and it names the one run on the candidate, --release, in place of --smoke" \
  bash -c 'grep -qF "git switch release/$2 && scripts/eval-suite.sh --release" "$1" && ! grep -qF "eval-suite.sh --smoke" "$1"' _ "$work/out" "v$next"
is "  and says the link goes in the pull request's description" says "eval suite: <https://github.com/<owner>/<repo>/issues/<n>#issuecomment-<id>>"
undo_bump
export COMPARE_OUT=$'2\nREADME.md\ntemplate/README.md.jinja'
run "v$next" "$work/moved.md";     check "a moved pin that touches no file the agent reads is not asked" ok $?
is "  and says nothing of the suite" not says "eval suite"
undo_bump
unset COMPARE_OUT
grep -vxF "tested with $template" "$repo/CHANGELOG.md" > "$work/changelog"; cp "$work/changelog" "$repo/CHANGELOG.md"
g commit -q -am "docs: lose the release before's tested line"; g push -q origin main
run "v$next" "$work/moved-link.md"; check "with no tested line in the release before's section, nothing to compare with, it is refused" no $?
is "  and the refusal names that section" says "[$current] section"
g reset -q --hard "$before_move"; g push -q -f origin main
is "the pin is back where the release before tested it" grep -qxF "template_ref=\"$prev_ref\"" "$repo/scripts/new-project.sh"

echo "-- the fragments (#1136): each one reads, and nothing is under [Unreleased]"
before_frag="$(g rev-parse HEAD)"
frag_case() { # <name> <file> <content>: commit it, run 1 must refuse and change nothing
  printf '%b' "$3" > "$repo/$2"; g add -A; g commit -q -m "fixture: $1"; g push -q origin main
  run "v$next" "$work/why.md";     check "$1 is refused" no $?
  is "  and nothing changed" untouched
  is "  and the refusal names it" says "${4:-$2}"
  g reset -q --hard "$before_frag"; g push -q -f origin main
}
frag_case "a fragment naming no known section" changelog.d/notes.md '### Notes\n\n- Something.\n'
frag_case "an empty fragment" changelog.d/empty.md '\n'
frag_case "a fragment with text before its first heading" changelog.d/loose.md '- Loose.\n\n### Fixed\n\n- Fine.\n'
frag_case "a fragment whose section has nothing under it" changelog.d/bare.md '### Fixed\n\n'
frag_case "a fragment with a ## heading" changelog.d/h2.md '### Fixed\n\n- One.\n\n## [9.9.9]\n'
frag_case "a file in changelog.d that is not a fragment" changelog.d/notes.txt 'x\n'
python3 - "$repo/CHANGELOG.md" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
p.write_text(p.read_text().replace("## [Unreleased]\n\n", "## [Unreleased]\n\n### Fixed\n\n- Written the old way.\n\n", 1))
PY
g commit -q -am "fixture: a line under Unreleased"; g push -q origin main
run "v$next" "$work/why.md";       check "a line under [Unreleased] is refused" no $?
is "  and nothing changed" untouched
is "  and the refusal says where the line goes" says "changelog.d/<branch-slug>.md"
g reset -q --hard "$before_frag"; g push -q -f origin main
printf '### Fixed\n\n- Not committed.\n' > "$repo/changelog.d/untracked.md"
run "v$next" "$work/why.md";       check "an untracked fragment is refused" no $?
is "  and nothing changed" untouched
is "  and the refusal names it" says "changelog.d/untracked.md"
rm "$repo/changelog.d/untracked.md"

echo "-- the train (#1132): at most one release a week, or a hotfix with its reason"
# The release before's tag on origin only, created N days ago: the script
# reads origin, not a local tag, and the tag's own date, not its commit's.
tag_aged() { # <days ago, seconds allowed>
  local when=$(( $(date +%s) - $1 ))
  GIT_COMMITTER_DATE="$when +0000" g tag -a -m "v$current" "v$current" HEAD
  g push -q origin "refs/tags/v$current"; g tag -d "v$current" >/dev/null
}
untag() { git -C "$origin" tag -d "v$current" >/dev/null; }
day=86400
hotfix_reason="a published advisory reaches an action plinth pins."
printf 'A reason.\n\nhotfix: %s\n\ntested with %s\n' "$hotfix_reason" "$template" > "$work/hotfix.md"
printf 'A reason.\n\nhotfix:   \n\ntested with %s\n' "$template" > "$work/hotfix-empty.md"
printf 'A reason.\n\nhotfix: one.\nhotfix: two.\n\ntested with %s\n' "$template" > "$work/hotfix-two.md"
tag_aged $(( 6 * day ))
run "v$next" "$work/why.md";       check "6 days after the release before, without a hotfix line, it is refused" no $?
is "  and nothing changed"         untouched
is "  and the refusal names the tag" says "v$current"
is "  and its age"                 says "6 days"
is "  and the line that releases anyway" says "hotfix: <reason>"
run "v$next" "$work/hotfix-empty.md"; check "a hotfix line with no reason is refused" no $?
is "  and nothing changed"         untouched
run "v$next" "$work/hotfix-two.md"; check "two hotfix lines are refused" no $?
is "  and nothing changed"         untouched
run "v$next" "$work/hotfix.md";    check "6 days after, with 'hotfix: <reason>', it bumps" ok $?
is "  and the section says hotfix: with its reason" grep -qxF "hotfix: $hotfix_reason" <(section_of "$next")
is "  above the first ###, so run 2 publishes it as the why" \
  grep -qxF "hotfix: $hotfix_reason" <(section_of "$next" | awk '/^### /{exit} 1')
undo_bump
# An early release that is not a hotfix (#1132's exception): one line naming
# the comment that records the decision, read through gh.
exc="train exception: <https://github.com/coolbress/plinth/issues/1132#issuecomment-7210202040>"
printf 'A reason.\n\n%s\n\ntested with %s\n' "$exc" "$template" > "$work/exception.md"
printf 'A reason.\n\ntrain exception: decided on #1132\n\ntested with %s\n' "$template" > "$work/exception-bare.md"
printf 'A reason.\n\n%s\n%s\n\ntested with %s\n' "$exc" "$exc" "$template" > "$work/exception-two.md"
printf 'A reason.\n\nhotfix: %s\n%s\n\ntested with %s\n' "$hotfix_reason" "$exc" "$template" > "$work/exception-hotfix.md"
run "v$next" "$work/exception-bare.md"; check "6 days after, a 'train exception:' line that is not a comment's link is refused" no $?
is "  and nothing changed"         untouched
is "  and the refusal shows the form" says "train exception: <https://github.com/<owner>/<repo>/issues/<n>#issuecomment-<id>>"
run "v$next" "$work/exception-two.md"; check "two 'train exception:' lines are refused" no $?
is "  and nothing changed"         untouched
run "v$next" "$work/exception-hotfix.md"; check "a 'train exception:' line beside a 'hotfix:' line is refused" no $?
is "  and nothing changed"         untouched
EXC_RC=1 run "v$next" "$work/exception.md"; check "a 'train exception:' link gh cannot read is refused" no $?
is "  and nothing changed"         untouched
is "  and the refusal names the comment" says "coolbress/plinth comment 7210202040"
EXC_BODY='' run "v$next" "$work/exception.md"; check "a 'train exception:' comment with an empty body is refused" no $?
is "  and nothing changed"         untouched
run "v$next" "$work/exception.md"; check "6 days after, with a 'train exception:' link gh reads, it bumps" ok $?
is "  and the section carries the line above the first ###, so run 2 publishes it" \
  grep -qxF "$exc" <(section_of "$next" | awk '/^### /{exit} 1')
is "  and gh was asked for that comment" grep -qF "gh api repos/coolbress/plinth/issues/comments/7210202040" "$GH_LOG"
undo_bump
untag; tag_aged $(( 7 * day ))
# The decisions page (#1221): a `not built yet` marker whose issue is closed
# as completed stops run 1, as does one gh cannot read; one closed as not
# planned is printed for the person and does not.
MARKER_STATE=CLOSED:COMPLETED run "v$next" "$work/why.md"; check "a decisions-page marker whose issue is closed as completed is refused" no $?
is "  and nothing changed"         untouched
is "  and the refusal names the marker's line" says "stale: line 1: #1 is closed as completed"
MARKER_RC=1 run "v$next" "$work/why.md"; check "a decisions-page marker whose issue gh cannot read is refused" no $?
is "  and nothing changed"         untouched
MARKER_STATE=CLOSED:NOT_PLANNED run "v$next" "$work/why.md"; check "a marker closed as not planned does not stop the release" ok $?
is "  and it is printed for the person" says "for a person: line 1: #1 is closed (NOT_PLANNED)"
undo_bump
run "v$next" "$work/why.md";       check "7 days after, without a hotfix line, it bumps" ok $?
undo_bump
run "v$next" "$work/hotfix-empty.md"; check "an empty hotfix reason is refused on any day" no $?
untag
g tag "v$current" HEAD; g push -q origin "refs/tags/v$current"; g tag -d "v$current" >/dev/null
run "v$next" "$work/why.md";       check "a lightweight tag, with no date of its own, is refused" no $?
is "  and nothing changed"         untouched
is "  and the refusal says why"    says "not an annotated tag"
untag
is "no tag left on origin"         [ -z "$(git -C "$origin" tag -l)" ]

echo "-- retired entries (#1229): a removed entry, a dropped or added dependency, named in the release"
# The release before (tagged) lists old-tool as an entry and depends on it, and
# depends on kept-tool, whose entry stays; this commit removes old-tool, drops
# the kept-tool dependency and adds new-dep.
retire_before="$(g rev-parse HEAD)"
manifests() { # <old|new>: the two manifests of the release before, or of this commit
  python3 - "$repo/.claude-plugin" "$1" <<'PY'
import json, pathlib, sys
d, which = pathlib.Path(sys.argv[1]), sys.argv[2]
m, p = json.loads((d / "marketplace.json").read_text()), json.loads((d / "plugin.json").read_text())
entry = lambda n: {"name": n, "description": n, "source": "./"}
if which == "old":
    m["plugins"] += [entry("old-tool"), entry("kept-tool")]
    p["dependencies"] += ["old-tool", "kept-tool"]
else:
    m["plugins"] = [e for e in m["plugins"] if e["name"] != "old-tool"]
    p["dependencies"] = [x for x in p["dependencies"] if x not in ("old-tool", "kept-tool")] + ["new-dep"]
(d / "marketplace.json").write_text(json.dumps(m, indent=2) + "\n")
(d / "plugin.json").write_text(json.dumps(p, indent=2) + "\n")
PY
}
manifests old; g commit -q -am "the release before: old-tool and kept-tool"; g push -q origin main
tag_aged $(( 8 * day ))
manifests new; g commit -q -am "remove old-tool, drop kept-tool, add new-dep"; g push -q origin main
run "v$next" "$work/why.md";       check "a removed entry, a dropped and an added dependency, none said, are refused" no $?
is "  and nothing changed"         untouched
is "  and the removed entry's missing row is named" says "entry old-tool was removed, and the Retired entries table has no 'entry removed' row"
is "  and its missing renames key" says "entry old-tool was removed, and marketplace.json's renames does not map it to null"
is "  and its missing command"     says "the release section does not name \`claude plugin uninstall old-tool@plinth\`"
is "  and the dropped dependency's missing prune" says "dependency kept-tool was dropped, and the release section does not name \`claude plugin prune\`"
is "  and the added dependency, unnamed" says "dependency new-dep was added, and the release section does not name it"
# The table rows and the renames key, as the page says; the why still silent.
python3 - "$repo" <<'PY'
import json, pathlib, sys
r = pathlib.Path(sys.argv[1]); m = r / ".claude-plugin/marketplace.json"; d = json.loads(m.read_text())
d.setdefault("renames", {})["old-tool"] = None; m.write_text(json.dumps(d, indent=2) + "\n")
doc = r / "docs/reference/dependency-entries.md"
doc.write_text(doc.read_text() + "| `old-tool` | entry removed | v9.9.9 | - | #1 | `claude plugin uninstall old-tool@plinth` |\n"
               "| `kept-tool` | dependency dropped | v9.9.9 | - | #1 | `claude plugin prune` |\n")
PY
g commit -q -am "rows and renames for old-tool and kept-tool"; g push -q origin main
run "v$next" "$work/why.md";       check "with the rows and the renames key, a release that names no command is still refused" no $?
is "  and nothing changed"         untouched
is "  and the rows are no longer named" not says "Retired entries table has no"
is "  and the uninstall command still is" says "claude plugin uninstall old-tool@plinth"
printf 'A reason, with new-dep in it.\n\nRun `claude plugin uninstall old-tool@plinth`\nonce, then `claude plugin prune`.\n\ntested with %s\n' "$template" > "$work/retired.md"
run "v$next" "$work/retired.md";   check "with the commands and new-dep named, across a line break, it bumps" ok $?
is "  and says what changed"       says "removed old-tool; dropped kept-tool; added new-dep"
undo_bump
untag; g reset -q --hard "$retire_before"; g push -q -f origin main
tag_aged $(( 8 * day ))
run "v$next" "$work/why.md";       check "with nothing removed, dropped or added since the release before, nothing is asked" ok $?
is "  and says nothing of it"      not says "entries and dependencies since"
undo_bump; untag

echo "-- retired items (#1450): a file the template's render or a script it named left, with no entry"
# The release before has a render with a script it names, and plinth has that
# script; this commit removes both.
items_before="$(g rev-parse HEAD)"
mkdir -p "$repo/canary-template/scripts"
printf 'run scripts/old-helper.sh\n' > "$repo/canary-template/README.md"
printf '#!/bin/sh\n' > "$repo/canary-template/scripts/old-helper.sh"
cp "$repo/canary-template/scripts/old-helper.sh" "$repo/scripts/old-helper.sh"
g add -A; g commit -q -m "the release before: a render with old-helper.sh"; g push -q origin main
tag_aged $(( 8 * day ))
g rm -q canary-template/scripts/old-helper.sh scripts/old-helper.sh; g commit -q -m "retire old-helper.sh"; g push -q origin main
run "v$next" "$work/why.md";       check "a rendered file and a script the render named, gone with no entry, are refused" no $?
is "  and nothing changed"         untouched
is "  and the rendered file is named" says "the template's render no longer has scripts/old-helper.sh"
is "  and so is plinth's script"   says "plinth's scripts/old-helper.sh is gone and the template's render named it"
printf '{"items": [{"kind": "script", "path": "scripts/old-helper.sh", "names": ["scripts/old-helper.sh"], "retired_in": "plinth v9.9.9", "issue": "#1", "action": "delete it"}]}\n' > "$repo/scripts/retired-items.json"
g commit -q -am "list old-helper.sh"; g push -q origin main
run "v$next" "$work/why.md";       check "with an entry for it, it bumps" ok $?
is "  and says nothing of it"      not says "retired-items.json does not list it"
undo_bump
untag; g reset -q --hard "$items_before"; g push -q -f origin main
printf '{"items": [{"kind": "label", "names": ["x"]}]}\n' > "$repo/scripts/retired-items.json"
g commit -q -am "a list that does not read"; g push -q origin main
tag_aged $(( 8 * day ))
run "v$next" "$work/why.md";       check "a list that does not read stops the release" no $?
is "  and says why"                says "kind is not one of"
untag; g reset -q --hard "$items_before"; g push -q -f origin main

echo "-- bump"
run "v${current%%.*}.0.0" "$work/why.md"; check "a version not above the current one is refused" no $?
is "nothing changed" untouched
cp "$work/why.md" "$repo/why.md"   # untracked, inside the checkout
run "v$next" "$repo/why.md";       check "a higher version bumps (why-file untracked in the checkout)" ok $?
is "plugin.json moved"             [ "$(version_in plugin.json)" = "$next" ]
is "marketplace.json moved with it" [ "$(version_in marketplace.json)" = "$next" ]
is "CHANGELOG got the section"     grep -q "^## \[$next\] - $(date +%Y-%m-%d)$" "$repo/CHANGELOG.md"
is "CHANGELOG keeps Unreleased above it" bash -c 'grep -n "^## \[" "$1" | head -2 | tr "\n" " " | grep -q "Unreleased.*\[$2\]"' _ "$repo/CHANGELOG.md" "$next"
is "committed on release/v$next"   [ "$(g rev-parse --abbrev-ref HEAD)" = "release/v$next" ]
is "the tree is clean after the commit" [ -z "$(g status --porcelain --untracked-files=no)" ]
is "the commit title is chore(release): v$next" [ "$(g log -1 --format=%s)" = "chore(release): v$next" ]
is "it says to run e2e on the branch before the merge" says "gh workflow run e2e.yml --ref release/v$next"
is "it names the smoke run, run from a clone on the branch" says "git switch release/v$next && scripts/eval-suite.sh --smoke"
# In cut-a-release.md's order: the e2e dispatch, the smoke run beside it
# (step 5), then the merge (step 6).
line_of() { grep -nF -m1 -- "$1" "$work/out" | cut -d: -f1; }
is "  after the e2e dispatch and before the merge" bash -c '[ -n "$1" ] && [ -n "$2" ] && [ -n "$3" ] && [ "$1" -lt "$2" ] && [ "$2" -lt "$3" ]' _ \
  "$(line_of 'gh workflow run e2e.yml')" "$(line_of 'eval-suite.sh --smoke')" "$(line_of 'merge-when-green.sh')"
is "no tag yet"                    [ -z "$(g tag -l)" ]
is "no release yet"                not grep -q "release create" "$GH_LOG"
is "the pin did not move, so the template's diff was not asked" not grep -q "compare/" "$GH_LOG"
is "the section is the why, then what was under Unreleased" [ "$(section_of "$next")" = "$expected" ]
is "Unreleased is empty"           [ -z "$(section_of Unreleased)" ]
is "the fragments are deleted in the release commit" \
  [ "$(g show --name-status --format= HEAD -- changelog.d | sort)" = "$(printf 'D\tchangelog.d/aa-other.md\nD\tchangelog.d/zz-fixed.md')" ]
is "  and changelog.d's dot file stays" [ -f "$repo/changelog.d/.markdownlint.jsonc" ]
is "[Unreleased] compares from the new tag" grep -qxF "[Unreleased]: $base/compare/v$next...HEAD" "$repo/CHANGELOG.md"
is "  and is the only [Unreleased] link" [ "$(grep -c '^\[Unreleased\]: ' "$repo/CHANGELOG.md")" = 1 ]
is "the new version links its Release" grep -qxF "[$next]: $base/releases/tag/v$next" "$repo/CHANGELOG.md"
# Unchanged, not a given form: a version that was never tagged links its
# release commit instead (2.24.0, #788).
before_link="$(grep -m1 "^\[$current\]: $base/" "$root/CHANGELOG.md")"
is "the version before has a link"   [ -n "$before_link" ]
is "  and keeps it"                  grep -qxF "$before_link" "$repo/CHANGELOG.md"

echo "-- tag and release, after the merge"
g switch -q main; g merge -q --ff-only "release/v$next"; g push -q origin main
release_commit="$(g rev-parse HEAD)"
rm "$repo/why.md"   # run 2 reads no file: the why is in CHANGELOG.md now
g commit -q --allow-empty -m "feat: landed after the release pull request"
python3 - "$repo/.claude-plugin/plugin.json" <<'PY'   # reorders the file (the version line is deleted and re-added unchanged) and puts the same string in a dependency
import json, pathlib, sys
p = pathlib.Path(sys.argv[1]); d = json.loads(p.read_text()); v = d.pop("version"); d["version"] = v
d["dependencies"].append({"name": "unrelated", "marketplace": "elsewhere", "version": v})
p.write_text(json.dumps(d, indent=2) + "\n")
PY
g commit -q -am "chore: reorder plugin.json and add a dependency after the release"; g push -q origin main
export VIEW_RC=0
run "v$next" "$work/why.md";       check "an existing release is refused"                 no $?
is "no second release"             not grep -q "release create" "$GH_LOG"
export VIEW_RC=4
run "v$next" "$work/why.md";       check "a failed release query is refused, not read as 'no release'" no $?
is "no release on a failed query"  not grep -q "release create" "$GH_LOG"
is "no tag on a failed query"      [ -z "$(git -C "$origin" tag -l)" ]
unset VIEW_RC
echo "-- the e2e gate: a green run on the commit being tagged, nothing else"
e2e_url="https://github.com/o/r/actions/runs/1"
run "v$next" "$work/why.md";       check "no e2e run on the release commit is refused"  no $?
is "no tag without an e2e run"     [ -z "$(git -C "$origin" tag -l)" ]
is "no release without an e2e run" not grep -q "release create" "$GH_LOG"
E2E_SHA="$(g rev-parse HEAD)"; export E2E_SHA E2E_RUNS="success $e2e_url"   # green, but on the later main
run "v$next" "$work/why.md";       check "a green run on another commit is refused"     no $?
is "no tag on another commit's run" [ -z "$(git -C "$origin" tag -l)" ]
export E2E_SHA="$release_commit"
for verdict in failure cancelled skipped in_progress; do
  export E2E_RUNS="$verdict $e2e_url"
  run "v$next" "$work/why.md";     check "a run on the commit that is $verdict is refused" no $?
done
is "no tag on a run that is not green" [ -z "$(git -C "$origin" tag -l)" ]
is "no release on a run that is not green" not grep -q "release create" "$GH_LOG"
export E2E_RUNS="success $e2e_url" E2E_RC=4
run "v$next" "$work/why.md";       check "a failed e2e query is refused, not read as 'no run'" no $?
is "no tag on a failed e2e query"  [ -z "$(git -C "$origin" tag -l)" ]
unset E2E_RC

echo "-- the e2e gate: a green run on another commit counts only with the same tree (#855)"
# The release branch's head as the squash leaves it: another commit, the same
# files. It is in this repository only, as a deleted branch's head is on
# GitHub and in no clone. The later main is another commit with other files.
later_main="$(g rev-parse HEAD)"
branch_head="$(g commit-tree "$release_commit^{tree}" -p "$release_commit^" -m "chore(release): the branch's head")"
export E2E_TREES="$repo" E2E_RUNS="" E2E_SHA=""
e2e_branch_url="https://github.com/o/r/actions/runs/2"
is "the fixture's branch head is another commit" [ "$branch_head" != "$release_commit" ]
is "  with the release commit's tree" [ "$(g rev-parse "$branch_head^{tree}")" = "$(g rev-parse "$release_commit^{tree}")" ]
is "  and the later main has another tree" [ "$(g rev-parse "$later_main^{tree}")" != "$(g rev-parse "$release_commit^{tree}")" ]
export E2E_LIST="success $later_main $e2e_url"
run "v$next" "$work/why.md";       check "a green run on a different tree is refused" no $?
is "  and the refusal names the command that dispatches e2e" says "gh workflow run e2e.yml --ref"
is "  and no tag"                  [ -z "$(git -C "$origin" tag -l)" ]
is "  and no release"              not grep -q "release create" "$GH_LOG"
for verdict in failure cancelled skipped in_progress; do
  export E2E_LIST="$verdict $branch_head $e2e_branch_url"
  run "v$next" "$work/why.md";     check "a run on the same tree that is $verdict is refused" no $?
done
is "no tag on a same-tree run that is not green" [ -z "$(git -C "$origin" tag -l)" ]
export E2E_LIST="success $branch_head $e2e_branch_url" E2E_LIST_RC=4
run "v$next" "$work/why.md";       check "a failed list of the runs is refused, not read as 'no run'" no $?
is "  and says the list could not be read" says "cannot list the e2e runs"
is "  and no tag"                  [ -z "$(git -C "$origin" tag -l)" ]
unset E2E_LIST_RC
export E2E_TREE_UNREADABLE="$branch_head"
run "v$next" "$work/why.md";       check "a tree that cannot be read is refused, not read as the same" no $?
is "  and names the commit it could not read" says "${branch_head:0:12}"
is "  and no tag"                  [ -z "$(git -C "$origin" tag -l)" ]
unset E2E_TREE_UNREADABLE E2E_LIST
export E2E_SHA="$release_commit" E2E_RUNS="failure $e2e_url"$'\n'"success $e2e_url"

echo "-- run 2 reads the section of the merged main, not a file"
# The e2e run is green from here on: only the section can refuse. Each case
# edits the section on main (the release pull request can be edited, and later
# ones can touch the file), passes a valid why-file that run 2 must not read,
# and puts main back.
merged="$(g rev-parse HEAD)"
edit() { # <python on t, the file's text; ver is the version, arg the second argument>
  python3 - "$repo/CHANGELOG.md" "$next" "$1" "${2:-}" <<'PY'
import pathlib, re, sys
p, ver, code, arg = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
t = p.read_text(); exec(code); p.write_text(t)
PY
  g commit -q -am "docs: edit the $next section"; g push -q origin main
}
# What stands between the heading and the first ###, replaced by arg.
why_is() { edit "t = re.sub(r'(?ms)^(## \[' + re.escape(ver) + r'\][^\n]*\n).*?^(?=### )', lambda m: m[1] + '\n' + arg + '\n\n', t, count=1)" "$1"; }
back() { g reset -q --hard "$merged"; g push -q -f origin main; }
edit "t = re.sub(r'(?ms)^(## \[' + re.escape(ver) + r'\][^\n]*\n).*?^(?=### )', lambda m: m[1] + '\n', t, count=1)"
run "v$next" "$work/why.md";       check "a section with no why above its first ### is refused" no $?
back
why_is "$(printf -- '---\n\ntested with %s' "$template")"
run "v$next" "$work/why.md";       check "a section whose why is only the tested line and markup is refused" no $?
back
why_is "A reason, and no tested line."
run "v$next" "$work/why.md";       check "a section without the tested line is refused" no $?
is "  and the refusal names the line it wants" says "tested with $template"
back
why_is "$(printf 'A reason.\n\ntested with %s v0.0.0-not-the-pin' "${template%% *}")"
run "v$next" "$work/why.md";       check "a section tested with another template tag is refused" no $?
back
why_is "$(printf 'A reason.\n\n## Migration\n\nMore.\n\ntested with %s' "$template")"
run "v$next" "$work/why.md";       check "a section whose why has a heading line is refused, as the why-file is" no $?
is "  and the refusal names the heading" says "heading"
back
why_is "A reason, the tested line below."
edit "t = t.replace('- An entry waiting for the release.\n', '- An entry waiting for the release.\n\ntested with ' + arg + '\n', 1)" "$template"
run "v$next" "$work/why.md";       check "a tested line under the first ### is not the why's" no $?
back
edit "t = re.sub(r'(?m)^## \[' + re.escape(ver) + r'\].*\n', '', t, count=1)"
run "v$next" "$work/why.md";       check "no section for the version at all is refused" no $?
is "  and the refusal names the section" says "## [$next]"
back
is "no tag on a refused section"   [ -z "$(git -C "$origin" tag -l)" ]
is "no release on a refused section" not grep -q "release create" "$work"/log.*

echo "-- run 2: the release run on the candidate, linked in the release pull request's description (#1134)"
why_is "$(printf 'A reason.\n\ntested with %s\n\neval suite: on the release candidate' "$template")"
run "v$next";                      check "a candidate line with no link in the release pull request's description is refused" no $?
is "  and the refusal names the line it wants" says "eval suite: <https://github.com/"
is "  after asking for the pull requests of the release commit" grep -qF "commits/$release_commit/pulls" "$GH_LOG"
RELEASE_PR_BODY="$(printf 'Run 1.\n\neval suite: %s\n' "$suite_link")"; export RELEASE_PR_BODY
run "v$next";                      check "  a bare link there is refused" no $?
RELEASE_PR_BODY="$(printf 'eval suite: <%s>\neval suite: <%s>\n' "$suite_link" "$suite_link")"; export RELEASE_PR_BODY
run "v$next";                      check "  two links there are refused" no $?
RELEASE_PR_BODY="$(printf 'eval suite: <%s>\n' "$suite_link")"; export RELEASE_PR_BODY PULLS_RC=4
run "v$next";                      check "  a failed query is refused, not read as 'no link'" no $?
unset PULLS_RC
is "no tag on a candidate line without its link" [ -z "$(git -C "$origin" tag -l)" ]
RELEASE_PR_BODY="$(printf 'Run 1, e2e green.\n\neval suite: <%s>\n\nAssisted-by: x\n' "$suite_link")"; export RELEASE_PR_BODY
run "v$next";                      check "with the link in the description it tags and releases" ok $?
is "  and the Release carries the link in place of the candidate line" \
  bash -c 'grep -qxF "eval suite: <$2>" "$1" && ! grep -qF "on the release candidate" "$1"' _ "$GH_LOG.body" "$suite_link"
is "  while CHANGELOG.md keeps the line it was tested with" grep -qxF "eval suite: on the release candidate" <(section_of "$next")
git -C "$origin" tag -d "v$next" >/dev/null; unset RELEASE_PR_BODY
back

rm -f "$work/deleted.md"
run "v$next" "$work/deleted.md";   check "from the merged main, with a green e2e run on its commit, it tags and releases" ok $?
is "  with the why-file deleted, and says it did not read it" says "not read"
is "the green run is named"        grep -q "$e2e_url" "$work/out"
is "  and a run on that very commit reads no other commit's tree" not grep -q "git/commits/" "$GH_LOG"
is "the tag is on origin"          git -C "$origin" show-ref --verify --quiet "refs/tags/v$next"
is "the tag points at the release commit" [ "$(git -C "$origin" rev-parse "v$next^{commit}")" = "$release_commit" ]
is "not at the later main"         [ "$(git -C "$origin" rev-parse "v$next^{commit}")" != "$(git -C "$origin" rev-parse main)" ]
is "gh release create --verify-tag --notes-file - --generate-notes" grep -qxF "gh release create v$next --verify-tag --notes-file - --generate-notes" "$GH_LOG"
is "the Release text is the section, heading left out; the index goes under it" [ "$(cat "$GH_LOG.body")" = "$expected" ]
is "the tree is still clean"       untouched

echo "-- a pushed tag without a release resumes"
g tag -d "v$next" >/dev/null; git -C "$origin" tag -d "v$next" >/dev/null
g tag -a -m "v$next" "v$next" main; g push -q origin "v$next"; g tag -d "v$next" >/dev/null
run "v$next";                      check "a tag on origin that is not on the release commit is refused" no $?
is "no release on a misplaced tag" not grep -q "release create" "$GH_LOG"
git -C "$origin" tag -d "v$next" >/dev/null
g tag -a -m "v$next" "v$next" "$release_commit"; g push -q origin "v$next"; g tag -d "v$next" >/dev/null   # pushed from another machine
run "v$next";                      check "an existing tag on the release commit is reused" ok $?
is "the release was created"       grep -q "release create" "$GH_LOG"

echo "-- a local tag left by a failed push"
git -C "$origin" tag -d "v$next" >/dev/null
g tag -a -m "v$next" "v$next" main                     # wrong commit
run "v$next";                      check "a local tag that points elsewhere is refused"    no $?
is "nothing pushed"                not git -C "$origin" show-ref --quiet "refs/tags/v$next"
g tag -d "v$next" >/dev/null; g tag -a -m "v$next" "v$next" "$release_commit"   # the push failed last time
run "v$next";                      check "a local tag on the release commit is pushed and reused" ok $?
is "the tag reached origin"        [ "$(git -C "$origin" rev-parse "v$next^{commit}")" = "$release_commit" ]
is "the release was created"       grep -q "release create" "$GH_LOG"

echo "-- run 2 from a fresh clone: nothing outside the merged main"
git clone -q "$origin" "$work/fresh"
run_in "$work/fresh" "v$next";     check "a fresh clone with no why-file anywhere releases" ok $?
is "  with the section as the Release text" [ "$(cat "$GH_LOG.body")" = "$expected" ]

echo "-- run 2 with the release branch's run: same tree, another commit (#855)"
# No run on the release commit, and a fresh clone: the branch's head is on
# GitHub alone, as it is once the merge deleted the branch.
git -C "$origin" tag -d "v$next" >/dev/null
git clone -q "$origin" "$work/fresh-tree"
is "the fresh clone does not have the branch's head" not git -C "$work/fresh-tree" cat-file -e "$branch_head^{commit}"
unset E2E_SHA E2E_RUNS
export E2E_LIST="success $later_main $e2e_url"$'\n'"failure $branch_head $e2e_url"$'\n'"success $branch_head $e2e_branch_url"
run_in "$work/fresh-tree" "v$next"; check "a green run on a commit with the tagged commit's tree tags and releases" ok $?
is "  and names that run"          says "$e2e_branch_url"
is "  and that commit"             says "${branch_head:0:12}"
is "  and the different tree's commit was read first, not taken" grep -qF "git/commits/$later_main" "$GH_LOG"
is "  and a commit is read once, whatever its number of runs" [ "$(grep -cF "git/commits/$branch_head" "$GH_LOG")" = 1 ]
is "the tag is on the release commit, not on the run's" [ "$(git -C "$origin" rev-parse "v$next^{commit}")" = "$release_commit" ]
is "the release was created"       grep -q "release create" "$GH_LOG"
# One listed commit whose tree cannot be read does not hide the one that matches.
git -C "$origin" tag -d "v$next" >/dev/null
git clone -q "$origin" "$work/fresh-unread"
export E2E_TREE_UNREADABLE="$later_main"
run_in "$work/fresh-unread" "v$next"; check "an unreadable commit does not hide a same-tree run after it" ok $?
unset E2E_TREE_UNREADABLE E2E_LIST

echo "-- a shallow clone"
git clone -q --depth 1 "file://$origin" "$work/shallow"
(cd "$work/shallow" && GH_LOG="$work/log.shallow" "$work/shallow/scripts/make-release.sh" "v${next%.*}.1" "$work/why.md") >/dev/null 2>&1
check "a shallow clone is refused before anything is read" no $?

echo "-- a tag that already exists elsewhere"
git -C "$origin" tag "v${next%.*}.9" "main~1"
run "v${next%.*}.9" "$work/why.md"; check "a number whose tag exists on origin is not bumped to" no $?
is "nothing changed" untouched

echo
echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
