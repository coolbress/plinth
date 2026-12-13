#!/usr/bin/env bash
# What `ci / pr-title` says about a pull request's description (#781): the two
# steps after the title check, their `run:` scripts extracted from
# python-ci.yml and run as the job runs them. The fetch step gets plinth's
# scripts from a fake `curl` that serves this checkout; the check step asks a
# fake `gh` that answers the one GraphQL call with a fixture.
# tests/closing-references-cases.sh covers the decision itself; here it is
# what reaches the job: the exit code, the verdict line and the report.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
wf="$root/.github/workflows/python-ci.yml"
command -v jq >/dev/null || { echo "  FAIL  jq is needed to build the fixtures"; exit 1; }

work="$(mktemp -d)" || { echo "pr-title-description-cases: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

# step <name> <out>: the step of the pr-title job with that name; its `run:`
# script, dedented, to <out>, and the whole step to <out>.step.
step() {
  python3 - "$wf" "$1" "$2" <<'PY'
import re, sys
wf, name, out = sys.argv[1:4]
lines = open(wf, encoding="utf-8").read().split("\n")
start = lines.index("  pr-title:")
end = next(i for i in range(start + 1, len(lines)) if re.match(r"^  [a-z]", lines[i]))
job = lines[start:end]
at = [i for i, l in enumerate(job) if l.strip() == f"- name: {name}"]
if len(at) != 1:
    sys.exit(f"step '{name}' found {len(at)} times in the pr-title job")
i = at[0]; indent = len(job[i]) - len(job[i].lstrip())
j = next((k for k in range(i + 1, len(job)) if job[k].strip().startswith("- ")
          and len(job[k]) - len(job[k].lstrip()) == indent), len(job))
stp = job[i:j]
r = next(k for k, l in enumerate(stp) if l.strip() == "run: |")
deep = len(stp[r]) - len(stp[r].lstrip())
body = []
for l in stp[r + 1:]:
    if l.strip() and len(l) - len(l.lstrip()) <= deep:
        break
    body.append(l[deep + 2:])
open(out, "w", encoding="utf-8").write("\n".join(body).rstrip() + "\n")
open(out + ".step", "w", encoding="utf-8").write("\n".join(stp) + "\n")
PY
}
step "Check the title" "$work/title.sh" \
  || { echo "  FAIL  the title step is not in python-ci.yml's pr-title job"; exit 1; }
step "Fetch the description check from the same plinth commit as this workflow" "$work/fetch.sh" \
  || { echo "  FAIL  the fetch step is not in python-ci.yml's pr-title job"; exit 1; }
step "The description closes no issue outside its closing line" "$work/check.sh" \
  || { echo "  FAIL  the description step is not in python-ci.yml's pr-title job"; exit 1; }
step "No home path in the title, the description or a commit message" "$work/home.sh" \
  || { echo "  FAIL  the home path step is not in python-ci.yml's pr-title job"; exit 1; }

SHA=0123456789abcdef0123456789abcdef01234567
cat >"$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
# Fake curl: -o <file> <raw.githubusercontent.com URL> copies that path from
# this checkout; every URL appended to $FX/curl, and $FX/curl_fails fails it.
printf '%s\n' "$*" >>"$FX/curl"
[ -f "$FX/curl_fails" ] && { echo "curl: (22) 404" >&2; exit 22; }
out=""; url=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; https://*) url="$1"; shift ;; *) shift ;; esac; done
path="${url#https://raw.githubusercontent.com/coolbress/plinth/"$SHA"/}"
[ "$path" != "$url" ] || { echo "fake curl: unexpected $url" >&2; exit 22; }
cp "$ROOT/$path" "$out"
EOF
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FX/calls"
case "$1 $2" in
  # The highest issue and pull request numbers (#826): $FX/highest.json, or
  # $FX/highest_rc failing the call; any other query is the description's.
  "api graphql") if [[ "$*" == *"pullRequests(first: 1"* ]]; then
      [ -f "$FX/highest_rc" ] && { echo "HTTP 403: Resource not accessible by integration" >&2; exit "$(cat "$FX/highest_rc")"; }
      cat "$FX/highest.json"; exit 0
    fi
    cat "$FX/response.json"; exit "$(cat "$FX/gh_rc" 2>/dev/null || echo 0)" ;;
  # The home path step (#1396): the pull request, and its commits by page.
  "api repos/coolbress/plinth/pulls/7") cat "$FX/pull.json"; exit "$(cat "$FX/pull_rc" 2>/dev/null || echo 0)" ;;
  "api --paginate") [ "$3" = "repos/coolbress/plinth/pulls/7/commits?per_page=100" ] || { echo "fake gh: unexpected $*" >&2; exit 1; }
    cat "$FX/commits.json"; exit "$(cat "$FX/commits_rc" 2>/dev/null || echo 0)" ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/bin/curl" "$work/bin/gh"
export SHA ROOT="$root"

pass=0; fail=0
ok() { echo "  PASS  $1"; pass=$((pass + 1)); }
no() { echo "  FAIL  $1" >&2; for f in "${@:2}"; do [ -f "$f" ] && sed 's/^/        | /' "$f" >&2; done; fail=$((fail + 1)); }

