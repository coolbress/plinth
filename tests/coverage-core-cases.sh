#!/usr/bin/env bash
# `ci / test` measures lines only, with sys.monitoring from Python 3.12
# (#1438), and the changed-lines report stays what it was. Real uv, coverage
# 7.10.7 (the workflow's pin) and diff-cover 9.7.1 (its pin) on fixture
# projects: for each, coverage.xml and diff-cover's JSON are made once the
# old way (`coverage run --branch`, default core) and once by the pytest step
# extracted from python-ci.yml, and the two JSON reports must be identical.
# The fixture's pull request adds a covered line, an uncovered line and a
# branch only one side of which a test takes. Cases: Python 3.12 (sysmon),
# 3.12 with `branch = true` and with `dynamic_context` (coverage falls back
# to its C tracer, and the log says so), `concurrency = greenlet` (which
# sys.monitoring refuses outright, so it is not asked for), a `core` the
# project chose, a project's own debug options and debug_file, and
# Python 3.11 (no sys.monitoring, no COVERAGE_CORE). pytest-cov's --cov in a
# project's addopts owns the tracer: coverage records nothing, with either
# core, which the changed-lines step already reports as not yet confirmed. Needs the network for
# the interpreters and packages the first time.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
wf="$root/.github/workflows/python-ci.yml"
command -v uv >/dev/null || { echo "  FAIL  uv is not installed"; exit 1; }
command -v timeout >/dev/null || { echo "  FAIL  coreutils timeout is needed (brew install coreutils)"; exit 1; }
tmp="$(mktemp -d "${TMPDIR:-/tmp}/coverage-core.XXXXXX")" || { echo "coverage-core-cases: could not make a temp folder" >&2; exit 1; }
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        | /'; }

# The pytest step's `run: |` block, dedented.
python3 - "$wf" > "$tmp/step.sh" <<'PY' || { echo "  FAIL  the pytest step was not found in python-ci.yml"; exit 1; }
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
at = lines.index("      - name: pytest on .python-version")
i = next(k for k in range(at, len(lines)) if lines[k].strip() == "run: |")
indent = len(lines[i + 1]) - len(lines[i + 1].lstrip())
for l in lines[i + 1:]:
    if l.strip() and len(l) - len(l.lstrip()) < indent:
        break
    print(l[indent:] if l.strip() else "")
PY

dc="$tmp/diff-cover"
uv venv -q --python 3.12 "$dc" && uv pip install -q --python "$dc/bin/python" diff-cover==9.7.1 \
  || { echo "  FAIL  diff-cover 9.7.1 did not install (it needs the network)"; exit 1; }

