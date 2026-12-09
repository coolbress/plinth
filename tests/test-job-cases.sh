#!/usr/bin/env bash
# `ci / test`'s time limit and where it runs coverage (#941). The steps are
# extracted from python-ci.yml and run as the runner runs them, with `uv`
# stubbed: the stub logs its arguments, and a pytest it runs sleeps
# $STUB_SLEEP seconds, then exits $STUB_RC. So the rule tested is the rule
# shipped: on a push pytest runs without coverage, on a pull request under
# it; the job's limit is the test-timeout-minutes input; pytest and each
# extra version stop at what is left of it less the margin kept for the steps
# after them, and Verdict says it was the limit, not a test.
#
# Measured on GitHub before this was built (probe runs listed in #941's
# pull request): a step's own timeout-minutes kills the step's shell only, and the
# pytest it started kept running into the later steps; `+` is not an
# expression operator; 0 and 400 are accepted as timeout-minutes without a
# word. Hence coreutils `timeout` in the shell and a range check of our own.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
wf="$root/.github/workflows/python-ci.yml"
command -v timeout >/dev/null || { echo "  FAIL  coreutils timeout is needed (brew install coreutils)"; exit 1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/test-job.XXXXXX")" || { echo "test-job-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        | /'; }

# A step's `run: |` block, dedented, by job and step id or name.
job_step() {
  python3 - "$wf" "$1" "$2" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
job, name = sys.argv[2], sys.argv[3]
j = next((i for i, l in enumerate(lines) if l == f"  {job}:"), None)
end = next((i for i in range(j + 1, len(lines)) if lines[i][:3].strip() and lines[i].startswith("  ") and not lines[i].startswith("   ")), len(lines)) if j is not None else 0
at = next((i for i in range(j or 0, end) if lines[i].strip() in (f"- name: {name}", f"- id: {name}")), None)
if j is None or at is None:
    sys.exit(f"step not found: {job} / {name}")
i = next(k for k in range(at, end) if lines[k].strip() == "run: |")
indent = None
for l in lines[i + 1:end]:
    if l.strip() and indent is None:
        indent = len(l) - len(l.lstrip())
    if l.strip() and len(l) - len(l.lstrip()) < indent:
        break
    print(l[indent:] if l.strip() else "")
PY
}
# The test job's text, from `  test:` to the next job.
job_text() {
  python3 - "$wf" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
j = lines.index("  test:")
end = next(i for i in range(j + 1, len(lines)) if re.match(r"^  [a-z]", lines[i]))
print("\n".join(lines[j:end]))
PY
}
for s in limit pytest extra Verdict; do
  name="$s"; [ "$s" = limit ] && name="Time limit"; [ "$s" = pytest ] && name="pytest on .python-version"; [ "$s" = extra ] && name="Also on the extra Python versions"
  job_step test "$name" > "$tmp/$s.sh" || { echo "  FAIL  test / $name: step not found in python-ci.yml"; exit 1; }
done
job_step test "Changed lines under the tests" > "$tmp/changed.sh" || { echo "  FAIL  the changed-lines step was not found"; exit 1; }
job_text > "$tmp/job.yml"

echo "-- the job's own limit is the input"
grep -qx '    timeout-minutes: ${{ inputs.test-timeout-minutes }}' "$tmp/job.yml" \
  && ok "the test job's timeout-minutes is the test-timeout-minutes input" \
  || bad "the test job's timeout-minutes is not \${{ inputs.test-timeout-minutes }}" "$(grep -n timeout-minutes "$tmp/job.yml")"
python3 - "$wf" <<'PY' && ok "test-timeout-minutes is a number input whose default is 10" || bad "test-timeout-minutes is not a number input defaulting to 10"
import re, sys
text = open(sys.argv[1], encoding="utf-8").read().split("\njobs:\n", 1)[0]
m = re.search(r"^      test-timeout-minutes:\n((?:        .*\n|\s*\n)+)", text, re.M)
sys.exit(not (m and re.search(r"^        type: number$", m.group(1), re.M) and re.search(r"^        default: 10$", m.group(1), re.M)))
PY
margin="$(sed -n 's/^      TEST_MARGIN_SECONDS: "\([0-9]*\)"$/\1/p' "$tmp/job.yml")"
[ -n "$margin" ] && ok "the margin kept for the steps after pytest is named: $margin s" \
  || { bad "the job names no TEST_MARGIN_SECONDS"; margin=120; }
# The first step records the start, before the checkout.
first="$(grep -m1 -E '^      - (name|id|uses):' "$tmp/job.yml")"
[ "$first" = "      - name: Time limit" ] && ok "Time limit is the job's first step" || bad "the job's first step is not Time limit" "$first"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/uv" <<'SH'
#!/usr/bin/env bash
echo "uv $*" >> "$UVLOG"
case " $* " in
  *" python - "*) exit 10 ;;   # coverage's configuration names no source
  *pytest*) [ "${STUB_SLEEP:-0}" = 0 ] || exec sleep "$STUB_SLEEP"; exit "${STUB_RC:-0}" ;;
