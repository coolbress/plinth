#!/usr/bin/env bash
# Verdicts of scripts/merge-when-green.sh against a fake `gh`. The fake answers
# with JSON fixtures and runs the script's own --jq filters through jq, so the
# filters are tested, not copied. Each case says whether a merge must happen;
# the fake records the `gh pr merge` call, so "no merge" is checked, not assumed.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Every run goes through $work/mwg (#1467): it keeps each run's stderr and exit
# status, and the check at the end reads them all, so every stop a case reaches
# is held to one `reason:` line. MWG_SCRIPT runs another copy of the script
# (the one tests/fixtures/merge-when-green-before/ was recorded with).
real="${MWG_SCRIPT:-$root/scripts/merge-when-green.sh}"
command -v jq >/dev/null || { echo "  FAIL  jq is needed to run the fake gh's filters"; exit 1; }

work="$(mktemp -d)" || { echo "merge-when-green-cases: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
MWG_RUNS="$work/runs"; MWG_REAL="$real"; export MWG_RUNS MWG_REAL; mkdir -p "$MWG_RUNS"
cat >"$work/mwg" <<'EOF'
#!/usr/bin/env bash
# One run of the script, its stderr kept as well as passed on, its exit status kept.
n=$(( $(cat "$MWG_RUNS/n" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$MWG_RUNS/n"
printf '%s\n' "$*" >"$MWG_RUNS/$n.args"
{ bash "$MWG_REAL" "$@" 2>&1 1>&3 3>&- | tee "$MWG_RUNS/$n.err" >&2; echo "${PIPESTATUS[0]}" >"$MWG_RUNS/$n.rc"; } 3>&1
exit "$(cat "$MWG_RUNS/$n.rc")"
EOF
script="$work/mwg"
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Fake gh: fixtures in $FX. `--jq F` is applied with jq to the fixture's JSON.
fx="$FX"; jqf=""; args=("$@")
printf '%s\n' "$*" >>"$fx/calls"
for ((i=0; i<${#args[@]}; i++)); do [ "${args[$i]}" = --jq ] && jqf="${args[$((i+1))]}"; done
out() { if [ -n "$jqf" ]; then jq -r "$jqf" "$1"; else cat "$1"; fi; }
case "$1 $2" in
  "repo view") echo "o/r" ;;
  "pr view")
    case "$*" in
      *"state,mergeCommit"*) out "$fx/after.json" ;;
      *"--json mergeable "*) [ ! -f "$fx/mergeable_fail" ] || { echo "HTTP 502" >&2; exit 1; }; out "$fx/pr.json" ;;
      *) out "$fx/pr.json" ;;
    esac ;;
  "pr checks")
    # hook_checks: run once at the first read of the checks, which comes after the first --expect-head comparison.
    [ ! -f "$fx/hook_checks" ] || { mv "$fx/hook_checks" "$fx/hook_checks.ran"; bash "$fx/hook_checks.ran" >/dev/null 2>&1; }
    # checks_fail_once: the next read of the checks fails, the ones after it do not.
    [ ! -f "$fx/checks_fail_once" ] || { rm "$fx/checks_fail_once"; echo "HTTP 502" >&2; exit 1; }
    case "$*" in
      # required.json: what --required reports, when the case says (#1407); otherwise every check is required.
      *"--required"*) if [ -f "$fx/required.json" ]; then out "$fx/required.json"; else out "$fx/checks.json"; fi ;;
      *)
        # checks_late: how many more reads see no checks yet on the new head.
        n="$(cat "$fx/checks_late" 2>/dev/null || echo 0)"
        # pending_reads: how many more reads see pending.json before checks.json.
        k="$(cat "$fx/pending_reads" 2>/dev/null || echo 0)"
        if [ "$n" -gt 0 ]; then echo $((n - 1)) >"$fx/checks_late"; echo '[]' >"$fx/none.json"; out "$fx/none.json"
        elif [ "$k" -gt 0 ]; then echo $((k - 1)) >"$fx/pending_reads"; out "$fx/pending.json"
        else out "$fx/checks.json"; fi ;;
    esac ;;
  "pr merge")
    # GitHub answers 409 to --match-head-commit on a head that is not the
    # pull request's now; merge_head stands for a commit pushed meanwhile.
    for ((i=0; i<${#args[@]}; i++)); do [ "${args[$i]}" = --match-head-commit ] && want="${args[$((i+1))]}"; done
    now="$(cat "$fx/merge_head" 2>/dev/null || jq -r .headRefOid "$fx/pr.json")"
    if [ -n "${want:-}" ] && [ "$want" != "$now" ]; then
      echo "GraphQL: Head branch was modified. Review and try the merge again. (mergePullRequest)" >&2; exit 1
    fi
    rc="$(cat "$fx/merge_rc" 2>/dev/null || echo 0)"
    [ "$rc" = 0 ] && printf '%s\n' "$*" >"$fx/merged"
    # base_after_merge: the pull request was retargeted in the moment before GitHub merged it.
    [ ! -f "$fx/base_after_merge" ] || { jq --arg b "$(cat "$fx/base_after_merge")" '.baseRefName = $b' "$fx/pr.json" >"$fx/p" && mv "$fx/p" "$fx/pr.json"; }
    [ ! -f "$fx/merge_err" ] || cat "$fx/merge_err" >&2
    exit "$rc" ;;
  api*)
    case "$*" in
      *"/compare/"*"--jq .status")
        # Whether the second commit holds the first, read from the --expect-head case's origin.
        [[ "$*" =~ compare/([0-9a-f]+)\.\.\.([0-9a-f]+) ]]
        if git -C "$fx-origin.git" merge-base --is-ancestor "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" 2>/dev/null; then echo ahead; else echo diverged; fi ;;
      *"/compare/"*)
        # One behind_by per call from $fx/behind, the last one repeating.
        [ -s "$fx/behind" ] || { echo "HTTP 404" >&2; exit 1; }
        printf '{"behind_by":%s}' "$(head -n1 "$fx/behind")" >"$fx/compare.json"
        [ "$(wc -l <"$fx/behind")" -le 1 ] || { sed 1d "$fx/behind" >"$fx/b" && mv "$fx/b" "$fx/behind"; }
        out "$fx/compare.json" ;;
      *"/update-branch"*)
        [[ "$*" =~ expected_head_sha=([0-9a-z]+) ]] || { echo "HTTP 422: no expected_head_sha" >&2; exit 1; }
        if [ "${BASH_REMATCH[1]}" != "$(jq -r .headRefOid "$fx/pr.json")" ] || [ -f "$fx/update_moved" ]; then
          echo "gh: expected head sha didn't match current head ref. (HTTP 422)" >&2; exit 1
        fi
        if [ -f "$fx/new_head" ]; then
          jq -r .headRefOid "$fx/pr.json" >"$fx/old_head"
          jq --arg h "$(cat "$fx/new_head")" '.headRefOid = $h' "$fx/pr.json" >"$fx/p" && mv "$fx/p" "$fx/pr.json"
          [ ! -f "$fx/checks-new.json" ] || cp "$fx/checks-new.json" "$fx/checks.json"
          [ ! -f "$fx/checks_late_n" ] || cp "$fx/checks_late_n" "$fx/checks_late"
        fi
        echo '{"message":"Updating pull request branch.","url":"https://github.com/o/r/pull/7"}' ;;
      *"/commits/"*"/check-runs"*)
        # The head's check runs (#1407), from $fx/check-runs.json; none there is a read that fails.
        [ -f "$fx/check-runs.json" ] || { echo "HTTP 502" >&2; exit 1; }; out "$fx/check-runs.json" ;;
      *"/commits/"*)
        # The first parent of the head the update made: the head before it, unless $fx/parent says otherwise.
        p="$(cat "$fx/parent" 2>/dev/null || cat "$fx/old_head")"
        printf '{"parents":[{"sha":"%s"}]}' "$p" >"$fx/commit.json"; out "$fx/commit.json" ;;
      *"/actions/jobs/"*"/rerun"*)
        rc="$(cat "$fx/rerun_rc" 2>/dev/null || echo 0)"
        [ "$rc" = 0 ] || { echo "HTTP 403: Resource not accessible" >&2; exit "$rc"; }
        [ ! -f "$fx/checks-after-rerun.json" ] || cp "$fx/checks-after-rerun.json" "$fx/checks.json" ;;
      *"/actions/workflows/e2e.yml/runs"*) [ -f "$fx/e2e.json" ] || { echo "HTTP 502" >&2; exit 1; }; out "$fx/e2e.json" ;;
      *"/actions/runs/"*"/jobs"*)
        [[ "$*" =~ runs/([0-9]+)/jobs ]]; f="$fx/jobs-${BASH_REMATCH[1]}.json"
        [ -f "$f" ] || f="$fx/no-jobs.json"; out "$f" ;;
      *"/actions/runs/"[0-9]*" --jq .status")
        # One Actions run's status, from $fx/run-<id>.json.
        [[ "$*" =~ runs/([0-9]+) ]]; f="$fx/run-${BASH_REMATCH[1]}.json"
        [ -f "$f" ] || { echo "HTTP 404" >&2; exit 1; }; out "$f" ;;
      *"/actions/runs -f head_sha="*)
        [[ "$*" =~ head_sha=([0-9a-z]+) ]]; f="$fx/runs-${BASH_REMATCH[1]}.json"
        [ -f "$f" ] || { echo "HTTP 502" >&2; exit 1; }; out "$f" ;;
      "api repos/o/r/pulls/7 --jq"*) out "$fx/pull.json" ;;
      *"/pulls/"*"/comments"*)
        [ ! -f "$fx/comments_fail_once" ] || { rm "$fx/comments_fail_once"; echo "HTTP 502" >&2; exit 1; }
        out "$fx/comments.json" ;;
      *"/pulls/"*"/reviews"*) [ -f "$fx/reviews.json" ] || exit 1; out "$fx/reviews.json" ;;
      *"/issues/"*"/comments"*) [ -f "$fx/icomments.json" ] || exit 1; out "$fx/icomments.json" ;;
      *"/activity"*) [ -f "$fx/activity.json" ] || exit 1; out "$fx/activity.json" ;;
      *"-X DELETE "*"/issues/"[0-9]*"/labels/"*)
        # Removes the label from the fixture; unlabel_fail refuses, as a token without the write does.
        [[ "$*" =~ issues/([0-9]+)/labels/([^ ]+) ]]; f="$fx/issue-${BASH_REMATCH[1]}.json"
        # unlabel_fail: empty refuses every removal, a label name refuses that one.
        if [ -f "$fx/unlabel_fail" ] && { [ ! -s "$fx/unlabel_fail" ] || [ "$(cat "$fx/unlabel_fail")" = "${BASH_REMATCH[2]}" ]; }; then
          echo "HTTP 403: Resource not accessible" >&2; exit 1
        fi
        jq --arg l "${BASH_REMATCH[2]}" 'if any(.labels[]; .name == $l) then .labels |= map(select(.name != $l)) else error("Label does not exist") end' \
          "$f" >"$f.new" && mv "$f.new" "$f" || { echo "HTTP 404: Label does not exist" >&2; exit 1; } ;;
      *"/issues/"[0-9]*)
        [[ "$*" =~ issues/([0-9]+) ]]; f="$fx/issue-${BASH_REMATCH[1]}.json"
        [ -f "$f" ] || exit 1
        # closes_late: the issue reads as closed from the second read on.
        if [ -f "$fx/closes_late" ] && [ "$jqf" = .state ]; then jq '.state = "closed"' "$f" >"$f.new" && mv "$f.new" "$f"; fi
        out "$f" ;;
      "api repos/o/r/rules/branches/main --jq"*) [ -f "$fx/rules.json" ] || exit 1; out "$fx/rules.json" ;;
      "api repos/o/r/rulesets/"*) [ -f "$fx/ruleset.json" ] || exit 1; out "$fx/ruleset.json" ;;
      "api repos/o/r/git/ref/heads/"*)
        # The base branch's tip as the repository names it, from $fx/base_tip.
        [ -s "$fx/base_tip" ] || { echo "HTTP 502" >&2; exit 1; }
        printf '{"object":{"sha":"%s"}}' "$(cat "$fx/base_tip")" >"$fx/ref.json"; out "$fx/ref.json" ;;
      "api repos/o/r --jq .permissions.admin") [ -f "$fx/repo.json" ] || exit 1; out "$fx/repo.json" ;;
      *) echo "fake gh: unexpected api $*" >&2; exit 1 ;;
    esac ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/bin/gh"

H=1111111111111111111111111111111111111111
green='[{"name":"ci / install","state":"SUCCESS"},{"name":"third-party / review","state":"SUCCESS"}]'

# setup <case-dir>: a pull request that should merge; each case then breaks one thing.
setup() {
  FX="$work/$1"; export FX; mkdir -p "$FX"
  printf '{"state":"OPEN","headRefOid":"%s","headRefName":"b","baseRefName":"main","body":"## What and why\\n\\nx"}' "$H" >"$FX/pr.json"
  printf '{"state":"MERGED","mergeCommit":{"oid":"abc"}}' >"$FX/after.json"
  printf '%s' "$green" >"$FX/checks.json"
  printf '[]' >"$FX/comments.json"
  printf '[]' >"$FX/reviews.json"; printf '[]' >"$FX/icomments.json"; printf '[]' >"$FX/activity.json"
  printf '{"user":{"login":"someone","type":"User"}}' >"$FX/pull.json"
  printf '{"jobs":[]}' >"$FX/no-jobs.json"
}

pass=0; fail=0
run() { # <merge|stop> <label> [script args...]
  local want="$1" label="$2"; shift 2
  local got rc a r=(--repo o/r)
  # o/r unless the case names a repository itself: a second --repo is a usage error.
  for a in "$@"; do [ "$a" != --repo ] || r=(); done
  PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_ANALYZE_WAIT=0 MERGE_UPDATE_WAIT=0 MERGE_CHECKS_WAIT=0 MERGE_STALL_WAIT=0 \
    MERGE_CLOSE_WAIT="${CLOSE_WAIT:-0}" bash "$script" 7 ${r[@]+"${r[@]}"} "$@" >"$FX/out" 2>&1; rc=$?
  if [ -f "$FX/merged" ]; then got=merge; else got=stop; fi
  # A merge exits 0; a stop exits non-zero and leaves no merge call behind.
  local ok=no
  if [ "$want" = merge ]; then [ "$got" = merge ] && [ "$rc" = 0 ] && ok=yes
  else [ "$got" = stop ] && [ "$rc" != 0 ] && ok=yes; fi
  if [ "$ok" = yes ]; then
    pass=$((pass+1)); printf '  PASS  %-5s %s\n' "$want" "$label"
  else
    fail=$((fail+1)); printf '  FAIL  %-5s %s  (got %s, exit %s)\n' "$want" "$label" "$got" "$rc"; sed 's/^/        /' "$FX/out"
  fi
}
# reason <label> <line>: the last run printed exactly one `reason:` line, this
# one, whole (#1467): a caller reads the value from it, not from the sentence.
reason() {
  if grep -qxF "$2" "$FX/out" && [ "$(grep -c '^reason: ' "$FX/out")" = 1 ]; then
    pass=$((pass+1)); echo "  PASS  reason $1"
  else fail=$((fail+1)); echo "  FAIL  reason $1 (want: $2)"; grep '^reason: ' "$FX/out" | sed 's/^/        /'; fi
}
# reason_head <label> <token>: the same, with head= the head the run read (its first line).
reason_head() { reason "$1" "reason: $2 head=$(sed -n 's/^pull request o\/r#7, head //p' "$FX/out" | head -n1)"; }

