#!/usr/bin/env bash
# scripts/floor-report.py, the short report /plinth:floor-check gives (#1105),
# against runs of the real checker and against documents built here:
#   - the first line is the verdict; at most five action rows, then "N more"
#     naming every other finding; no check id; one question, last;
#   - a finding that cannot be kept (it reaches others) comes first;
#   - what could not be read is neither counted nor a row;
#   - the facts #1105 leaves to the JSON, and the sandbox's lines, are not in
#     the report and are in --all (and --area machine for the sandbox);
#   - on a checkout shaped like plinth the report is at most 12 lines;
#   - a finding that cannot be kept is its own row, with its fix lines;
#   - the re-run note: written only on the default branch with a clean
#     tree, outside the repository, and compared by id (fixed, still
#     missing, new); `git status --porcelain` is empty after it;
#   - the standards view (#1116): Baseline controls by level, from the run's results.
# Offline: the checker runs with --no-network, the note under a temporary
# XDG_CACHE_HOME.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="$root/scripts/floor-check.py"
report="$root/scripts/floor-report.py"
work="$(mktemp -d)" || { echo "floor-report-cases: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
export XDG_CACHE_HOME="$work/cache"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        /'; return 0; }

# shape <description> <report text>: the rules every report keeps.
shape() {
  local what="$1" out="$2" rows last
  rows="$(grep -cE '^[0-9]+\. ' <<<"$out")"
  last="$(tail -1 <<<"$out")"
  if head -1 <<<"$out" | grep -qE '(to fix|to look at|nothing needs a look|nothing ranked here needs a look|stopped early).*Nothing was changed\.$' \
     && [ "$rows" -le 5 ] && ! grep -qE 'FC-[A-Z][0-9]' <<<"$out" \
     && [ "${last: -1}" = "?" ] && [ "$(grep -c '?$' <<<"$out")" = 1 ]
  then ok "$what: a verdict first, $rows action rows, no check id, one question last"
  else bad "$what: the report's shape is off" "$out"; fi
}

# ---- Runs of the real checker.
mkdir -p "$work/empty"
python3 "$checker" --root "$work/empty" --no-network --sandbox --plugins --credentials --format json > "$work/empty.json" 2>/dev/null
out="$(python3 "$report" --no-note "$work/empty.json")"
shape "an empty folder" "$out"
for f in CHANGELOG.md uv.lock .github/dependabot.yml; do
  if grep -qF -- "$f" <<<"$out"; then ok "an empty folder: the report names $f"; else bad "an empty folder: $f is not named" "$out"; fi
done
if grep -qE '^1\. I can do it in one pull request: ' <<<"$out" && [ "$(grep -c '^[0-9]*\.* *I can do it in one pull request' <<<"$out")" = 1 ] \
   && [ "$(grep -c 'as one pull request for you to approve?$' <<<"$out")" = 1 ]
then ok "an empty folder: every file item is one row, and the pull request is offered once"
else bad "an empty folder: the file items are not one row, or the pull request is offered more than once" "$out"; fi
# A GitHub checkout plinth did not make and has not adopted (#1106): the file items are
# offered through /plinth:adopt, the command as typed, since this skill stays read-only. One
# plinth made, one with an adoption record, and a folder that is no checkout keep the question.
adopt_q='Do you want the file items as one pull request, through `/plinth:adopt`, which shows the plan first and writes nothing before your yes?'
mkdir -p "$work/foreign" && git -C "$work/foreign" init -q
printf 'flask\n' > "$work/foreign/requirements.txt" && git -C "$work/foreign" add requirements.txt
python3 "$checker" --root "$work/foreign" --no-network --format json > "$work/foreign.json" 2>/dev/null
out="$(python3 "$report" --no-note "$work/foreign.json")"
if [ "$(tail -1 <<<"$out")" = "$adopt_q" ] && ! grep -qF 'Shall I prepare' <<<"$out"
then ok "a checkout plinth did not make: the last question names /plinth:adopt, and nothing offers to prepare it here"
else bad "a checkout plinth did not make: the last question" "$out"; fi
shape "a checkout plinth did not make" "$out"
# A run the person did not start in this turn (#1106): no question and no offer; the
# command the person can type instead, and nothing else after it.
adopt_cmd='The file items can be one pull request: type `/plinth:adopt` when you want it; it shows the plan first and writes nothing before your yes.'
out="$(python3 "$report" --no-note --unasked "$work/foreign.json")"
if [ "$(tail -1 <<<"$out")" = "$adopt_cmd" ] && ! grep -q '?$' <<<"$out" && ! grep -qF 'Shall I' <<<"$out"
then ok "--unasked, a checkout plinth did not make: the last line is the command to type, and no line asks"
else bad "--unasked, a checkout plinth did not make: a question, or no command" "$out"; fi
out="$(python3 "$report" --no-note --unasked "$work/empty.json")"
if [ "$(tail -1 <<<"$out")" = 'Next: type `/plinth:guide`; it names in plain words the one command to type next.' ] \
   && ! grep -q '?$' <<<"$out" && ! grep -qF '/plinth:adopt' <<<"$out" && grep -qE '^1\. I can do it in one pull request: ' <<<"$out"
then ok "--unasked, a folder with file items: the rows stay, the Next line is last, and no line asks"
else bad "--unasked, a folder with file items: a question, or the rows went" "$out"; fi
# No Python packaging metadata (FC-C30): tracked .py files alone make no adopt offer; the
# file items keep the question every other repository gets.
mkdir -p "$work/unpackaged" && git -C "$work/unpackaged" init -q
printf 'print(1)\n' > "$work/unpackaged/tool.py" && git -C "$work/unpackaged" add tool.py
python3 "$checker" --root "$work/unpackaged" --no-network --format json > "$work/unpackaged.json" 2>/dev/null
out="$(python3 "$report" --no-note "$work/unpackaged.json")"
if grep -q '"id": "FC-C30"' "$work/unpackaged.json" && ! grep -qF '/plinth:adopt' <<<"$out" \
   && [ "$(tail -1 <<<"$out")" = 'Shall I prepare the file items as one pull request for you to approve?' ]
then ok "a checkout plinth did not make, with no packaging metadata: no adopt offer"
else bad "a checkout with no packaging metadata: the adopt offer, or no question" "$out"; fi
shape "a checkout with no packaging metadata" "$out"
for kind in made adopted; do
  d="$work/foreign-$kind"; mkdir -p "$d" && git -C "$d" init -q
  case "$kind" in
    made) printf '_commit: v1.54.0\n_src_path: gh:coolbress/plinth-template\narchetype: cli\n' > "$d/.copier-answers.yml" ;;
    adopted) printf 'schema: 1\n' > "$d/.plinth-adoption.yml" ;;
  esac
  python3 "$checker" --root "$d" --no-network --format json > "$d.json" 2>/dev/null
  out="$(python3 "$report" --no-note "$d.json")"
  if ! grep -qF '/plinth:adopt' <<<"$out" && [ "${out: -1}" = "?" ]
  then ok "a checkout plinth $kind: no /plinth:adopt, the question as before"
  else bad "a checkout plinth $kind: /plinth:adopt named" "$out"; fi