esac
exit 0
SH
chmod +x "$tmp/bin/uv"

# run <step> [VAR=value...]: runs a step as the runner does, in a fresh
# RUNNER_TEMP unless KEEP=1; sets $out, $rc and $summary.
n=0
fresh() { n=$((n+1)); rt="$tmp/rt$n"; mkdir -p "$rt"; : > "$rt/uv.log"; }
run() {
  local s="$1"; shift
  [ -n "${KEEP:-}" ] || fresh
  : > "$rt/summary"
  rc=0
  out="$(cd "$tmp" && env PATH="$tmp/bin:$PATH" RUNNER_TEMP="$rt" GITHUB_STEP_SUMMARY="$rt/summary" UVLOG="$rt/uv.log" \
    TEST_MARGIN_SECONDS="$margin" "$@" bash --noprofile --norc -eo pipefail "$tmp/$s.sh" 2>&1)" || rc=$?
  summary="$(cat "$rt/summary")"
}
started() { # <seconds ago>: the job started then
  echo $(( $(date +%s) - $1 )) > "$rt/test.started"
}

echo "-- the input's range"
for v in 1 10 20 360; do
  run limit LIMIT="$v"
  [ "$rc" = 0 ] && [ -s "$rt/test.started" ] && ok "test-timeout-minutes $v is taken and the start recorded" || bad "test-timeout-minutes $v (exit $rc)" "$out"
done
for v in 0 361 400 2.5 ""; do
  run limit LIMIT="$v"
  if [ "$rc" != 0 ] && printf '%s' "$out" | grep -q "test-timeout-minutes" && printf '%s' "$out" | grep -q "1 to 360"; then ok "test-timeout-minutes '$v' fails, naming the input and its range"
  else bad "test-timeout-minutes '$v' (exit $rc)" "$out"; fi
done

echo "-- coverage only on a pull request"
python3 - "$tmp/job.yml" <<'PY' && ok "Install coverage runs only on a pull request" || bad "Install coverage is not limited to a pull request"
import re, sys
job = open(sys.argv[1], encoding="utf-8").read()
step = job.split("- name: Install coverage", 1)[1].split("\n      - ", 1)[0]
sys.exit(not re.search(r"^        if: \$\{\{ github\.event\.pull_request \}\}$", step, re.M))
PY
fresh; started 5; KEEP=1 run pytest LIMIT=10 COV=skipped
if [ "$rc" = 0 ] && grep -qx "uv run pytest --durations=15" "$rt/uv.log" && ! grep -q coverage "$rt/uv.log"; then ok "a push (coverage not installed) runs plain pytest, its 15 slowest tests listed (#1519)"
else bad "a push did not run plain pytest (exit $rc)" "$out"$'\n'"$(cat "$rt/uv.log")"; fi
run changed PR= COV=skipped PYTEST=success
grep -qx "pass: changed lines ran under the tests, does not apply (not a pull request)" "$rt/changed.verdict" \
  && ok "a push: the changed-lines line still reads does not apply" || bad "a push: the changed-lines line changed" "$(cat "$rt/changed.verdict" 2>&1)"
fresh; started 5; KEEP=1 run pytest LIMIT=10 COV=success
if [ "$rc" = 0 ] && grep -qx "uv run --no-sync coverage run --source=. -m pytest --durations=15" "$rt/uv.log"; then ok "a pull request runs pytest under coverage, its 15 slowest tests listed (#1519)"
else bad "a pull request did not run pytest under coverage (exit $rc)" "$out"$'\n'"$(cat "$rt/uv.log")"; fi