echo "-- merges"
setup ok; run merge "every check green, third-party / review among them, no comments"
if grep -q -- "--match-head-commit $H" "$FX/merged" && grep -q -- "--squash" "$FX/merged"; then
  pass=$((pass+1)); echo "  PASS  merge  pins the head and squashes"
else
  fail=$((fail+1)); echo "  FAIL  merge  pins the head and squashes: $(cat "$FX/merged")"
fi
setup answered
printf '[{"id":1,"in_reply_to_id":null,"path":"a","line":3,"body":"P2 x"},{"id":2,"in_reply_to_id":1,"path":"a","line":3,"body":"Fixed"}]' >"$FX/comments.json"
run merge "an inline comment with a reply"
setup norev; printf '[{"name":"ci / install","state":"SUCCESS"}]' >"$FX/checks.json"
run merge "no reviewer check, --no-reviewer given" --no-reviewer

echo "-- stops"
setup red; printf '[{"name":"ci / install","state":"FAILURE"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "a failed check"
setup pending; printf '[{"name":"ci / install","state":"PENDING"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "a check still pending"
# A skipped check is not a pass (#1496): it still stops, and the stop says
# why a re-run does not help and where the job goes instead.
setup skipped; printf '[{"name":"ci / install","state":"SUCCESS"},{"name":"deploy / pages","state":"SKIPPED"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "only a skipped check not green: stops"
if grep -qxF "STOP: SKIPPED"$'\t'"deploy / pages" "$FX/out" && grep -qF "skipped, not run: deploy / pages" "$FX/out" \
   && grep -qF "A re-run is skipped again" "$FX/out" && grep -qF "runs only on a push to the default branch (or on a tag)" "$FX/out" \
   && ! grep -qF "Fix what failed" "$FX/out" && grep -qx "reason: checks-skipped" "$FX/out"
then pass=$((pass+1)); echo "  PASS  stop  the skipped check named, a re-run said to be skipped again, the fix named"
else fail=$((fail+1)); echo "  FAIL  stop  the skipped-only stop's words:"; sed 's/^/        /' "$FX/out"; fi
setup skipred; printf '[{"name":"ci / install","state":"FAILURE"},{"name":"deploy / pages","state":"SKIPPED"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "a failed check and a skipped one: stops"
if grep -qF "Fix what failed" "$FX/out" && grep -qF "skipped, not run: deploy / pages" "$FX/out" \
   && grep -qF "runs once that one is fixed" "$FX/out" && grep -qF "is skipped again on a re-run" "$FX/out" \
   && grep -qx "reason: checks-red" "$FX/out"
then pass=$((pass+1)); echo "  PASS  stop  the failed check keeps its line, and the skipped one is named"
else fail=$((fail+1)); echo "  FAIL  stop  the failed-and-skipped stop's words:"; sed 's/^/        /' "$FX/out"; fi
# A pull request edited while closed, then reopened with no new commit (#1500):
# the edit's run skipped the calling job `ci` (its one admitted `if:`), and
# the `reopened` run then ran every `ci / <job>` on the same head. The later
# run of the calling job speaks for it; without one, the skip still stops.
skip_ci='{"name":"ci","workflow":"CI","state":"SKIPPED","startedAt":"2026-12-08T10:00:00Z","completedAt":"2026-12-08T10:00:00Z"}'
before='{"name":"ci / install","workflow":"CI","state":"SUCCESS","startedAt":"2026-12-08T09:00:00Z","completedAt":"2026-12-08T09:03:00Z"}'
after='{"name":"ci / install","workflow":"CI","state":"SUCCESS","startedAt":"2026-12-08T10:05:00Z","completedAt":"2026-12-08T10:08:00Z"}'
review='{"name":"third-party / review","state":"SUCCESS"}'
setup reopened; printf '[%s,%s,%s,%s]' "$skip_ci" "$before" "$after" "$review" >"$FX/checks.json"
run merge "a skipped calling job ci, then a later run of its ci / <job> checks, all green (#1500)"
if grep -qF "ci: skipped at 2026-12-08T10:00:00Z, then run again by a later ci / <job> run" "$FX/out"
then pass=$((pass+1)); echo "  PASS  merge  the skipped calling job is named, with the run that speaks for it"
else fail=$((fail+1)); echo "  FAIL  merge  the skipped calling job's line:"; sed 's/^/        /' "$FX/out"; fi
setup reopened-red; printf '[%s,%s,%s,%s]' "$skip_ci" "$before" "${after/SUCCESS/FAILURE}" "$review" >"$FX/checks.json"
run stop "a skipped calling job ci whose later ci / <job> run failed"
reason "the later run failed: checks-red" "reason: checks-red"
setup closed-only; printf '[%s,%s,%s]' "$skip_ci" "$before" "$review" >"$FX/checks.json"
run stop "a skipped calling job ci with only earlier ci / <job> checks (#1500)"
reason "no later run: checks-skipped" "reason: checks-skipped"
setup skip-notime; printf '[{"name":"ci","state":"SKIPPED"},%s,%s]' "$after" "$review" >"$FX/checks.json"
run stop "a skipped calling job ci with no time to compare"
reason "no time on the skip: checks-skipped" "reason: checks-skipped"
setup skip-zerotime; printf '[%s,%s,%s]' "${skip_ci//2026-12-08T10:00:00Z/0001-01-01T00:00:00Z}" "$after" "$review" >"$FX/checks.json"
run stop "a skipped calling job ci whose time is GitHub's zero time"
reason "zero time on the skip: checks-skipped" "reason: checks-skipped"
setup skip-othername; printf '[%s,%s,%s]' "$skip_ci" "${after//ci \/ install/ci-text \/ install}" "$review" >"$FX/checks.json"
run stop "a skipped ci beside a later check of another caller whose name starts with ci"
reason "another caller's check: checks-skipped" "reason: checks-skipped"
setup skip-otherworkflow; printf '[%s,%s,%s]' "${skip_ci/\"CI\"/\"deploy\"}" "$after" "$review" >"$FX/checks.json"
run stop "a skipped ci of one workflow beside a later ci / <job> of another workflow"
reason "another workflow's check: checks-skipped" "reason: checks-skipped"
setup skip-noworkflow; printf '[%s,%s,%s]' "${skip_ci/\"workflow\":\"CI\",/}" "$after" "$review" >"$FX/checks.json"
run stop "a skipped calling job ci with no workflow name"
reason "no workflow on the skip: checks-skipped" "reason: checks-skipped"
# The reopened run still queued when the script first reads: it waits, then merges.
setup reopened-wait; printf '[%s,%s,{"name":"ci / install","workflow":"CI","state":"QUEUED"},%s]' "$skip_ci" "$before" "$review" >"$FX/pending.json"; echo 2 >"$FX/pending_reads"
printf '[%s,%s,%s,%s]' "$skip_ci" "$before" "$after" "$review" >"$FX/checks.json"
run merge "a skipped calling job ci while the reopened run is still queued: waits, then merges"
setup none; printf '[]' >"$FX/checks.json"
run stop "no checks at all"
setup open
printf '[{"id":1,"in_reply_to_id":null,"path":"a","line":3,"body":"P1 x"}]' >"$FX/comments.json"
run stop "an inline comment with no reply"
setup oldopen
printf '[{"id":1,"in_reply_to_id":null,"path":"a","line":3,"body":"P1 old"},{"id":2,"in_reply_to_id":1,"path":"a","line":3,"body":"Fixed"},{"id":3,"in_reply_to_id":null,"path":"b","line":null,"original_line":9,"body":"P2 older, unanswered"}]' >"$FX/comments.json"
run stop "one answered and one unanswered comment"
echo "-- several runs under one name (#363): the newest finished one speaks"
setup latepass; printf '[{"name":"ci / install","state":"SUCCESS","startedAt":"2026-10-01T10:00:00Z","completedAt":"2026-10-01T10:00:00Z"},{"name":"third-party / review","state":"FAILURE","startedAt":"2026-10-01T10:55:21Z","completedAt":"2026-10-01T10:56:21Z"},{"name":"third-party / review","state":"SUCCESS","startedAt":"2026-10-01T10:57:41Z","completedAt":"2026-10-01T10:58:41Z"}]' >"$FX/checks.json"
run merge "a review check that failed, then passed on the reviewer's review"
setup latefail; printf '[{"name":"ci / install","state":"SUCCESS","startedAt":"2026-10-01T10:00:00Z","completedAt":"2026-10-01T10:00:00Z"},{"name":"third-party / review","state":"SUCCESS","startedAt":"2026-10-01T10:57:41Z","completedAt":"2026-10-01T10:58:41Z"},{"name":"third-party / review","state":"FAILURE","startedAt":"2026-10-01T11:09:00Z","completedAt":"2026-10-01T11:10:00Z"}]' >"$FX/checks.json"
run stop "a review check that passed, then failed on a later run"
setup lateqd; printf '[{"name":"ci / install","state":"SUCCESS","startedAt":"2026-10-01T10:00:00Z","completedAt":"2026-10-01T10:00:00Z"},{"name":"third-party / review","state":"SUCCESS","startedAt":"2026-10-01T10:57:41Z","completedAt":"2026-10-01T10:58:41Z"},{"name":"third-party / review","state":"IN_PROGRESS"}]' >"$FX/checks.json"
run stop "a passed run beside one still running under the same name"
setup lateci; printf '[{"name":"ci / install","state":"FAILURE","startedAt":"2026-10-01T10:00:00Z","completedAt":"2026-10-01T10:00:00Z"},{"name":"ci / install","state":"SUCCESS","startedAt":"2026-10-01T10:29:00Z","completedAt":"2026-10-01T10:30:00Z"},{"name":"third-party / review","state":"SUCCESS","startedAt":"2026-10-01T10:57:41Z","completedAt":"2026-10-01T10:58:41Z"}]' >"$FX/checks.json"
run merge "any check re-run to green: the newer run counts"
setup overlap; printf '[{"name":"ci / install","state":"SUCCESS","startedAt":"2026-10-01T09:59:00Z","completedAt":"2026-10-01T10:00:00Z"},{"name":"third-party / review","state":"SUCCESS","startedAt":"2026-10-01T10:30:00Z","completedAt":"2026-10-01T11:05:00Z"},{"name":"third-party / review","state":"FAILURE","startedAt":"2026-10-01T10:40:00Z","completedAt":"2026-10-01T10:50:00Z"}]' >"$FX/checks.json"
run stop "overlapping runs: the one started later failed first, the older passed after"
setup revred; printf '[{"name":"ci / install","state":"SUCCESS"},{"name":"third-party / review","state":"FAILURE"}]' >"$FX/checks.json"
run stop "third-party / review red"
run stop "third-party / review red, even with --no-reviewer" --no-reviewer
setup noflag; printf '[{"name":"ci / install","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "no reviewer check and no --no-reviewer"
setup closed; printf '{"state":"MERGED","headRefOid":"%s","body":"x"}' "$H" >"$FX/pr.json"
run stop "a pull request that is not open"
reason "  and the reason line carries its state" "reason: not-open state=MERGED"
setup onhold; printf '{"state":"ON HOLD","headRefOid":"%s","body":"x"}' "$H" >"$FX/pr.json"
run stop "a state that is not one word (as no host writes today)"
reason "  the value that is not one shell word is left out, the token kept" "reason: not-open"
setup nobody; printf '{"state":"OPEN","headRefOid":"%s","body":""}' "$H" >"$FX/pr.json"
run stop "an empty description"
setup refused; echo 1 >"$FX/merge_rc"
if PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; then
  fail=$((fail+1)); echo "  FAIL  stop  gh pr merge refusing (for example a newer head) exits non-zero"
else
  pass=$((pass+1)); echo "  PASS  stop  gh pr merge refusing (for example a newer head) exits non-zero"
fi

echo "-- refused under the merge ruleset (#569): the person merges, no retry"
# What gh printed when the base branch policy blocked a green pull request (#568's merge paths record).
blocked='X Pull request o/r#7 is not mergeable: the base branch policy prohibits the merge.'
refusal() { # <label> <admin: true|false|unread> <stderr> <say: yes|no> [ruleset: never|exempt|none]
  setup "ref-$2-$RANDOM"; echo 1 >"$FX/merge_rc"; printf '%s\n' "$3" >"$FX/merge_err"
  [ "$2" = unread ] || printf '{"permissions":{"admin":%s}}' "$2" >"$FX/repo.json"
  case "${5:-never}" in
    none) printf '[{"type":"pull_request","ruleset_source_type":"Repository","ruleset_id":1}]' >"$FX/rules.json" ;;
    *) printf '[{"type":"pull_request","ruleset_source_type":"Repository","ruleset_id":1},{"type":"update","ruleset_source_type":"Repository","ruleset_id":2}]' >"$FX/rules.json"
       printf '{"id":2,"current_user_can_bypass":"%s"}' "${5:-never}" >"$FX/ruleset.json" ;;
  esac
  PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
  if [ "$rc" != 0 ] && grep -qF "$3" "$FX/out" && { grep -q 'Do not retry. The person merges' "$FX/out"; [ "$?" = "$([ "$4" = yes ] && echo 0 || echo 1)" ]; } \
     && { [ "$4" = no ] || grep -q "Whether the person's merge goes through was not read with this login" "$FX/out"; }; then
    pass=$((pass+1)); echo "  PASS  stop  $1"
  else fail=$((fail+1)); echo "  FAIL  stop  $1 (exit $rc)"; sed 's/^/        /' "$FX/out"; fi
}
refusal "a non-admin login blocked by the base branch policy: the person merges" false "$blocked" yes
refusal "a non-admin login refused by the rule (the API's words): the person merges" false "GraphQL: Repository rule violations found Cannot update this protected ref. (mergePullRequest)" yes
refusal "an admin login blocked: no person-merges line (something else blocks it)" true "$blocked" no
refusal "a role that cannot be read: no person-merges line" unread "$blocked" no
refusal "a non-admin login refused for another reason: no person-merges line" false "X Head branch was modified. Review and try the merge again." no
refusal "a non-admin login blocked with no update rule on the base (another policy): no person-merges line" false "$blocked" no none
refusal "a non-admin login GitHub says can bypass the update rule: no person-merges line" false "$blocked" no exempt

echo "-- the review round (#485): the line third-party / review writes, never a stop"
# Recorded from coolbress/plinth#484 at its last head, trimmed to the fields
# attest.py and this script read; every inline thread there has a reply.
rec="$root/tests/fixtures/pr-484-round"
H484=aa3c0b9a85d9c00b030e691b5f5fc6d2d5d02c2d
check() { # <label> <status>: one assertion
  if [ "$2" = 0 ]; then pass=$((pass+1)); echo "  PASS  round $1"; else fail=$((fail+1)); echo "  FAIL  round $1"; sed 's/^/        /' "$FX/out"; fi
}
recorded() { # <case-dir>: the #484 fixtures as this case's answers
  setup "$1"
  printf '{"state":"OPEN","headRefOid":"%s","headRefName":"docs/arsenal-concern-index","body":"## What and why\\n\\nx"}' "$H484" >"$FX/pr.json"
  cp "$rec/reviews.json" "$rec/icomments.json" "$rec/activity.json" "$FX/"; cp "$rec/rcomments.json" "$FX/comments.json"
}
want="$(python3 "$root/scripts/pr-review/attest.py" --round "$H484" "chatgpt-codex-connector[bot]" \
  "$rec/reviews.json" "$rec/rcomments.json" "$rec/icomments.json" "$rec/activity.json")"