# fixture <dir> <python> [pyproject tail] [extra packages]: a project whose
# last commit is the pull request, its environment synced with coverage.
fixture() {
  local d="$1" py="$2" tail="${3:-}" extra="${4:-}"
  mkdir -p "$d/src/pkg" "$d/tests"
  printf '[project]\nname = "pkg"\nversion = "0"\nrequires-python = ">=3.11"\n\n[tool.pytest.ini_options]\npythonpath = ["src"]\n%s' "$tail" > "$d/pyproject.toml"
  printf '.venv/\n.coverage*\n*.xml\n' > "$d/.gitignore"
  printf 'def base():\n    return 1\n' > "$d/src/pkg/__init__.py"
  printf 'from pkg import base\n\n\ndef test_base():\n    assert base() == 1\n' > "$d/tests/test_base.py"
  git -C "$d" init -q -b main && git -C "$d" add -A && git -C "$d" -c user.name=t -c user.email=t@t commit -qm base
  cat >> "$d/src/pkg/__init__.py" <<'SRC'


def covered(x):
    y = x + 1
    return y


def uncovered(x):
    return x * 2


def part(x):
    if x > 0:
        return "pos"
    return "neg"
SRC
  printf 'from pkg import covered, part\n\n\ndef test_new():\n    assert covered(1) == 2\n    assert part(1) == "pos"\n' > "$d/tests/test_new.py"
  git -C "$d" add -A && git -C "$d" -c user.name=t -c user.email=t@t commit -qm change
  uv venv -q --python "$py" "$d/.venv" && uv pip install -q --python "$d/.venv/bin/python" pytest coverage==7.10.7 $extra
}
report() { # <dir> <json>: coverage.xml, then diff-cover's JSON against the base
  (cd "$1" && uv run --no-sync coverage xml -q -o "$1/coverage.xml" && "$dc/bin/diff-cover" "$1/coverage.xml" --compare-branch=HEAD^1 --format "json:$2" >/dev/null)
}
# compare <label> <python> <expected core line> [pyproject tail] [extra packages]
compare() {
  local label="$1" py="$2" want="$3" d="$tmp/p$((pass + fail))"
  fixture "$d" "$py" "${4:-}" "${5:-}" >/dev/null 2>&1 || { bad "$label: the fixture did not install"; return; }
  rm -f "$tmp/before.json" "$tmp/after.json"
  (cd "$d" && uv run --no-sync coverage run --branch --source=src -m pytest -q >/dev/null 2>&1); report "$d" "$tmp/before.json"
  rm -f "$d/.coverage"
  local rt="$d.rt"; mkdir -p "$rt"; date +%s > "$rt/test.started"
  out="$(cd "$d" && env RUNNER_TEMP="$rt" COV=success LIMIT=10 TEST_MARGIN_SECONDS=120 bash --noprofile --norc -eo pipefail "$tmp/step.sh" 2>&1)"; local rc=$?
  report "$d" "$tmp/after.json"
  if [ "$rc" != 0 ] || [ ! -s "$tmp/before.json" ] || [ ! -s "$tmp/after.json" ]; then bad "$label: the step exited $rc, or a report is missing" "$out"; return; fi
  if ! python3 - "$tmp/before.json" "$tmp/after.json" <<'PY'; then bad "$label: diff-cover's report changed" "$(cat "$tmp/before.json"; echo; cat "$tmp/after.json")"; return; fi
import json, sys
a, b = (json.load(open(f)) for f in sys.argv[1:3])
sys.exit(a != b or not a.get("src_stats"))
PY
  python3 - "$tmp/after.json" <<'PY' || bad "$label: the fixture's report is not one covered, one uncovered and a partly taken branch" "$(cat "$tmp/after.json")"
import json, sys
s = json.load(open(sys.argv[1]))["src_stats"]["src/pkg/__init__.py"]
sys.exit(not (s["violation_lines"] and s["covered_lines"]))
PY
  if grep -qxF -- "$want" <<<"$out"; then
    ok "$label: diff-cover's report identical, and the log says: $want"
  else bad "$label: the log does not say which core measured" "$out"; fi
  [ -z "${SHOW:-}" ] || printf '%s\n' "$out" | grep '^coverage measured'
}

