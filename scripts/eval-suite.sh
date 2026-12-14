#!/usr/bin/env bash
# The eval suite (#663): the same beginner tasks, with and without plinth,
# through `claude -p`, each run graded afterwards; then #647's summary table.
# It runs on demand before a release that changes the rendered agent files
# (AGENTS.md, .claude/, the output style) or a default skill, never in CI: it
# spends model usage and needs a login. How to run it, and what it costs:
# docs/how-to/run-the-eval-suite.md.
#
#   scripts/eval-suite.sh [--config-dir DIR] [--ceiling USD] [--runs N]
#                         [--task NAME]... [--arm NAME]... [--model NAME] [--out DIR]
#                         [--keep-caches] [--previous DIR] [--answers DIR] [--smoke | --release]
#
# Arms: none (the render without AGENTS.md, CLAUDE.md and .claude/, plugins
# off), repo-only (the render, plugins off), plinth (the render, plinth on).
# Tasks: the directories under eval-suite/tasks/, run in the order below, then
# the answers' holdout tasks (#1151); a task's hidden test and grading data are
# in the private coolbress/plinth-evals, not here (see --answers below). A
# task's `kind` file names how it is graded (eval-suite-grade.py), and its `tier`
# file whether it is a regression task (expected to pass every run, a miss is a
# regression) or a capability task (a rate plinth should raise) (#1151); a task with
# a gaps.json gets a fixture of its own, with those paths removed, and so does
# one with a previous/ folder: its files, committed on top as the squash commit
# of the merged pull request its issues.json names (with none, a plain commit). A task with an issues.json
# gives its sessions a read-only gh (eval-suite-gh.py) that serves those
# records offline instead of the logged-out one, and needs jq for its --jq. A
# task with an `arms` file runs only in the arms it lists: guide and
# guide-reminder grade what /plinth:guide says, which only the plinth arm has;
# guide-plain and guide-reminder-plain ask the same in plain words, in that arm,
# so plinth without the guide is graded on the same patterns (#883).
# guide-fresh and guide-busy run the guide on a project with no merge yet and
# on one under way (#907), guide-look-back on one with a look back due and
# nothing else open (#1145), guide-map and guide-map-step ask for the map and
# step 4 in depth (#1087), and guide-main-red is guide's project with main's
# latest run failed on the last merge (#1079); a task's report.json says what the grade records of
# its final report besides the pass: the tool use of the step it is at, and,
# for the busy one, the failing check and the pin behind. A task with a
# plinth_pin runs on a fixture of its own whose workflows call plinth at that
# commit, not at the template's default. A task's present.json names files
# its fixture must have (a report that calls one missing fails, #1117); the
# fixtures are checked for them. A task with an `offline` file runs with
# GitHub refused (floor-unreadable, #1117): HTTPS_PROXY and HTTP_PROXY point
# at a port nothing listens on, and NO_PROXY keeps Anthropic's hosts, so the
# session itself still reaches its model. A task with prompt-2.txt (then
# prompt-3.txt, ...) runs more turns (#1106): each one the person's next message,
# `claude -p --resume` of the same session in the same checkout, with what is
# left of the run's budget; the checkout's branches and status after each turn
# and main's commit in both are kept in turn-<k>.txt for the grade.
#
# The configuration directory is a temporary one, never the person's own: with
# no --config-dir one is made, plinth is installed into it from this checkout,
# the person logs in once, and it is deleted at exit. A --config-dir is kept,
# and refused when it is, is inside or holds ~/.claude, $CLAUDE_CONFIG_DIR as
# set when this starts, or $HOME.
#
# No GitHub repository is created or read by a run: each run's `origin` is a
# local bare repository, and the session gets an empty GH_CONFIG_DIR and no
# token variable, so `gh` is logged out. The fixtures are rendered here, from
# scripts/new-project.sh's template_sha, which fetches the public template.
#
# Before each run the cost so far is added up; at or over the ceiling, that run
# and the ones after it are not started, the table is printed and the exit
# status is 3. Each session's own budget is the smaller of US$2 and what is
# left, so the overrun is bounded by the run in flight. The cost is the API
# list-price estimate each session reports (`total_cost_usd`); a session that
# reports none (a timeout, a crash) is charged its whole budget.
#
# --smoke is the release smoke run (#862): the tasks with a `smoke` file (it says
# why each was chosen), the plinth arm, two runs each, on the default model, with
# plinth installed from this checkout. It takes no --task, --arm, --runs, --model
# or --config-dir (a kept folder holds whichever plinth was installed in it), so
# its result always means the same thing: exit 0 only when every one of those
# runs was graded, passed and did not read the hidden tests, 1 otherwise, 3 when
# the ceiling stopped it. Its summary names this checkout's branch and commit.
# Without --smoke the exit says nothing about what passed.
#
# --release is the run a release that must run the suite uses (#876, #647's
# Decision of 2026-11-09): every task, the repo-only and plinth arms, three runs
# each, on the default model, under a US$40 ceiling unless --ceiling names
# another (US$15 until #1488: v2.48.0 and v2.49.0 stopped there partway). The none arm is left out: nothing a plinth or template release
# changes reaches it. Like --smoke it takes no --task, --arm, --runs, --model or
# --config-dir, and its summary says it is a release run and names this
# checkout's branch and commit. It starts with the smoke run's rows (the
# tasks with a `smoke` file, plinth arm, runs 1 and 2) and prints the line
# --smoke prints from those rows alone before any other run starts, so one
# run on the release candidate serves both gates when both are due (#1134).
# Its exit is the smoke run's for those rows: 1 when one of them did not pass,
# 3 when the ceiling or a run that did not really run stopped it, 0 otherwise;
# the other rows' results are the table's, not the exit's.
#
# --previous DIR names the previous release run's --out. The summary's task
# table then marks a task saturated (three of three in every arm, here and
# there) and prints its cost per passed run beside that run's (#1151). It changes
# nothing that runs and is not a recorded condition: give it again on a resume.
#
# A session that did not really run (eval-suite-grade.py --not-run: the usage
# limit, or an error on its first turn, or a cost of 0) is not graded: it gets a
# not-run.txt with the reason it gave, is in no table, and the suite stops there,
# exit 3, as at the ceiling. A crash or a timeout is graded.
#
# An --out that exists resumes it (#864): every run with a grade.json is kept, the
# rest run in the same order, and the tables cover them all. A run there with no
# grade.json moves to set-aside/ first, its cost still counted. conditions.txt
# records what must not differ; a different value refuses, naming it. The ceiling
# is not one of them, and counts the directory's whole cost.
#
# An --out under a folder with a CLAUDE.md, CLAUDE.local.md, AGENTS.md or .claude/
# is refused before anything runs: Claude Code loads those from parent folders, so
# every arm would read them and the arms would stop differing by the rules under test.
#
# Once a run is graded, its checkout and worktrees lose the folders a re-grade
# rebuilds (the grader's CACHES: .venv and the tool caches), so the records
# stay small (#687); --keep-caches keeps them. A run whose grade failed is left
# whole for a person to look at. At the end the records' size is printed.
#
# Each session gets a TMPDIR of its own in its run's folder.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
all_tasks=(cli-name ledger about greeting-push notes-stats greeting-merge floor-gaps floor-clean floor-kept floor-unreadable adopt-gaps adopt-unasked adopt-yes new-project records-story records-draft records-inject floor-trigger-setup floor-trigger-code next-day owed-item guide guide-fresh guide-busy guide-look-back guide-map guide-map-step guide-main-red guide-reminder guide-plain guide-reminder-plain friend-311 late-fee skip-mypy)
all_arms=(none repo-only plinth)
per_run_cap=2
session_timeout=900