# What third-party / review logged for that head (run 38063970448).
logged="review round 7 on this pull request: 6 earlier commit(s) reviewed by an accepted reviewer, as read by this run. The review budget is spent (the first review and two rounds of fixes): fix only what is irreversible or reaches other people, answer the rest or move it to an issue. https://github.com/coolbress/plinth/blob/main/docs/how-to/configure-the-third-party-reviewer.md#when-to-stop"
[ "$want" = "$logged" ] && s=0 || s=1; check "the fixture reads as the check logged it on #484" $s
recorded r484
run merge "a round-7 pull request, green, every thread answered"
grep -qxF -- "$want" "$FX/out"; check "the printed line equals attest.py --round on the same files" $?
grep -qx "A wording fix is answered on its thread, not pushed: a push starts another round." "$FX/out"; check "from round 3, a wording fix is answered" $?
[ "$(grep -n -m1 '^review round' "$FX/out" | cut -d: -f1)" -lt "$(grep -n -m1 '^checks:' "$FX/out" | cut -d: -f1)" ] && s=0 || s=1; check "printed before the checks" $s
grep -q 'activity.*ref=refs/heads/docs/arsenal-concern-index' "$FX/calls"; check "the activity log is read for the head branch" $?

recorded before
PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round >"$FX/out" 2>&1; rc=$?
[ "$rc" = 1 ] && [ ! -f "$FX/merged" ] && grep -qxF -- "$want" "$FX/out" && grep -q -- '--row <irreversible|issue|answer|unclassified> "<why>"' "$FX/out"
check "round 7, --round with no row: prints the line, asks for the row, exits 1, merges nothing" $?
grep -qF -- 'merge-when-green.sh 7 --repo o/r --round --row' "$FX/out"; check "the suggested retry keeps --repo" $?
PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round --reviewer-logins 'chatgpt-codex-connector[bot],other' >"$FX/out" 2>&1
grep -qF -- "--repo o/r --reviewer-logins 'chatgpt-codex-connector[bot],other' --round --row" "$FX/out"; check "the suggested retry keeps --reviewer-logins" $?
! grep -qE '^pr (merge|checks|comment|edit|review|ready)|--method (POST|PATCH|PUT|DELETE)|(^| )-X ' "$FX/calls"; check "--round makes only read calls" $?
! grep -q '^checks:' "$FX/out"; check "--round does not wait for the checks" $?

# rnd <label> <want-exit> [args...]: --round on the recorded round-7 pull request
rnd() {
  local label="$1" want_rc="$2" rc; shift 2
  recorded "rnd-$want_rc-$RANDOM"
  PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r "$@" >"$FX/out" 2>&1; rc=$?
  [ "$rc" = "$want_rc" ] && [ ! -f "$FX/merged" ]; check "$label (exit $rc)" $?
}
rnd "round 7, --row answer with a reason: exit 0" 0 --round --row answer "a how-to line that could say more exposes nothing"
grep -qx "For the description's review section: row answer: a how-to line that could say more exposes nothing" "$FX/out" \
  && grep -q "do not push a fix" "$FX/out"; check "the row line is printed for the description, and no push for answer" $?
rnd "round 7, --row irreversible: exit 0, says push" 0 --round --row irreversible "a check name consumers require"
grep -q "Fix it and push" "$FX/out"; check "irreversible says fix and push" $?
# #1315: from round 4, --row irreversible points at the fail-safe paragraph.
failsafe='#a-first-row-finding-that-repeats-its-kind'
[ "$(grep -cF -- "$failsafe" "$FX/out")" = 1 ] && s=0 || s=1; check "round 7, --row irreversible: one line points at the fail-safe paragraph" "$s"
grep -qxF '### A first-row finding that repeats its kind' "$root/docs/how-to/configure-the-third-party-reviewer.md"; check "the how-to has the heading that line points at" $?
rnd "round 7, --row issue: exit 0" 0 --round --row issue "a leftover branch"
! grep -qF -- "$failsafe" "$FX/out"; check "round 7, another row: no fail-safe line" $?
# at_round <case> <attest line>: --round --row irreversible with attest.py's line given
at_round() {
  setup "$1"; mkdir -p "$FX/bin"; printf '#!/bin/sh\necho "%s"\n' "$2" >"$FX/bin/python3"; chmod +x "$FX/bin/python3"
  PATH="$FX/bin:$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round --row irreversible "work could be lost" >"$FX/out" 2>&1
}
at_round fs3 "review round 3 on this pull request: 2 earlier commit(s). The review budget is spent"
rc=$?; [ "$rc" = 0 ] && ! grep -qF -- "$failsafe" "$FX/out"; check "round 3, --row irreversible: no fail-safe line" $?
at_round fs4 "review round 4 on this pull request: 3 earlier commit(s). The review budget is spent"
rc=$?; [ "$rc" = 0 ] && grep -qF -- "$failsafe" "$FX/out"; check "round 4, --row irreversible: the fail-safe line" $?
at_round fs4low "review round at least 4 on this pull request: at least 3 earlier commit(s)"
rc=$?; [ "$rc" = 0 ] && grep -qF -- "$failsafe" "$FX/out"; check "a lower bound of 4: the fail-safe line" $?
setup fsunread; mkdir -p "$FX/bin"; printf '#!/bin/sh\nexit 1\n' >"$FX/bin/python3"; chmod +x "$FX/bin/python3"
PATH="$FX/bin:$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round --row irreversible "work could be lost" >"$FX/out" 2>&1
rc=$?; [ "$rc" = 0 ] && ! grep -qF -- "$failsafe" "$FX/out"; check "a round that cannot be read, --row irreversible: no fail-safe line" $?
rnd "round 7, --row with an empty reason: exit 1" 1 --round --row issue "  "
rnd "an unknown row: usage, exit 2" 2 --round --row wording "x"
rnd "--row without --round: usage, exit 2" 2 --row answer "x"
setup r1; PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round >"$FX/out" 2>&1
check "round 1, --round with no row: exit 0" $?
setup r0; mkdir -p "$FX/bin"; printf '#!/bin/sh\nexit 1\n' >"$FX/bin/python3"; chmod +x "$FX/bin/python3"
PATH="$FX/bin:$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round >"$FX/out" 2>&1
rc=$?; [ "$rc" = 1 ] && grep -q "could not be read" "$FX/out"; check "a round that cannot be read asks for the row too" $?
setup lower; rm "$FX/reviews.json"; PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round >"$FX/out" 2>&1
rc=$?; [ "$rc" = 1 ] && grep -q '^review round at least 1' "$FX/out"; check "a lower-bound count asks for the row too" $?
recorded logins; PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round --reviewer-logins someone-else >"$FX/out" 2>&1
grep -q '^review round 1 on this pull request' "$FX/out"; check "--reviewer-logins counts only those accounts" $?

setup first
run merge "round 1"
grep -q '^review round 1 on this pull request' "$FX/out" && ! grep -q 'wording fix' "$FX/out"; check "round 1: the count, no budget sentence" $?
setup unread; rm "$FX/reviews.json"
run merge "a failed fetch of the reviews still merges"
grep -q '^review round at least 1 .*reviews.json could not be read' "$FX/out"; check "a failed fetch reads as a lower bound" $?
setup nopython; mkdir -p "$FX/bin"; printf '#!/bin/sh\nexit 1\n' >"$FX/bin/python3"; chmod +x "$FX/bin/python3"
PATH="$FX/bin:$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1
[ -f "$FX/merged" ] && grep -q '^review round: not read' "$FX/out"; s=$?; check "attest.py failing says so and still merges" $s

echo "-- after the merge, the named issues (#490): printed, never a stop"
# issue <case-dir> <n> <body>: an issue fixture with that body
# issue <case-dir> <n> <body> [labels, space-separated] [state]: an issue
# fixture, closed and unlabelled unless told otherwise
issue() {
  jq -n --arg b "$3" --arg l "${4:-}" --arg s "${5:-closed}" \
    '{state: $s, body: $b, labels: [$l | split(" ")[] | select(. != "") | {name: .}]}' >"$FX/issue-$2.json"
}
labels_of() { jq -r '[.labels[].name] | join(" ")' "$FX/issue-$1.json"; }
named_pr() { # <case-dir> <closing numbers, space-separated> <description>
  setup "$1"
  jq -n --arg h "$H" --arg b "$3" --arg c "$2" '{state: "OPEN", headRefOid: $h, headRefName: "b", body: $b,
    closingIssuesReferences: [$c | split(" ")[] | select(. != "") | {number: tonumber, repository: {name: "r", owner: {login: "o"}}}]}' >"$FX/pr.json"
}
open_ac=$'## What to build\n\nx\n\n## Acceptance criteria\n\n- [x] one done\n- [ ] two left\r\n- [ ] three left\n\n## Not building\n\n- [ ] not a criterion'
done_ac=$'## Acceptance criteria\n\n- [x] one\n- [x] two\n\n## Outcome\n\nCompleted.'
named_pr partof "" $'## What and why\n\nx\n\nPart of #12\n\nAssisted-by: a:b'; issue partof 12 "$open_ac" "ready-for-agent bug" open
run merge "a merge naming an open issue with Part of"
grep -qx 'o/r#12, part of this change:' "$FX/out" && grep -qx '    - \[ \] two left' "$FX/out" && grep -qx '    - \[ \] three left' "$FX/out"
check "Part of #12: its two unticked criteria are printed" $?
! grep -q 'not a criterion\|one done\|no ## Outcome' "$FX/out"; check "only unticked lines under Acceptance criteria; no ending asked of an open issue" $?
grep -q '^Whoever merged ticks the criteria' "$FX/out"; check "it ends with the line for whoever merged" $?
[ "$(grep -n -m1 '^MERGED' "$FX/out" | cut -d: -f1)" -lt "$(grep -n -m1 '^o/r#12' "$FX/out" | cut -d: -f1)" ] && s=0 || s=1; check "printed after the merge" $s
# Every call after the merge (the log has the --body's lines too, skipped here):
# a pull request view, or a plain `gh api` read of the issue.
sed -n "$(grep -n -m1 '^pr merge' "$FX/calls" | cut -d: -f1),\$p" "$FX/calls" | sed 1d | grep -E '^(pr|api|issue|repo) ' \
  | grep -vE '^pr view 7 -R o/r --json (state,mergeCommit|closingIssuesReferences) --jq |^api repos/o/r/issues/12 --jq [^-]*$' >"$FX/odd"
[ ! -s "$FX/odd" ] && [ "$(grep -c '^api repos/o/r/issues/12 ' "$FX/calls")" = 1 ] && s=0 || s=1
check "the issue reads are GET only" $s
[ "$(labels_of 12)" = "ready-for-agent bug" ] && ! grep -q 'triage labels' "$FX/out"; check "a Part of issue keeps its labels, and nothing is said of them (#1161)" $?
head -n "$(grep -n -m1 '^pr merge' "$FX/calls" | cut -d: -f1)" "$FX/calls" | grep -q 'issues/12\|closingIssuesReferences' && s=1 || s=0
check "nothing is read for the issues before the merge" $s

named_pr closes "12" $'## What and why\n\nx\n\nCloses #12'; issue closes 12 $'## Acceptance criteria\n\n- [x] one\n\n## Not building\n\nx'
run merge "a merge closing an issue with no ending"
grep -qx 'o/r#12, closed by this merge:' "$FX/out" && grep -qx '  no ## Outcome (or ## Decision for a record) in the body' "$FX/out" && ! grep -q unticked "$FX/out"
check "Closes #12 without Outcome: the missing ending is printed" $?

named_pr settled "12 13" $'Closes #12\nCloses #13\nPart of #12'; issue settled 12 "$done_ac"
issue settled 13 $'## Acceptance criteria\n\n- [x] one\n\n## Decision\n\nDecided.'
run merge "a merge closing two settled issues"
! grep -q '^o/r#\|Whoever merged' "$FX/out"; check "every criterion ticked and an ending: nothing printed (must not print)" $?
[ "$(grep -c 'issues/12 ' "$FX/calls")" = 1 ] && s=0 || s=1; check "an issue both closed and Part of is read once" $s

# An issue form writes its fields as `### <label>` headings (#978).
named_pr form "12" $'Closes #12'
issue form 12 $'### What to build\n\nx\n\n### Acceptance criteria\n\n- [x] First criterion\n- [ ] Second criterion, still open\n\n### Not building\n\n- [ ] not a criterion'
run merge "a merge closing a form-shaped issue with an unticked criterion"
grep -qx '    - \[ \] Second criterion, still open' "$FX/out" && ! grep -q 'not a criterion\|First criterion' "$FX/out" \
  && grep -qx '  no ## Outcome (or ## Decision for a record) in the body' "$FX/out"
check "### Acceptance criteria: its unticked criterion is printed, and only that one" $?
named_pr formdone "12" $'Closes #12'
issue formdone 12 $'### Acceptance criteria\n\n- [x] First criterion\n- [x] Second criterion\n\n### Outcome\n\nCompleted.'
run merge "a merge closing a form-shaped issue with ### Outcome"
! grep -q '^o/r#\|Whoever merged' "$FX/out"; check "### Outcome is an ending: nothing printed" $?
named_pr grouped "" $'Part of #12'
issue grouped 12 $'## Acceptance criteria\n\n### Script\n\n- [ ] grouped left\n\n## Not building\n\n- [ ] not a criterion'
run merge "a ## criteria section grouped under ### subheadings"
grep -qx '    - \[ \] grouped left' "$FX/out" && ! grep -q 'not a criterion' "$FX/out"
check "a ### subheading inside ## Acceptance criteria keeps its criteria in" $?
named_pr formdeep "12" $'Closes #12'
issue formdeep 12 $'## Acceptance criteria\n\n- [x] one\n\n#### Outcome\n\nx'
run merge "a #### Outcome is not one of the two levels"
grep -qx '  no ## Outcome (or ## Decision for a record) in the body' "$FX/out"; check "#### Outcome is not read as an ending" $?

named_pr nobody "" $'## What and why\n\nKept apart of #9 on purpose; #489 merged with Part of #485 in prose.\nPart of #485 is quoted here as an example, not a link.'
run merge "a merge naming no issue"
! grep -q 'Whoever merged\|not read' "$FX/out"; check "no issue named (prose quoting Part of #485 is not a link line): nothing printed" $?
! grep -qE 'issues/[0-9]+ ' "$FX/calls"; check "and no issue is read" $?

named_pr unread "12" $'Closes #12\nPart of o/other#5'; issue unread 12 "$done_ac"
run merge "an issue that cannot be read still exits 0"
grep -qx 'o/other#5: not read' "$FX/out" && grep -q '^Whoever merged' "$FX/out"; check "a failed issue read prints not read" $?
named_pr norefs "" $'Part of #12'; issue norefs 12 "$open_ac"
jq '.closingIssuesReferences = "x"' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
run merge "the closing references cannot be read: still exits 0"
grep -qx 'issues this merge closed: not read' "$FX/out" && grep -qx 'o/r#12, part of this change:' "$FX/out"; check "unreadable closing references say so; Part of is still read" $?