n=0
# setup <description> [refs] [event]: pull request #7 of coolbress/plinth,
# whose merge GitHub says closes the issues in refs; the fetch step has run.
setup() {
  n=$((n + 1)); FX="$work/$n"; export FX; mkdir -p "$FX/temp"; : >"$FX/calls"; : >"$FX/curl"; : >"$FX/summary"
  local refs='[]' r
  for r in ${2:-}; do refs="$(jq -c --argjson num "$r" '. + [{number: $num, repository: {nameWithOwner: "coolbress/plinth"}}]' <<<"$refs")"; done
  jq -n --arg body "$1" --argjson refs "$refs" \
    '{data: {repository: {pullRequest: {body: $body, closingIssuesReferences: {nodes: $refs, pageInfo: {hasNextPage: false}}}}}}' \
    >"$FX/response.json"
  # This repository's newest issue is #40 and its newest pull request #41.
  echo '{"data":{"repository":{"issues":{"nodes":[{"number":40}]},"pullRequests":{"nodes":[{"number":41}]}}}}' >"$FX/highest.json"
  export EVENT_NAME="${3:-pull_request}" PR=7 FETCH=success
  PATH="$work/bin:$PATH" RUNNER_TEMP="$FX/temp" PLINTH_SHA="$SHA" GITHUB_STEP_SUMMARY="$FX/summary" \
    bash "$work/fetch.sh" >"$FX/fetch.out" 2>&1 || { no "the fetch step failed" "$FX/fetch.out"; return 1; }
}
# run <label> <want exit> [the output has this] [the summary has this]
run() {
  local rc
  PATH="$work/bin:$PATH" RUNNER_TEMP="$FX/temp" REPO=coolbress/plinth GH_TOKEN=x GITHUB_STEP_SUMMARY="$FX/summary" \
    bash "$work/check.sh" >"$FX/out" 2>&1; rc=$?
  if [ "$rc" != "$2" ]; then no "$1: exit $rc, want $2" "$FX/out"
  elif [ -n "${3:-}" ] && ! grep -qF -- "$3" "$FX/out"; then no "$1: no \"$3\" in the output" "$FX/out"
  elif [ -n "${4:-}" ] && ! grep -qF -- "$4" "$FX/summary"; then no "$1: no \"$4\" in the summary" "$FX/summary"
  else ok "$1"; fi
}

what=$'## What and why\n\nThe pin moves to v1.5.3.'
how=$'## How it was verified\n\nRan the tests.'
by='Assisted-by: Claude:claude-opus-5-5'

echo "-- the title: GitHub's own revert title (#839)"
# title_is <label> <want exit> <title> [the output has this] [the summary has this]
title_is() {
  local rc; : >"$work/title.sum"
  GITHUB_STEP_SUMMARY="$work/title.sum" TITLE="$3" bash "$work/title.sh" >"$work/title.out" 2>&1; rc=$?
  if [ "$rc" != "$2" ]; then no "$1: exit $rc, want $2" "$work/title.out"
  elif [ -n "${4:-}" ] && ! grep -qF -- "$4" "$work/title.out"; then no "$1: no \"$4\" in the output" "$work/title.out"
  elif [ -n "${5:-}" ] && ! grep -qF -- "$5" "$work/title.sum"; then no "$1: no \"$5\" in the summary" "$work/title.sum"
  else ok "$1"; fi
}
form='Revert "type(scope): summary"'
title_is "a revert of a valid title passes" 0 'Revert "feat(x): y"' "" "pass: PR title follows the convention"
title_is "a revert of a breaking title passes" 0 'Revert "feat(api)!: y"'
title_is "a revert of a revert of a valid title passes" 0 'Revert "Revert "feat: y""'
title_is "three reverts deep passes" 0 'Revert "Revert "Revert "feat: y"""'
title_is "a revert of a title with quotes in it passes" 0 'Revert "fix: say "hi" twice"'
title_is "a revert of an invalid title fails, naming the form that passes" 1 'Revert "fix stuff"' "$form" "fail: PR title, it is not Conventional Commits"
title_is "... and the summary names it too" 1 'Revert "fix stuff"' "" "$form"
title_is "a revert of an invented type fails" 1 'Revert "research: a note"' "$form"
title_is "a revert of a revert of an invalid title fails" 1 'Revert "Revert "fix stuff""' "$form"
title_is "an empty revert fails" 1 'Revert ""' "$form"
title_is "a revert of an empty revert fails" 1 'Revert "Revert """' "$form"
title_is "no closing quote fails" 1 'Revert "feat: y' "$form"
title_is "a closing quote missing inside a nested revert fails" 1 'Revert "Revert "feat: y"' "$form"
title_is "words after the closing quote fail" 1 'Revert "feat: y" and more' "$form"
title_is "the (#N) suffix rule still holds inside the quotes" 1 'Revert "fix: x (#12)"' "$form" "fail: PR title, it ends in a number"
title_is "... and its summary names the form that passes" 1 'Revert "fix: x (#12)"' "" "$form"
title_is "... and after them" 1 'Revert "fix: x" (#12)' "$form"
title_is "\"Revert\" with no quotes is still free form" 1 'Revert feat: y' "rewrite it as type(scope): summary"
title_is "lowercase \"revert\" with quotes is still free form" 1 'revert "feat: y"' "rewrite it as type(scope): summary"
title_is "the conventional revert: title still passes" 0 'revert: undo the thing'
title_is "a plain title that fails does not offer the revert form" 1 'fix stuff' "rewrite it as type(scope): summary"