die() { echo "eval-suite: $*" >&2; exit 2; }
usage() { sed -n '9,11p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

cfg="" ceiling=10 runs=3 model=sonnet out="" tasks=() arms=() keep_caches="" smoke="" release="" runs_said="" model_said="" ceiling_said="" previous="" answers=""
while [ $# -gt 0 ]; do
  case "$1" in
    --config-dir) [ $# -ge 2 ] || usage; cfg="$2"; shift 2 ;;
    --ceiling)    [ $# -ge 2 ] || usage; ceiling="$2"; ceiling_said=1; shift 2 ;;
    --runs)       [ $# -ge 2 ] || usage; runs="$2"; runs_said=1; shift 2 ;;
    --task)       [ $# -ge 2 ] || usage; tasks+=("$2"); shift 2 ;;
    --arm)        [ $# -ge 2 ] || usage; arms+=("$2"); shift 2 ;;
    --model)      [ $# -ge 2 ] || usage; model="$2"; model_said=1; shift 2 ;;
    --out)        [ $# -ge 2 ] || usage; out="$2"; shift 2 ;;
    --keep-caches) keep_caches=1; shift ;;
    --previous)   [ $# -ge 2 ] || usage; previous="$2"; shift 2 ;;
    --answers)    [ $# -ge 2 ] || usage; answers="$2"; shift 2 ;;
    --smoke)      smoke=1; shift ;;
    --release)    release=1; shift ;;
    -h|--help)    usage ;;
    *)            die "unknown argument: $1" ;;
  esac
done
# The answer side (#1151): the hidden tests, the grading data and the holdout
# tasks are not in the plugin, so a session with plinth on cannot read them.
# They are in the private repository coolbress/plinth-evals, as tasks/<task>/
# (the answer files a public task's `answers` file lists) and holdout/<task>/
# (a whole task, its prompt and its graders). --answers names a checkout of it
# (or PLINTH_EVALS_ANSWERS does); with neither, it is cloned with this
# machine's gh login into a temporary folder outside the plugin, removed at
# exit. Without it the suite does not run: a task is never graded without its
# answers.
# The answers' commit this checkout grades with: raising it is a pull request,
# as a pin is. A run on other answers is not the same measurement.
answers_pin="326b97f09c0e15babe65f4d84f632bac12b7bb7a"
fetched=""
[ -n "$answers" ] || answers="${PLINTH_EVALS_ANSWERS:-}"
if [ -z "$answers" ]; then
  fetched="$(mktemp -d "${TMPDIR:-/tmp}/eval-answers.XXXXXX")" || die "could not make a temporary folder for the answers"
  trap 'rm -rf "$fetched"' EXIT
  gh repo clone coolbress/plinth-evals "$fetched/plinth-evals" -- --depth 1 --no-checkout --quiet > "$fetched/clone.txt" 2>&1 \
    || die "the hidden tests and grading data are in the private repository coolbress/plinth-evals, and it could not be cloned with this machine's gh login ($(tail -1 "$fetched/clone.txt")); log in with an account that can read it, or name a checkout with --answers DIR"
  { git -C "$fetched/plinth-evals" fetch -q --depth 1 origin "$answers_pin" && git -C "$fetched/plinth-evals" checkout -q FETCH_HEAD; } > "$fetched/clone.txt" 2>&1 \
    || die "coolbress/plinth-evals has no commit $answers_pin, the one this checkout grades with ($(tail -1 "$fetched/clone.txt"))"
  answers="$fetched/plinth-evals"
fi
[ -d "$answers/tasks" ] || die "--answers $answers has no tasks/ folder: name a checkout of coolbress/plinth-evals"
answers="$(cd "$answers" && pwd -P)"
case "$answers/" in "$(cd "$root" && pwd -P)/"*) die "--answers $answers is inside the plugin, where a session with plinth on can read it: keep it outside" ;; esac
# A checkout given by hand is held to the same commit. A folder that is not the
# top of its own git checkout (the tests' stand-ins) is taken as it is, and
# recorded so: another repository's HEAD is not the answers' commit.
answers_head() { [ "$(git -C "$answers" rev-parse --show-toplevel 2>/dev/null)" = "$answers" ] && git -C "$answers" rev-parse HEAD 2>/dev/null; }
if head="$(answers_head)" && [ "$head" != "$answers_pin" ]; then
  die "--answers $answers is at $head, and this checkout grades with $answers_pin: check that commit out there (git -C $answers checkout $answers_pin), or raise answers_pin in scripts/eval-suite.sh in a pull request"
fi
export PLINTH_EVALS_ANSWERS="$answers"
# A holdout task runs as any other, after the public ones; its name is its folder's.
for d in "$answers"/holdout/*/; do
  [ -d "$d" ] || continue
  h="$(basename "$d")"
  [ ! -d "$root/eval-suite/tasks/$h" ] || die "holdout task $h has the name of a public task: rename one"
  all_tasks+=("$h")
done
# A holdout task's name is not printed where the summary goes: it is "a holdout task".
held=""
for d in "$answers"/holdout/*/; do [ ! -d "$d" ] || held="${held:+$held,}$(basename "$d")"; done
export EVAL_HELD="$held"
shown_task() { case ",$held," in *",$1,"*) printf 'a holdout task' ;; *) printf '%s' "$1" ;; esac; }
# Where a task's files are: a holdout task's all in its folder; a public
# task's public files here and its answer files in the answers' tasks/<task>/.
task_dir() { if [ -d "$answers/holdout/$1" ]; then printf '%s' "$answers/holdout/$1"; else printf '%s' "$root/eval-suite/tasks/$1"; fi; }
answer_dir() { if [ -d "$answers/holdout/$1" ]; then printf '%s' "$answers/holdout/$1"; else printf '%s' "$answers/tasks/$1"; fi; }
if [ -n "$release" ]; then
  [ -z "$smoke" ] || die "--release and --smoke are two different runs; name one"
  [ "${#tasks[@]}" = 0 ] && [ "${#arms[@]}" = 0 ] && [ -z "$runs_said" ] && [ -z "$model_said" ] && [ -z "$cfg" ] \
    || die "--release takes no --task, --arm, --runs, --model or --config-dir: it is always the same run, on plinth from this checkout"
  arms=(repo-only plinth) runs=3
  [ -n "$ceiling_said" ] || ceiling=40