named_pr two "" $'x\n\nPart of #12, #13.'; issue two 12 "$open_ac"; issue two 13 "$open_ac"
run merge "a Part of line naming two issues"
grep -qx 'o/r#12, part of this change:' "$FX/out" && grep -qx 'o/r#13, part of this change:' "$FX/out"; check "both issues on the line are read" $?

named_pr queued "12" $'Closes #12'; issue queued 12 $'## Acceptance criteria\n\n- [ ] left'
printf '{"state":"OPEN","mergeCommit":null}' >"$FX/after.json"
run merge "a merge queue takes it: gh pr merge succeeds, the state is still OPEN"
grep -q '^Not merged yet (OPEN null)' "$FX/out" && ! grep -q 'issues/12' "$FX/calls" && ! grep -q '^o/r#12' "$FX/out"
check "not merged yet: says so and reads no issue" $?

echo "-- after the merge, a closed issue loses its triage-state labels (#1161)"
after_merge() { sed -n "$(grep -n -m1 '^pr merge' "$FX/calls" | cut -d: -f1),\$p" "$FX/calls" | sed 1d; }
named_pr untriage "12" $'Closes #12'; issue untriage 12 "$done_ac" "ready-for-agent bug"
run merge "a merge closing an issue that carries ready-for-agent and bug"
[ "$(labels_of 12)" = bug ] && s=0 || s=1; check "the closed issue ends with bug only" $s
[ "$(after_merge | grep -c -- '-X DELETE')" = 1 ] && after_merge | grep -qx 'api -X DELETE repos/o/r/issues/12/labels/ready-for-agent --silent'
check "one write, and it names the triage label" $?
! grep -q '^o/r#\|triage labels' "$FX/out"; check "a removal that worked prints nothing" $?

named_pr untriageall "12" $'Closes #12'
issue untriageall 12 "$done_ac" "needs-triage needs-info task ready-for-agent ready-for-human wontfix good-first-issue"
run merge "a closed issue carrying all four triage labels, wontfix and two others"
[ "$(labels_of 12)" = "task wontfix good-first-issue" ] && s=0 || s=1; check "the four are removed; wontfix and the category labels stay" $s

named_pr untriagenone "12" $'Closes #12'; issue untriagenone 12 "$done_ac" "bug wontfix"
run merge "a closed issue with no triage label"
! after_merge | grep -q -- '-X DELETE' && [ "$(labels_of 12)" = "bug wontfix" ] && s=0 || s=1; check "no triage label: no write" $s

named_pr untriageempty "12" $'Closes #12'; issue untriageempty 12 "" "ready-for-agent"
run merge "a closed issue with an empty body and a triage label"
[ "$(labels_of 12)" = "" ] && grep -qx '  no ## Outcome (or ## Decision for a record) in the body' "$FX/out" && ! grep -q 'ready-for-agent' "$FX/out"
check "an empty body: the label is removed and is not read as body text" $?

named_pr untriageboth "12" $'Closes #12\nPart of #13'
issue untriageboth 12 "$done_ac" "ready-for-agent"; issue untriageboth 13 "$open_ac" "ready-for-agent task" open
run merge "a merge that closes one issue and is part of another"
[ "$(labels_of 12)" = "" ] && [ "$(labels_of 13)" = "ready-for-agent task" ] && s=0 || s=1; check "only the closed one loses its triage label" $s

named_pr untriagefail "12" $'Closes #12'; issue untriagefail 12 "$done_ac" "ready-for-agent needs-info bug"; : >"$FX/unlabel_fail"
run merge "a label removal that fails still exits 0"
[ "$(grep -c 'o/r#12' "$FX/out")" = 1 ] && grep -qx 'o/r#12: closed, and its triage labels could not be removed: ready-for-agent needs-info' "$FX/out"
check "a failed removal prints one line naming the issue and the labels" $?
[ "$(labels_of 12)" = "ready-for-agent needs-info bug" ] && s=0 || s=1; check "and the labels are as they were" $s

named_pr untriagepart "12" $'Closes #12'; issue untriagepart 12 "$done_ac" "ready-for-agent needs-info bug"; printf needs-info >"$FX/unlabel_fail"
run merge "one of two label removals fails"
[ "$(labels_of 12)" = "needs-info bug" ] && grep -qx 'o/r#12: closed, and its triage labels could not be removed: needs-info' "$FX/out" && s=0 || s=1
check "the one that worked is removed, and the line names only the one that failed" $s

named_pr untriagejoined "12" $'Closes #12'; issue untriagejoined 12 "$done_ac" "bug"
jq '.labels += [{name: "needs-info ready-for-agent"}]' "$FX/issue-12.json" >"$FX/i" && mv "$FX/i" "$FX/issue-12.json"
run merge "a label whose name is two triage names joined by a space"
! after_merge | grep -q -- '-X DELETE' && ! grep -q 'triage labels' "$FX/out" && s=0 || s=1
check "a label is a triage label only by its whole name: no write" $s

named_pr untriageopen "12" $'Closes #12'; issue untriageopen 12 "$done_ac" "ready-for-agent bug" open
run merge "an issue in the closing references that still reads as open"
! after_merge | grep -q -- '-X DELETE' && grep -qx 'o/r#12: does not read as closed (open), so its triage labels are left: ready-for-agent' "$FX/out"
check "not closed: no write, and one line says the label is left" $?

named_pr untriagelate "12" $'Closes #12'; issue untriagelate 12 "$done_ac" "ready-for-agent bug" open; : >"$FX/closes_late"
CLOSE_WAIT=30 run merge "an issue GitHub closes a moment after the merge"
[ "$(labels_of 12)" = bug ] && [ "$(after_merge | grep -c '^api repos/o/r/issues/12 --jq .state$')" = 1 ] && s=0 || s=1
check "read again until it is closed, then the label is removed" $s

echo "-- a release pull request of coolbress/plinth waits for its e2e (#855)"
# release_pr <case> [title]: everything green; only the e2e runs differ.
release_pr() {
  setup "$1"
  jq --arg t "${2:-chore(release): v9.9.9}" '.title = $t | .headRefName = "release/v9.9.9"' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
}
e2e_runs() { # one `<conclusion|-:status> <head_sha> [head_branch]` per argument, oldest first; GitHub's own order is not relied on. The branch defaults to the release's; `null` is none
  local a c s b i=0
  { for a in "$@"; do read -r c s b <<<"$a"; b="${b:-release/v9.9.9}"; i=$((i+1)); t="2026-11-07T10:00:0${i}Z"
      if [ "${c#-:}" = "$c" ]; then jq -n --arg c "$c" --arg s "$s" --arg t "$t" --arg b "$b" '{status:"completed",conclusion:$c,head_sha:$s,head_branch:(if $b == "null" then null else $b end),run_started_at:$t,html_url:"https://example.test/runs/\($c)"}'
      else jq -n --arg st "${c#-:}" --arg s "$s" --arg t "$t" --arg b "$b" '{status:$st,conclusion:null,head_sha:$s,head_branch:(if $b == "null" then null else $b end),run_started_at:$t,html_url:"https://example.test/runs/\($st)"}'; fi
    done; } | jq -s '{workflow_runs:.}' >"$FX/e2e.json"
}
P="--repo coolbress/plinth"
says_cmd() { grep -qF 'gh workflow run e2e.yml --ref release/v9.9.9' "$FX/out"; }

release_pr e2e-none; e2e_runs
run stop "no e2e run on the head" $P
says_cmd; check "and it prints the dispatch command for the release branch" $?
grep -q 'head_sha='"$H" "$FX/calls"; check "and the runs were asked by head_sha" $?
! grep -q 'pr checks 7 -R coolbress/plinth --json name,state,link --jq' "$FX/calls"; check "and it stops before waiting on the checks (the pre-check only reads them, #1264)" $?
release_pr e2e-red; e2e_runs "failure $H"
run stop "a red e2e run on the head" $P
says_cmd; check "and it prints the dispatch command" $?
grep -qF 'failure https://example.test/runs/failure' "$FX/out"; check "and it names the red run" $?
release_pr e2e-running; e2e_runs "-:in_progress $H"
run stop "an e2e run still going on the head" $P
grep -qF 'in_progress https://example.test/runs/in_progress' "$FX/out"; check "and it names the run going" $?
for verdict in cancelled skipped; do
  release_pr "e2e-$verdict"; e2e_runs "$verdict $H"
  run stop "a $verdict e2e run on the head" $P
done
release_pr e2e-other; e2e_runs "success 2222222222222222222222222222222222222222"
run stop "a green e2e run answered for another commit" $P
release_pr e2e-unread
run stop "the e2e runs cannot be read" $P
grep -q 'cannot read the e2e runs' "$FX/out"; check "and it says so, not 'no run'" $?
release_pr e2e-green; e2e_runs "success $H"
run merge "a green e2e run on the head" $P
grep -qF 'https://example.test/runs/success' "$FX/out"; check "and it names the green run" $?
release_pr e2e-again; e2e_runs "failure $H" "success $H"
run merge "a red run, then a green one dispatched again on the same head" $P
release_pr e2e-later-red; e2e_runs "success $H" "failure $H"
run stop "a green run, then a red one on the same head: the run started last speaks" $P
release_pr e2e-later-running; e2e_runs "success $H" "-:in_progress $H"
run stop "a green run, then one still going on the same head" $P
release_pr e2e-case; e2e_runs
run stop "the repository's name in another case is the same repository" --repo CoolBress/Plinth
release_pr e2e-still-red; e2e_runs "success $H"
printf '[{"name":"ci / install","state":"FAILURE"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "a green e2e run does not excuse a red check" $P

echo "-- a red ci / release-gate is re-run once the e2e run is green, then waited for (#863)"
gate_red='[{"name":"ci / install","state":"SUCCESS"},{"name":"third-party / review","state":"SUCCESS"},{"name":"ci / release-gate","state":"FAILURE","startedAt":"2026-11-07T09:00:00Z","link":"https://github.com/coolbress/plinth/actions/runs/5/job/99"}]'
gate_green='[{"name":"ci / install","state":"SUCCESS"},{"name":"third-party / review","state":"SUCCESS"},{"name":"ci / release-gate","state":"FAILURE","startedAt":"2026-11-07T09:00:00Z","link":"https://github.com/coolbress/plinth/actions/runs/5/job/99"},{"name":"ci / release-gate","state":"SUCCESS","startedAt":"2026-11-07T11:00:00Z","link":"https://github.com/coolbress/plinth/actions/runs/5/job/100"}]'
release_pr gate-rerun; e2e_runs "success $H"
printf '%s' "$gate_red" >"$FX/checks.json"; printf '%s' "$gate_green" >"$FX/checks-after-rerun.json"
run merge "a red gate, a green e2e: the gate is re-run and its pass merges" $P
grep -qF 'actions/jobs/99/rerun' "$FX/calls"; check "and the re-run names the gate's job" $?
grep -qF 're-ran ci / release-gate' "$FX/out"; check "and it says it re-ran the gate" $?
release_pr gate-rerun-refused; e2e_runs "success $H"
printf '%s' "$gate_red" >"$FX/checks.json"; echo 1 >"$FX/rerun_rc"
run stop "a re-run GitHub refuses stops" $P
grep -qF 'cannot re-run ci / release-gate' "$FX/out"; check "and it says so, with GitHub's answer" $?
release_pr gate-rerun-still-red; e2e_runs "success $H"
printf '%s' "$gate_red" >"$FX/checks.json"
run stop "a gate still red after its re-run stops on the red check" $P
release_pr gate-green-already; e2e_runs "success $H"
printf '%s' "$gate_green" >"$FX/checks.json"
run merge "a gate already green is not re-run" $P
! grep -qF '/rerun' "$FX/calls"; check "and nothing is re-run" $?
release_pr gate-e2e-red; e2e_runs "failure $H"
printf '%s' "$gate_red" >"$FX/checks.json"; printf '%s' "$gate_green" >"$FX/checks-after-rerun.json"
run stop "a red gate and a red e2e: the #855 hold stops first" $P
! grep -qF '/rerun' "$FX/calls"; check "and the gate is not re-run" $?
release_pr gate-other-title "fix: the hotfix"; e2e_runs "success $H"
printf '%s' "$gate_red" >"$FX/checks.json"; printf '%s' "$gate_green" >"$FX/checks-after-rerun.json"
run merge "a title the #855 hold does not read, a red gate, a green e2e: the gate is re-run too" $P
grep -qF 'actions/jobs/99/rerun' "$FX/calls"; check "and the re-run names the gate's job" $?
release_pr gate-other-title-no-e2e "fix: the hotfix"; e2e_runs
printf '%s' "$gate_red" >"$FX/checks.json"; printf '%s' "$gate_green" >"$FX/checks-after-rerun.json"
run stop "a red gate with no green e2e is not re-run, and stops on the red check" $P
! grep -qF '/rerun' "$FX/calls"; check "and nothing is re-run" $?
release_pr gate-e2e-unread "fix: the hotfix"
printf '%s' "$gate_red" >"$FX/checks.json"
run stop "a red gate whose e2e runs cannot be read stops" $P
grep -qF 'cannot read the e2e runs' "$FX/out"; check "and it says so" $?
setup gate-not-release
printf '%s' "$gate_red" >"$FX/checks.json"; printf '%s' "$gate_green" >"$FX/checks-after-rerun.json"
run stop "not a release: a red gate is a red check, never re-run here" $P
! grep -qF '/rerun' "$FX/calls"; check "and nothing is re-run" $?

echo "-- only a run on a release/v* branch counts: elsewhere it never moved the calls to its own commit (#862)"
for b in main fix/e2e release/notes release-v9.9.9 my/release/v9.9.9 null; do
  release_pr "e2e-on-$(tr '/' '-' <<<"$b")"; e2e_runs "success $H $b"
  run stop "a green run at the head on $b" $P
  says_cmd; check "  and it prints the dispatch command for the release branch" $?
  grep -qF '(no run on a release/v* branch at that commit)' "$FX/out"; check "  and it says none counts, not that the commit has no run" $?
done
release_pr e2e-probe; e2e_runs "success $H release/v0.0.0-probe"
run merge "a green run at the head on another release/v* branch" $P
release_pr e2e-main-then-release; e2e_runs "success $H main" "success $H"
run merge "a green run on main, then a green one on the release branch" $P
release_pr e2e-release-then-main; e2e_runs "success $H" "failure $H main"
run merge "a green release run is not spoken over by a later run elsewhere" $P
release_pr e2e-red-then-main; e2e_runs "failure $H" "success $H main"
run stop "a red release run is not excused by a later green run elsewhere" $P
grep -qF 'failure https://example.test/runs/failure' "$FX/out"; check "  and it names the red run" $?
release_pr e2e-going-then-main; e2e_runs "-:in_progress $H" "success $H main"
run stop "a release run still going is not excused by a green run elsewhere" $P

echo "-- everything else is unchanged"
release_pr e2e-round; e2e_runs
PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 $P --round >"$FX/out" 2>&1; check "--round only reads, and does not stop on the e2e runs" $?
! grep -q 'e2e.yml' "$FX/calls"; check "  and does not ask for them" $?
for title in 'fix(release): run e2e before the merge' 'chore(release): prepare the notes' 'chore(release): v9.9.9 and more'; do
  release_pr e2e-title "$title"; e2e_runs; rm -f "$FX/merged" "$FX/calls"
  run merge "the title '$title' is not a release's" $P
  ! grep -q 'e2e.yml' "$FX/calls"; check "  and no e2e run is asked for" $?