echo "-- the label for a revert title (#839): pr-label.yml's step, run with a fake gh"
python3 - "$root/.github/workflows/pr-label.yml" "$work/label.sh" <<'PY2'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
r = next(i for i, l in enumerate(lines) if l.strip() == "run: |")
deep = len(lines[r]) - len(lines[r].lstrip())
body = []
for l in lines[r + 1:]:
    if l.strip() and len(l) - len(l.lstrip()) <= deep:
        break
    body.append(l[deep + 2:])
open(sys.argv[2], "w", encoding="utf-8").write("\n".join(body).rstrip() + "\n")
PY2
mkdir -p "$work/labelbin"
cat >"$work/labelbin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") exit 0 ;;
  "pr edit") printf '%s\n' "$*" >>"$LABEL_CALLS" ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/labelbin/gh"
# labels <label> <title> <the label it adds, or nothing>
labels() {
  LABEL_CALLS="$work/label.calls"; export LABEL_CALLS; : >"$LABEL_CALLS"
  if ! PATH="$work/labelbin:$PATH" TITLE="$2" NUMBER=7 REPO=o/r IS_FORK=false bash "$work/label.sh" >"$work/label.out" 2>&1; then no "$1: the step failed" "$work/label.out"
  elif [ -z "$3" ] && [ -s "$LABEL_CALLS" ]; then no "$1: it added a label" "$LABEL_CALLS"
  elif [ -n "$3" ] && ! grep -qF -- "--add-label $3" "$LABEL_CALLS"; then no "$1: no label $3" "$work/label.out" "$LABEL_CALLS"
  else ok "$1"; fi
}
labels "a revert title GitHub writes is labelled revert" 'Revert "feat(x): y"' revert
labels "a nested one too" 'Revert "Revert "feat: y""' revert
labels "revert: summary still is" 'revert: undo it' revert
labels "feat: summary still is feat" 'feat: y' feat
labels "a free-form title gets none" 'Revert the thing' ""

echo "-- the fetch step"
setup "$what"$'\n\n'"$how"$'\n\nCloses #12\n\n'"$by" "12"
if grep -qF "/coolbress/plinth/$SHA/scripts/closing-references.sh" "$FX/curl" \
  && grep -qF "/coolbress/plinth/$SHA/scripts/closing-references.py" "$FX/curl"; then
  ok "both scripts are fetched at the workflow's own commit"
else no "the fetch does not ask for both scripts at $SHA" "$FX/curl"; fi
touch "$FX/curl_fails"
if PATH="$work/bin:$PATH" RUNNER_TEMP="$FX/temp2" PLINTH_SHA="$SHA" bash "$work/fetch.sh" >"$FX/fetch2.out" 2>&1; then
  no "a fetch that fails passes" "$FX/fetch2.out"
else ok "a fetch that fails fails the step"; fi
grep -qF 'PLINTH_SHA: ${{ job.workflow_sha }}' "$work/fetch.sh.step" \
  && ok "the fetch step's commit is job.workflow_sha" || no "the fetch step does not read job.workflow_sha" "$work/fetch.sh.step"
grep -qF 'if: ${{ !cancelled() }}' "$work/check.sh.step" && grep -qF 'FETCH: ${{ steps.fetch-closing.outcome }}' "$work/check.sh.step" \
  && ok "the check runs after a red title and after a failed fetch, and reads the fetch's outcome" \
  || no "the check step's if: or FETCH is not the one tested here" "$work/check.sh.step"

echo "-- a closing keyword in a sentence: fails, quoting the line"
setup "$what It is the second of the two fixes #65 decided to land before v1.0.0."$'\n\n'"$how"$'\n\n'"$by" "65"
run "\"the two fixes #65 decided\" fails the job" 1 "the two fixes #65 decided" "fail: PR description"
grep -qF 'the two fixes #65 decided' "$FX/summary" && ok "the summary quotes the line" || no "the summary does not quote the line" "$FX/summary"
if [ "$(grep -n '^- fail: PR description' "$FX/summary" | cut -d: -f1)" -lt "$(grep -n '^### What merging' "$FX/summary" | cut -d: -f1)" ] 2>/dev/null; then
  ok "the verdict line comes before the report"
else no "the verdict line is not before the report" "$FX/summary"; fi
grep -qE 'number=7( |$)' "$FX/calls" && grep -qE 'owner=coolbress( |$)' "$FX/calls" \
  && ok "it asks GitHub about this repository's #7" || no "the call does not name coolbress/plinth #7" "$FX/calls"
setup "$what This also closes #65, in passing."$'\n\n'"$how"$'\n\nCloses #12\n\n'"$by" "65 12"
run "a sentence closing #65 beside a closing line for #12" 1 "This also closes #65"

echo "-- a review's run reads the same pull request"
setup "$what It is the second of the two fixes #65 decided."$'\n\n'"$how"$'\n\n'"$by" "65" pull_request_review
run "the same description on pull_request_review still fails" 1 "the two fixes #65 decided" "fail: PR description"