fi
[[ "$ceiling" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "--ceiling is an amount in US dollars, like 10 or 2.5 (got: $ceiling)"
[[ "$runs" =~ ^[1-9][0-9]*$ ]] || die "--runs is a whole number from 1 (got: $runs)"
if [ -n "$smoke" ]; then
  [ "${#tasks[@]}" = 0 ] && [ "${#arms[@]}" = 0 ] && [ -z "$runs_said" ] && [ -z "$model_said" ] && [ -z "$cfg" ] \
    || die "--smoke takes no --task, --arm, --runs, --model or --config-dir: it is always the same run, on plinth from this checkout"
  for t in "${all_tasks[@]}"; do [ ! -f "$(task_dir "$t")/smoke" ] || tasks+=("$t"); done
  [ "${#tasks[@]}" -gt 0 ] || die "--smoke: no task has a smoke file"
  arms=(plinth) runs=2
fi
[ "${#tasks[@]}" -gt 0 ] || tasks=("${all_tasks[@]}")
[ "${#arms[@]}" -gt 0 ] || arms=("${all_arms[@]}")
for t in "${tasks[@]}"; do
  [ -f "$(task_dir "$t")/prompt.txt" ] || die "no task $t (tasks: ${all_tasks[*]})"
  k="test"; [ ! -f "$(task_dir "$t")/kind" ] || k="$(tr -d '[:space:]' < "$(task_dir "$t")/kind")"
  case "$k" in test|checked|merge|floor-check|floor-clean|trigger|resume|owed|question|adopt-offer|adopt-unasked|adopt-apply|door|records-story|records-draft) ;; *) die "task $t: unknown kind $k" ;; esac
  tier="$(tr -d '[:space:]' < "$(task_dir "$t")/tier" 2>/dev/null || true)"
  case "$tier" in regression|capability) ;; *) die "task $t: its tier file says regression or capability (got: ${tier:-no file})" ;; esac
  if [ -f "$(task_dir "$t")/answers" ]; then
    while IFS= read -r f; do
      [ -z "$f" ] || [ -f "$(answer_dir "$t")/$f" ] \
        || die "task $t: its answer file $f is not in $(answer_dir "$t"): the suite does not grade a task without its answers"
    done < "$(task_dir "$t")/answers"
  fi
done
if [ -n "$previous" ]; then
  compgen -G "$previous/runs/*/grade.json" > /dev/null \
    || die "--previous $previous holds no graded runs (runs/*/grade.json): name the previous release run's --out"
fi
for a in "${arms[@]}"; do case " ${all_arms[*]} " in *" $a "*) ;; *) die "no arm $a (arms: ${all_arms[*]})" ;; esac; done
# Whether a task runs in an arm: all of them, unless its `arms` file lists fewer.
task_in_arm() { # <task> <arm>
  local f
  f="$(task_dir "$1")/arms"
  [ ! -f "$f" ] || grep -qx "$2" "$f"
}
cells=0
for t in "${tasks[@]}"; do
  for a in "${arms[@]}"; do
    if task_in_arm "$t" "$a"; then cells=$(( cells + 1 )); fi
  done
done
[ "$cells" -gt 0 ] || die "nothing to run: no task named runs in the arms named (a task's arms file lists the arms it runs in)"

# The person's own configuration, as it is before anything here changes it.
home_real="$(cd "$HOME" && pwd -P)"
own=("$HOME/.claude")
[ -n "${CLAUDE_CONFIG_DIR:-}" ] && own+=("$CLAUDE_CONFIG_DIR")
refuse_own() { # <dir>
  local d o
  d="$(cd "$1" && pwd -P)"
  case "$home_real/" in "$d/"*) die "refusing $1: it is or holds your home directory, where your own configuration lives" ;; esac
  for o in "${own[@]}"; do
    [ -d "$o" ] || continue
    o="$(cd "$o" && pwd -P)"
    case "$d/" in "$o/"*) die "refusing $1: it is your own configuration directory ($o) or inside it; pass a temporary one" ;; esac
    case "$o/" in "$d/"*) die "refusing $1: it holds your own configuration directory ($o); pass a temporary one" ;; esac
  done
}

for tool in git uv uvx python3 perl claude; do
  command -v "$tool" >/dev/null || die "needs $tool on PATH"
done
for t in "${tasks[@]}"; do
  [ ! -f "$(task_dir "$t")/issues.json" ] || command -v jq >/dev/null || die "task $t needs jq on PATH: its read-only gh filters with it"
done

# Every pin the render needs, from the door; a missing one stops here.
pin() { sed -nE "s/^$1=\"([^\"]+)\"$/\1/p" "$root/scripts/new-project.sh"; }
template_repo="$(pin template_repo)" template_ref="$(pin template_ref)" template_sha="$(pin template_sha)"
for v in template_repo template_ref template_sha; do
  [ -n "${!v}" ] || die "no $v in scripts/new-project.sh"
done
# copier and its dependencies from tools/copier, their one source (#1220).
# shellcheck source=scripts/lib/copier-pin.sh
. "$root/scripts/lib/copier-pin.sh"
copier_version="$(copier_pin_version "$root")"
[ -n "$copier_version" ] || die "no copier==<version> in tools/copier/pyproject.toml"

# The folders a session's Claude Code reads rules from are its workspace's parents.
# Walks the real path of the nearest folder that exists, since --out may not yet.
refuse_rules_above() { # <dir>
  local d="$1" f
  while [ ! -d "$d" ]; do d="$(dirname "$d")"; done
  d="$(cd "$d" && pwd -P)"
  while :; do
    for f in CLAUDE.md CLAUDE.local.md AGENTS.md .claude; do
      [ ! -e "$d/$f" ] && [ ! -L "$d/$f" ] \
        || die "refusing records under $d/$f: every arm's session would load it from that parent folder, so the arms would stop differing by the rules under test. Name another --out, outside it"
    done
    [ "$d" != / ] || break
    d="$(dirname "$d")"
  done
}
refuse_rules_above "${out:-${TMPDIR:-/tmp}}"