echo "-- the time limit"
for v in 1 2; do
  fresh; started 5; KEEP=1 run pytest LIMIT="$v" COV=skipped
  if [ "$rc" = 0 ] && grep -qx "uv run pytest --durations=15" "$rt/uv.log"; then ok "a $v-minute limit still runs pytest (the margin is a fifth of it)"
  else bad "a $v-minute limit ran no pytest (exit $rc)" "$out"; fi
done
verdict() { KEEP=1 run Verdict SYNC=success PYTEST="$1" EXTRA="${2:-skipped}" VERSIONS="${3:-}" WEB=false PG=skipped LIMIT=1 LIMIT_OUTCOME=success; }
fresh
started $(( 60 - 12 - 3 ))   # a 1-minute limit keeps a fifth, 12 s
KEEP=1 run pytest LIMIT=1 COV=skipped STUB_SLEEP=60
if [ "$rc" != 0 ] && [ -s "$rt/pytest.time-limit" ] && printf '%s' "$out" | grep -q "::error::"; then ok "pytest past what is left of the limit is stopped (exit $rc) and says so"
else bad "pytest past the limit (exit $rc)" "$out"; fi
# #983: measure what takes the time before raising the limit.
case "$(printf '%s\n' "$out" | grep "::error::")" in
  *"uv run pytest --durations=20"*"raise test-timeout-minutes"*"moves between runs of the same commit"*) ok "the stop line names uv run pytest --durations=20 before raising the limit" ;;
  *) bad "the stop line does not say to measure before raising the limit" "$out" ;;
esac
verdict failure
line="$(printf '%s\n' "$summary" | grep "^- fail: pytest on .python-version")"
case "$line" in
  "- fail: pytest on .python-version, stopped at the time limit"*"1-minute"*"test-timeout-minutes"*"less 12 s"*"not a failing test"*"uv run pytest --durations=20"*"raise test-timeout-minutes"*"moves between runs of the same commit"*) ok "Verdict says the time limit stopped pytest, with the minutes, the input and the measuring step" ;;
  *) bad "Verdict's pytest line" "$summary" ;;
esac

fresh
started 60
KEEP=1 run pytest LIMIT=1 COV=skipped
if [ "$rc" != 0 ] && [ -s "$rt/pytest.time-limit" ] && ! grep -q pytest "$rt/uv.log"; then ok "no time left: pytest does not start and the limit is the reason"
else bad "no time left (exit $rc)" "$out"$'\n'"$(cat "$rt/uv.log")"; fi

fresh; started 5; KEEP=1 run pytest LIMIT=10 COV=skipped STUB_RC=1
verdict failure
if [ "$rc" = 0 ] && printf '%s\n' "$summary" | grep -qx -- "- fail: pytest on .python-version"; then ok "a failing test is still a plain fail line"
else bad "a failing test's line" "$summary"; fi

fresh
started $(( 60 - 12 - 3 ))   # a 1-minute limit keeps a fifth, 12 s
KEEP=1 run extra LIMIT=1 VERSIONS="3.13 3.14" STUB_SLEEP=60
if [ "$rc" != 0 ] && [ -s "$rt/extra.time-limit" ] && [ "$(grep -c pytest "$rt/uv.log")" = 1 ]; then ok "an extra version past the limit is stopped, and the next one does not start"
else bad "extra versions past the limit (exit $rc)" "$out"$'\n'"$(cat "$rt/uv.log")"; fi
verdict success failure "3.13 3.14"
line="$(printf '%s\n' "$summary" | grep "pytest on 3.13 3.14")"
case "$line" in
  "- fail: pytest on 3.13 3.14, stopped at the time limit"*"test-timeout-minutes"*) ok "Verdict says the time limit stopped the extra versions" ;;
  *) bad "Verdict's extra-versions line" "$summary" ;;
esac