done
# A checkout with no Python packaging metadata (#1106): the packaging items are
# said not to apply for that reason, never for the repository's language.
mkdir -p "$work/bare/scripts"; echo 'print(1)' > "$work/bare/scripts/t.py"
git -C "$work/bare" init -q && git -C "$work/bare" add -A
python3 "$checker" --root "$work/bare" --no-network --format json > "$work/bare.json" 2>/dev/null
out="$(python3 "$report" --no-note "$work/bare.json")"
if grep -qF "the packaging items, which do not apply: no Python packaging metadata was found" <<<"$out" \
   && ! grep -qF "this repository's language" <<<"$out" && ! grep -qF "uv.lock" <<<"$out"
then ok "no packaging metadata: the report says why the packaging items do not apply, not the language"
else bad "no packaging metadata: the report's not-applicable line" "$out"; fi
# What this machine prints differs (a runner has no plugins installed): the
# real run is held only to leaving these out; a document built below holds
# every one of them, in --all and not in the report.
for s in 'sandbox not verified' 'SSH keys not verified' 'not read either' 'no other credential found' 'no production database URL found' 'from another marketplace' "at the plinth marketplace's pin" 'no archetype'; do
  if grep -qF -- "$s" <<<"$out"; then bad "an empty folder: \"$s\" is in the report; it belongs in the JSON" "$out"
  else ok "an empty folder: \"$s\" is not in the report"; fi
done
if python3 "$report" --area machine "$work/empty.json" | grep -qF '  off: '; then ok "the sandbox's lines print with --area machine"
else bad "the sandbox's lines do not print with --area machine"; fi
if python3 "$report" --all "$work/empty.json" | grep -qE '^  (FAIL|INFO|SKIP) '; then ok "--all prints the results as the checker's lines"
else bad "--all does not print the results as lines"; fi

# A checkout shaped like plinth: this one.
python3 "$checker" --root "$root" --no-network --format json > "$work/plinth.json" 2>/dev/null
out="$(python3 "$report" --no-note "$work/plinth.json")"
shape "plinth's own checkout" "$out"
n="$(wc -l <<<"$out" | tr -d ' ')"
if [ "$n" -le 12 ]; then ok "plinth's own checkout: the report is $n lines (at most 12)"
else bad "plinth's own checkout: the report is $n lines, more than 12" "$out"; fi
if python3 "$report" --all "$work/plinth.json" | grep -q '^  PASS '; then ok "--all prints the PASS lines"
else bad "--all prints no PASS line"; fi

# ---- Documents built here, from a real one's shape.
# doc <name> <python: edits to d, a document of no results>: writes $work/<name>.json
doc() {
  python3 - "$work/plinth.json" "$work/$1.json" "$2" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["results"], d["not_evaluated"], d["crashed"], d["repo"] = [], [], None, "o/r"
def r(i, state, msg, *, key="bad", handoff="person", keepable=True, ci=True, area="wall", reason=None, here=False, reader=None, name=None, lifecycle="stable"):
    d["results"].append({"id": i, "state": state, "shown": {"pass": "PASS", "fail": "FAIL", "warn": "WARN", "unknown": "SKIP",
                         "review": "INFO", "info": "INFO", "not_applicable": "N/A"}[state], "message": msg,
                         "reason": reason, "cannot_be_read_here": here, "reader": reader, "key": key, "area": area,
                         "name": name or f"check {i[3:]}", "handoff": handoff, "fix": "x", "keepable": keepable,
                         "lifecycle": lifecycle, "view": "report", "ci_visible": ci})
exec(sys.argv[3])
n = {s: sum(x["state"] == s for x in d["results"]) for s in ("pass", "fail", "warn", "unknown", "review", "not_applicable", "info")}
d["summary"] = {**n, "cannot_be_read_here": sum(x["cannot_be_read_here"] for x in d["results"])}
d["exit"] = 1 if n["fail"] else 0
json.dump(d, open(sys.argv[2], "w"))
PY
}