echo "-- a closing line, or Part of: passes"
setup "$what"$'\n\n'"$how"$'\n\nCloses #12\n\n'"$by" "12"
run "\`Closes #12\` directly above the attribution" 0 "#12" "pass: PR description"
setup "$what"$'\n\n'"$how"$'\n\nPart of #12\n\n'"$by" ""
run "\`Part of #12\`, which closes nothing" 0 "no issue" "pass: PR description"
setup "$what The two fixes that #65 decided land here."$'\n\n'"$how"$'\n\nPart of #65\n\n'"$by" ""
run "the reworded sentence with \`Part of #65\`" 0 "" "pass: PR description"
grep -q 'fail:' "$FX/summary" && no "a pass wrote a fail line" "$FX/summary" || ok "a pass writes no fail line"

echo "-- not a pull request, or unreadable"
setup "" "" push; export PR=""
run "a push: the description step passes, saying nothing" 0
[ -s "$FX/out" ] || [ -s "$FX/summary" ] && no "a push: the description step printed something" "$FX/out" "$FX/summary" || ok "a push: the description step prints nothing; the title step said it"
[ -s "$FX/calls" ] && no "a push called gh" "$FX/calls" || ok "a push asks GitHub nothing"

echo "-- a push through the whole job: one line, nothing fetched (#1141)"
# The three steps as the runner runs them on a push: no title, no pull request.
n=$((n + 1)); FX="$work/$n"; export FX; mkdir -p "$FX/temp"; : >"$FX/calls"; : >"$FX/curl"; : >"$FX/summary"
touch "$FX/curl_fails"   # a fetch would fail here, as raw.githubusercontent.com's 503 did
{ GITHUB_STEP_SUMMARY="$FX/summary" TITLE="" bash "$work/title.sh"; echo "rc=$?"
  PATH="$work/bin:$PATH" RUNNER_TEMP="$FX/temp" PLINTH_SHA="$SHA" PR="" GITHUB_STEP_SUMMARY="$FX/summary" bash "$work/fetch.sh"; echo "rc=$?"
  PATH="$work/bin:$PATH" RUNNER_TEMP="$FX/temp" REPO=coolbress/plinth GH_TOKEN=x PR="" FETCH=success GITHUB_STEP_SUMMARY="$FX/summary" bash "$work/check.sh"; echo "rc=$?"
} >"$FX/out" 2>&1
lines="$(grep -v '^rc=' "$FX/out" | grep -c .)"
if [ "$lines" = 1 ] && grep -qx 'pass: PR title and description, do not apply (not a pull request: no title or description to read)' "$FX/out" \
   && [ "$(grep -c '^rc=0$' "$FX/out")" = 3 ] && [ ! -s "$FX/curl" ] && ! grep -q curl "$FX/out"; then
  ok "a push: one line in the job's log, three steps green, nothing fetched, no curl error"
else no "a push: want one line, three green steps and no fetch" "$FX/out" "$FX/curl"; fi
[ "$(grep -c . "$FX/summary")" = 1 ] && ok "... and one line in the summary" || no "a push: the summary" "$FX/summary"

echo "-- a pull request a bot wrote (#1141)"
# Dependabot's own description: no Review line, no What I checked myself.
dependabot=$'Bumps [ruff](https://github.com/astral-sh/ruff) from 0.17.4 to 0.17.5.\n<details>\n<summary>Release notes</summary>\n\nSee #457 upstream.\n</details>\n\nDependabot will resolve any conflicts with this PR as long as you don\'t alter it yourself.'
setup "$dependabot" ""
AUTHOR_TYPE=Bot run "Dependabot's description: passes" 0 \
  "pass: PR description, the person-only fields (\`Review:\`, \`What I checked myself\`) do not apply: a bot wrote this pull request"
if ! grep -q 'not yet confirmed: PR description says what was checked\|not yet confirmed: PR description names its review' "$FX/out" "$FX/summary" \
   && [ "$(grep -c '^pass: PR description, the person-only fields' "$FX/out")" = 1 ]; then ok "... one pass line for the two fields, no not yet confirmed line for them"
else no "a bot's pull request still warns about the person-only fields" "$FX/out"; fi
grep -q "not yet confirmed: PR description's #457 links to something" "$FX/out" && ok "... the bare #N check still runs on a bot's description" \
  || no "a bot's description: the bare #N check did not run" "$FX/out"
grep -q '^pass: PR description, merging it closes no issue' "$FX/out" && ok "... and the closing-keyword comparison still runs" || no "a bot's description: no closing comparison" "$FX/out"
setup "$dependabot Fixes #12." "12"
AUTHOR_TYPE=Bot run "a bot's description that closes an issue outside its closing line still fails" 1 "" "fail: PR description, merging it would close"
setup "## What and why"$'\n\nx' ""
AUTHOR_TYPE=User run "a person's pull request missing both fields still warns" 0 "not yet confirmed: PR description says what was checked" "not yet confirmed: PR description names its review"
setup "$what"$'\n\n'"$how"$'\n\nCloses #12\n\n'"$by" "12"; echo 1 >"$FX/gh_rc"
run "GitHub cannot be read: fails" 1 "could not be read" "fail: PR description"
setup "$what"$'\n\n'"$how"$'\n\nCloses #12\n\n'"$by" "12"; export FETCH=failure
run "a failed fetch: fails with its own line, no call to GitHub" 1 "" "fail: PR description, plinth's check could not be fetched"
[ -s "$FX/calls" ] && no "a failed fetch still called gh" "$FX/calls" || ok "a failed fetch asks GitHub nothing"