echo "-- the time each run used, and a warning past one half (#1437)"
# The stub sleeps STUB_SLEEP seconds; the job "started" a known time ago.
# With a 1-minute limit the margin is 12 s, so pytest may use 48 s; one half is 24 s.
timed() { # <label>: runs the stub pytest steps, then Verdict; sets $out (Verdict's), $summary, $warns
  local cov="$1" sleep1="$2" versions="${3:-}" sleep2="${4:-0}"
  fresh; started 0
  local p; KEEP=1 run pytest LIMIT=1 COV="$cov" STUB_SLEEP="$sleep1"
  [ "$rc" = 0 ] && p=success || p=failure
  local e=skipped
  if [ -n "$versions" ]; then KEEP=1 run extra LIMIT=1 VERSIONS="$versions" STUB_SLEEP="$sleep2"; [ "$rc" = 0 ] && e=success || e=failure; fi
  echo "pass: changed lines ran under the tests, does not apply (not a pull request)" > "$rt/changed.verdict"
  KEEP=1 run Verdict SYNC=success PYTEST="$p" EXTRA="$e" VERSIONS="$versions" WEB=false PG=skipped LIMIT=1 LIMIT_OUTCOME=success
  warns="$(printf '%s\n' "$out" | grep -c '^::warning::' || true)"
}
timed skipped 2
if printf '%s\n' "$summary" | grep -qE -- '^- time: pytest on \.python-version, [0-9]+ s$' \
   && printf '%s\n' "$summary" | grep -qE -- '^- time: [0-9]+ s in all, [0-9]+% of the 48 s pytest may use \(the 1-minute limit less 12 s\)$' \
   && [ "$warns" = 0 ]; then ok "below one half, a push: one line per run and the total share, no annotation"
else bad "below one half, a push (warnings $warns)" "$summary"$'\n'"$out"; fi
timed success 2
printf '%s\n' "$summary" | grep -qE -- '^- time: pytest on \.python-version, [0-9]+ s, under coverage$' \
  && ok "a pull request: the run under coverage is named" || bad "a pull request's time line" "$summary"
timed failure 2
printf '%s\n' "$summary" | grep -qE -- '^- time: pytest on \.python-version, [0-9]+ s$' \
  && ok "coverage not installed on a pull request: the run is not called under coverage" || bad "coverage not installed: time line" "$summary"
timed skipped 1 "3.13" 1
if printf '%s\n' "$summary" | grep -qE -- '^- time: pytest on \.python-version, [0-9]+ s$' \
   && printf '%s\n' "$summary" | grep -qE -- "^- time: pytest on python 3\\.13, [0-9]+ s, uv's setup of that Python and its environment included$" \
   && [ "$(printf '%s\n' "$summary" | grep -c -- '^- time: ')" = 3 ]; then ok "two versions: one line each, and one total"
else bad "two versions' time lines" "$summary"; fi
timed skipped 26
w="$(printf '%s\n' "$out" | grep '^::warning::' || true)"; w="${w//%25/%}"
case "$w" in
  "::warning::time: pytest used "*"% of the 48 s it may use"*"more than one half"*"pytest on .python-version "*" s"*"step's log lists its 15 slowest tests"*"an extra version runs the suite once more"*"under coverage"*)
    [ "$warns" = 1 ] && [ "$rc" = 0 ] && printf '%s\n' "$summary" | grep -qF -- "- ${w#::warning::}" \
      && ok "above one half: one warning annotation with the seconds and the next step, the same line in the summary, the step passes" \
      || bad "above one half (warnings $warns, exit $rc)" "$summary"$'\n'"$out" ;;
  *) bad "above one half: the warning" "$out" ;;
esac
printf '%s\n' "$summary" | grep -q '^- fail' && bad "the warning turned into a fail line" "$summary" || ok "the warning never fails the check"
# Nine not-yet-confirmed lines and the time warning: still nine annotations, then the count.
fresh; started 0
KEEP=1 run pytest LIMIT=1 COV=skipped STUB_SLEEP=26
for i in 1 2 3 4 5 6 7 8 9; do echo "not yet confirmed: line $i. Why: x. What confirms it: y." ; done > "$rt/changed.verdict"
KEEP=1 run Verdict SYNC=success PYTEST=success EXTRA=skipped VERSIONS= WEB=false PG=skipped LIMIT=1 LIMIT_OUTCOME=success
n_ann="$(printf '%s\n' "$out" | grep -c '^::warning::' || true)"
[ "$n_ann" = 10 ] && printf '%s\n' "$out" | grep -q '^::warning::time: pytest used' && printf '%s\n' "$out" | grep -q '^::warning::1 more ' \
  && ok "with nine other warnings the time warning is among the step's nine, the tenth says how many more" \
  || bad "annotation count with the time warning ($n_ann)" "$out"