echo "-- the core line, read with the step's own expression"
# coverage writes `{pid:5d}.{tid:04x}: ` before each debug line with `pid`:
# the thread id is hexadecimal, so a run passes or not by chance unless the
# expression takes its letters (seen once on GitHub's runner).
expr="$(grep -o "sed -nE '[^']*core[^']*'" "$wf" | head -1 | sed "s/^sed -nE '//; s/'$//")"
got="$(printf '%s\n' '                     core: SysMonitor' ' 4821.a1f3:                      core: CTracer' '123456.00ff:   core: PyTracer' 'other: x' | sed -nE "$expr" | tr '\n' ' ')"
[ "$got" = "SysMonitor CTracer PyTracer " ] && ok "the core line is read plain and with a pid and a hexadecimal thread id" \
  || bad "the step's expression reads the core lines as '$got'" "$expr"
gl="$(grep -o "sed -nE '[^']*core[^']*'" "$root/gitlab/python-ci.yml" | sort -u)"
[ "$gl" = "sed -nE '$expr'" ] && ok "GitLab's run_pytest reads the core line with the same expression" || bad "GitLab's expression differs" "$gl"

echo "-- the changed-lines report, before and after (#1438)"
compare "Python 3.12" 3.12 "coverage measured lines with sys.monitoring (COVERAGE_CORE=sysmon)"
compare "Python 3.12, branch = true in the project" 3.12 \
  "coverage measured lines with its CTracer, not sys.monitoring: the project's coverage configuration sets branch = true, which sys.monitoring measures only from Python 3.14; the run is slower and the report the same" \
  $'\n[tool.coverage.run]\nbranch = true\n'
compare "Python 3.12, dynamic_context in the project" 3.12 \
  "coverage measured lines with its CTracer, not sys.monitoring: the project's coverage configuration sets dynamic_context, which sys.monitoring does not support yet; the run is slower and the report the same" \
  $'\n[tool.coverage.run]\ndynamic_context = "test_function"\n'
compare "Python 3.12, concurrency = greenlet in the project" 3.12 \
  "coverage measured lines with its CTracer, not sys.monitoring: the project's coverage configuration sets concurrency = greenlet, which sys.monitoring refuses" \
  $'\n[tool.coverage.run]\nconcurrency = ["greenlet", "thread"]\n' "greenlet"
compare "Python 3.12, core = ctrace chosen by the project" 3.12 \
  "coverage measured lines with its CTracer, not sys.monitoring: the project's coverage configuration chooses core = ctrace" \
  $'\n[tool.coverage.run]\ncore = "ctrace"\n'
compare "Python 3.12, a debug option and a debug_file of the project's own" 3.12 \
  "coverage measured lines with sys.monitoring (COVERAGE_CORE=sysmon)" \
  $'\n[tool.coverage.run]\ndebug = ["pid"]\ndebug_file = "own-debug.txt"\n'
compare "Python 3.11" 3.11 "coverage measured lines with its CTracer, not sys.monitoring: Python 3.11 has no sys.monitoring"

echo "-- the 15 slowest tests in the step's log (#1519)"
# Real pytest: the list's header is in the log under coverage and without
# it, and pytest's exit code is the step's. A project's own --durations in
# addopts comes before the command line's, so the workflow's 15 shows.
# durations <label> <COV> <pyproject tail> <want rc> [a failing test]
durations() {
  local label="$1" cov="$2" tail="$3" want="$4" d="$tmp/d$((pass + fail))"
  fixture "$d" 3.12 "$tail" >/dev/null 2>&1 || { bad "$label: the fixture did not install"; return; }
  [ -z "${5:-}" ] || printf 'def test_fails():\n    assert False\n' > "$d/tests/test_fails.py"
  local rt="$d.rt"; mkdir -p "$rt"; date +%s > "$rt/test.started"
  out="$(cd "$d" && env RUNNER_TEMP="$rt" COV="$cov" LIMIT=10 TEST_MARGIN_SECONDS=120 bash --noprofile --norc -eo pipefail "$tmp/step.sh" 2>&1)"; local rc=$?
  if [ "$rc" = "$want" ] && grep -q "= slowest 15 durations =" <<<"$out" && ! grep -q "slowest [0-9]* durations" <<<"$(grep -v "slowest 15 durations" <<<"$out")"; then
    ok "$label: the log lists the slowest 15, the step exits $rc"
  else bad "$label: exit $rc (want $want), or the log's list is not the slowest 15" "$out"; fi
}
durations "a push, no coverage" skipped "" 0
durations "a pull request, under coverage" success "" 0
durations "a push, a failing test" skipped "" 1 fails
durations "a pull request, a failing test" success "" 1 fails
durations "the project's addopts sets --durations=3" skipped $'addopts = "--durations=3"\n' 0
durations "the project's addopts sets --durations=3, under coverage" success $'addopts = "--durations=3"\n' 0

echo
echo "  $pass passed, $fail failed"
[ "$fail" = 0 ]