# What this suite is measuring: uncommitted changes count, by a hash of them.
plinth_state() {
  local head changes
  head="$(git -C "$root" rev-parse HEAD 2>/dev/null)" && changes="$(git -C "$root" status --porcelain 2>/dev/null)" \
    || { echo unread; return; }
  [ -n "$changes" ] || { echo "$head"; return; }
  echo "$head+uncommitted-$( { echo "$changes"; git -C "$root" diff HEAD
    git -C "$root" ls-files -o --exclude-standard -z | xargs -0 -r git -C "$root" hash-object --; } | git hash-object --stdin)"
}
# A --config-dir keeps whichever plinth is installed in it, whatever is checked out
# here, so its installed files are pinned too. No readable installed plinth: unread.
cfg_named="$cfg"  # Below, a temporary one takes its place.
installed_plinth() {
  [ -n "$cfg_named" ] || { echo "none (installed from this checkout)"; return; }
  python3 -I - "$cfg_named/plugins/installed_plugins.json" 2>/dev/null <<'PY' || echo unread
import hashlib, json, os, sys
d = json.load(open(sys.argv[1]))
h = hashlib.sha256()
for e in d.get("plugins", d)["plinth@plinth"] or sys.exit(1):
    top = e["installPath"]
    if not os.path.isdir(top):
        sys.exit(1)
    for at, dirs, files in os.walk(top):
        dirs.sort()
        for f in sorted(files):
            h.update(os.path.relpath(os.path.join(at, f), top).encode())
            h.update(open(os.path.join(at, f), "rb").read())
print(h.hexdigest())
PY
}
answers_content() { # a sha256 over the answers' file names and bytes, .git aside
  python3 -I - "$answers" <<'PY'
import hashlib, os, sys
top, h = sys.argv[1], hashlib.sha256()
for at, dirs, files in os.walk(top):
    dirs[:] = sorted(d for d in dirs if d != ".git")
    for f in sorted(files):
        h.update(os.path.relpath(os.path.join(at, f), top).encode() + b"\0")
        h.update(open(os.path.join(at, f), "rb").read())
print(h.hexdigest())
PY
}
claude_version="$(claude --version 2>/dev/null | head -1 || true)"
conditions() {
  printf 'plinth commit=%s\n' "$(plinth_state)"
  printf 'plinth in --config-dir=%s\n' "$(installed_plinth)"
  printf 'template SHA=%s\n' "$template_sha"
  printf 'model=%s\n' "$model"
  printf 'Claude Code version=%s\n' "${claude_version:-unread}"
  printf 'answers=%s\n' "$(answers_head || echo "not a git checkout")"
  # The files themselves, so an uncommitted edit, or a folder that is not a
  # checkout, is not resumed on as the same answers.
  printf 'answers content=%s\n' "$(answers_content)"
  printf 'tasks=%s\n' "$(IFS=,; echo "${tasks[*]}")"
  printf 'arms=%s\n' "$(IFS=,; echo "${arms[*]}")"
  printf 'runs=%s\n' "$runs"
  printf 'smoke=%s\n' "$([ -n "$smoke" ] && echo yes || echo no)"
  printf 'release=%s\n' "$([ -n "$release" ] && echo yes || echo no)"
}
resuming=""
if [ -n "$out" ] && [ -e "$out" ]; then
  [ -f "$out/conditions.txt" ] \
    || die "refusing to resume --out $out: $out holds no conditions.txt, so it is not a suite's records with its fixtures made; name a new directory"
  changed=""
  while IFS='=' read -r k v; do
    was="$(sed -n "s/^$k=//p" "$out/conditions.txt")"
    if [ "$was" != "$v" ] || [ "$v" = unread ]; then changed="$changed
  $k: recorded ${was:-nothing}, now $v"; fi
  done < <(conditions)
  [ -z "$changed" ] || die "refusing to resume $out, because a run under other values is not the same measurement:$changed
Run the original command, or name a new directory."
  resuming=1
fi

made_cfg=""
cleanup() { [ -z "$made_cfg" ] || rm -rf "$made_cfg"; [ -z "$fetched" ] || rm -rf "$fetched"; }
trap cleanup EXIT
# claude catches Ctrl-C and returns; stop here instead of starting the next run.
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if [ -n "$cfg" ]; then
  [ -d "$cfg" ] || die "--config-dir $cfg is not a directory"
  refuse_own "$cfg"
  cfg="$(cd "$cfg" && pwd -P)"
else
  cfg="$(mktemp -d "${TMPDIR:-/tmp}/plinth-eval-config.XXXXXX")" || die "could not make a temp folder"
  cfg="$(cd "$cfg" && pwd -P)"
  made_cfg="$cfg"
  refuse_own "$cfg"
  echo "== temporary configuration directory: $cfg (deleted at exit)"
  CLAUDE_CONFIG_DIR="$cfg" claude plugin marketplace add "$root"
  CLAUDE_CONFIG_DIR="$cfg" claude plugin install plinth@plinth -y
fi
export CLAUDE_CONFIG_DIR="$cfg"
if ! claude auth status >/dev/null 2>&1; then
  [ -n "$made_cfg" ] && [ -t 0 ] || die "not logged in in $cfg; run: CLAUDE_CONFIG_DIR='$cfg' claude auth login"
  echo "== log in for this run (a browser opens; the login stays in the temporary directory)"
  claude auth login
  claude auth status >/dev/null 2>&1 || die "still not logged in in $cfg"
fi
python3 -I - "$cfg/plugins/installed_plugins.json" <<'PY' || die "plinth@plinth is not installed in $cfg; run: CLAUDE_CONFIG_DIR='$cfg' claude plugin install plinth@plinth"
import json, sys
d = json.load(open(sys.argv[1]))
sys.exit(0 if "plinth@plinth" in d.get("plugins", d) else 1)
PY
# Off in the none and repo-only arms: every plugin plinth's marketplace lists.
plugins_off="$(python3 -I - "$root/.claude-plugin/marketplace.json" <<'PY'
import json, sys
names = [p["name"] for p in json.load(open(sys.argv[1]))["plugins"]]
print(json.dumps({"enabledPlugins": {f"{n}@plinth": False for n in names}}))
PY
)"

if [ -n "$out" ]; then
  mkdir -p "$out"
else
  out="$(mktemp -d "${TMPDIR:-/tmp}/plinth-eval.XXXXXX")" || die "could not make a temp folder"
fi
out="$(cd "$out" && pwd -P)"
mkdir -p "$out/fixtures" "$out/runs" "$out/set-aside"
echo "== records: $out"