echo "-- what the person checked and which review ran (#810): a warning, never a red"
grep -qF "/coolbress/plinth/$SHA/scripts/description-fields.py" "$FX/curl" \
  && ok "the fields check is fetched at the workflow's own commit too" || no "description-fields.py is not fetched at $SHA" "$FX/curl"
checked=$'## What I checked myself\n\nOpened the preview: the new heading shows, and `make check` printed 12 passed.'
# fields <label> <checked section> <review line>: closes nothing, so only the fields can warn.
fields() { setup "$what"$'\n\n'"$2"$'\n\n'"$how"$'\n\n'"$3"$'\n\nPart of #12\n\n'"$by" ""; run "$1" 0; }
quiet() { # no warning and both pass lines
  if grep -q 'not yet confirmed' "$FX/summary" || grep -q '::warning::' "$FX/out"; then no "$1: it warned" "$FX/out" "$FX/summary"
  elif grep -qF 'pass: PR description, says what the person checked themselves' "$FX/summary" \
    && grep -qF 'pass: PR description, says which review ran' "$FX/summary"; then ok "$1: no warning, two pass lines"
  else no "$1: the two pass lines are missing" "$FX/summary"; fi
}
warns() { # <label> <field words> <what the summary also says>: a ::warning:: and a not yet confirmed line naming the field
  if grep -qF "::warning::not yet confirmed: PR $2" "$FX/out" \
    && grep -qF -- "- not yet confirmed: PR $2" "$FX/summary" && grep -qF -- "$3" "$FX/summary"; then ok "$1"
  else no "$1: no warning for \"$2\" saying \"$3\"" "$FX/out" "$FX/summary"; fi
}
fields "filled: what was opened and what it showed, a fresh-context review" "$checked" 'Review: fresh-context'
quiet "filled"
fields "skipped with a reason, no review with a reason" $'## What I checked myself\n\nSkipped: a typo fix in a comment, nothing to open.' 'Review: none (a one-word typo)'
quiet "Skipped: <reason>"
fields "a third-party review named" "$checked" 'Review: third-party (Codex)'
quiet "third-party (<name>)"
fields "empty: the template's comment left alone, no Review line" $'## What I checked myself\n\n<!-- What you ran, opened or read, and what you saw. -->' ''
warns "an empty section warns, saying how to fill it or skip it" "description says what was checked. Why" "Skipped: <reason>"
warns "a missing Review line warns, naming the four answers" "description names its review. Why" "fresh-context | third-party (<name>) | same-session (not independent) | none (<reason>)"
fields "bare \"done\" in both" $'## What I checked myself\n\nDone.' 'Review: done'
warns "\"done\" alone in the section warns" "description says what was checked. Why" "\"done\""
warns "\"Review: done\" warns" "description names its review. Why" "Review:"
fields "\"Skipped:\" with no reason, \"none\" with no reason" $'## What I checked myself\n\nSkipped:' 'Review: none'
warns "\"Skipped:\" alone warns" "description says what was checked. Why" "Skipped: <reason>"
warns "\"Review: none\" alone warns" "description names its review. Why" "none (<reason>)"
fields "the form's four answers left as they are, \"third-party\" with no name" $'## What I checked myself\n\n- [x] done' 'Review: fresh-context | third-party (<name>) | same-session (not independent) | none (<reason>)'
warns "\"- [x] done\" warns" "description says what was checked. Why" "says only \"- [x] done\""
warns "the four answers copied from the form warn" "description names its review. Why" "line says \"fresh-context | thir\""
for r in 'third-party' 'none (<reason>)' 'none of the findings were fixed'; do
  fields "Review: $r" "$checked" "Review: $r"; warns "\"Review: $r\" warns" "description names its review. Why" "Review:"
done
fields "a heading with a colon, a same-session review" $'## What I checked myself:\n\nRan make check: 12 passed.' 'Review: same-session (not independent)'
quiet "\"## What I checked myself:\""
fields "\"done\" over two lines" $'## What I checked myself\n\nDone\n.' 'Review: fresh-context'
if [ "$(grep -c 'says what was checked. Why' "$FX/summary")" = 1 ] && ! grep -q '^- \.' "$FX/summary"; then ok "a quote over two lines stays one verdict line"
else no "a quote over two lines split the verdict line" "$FX/summary"; fi
fields "the fields script crashes" "$checked" 'Review: fresh-context'
echo 'raise SystemExit("boom")' >"$FX/temp/plinth-closing/description-fields.py"; run "a crashed fields script: the job still passes" 0
warns "... and says the fields were not read" "description's fields. Why" "a re-run of this job"
setup "$what"$'\n\n'"$how"$'\n\n'"$by" ""
run "a description without either field still passes" 0 "" "pass: PR description, merging it closes"
warns "without the section it warns" "description says what was checked. Why" "What I checked myself"
setup "$what It is the second of the two fixes #65 decided."$'\n\n'"$checked"$'\n\nReview: fresh-context\n\n'"$by" "65"
run "a red closing check still writes the fields' lines" 1 "" "pass: PR description, says which review ran"