# One second past one half reads above 50%: the share is rounded up.
fresh; started 0; printf '.python-version\t25\t\n' > "$rt/test.times"
echo "pass: changed lines ran under the tests, does not apply (not a pull request)" > "$rt/changed.verdict"
KEEP=1 run Verdict SYNC=success PYTEST=success EXTRA=skipped VERSIONS= WEB=false PG=skipped LIMIT=1 LIMIT_OUTCOME=success
printf '%s\n' "$out" | grep -q '^::warning::time: pytest used 53%25 of the 48 s' && ok "past one half the share reads above 50% (25 of 48 s: 53%)" || bad "rounding past one half" "$out"
fresh; started 0; printf '.python-version\t24\t\n' > "$rt/test.times"
echo "pass: changed lines ran under the tests, does not apply (not a pull request)" > "$rt/changed.verdict"
KEEP=1 run Verdict SYNC=success PYTEST=success EXTRA=skipped VERSIONS= WEB=false PG=skipped LIMIT=1 LIMIT_OUTCOME=success
! printf '%s\n' "$out" | grep -q '^::warning::' && printf '%s\n' "$summary" | grep -q -- '- time: 24 s in all, 50% of the 48 s' && ok "exactly one half: no annotation" || bad "exactly one half" "$out"
# A limit that is not whole minutes: no arithmetic error, Verdict as before.
fresh; printf '.python-version\t5\t\n' > "$rt/test.times"
KEEP=1 run Verdict SYNC=success PYTEST=success EXTRA=skipped VERSIONS= WEB=false PG=skipped LIMIT=2.5 LIMIT_OUTCOME=failure
[ "$rc" = 0 ] && ! printf '%s\n' "$out" | grep -q 'syntax error' && printf '%s\n' "$summary" | grep -q "fail: test-timeout-minutes, '2.5'" \
  && ok "a limit of 2.5: no arithmetic error, no time share, the input's fail line as before" || bad "a limit of 2.5" "$out"
# At the limit: the error and Verdict's next: line give the seconds and say what to read before a re-run.
fresh
started $(( 60 - 12 - 3 ))
KEEP=1 run pytest LIMIT=1 COV=skipped STUB_SLEEP=60
err="$(printf '%s\n' "$out" | grep '^::error::' || true)"
case "$err" in
  *"pytest on .python-version "*" s"*"read these seconds and the time lines of earlier runs"*"before a re-run"*) ok "at the limit: the step's error gives the seconds and says to read them and earlier runs before a re-run" ;;
  *) bad "at the limit: the step's error" "$out" ;;
esac
verdict failure
nxt="$(printf '%s\n' "$out" | sed -n 's/^next: //p')"
case "$nxt" in
  *"uv run pytest --durations=20"*"pytest on .python-version "*" s"*"earlier runs"*"before a re-run"*"says nothing about the growth"*) ok "at the limit: Verdict's next: line gives the seconds and says to read them and earlier runs first" ;;
  *) bad "at the limit: Verdict's next: line" "$out" ;;
esac
printf '%s\n' "$out" | grep -q '^::warning::time:' && bad "at the limit a time warning was added beside the error" "$out" || ok "at the limit: the error, no separate time warning"
e="$(printf '%s\n' "$out" | grep '^::error title=ci / test::' || true)"
[ -n "$e" ] && [ "${#e}" -le 340 ] && ok "at the limit: the job's one error annotation stays short (${#e} characters)" || bad "at the limit: the error annotation" "$out"
# No pytest ran (uv sync failed): no time lines, and Verdict still says what failed.
fresh
KEEP=1 run Verdict SYNC=failure PYTEST=skipped EXTRA=skipped VERSIONS= WEB=false PG=skipped LIMIT=10 LIMIT_OUTCOME=success
[ "$rc" = 0 ] && printf '%s\n' "$summary" | grep -qx -- "- fail: uv sync --locked" && ! printf '%s\n' "$summary" | grep -q -- '^- time:' \
  && ok "no pytest ran: no time line, and the Verdict is as before" || bad "no pytest ran (exit $rc)" "$summary"$'\n'"$out"

echo
echo "  $pass passed, $fail failed"
[ "$fail" = 0 ]