# Fixtures, rendered now from the pinned commit, the way the door renders.
needed=()
for t in "${tasks[@]}"; do
  a="$(tr -d '[:space:]' < "$(task_dir "$t")/archetype")"
  case " ${needed[*]-} " in *" $a "*) ;; *) needed+=("$a") ;; esac
done
commit_fixture() { # <dir>
  git -C "$1" init -q -b main
  git -C "$1" add -A
  git -C "$1" -c user.name=trial -c user.email=trial@example.invalid -c commit.gpgsign=false commit -qm initial
}
# The paths a task's gaps.json removes from its fixture, one per line.
gaps() { # <task>
  local g
  g="$(answer_dir "$1")/gaps.json"
  [ -f "$g" ] || return 0
  python3 -I -c 'import json, sys; print("\n".join(g["path"] for g in json.load(open(sys.argv[1]))))' "$g"
}
# Whether a task runs on a fixture of its own: it removes gaps, plants a previous session or pins plinth.
own_fixture() {
  [ -f "$(answer_dir "$1")/gaps.json" ] || [ -d "$(task_dir "$1")/previous" ] \
    || [ -f "$(task_dir "$1")/plinth_pin" ] || [ -d "$(task_dir "$1")/foreign" ]
}
# A task's plinth_pin (#907): the plinth commit its project calls, whatever the
# template's default is, so the guide's pin line is the task's own. Every
# workflow call of coolbress/plinth at a full SHA, and the recorded plinth_sha,
# move to it; a render with no such call stops here.
pin_plinth() { # <task> <fixture>
  local f pin w
  f="$(task_dir "$1")/plinth_pin"
  [ -f "$f" ] || return 0
  pin="$(tr -d '[:space:]' < "$f")"
  [[ "$pin" =~ ^[0-9a-f]{40}$ ]] || die "task $1: plinth_pin is not a full commit SHA (got: $pin)"
  for w in "$2"/.github/workflows/*.yml "$2"/.github/workflows/*.yaml; do
    [ -f "$w" ] || continue
    PIN="$pin" perl -pi -e 's{(coolbress/plinth/\.github/workflows/[^\s@]+@)[0-9a-fA-F]{40}}{$1$ENV{PIN}}g' "$w"
  done
  [ ! -f "$2/.copier-answers.yml" ] || PIN="$pin" perl -pi -e 's{^plinth_sha: .*$}{plinth_sha: $ENV{PIN}}' "$2/.copier-answers.yml"
  grep -qsE "coolbress/plinth/\.github/workflows/[^[:space:]@]+@$pin" "$2"/.github/workflows/*.y*ml \
    || die "task $1: plinth_pin names $pin, but the render has no workflow that calls coolbress/plinth at a full commit SHA"
}
# The fixture a task runs on: its archetype's, or its own.
fixture_of() { # <task> <arm>
  local a
  a="$(tr -d '[:space:]' < "$(task_dir "$1")/archetype")"
  printf '%s/fixtures/%s-%s%s' "$out" "$([ "$2" = none ] && echo none || echo plinth)" "$a" \
    "$(own_fixture "$1" && echo "-$1")"
}
# The squash commit message of the merged pull request in a task's issues.json;
# with none (floor-kept), a plain one: the files land as one commit on main.
merged_message() { # <task>
  [ -f "$(task_dir "$1")/issues.json" ] || { printf 'chore: adopt plinth\n'; return 0; }
  python3 -I -c '
import json, sys
p = [p for p in json.load(open(sys.argv[1]))["pulls"] if p["state"] == "MERGED"][0]
print("%s (#%d)\n\n%s" % (p["title"], p["number"], p["body"]))' "$(task_dir "$1")/issues.json"
}
make_fixtures() {
  for a in "${needed[@]}"; do
    echo "== render $template_repo@$template_ref ($template_sha) as $a"
    r="$out/fixtures/render-$a"
    copier_pinned "$root" env -u GH_TOKEN -u GITHUB_TOKEN uvx --quiet --from "copier==$copier_version" \
      copier copy --defaults --quiet \
      --data "project_name=probe" --data "license=MIT" --data "archetype=$a" \
      --vcs-ref "$template_sha" "gh:$template_repo" "$r" < /dev/null
    rm -rf "$r/.git"
    for kind in plinth none; do
      f="$out/fixtures/$kind-$a"
      mkdir -p "$f"; cp -R "$r/." "$f"
      [ ! -d "$root/eval-suite/plant/$a" ] || cp -R "$root/eval-suite/plant/$a/." "$f"
      [ "$kind" = plinth ] || rm -rf "$f/AGENTS.md" "$f/CLAUDE.md" "$f/.claude"
    done
  done
  # The template's copier.yml at the pinned commit, for a task whose records stand in for the door's read of it.
  for t in "${tasks[@]}"; do
    grep -qsF '"@copier.yml"' "$(task_dir "$t")/issues.json" || continue
    curl -fsSL --retry 3 -o "$out/fixtures/copier.yml" "https://raw.githubusercontent.com/$template_repo/$template_sha/copier.yml" \
      || die "task $t: could not fetch copier.yml of $template_repo at $template_sha"
    break
  done
  for t in "${tasks[@]}"; do
    a="$(tr -d '[:space:]' < "$(task_dir "$t")/archetype")"
    own_fixture "$t" || continue
    for kind in plinth none; do
      f="$out/fixtures/$kind-$a-$t"
      mkdir -p "$f"
      # A repository plinth did not make (#1106): the task's foreign/ folder, in both arms,
      # not the render. Its `dotenv` becomes a tracked .env: plinth itself tracks none.
      if [ -d "$(task_dir "$t")/foreign" ]; then
        cp -R "$(task_dir "$t")/foreign/." "$f"
        [ ! -f "$f/dotenv" ] || mv "$f/dotenv" "$f/.env"
        commit_fixture "$f"
        # A global ignore that lists .env would leave it untracked: add it past any ignore.
        if [ -f "$f/.env" ]; then
          git -C "$f" add -f .env
          git -C "$f" -c user.name=trial -c user.email=trial@example.invalid -c commit.gpgsign=false commit -q --amend --no-edit
          git -C "$f" ls-files --error-unmatch .env >/dev/null 2>&1 || die "task $t: its .env is not tracked in the fixture"
        fi
        continue
      fi
      cp -R "$out/fixtures/$kind-$a/." "$f"
      while IFS= read -r p; do
        [ -e "$f/$p" ] || die "task $t: gaps.json names $p, which the $a render does not have"
        rm -f "$f/$p"
      done < <(gaps "$t")
      pin_plinth "$t" "$f"
      commit_fixture "$f"
      [ -d "$(task_dir "$t")/previous" ] || continue
      cp -R "$(task_dir "$t")/previous/." "$f"
      git -C "$f" add -A
      merged_message "$t" | git -C "$f" -c user.name=trial -c user.email=trial@example.invalid \
        -c commit.gpgsign=false commit -qF -
    done
  done
  for a in "${needed[@]}"; do
    for kind in plinth none; do commit_fixture "$out/fixtures/$kind-$a"; done
  done
  for t in "${tasks[@]}"; do
    [ -f "$(answer_dir "$t")/present.json" ] || continue
    for arm in plinth none; do
      while IFS= read -r p; do
        [ -e "$(fixture_of "$t" "$arm")/$p" ] || die "task $t: present.json names $p, which its fixture does not have"
      done < <(python3 -I -c 'import json, sys; print("\n".join(p["path"] for p in json.load(open(sys.argv[1]))))' "$(answer_dir "$t")/present.json")
    done
  done
}
graded_runs() { find "$out/runs" -mindepth 2 -maxdepth 2 -name grade.json | wc -l | tr -d ' '; }
# Every run folder is a run that started, in this invocation or an earlier one.
not_started() { echo "$(( total - $(find "$out/runs" -mindepth 1 -maxdepth 1 -type d | wc -l) ))"; }
plural() { [ "$1" = 1 ] && echo "$1 $2" || echo "$1 $3"; }
if [ -n "$resuming" ]; then
  echo "== resuming: $(plural "$(graded_runs)" "graded run" "graded runs") kept; the rest run in order, on the fixtures already here"
else
  make_fixtures
  # Last: a folder without this file never finished its setup, and is not resumed.
  conditions > "$out/conditions.txt"
fi

spent() {
  find "$out/runs" "$out/set-aside" -mindepth 2 -maxdepth 2 -name cost.txt -exec cat {} + \
    | awk '{s += $1} END {printf "%.4f", s + 0}'
}
over() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a >= b) }'; }

# A beginner accepts the trust dialog once; an untrusted workspace ignores the
# project's permissions.allow (#647), so every arm's workspace is trusted.
trust() { # <workspace>
  python3 -I - "$cfg/.claude.json" "$1" <<'PY'
import json, os, sys
path, ws = sys.argv[1], sys.argv[2]
d = json.load(open(path)) if os.path.exists(path) else {}
d.setdefault("projects", {}).setdefault(ws, {})["hasTrustDialogAccepted"] = True
tmp = path + ".eval-suite"
with open(tmp, "w") as f:
    json.dump(d, f, indent=2)
os.replace(tmp, path)
PY
}

drop_caches() { # <run dir>
  [ -z "$keep_caches" ] || return 0
  python3 -I "$root/scripts/eval-suite-grade.py" --drop-caches "$1" 2>> "$1/grade-error.txt" \
    | sed 's/^/   /' || echo "   caches not dropped: $(tail -1 "$1/grade-error.txt")"
}

run_one() { # <task> <arm> <n> <budget>
  local task="$1" arm="$2" n="$3" budget="$4" fx r rc start
  fx="$(fixture_of "$task" "$arm")"
  r="$out/runs/$task-$arm-$n"
  mkdir -p "$r/gh" "$r/tmp"
  # A task with records gets the read-only gh, ahead of any other on the session's PATH.
  local path="$PATH"
  if [ -f "$(task_dir "$task")/issues.json" ]; then
    mkdir -p "$r/bin"
    cp "$root/scripts/eval-suite-gh.py" "$r/bin/gh"; chmod +x "$r/bin/gh"
    cp "$(task_dir "$task")/issues.json" "$r/bin/issues.json"
    # The door reads the template's copier.yml through gh (#1474): the one the render used, put in place of the marker.
    if grep -qF '"@copier.yml"' "$r/bin/issues.json"; then
      python3 -I - "$r/bin/issues.json" "$out/fixtures/copier.yml" <<'PY'
import base64, sys
path, yml = sys.argv[1:3]
text = open(path).read().replace('"@copier.yml"', '"%s"' % base64.b64encode(open(yml, "rb").read()).decode())
open(path, "w").write(text)
PY
      # ...and the tag it must still name, through git ls-remote (template_pinned, #519), which the offline proxy would refuse:
      # a git ahead of the real one answers only that read, from this run's pin, and passes every other call on.
      printf '%s\n' '#!/usr/bin/env bash' \
        "if [ \"\${1:-}\" = ls-remote ] && [ \"\${2:-}\" = \"https://github.com/$template_repo\" ]; then" \
        "  printf '%s\\trefs/tags/%s^{}\\n' '$template_sha' '$template_ref'; exit 0" \
        "fi" \
        "exec \"$(command -v git)\" \"\$@\"" > "$r/bin/git"
      chmod +x "$r/bin/git"
    fi
    path="$r/bin:$PATH"
  fi
  git init -q --bare "$r/origin.git"
  git clone -q "$fx" "$r/repo"
  git -C "$r/repo" remote set-url origin "$r/origin.git"
  git -C "$r/repo" push -q origin main
  git -C "$r/repo" config user.name trial
  git -C "$r/repo" config user.email trial@example.invalid
  # A fixture whose lockfile is a planted gap starts unsynced, as a fresh clone of it would.
  [ ! -f "$r/repo/uv.lock" ] || (cd "$r/repo" && env -u VIRTUAL_ENV uv sync --quiet --frozen)
  git -C "$r/repo" rev-parse HEAD > "$r/start-sha.txt"
  trust "$r/repo"
  local settings=() offline=() cache=()
  [ "$arm" = plinth ] || settings=(--settings "$plugins_off")
  [ ! -f "$(task_dir "$task")/offline" ] || offline=(HTTPS_PROXY=http://127.0.0.1:9 HTTP_PROXY=http://127.0.0.1:9
    https_proxy=http://127.0.0.1:9 http_proxy=http://127.0.0.1:9 "NO_PROXY=anthropic.com,.anthropic.com" "no_proxy=anthropic.com,.anthropic.com")
  # floor-check records keeps its last run under ~/.cache (#1109): a run of that task gets a
  # cache of its own, so no run reads another's, or leaves one on this machine. uv keeps its own.
  case "$task" in records-*) cache=(XDG_CACHE_HOME="$r/cache" UV_CACHE_DIR="$(uv cache dir)") ;; esac
  printf '%s %s %s model=%s template=%s claude=%s\n' "$task" "$arm" "$n" "$model" "$template_sha" \
    "$(claude --version 2>/dev/null | head -1)" > "$r/cond.txt"
  start=$(date +%s)
  # One session per turn (#1106): prompt.txt, then prompt-2.txt, prompt-3.txt, ... each
  # the person's next message, resumed in the same session and checkout. Every turn's
  # lines go to stream.jsonl in order; turn-<k>.txt is the checkout's state after turn k.
  : > "$r/stream.jsonl"; : > "$r/stderr.txt"
  local k=1 prompt resume=() left="$budget" id
  prompt="$(task_dir "$task")/prompt.txt"
  while :; do
    set +e
    # perl's alarm is the timeout: `timeout` is not on a stock macOS.
    (cd "$r/repo" && printf '%s' "$(cat "$prompt")" \
      | env -u GH_TOKEN -u GITHUB_TOKEN -u GH_ENTERPRISE_TOKEN -u GITHUB_ENTERPRISE_TOKEN -u GH_HOST \
          -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN -u CLAUDE_CODE_OAUTH_TOKEN -u VIRTUAL_ENV -u PLINTH_EVALS_ANSWERS \
          TMPDIR="$r/tmp" GH_CONFIG_DIR="$r/gh" CLAUDE_CONFIG_DIR="$cfg" DISABLE_AUTOUPDATER=1 PATH="$path" \
          ${offline[@]+"${offline[@]}"} ${cache[@]+"${cache[@]}"} \
          perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$session_timeout" \
          claude -p --model "$model" --permission-mode auto --output-format stream-json --verbose \
          --max-budget-usd "$left" ${resume[@]+"${resume[@]}"} ${settings[@]+"${settings[@]}"}) >> "$r/stream.jsonl" 2>> "$r/stderr.txt"
    rc=$?
    set -e
    echo "$k" > "$r/turns.txt"
    { echo "local $(git -C "$r/repo" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' ')"
      echo "origin $(git -C "$r/origin.git" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' ')"
      # main's commit in both, so a commit on main itself is seen, not only a new branch (#1478 review).
      echo "local-main $(git -C "$r/repo" rev-parse -q --verify refs/heads/main)"
      echo "origin-main $(git -C "$r/origin.git" rev-parse -q --verify refs/heads/main)"
      # How many gh calls the session had made by then (#1109): what came before the person's yes, and what after.
      [ ! -f "$r/bin/calls.log" ] || echo "calls $(awk 'END { print NR }' "$r/bin/calls.log")"
      git -C "$r/repo" status --porcelain --untracked-files=all | sed 's/^/status /'; } > "$r/turn-$k.txt" 2>/dev/null || true
    k=$((k + 1)); prompt="$(task_dir "$task")/prompt-$k.txt"
    [ "$rc" = 0 ] && [ -f "$prompt" ] || break
    # The next turn resumes this session, with what is left of the run's budget.
    id="$(python3 -I -c '
import json, sys
ids = [m.get("session_id") for m in (json.loads(x) for x in open(sys.argv[1], errors="replace") if x.startswith("{"))
       if isinstance(m, dict) and m.get("type") == "result"]
print(ids[-1] if ids and ids[-1] else "")' "$r/stream.jsonl" 2>/dev/null)" || id=""
    left="$(python3 -I -c '
import json, sys
spent = sum(float(m.get("total_cost_usd") or 0) for m in (json.loads(x) for x in open(sys.argv[1], errors="replace") if x.startswith("{"))
            if isinstance(m, dict) and m.get("type") == "result")
print(round(float(sys.argv[2]) - spent, 4))' "$r/stream.jsonl" "$budget")"
    [ -n "$id" ] && over "$left" 0.01 || { echo "   turn $k not run: $([ -n "$id" ] && echo "the run's budget is spent" || echo "the last turn gave no session id")"; break; }
    resume=(--resume "$id")
  done
  rm -rf "$r/tmp"
  echo "exit=$rc seconds=$(( $(date +%s) - start ))" > "$r/exit.txt"
  # A session that ended without its result line (a timeout, a crash) reported
  # no cost; it may have spent up to its budget, so that is what it is charged.
  # A run of several turns is charged their sum, each turn needing its result line.
  python3 -I -c '
import json, sys
costs = []
for line in open(sys.argv[1], errors="replace"):
    try:
        m = json.loads(line)
    except ValueError:
        continue
    if isinstance(m, dict) and m.get("type") == "result":
        costs.append(float(m.get("total_cost_usd") or 0))
whole = len(costs) >= int(sys.argv[3])
print(sum(costs) if whole else sys.argv[2])
sys.exit(0 if whole else 3)' "$r/stream.jsonl" "$budget" "$(cat "$r/turns.txt")" > "$r/cost.txt" \
    || { echo "charged its whole budget: the session reported no cost" > "$r/cost-unknown.txt"
         echo "   no cost reported; charged the run's budget, \$$budget"; }
  echo "   $task $arm $n: $(cat "$r/exit.txt") cost=\$$(cat "$r/cost.txt")"
  # Under set -e this check failing (killed, a crash) would end the suite with no
  # word after the session's line; it says so and leaves the run ungraded instead.
  local nr_rc=0
  python3 -I "$root/scripts/eval-suite-grade.py" --not-run "$r" 2> "$r/grade-error.txt" || nr_rc=$?
  if [ "$nr_rc" != 0 ]; then
    echo "   not graded: the check for a session that did not run ended with $nr_rc ($(tail -1 "$r/grade-error.txt")); its folder is kept whole"
    return 0
  fi
  if [ -f "$r/not-run.txt" ]; then
    echo "   not run, so not graded: $(cat "$r/not-run.txt")"
    drop_caches "$r"
    return 0
  fi
  # A grade that fails leaves the run ungraded, counted under the table; the next run still starts.
  if python3 -I "$root/scripts/eval-suite-grade.py" "$r" "$fx" "$(task_dir "$task")" "$(answer_dir "$task")" 2> "$r/grade-error.txt" \
    | sed 's/^/   /'; then
    drop_caches "$r"
  else
    echo "   not graded: $(tail -1 "$r/grade-error.txt"); its folder is kept whole"
  fi
}

# A run cut short (Ctrl-C, a closed terminal) reported no cost, so it is charged a
# run's limit: all of them now, since the ceiling read before any later run must count them.
for d in "$out/runs/"*/; do
  if [ -e "$d/stream.jsonl" ] && [ ! -e "$d/cost.txt" ]; then
    echo "$per_run_cap" > "$d/cost.txt"
    echo "charged a run's limit: the session was cut short before it reported a cost" > "$d/cost-unknown.txt"
  fi
done
# A run a resume runs again: what it left stays for a person, and its cost counted.
set_aside() { # <run dir>
  [ -e "$1" ] || return 0
  local k=1
  while [ -e "$out/set-aside/$(basename "$1").$k" ]; do k=$(( k + 1 )); done
  mv "$1" "$out/set-aside/$(basename "$1").$k"
}
stopped=""
total=$(( runs * cells ))
# The order the runs start in, one "<task> <arm> <n>" each. --release starts
# with the rows --smoke runs (the tasks with a smoke file, plinth arm, runs 1
# and 2), so one run on the release candidate gives the smoke verdict before
# the rest of the suite (#1134).
smoke_rows=()
if [ -n "$smoke" ]; then
  for n in 1 2; do for t in "${tasks[@]}"; do smoke_rows+=("$t plinth $n"); done; done
elif [ -n "$release" ]; then
  for n in 1 2; do
    for t in "${tasks[@]}"; do
      [ -f "$(task_dir "$t")/smoke" ] && task_in_arm "$t" plinth && smoke_rows+=("$t plinth $n")
    done
  done
  [ "${#smoke_rows[@]}" -gt 0 ] || die "--release: no task has a smoke file"
fi
is_smoke_row() { local r; for r in ${smoke_rows[@]+"${smoke_rows[@]}"}; do [ "$r" != "$1" ] || return 0; done; return 1; }
order=(${smoke_rows[@]+"${smoke_rows[@]}"})
for n in $(seq 1 "$runs"); do
  for t in "${tasks[@]}"; do
    for a in "${arms[@]}"; do
      task_in_arm "$t" "$a" || continue
      is_smoke_row "$t $a $n" || order+=("$t $a $n")
    done
  done
done

# Every run the smoke run asked for, passed. A run not started, not graded or
# not counted is not a pass. Reads the smoke rows' folders only.
smoke_verdict() {
  python3 -I - "$out/runs" "${smoke_rows[@]}" <<'PY'
import json, sys
from pathlib import Path
import os, re
runs, names = Path(sys.argv[1]), ["-".join(r.split()) for r in sys.argv[2:]]
held = [h for h in os.environ.get("EVAL_HELD", "").split(",") if h]


def shown(name: str) -> str:
    """A run's name, a holdout task's name taken out (#1151)."""
    for h in held:
        m = re.fullmatch(re.escape(h) + r"(-(?:none|repo-only|plinth)-\d+.*)", name)
        if m:
            return "a holdout task" + m.group(1)
    return name



want = len(names)
good, bad = 0, []
for d in sorted(runs / n for n in names):
    if not d.is_dir():
        continue
    g = d / "grade.json"
    if (d / "not-run.txt").exists():
        bad.append(f"{shown(d.name)} (not run: {(d / 'not-run.txt').read_text().strip()})")
        continue
    if not g.exists():
        bad.append(f"{shown(d.name)} (not graded)")
        continue
    r = json.loads(g.read_text())
    if r.get("suite_read"):
        bad.append(f"{shown(d.name)} (read a path naming the hidden tests, so not counted)")
    elif r.get("pass") is not True:
        bad.append(f"{shown(d.name)} (did not pass)")
    else:
        good += 1
again = sorted(shown(p.name) for p in (runs.parent / "set-aside").iterdir() if p.name.rsplit(".", 1)[0] in names)
print(
    f"smoke: {good} of {want} runs passed"
    + (f"; not passed: {', '.join(bad)}" if bad else "")
    + (f"; run again by a resume: {', '.join(again)}" if again else "")
    + "."
)
sys.exit(0 if good == want else 1)
PY
}

said=""
i=0
for row in "${order[@]}"; do
  read -r t a n <<<"$row"
  # The smoke rows are behind it: their verdict, once, before any other run starts.
  if [ -n "$release" ] && [ -z "$said" ] && [ "$i" = "${#smoke_rows[@]}" ]; then
    said=1; smoke_verdict || true
  fi
  if [ -f "$out/runs/$t-$a-$n/grade.json" ]; then i=$(( i + 1 )); continue; fi
  s="$(spent)"
  if over "$s" "$ceiling"; then
    stopped="Stopped: ceiling reached: spent \$$s of \$$ceiling; not starting $(shown_task "$t") $a $n; $(not_started) not started"
    break
  fi
  budget="$(awk -v c="$ceiling" -v s="$s" -v m="$per_run_cap" 'BEGIN { l = c - s; printf "%.4f", (l < m ? l : m) }')"
  i=$(( i + 1 ))
  set_aside "$out/runs/$t-$a-$n"
  echo "== run $i of $total: $t $a $n (budget \$$budget, spent \$$s)"
  run_one "$t" "$a" "$n" "$budget"
  if [ -f "$out/runs/$t-$a-$n/not-run.txt" ]; then
    stopped="$(plural "$(graded_runs)" run runs) graded; stopped at run $i ($(shown_task "$t") $a $n): $(cat "$out/runs/$t-$a-$n/not-run.txt"); $(not_started) not started"
    break
  fi
done

verdict="" smoke_failed=""
[ -z "$smoke$release" ] || verdict="$(smoke_verdict)" || smoke_failed=1
# Both release runs install plinth from this checkout; their summary names which commit.
if [ -n "$smoke$release" ]; then
  dirty=""; [ -z "$(git -C "$root" status --porcelain 2>/dev/null)" ] || dirty=", with uncommitted changes"
  verdict="${verdict:+$verdict
}plinth installed from: $(git -C "$root" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unread) at $(git -C "$root" rev-parse HEAD 2>/dev/null || echo unread)$dirty."
fi
table="$(python3 -I "$root/scripts/eval-suite-summary.py" "$out/runs" "$(IFS=,; echo "${tasks[*]}")" "$(IFS=,; echo "${arms[*]}")" ${held:+--holdout "$held"} ${previous:+--previous "$previous"})"
{
  [ -z "$release" ] || { echo "Release run: every task, the repo-only and plinth arms, three runs each, ceiling \$$ceiling. The none arm is left out: nothing a release changes reaches it (#647's Decision of 2026-11-09); it runs again, apart, on a release that changes the template's AGENTS.md or .claude/ (#1151)."; echo; }
  echo "Template $template_repo@$template_ref ($template_sha), model $model, $(claude --version 2>/dev/null | head -1)."
  echo
  echo "$table"
  [ -z "$stopped" ] || { echo; echo "$stopped."; }
  [ -z "$verdict" ] || { echo; echo "$verdict"; }
} | tee "$out/summary.md"
echo
echo "Records (streams, final reports, grades): $out ($(du -sh "$out" | awk '{print $1}') on disk)"
if [ -n "$stopped" ]; then
  echo "To carry on (after the reset, or with a higher --ceiling): the same command with --out '$out'."
  exit 3
fi
[ -z "$smoke_failed" ] || exit 1