echo "-- a bare #N above the highest issue or pull request number (#826): a warning, never a red"
filled="$checked"$'\n\nReview: fresh-context'
numbers() { setup "$what $1"$'\n\n'"$filled"$'\n\nPart of #12\n\n'"$by" ""; run "$2" 0; }
nowarn() { # <label>: no warning about a number, and the fields' two pass lines are there
  if grep -q 'above the highest' "$FX/out" "$FX/summary"; then no "$1: it warned about a number" "$FX/out" "$FX/summary"
  else quiet "$1"; fi
}
numbers "The pin follows #457 in the template." "a bare #457 above #41: the job passes"
if grep -qF '::warning::not yet confirmed: PR description'"'"'s #457 links to something. Why: it is above the highest issue or pull request number here (#41)' "$FX/out" \
  && grep -qF 'owner/repo#N' "$FX/out"; then ok "... with a warning naming #457 and the owner/repo#N form"
else no "no warning names #457 and owner/repo#N" "$FX/out" "$FX/summary"; fi
grep -qF -- '- not yet confirmed: PR description'"'"'s #457 links to something' "$FX/summary" && ok "... and its line in the summary" || no "the summary has no line for #457" "$FX/summary"
numbers "It follows #457, as #457 and #500 said." "two numbers above, one twice"
[ "$(grep -c '::warning::not yet confirmed: PR description'"'"'s #457 links' "$FX/out")" = 1 ] && grep -qF '#500 links to something' "$FX/out" \
  && ok "one warning per reference: #457 once, #500 once" || no "not one warning per reference" "$FX/out"
numbers "It follows coolbress/plinth-template#457 and plinth-template#81." "owner/repo#N and repo#N"
nowarn "owner/repo#N and repo#N"
numbers "Run \`gh issue view #457\` and see the fence."$'\n\n```\nCloses #500\n```' "inside a code span and a fenced block"
nowarn "#457 in a code span, #500 in a fenced block"
numbers "See [#457](https://github.com/coolbress/plinth-template/issues/457), <https://example.com/x#500> and https://example.com/a#600." "inside links"
nowarn "#457 as a link's text, #500 and #600 in URLs"
numbers "It follows #40 and #41, and &#457; is an entity." "the highest numbers themselves, and an HTML entity"
nowarn "#40 and #41, which the repository has"
numbers "Nothing to number here." "a description with no number"
nowarn "a description with no number"
numbers "<!-- #457 in a comment -->It follows #12." "a number in an HTML comment"
nowarn "#457 in an HTML comment"
setup "$what It follows #457."$'\n\n'"$filled"$'\n\nPart of #12\n\n'"$by" ""; echo 1 >"$FX/highest_rc"
run "the highest number cannot be read: the job passes" 0 "the highest issue or pull request number could not be read"
[ "$(grep -c 'could not be read' "$FX/out")" = 1 ] && ok "... saying why in one line" || no "not one line saying why" "$FX/out"
nowarn "... and warning nothing about #457"
setup "$what It follows #457."$'\n\n'"$filled"$'\n\nPart of #12\n\n'"$by" ""; echo '{"errors":[{"message":"x"}]}' >"$FX/highest.json"
run "an answer without the numbers: the job passes" 0 "the highest issue or pull request number could not be read"
nowarn "... and warning nothing"
setup "$what It follows #457."$'\n\n'"$filled"$'\n\nPart of #12\n\n'"$by" ""
echo 'raise SystemExit("boom")' >"$FX/temp/plinth-closing/description-fields.py"; run "a crashed fields script with a bare #457: the job still passes" 0

echo "-- who did the work, narrated (#1498): a warning, never a red"
voice() { setup "$what $1"$'\n\n'"$filled"$'\n\nPart of #12\n\n'"$by" ""; run "$2" 0; }
novoice() { # <label>: no warning about who did the work, and the fields' two pass lines are there
  if grep -q 'says who did the work' "$FX/out" "$FX/summary"; then no "$1: it warned about who did the work" "$FX/out" "$FX/summary"
  else quiet "$1"; fi
}
for p in "implementing session" "coordinating session" "merging session" "for the owner, who" "delegated the choice"; do
  voice "Here $p appears in the text." "\"$p\": the job passes"
  if grep -qF "::warning::not yet confirmed: PR description says who did the work (\"$p\")" "$FX/out" \
    && grep -qF -- "- not yet confirmed: PR description says who did the work (\"$p\")" "$FX/summary" \
    && grep -qF 'issue-tracker.md#what-a-record-has-to-carry' "$FX/out"; then ok "... with one warning naming \"$p\" and where the rule is"
  else no "no warning names \"$p\"" "$FX/out" "$FX/summary"; fi
done
voice "The implementing session ran the tests." "the issue's example sentence"
grep -qF 'Write instead the fact ("run before the pull request")' "$FX/out" \
  && ok "... and it says what to write instead" || no "the warning does not say what to write instead" "$FX/out"
[ "$(grep -c '::warning::.*says who did the work' "$FX/out")" = 1 ] && ok "... once, not once per line" || no "not one warning" "$FX/out"
voice "The Implementing"$'\n'"Session ran it, and the implementing session said so." "a phrase over a line break, in another case, twice"
[ "$(grep -c '::warning::not yet confirmed: PR description says who did the work ("implementing session")' "$FX/out")" = 1 ] \
  && ok "... one warning for the phrase, read across the line break" || no "the phrase over a line break" "$FX/out"
voice "Decided 2026-12-08: the check stays advisory." "a dated decision with no actor"
novoice "Decided 2026-12-08: …"
voice "A trading session closes at 16:00; a Claude Code session never shares a checkout with another session." "\"session\" as a product term and in a rule"
novoice "session as a product term"
voice "The process worker drains the queue; the agent stops at the commit." "a process worker and a rule sentence"
novoice "a process worker, the agent in a rule"
voice "Labelled ready-for-agent; CLAUDE.md and AGENTS.md say so, as the owner asked in the issue." "a label, file names and \"the owner\""
novoice "ready-for-agent, CLAUDE.md, AGENTS.md"
voice "The rule names \`implementing session\` as a phrase to avoid."$'\n\n```\nthe coordinating session\n```' "inside a code span and a fenced block"
novoice "a phrase in code"
voice "<!-- the implementing session -->Nothing else." "inside an HTML comment"
novoice "a phrase in an HTML comment"
setup "$dependabot Ran by the implementing session." ""
AUTHOR_TYPE=Bot run "a bot's description is read for it too, and passes" 0 'not yet confirmed: PR description says who did the work ("implementing session")'

echo "-- a home path in the title, the description or a commit message (#1396)"
# home <label> <want exit> <title> <description> [commit message]...: the step
# on a public repository's pull request; PRIVATE, FETCH and TOTAL override.
home_fx() { # <title> <description> [commit message]...
  setup "x" ""
  local t="$1" b="$2" c='[]' m k=0; shift 2
  for m in "$@"; do k=$((k + 1)); c="$(jq -c --arg m "$m" --arg sha "$(printf '%040d' "$k")" '. + [{sha: $sha, commit: {message: $m}}]' <<<"$c")"; done
  printf '%s' "$c" >"$FX/commits.json"
  jq -n --arg t "$t" --arg b "$b" --argjson n "${TOTAL:-$k}" '{title: $t, body: $b, commits: $n}' >"$FX/pull.json"
}
home_run() { # <label> <want exit> [the output has this]
  local rc
  PATH="$work/bin:$PATH" RUNNER_TEMP="$FX/temp" REPO=coolbress/plinth GH_TOKEN=x PLINTH_SHA="$SHA" PRIVATE="${PRIVATE-false}" \
    GITHUB_STEP_SUMMARY="$FX/summary" bash "$work/home.sh" >"$FX/out" 2>&1; rc=$?
  if [ "$rc" != "$2" ]; then no "$1: exit $rc, want $2" "$FX/out"
  elif [ -n "${3:-}" ] && ! grep -qF -- "$3" "$FX/out"; then no "$1: no \"$3\" in the output" "$FX/out"
  elif grep -qiE 'jane|Users|/home/' "$FX/out" "$FX/summary"; then no "$1: the path was printed" "$FX/out" "$FX/summary"
  else ok "$1"; fi
}
home() { local l="$1" r="$2"; shift 2; home_fx "$@"; home_run "$l" "$r"; }
# The paths are put together here, so no account's path stands in this file.
mac='/Users'/jane/app; lin='/home'/jane/app; win='C:\Users'\\jane\\app
for p in "$mac" "$lin" "$win" "C:/Users/jane/app" 'C:\\Users\\jane\\app' 'C:\Users\Jane Doe\app' "file://$mac" "(\`$lin\`)" "$mac and \`~/app\`"; do
  l="$(sed 's/[Jj]ane/<name>/g' <<<"$p")"
  home_fx "fix: read $p" "Fine." "fix: x"; home_run "$l in the title fails" 1 "a home path with an account name is in the PR title"
  home_fx "fix: x" "One."$'\n\n'"Ran in $p." "fix: x"; home_run "$l in the description fails, its line named" 1 "a home path with an account name is in the description, line 3"
  home_fx "fix: x" "Fine." "fix: x" "fix: y"$'\n\n'"Ran in $p."; home_run "$l in the second commit's message fails, commit and line named" 1 \
    "a home path with an account name is in the message of commit 000000000000, line 3"
done
home_fx "fix: x" "Ran in $mac." "fix: x"; home_run "the description alone: the next step edits it" 1 "next: edit the description: write ~/... in place of the home folder"
home_fx "fix: $lin" "Ran in $mac." "fix: x"; home_run "the title and the description: the next step names both" 1 "next: edit the PR title and the description: write ~/..."
grep -qF 'is in the PR title, and 1 more' "$FX/out" && [ "$(grep -c '^a home path is in ' "$FX/out")" = 2 ] && [ "$(grep -c '^::error' "$FX/out")" = 1 ] \
  && ok "... two places listed, one annotation" || no "the two places or the one annotation" "$FX/out"
home_fx "fix: x" "Ran in $mac." "fix: $lin"; home_run "a commit message too: the next step is a new branch and pull request" 1 \
  "next: a new commit does not remove it: put the change on a new branch with a reworded message, open a new pull request and close this one"
home_fx "fix: x" $'```\n'"$mac"$'\n```' "fix: x"; home_run "a real name in a fenced block still fails" 1 "the description, line 2"
home_fx "fix: x" $'One.\r\n\r\n'"$mac" "fix: x"; home_run "GitHub's CRLF line ends: the same line number" 1 "the description, line 3"
examples=$'/Users/<you>/app\n/home/user/app\n/home/runner/work\n/home/ubuntu/x\n/home/you/my-app\n/Users/$USER/x\n/Users/Shared/x\n/Users/.../x\nC:\\Users\\<name>\\x\nC:\\Users\\Public\\x\nC:\\Users\\%USERNAME%\\x\nC:\\Users\\Public, see docs/a.md\nC:\\Users\\you and src/app'
for at in title description commit fence; do
  case "$at" in
    title) home_fx "fix: ${examples//$'\n'/ }" "x" "x" ;;
    description) home_fx "fix: x" "$examples" "x" ;;
    commit) home_fx "fix: x" "x" "$examples" ;;
    fence) home_fx "fix: x" $'```\n'"$examples"$'\n```' "x" ;;
  esac
  home_run2() { PATH="$work/bin:$PATH" RUNNER_TEMP="$FX/temp" REPO=coolbress/plinth GH_TOKEN=x PRIVATE=false GITHUB_STEP_SUMMARY="$FX/summary" bash "$work/home.sh" >"$FX/out" 2>&1; }
  if home_run2 && grep -q '^pass: PR home paths, none' "$FX/out"; then ok "documented examples pass in: $at"; else no "documented examples in: $at" "$FX/out"; fi