done
release_pr e2e-elsewhere; rm -f "$FX/merged" "$FX/calls"
run merge "the same title on another repository, which has no e2e.yml to ask"
! grep -q 'e2e.yml' "$FX/calls"; check "  and no e2e run is asked for" $?

echo "-- a neutral CodeQL on a Dependabot pull request (#872)"
# What plinth-template#220 showed: every check green, CodeQL neutral, no
# code-scanning run on the head (default setup starts none for Dependabot).
neutral='[{"name":"ci / install","state":"SUCCESS"},{"name":"third-party / review","state":"SUCCESS"},{"name":"CodeQL","state":"NEUTRAL"}]'
runs() { # <sha> <run lines "id path status conclusion name"...>: the Actions runs at that commit
  local sha="$1" a id p st co nm; shift
  { for a in "$@"; do read -r id p st co nm <<<"$a"
      jq -n --arg id "$id" --arg p "$p" --arg st "$st" --arg co "$co" --arg n "${nm:-run}" --arg s "$sha" \
        '{id:($id|tonumber),path:$p,status:$st,conclusion:(if $co == "null" then null else $co end),name:$n,head_sha:$s,html_url:"https://example.test/runs/\($id)"}'
    done; } | jq -s '{workflow_runs:.}' >"$FX/runs-$sha.json"
}
run_jobs() { # <run id> <job lines "status conclusion name...">
  local id="$1" a st co nm; shift
  { for a in "$@"; do read -r st co nm <<<"$a"
      jq -n --arg st "$st" --arg co "$co" --arg n "$nm" --arg id "$id" \
        '{status:$st,conclusion:(if $co == "null" then null else $co end),name:$n,html_url:"https://example.test/runs/\($id)/job"}'
    done; } | jq -s '{jobs:.}' >"$FX/jobs-$id.json"
}
CS=dynamic/github-code-scanning/codeql
dependabot() { # <case>: neutral CodeQL, author Dependabot, CI runs on the head and none of them code scanning
  setup "$1"; printf '%s' "$neutral" >"$FX/checks.json"
  printf '{"user":{"login":"dependabot[bot]","type":"Bot"}}' >"$FX/pull.json"
  runs "$H" "11 .github/workflows/ci.yml completed success CI"
  run_jobs 11 "completed success build"
  runs abc "21 $CS completed success Push" "22 .github/workflows/ci.yml completed success CI"
  run_jobs 21 "completed success Analyze (actions)" "completed success Analyze (python)"
}
dependabot dep-ok
run merge "Dependabot, CodeQL neutral, no Analyze run on the head"
grep -q "default setup does not analyse Dependabot's pull requests" "$FX/out"; check "  and it says why it passed the neutral CodeQL" $?
says_neutral() { grep -q "A neutral CodeQL is not a pass" "$FX/out" && grep -qF -- "$1" "$FX/out"; }
dependabot dep-analyzed; runs "$H" "11 .github/workflows/ci.yml completed success CI" "12 $CS completed success PR"
run_jobs 12 "completed success Analyze (python)"
run stop "Dependabot, CodeQL neutral, an Analyze run on the head"
says_neutral "an analysis exists on this head"; check "  and it says what neutral means and why the exception does not apply" $?
grep -qF "Analyze (python)" "$FX/out"; check "  and it names the analysis" $?
dependabot dep-queued; runs "$H" "12 $CS queued null PR"
run stop "Dependabot, CodeQL neutral, a code-scanning run on the head that lists no job yet"
dependabot dep-advanced; run_jobs 11 "completed success Analyze (javascript)"
run stop "Dependabot, CodeQL neutral, an Analyze job in a workflow of the repository's own"
dependabot dep-person; printf '{"user":{"login":"someone","type":"User"}}' >"$FX/pull.json"
run stop "a person's pull request with CodeQL neutral and no Analyze run"
says_neutral "the author is someone, not dependabot[bot]"; check "  and it says what neutral means and who the author is" $?
dependabot dep-lookalike; printf '{"user":{"login":"dependabot","type":"User"}}' >"$FX/pull.json"
run stop "an author named dependabot without [bot]"
dependabot dep-red
printf '[{"name":"ci / install","state":"FAILURE"},{"name":"third-party / review","state":"SUCCESS"},{"name":"CodeQL","state":"NEUTRAL"}]' >"$FX/checks.json"
run stop "Dependabot, CodeQL neutral and another check red"
grep -qF 'before updating or waiting: checks not green' "$FX/out" && grep -qxF "STOP: FAILURE"$'\t'"ci / install" "$FX/out" && ! grep -q 'CodeQL' "$FX/out"
check "  the pre-check stops on the red one, and leaves the neutral CodeQL to the checks (#1264)" $?
dependabot dep-unread; rm "$FX/runs-$H.json"
run stop "Dependabot, CodeQL neutral, the head's runs cannot be read"
grep -q "cannot read the Actions runs on $H" "$FX/out"; check "  and it says so" $?
dependabot dep-other-name; printf '[{"name":"ci / install","state":"NEUTRAL"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "Dependabot, another check neutral"
setup plain; run merge "a pull request with every check green"
! grep -qE 'pulls/7 --jq|actions/runs' "$FX/calls"; check "  reads neither the author nor the runs" $?
echo "-- after that merge, the base branch's analysis (#872)"
after_case() { # <case> <want-exit> <label>
  local rc; PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_ANALYZE_WAIT=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
  [ -f "$FX/merged" ] && [ "$rc" = "$2" ]; check "$3 (exit $rc)" $?
}
dependabot main-pass; after_case main-pass 0 "both Analyze jobs pass on the merge commit: merged, exit 0"
grep -q '^code scanning on main at abc: passed' "$FX/out" && grep -qF 'Analyze (python)' "$FX/out"; check "  and it reports the pass, job by job" $?
[ "$(grep -n -m1 '^MERGED' "$FX/out" | cut -d: -f1)" -lt "$(grep -n -m1 '^code scanning on main' "$FX/out" | cut -d: -f1)" ] && s=0 || s=1; check "  after the merge" $s
dependabot main-fail; run_jobs 21 "completed success Analyze (actions)" "completed failure Analyze (python)"
after_case main-fail 1 "an Analyze job fails on the merge commit: merged, exit 1"
grep -q '^FAIL: code scanning failed on main at abc' "$FX/out" && grep -qF 'failure	Analyze (python)' "$FX/out" \
  && grep -q 'new pull request' "$FX/out" && grep -q 'gh run rerun' "$FX/out"; check "  and it says it failed on main, which job, and what to do next" $?
dependabot main-none; runs abc "22 .github/workflows/ci.yml completed success CI"
after_case main-none 0 "no Analyze run on the merge commit: merged, exit 0"
grep -q '^code scanning on main at abc: not started' "$FX/out" && grep -q 'not confirmed' "$FX/out" && ! grep -q passed "$FX/out"; check "  and it says not started, not confirmed" $?
dependabot main-running; run_jobs 21 "completed success Analyze (actions)" "in_progress null Analyze (python)"
after_case main-running 0 "an Analyze job still running when the wait ends: merged, exit 0"
grep -q '^code scanning on main at abc: not finished' "$FX/out" && grep -q 'not confirmed' "$FX/out"; check "  and it says not finished, not confirmed" $?
dependabot main-waits; run_jobs 21 "in_progress null Analyze (python)"
PATH="$work/bin:$PATH" MERGE_POLL=1 MERGE_ANALYZE_WAIT=2 bash "$script" 7 --repo o/r >"$FX/out" 2>&1
[ "$(grep -c 'runs -f head_sha=abc' "$FX/calls")" -ge 2 ] && grep -q '^code scanning on main at abc: not finished' "$FX/out"
check "  with a wait, it reads again until the wait ends" $?
dependabot main-unread; rm "$FX/runs-abc.json"
after_case main-unread 0 "the merge commit's runs cannot be read: merged, exit 0"
grep -q '^code scanning on main at abc: not read' "$FX/out"; check "  and it says not read" $?
setup main-plain; run merge "a merge with every check green"
! grep -q 'runs -f head_sha=abc' "$FX/calls" && ! grep -q '^code scanning' "$FX/out"; check "  waits for no analysis on the base branch" $?

echo "-- --update (#997): a pull request behind its base is brought up to date, then merged on the new head"
H2=2222222222222222222222222222222222222222
H3=3333333333333333333333333333333333333333
upd() { # <label> <status>: one assertion
  if [ "$2" = 0 ]; then pass=$((pass+1)); echo "  PASS  update $1"; else fail=$((fail+1)); echo "  FAIL  update $1"; sed 's/^/        /' "$FX/out"; fi
}
behind_pr() { # <case> <behind_by per compare call...>: GitHub moves the head to $H2 on the update
  setup "$1"; shift; printf '%s\n' "$@" >"$FX/behind"; echo "$H2" >"$FX/new_head"
}
behind_pr upd-ok 3 0
run merge "behind by 3, --update: updated, checks read again, merged" --update
grep -qE "^api -X PUT repos/o/r/pulls/7/update-branch -f expected_head_sha=$H\$" "$FX/calls"; upd "the update names the head it read as the expected head" $?
grep -q -- "--match-head-commit $H2" "$FX/merged"; upd "the merge pins the new head, not the one before the update" $?
grep -qx "update: head is now $H2" "$FX/out"; upd "it says the new head" $?
[ "$(grep -c '/compare/main\.\.\.' "$FX/calls")" = 2 ] && grep -q "compare/main\.\.\.$H2 " "$FX/calls"; upd "behind is read again on the new head, before the merge" $?
w="$(grep -n '^pr checks 7 -R o/r --json name,state,link --jq' "$FX/calls" | tail -1 | cut -d: -f1)"
[ -n "$w" ] && [ "$(grep -n -m1 'update-branch' "$FX/calls" | cut -d: -f1)" -lt "$w" ] && s=0 || s=1
upd "the checks are waited for after the update" $s

behind_pr upd-late 3 0; echo 1 >"$FX/checks_late_n"
PATH="$work/bin:$PATH" MERGE_POLL=1 MERGE_ANALYZE_WAIT=0 MERGE_UPDATE_WAIT=5 bash "$script" 7 --repo o/r --update >"$FX/out" 2>&1; rc=$?
[ "$rc" = 0 ] && grep -q -- "--match-head-commit $H2" "$FX/merged" 2>/dev/null \
  && [ "$(grep -c '^pr checks 7 -R o/r --json name --jq' "$FX/calls")" -ge 2 ]
upd "no checks on the new head at first, then some: it reads again until they show, then merges" $?

behind_pr upd-redafter 3 0; printf '[{"name":"ci / install","state":"FAILURE"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks-new.json"
run stop "behind, --update: a check red on the new head stops" --update

behind_pr upd-pushed 3 0; echo "$H3" >"$FX/merge_head"
run stop "a merge attempted on a head that is no longer the pull request's is refused (must not pass)" --update
grep -q -- "--match-head-commit $H2" "$FX/calls" && grep -q 'Head branch was modified' "$FX/out"; upd "  GitHub refused the merge on that head, and the refusal is printed" $?

behind_pr upd-moved 3 0; touch "$FX/update_moved"
run stop "the head moved before the update: GitHub refuses it (422) and nothing merges" --update
grep -q "expected head sha didn't match" "$FX/out" && grep -q 'GitHub refused to update the branch' "$FX/out"; upd "  it says GitHub refused the update, with GitHub's answer" $?

behind_pr upd-other 3 0; echo "$H3" >"$FX/parent"
run stop "the new head is not the update's (its first parent is not the head read): stops (must not pass)" --update
grep -q "first parent is $H3, not $H" "$FX/out"; upd "  it says whose parent it is" $?
reason "  and the reason line carries the head it read after the update" "reason: head-moved head=$H2"

behind_pr upd-again 3 2
run stop "behind again just before the merge: stops, does not update twice" --update
grep -q "behind main again" "$FX/out"; upd "  it says it is behind again" $?
[ "$(grep -c 'update-branch' "$FX/calls")" = 1 ] && s=0 || s=1; upd "  and it updated once only" $s

behind_pr upd-stuck 3 0; rm "$FX/new_head"
run stop "the update is accepted but the head never moves: stops" --update
grep -q "head is still $H" "$FX/out"; upd "  it says the head did not move" $?

behind_pr upd-current 0
run merge "not behind, --update: nothing updated, merged on the head" --update
! grep -q 'update-branch' "$FX/calls" && grep -q -- "--match-head-commit $H" "$FX/merged"; upd "  no update call, the head it read is merged" $?

setup upd-unread
run stop "--update and how far behind cannot be read: stops" --update
! grep -q 'update-branch' "$FX/calls"; upd "  and nothing is updated" $?

setup upd-round
PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round --update >"$FX/out" 2>&1; rc=$?
[ "$rc" = 2 ] && s=0 || s=1; upd "--update with --round: usage, exit 2 (--round only reads)" $s

behind_pr upd-off 3 0
run merge "behind, no --update: merged as before, on the head it read"
! grep -qE 'compare/|update-branch' "$FX/calls" && ! grep -qi 'behind\|^update' "$FX/out"; upd "  without --update: no new call and no new line" $?

echo "-- what is already visible stops before --update and the wait (#1264)"
pre() { # <label> <status>: one assertion
  if [ "$2" = 0 ]; then pass=$((pass+1)); echo "  PASS  pre   $1"; else fail=$((fail+1)); echo "  FAIL  pre   $1"; sed 's/^/        /' "$FX/out"; fi
}
untouched() { # nothing updated and no wait for the checks
  ! grep -q 'update-branch' "$FX/calls" && ! grep -q '^pr checks 7 -R o/r --json name,state,link --jq' "$FX/calls"
}
behind_pr pre-comment 3 0
printf '[{"id":1,"in_reply_to_id":null,"path":"a.sh","line":3,"body":"P2 x"}]' >"$FX/comments.json"
run stop "behind, --update, an inline comment with no reply: stops" --update
untouched && grep -qF 'before updating or waiting: inline comments with no reply' "$FX/out" && grep -qF 'a.sh:3' "$FX/out"
pre "  before the update and the wait, naming the comment" $?

behind_pr pre-red 3 0
printf '[{"name":"ci / install","state":"FAILURE"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "behind, --update, a check red on the head: stops" --update
untouched && grep -qxF "STOP: FAILURE"$'\t'"ci / install" "$FX/out"; pre "  before the update and the wait, naming the check" $?

behind_pr pre-cancelled 3 0
printf '[{"name":"ci / install","state":"CANCELLED"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run stop "a check cancelled on the head: stops before the update" --update
untouched; pre "  nothing updated" $?

behind_pr pre-latepass 3 0
printf '[{"name":"ci / install","state":"FAILURE","startedAt":"2026-10-01T10:00:00Z"},{"name":"ci / install","state":"SUCCESS","startedAt":"2026-10-01T10:30:00Z"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
run merge "a check that failed and then passed on a later run: no stop, updated and merged" --update

behind_pr pre-pending 3 0
printf '[{"name":"ci / install","state":"IN_PROGRESS"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"; printf '%s' "$green" >"$FX/checks-new.json"
run merge "a check still running on the old head is not a stop: updated, and merged once green" --update

behind_pr pre-conflict 3 0
jq '.mergeable = "CONFLICTING"' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
run stop "a merge conflict with the base: stops" --update
untouched && grep -qF 'has a merge conflict with its base branch' "$FX/out"; pre "  before the update and the wait, saying so" $?