# One result for each fact #1105 leaves to the JSON, as the checker words it.
doc facts '
r("FC-G10", "unknown", "SSH keys not verified here: GitHub settings say which keys push", key="github", area="machine", reason="cannot be read here", here=True)
r("FC-G10", "info", "  not read either: a program named by GIT_ASKPASS", key="askpass", area="machine")
r("FC-G06", "info", "gh stores 1 account for github.com: x; no other credential found by these rules", key="none", area="machine")
r("FC-G07", "info", "git asks only gh for github.com; no other credential found by these rules", key="none", area="machine")
r("FC-G09", "info", "no github.com login in ~/.netrc; no other credential found by these rules", key="none", area="machine")
r("FC-G11", "info", "no production database URL found in this environment", key="none", area="machine")
r("FC-G02", "info", "at the plinth marketplace'"'"'s pin: plinth@plinth (user)", key="current", area="machine")
r("FC-G02", "info", "plugins from another marketplace, outside what plinth compares: x@y", key="other", area="machine")
r("FC-E06", "info", "wall expectation: checks [], merge methods [squash]", key="expect")
r("FC-E30", "pass", "the repository has a description", key="good")
r("FC-E07", "info", "the wall is checked on main, the repository'"'"'s default branch", key="where")
r("FC-C03", "unknown", "no archetype (no .copier-answers.yml, no --archetype); conditional items skipped", key="none", area="project", reason="no archetype")
r("FC-C26", "pass", "JSON logs: static hint in src/app.py (structlog)", key="good", area="project")
r("FC-A11", "info", "a local ISSUE_TEMPLATE replaces the owner'"'"'s shared set", key="info", area="files")
r("FC-A01", "fail", "LICENSE missing or empty", area="files", handoff="agent")
'
out="$(python3 "$report" --no-note "$work/facts.json")"
all="$(python3 "$report" --all "$work/facts.json")"
for s in 'SSH keys not verified' 'not read either' 'no other credential found' 'no production database URL found' "at the plinth marketplace's pin" 'from another marketplace' 'wall expectation' 'the repository has a description' 'the wall is checked on' 'no archetype' 'JSON logs: static hint' 'a local ISSUE_TEMPLATE'; do
  if grep -qF -- "$s" <<<"$out"; then bad "\"$s\" is in the report; it belongs in the JSON" "$out"
  elif grep -qF -- "$s" <<<"$all"; then ok "\"$s\" is in --all, not in the report"
  else bad "\"$s\" is in neither the report nor --all" "$all"; fi
done

# The merge line: guidance or a boundary for the agent's login, on its own line.
doc guidance '
r("FC-E26", "info", "the merge: guidance. This login is the repository'"'"'s admin, and GitHub lets the admin merge, so an agent working under it can merge too; it is asked to wait for your word", key="admin")
'
doc boundary '
r("FC-E26", "pass", "the merge: boundary. This login is not the repository'"'"'s admin and the merge ruleset stands on main, so GitHub refuses its merge; you merge", key="stands")
'
for k in guidance boundary; do
  out="$(python3 "$report" --no-note "$work/$k.json")"
  if grep -qE "^The merge: $k\. " <<<"$out" && ! grep -qE '^[0-9]+\. ' <<<"$out"; then ok "the merge as $k: said on its own line, not as an action row"
  else bad "the merge as $k is not said on its own line" "$out"; fi
  shape "the merge as $k" "$out"
done

# What .plinth-adoption.yml holds off (#1112): one line each, on any machine, not counted.
doc adopted '
r("FC-E12", "info", "the wall: later, after the first green run on main (until 2026-12-01, .plinth-adoption.yml'"'"'s wall_due)", key="later", handoff="admin")
r("FC-A06", "info", "kept by choice (deliberately-different): CONTRIBUTING.md has no run or PR instructions", area="files", name="CONTRIBUTING.md says how to run the checks and open a pull request")
d["results"][-1]["kept"] = {"reason": "deliberately-different", "why": "our own guide", "path": "CONTRIBUTING.md", "until": None, "was": "fail"}
'
out="$(python3 "$report" --no-note "$work/adopted.json")"
if grep -qxF "The wall: later, after the first green run on main (until 2026-12-01, .plinth-adoption.yml's wall_due)." <<<"$out" \
   && grep -qxF "Kept by you in .plinth-adoption.yml, not counted: CONTRIBUTING.md says how to run the checks and open a pull request (deliberately-different)." <<<"$out" \
   && ! grep -qE '^[0-9]+\. ' <<<"$out" && head -1 <<<"$out" | grep -q "^No check failed"
then ok "a kept finding and a wall held off are one line each, not rows, and not counted"
else bad "the kept line or the wall held off is not said as one line" "$out"; fi
shape "a record that keeps a finding" "$out"

doc many '
for k in range(1, 9):
    r(f"FC-E{k:02d}", "warn" if k % 2 else "fail", f"finding {k}")
r("FC-E20", "warn", "it reaches others", keepable=False)
'
out="$(python3 "$report" --no-note "$work/many.json")"
shape "nine findings" "$out"
if [ "$(grep -cE '^[0-9]+\. ' <<<"$out")" = 5 ] && grep -qE '^4 more: ' <<<"$out"; then ok "nine findings: five rows, then \"4 more\""
else bad "nine findings: not five rows and \"4 more\"" "$out"; fi
missing=""
for k in 1 2 3 4 5 6 7 8; do grep -qF "finding $k" <<<"$out" || grep -qF "check E0$k" <<<"$out" || missing="$missing $k"; done
if [ -z "$missing" ]; then ok "nine findings: each is in a row or named in \"more\""; else bad "nine findings: not named:$missing" "$out"; fi
if grep -qE '^1\. .*it reaches others' <<<"$out"; then ok "a finding that cannot be kept is the first row"
else bad "a finding that cannot be kept is not the first row" "$out"; fi

# #1117: a line of this machine's or of an experimental check is no action row
# unless it cannot be kept; it still prints with --area machine and --all, and
# a stable WARN is never ranked below one.
doc aside '
r("FC-G02", "warn", "plugin behind its pin", area="machine", ci=False, name="plugins at their pins")
r("FC-A30", "warn", "notebook keeps its outputs", area="files", ci=False, lifecycle="experimental", name="no notebook keeps its outputs")
r("FC-A05", "warn", "a stable warning", area="files")
'
out="$(python3 "$report" --no-note "$work/aside.json")"
if [ "$(grep -cE '^[0-9]+\. ' <<<"$out")" = 1 ] && grep -qE '^1\. .*a stable warning' <<<"$out" \
   && ! grep -qE '^[0-9]+\. .*(behind its pin|keeps its outputs)' <<<"$out" \
   && grep -qxF 'Not ranked here: 2 to look at on this machine or from checks still being measured (plugins at their pins; no notebook keeps its outputs); `floor-check machine` and "show everything" print them.' <<<"$out" \
   && head -1 <<<"$out" | grep -q '^No check failed in what was read; 1 thing to look at\.'
then ok "a machine WARN and an experimental WARN are no action rows; one line names them and where they print"
else bad "a machine or experimental WARN took a row, or the line naming them is wrong" "$out"; fi
shape "a machine and an experimental WARN beside a stable one" "$out"
if python3 "$report" --area machine "$work/aside.json" | grep -qF 'WARN  plugin behind its pin' \
   && python3 "$report" --all "$work/aside.json" | grep -qF 'WARN  notebook keeps its outputs'
then ok "the machine WARN prints with --area machine, the experimental one with --all"
else bad "a WARN left out of the rows does not print with --area machine or --all"; fi
doc asidekept '
r("FC-A29", "warn", "tracked secret file", area="files", ci=False, lifecycle="experimental", keepable=False)
r("FC-G11", "warn", "production database URL", area="machine", ci=False, keepable=False)
r("FC-A05", "warn", "a stable warning", area="files")
'
out="$(python3 "$report" --no-note "$work/asidekept.json")"
if grep -qE '^1\. .*a stable warning' <<<"$out" && grep -qE '^[23]\. .*tracked secret file' <<<"$out" \
   && grep -qE '^[23]\. .*production database URL' <<<"$out" && ! grep -q '^Not ranked here' <<<"$out"
then ok "an experimental or machine WARN that cannot be kept keeps a row, below the stable WARN"
else bad "an unkeepable experimental or machine WARN lost its row, or ranks above a stable WARN" "$out"; fi
doc asideonly '
r("FC-G02", "warn", "plugin behind its pin", area="machine", ci=False, name="plugins at their pins")
'
out="$(python3 "$report" --no-note "$work/asideonly.json")"
if ! grep -qE '^[0-9]+\. ' <<<"$out" && grep -qxF 'Not ranked here: 1 to look at on this machine or from checks still being measured (plugins at their pins); `floor-check machine` prints them.' <<<"$out" \
   && head -1 <<<"$out" | grep -qxF 'No check failed in what was read, and nothing ranked here needs a look. Nothing was changed.'
then ok "a machine WARN alone: no row, one line pointing at floor-check machine"
else bad "a machine WARN alone took a row or lost its line" "$out"; fi
shape "a machine WARN alone" "$out"

doc unread '
r("FC-E01", "unknown", "wall not checked (offline)", reason="--no-network")
r("FC-E09", "unknown", "push protection not verified", reason="cannot be read here", here=True)
r("FC-A01", "pass", "LICENSE present", key="good", area="files")
'
out="$(python3 "$report" --no-note "$work/unread.json")"
shape "only unread items" "$out"
if head -1 <<<"$out" | grep -qF 'No check failed' && ! grep -qE '^[0-9]+\. ' <<<"$out" && grep -qF 'these are not failures' <<<"$out"
then ok "what could not be read is not counted, is no row, and is said not to be a failure"
else bad "what could not be read was counted or made a row" "$out"; fi

doc crashed 'd["crashed"] = {"after": None, "error": "PermissionError"}'
out="$(python3 "$report" --no-note "$work/crashed.json")"
shape "a run that stopped" "$out"
if printf '' | python3 "$report" --no-note >/dev/null; [ $? = 2 ]; then ok "no document on stdin (a usage error): exit 2"
else bad "no document on stdin did not exit 2"; fi

# A tracked secret cannot be kept: its row is its own, with the line saying
# that removing the file does not undo a value that was ever real.
dot="$work/dotenv"
git init -q -b main "$dot" && printf 'KEY=x\n' > "$dot/.env" && git -C "$dot" add .env \
  && git -C "$dot" -c user.email=t@t -c user.name=t commit -q -m init
python3 "$checker" --root "$dot" --no-network --format json > "$work/dotenv.json" 2>/dev/null
out="$(python3 "$report" --no-note "$work/dotenv.json")"
if grep -A3 -E '^1\. .*tracked dotenv' <<<"$out" | grep -qF 'rotated'; then ok "a tracked .env: the first row, with its line that a real value is rotated"
else bad "a tracked .env is not the first row with its rotation line" "$out"; fi

doc review '
r("FC-E09", "review", "push protection not read with this token", reader="/plinth:floor-check with an admin login")
r("FC-E21", "unknown", "CodeQL rule not verified", reason="cannot be read here", here=True)
r("FC-E07", "info", "the wall is checked on trunk, the repository'"'"'s default branch", key="where")
r("FC-E13", "fail", "no rules govern trunk: the wall is down", keepable=False, handoff="admin")
r("FC-C05", "not_applicable", "the Python items: does not apply", key="js", area="project")
'
out="$(python3 "$report" --no-note "$work/review.json" 2>&1)"
shape "a review, a read no change clears, an N/A and a wall row" "$out"
if grep -qF 'a run of /plinth:floor-check with an admin login' <<<"$out"; then ok "a review names who reads it"; else bad "a review does not name who reads it" "$out"; fi
if grep -qF "ci / lint" <<<"$out"; then ok "a read no change here clears names what stands in for it"; else bad "no stand-in named" "$out"; fi
if grep -qE '^1\. .*\(the wall is read on trunk\)' <<<"$out"; then ok "the wall row names the branch it was read on"; else bad "the wall row does not name its branch" "$out"; fi
if grep -qF 'plinth has no checks for' <<<"$out"; then ok "N/A items: the report says plinth has no checks for the language"; else bad "N/A items are in no line" "$out"; fi

# ---- The re-run note.
repo="$work/repo"
git init -q -b main "$repo" && git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
where='r("FC-E07", "info", "the wall is checked on main, the repository'"'"'s default branch", key="where")'
doc before "$where"'
r("FC-A01", "fail", "LICENSE missing or empty", area="files", handoff="agent")
r("FC-A02", "fail", "README.md missing or empty", area="files", handoff="agent")
'
doc after "$where"'
r("FC-A02", "fail", "README.md missing or empty", area="files", handoff="agent")
r("FC-A03", "fail", "CHANGELOG.md missing or empty", area="files", handoff="agent")
'
note="$XDG_CACHE_HOME/plinth/github-o-r/floor.json"
python3 "$report" --root "$repo" "$work/before.json" > "$work/out1"
if [ -f "$note" ] && ! grep -q '^Since the last run' "$work/out1"; then ok "a first run on the default branch, clean: the note is written, nothing to compare"
else bad "a first run did not write the note, or compared with nothing" "$(cat "$work/out1")"; fi
ver="$(sed -nE 's/^ *"version": *"([^"]+)".*/\1/p' "$root/.claude-plugin/plugin.json" | head -1)"
if python3 -c 'import json,sys; sys.exit(json.load(open(sys.argv[1])).get("plinth") != sys.argv[2])' "$note" "$ver"
then ok "the note records the plinth version it ran on, which /plinth:guide compares (#1113)"
else bad "the note does not record plinth $ver" "$(cat "$note")"; fi
out="$(python3 "$report" --root "$repo" "$work/after.json")"
if grep -qF '1 fixed, 1 still missing, 1 new.' <<<"$out"; then ok "the run after: 1 fixed, 1 still missing, 1 new, by id"
else bad "the run after does not count by id" "$out"; fi
if [ -z "$(git -C "$repo" status --porcelain)" ]; then ok "git status --porcelain is empty after both runs"
else bad "the runs changed the repository" "$(git -C "$repo" status --porcelain)"; fi
shape "a re-run" "$out"

# The records stay out of the note: a run with a narrower --since window, or the
# default run with none, never counts a record finding as fixed (#1317 review).
rc="$work/rc"; mkdir -p "$rc"
doc recfull "$where"'
r("FC-A03", "fail", "CHANGELOG.md missing or empty", area="files", handoff="agent")
r("FC-R01", "warn", "home-path: 1 record", key="line", area="records", handoff="agent")
'
doc recnarrow "$where"'
r("FC-A03", "fail", "CHANGELOG.md missing or empty", area="files", handoff="agent")
r("FC-R01", "pass", "home-path: 0 records", key="line", area="records", handoff="agent")
'
XDG_CACHE_HOME="$rc" python3 "$report" --root "$repo" "$work/recfull.json" >/dev/null
out="$(XDG_CACHE_HOME="$rc" python3 "$report" --root "$repo" "$work/recnarrow.json")"
if grep -qF '0 fixed, 1 still missing, 0 new.' <<<"$out" && ! grep -q 'FC-R01' "$rc/plinth/github-o-r/floor.json"
then ok "a record finding is never kept in the note, so a narrower run does not count it fixed"
else bad "a record finding went into the note or was counted fixed" "$out"$'\n'"$(cat "$rc/plinth/github-o-r/floor.json")"; fi

# A finding the next run cannot read is neither fixed nor dropped from the note.
doc offline "$where"'
r("FC-A02", "unknown", "README.md not verified", area="files", handoff="agent", reason="--no-network")
r("FC-A03", "fail", "CHANGELOG.md missing or empty", area="files", handoff="agent")
'
out="$(python3 "$report" --root "$repo" "$work/offline.json")"
if grep -qF '0 fixed, 1 still missing, 0 new; 1 not read this time, so not counted.' <<<"$out" && grep -qF '"FC-A02"' "$note"
then ok "a finding not read this time is not counted as fixed, and the note keeps it"
else bad "a finding not read this time was counted as fixed, or the note lost it" "$out"$'\n'"$(cat "$note")"; fi
# A wall failure, then a run offline: the checker emits the wall's one SKIP
# and evaluates none of its checks, so they are in not_evaluated. They are
# not fixed, and the note keeps them.
doc wallfail "$where"'
r("FC-E13", "fail", "no rules govern main: the wall is down", keepable=False, handoff="admin")
'
python3 "$report" --root "$repo" "$work/wallfail.json" >/dev/null
python3 "$checker" --root "$repo" --no-network --repo o/r --format json > "$work/offline-real.json" 2>/dev/null
if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(not any(n["id"]=="FC-E13" for n in d["not_evaluated"]))' "$work/offline-real.json"
then ok "the real checker offline lists the wall's checks as not evaluated"
else bad "the real checker offline did not list FC-E13 as not evaluated: the next case reads nothing"; fi
out="$(python3 "$report" --root "$repo" "$work/offline-real.json")"
if grep -qE '^Since the last run .*: 0 fixed, 0 still missing, [0-9]+ new; 1 not read this time, so not counted\.$' <<<"$out"
then ok "a wall failure the next run did not evaluate is not counted as fixed"
else bad "a wall failure the next run did not evaluate was counted as fixed" "$out"; fi
doc walloff "$where"'
d["not_evaluated"] = [{"id": "FC-E13", "name": "check E13", "area": "wall"}]
'
python3 "$report" --root "$repo" "$work/wallfail.json" >/dev/null
python3 "$report" --root "$repo" "$work/walloff.json" >/dev/null
if grep -qF '"FC-E13"' "$note"; then ok "the note written after a run that did not evaluate it keeps the wall failure"
else bad "the note lost a finding its run did not evaluate" "$(cat "$note")"; fi

doc crashrun "$where"'
d["crashed"] = {"after": None, "error": "OSError"}
'
out="$(python3 "$report" --root "$repo" "$work/crashrun.json")"
if ! grep -q '^Since the last run' <<<"$out"; then ok "a run that stopped early says nothing about what changed"
else bad "a run that stopped early compared with the last one" "$out"; fi

# The note is written only from the default branch with a clean tree.
cp "$note" "$work/note.kept"
touch "$repo/new-file"
python3 "$report" --root "$repo" "$work/before.json" >/dev/null
if cmp -s "$note" "$work/note.kept"; then ok "a working tree with changes: the note is not written"
else bad "a working tree with changes wrote the note"; fi
rm "$repo/new-file"; git -C "$repo" switch -q -c other
python3 "$report" --root "$repo" "$work/before.json" >/dev/null
if cmp -s "$note" "$work/note.kept"; then ok "another branch: the note is not written"
else bad "another branch wrote the note"; fi
git -C "$repo" switch -q main
python3 "$report" --root "$repo" --no-note "$work/before.json" >/dev/null
if cmp -s "$note" "$work/note.kept"; then ok "--no-note: the note is not written"
else bad "--no-note wrote the note"; fi
python3 "$report" --root "$repo" "$work/empty.json" >/dev/null
if [ "$(find "$XDG_CACHE_HOME/plinth" -name floor.json | wc -l | tr -d ' ')" = 1 ]; then ok "a run with no repository name writes no note"
else bad "a run with no repository name wrote a note" "$(find "$XDG_CACHE_HOME/plinth" -name floor.json)"; fi

# The records are read only by `floor-check records` (#1108): a run without
# them names that in what was not checked, and a run with them does not.
doc norecords 'r("FC-A01", "fail", "LICENSE missing or empty", area="files", handoff="agent")'
doc withrecords 'r("FC-A01", "fail", "LICENSE missing or empty", area="files", handoff="agent")
r("FC-R00", "info", "judged: 1 issues and 1 pull requests", key="line", area="records", handoff="agent")'
if python3 "$report" --no-note "$work/norecords.json" | grep -q '^Not checked, and not a problem: .*the issue and pull-request records (`floor-check records` reads them, in minutes)' \
   && ! python3 "$report" --no-note "$work/withrecords.json" | grep -q 'floor-check records` reads them'; then
  ok "a run without the records names floor-check records in what was not checked, a run with them does not"
else bad "the records line in what was not checked"; fi

# ---- #1225: four corrections from the review of #1215.
# Labels are not a file: with an empty labels fixture the run names every
# missing label, and the row that offers them keeps every command; the pull
# request row does not hold them.
mkdir -p "$work/lapi/repos/o/r" "$work/lempty"
# A repository the door made: elsewhere the labels are a suggestion (#1117).
printf '# answers\n' > "$work/lempty/.copier-answers.yml"
printf '{"default_branch":"main","private":false}' > "$work/lapi/repos/o/r.json"
printf '[]' > "$work/lapi/repos/o/r/labels?per_page=100.json"
FLOOR_CHECK_API_DIR="$work/lapi" python3 "$checker" --root "$work/lempty" --repo o/r --format json > "$work/labels.json" 2>/dev/null
out="$(python3 "$report" --no-note "$work/labels.json")"
want="$(python3 -c 'import json, sys; print(sum(r["id"] == "FC-E05" and r["state"] == "info" for r in json.load(open(sys.argv[1]))["results"]))' "$work/labels.json")"
if grep -qE '^[0-9]+\. I can do it now, on your word, with these commands: labels the door creates that are missing' <<<"$out" \
   && [ "$want" -gt 3 ] && [ "$(grep -c 'gh label create' <<<"$out")" = "$want" ] \
   && ! grep -E '^[0-9]+\. I can do it in one pull request' <<<"$out" | grep -q 'label' \
   && [ "$(tail -1 <<<"$out")" = "Shall I prepare the file items as one pull request for you to approve, and run the commands of the row that waits for your word?" ]
then ok "missing labels are their own row, not the pull request's, it keeps all $want commands, and the question asks for the word"
else bad "missing labels went into the pull request row or lost their commands ($want expected)" "$out"; fi
shape "a run with missing labels" "$out"
# A record finding is a live change too: an issue edited in place.
doc recordfix 'r("FC-R01", "warn", "home-path: a home path in a record", area="records", handoff="agent")
r("FC-A01", "fail", "LICENSE missing or empty", area="files", handoff="agent")'
out="$(python3 "$report" --no-note "$work/recordfix.json")"
if grep -qE '^[0-9]+\. I can do it now, on your word, with these commands: home-path' <<<"$out" \
   && ! grep -E '^[0-9]+\. I can do it in one pull request' <<<"$out" | grep -q 'home-path'
then ok "a record's fix is a live change, not in the pull request row"
else bad "a record's fix went into the pull request row" "$out"; fi
doc recordonly 'r("FC-R01", "warn", "home-path: a home path in a record", area="records", handoff="agent")'
out="$(python3 "$report" --no-note "$work/recordonly.json")"
if [ "$(tail -1 <<<"$out")" = "Shall I run the commands of the row that waits for your word?" ]
then ok "with only a row that waits for the word, the question asks for it"
else bad "with only a row that waits for the word, the question does not ask for it" "$out"; fi
# A row the report does not show (past the five) is not asked about.
doc livehidden 'for i in range(5):
    r(f"FC-E{20 + i}", "fail", f"wall rule {i} missing", handoff="admin", keepable=False)
r("FC-E05", "warn", "labels the door creates that are missing: bug", handoff="agent")
r("FC-E05", "info", "  gh label create bug --repo o/r", key="hint", handoff="agent")'
out="$(python3 "$report" --no-note "$work/livehidden.json")"
if ! grep -q "waits for your word" <<<"$out" && grep -q "^1 more: check E05" <<<"$out"
then ok "a row past the five is not asked about: the question asks only for what is shown"
else bad "the question asks for a row that is not shown" "$out"; fi
# The note's key keeps host, owner and repository apart, and floor-check's
# records state and the guide's note read write the same folder name.
if keys="$(python3 - "$report" "$checker" <<'PY'
import importlib.util, sys
def load(n, p):
    s = importlib.util.spec_from_file_location(n, p); m = importlib.util.module_from_spec(s); sys.argv = [n]; s.loader.exec_module(m); return m
rep_path, chk_path = sys.argv[1], sys.argv[2]
rep, chk = load("rep", rep_path), load("chk", chk_path)
paths = {r: rep.note_path({"host": "github", "repo": r}) for r in ("a-b/c", "a/b-c", "o/r", "a%2Db/c")}
assert len(set(paths.values())) == 4, paths
for r, p in paths.items():
    assert chk.records_state_path(r).parent.name == p.parent.name, (r, p)
print("\n".join(f"{r}\t{p.parent.name}" for r, p in paths.items()))
PY
)"; then ok "a-b/c and a/b-c get two notes, and floor-check's records state sits beside each"
else bad "the note's key is ambiguous, or the records state is elsewhere" "$keys"; fi
# The guide's note path, from its own lines in guide-state.sh, run in bash.
enc="$(grep -F 'o="${o//%/%25}"' "$root/scripts/guide-state.sh")"
while IFS=$'\t' read -r r name; do
  got="$(bash -c "repo_name=\"\$1\"; o=\"\${repo_name%%/*}\" n=\"\${repo_name#*/}\"; $enc; printf '%s' \"github-\$o-\$n\"" _ "$r")"
  if [ "$got" = "$name" ]; then ok "the guide reads $r's note at the same folder ($name)"
  else bad "the guide reads $r's note at $got, not $name"; fi
done <<<"$keys"
# --area counts only its area's results.
doc areacount 'r("FC-A01", "fail", "LICENSE missing or empty", area="files", handoff="agent")
r("FC-A02", "fail", "README.md missing or empty", area="files", handoff="agent")
r("FC-A03", "unknown", "CHANGELOG.md not read", area="files", reason="x")
r("FC-G01", "pass", "the sandbox is on", key="good", area="machine")'
out="$(python3 "$report" --area machine "$work/areacount.json")"
if [ "$(tail -1 <<<"$out")" = "-- 0 failed, 0 not verified in the area machine" ] \
   && [ "$(python3 "$report" --all "$work/areacount.json" | tail -1)" = "-- 2 failed, 1 not verified" ]
then ok "--area's last line counts only that area's results; --all counts the run's"
else bad "--area's last line counts the whole run" "$out"; fi
# --all and --area say first that the run stopped early.
doc crashedarea 'd["crashed"] = {"after": None, "error": "PermissionError"}
r("FC-A01", "fail", "LICENSE missing or empty", area="files", handoff="agent")'
for flag in --all "--area files"; do
  # shellcheck disable=SC2086
  out="$(python3 "$report" $flag "$work/crashedarea.json" 2>&1)"
  if head -1 <<<"$out" | grep -qF 'The check stopped early (PermissionError)'; then ok "$flag says first that the run stopped early"
  else bad "$flag does not say the run stopped early" "$out"; fi
done

# ---- The standards view (#1116): --standards [--level N] groups the run's results by OSPS Baseline control.
# has <description> <view text> <extended regex>...: every pattern matches a line.
has() {
  local what="$1" out="$2" p; shift 2
  for p in "$@"; do grep -qE -- "$p" <<<"$out" || { bad "$what: no line matches /$p/" "$out"; return 0; }; done
  ok "$what"
}
# lacks <description> <view text> <extended regex>...: no pattern matches a line.
lacks() {
  local what="$1" out="$2" p; shift 2
  for p in "$@"; do ! grep -qE -- "$p" <<<"$out" || { bad "$what: a line matches /$p/" "$out"; return 0; }; done
  ok "$what"
}
doc std '
d["private"] = True
r("FC-A32", "warn", "bin/tool is an ELF executable: a generated binary", area="files", lifecycle="experimental", key="found")
r("FC-A01", "pass", "LICENSE present: 1 file", area="files", key="good", name="LICENSE present")
r("FC-E15", "pass", "the default branch has a pull_request rule", key="good")
r("FC-E12", "fail", "no ruleset targets main", key="none")
r("FC-E13", "unknown", "the deletion rule not verified: an API error", key="unread", reason="an API error")
r("FC-C29", "not_applicable", "a private repository: an OSI licence is not asked of it", area="project", key="private", lifecycle="experimental")
r("FC-A33", "warn", "SECURITY.md gives no time to answer a report", area="files", lifecycle="experimental", key="none")
'
cache_before="$(find "$XDG_CACHE_HOME" -type f 2>/dev/null | sort)"
out="$(python3 "$report" --standards "$work/std.json")"; rc=$?
if [ "$rc" = 0 ] && head -1 <<<"$out" | grep -qE '^OSPS Baseline v2026\.08\.28, level 1 .*`/plinth:floor-check standards 2` or `/plinth:floor-check standards 3`.*No score and no badge'
then ok "the view's first line names the Baseline version, level 1 and how to widen it"
else bad "the view's first line does not name the version, the level and how to widen it (exit $rc)" "$out"; fi
if [ "$rc" = 0 ] && sed -n 2p <<<"$out" | grep -qE '^Of the controls floor-check reads, 13 at this level: 1 pass, 2 fail, 6 not evaluated, 4 not applicable\.$'
then ok "the view's verdict counts the controls floor-check reads at the level, and says so"
else bad "the view's verdict line is off (exit $rc)" "$out"; fi
has "a WARN or a FAIL from a check that reads a control makes it fail; a SKIP not evaluated; a PASS pass" "$out" \
  '^  fail +OSPS-QA-05\.01  .*WARN bin/tool is an ELF executable' '^  fail +OSPS-AC-03\.01  .*FAIL no ruleset targets main' \
  '^  not evaluated +OSPS-AC-03\.02  .*SKIP the deletion rule not verified' '^  pass +OSPS-LE-03\.01  LICENSE present'
has "a control whose checks did not run here is not evaluated, and says so" "$out" '^  not evaluated +OSPS-BR-07\.01  not read in this run'
has "on a private repository QA-01 does not apply; a licence's OSI status is not asked of it" "$out" \
  '^  not applicable +OSPS-QA-01\.01  ' '^  not applicable +OSPS-QA-01\.02  ' '^  not applicable +OSPS-LE-02\.01  '
has "the controls floor-check has no read for are one line, not one each" "$out" \
  '^Not evaluated, floor-check has no read for them \(11\): OSPS-AC-01\.01, OSPS-AC-02\.01, '
lacks "level 1 shows no level-2 control, and no check id or conformance claim" "$out" 'OSPS-VM-01\.01' 'FC-[A-Z][0-9]' '[0-9]%' 'meets|conform|certified'
has "what one person cannot meet is one line, never a failure; level 1 names no Baseline control on it" "$out" \
  '^Not for a one-person project, never a failure here: .*two-person review.*bus factor of 2'
lacks "level 1's one-person line carries no level-2 or level-3 control" "$out" 'OSPS-LE-01\.01|OSPS-QA-07\.01'
if [ "$(find "$XDG_CACHE_HOME" -type f 2>/dev/null | sort)" = "$cache_before" ] && [ ! -e "$work/security-insights.yml" ] && [ ! -e security-insights.yml ]
then ok "the view writes no note and no security-insights.yml"
else bad "the view wrote a file"; fi
out="$(python3 "$report" --standards --level 2 "$work/std.json")"
has "level 2 adds its controls to level 1's, and its first line names level 3's command" "$out" '^OSPS Baseline v2026\.08\.28, level 2 .*`/plinth:floor-check standards 3`' '^  fail +OSPS-VM-01\.01  .*WARN SECURITY\.md gives no time' \
  '^  fail +OSPS-QA-05\.01  ' '^Not for a one-person project, never a failure here: OSPS-LE-01\.01 '
out="$(python3 "$report" --standards --level 3 "$work/std.json")"
has "level 3 names both Baseline controls one person cannot meet on the one line" "$out" \
  '^Not for a one-person project, never a failure here: OSPS-LE-01\.01 .*OSPS-QA-07\.01 '
lacks "no other line of level 3 names them, and no line names another level's command" "$out" \
  '^(  |Not evaluated).*OSPS-(LE-01\.01|QA-07\.01)' 'standards [23]'
doc stdpublic 'd["private"] = False
r("FC-A01", "pass", "LICENSE present", area="files", key="good")'
out="$(python3 "$report" --standards "$work/stdpublic.json")"
has "on a public repository QA-01 is no read of floor-check's: it is on the not-read line" "$out" \
  '^Of the controls floor-check reads, 11 at this level: 1 pass, 0 fail, 10 not evaluated, 0 not applicable\.$' \
  '^Not evaluated, floor-check has no read for them \(13\): .*OSPS-QA-01\.01, OSPS-QA-01\.02'
doc stdunread 'r("FC-A01", "pass", "LICENSE present", area="files", key="good")'
out="$(python3 "$report" --standards "$work/stdunread.json")"
has "with the repository's visibility unread, QA-01 is on the not-read line too" "$out" '^Not evaluated, floor-check has no read for them \(13\): '
doc stdinfo 'r("FC-E21", "info", "code scanning is not enabled: GitHub Code Security is not on this private repository", key="gap")
r("FC-E09", "pass", "push protection is on", key="good", name="push protection is on")
r("FC-E09", "info", "  anyone with write access can still push past the block", key="note")'
out="$(python3 "$report" --standards --level 3 "$work/stdinfo.json")"
has "a control whose checks said only INFO is not evaluated with what they said, not \"not read\"; a PASS beside an INFO passes" "$out" \
  '^  not evaluated +OSPS-VM-06\.02  INFO code scanning is not enabled' '^  pass +OSPS-BR-07\.01  push protection is on$'
out="$(python3 "$report" --standards --level 4 "$work/std.json" 2>&1)"; rc=$?
if [ "$rc" = 2 ] && grep -qF 'invalid choice' <<<"$out"; then ok "a level other than 1, 2 or 3 is refused"
else bad "--level 4 was not refused (exit $rc)" "$out"; fi
# A run of the real checker with --standards: the view reads it whole.
python3 "$checker" --root "$work/empty" --no-network --experimental --standards --format json > "$work/stdrun.json" 2>/dev/null
out="$(python3 "$report" --standards "$work/stdrun.json")"; rc=$?
has "a real --standards run gives the view (exit $rc)" "$out" '^OSPS Baseline v2026\.08\.28, level 1 ' '^Of the controls floor-check reads, ' '^  (pass|fail|not evaluated) +OSPS-QA-05\.01  '
# --standards records the repository's visibility from repos/<repo>; a run without it records none.
mkdir -p "$work/stdapi/repos/o"
printf '{"private": true, "owner": {"type": "User"}}' > "$work/stdapi/repos/o/r.json"
FLOOR_CHECK_API_DIR="$work/stdapi" python3 "$checker" --root "$work/empty" --repo o/r --experimental --standards --format json > "$work/stdpriv.json" 2>/dev/null
FLOOR_CHECK_API_DIR="$work/stdapi" python3 "$checker" --root "$work/empty" --repo o/r --experimental --format json > "$work/nostd.json" 2>/dev/null
out="$(python3 "$report" --standards "$work/stdpriv.json")"
if python3 -c 'import json,sys; a=json.load(open(sys.argv[1])); b=json.load(open(sys.argv[2])); sys.exit(not (a.get("private") is True and "private" not in b))' "$work/stdpriv.json" "$work/nostd.json"
then ok "--standards records the repository as private from repos/<repo>; a run without --standards records no visibility"
else bad "the run's private field is wrong" "$(grep -n '"private"' "$work/stdpriv.json" "$work/nostd.json")"; fi
has "a real private run: QA-01 does not apply" "$out" '^  not applicable +OSPS-QA-01\.01  a private repository'

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