done
home "a path after ~/, which names no account, passes" 0 "fix: ~/app" $'In `~/projects/app` and ~/.claude/settings.json.' "fix: ~/app"
home "a URL's /home/ and a path with no name below it pass" 0 "fix: x" "See https://example.com/home/jan/x, /home/ and GET /home/stats." "x"
home "an empty description (null) and no commit pass" 0 "fix: x" ""
jq '.body = null' "$FX/pull.json" >"$FX/p" && mv "$FX/p" "$FX/pull.json"; home_run "a null description passes" 0 "pass: PR home paths, none"
PRIVATE=true; home_fx "fix: $mac" "$mac" "$mac"; home_run "a private repository passes, saying it did not look" 0 "pass: PR home paths, not read (a private repository"
[ -s "$FX/calls" ] && no "a private repository was read" "$FX/calls" || ok "... and GitHub is asked nothing"
PRIVATE=""; home_fx "fix: x" "$mac" "x"; home_run "a visibility the event does not give is read as public" 1
unset PRIVATE
home_fx "fix: x" "$mac" "x"; export PR=""; home_run "a push passes" 0
[ -s "$FX/out" ] || [ -s "$FX/calls" ] && no "a push: the step printed or asked something" "$FX/out" "$FX/calls" || ok "... printing nothing, asking nothing"
home_fx "fix: x" "x" "x"; export FETCH=failure; home_run "a failed fetch: not yet confirmed, the step above is the red one" 0 "not yet confirmed: no home path in the PR"
grep -q '^::\|^pass:' "$FX/out" && no "a failed fetch: an annotation or a pass" "$FX/out" || ok "... with no annotation and no pass"
for f in pull commits; do
  home_fx "fix: x" "x" "x"; echo 1 >"$FX/${f}_rc"; home_run "GitHub's $f call fails: the step fails" 1 "fail: PR home paths, the title, the description and the commit messages could not be read"
  home_fx "fix: x" "x" "x"; echo '{"message": "x"' >"$FX/$f.json"; home_run "GitHub's $f answer is not JSON: the step fails" 1 "next: re-run this job"