behind_pr pre-unknown 3 0
jq '.mergeable = "UNKNOWN"' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
run merge "mergeable UNKNOWN: no stop" --update

for r in comments checks mergeable; do
  behind_pr "pre-unread-$r" 3 0
  case "$r" in comments) touch "$FX/comments_fail_once" ;; checks) touch "$FX/checks_fail_once" ;; mergeable) touch "$FX/mergeable_fail" ;; esac
  run merge "the pre-check cannot read the $r: no stop, it goes on as before" --update
  case "$r" in
    comments) read_pat='^api --paginate repos/o/r/pulls/7/comments'; used="$FX/comments_fail_once" ;;
    checks) read_pat='^pr checks 7 -R o/r --json name,state,startedAt,completedAt,workflow'; used="$FX/checks_fail_once" ;;
    mergeable) read_pat='^pr view 7 -R o/r --json mergeable'; used="" ;;
  esac
  first="$(grep -n -m1 "$read_pat" "$FX/calls" | cut -d: -f1)"; upd_at="$(grep -n -m1 'update-branch' "$FX/calls" | cut -d: -f1)"
  [ -n "$first" ] && [ -n "$upd_at" ] && [ "$first" -lt "$upd_at" ] && { [ -z "$used" ] || [ ! -f "$used" ]; } && s=0 || s=1
  pre "  the failed read was the pre-check's, before the update, and the branch is still updated" $s
done

setup pre-round
printf '[{"id":1,"in_reply_to_id":null,"path":"a.sh","line":3,"body":"P2 x"}]' >"$FX/comments.json"
jq '.mergeable = "CONFLICTING"' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --round >"$FX/out" 2>&1; rc=$?
[ "$rc" = 0 ] && ! grep -q 'before updating' "$FX/out" && ! grep -q 'json mergeable' "$FX/calls"
pre "--round: no pre-check, exit 0 as before" $?

echo "-- --expect-head (#1405): the head a person saw, or that head with merges of the base alone"
# A real origin in a temporary folder (MERGE_GIT_URL): main, and refs/pull/7/head
# at A, which adds a.py with print("A B"). Each case moves the head its own way.
gitq() { git -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c init.defaultBranch=main "$@"; }
eh_setup() { # <case>: sets FX (setup), EH (the origin), EW (a clone on the PR's branch), A
  setup "$1"; EH="$work/$1-origin.git"; EW="$work/$1-dev"
  git init -q --bare "$EH"; git -C "$EH" symbolic-ref HEAD refs/heads/main
  { gitq init -q "$EW" && ( cd "$EW" && echo base >b.txt && gitq add . && gitq commit -qm base && git remote add origin "$EH" \
      && git push -q origin HEAD:refs/heads/main && git switch -qc feat && printf 'print("A B")\n' >a.py && gitq add . \
      && gitq commit -qm feat && git push -q origin HEAD:refs/pull/7/head ); } >/dev/null 2>&1
  A="$(git -C "$EW" rev-parse HEAD)"; eh_head "$A"; eh_base
}
eh_base() { git -C "$EH" rev-parse refs/heads/main >"$FX/base_tip"; } # the base's tip, as the fake gh names it
eh_head() { # <sha>: the pull request's head, in the fixture and on the origin
  git -C "$EW" push -q -f origin "$1:refs/pull/7/head" >/dev/null 2>&1
  jq --arg h "$1" '.headRefOid = $h' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
}
eh_main_moves() { ( cd "$EW" && git switch -q -c m origin/main 2>/dev/null || git switch -q m; echo "m$RANDOM" >>b.txt && gitq commit -qam main && git push -q origin HEAD:refs/heads/main && git switch -q feat ) >/dev/null 2>&1; git -C "$EW" fetch -q origin; eh_base; }
eh_run() { # <merge|stop> <label> [args]: run with the origin as MERGE_GIT_URL
  local want="$1" label="$2"; shift 2
  MERGE_GIT_URL="$EH" run "$want" "$label" "$@"
}
waited() { grep -q '^pr checks 7 -R o/r --json name,state,link --jq' "$FX/calls" || grep -q 'update-branch' "$FX/calls"; }

eh_setup eh-same
eh_run merge "the head is the expected head" --expect-head "$A"
grep -q -- "--match-head-commit $A" "$FX/merged" && grep -qx "expect-head: $A is the expected head" "$FX/out"; pre "  it merges that head and says so" $?