done
home_fx "fix: x" "x" "x"; echo 'raise SystemExit("boom")' >"$FX/temp/plinth-closing/home-paths.py"; home_run "a crashed script: the step fails" 1 "could not be read"
home_fx "fix: x" "x" "fix: x" "fix: $mac"; jq -c '.[0:1], .[1:2]' "$FX/commits.json" >"$FX/c" && mv "$FX/c" "$FX/commits.json"
home_run "commits in two pages: the second is read" 1 "the message of commit 000000000000"
TOTAL=251; home_fx "fix: x" "x" "x"; home_run "commits GitHub did not list are said, not passed" 0 "not yet confirmed: no home path in every commit message. Why: GitHub listed 1 of 251 commits."
grep -q '^pass:' "$FX/out" && no "... with a pass line" "$FX/out" || ok "... with no pass line"; unset TOTAL
grep -qF 'PRIVATE: ${{ github.event.repository.private }}' "$work/home.sh.step" && grep -qF 'if: ${{ !cancelled() }}' "$work/home.sh.step" && grep -qF 'FETCH: ${{ steps.fetch-closing.outcome }}' "$work/home.sh.step" \
  && ok "the step runs after a red one, and reads the visibility and the fetch's outcome" || no "the home path step's if: or env" "$work/home.sh.step"
grep -qF "/coolbress/plinth/$SHA/scripts/home-paths.py" "$FX/curl" && ok "home-paths.py is fetched at the workflow's own commit" || no "home-paths.py is not fetched at $SHA" "$FX/curl"
if python3 - "$root" <<'PY'
import re, sys
def names(path):
    text = open(f"{sys.argv[1]}/{path}", encoding="utf-8").read()
    return eval(re.search(r"^NOT_A_PERSON = (\{.*?\"<name>\"\})", text, re.M | re.S).group(1))
sys.exit(names("scripts/home-paths.py") != names("scripts/records-check.py"))
PY
then ok "the example names are FC-R01's"; else no "home-paths.py's example names differ from records-check.py's"; fi

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