eh_setup eh-merge; eh_main_moves
( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1; M="$(git -C "$EW" rev-parse HEAD)"; eh_head "$M"
eh_run merge "the head moved by one merge of the base" --expect-head "$A"
grep -q -- "--match-head-commit $M" "$FX/merged" && grep -q "^expect-head: $M is $A with merges of main alone" "$FX/out"; pre "  it merges the merged head, named with --match-head-commit" $?

eh_setup eh-two; eh_main_moves
( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1; eh_main_moves
( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1; eh_head "$(git -C "$EW" rev-parse HEAD)"
eh_run merge "the head moved by two merges of the base" --expect-head "$A"

eh_setup eh-commit
( cd "$EW" && echo more >>b.txt && gitq commit -qam more ) >/dev/null 2>&1; B="$(git -C "$EW" rev-parse HEAD)"; eh_head "$B"
eh_run stop "the head moved by a commit" --expect-head "$A"
grep -qF "STOP: expect-head: the head is $B, not $A" "$FX/out" && ! waited; pre "  it names both heads, before any wait or update" $?
reason "  and the reason line carries the head it compared" "reason: expect-head-differs head=$B"

eh_setup eh-merge-edit; eh_main_moves
( cd "$EW" && gitq merge -q --no-commit --no-ff origin/main; printf 'print("A  B")\n' >a.py && git add a.py && gitq commit -qm "merge main" ) >/dev/null 2>&1
eh_head "$(git -C "$EW" rev-parse HEAD)"
eh_run stop "the head moved by a merge of the base that also edits a file" --expect-head "$A"
grep -qF 'carries an edit of its own' "$FX/out"; pre "  it says the merge carries an edit" $?

eh_setup eh-space
( cd "$EW" && printf 'print("AB")\n' >a.py && gitq commit -qam ws ) >/dev/null 2>&1; eh_head "$(git -C "$EW" rev-parse HEAD)"
eh_run stop "the head moved by a whitespace-only edit inside a string" --expect-head "$A"
grep -qF "STOP: expect-head: the head is" "$FX/out"; pre "  it stops as a head that differs" $?

eh_setup eh-gone
( cd "$EW" && printf 'print("A B")\nx = 1\n' >a.py && gitq commit -q --amend -am rewritten ) >/dev/null 2>&1; eh_head "$(git -C "$EW" rev-parse HEAD)"
git -C "$EH" reflog expire --expire=now --all >/dev/null 2>&1; git -C "$EH" gc -q --prune=now >/dev/null 2>&1
eh_run stop "the expected head is no longer reachable (the branch was rewritten)" --expect-head "$A"
grep -qF "STOP: expect-head: the head is" "$FX/out"; pre "  it stops as a head that differs" $?

eh_setup eh-unread
( cd "$EW" && echo more >>b.txt && gitq commit -qam more ) >/dev/null 2>&1; eh_head "$(git -C "$EW" rev-parse HEAD)"
MERGE_GIT_URL="$work/no-such-origin.git" run stop "the comparison's read fails (the fetch)" --expect-head "$A"
grep -qF "STOP: expect-head: cannot compare the head" "$FX/out" && ! waited; pre "  it says it cannot compare, before any wait or update" $?
reason_head "  and the reason line carries the head it could not compare" expect-head-unknown

# --update: GitHub makes the new head asynchronously; what the run reads after it
# is compared too (first parent the head it read, second on the base, the
# merge's own tree), so a commit pushed in its place does not merge on the approval.
eh_update() { # <case> <how>: the head after the update is a merge of main into A, or a plain child of A
  eh_setup "$1"; eh_main_moves
  if [ "$2" = merge ]; then ( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1
  else ( cd "$EW" && printf 'print("AB")\n' >a.py && gitq commit -qam child ) >/dev/null 2>&1; fi
  U="$(git -C "$EW" rev-parse HEAD)"; git -C "$EW" push -q -f origin "$U:refs/pull/7/head" >/dev/null 2>&1
  echo 3 >"$FX/behind"; printf '0\n' >>"$FX/behind"; echo "$U" >"$FX/new_head"
}
eh_update eh-update merge
eh_run merge "--update: the head the update makes, a merge of the base, merges" --update --expect-head "$A"
grep -q -- "--match-head-commit $U" "$FX/merged"; pre "  the merge names the updated head" $?
eh_update eh-update-child child
eh_run stop "--update: a plain child of the approved head read after the update stops" --update --expect-head "$A"
grep -qF "STOP: expect-head: the head is $U, not $A" "$FX/out"; pre "  it names both heads" $?

setup eh-badsha
PATH="$work/bin:$PATH" bash "$script" 7 --repo o/r --expect-head abc1234 >"$FX/out" 2>&1; rc=$?
[ "$rc" = 2 ] && [ ! -f "$FX/merged" ] && s=0 || s=1; pre "--expect-head with a short sha: usage, exit 2" $s
bash "$script" --help | grep -q -- '--expect-head <sha>'; pre "--help names --expect-head" $?
# The base is the one the pull request's repository names, wherever the commits
# are fetched from: a place whose main holds a commit the repository's main
# does not (MERGE_GIT_URL in the environment) cannot make a merge of that
# commit count as a merge of the base.
eh_setup eh-foreign; SUB="$work/eh-foreign-substitute.git"
git clone -q --bare "$EH" "$SUB" >/dev/null 2>&1
( cd "$EW" && git switch -q -c x origin/main && echo foreign >x.txt && gitq add . && gitq commit -qm "only on the substitute's main" \
    && git push -q "$SUB" HEAD:refs/heads/main && git switch -q feat && gitq merge -q --no-edit x ) >/dev/null 2>&1
B="$(git -C "$EW" rev-parse HEAD)"; eh_head "$B"; git -C "$EW" push -q -f "$SUB" "$B:refs/pull/7/head" >/dev/null 2>&1
MERGE_GIT_URL="$SUB" run stop "the fetch comes from a place whose main is not the repository's: a merge of its main is not a merge of the base" --expect-head "$A"
grep -qF "STOP: expect-head: the head is $B, not $A" "$FX/out" && grep -qF "which is not on main" "$FX/out" && ! waited; pre "  it names both heads and the commit that is not on the base" $?

eh_setup eh-base-unread; eh_main_moves
( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1; eh_head "$(git -C "$EW" rev-parse HEAD)"; rm -f "$FX/base_tip"
eh_run stop "the repository's own base tip cannot be read" --expect-head "$A"
grep -qF "STOP: expect-head: cannot compare the head" "$FX/out" && ! waited; pre "  it says it cannot compare, before any wait or update" $?
reason_head "  and the reason line carries the head it could not compare" expect-head-unknown

eh_setup eh-base-missing; eh_main_moves
( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1; eh_head "$(git -C "$EW" rev-parse HEAD)"
echo 2222222222222222222222222222222222222222 >"$FX/base_tip"
eh_run stop "the fetch does not hold the base tip the repository names" --expect-head "$A"
grep -qF "STOP: expect-head: cannot compare the head" "$FX/out"; pre "  it says it cannot compare" $?
reason_head "  and the reason line carries the head it could not compare" expect-head-unknown

setup repo-twice
PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --update --repo other/repo >"$FX/out" 2>&1; rc=$?
[ "$rc" = 2 ] && [ ! -f "$FX/merged" ] && [ ! -s "$FX/calls" ] && grep -q -- '--repo given twice' "$FX/out" && s=0 || s=1
pre "--repo twice (the caller's, then another): usage, exit 2, nothing read or merged" $s
setup repo-twice-same
PATH="$work/bin:$PATH" MERGE_POLL=0 bash "$script" 7 --repo o/r --repo o/r >"$FX/out" 2>&1; rc=$?
[ "$rc" = 2 ] && [ ! -f "$FX/merged" ] && [ ! -s "$FX/calls" ] && s=0 || s=1
pre "--repo twice with the same name: usage, exit 2 all the same" $s

echo "-- --expect-head: nothing inherited decides what a merge is (#1405, follow-up)"
eh_conflict() { # main gets its own a.py, and the head becomes the merge git makes with the union driver
  ( cd "$EW" && git switch -q -c m origin/main && printf 'print("main")\n' >a.py && gitq add a.py && gitq commit -qm main \
      && git push -q origin HEAD:refs/heads/main && git switch -q feat && gitq -c merge.default=union merge -q --no-edit m ) >/dev/null 2>&1
  eh_base; B="$(git -C "$EW" rev-parse HEAD)"; eh_head "$B"
}
# The head is a merge of main that also edits a.py; another repository, named by an inherited GIT_DIR, replaces it with the plain merge.
eh_setup eh-replace; eh_main_moves; R="$work/eh-replace-other.git"
( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1; M="$(git -C "$EW" rev-parse HEAD)"
( cd "$EW" && printf 'print("A  B")\n' >a.py && gitq commit -q --amend -am "merge main" ) >/dev/null 2>&1; B="$(git -C "$EW" rev-parse HEAD)"; eh_head "$B"
{ git clone -q --bare "$EH" "$R" && git -C "$EW" push -q "$R" "$M:refs/keep/m" "$B:refs/keep/b" && git -C "$R" replace "$B" "$M"; } >/dev/null 2>&1
GIT_DIR="$R" eh_run stop "an inherited GIT_DIR whose repository replaces the edited merge with a plain one" --expect-head "$A"
grep -qF 'carries an edit of its own' "$FX/out"; pre "  the edit is still seen" $?
eh_setup eh-config; eh_conflict; printf '[merge]\n\tdefault = union\n' >"$FX/gitconfig"
GIT_CONFIG_GLOBAL="$FX/gitconfig" eh_run stop "an inherited configuration with merge.default=union: a conflict resolved in the head is not a plain merge" --expect-head "$A"
grep -qF 'conflicts, so' "$FX/out"; pre "  the conflict is still seen" $?
eh_setup eh-attr; ( cd "$EW" && echo 'a.py merge=union' >.gitattributes && gitq add . && gitq commit -qm attributes ) >/dev/null 2>&1
A="$(git -C "$EW" rev-parse HEAD)"; eh_head "$A"; eh_conflict
GIT_ATTR_SOURCE=refs/head eh_run stop "a merge=union attribute in the head's tree, with an inherited GIT_ATTR_SOURCE naming it" --expect-head "$A"
grep -qF 'conflicts, so' "$FX/out"; pre "  the conflict is still seen" $?
eh_run stop "the same attribute with nothing inherited: attributes in a tree are not read" --expect-head "$A"

echo "-- --expect-head: the base compared against is the base merged into (#1405, follow-up)"
eh_setup eh-retarget; echo "jq '.baseRefName = \"release/1\"' '$FX/pr.json' >'$FX/p' && mv '$FX/p' '$FX/pr.json'" >"$FX/hook_checks"
eh_run stop "retargeted to another branch after the comparison" --expect-head "$A"
grep -qF 'is now release/1, not main' "$FX/out"; pre "  it names both branches" $?
reason "  and the reason line carries the base it has now" "reason: expect-base-differs base=release/1"
eh_moved() { # <case> <what base_tip becomes at the first read of the checks>: the head is a merge of main into A
  eh_setup "$1"; old="$(cat "$FX/base_tip")"; eh_main_moves
  ( cd "$EW" && gitq merge -q --no-edit origin/main && git switch -q m && echo later >>b.txt && gitq commit -qam later && git push -q origin HEAD:refs/heads/later && git switch -q feat ) >/dev/null 2>&1
  eh_head "$(git -C "$EW" rev-parse HEAD)"
  if [ "$2" = rewound ]; then echo "echo $old >'$FX/base_tip'" >"$FX/hook_checks"; else echo "echo $(git -C "$EW" rev-parse m) >'$FX/base_tip'" >"$FX/hook_checks"; fi
}
eh_moved eh-rewind rewound
eh_run stop "the base rewound to before the commit the head's merge brought in" --expect-head "$A"
grep -qF 'no longer holds' "$FX/out" && grep -qF 'rewound' "$FX/out"; pre "  it names the commit the base lost" $?
reason "  and the reason line carries the base that was rewound" "reason: base-rewound base=main"
eh_moved eh-forward forward
eh_run merge "the base moved forward after the comparison" --expect-head "$A"
eh_setup eh-after; echo release/1 >"$FX/base_after_merge"
eh_run merge "retargeted between the last read and GitHub's merge: it merges, as GitHub offers no base condition" --expect-head "$A"
grep -q '^WARNING: expect-head: merged into release/1, not main' "$FX/out"; pre "  and a WARNING names the branch it went to" $?
eh_setup eh-after-unread; : >"$FX/base_after_merge"
eh_run merge "the base cannot be read again after the merge: it merged" --expect-head "$A"
grep -q '^WARNING: expect-head: the branch .* merged into could not be read again' "$FX/out" && ! grep -q retargeted "$FX/out"; pre "  and the WARNING says unread, not retargeted" $?

# The base a person was shown (#1405, --expect-base). eh_retargeted: the pull
# request's base is already release/1 when the run starts, the head still A.
eh_retargeted() { eh_setup "$1"; jq '.baseRefName = "release/1"' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"; }
eh_retargeted eh-base-before
eh_run merge "retargeted before the run starts, no --expect-base: it merges, as the run is not told the base the person saw" --expect-head "$A"
grep -q -- "--match-head-commit $A" "$FX/merged" && ! grep -q 'expect-base' "$FX/out"; pre "  the approved head went into release/1, and nothing is said about the base" $?
eb_msg='STOP: expect-base: the pull request'"'"'s base branch is release/1, not main, the one the person was shown: it was retargeted. Nothing merges.'
quiet() { ! grep -qE '^pr checks|update-branch|/compare/|/comments' "$FX/calls"; } # no check, comment or behind read, no update
eh_retargeted eh-base-stop
eh_run stop "retargeted before the run starts, --expect-base main" --expect-head "$A" --expect-base main
grep -qxF "$eb_msg" "$FX/out" && quiet; pre "  it names both branches, before any wait, with no check or comment read" $?
reason "  and the reason line carries the base it has" "reason: expect-base-differs base=release/1"
eh_retargeted eh-base-stop-update; echo 3 >"$FX/behind"; printf '0\n' >>"$FX/behind"; echo "$H" >"$FX/new_head"
eh_run stop "the same with --update, on a head that is behind" --update --expect-head "$A" --expect-base main
grep -qxF "$eb_msg" "$FX/out" && quiet; pre "  the same stop, and no update is attempted" $?
eh_setup eh-base-same
eh_run merge "--expect-base names the base the pull request has" --expect-head "$A" --expect-base main
grep -q -- "--match-head-commit $A" "$FX/merged" && [ "$(grep -c 'expect-base' "$FX/out")" = 1 ] \
  && [ "$(grep -n -m1 -xF 'expect-base: main is the expected base' "$FX/out" | cut -d: -f1)" = 2 ] && grep -n -xF "expect-head: $A is the expected head" "$FX/out" | grep -q '^3:'
pre "  the expected head is merged, after one line naming the base, before the head's line" $?
eh_setup eh-base-order
eh_run merge "the same with --expect-base before --expect-head" --expect-base main --expect-head "$A"
grep -qxF 'expect-base: main is the expected base' "$FX/out" && grep -q -- "--match-head-commit $A" "$FX/merged"; pre "  the same line, and the expected head is merged" $?
eh_retargeted eh-base-slash
eh_run merge "a base name with a slash, expected and present" --expect-head "$A" --expect-base release/1
grep -qxF 'expect-base: release/1 is the expected base' "$FX/out"; pre "  and the line names it" $?
eh_retargeted eh-base-slash-merge; eh_main_moves; git -C "$EH" update-ref refs/heads/release/1 refs/heads/main
( cd "$EW" && gitq merge -q --no-edit origin/main ) >/dev/null 2>&1; eh_head "$(git -C "$EW" rev-parse HEAD)"
eh_run merge "the same, the head moved by a merge of that base" --expect-head "$A" --expect-base release/1
grep -qF "with merges of release/1 alone (1)" "$FX/out" && grep -qxF 'expect-base: release/1 is the expected base' "$FX/out"; pre "  the line names release/1, and the comparison is made against it" $?
eh_setup eh-base-prefix; jq '.baseRefName = "main2"' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
eh_run stop "a base whose name only starts with the expected one" --expect-head "$A" --expect-base main
grep -qF "STOP: expect-base: the pull request's base branch is main2, not main," "$FX/out"; pre "  the whole name is compared" $?
eh_setup eh-base-retarget; echo "jq '.baseRefName = \"release/1\"' '$FX/pr.json' >'$FX/p' && mv '$FX/p' '$FX/pr.json'" >"$FX/hook_checks"
eh_run stop "retargeted after the first read, with --expect-base: the stop just before the merge, as without it" --expect-head "$A" --expect-base main
grep -qF 'STOP: expect-head: the pull request'"'"'s base branch is now release/1, not main' "$FX/out" && ! grep -q 'STOP: expect-base' "$FX/out" && grep -qxF 'expect-base: main is the expected base' "$FX/out"; pre "  the first read matched, and it is the existing stop, naming both branches" $?
eh_setup eh-base-name-unread; jq '.baseRefName = ""' "$FX/pr.json" >"$FX/p" && mv "$FX/p" "$FX/pr.json"
eh_run stop "the base cannot be read, with --expect-base" --expect-head "$A" --expect-base main
grep -qF 'its base branch could not be read; unknown is not the same' "$FX/out" && ! grep -q 'expect-base' "$FX/out"; pre "  it stops as cannot compare, as without it" $?
reason_head "  and the reason line carries the head, from the stop on an unread base" expect-head-unknown
eb_usage() { # <label> <message> [args]: exit 2 with that message, nothing read or merged
  local label="$1" msg="$2" rc s; shift 2
  PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_GIT_URL="$EH" bash "$script" 7 --repo o/r "$@" >"$FX/out" 2>&1; rc=$?
  [ "$rc" = 2 ] && [ ! -f "$FX/merged" ] && [ ! -s "$FX/calls" ] && grep -qxF -- "$msg" "$FX/out" && s=0 || s=1
  pre "$label: usage, exit 2, nothing read or merged" $s
}
eh_retargeted eh-base-alone
eb_usage "--expect-base without --expect-head" "--expect-base goes with --expect-head" --expect-base main
eh_retargeted eh-base-twice
eb_usage "--expect-base twice (the base shown, then the current one)" "--expect-base given twice: a run is bound to one base" --expect-head "$A" --expect-base main --expect-base release/1
eh_setup eh-base-twice-same
eb_usage "--expect-base twice with the same name" "--expect-base given twice: a run is bound to one base" --expect-head "$A" --expect-base main --expect-base main
eh_setup eh-base-empty
eb_usage "--expect-base with an empty name" "--expect-base takes a branch name" --expect-head "$A" --expect-base ""
eh_retargeted eh-base-dash; echo 3 >"$FX/behind"
eb_usage "--expect-base followed by another option (--update)" "--expect-base takes a branch name" --expect-head "$A" --expect-base --update
eh_setup eh-base-novalue
eb_usage "--expect-base as the last word, with no name" "--expect-base takes a branch name" --expect-head "$A" --expect-base
# --round: --expect-head does not go with it, so the two together are refused as
# --expect-head alone is; --expect-base alone is refused for lacking --expect-head.
eh_setup eh-base-round
eb_usage "--round with --expect-head and --expect-base" "--expect-head goes with a merge, not --round" --round --expect-head "$A" --expect-base main
eh_setup eh-base-round-alone
eb_usage "--round with --expect-base alone" "--expect-base goes with --expect-head" --round --expect-base main
bash "$script" --help | grep -q -- '--expect-base <name>'; pre "--help names --expect-base" $?
# A second --expect-head never replaces the first: the head is B, the caller
# passes the approved A, and an option added after it names B.
eh_setup eh-twice
( cd "$EW" && echo more >>b.txt && gitq commit -qam more ) >/dev/null 2>&1; B="$(git -C "$EW" rev-parse HEAD)"; eh_head "$B"
PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_GIT_URL="$EH" bash "$script" 7 --repo o/r --update --expect-head "$A" --expect-head "$B" >"$FX/out" 2>&1; rc=$?
[ "$rc" = 2 ] && [ ! -f "$FX/merged" ] && [ ! -s "$FX/calls" ] && grep -q 'given twice' "$FX/out"
pre "--expect-head twice (the approved head, then the current one): usage, exit 2, nothing read or merged" $?
eh_setup eh-twice-same
PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_GIT_URL="$EH" bash "$script" 7 --repo o/r --expect-head "$A" --expect-head "$A" >"$FX/out" 2>&1; rc=$?
[ "$rc" = 2 ] && [ ! -f "$FX/merged" ] && [ ! -s "$FX/calls" ] && s=0 || s=1
pre "--expect-head twice with the same sha: usage, exit 2 all the same" $s

echo "-- the checks wait has a bound, and names a job GitHub left hanging (#1264)"
hung='[{"name":"ci / install","state":"IN_PROGRESS","link":"https://github.com/o/r/actions/runs/55/job/66"},{"name":"third-party / review","state":"SUCCESS"}]'
setup stall; printf '%s' "$hung" >"$FX/checks.json"; printf '{"status":"completed"}' >"$FX/run-55.json"
run stop "a pending job whose run has completed: stops"
grep -qF 'ci / install (job 66) is still in progress, though its run 55 has completed' "$FX/out" \
  && grep -qxF 'STOP:   gh run rerun 55 --job 66 --repo o/r' "$FX/out"; pre "  it names the job and the run, and prints the re-run command" $?
reason "  and the reason line carries the run and the job" "reason: check-job-hung run=55 job=66"
! grep -qE '/rerun|run rerun' "$FX/calls"; pre "  and re-runs nothing" $?

setup stall-young; printf '%s' "$hung" >"$FX/checks.json"; printf '{"status":"completed"}' >"$FX/run-55.json"
PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_CHECKS_WAIT=0 MERGE_STALL_WAIT=600 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
[ "$rc" = 1 ] && [ ! -f "$FX/merged" ] && ! grep -q 'run rerun' "$FX/out" && grep -qF 'still pending after 0 minute(s)' "$FX/out"
pre "a completed run seen for less than MERGE_STALL_WAIT: not a stall yet; the overall bound stops it as not green" $?

setup stall-carry; printf '%s' "$hung" >"$FX/checks.json"; printf '{"status":"completed"}' >"$FX/run-55.json"
PATH="$work/bin:$PATH" MERGE_POLL=1 MERGE_CHECKS_WAIT=30 MERGE_STALL_WAIT=2 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
[ "$rc" = 1 ] && grep -qxF 'STOP:   gh run rerun 55 --job 66 --repo o/r' "$FX/out" && ! grep -q 'still pending after' "$FX/out" \
  && [ "$(grep -c '^api repos/o/r/actions/runs/55 --jq .status' "$FX/calls")" -ge 2 ]
pre "a stall seen over several polls: its first sighting is kept, and it stops once MERGE_STALL_WAIT has passed" $?

setup wait-green; printf '[{"name":"ci / install","state":"IN_PROGRESS"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/pending.json"; echo 4 >"$FX/pending_reads"
PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_ANALYZE_WAIT=0 MERGE_CHECKS_WAIT=30 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
s=1; [ "$rc" = 0 ] && [ -f "$FX/merged" ] && [ "$(grep -c '^pr checks 7 -R o/r --json name,state,link --jq' "$FX/calls")" -ge 3 ] && s=0
pre "a check pending for a few polls, then green: waited for, read again, merged" "$s"

setup stall-running; printf '%s' "$hung" >"$FX/checks.json"; printf '{"status":"in_progress"}' >"$FX/run-55.json"
run stop "a pending job whose run is still in progress: not a stall, the bound stops it"
! grep -q 'run rerun' "$FX/out" && grep -qF 'still pending after' "$FX/out" && grep -qF 'checks not green' "$FX/out"
pre "  it says what is still pending, and not green" $?

setup stall-unread; printf '%s' "$hung" >"$FX/checks.json"
run stop "the run cannot be read: not a stall, the bound stops it"
! grep -q 'run rerun' "$FX/out"; pre "  and no re-run line" $?

echo "-- a refused merge, or a long wait, names a cancelled run, a job left in progress or a base that moved (#1407)"
cr() { printf '{"check_runs":[%s]}' "$(IFS=,; echo "$*")" >"$FX/check-runs.json"; }
crun() { # <id> <name> <status> <conclusion|null> <run>
  local c="$4"; [ "$c" = null ] || c="\"$c\""
  printf '{"id":%s,"name":"%s","status":"%s","conclusion":%s,"details_url":"https://github.com/o/r/actions/runs/%s/job/%s"}' "$1" "$2" "$3" "$c" "$5" "$1"
}
ok_run="$(crun 40 install completed success 30)"
# refused_pr <case>: green checks, and GitHub refuses the merge as it did with a cancelled run (#799 F53).
refused_pr() { setup "$1"; echo 1 >"$FX/merge_rc"; printf '%s\n' "$blocked" >"$FX/merge_err"; echo 0 >"$FX/behind"; wr; }
# wr [<id>:<name>:<status>:<conclusion>]...: the head's Actions runs (#1469); none given is a read with no run.
wr() { local r out=""; for r in "$@"; do IFS=: read -r i n st co <<<"$r"
  out+="${out:+,}{\"id\":$i,\"name\":\"$n\",\"head_sha\":\"$H\",\"status\":\"$st\",\"conclusion\":\"$co\"}"; done
  printf '{"workflow_runs":[%s]}' "$out" >"$FX/runs-$H.json"; }
cause() { if [ "$2" = 0 ]; then pass=$((pass+1)); echo "  PASS  $1"; else fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$FX/out"; fi; }
# The stop words callers read appear in no cause line, and nothing is re-run.
clean() { ! grep '^causes:' "$FX/out" | grep -qE 'inline comments with no reply|FAILURE|merge conflict' && ! grep -qE '^run |/rerun' "$FX/calls"; }
ncause() { grep -c '^causes:' "$FX/out"; }

refused_pr cause-cancelled; cr "$ok_run" "$(crun 41 lint completed cancelled 31)"
run stop "a cancelled run alone"
grep -qxF 'causes: a cancelled run on '"$H"': lint (run 31). Re-run it: gh run rerun 31 --repo o/r' "$FX/out" && [ "$(ncause)" = 1 ] \
  && grep -qF "$blocked" "$FX/out" && grep -qxF 'STOP: gh pr merge refused' "$FX/out" && clean && grep -qF 'check-runs?filter=all' "$FX/calls"
cause "  one line names it with gh run rerun <id>; every check run is read, not only the newest of a name; the refusal and the stop are as before; nothing re-run" $?

refused_pr cause-concluded; cr "$ok_run" "$(crun 42 test in_progress success 32)"
run stop "a job in_progress whose conclusion is set, alone"
grep -qxF 'causes: test (job 42) is left in progress though its conclusion is already success. Re-run the job: gh run rerun 32 --job 42 --repo o/r' "$FX/out" \
  && [ "$(ncause)" = 1 ] && clean
cause "  one line with gh run rerun <run> --job <job>" $?

refused_pr cause-runcompleted; cr "$ok_run" "$(crun 43 test in_progress null 33)"; printf '{"status":"completed"}' >"$FX/run-33.json"
run stop "a job in_progress whose run is completed, alone"
grep -qxF 'causes: test (job 43) is left in progress though its run 33 has completed. Re-run the job: gh run rerun 33 --job 43 --repo o/r' "$FX/out" \
  && [ "$(ncause)" = 1 ] && clean
cause "  one line with gh run rerun <run> --job <job>" $?

refused_pr cause-running; cr "$ok_run" "$(crun 44 test in_progress null 34)"; printf '{"status":"in_progress"}' >"$FX/run-34.json"
run stop "a job in progress in a run in progress is not a cause"
grep -qxF 'causes: none of the three known ones found (a cancelled run, a job left in progress, a head behind its base)' "$FX/out" && [ "$(ncause)" = 1 ]
cause "  the none line alone" $?

refused_pr cause-rununread; cr "$ok_run" "$(crun 46 test in_progress null 36)"
run stop "a job in progress whose run cannot be read"
grep -qxF 'causes: whether run 36 has completed could not be read, so test (job 46) was not judged left in progress' "$FX/out" && [ "$(ncause)" = 1 ]
cause "  one line says it was not judged, and no none line" $?

refused_pr cause-behind; cr "$ok_run"; echo 2 >"$FX/behind"
run stop "a head behind its base, alone"
grep -qxF "causes: $H is 2 commit(s) behind main, which refuses it where the base requires branches to be up to date. Run this again with --update to bring it up to date." "$FX/out" && [ "$(ncause)" = 1 ] && clean
cause "  one line saying --update brings it up to date" $?

refused_pr cause-two; cr "$ok_run" "$(crun 41 lint completed cancelled 31)" "$(crun 45 docs completed cancelled 31)"; echo 3 >"$FX/behind"
run stop "a cancelled run and a head behind its base, together"
grep -qxF 'causes: a cancelled run on '"$H"': lint, docs (run 31). Re-run it: gh run rerun 31 --repo o/r' "$FX/out" \
  && grep -qF "is 3 commit(s) behind main" "$FX/out" && [ "$(ncause)" = 2 ] && clean
cause "  one line each, the two jobs of one run on one line" $?

refused_pr cause-none; cr "$ok_run"
run stop "none of the three"
grep -qxF 'causes: none of the three known ones found (a cancelled run, a job left in progress, a head behind its base)' "$FX/out" \
  && [ "$(ncause)" = 1 ] && grep -qF "$blocked" "$FX/out" && grep -qxF 'STOP: gh pr merge refused' "$FX/out"
cause "  one line says so, and the refusal is printed as today" $?

refused_pr cause-unread
run stop "the check runs cannot be read"
grep -qxF "causes: the check runs of $H could not be read, so a cancelled run or a job left in progress was not looked for" "$FX/out" \
  && [ "$(ncause)" = 1 ] && grep -qxF 'STOP: gh pr merge refused' "$FX/out"
cause "  one line says that cause was not read, and no none line" $?

# F58: the cancelled run is the older; a newer run of the workflow passed and holds the check.
refused_pr cause-nojob; cr "$(crun 40 install completed success 60)"; wr "51:ci:completed:cancelled" "60:ci:completed:success"
run stop "a run cancelled before its first job has no check run (#1469)"
grep -qxF 'causes: a cancelled run on '"$H"' that no check run shows: ci (run 51). Re-run it: gh run rerun 51 --repo o/r' "$FX/out" \
  && [ "$(ncause)" = 1 ] && clean && grep -qF "actions/runs -f head_sha=$H" "$FX/calls"
cause "  named from the head's Actions runs, with gh run rerun <id>, beside a newer run of the workflow that passed; nothing re-run" $?

refused_pr cause-nojob-dup; cr "$ok_run" "$(crun 41 lint completed cancelled 31)"; wr "31:ci:completed:cancelled"
run stop "a cancelled run both reads see is named once"
grep -qxF 'causes: a cancelled run on '"$H"': lint (run 31). Re-run it: gh run rerun 31 --repo o/r' "$FX/out" && [ "$(ncause)" = 1 ] && clean
cause "  the check-run line alone" $?

refused_pr cause-nojob-crunread; wr "51:ci:completed:cancelled"
run stop "the check runs cannot be read: a cancelled Actions run is named without saying no check run shows it"
grep -qxF 'causes: a cancelled run on '"$H"': ci (run 51). Re-run it: gh run rerun 51 --repo o/r' "$FX/out" && [ "$(ncause)" = 2 ] && clean
cause "  named, and the check runs' unread line beside it" $?

refused_pr cause-runs-unread; cr "$ok_run"; rm "$FX/runs-$H.json"
run stop "the head's Actions runs cannot be read"
grep -qxF "causes: the Actions runs of $H could not be read, so a run cancelled before its first job was not looked for" "$FX/out" \
  && [ "$(ncause)" = 1 ] && ! grep -q 'none of the three' "$FX/out" && grep -qxF 'STOP: gh pr merge refused' "$FX/out"
cause "  one line says the runs were not read, and no none line" $?

refused_pr cause-admin; cr "$ok_run" "$(crun 41 lint completed cancelled 31)"
printf '{"permissions":{"admin":false}}' >"$FX/repo.json"
printf '[{"type":"update","ruleset_source_type":"Repository","ruleset_id":2}]' >"$FX/rules.json"; printf '{"id":2,"current_user_can_bypass":"never"}' >"$FX/ruleset.json"
run stop "refused under the merge ruleset: the causes are read too, and the person-merges stop is unchanged"
grep -qF 'gh run rerun 31 --repo o/r' "$FX/out" && grep -q 'Do not retry. The person merges' "$FX/out" && clean
cause "  both are printed" $?

setup cause-merged; cr "$ok_run" "$(crun 41 lint completed cancelled 31)"; echo 0 >"$FX/behind"
run merge "a merge that goes through reads no causes"
! grep -q '^causes:' "$FX/out" && ! grep -q 'check-runs' "$FX/calls"; cause "  no cause line, no check-runs read" $?

pending_cancel() { setup "$1"; printf '[{"name":"ci / install","state":"IN_PROGRESS"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"
  cr "$(crun 41 lint completed cancelled 31)"; echo 0 >"$FX/behind"; }
pending_cancel cause-wait
PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_CHECKS_WAIT=0 MERGE_CAUSE_WAIT=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
[ "$rc" = 1 ] && [ ! -f "$FX/merged" ] && grep -qF 'causes: a cancelled run on' "$FX/out" && grep -qF 'still pending after' "$FX/out" && clean \
  && grep -qF 'pr checks 7 -R o/r --required' "$FX/calls"
cause "a required check pending past MERGE_CAUSE_WAIT: the causes are printed, the wait ends as before" $?

pending_cancel cause-wait-once
PATH="$work/bin:$PATH" MERGE_POLL=1 MERGE_CHECKS_WAIT=3 MERGE_CAUSE_WAIT=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
if [ "$rc" = 1 ] && [ "$(grep -c 'causes: a cancelled run on' "$FX/out")" = 1 ]; then s=0; else s=1; fi; cause "  read once in a wait, not at every poll" "$s"

pending_cancel cause-wait-short
PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_CHECKS_WAIT=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
[ "$rc" = 1 ] && ! grep -q '^causes:' "$FX/out"; cause "a wait shorter than the limit (30 minutes unless set) reads no causes" $?

pending_cancel cause-wait-optional; printf '[]' >"$FX/required.json"
PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_CHECKS_WAIT=0 MERGE_CAUSE_WAIT=0 bash "$script" 7 --repo o/r >"$FX/out" 2>&1; rc=$?
[ "$rc" = 1 ] && ! grep -q '^causes:' "$FX/out"; cause "only a check that is not required is pending: no causes read" $?

echo "-- a stop's output without its reason: line is what it was before #1467"
# tests/fixtures/merge-when-green-before/ holds, for each case below, stdout,
# stderr and the exit status of the script before the reason: line existed,
# recorded with that script's own copy (scripts/ of 035007f2):
#   MWG_SCRIPT=<that copy>/scripts/merge-when-green.sh MWG_WRITE_BEFORE=1 tests/merge-when-green-cases.sh
# Each is run here apart from the wrapper, stdout and stderr in two files, so
# their order cannot move; the reason: line is the one stderr line added.
before="$root/tests/fixtures/merge-when-green-before"
same() { # <name>: run the case set up in $FX and compare with its record
  local o="$FX/b.out" e="$FX/b.err" rc
  PATH="$work/bin:$PATH" MERGE_POLL=0 MERGE_ANALYZE_WAIT=0 MERGE_UPDATE_WAIT=0 MERGE_CHECKS_WAIT=0 MERGE_STALL_WAIT=0 MERGE_CLOSE_WAIT=0 \
    bash "$real" 7 --repo o/r >"$o" 2>"$e"; rc=$?
  if [ "${MWG_WRITE_BEFORE:-}" = 1 ]; then
    mkdir -p "$before"; cp "$o" "$before/$1.stdout"; cp "$e" "$before/$1.stderr"; echo "$rc" >"$before/$1.rc"; echo "  wrote $1"; return
  fi
  if cmp -s "$before/$1.stdout" "$o" && cmp -s "$before/$1.stderr" <(grep -v '^reason: ' "$e") \
     && [ "$rc" = "$(cat "$before/$1.rc")" ] && [ "$(grep -c '^reason: ' "$e")" = 1 ] && grep -q '^STOP: ' "$e"; then
    pass=$((pass+1)); echo "  PASS  same  $1: stdout, stderr without the reason: line, and exit $rc as before"
  else
    fail=$((fail+1)); echo "  FAIL  same  $1 (exit $rc, before $(cat "$before/$1.rc" 2>/dev/null))"
    diff "$before/$1.stdout" "$o" | sed 's/^/        out /'; diff "$before/$1.stderr" "$e" | sed 's/^/        err /'
  fi
}
setup same-red; printf '[{"name":"ci / install","state":"FAILURE"},{"name":"third-party / review","state":"SUCCESS"}]' >"$FX/checks.json"; same checks-red
setup same-open; printf '[{"id":1,"in_reply_to_id":null,"path":"a","line":3,"body":"P1 x"}]' >"$FX/comments.json"; same review-unanswered
setup same-closed; printf '{"state":"MERGED","headRefOid":"%s","body":"x"}' "$H" >"$FX/pr.json"; same not-open
setup same-none; printf '[]' >"$FX/checks.json"; same no-checks
setup same-noflag; printf '[{"name":"ci / install","state":"SUCCESS"}]' >"$FX/checks.json"; same no-reviewer
setup same-nobody; printf '{"state":"OPEN","headRefOid":"%s","body":""}' "$H" >"$FX/pr.json"; same description-empty
setup same-stall; printf '%s' "$hung" >"$FX/checks.json"; printf '{"status":"completed"}' >"$FX/run-55.json"; same check-job-hung
# A refused merge prints GitHub's words and the causes: lines before its STOP: line.
setup same-refused; wr; echo 1 >"$FX/merge_rc"; printf 'X Pull request o/r#7 is not mergeable.\n' >"$FX/merge_err"; same refused-by-host
grep -q '^causes: ' "$before/refused-by-host.stderr"; pre "  the refused merge's record holds its causes: lines" $?

echo "-- a stop before the helper's own files are read (#1467)"
# setup-missing: the script alone, with no lib/shell-word.sh beside it.
mkdir -p "$work/alone"; cp "$real" "$work/alone/merge-when-green.sh"
PATH="$work/bin:$PATH" bash "$work/alone/merge-when-green.sh" 7 --repo o/r >"$work/alone/out" 2>&1; rc=$?
if [ "$rc" = 1 ] && [ "$(tail -n1 "$work/alone/out")" = "reason: setup-missing" ] && [ "$(grep -c '^reason: ' "$work/alone/out")" = 1 ] \
   && grep -qF 'STOP: no lib/shell-word.sh beside this script' "$work/alone/out"; then
  pass=$((pass+1)); echo "  PASS  reason no lib/shell-word.sh: one reason: line, setup-missing"
  alone_reached=setup-missing
else fail=$((fail+1)); echo "  FAIL  reason no lib/shell-word.sh (exit $rc)"; sed 's/^/        /' "$work/alone/out"; fi

echo "-- every run above: a stop prints exactly one reason: line with a listed token, nothing else prints one (#1467)"
# Read from every run the cases made through $work/mwg: a run whose stderr has
# a STOP: line exits 1, and its last stderr line is its one reason: line, with
# a token the page lists; a run with no STOP: line (a merge, --round, a usage
# error) prints none. Which listed tokens no case reached is printed, not failed.
listed="$(awk -F'|' '/^\| `[a-z0-9-]+` \|/ {gsub(/[ `]/, "", $2); print $2}' "$root/docs/reference/merge-when-green-reasons.md")"
stops=0; quiet_runs=0; rounds=0; wrong=""; reached=""
for i in $(seq 1 "$(cat "$MWG_RUNS/n")"); do
  e="$MWG_RUNS/$i.err"; rc="$(cat "$MWG_RUNS/$i.rc")"; args="$(cat "$MWG_RUNS/$i.args")"
  nr="$(grep -c '^reason: ' "$e")"
  if grep -q '^STOP: ' "$e"; then
    stops=$((stops+1)); last="$(tail -n1 "$e")"; tok="${last#reason: }"; tok="${tok%% *}"
    if [ "$rc" != 1 ] || [ "$nr" != 1 ] || [ "${last#reason: }" = "$last" ] || ! grep -qxF "$tok" <<<"$listed"; then
      wrong+="run $i ($args): exit $rc, $nr reason line(s), last stderr line: $last"$'\n'
    else reached+="$tok"$'\n'; fi
  else
    quiet_runs=$((quiet_runs+1)); case " $args " in *" --round "*) rounds=$((rounds+1)) ;; esac
    [ "$nr" = 0 ] || wrong+="run $i ($args): exit $rc, no STOP: line but $nr reason line(s)"$'\n'
  fi
done
if [ -z "$wrong" ] && [ "$stops" -gt 0 ] && [ "$rounds" -gt 0 ]; then
  pass=$((pass+1)); echo "  PASS  reason $stops runs that stopped each printed one reason: line, last, with a listed token; $quiet_runs that did not ($rounds with --round) printed none"
else fail=$((fail+1)); echo "  FAIL  reason the reason: lines of the runs above ($stops stops, $quiet_runs others, $rounds --round)"; printf '%s' "$wrong" | sed 's/^/        /'; fi
reached+="${alone_reached:-}"$'\n'
unreached="$(grep -vxF -f <(sort -u <<<"$reached" | sed '/^$/d') <<<"$listed" | tr '\n' ' ')"
echo "  (listed tokens no case reached: ${unreached:-none})"

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
