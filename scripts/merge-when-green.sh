#!/usr/bin/env bash
# Merge a pull request the way CONTRIBUTING.md step 5 says, only once nothing
# is left to read. Run by the person who merges, or by an agent on that
# person's word for this one pull request.
#
#   scripts/merge-when-green.sh <pr> [--repo owner/name] [--no-reviewer]
#                               [--reviewer-logins a,b] [--update]
#                               [--expect-head <sha> [--expect-base <name>]]
#   scripts/merge-when-green.sh <pr> --round [--row <row> "<why>"] [...]
#
# Every run first prints the review round line that `third-party / review`
# writes for this head (scripts/pr-review/attest.py --round, the same files
# read the same way, #485), and from round 3 that a wording fix is answered,
# not pushed. The line never stops anything. With --round it stops there,
# before the checks and the merge: it prints the head and that line (and,
# with --row or from round 3, what is below), with GET calls only, for the
# moment before a fix for a review finding is pushed. --reviewer-logins is the caller's
# `reviewer-logins`, when it is not the reusable workflow's default.
#
# From round 3, or when the round cannot be read, --round also asks for the
# finding's row of "When to stop" in writing, and exits 1 without it: --row
# irreversible (fix and push, whatever the round), issue (open one, answer
# with the link), answer (reply with the reason) or unclassified (stays open
# until another look classifies it), then the reason. It prints the line for
# the description's review section, and for --row irreversible from round 4
# on, one more line: a first-row finding that repeats its kind is fixed by a
# fail-safe design, not one more case (#1315). This is the local script, not the check:
# a `git push` does not run it, and the check never stops on the round
# (#423). What is written before the push is the judgement, as with `verify`.
#
# It stops, and merges nothing, when:
#   - before anything else, and before --update (#1264): a top-level inline
#     comment has no reply, a check whose run started last on the head finished
#     and is not green (a neutral one, and coolbress/plinth's
#     `ci / release-gate`, are left to the checks below), or the pull request
#     has a merge conflict with its base. These are read with GET calls; a read
#     that fails, or `mergeable` UNKNOWN, stops nothing, and the run goes on;
#   - a check is still pending after MERGE_CHECKS_WAIT seconds (2 hours by
#     default), or a pending check's Actions job stays in progress for
#     MERGE_STALL_WAIT seconds (5 minutes by default) after its run completed
#     (#1264): it prints `gh run rerun <run> --job <job>` and re-runs nothing;
#   - on coolbress/plinth, the pull request is titled `chore(release): vX.Y.Z`
#     and the `e2e` run started last on the head, of those on a `release/v*`
#     branch, is not green, or there is none (#855, #862): the merge is what reaches an
#     installation with auto-update on, and it cannot be taken back. A
#     dispatched run does not show in `gh pr checks`, so the checks below do not
#     hold on it. The ruleset's `ci / release-gate` (#863) holds it too; that
#     check ran before the dispatch, so on coolbress/plinth a red one is
#     re-run once the e2e run on the head is green, and the checks wait for it;
#   - a check on the head is not SUCCESS once they have all finished, with one
#     exception (#872): a NEUTRAL `CodeQL` on a pull request whose author is
#     dependabot[bot] and whose head has no `Analyze (...)` job in any Actions
#     run. Code scanning's default setup starts no analysis for an event
#     Dependabot causes, so that check is neutral on every such pull request;
#     the push to the base branch runs the analysis, and after the merge this
#     script waits for it and reports passed, failed (exit 1: a failure on the
#     base branch now), or not started, not finished or not read (not
#     confirmed). A neutral `CodeQL` anywhere else stops, saying what it means;
#   - the head has no `third-party / review` and --no-reviewer was not given:
#     whether to merge without a reviewer is the person's call, not a default.
#     Where it is there, its green is the reviewer's verdict: the check binds
#     each signal to this head and to the head's push in the activity log
#     (scripts/pr-review/attest.py), which this script does not redo. It also
#     passes, by the repository's policy, on its Dependabot and release
#     exceptions, with no review;
#   - any top-level inline comment, on any commit, has no reply: every finding
#     ends as fixed, answered or moved to an issue, and the reply says which.
# When GitHub refuses the merge, or a required check is still pending after
# MERGE_CAUSE_WAIT seconds (30 minutes by default) of the checks wait, it
# reads the head's check runs, its Actions runs and its base, and prints a
# `causes:` line for each known cause (#1407): a cancelled run (one cancelled
# before its first job too, #1469), a job left in progress with its
# conclusion set or its run completed, a head behind its base, each with the
# command or option that clears it; or that none was found, or which read
# failed. It re-runs nothing, and changes no stop and no exit status.
# Then it squash-merges with the description as the body and
# --match-head-commit, so a commit pushed while it waited stops the merge.
# After the merge it prints, for each issue the pull request closes or names
# on a `Part of #N` line, the acceptance criteria still unticked and, for one it
# closed, a missing `## Outcome`, for whoever merged to settle (#490). From an
# issue the merge closed it removes the triage-state labels (#1161): the one
# write after the merge.
#
# With --update (#997), first, a pull request whose head is behind its base
# branch is brought up to date: `PUT /pulls/{n}/update-branch` with the head
# it read as `expected_head_sha` (GitHub refuses with 422 if the head moved),
# then the new head is read and everything above runs on it, the checks
# waited for again. The new head is a commit the reviewer has not seen, so
# `third-party / review` holds it as it holds any push. Just before the merge
# it reads again whether the head is behind; if it is, something merged while
# this waited, and it stops instead of updating twice. Without --update none
# of this runs. Only the session the person names merges, one pull request at
# a time; another session does not bring its own pull request up to date.
# A merged pull request is not undone by anything here; a stop changes nothing.
# Every stop ends with one `reason: <token>[ key=value ...]` line on stderr for
# a program to read (#1467); docs/reference/merge-when-green-reasons.md lists
# the tokens. A merge and --round print none.
#
# With --expect-head <sha> (#1405), the head this run reads must be <sha>,
# the head a person was shown when they said "merge it", or differ from it
# only by merges of the base branch: every commit from <sha> to the head has
# two parents, the first the commit before it, the second on the pull
# request's base branch, and a tree that is what merging the second into the
# first gives with no edit (git merge-tree). "On the base branch" is judged
# against the commit the pull request's own repository names as that branch's
# tip (`gh api repos/<repo>/git/ref/heads/<base>`), the same repository the
# merge is sent to. The commits are fetched into a temporary repository from
# https://github.com/<repo>.git, with gh as the credential helper
# (`refs/pull/<n>/head` and the base branch); MERGE_GIT_URL, which the tests
# set, names another place to fetch the same commits from and cannot change
# what counts as the base: a fetch that does not hold the head and that tip is
# "cannot compare". Anything else stops before any wait or update (after the
# update, when it is the head --update made that differs), with a line naming
# both heads; a comparison that cannot be made (a fetch or a read that fails)
# stops too, as "cannot compare": unknown is not the same. The head read after
# --update is compared the same way (the update's merge has the base as its
# second parent and its tree), and the merge names the head that was compared
# with --match-head-commit. A second --expect-head, and a second --repo, is a
# usage error (exit 2), whatever the two values are: a later one never
# replaces an earlier one, so options a caller appends cannot change which
# head or which repository a run merges.
#
# With --expect-base <name> as well (#1405), the pull request's base branch,
# as this run first reads it, must be <name>, the base the person was shown:
# the same name, compared as text. A pull request retargeted before the run
# starts stops there, before any wait or update, naming both branches.
# Without it the run cannot tell: the base it first reads is the one it holds
# to. A caller that shows a person a pull request passes both, the head and
# the base. It goes with --expect-head only, and a second --expect-base, an
# empty name or one that starts with a dash is a usage error (exit 2).
#
# What --expect-head trusts: the environment of whoever starts this script
# (shell variables, git configuration, the login, PATH). What it does not: the
# pull request's content and state (its commits, its base branch). A finding
# that needs the starter's own environment to be hostile is recorded, not
# closed. Still, the comparison's git calls inherit nothing that decides what
# a merge is, so an honest leftover cannot: no GIT_DIR or other repository
# variable, no system or global configuration (the fetch alone keeps them,
# for a proxy or a certificate; it only delivers commits), no replace
# objects, no attributes from any file or tree, the default text merge.
# Just before the merge the base is read again: a pull request retargeted to
# another branch, or a base that no longer holds a commit the accepted merges
# brought in (rewound), stops; a base that only moved forward does not.
# Known limit: GitHub's merge takes a head condition and no "into this base
# at this tip" condition, so a retarget or rewind between that last read and
# GitHub's merge is not stopped. After the merge the base's name is read once
# more: another branch is printed as a WARNING, and so is a read that fails; a
# rewind in that window is not seen. A merge cannot be undone here.
set -uo pipefail

usage="usage: scripts/merge-when-green.sh <pr> [--repo owner/name] [--no-reviewer] [--reviewer-logins a,b] [--update] [--expect-head <sha> [--expect-base <name>]] [--round [--row <irreversible|issue|answer|unclassified> \"<why>\"]]"
# Every stop prints, after its STOP lines and on stderr too, one line a program
# reads (#1467): `reason: <token>[ key=value ...]`. The tokens, when each is
# printed, its keys and what a caller may do: docs/reference/merge-when-green-reasons.md.
# A token is never renamed or reused; a new kind of stop gets a new one. The
# first argument is the token with its keys; the sentences follow, unchanged.
stop() { local reason="$1"; shift; printf 'STOP: %s\n' "$@" >&2; printf 'reason: %s\n' "$reason" >&2; exit 1; }
# kv <key> <value>: " key=value" for the reason line, or nothing when the value
# is not one plain shell word (the page says which keys can be left out).
kv() { [[ "$2" =~ ^[A-Za-z0-9._/@+-]+$ ]] && printf ' %s=%s' "$1" "$2"; return 0; }
# sq: a value as one shell word, for the retry command printed below.
# shellcheck source=scripts/lib/shell-word.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/shell-word.sh" || stop setup-missing "no lib/shell-word.sh beside this script"

pr=""; repo=""; reviewer=required; only_round=0; row=""; why=""; update=0; expect=""; expect_base=""
# The default of `reviewer-logins` in .github/workflows/pr-review.yml.
logins="chatgpt-codex-connector[bot]"
while [ $# -gt 0 ]; do
  case "$1" in
    --repo)
      [ -z "$repo" ] || { echo "--repo given twice: a run merges in one repository" >&2; echo "$usage" >&2; exit 2; }
      repo="${2:?$usage}"; shift 2 ;;
    --no-reviewer) reviewer=none; shift ;;
    --reviewer-logins) logins="${2:?$usage}"; shift 2 ;;
    --round) only_round=1; shift ;;
    --update) update=1; shift ;;
    --expect-head)
      # One head per run, whatever the two values are: a later one must never
      # replace the head a person saw (a caller's extra options come last).
      [ -z "$expect" ] || { echo "--expect-head given twice: a run is bound to one head" >&2; echo "$usage" >&2; exit 2; }
      expect="${2:-}"; [[ "$expect" =~ ^[0-9a-f]{40}$ ]] || { echo "--expect-head takes a full 40-hex sha" >&2; echo "$usage" >&2; exit 2; }; shift 2 ;;
    --expect-base)
      # One base per run too, for the same reason.
      [ -z "$expect_base" ] || { echo "--expect-base given twice: a run is bound to one base" >&2; echo "$usage" >&2; exit 2; }
      expect_base="${2:-}"
      # No branch name starts with a dash: the name was left out before another option.
      case "$expect_base" in ""|-*) false ;; esac || { echo "--expect-base takes a branch name" >&2; echo "$usage" >&2; exit 2; }; shift 2 ;;
    --row)
      [ $# -ge 3 ] || { echo "$usage" >&2; exit 2; }
      case "$2" in irreversible|issue|answer|unclassified) ;; *) echo "$usage" >&2; exit 2 ;; esac
      row="$2"; why="$3"; shift 3 ;;
    -h|--help) echo "$usage"; exit 0 ;;
    *) [ -z "$pr" ] && [[ "$1" =~ ^[0-9]+$ ]] || { echo "$usage" >&2; exit 2; }; pr="$1"; shift ;;
  esac
done
[ -n "$pr" ] || { echo "$usage" >&2; exit 2; }
[ -z "$row" ] || [ "$only_round" = 1 ] || { echo "--row goes with --round" >&2; echo "$usage" >&2; exit 2; }
[ "$update" = 0 ] || [ "$only_round" = 0 ] || { echo "--round only reads; --update pushes" >&2; echo "$usage" >&2; exit 2; }
[ -z "$expect" ] || [ "$only_round" = 0 ] || { echo "--expect-head goes with a merge, not --round" >&2; echo "$usage" >&2; exit 2; }
[ -z "$expect_base" ] || [ -n "$expect" ] || { echo "--expect-base goes with --expect-head" >&2; echo "$usage" >&2; exit 2; }
[ -n "$repo" ] || repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" || stop not-readable "cannot tell the repository; pass --repo owner/name"

poll="${MERGE_POLL:-20}"

# Code scanning's analyses at a commit, read from its Actions runs (the token
# that runs this can read those; the check-runs API needs Checks access it may
# lack): one line per `Analyze (...)` job of any run there, and one for a
# default-setup run that lists no such job yet, each
# "<status>\t<conclusion>\t<name>\t<url>". Returns 1 when a read fails.
analyses() {
  local sha="$1" runs id path st co url name jobs
  runs="$(gh api --paginate -X GET "repos/$repo/actions/runs" -f "head_sha=$sha" -F per_page=100 \
    --jq ".workflow_runs[] | select(.head_sha == \"$sha\") | [.id, .path, .status, (.conclusion // \"-\"), .html_url, .name] | @tsv")" || return 1
  while IFS=$'\t' read -r id path st co url name; do
    [ -n "$id" ] || continue
    jobs="$(gh api --paginate "repos/$repo/actions/runs/$id/jobs" \
      --jq '.jobs[] | select(.name | startswith("Analyze (")) | [.status, (.conclusion // "-"), .name, .html_url] | @tsv')" || return 1
    if [ -n "$jobs" ]; then printf '%s\n' "$jobs"
    elif [ "$path" = dynamic/github-code-scanning/codeql ]; then printf '%s\t%s\t%s\t%s\n' "$st" "$co" "$name (no Analyze job listed yet)" "$url"; fi
  done <<<"$runs"
}

state="$(gh pr view "$pr" -R "$repo" --json state --jq .state)" || stop not-readable "cannot read pull request $pr in $repo"
[ "$state" = OPEN ] || stop "not-open$(kv state "$state")" "pull request $pr is $state"
# The head this run reads and merges. Everything below is about this commit.
head="$(gh pr view "$pr" -R "$repo" --json headRefOid --jq .headRefOid)" || stop not-readable "cannot read the head of $pr"
echo "pull request $repo#$pr, head $head"
plinth=no; [ "$(tr '[:upper:]' '[:lower:]' <<<"$repo")" = coolbress/plinth ] && plinth=yes

# -- --expect-head (#1405) -------------------------------------------------------
# Before anything waits or updates: the head read above against the head the
# caller says a person saw. See the header for what counts as the same.
# The comparison's git: nothing inherited decides what a merge is (see the
# header). The fetch keeps the configuration, without the repository variables.
eh_loc=(-u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_NAMESPACE -u GIT_COMMON_DIR -u GIT_ATTR_SOURCE -u GIT_GRAFT_FILE -u GIT_SHALLOW_FILE)
cgit() {
  env "${eh_loc[@]}" -u GIT_CONFIG -u GIT_CONFIG_COUNT -u GIT_CONFIG_PARAMETERS GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null \
    GIT_CONFIG_GLOBAL=/dev/null GIT_NO_REPLACE_OBJECTS=1 GIT_ATTR_NOSYSTEM=1 GIT_ATTR_SOURCE=4b825dc642cb6eb9a060e54bf8d69288fbee4904 \
    git -c core.attributesFile=/dev/null -c merge.default=text "$@"
}
eh_base=""; eh_in=""   # the base branch compared against, and the base commits the accepted merges brought in
expect_head() {
  local base="$eh_base" tip d x p1 p2 more t want rc i=0
  eh_in=""
  cannot() { [ -z "${d:-}" ] || rm -rf "$d"; stop "expect-head-unknown$(kv head "$head")" "expect-head: cannot compare the head $head with $expect: $1; unknown is not the same, so nothing merges"; }
  differs() { rm -rf "$d"; stop "expect-head-differs$(kv head "$head")" "expect-head: the head is $head, not $expect, and not $expect with merges of $base alone: $1" \
    "A head the person did not see does not merge on their word: show them what changed (git diff $expect $head)."; }
  # The base is what the pull request's repository says it is, not what the
  # fetch below brings: the fetch only delivers commits, named by their hashes.
  tip="$(gh api "repos/$repo/git/ref/heads/$base" --jq .object.sha 2>/dev/null)" && [[ "$tip" =~ ^[0-9a-f]{40}$ ]] \
    || cannot "the tip of $base in $repo could not be read"
  d="$(mktemp -d)" || cannot "no temporary directory"
  cgit init -q --bare --template= "$d/g" 2>/dev/null || cannot "no temporary repository"
  env "${eh_loc[@]}" GIT_NO_REPLACE_OBJECTS=1 git --git-dir "$d/g" -c credential.helper= -c 'credential.helper=!gh auth git-credential' fetch -q --no-tags \
    "${MERGE_GIT_URL:-https://github.com/$repo.git}" "+refs/heads/$base:refs/base" "+refs/pull/$pr/head:refs/head" 2>/dev/null \
    || cannot "refs/pull/$pr/head and $base could not be fetched"
  cgit -C "$d/g" cat-file -e "$head^{commit}" 2>/dev/null || cannot "the head $head is not among the fetched commits (it moved meanwhile)"
  cgit -C "$d/g" cat-file -e "$tip^{commit}" 2>/dev/null \
    || cannot "$tip, the tip of $base that $repo names, is not among the fetched commits (the fetch is behind it, or did not come from $repo)"
  cgit -C "$d/g" cat-file -e "$expect^{commit}" 2>/dev/null || differs "$expect is not among the pull request's commits any more"
  x="$head"
  while [ "$x" != "$expect" ]; do
    i=$((i + 1)); [ "$i" -le 200 ] || cannot "more than 200 commits from $expect"
    t="$(cgit -C "$d/g" rev-parse "$x^@" 2>/dev/null)" || cannot "the parents of $x could not be read"
    p1=""; p2=""; more=""; read -r p1 p2 more <<<"$(tr '\n' ' ' <<<"$t")"
    [ -n "$p2" ] && [ -z "$more" ] || differs "$x is not a merge of two parents"
    cgit -C "$d/g" merge-base --is-ancestor "$p2" "$tip" 2>/dev/null; rc=$?
    [ "$rc" = 0 ] || { [ "$rc" = 1 ] && differs "$x merges $p2, which is not on $base"; cannot "whether $p2 is on $base could not be read"; }
    want="$(cgit -C "$d/g" merge-tree --write-tree "$p1" "$p2" 2>/dev/null)"; rc=$?
    [ "$rc" = 0 ] || { [ "$rc" = 1 ] && differs "merging $p2 into $p1 conflicts, so $x resolved it by hand"; cannot "git merge-tree could not merge $p2 into $p1 (git 2.38 or later is needed)"; }
    t="$(cgit -C "$d/g" rev-parse "$x^{tree}" 2>/dev/null)" || cannot "the tree of $x could not be read"
    [ "$t" = "${want%%$'\n'*}" ] || differs "$x carries an edit of its own beside the merge of $p2"
    eh_in="$eh_in $p2"; x="$p1"
  done
  rm -rf "$d"
  echo "expect-head: $head is $expect with merges of $base alone ($i)"
}
if [ -n "$expect" ]; then
  eh_base="$(gh pr view "$pr" -R "$repo" --json baseRefName --jq .baseRefName)" && [ -n "$eh_base" ] \
    || stop "expect-head-unknown$(kv head "$head")" "expect-head: cannot compare the head $head with $expect: its base branch could not be read; unknown is not the same, so nothing merges"
  # --expect-base: that first read against the base the person was shown. The
  # reads before and after the merge compare with it, so they hold to that base too.
  [ -z "$expect_base" ] || [ "$eh_base" = "$expect_base" ] \
    || stop "expect-base-differs$(kv base "$eh_base")" "expect-base: the pull request's base branch is $eh_base, not $expect_base, the one the person was shown: it was retargeted. Nothing merges."
  [ -z "$expect_base" ] || echo "expect-base: $eh_base is the expected base"
  if [ "$head" = "$expect" ]; then echo "expect-head: $head is the expected head"; else expect_head; fi
fi

# A check is pending in any of these states. One line per check name: the run
# started last speaks for the name (not the one finished last: overlapping runs
# can finish out of order), and an unfinished one, if any, holds it (#363).
pending_def='def pending: .state | IN("PENDING", "QUEUED", "IN_PROGRESS", "WAITING", "REQUESTED", "EXPECTED");'
#
# A skipped calling job is answered by a later run of its own jobs (#1500):
# an `edited` event on a closed pull request skips the job `ci` (or `label`)
# that calls a reusable workflow, which leaves one check named `ci`, skipped,
# on the head; reopening the pull request runs every `ci / <job>` again on
# that head but reports no check named `ci`. So a skipped check N whose time
# is known reads RERUN when a check named "N / <job>" on the head started
# after it, or is still pending, in the same workflow (another workflow may
# have a calling job of the same name); the `ci / <job>` checks themselves are
# judged as every other. With no such check, no time to compare or no workflow
# name, it stays SKIPPED.
latest_jq="$pending_def"'
  def at: (.startedAt // .completedAt // "") | if startswith("0001-") then "" else . end;
  [group_by(.name)[]
   | if any(.[]; pending) then (map(select(pending)) | .[0]) else max_by(.startedAt // .completedAt // "") end] as $l
  | $l[]
  | if .state == "SKIPPED" and (at as $s | .name as $n | (.workflow // "") as $w | $s != "" and $w != ""
        and any($l[]; (.name | startswith($n + " / ")) and .workflow == $w and (pending or ((.startedAt // "") > $s))))
    then "RERUN\t\(.name)\t\(at)" else "\(.state)\t\(.name)" end'
# Top-level inline comments with no reply, one line each, from the pull
# request's comments as "<id>\t<in reply to>\t<path:line>\t<first line>".
comments_jq='.[]|"\(.id)\t\(.in_reply_to_id // "")\t\(.path):\(.line // .original_line)\t\(.body|split("\n")[0])"'
# not_green <prefix> <rows>: stop on checks that are not green. A skipped
# check is not a pass (#707), so it stops too, but its own way (#1496): a
# re-run is skipped again, since the job's `if:` is false on a pull request,
# so the line says where the job goes instead. A failed one keeps its line.
not_green() {
  local prefix="$1" rows="$2" skipped others note
  skipped="$(awk -F'\t' '$1 == "SKIPPED" {print $2}' <<<"$rows" | paste -sd, - | sed 's/,/, /g')"
  others="$(awk -F'\t' '$1 != "SKIPPED"' <<<"$rows")"
  note="skipped, not run: $skipped. A re-run is skipped again: the job's \`if:\` is false on a pull request. Move the job to a workflow that runs only on a push to the default branch (or on a tag), so a pull request has no check for it, then run this again."
  [ -n "$skipped" ] || stop checks-red "$prefix" "$rows" \
    "Fix what failed, or re-run a check that failed on something the change does not touch, then run this again."
  [ -n "$others" ] || stop checks-skipped "$prefix" "$rows" "$note"
  # Beside a failure a skip may come from a job it `needs:` that failed, which
  # fixing that one ends: the note is said as a condition here (#1496 review).
  stop checks-red "$prefix" "$rows" \
    "Fix what failed, or re-run a check that failed on something the change does not touch, then run this again." \
    "skipped, not run: $skipped. A job skipped because a job it needs failed runs once that one is fixed; one whose own \`if:\` is false on a pull request is skipped again on a re-run: move it to a workflow that runs only on a push to the default branch (or on a tag)."
}

unanswered() { awk -F'\t' '$2!=""{answered[$2]=1; next} {top[NR]=$0; id[NR]=$1} END{for (i in top) if (!(id[i] in answered)) print top[i]}'; }

# -- what is already visible (#1264) -------------------------------------------
# Before --update and before the checks wait, with GET calls only: an inline
# comment with no reply, a check finished and not green on this head, or a
# conflict with the base. Each stops the run later anyway; read first, it stops
# before --update makes a merge commit on the branch and a full CI run is
# waited for. A failing check stops here even where an update could turn it
# green. A neutral check is left to the checks below (#872), and so is
# `ci / release-gate` on coolbress/plinth, which is re-run there (#863). A read
# that fails, and `mergeable` UNKNOWN, say nothing: the run goes on as before.
# --round reads only, and none of this runs for it.
if [ "$only_round" = 0 ]; then
  if seen="$(gh api --paginate "repos/$repo/pulls/$pr/comments" --jq "$comments_jq" 2>/dev/null)"; then
    open="$(unanswered <<<"$seen")"
    [ -z "$open" ] || stop review-unanswered "before updating or waiting: inline comments with no reply (fix, answer or move each, and reply):" "$open"
  fi
  if seen="$(gh pr checks "$pr" -R "$repo" --json name,state,startedAt,completedAt,workflow --jq "$latest_jq" 2>/dev/null)"; then
    gate=""; [ "$plinth" = no ] || gate="ci / release-gate"
    red="$(awk -F'\t' -v gate="$gate" '$1 != "" && $1 !~ /^(SUCCESS|RERUN|NEUTRAL|PENDING|QUEUED|IN_PROGRESS|WAITING|REQUESTED|EXPECTED)$/ && $2 != gate' <<<"$seen")"
    [ -z "$red" ] || not_green "before updating or waiting: checks not green on $head:" "$red"
  fi
  if seen="$(gh pr view "$pr" -R "$repo" --json mergeable --jq .mergeable 2>/dev/null)" && [ "$seen" = CONFLICTING ]; then
    stop conflict "before updating or waiting: $head has a merge conflict with its base branch. Resolve it in a new commit on the branch, then run this again."
  fi
fi

# -- --update (#997) -----------------------------------------------------------
# How many commits of the base branch <sha> lacks; stops when it cannot tell.
behind_by() {
  local n
  n="$(gh api "repos/$repo/compare/$base_ref...$1" --jq .behind_by)" && [[ "$n" =~ ^[0-9]+$ ]] \
    || stop not-readable "cannot read whether $1 is behind $base_ref"
  echo "$n"
}
if [ "$update" = 1 ]; then
  base_ref="$(gh pr view "$pr" -R "$repo" --json baseRefName --jq .baseRefName)" && [ -n "$base_ref" ] \
    || stop not-readable "cannot read the base branch of $pr"
  behind="$(behind_by "$head")" || exit 1
  if [ "$behind" = 0 ]; then
    echo "update: $head is not behind $base_ref; nothing to update"
  else
    echo "update: $head is $behind commit(s) behind $base_ref; updating the branch, expecting that head"
    out="$(gh api -X PUT "repos/$repo/pulls/$pr/update-branch" -f "expected_head_sha=$head" 2>&1)" \
      || stop refused-by-host "GitHub refused to update the branch: $out" \
              "If the expected head did not match, a commit was pushed after this run read $head: read it, then run this again."
    # The update is asynchronous: wait for the head to move (MERGE_UPDATE_WAIT
    # seconds, 5 minutes by default), then for checks to show on the new one.
    old="$head"; t0=$SECONDS; wait="${MERGE_UPDATE_WAIT:-300}"
    while :; do
      head="$(gh pr view "$pr" -R "$repo" --json headRefOid --jq .headRefOid)" || stop not-readable "cannot read the head of $pr after the update"
      [ "$head" = "$old" ] || break
      [ $((SECONDS - t0)) -lt "$wait" ] \
        || stop update-not-seen "GitHub accepted the update, but the head is still $old after $wait second(s); run this again once it has moved"
      sleep "$poll"
    done
    # Only the commit the update made: its first parent is the head this run
    # read. Any other head (a push meanwhile) was never read here, and without
    # --update --match-head-commit would have refused it.
    parent="$(gh api "repos/$repo/commits/$head" --jq '.parents[0].sha')" || stop not-readable "cannot read the parent of $head"
    [ "$parent" = "$old" ] || stop "head-moved$(kv head "$head")" "the head is now $head, whose first parent is ${parent:-none}, not $old: a commit was pushed besides the update. Read it, then run this again."
    echo "update: head is now $head"
    # The head read after the update is compared with the expected head too: its
    # first parent being the head read before is not enough, since a commit
    # pushed in its place has that parent as well (#1405, review).
    [ -z "$expect" ] || expect_head
    t0=$SECONDS   # the checks get their own wait, not what the head left of it
    while [ -z "$(gh pr checks "$pr" -R "$repo" --json name --jq '.[].name' 2>/dev/null)" ] && [ $((SECONDS - t0)) -lt "$wait" ]; do
      sleep "$poll"
    done
  fi
fi

# -- the review round ----------------------------------------------------------
# The files pr-review.yml's step fetches, fetched the same way (a failed call
# leaves `null`), judged by the same attest.py. Read-only, and never a stop.
# Sets `spent` for --round: yes from round 3, unread when it cannot tell
# (attest.py failed, or a fetch failed and the count is a lower bound).
# Sets `round_n` to the round's number, or its lower bound; 0 when unread.
spent=unread; round_n=0
round_re='^review round (at least )?([0-9]+) '
round() {
  local d branch line
  d="$(mktemp -d)" || { echo "review round: not read (no temporary directory)"; return; }
  get() { gh api "repos/$repo/$1" --paginate > "$d/$2" 2>/dev/null || echo 'null' > "$d/$2"; }
  get "pulls/$pr/reviews"   reviews.json
  get "pulls/$pr/comments"  rcomments.json
  get "issues/$pr/comments" icomments.json
  if branch="$(gh pr view "$pr" -R "$repo" --json headRefName --jq .headRefName 2>/dev/null)" && [ -n "$branch" ]; then
    gh api --method GET "repos/$repo/activity" -f ref="refs/heads/$branch" -f direction=desc -F per_page=100 \
      > "$d/activity.json" 2>/dev/null || echo 'null' > "$d/activity.json"
  else
    echo 'null' > "$d/activity.json"
  fi
  if line="$(GITHUB_STEP_SUMMARY='' python3 "$(dirname "${BASH_SOURCE[0]}")/pr-review/attest.py" --round "$head" "$logins" \
      "$d/reviews.json" "$d/rcomments.json" "$d/icomments.json" "$d/activity.json")" && [ -n "$line" ]; then
    echo "$line"
    [[ "$line" =~ $round_re ]] && round_n="${BASH_REMATCH[2]}"
    case "$line" in
      *"review budget is spent"*)
        spent=yes
        echo "A wording fix is answered on its thread, not pushed: a push starts another round." ;;
      "review round at least "*) ;;   # a lower bound may already be past it
      *) spent=no ;;
    esac
  else
    echo "review round: not read (attest.py failed)"
  fi
  rm -rf "$d"
}
round
if [ "$only_round" = 1 ]; then
  if [ -n "$row" ]; then
    [ -n "${why//[[:space:]]/}" ] || { echo "--row $row needs the reason, in words" >&2; exit 1; }
    printf 'For the description'"'"'s review section: row %s: %s\n' "$row" "$why"
    case "$row" in
      irreversible) echo "Fix it and push, whatever the round."
        [ "$round_n" -lt 4 ] || echo "If it repeats the kind of an earlier first-row finding here, change the design to a fail-safe default, not one more case: https://github.com/coolbress/plinth/blob/main/docs/how-to/configure-the-third-party-reviewer.md#a-first-row-finding-that-repeats-its-kind" ;;
      issue) echo "Open an issue, answer the thread with its link, and do not push a fix for it." ;;
      answer) echo "Answer the thread with the reason, and do not push a fix for it." ;;
      unclassified) echo "It stays open: no merge past it until another look classifies it." ;;
    esac
  elif [ "$spent" != no ]; then
    [ "$spent" = yes ] || echo "The round could not be read, so it may be past the budget."
    echo "Before pushing a fix, write the finding's row and why (When to stop):" >&2
    # The same target as this run, so the retry reads the same round.
    again="scripts/merge-when-green.sh $pr --repo $(sq "$repo")"
    [ "$logins" = "chatgpt-codex-connector[bot]" ] || again+=" --reviewer-logins $(sq "$logins")"
    echo "  $again --round --row <irreversible|issue|answer|unclassified> \"<why>\"" >&2
    echo "  irreversible: irreversible, or reaches other people; judge by what the diff does, not the reviewer's label" >&2
    exit 1
  fi
  exit 0
fi

# -- a release's e2e (#855) ----------------------------------------------------
# By this repository's name, not by whether it has an e2e.yml: another repository
# may use the title with no such workflow, and a 404 read as "nothing to wait
# for" would turn this off the day the file were renamed here. Any read that
# fails stops. The select repeats the head, as make-release.sh's does. Before the
# checks, so a missing run is said without waiting for them. Only a run on a
# release/v* branch counts, whichever way it ended: on any other ref scripts/e2e.sh
# keeps the template's pin, so a green run there never called this commit's
# workflows from another repository (#862). A run's head_branch is also the name
# of a tag it ran on; nothing here tells a tag named release/v* from a branch.
# Newest first. The run started last speaks, as it does for a check name
# below: a green run does not excuse a later red one, or one still going.
e2e_runs_on_head() {
  gh api -X GET "repos/$repo/actions/workflows/e2e.yml/runs" -f "head_sha=$head" -F per_page=100 \
    --jq ".workflow_runs | map(select(.head_sha == \"$head\" and ((.head_branch // \"\") | startswith(\"release/v\")))) | sort_by(.run_started_at // .created_at) | reverse | .[] | \"\(.conclusion // .status) \(.html_url)\"" 2>&1
}
if [ "$plinth" = yes ]; then
  title="$(gh pr view "$pr" -R "$repo" --json title --jq .title)" || stop not-readable "cannot read the title of $pr"
  if [[ "$title" =~ ^chore\(release\):\ v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    runs="$(e2e_runs_on_head)" || stop not-readable "cannot read the e2e runs on $head: $runs"
    newest="${runs%%$'\n'*}"
    case "$newest" in
      "success "*) ;;
      *)
        branch="$(gh pr view "$pr" -R "$repo" --json headRefName --jq .headRefName)" || stop not-readable "cannot read the branch of $pr"
        stop release-e2e-not-green "the e2e run started last on $head on a release/v* branch is not green; a release merges only after a green one, because the merge reaches every installation with auto-update on:" \
             "${runs:-(no run on a release/v* branch at that commit)}" \
             "run it, unless the newest run above is still going, then wait for it: gh workflow run e2e.yml --ref $branch --repo $repo   (on HTTP 403, through scripts/with-admin-token.sh: docs/how-to/cut-a-release.md, step 5)" \
             "then, once it is green, run this again" ;;
    esac
    echo "e2e: green on this head, on a release/v* branch: ${newest#success }"
  fi
fi

# -- ci / release-gate (#863) ------------------------------------------------
# On coolbress/plinth the ruleset requires `ci / release-gate`, which fails a
# release (a release/v* branch, a chore(release): title, a changed manifest
# version: wider than the title above) until its head has a green e2e run. It
# ran when the head was pushed, before a dispatched e2e run existed, and a
# dispatched run starts no check of the pull request, so nothing re-runs it
# but this: when it is red and the e2e run started last on the head, from a
# release/v* branch, is green, once, by its job; then the checks below wait
# for the new attempt. Red with no green e2e run: the checks below stop on it,
# and its log says what to run. The name's run started last speaks, as below.
if [ "$plinth" = yes ]; then
  gate_jq='def pending: .state | IN("PENDING", "QUEUED", "IN_PROGRESS", "WAITING", "REQUESTED", "EXPECTED");
    [.[] | select(.name == "ci / release-gate")]
    | if length == 0 then empty elif any(.[]; pending) then (map(select(pending)) | .[0]) else max_by(.startedAt // .completedAt // "") end
    | "\(.state)\t\(.link // "")"'
  gate="$(gh pr checks "$pr" -R "$repo" --json name,state,link,startedAt,completedAt --jq "$gate_jq")" \
    || stop not-readable "cannot read the checks, so whether ci / release-gate needs a re-run is unknown"
  case "${gate%%$'\t'*}" in
    FAILURE|CANCELLED|TIMED_OUT)
      runs="$(e2e_runs_on_head)" || stop not-readable "cannot read the e2e runs on $head, so whether ci / release-gate can pass now is unknown: $runs"
      case "${runs%%$'\n'*}" in
        "success "*)
          link="${gate#*$'\t'}"
          [[ "$link" =~ /job/([0-9]+) ]] || stop release-gate-rerun-failed "ci / release-gate is red and its job cannot be read from its link '$link'; re-run it from the pull request's Checks tab, then run this again"
          out="$(gh api -X POST "repos/$repo/actions/jobs/${BASH_REMATCH[1]}/rerun" 2>&1)" \
            || stop release-gate-rerun-failed "cannot re-run ci / release-gate (job ${BASH_REMATCH[1]}): $out" \
                    "re-run it from the pull request's Checks tab with a login that can write to the repository's Actions, then run this again"
          echo "re-ran ci / release-gate (job ${BASH_REMATCH[1]}), red from before the e2e run: $link"
          # Until the new attempt shows, the old red one is the newest.
          for _ in 1 2 3 4 5 6 7 8 9 10; do
            gate="$(gh pr checks "$pr" -R "$repo" --json name,state,link,startedAt,completedAt --jq "$gate_jq")" || gate=""
            case "${gate%%$'\t'*}" in FAILURE|CANCELLED|TIMED_OUT) sleep "$poll" ;; *) break ;; esac
          done ;;
      esac ;;
  esac
fi

# -- the known causes (#1407) --------------------------------------------------
# Why a merge is refused, or a check waits long, while everything looks green:
# read from the head's check runs and its base, one line per cause found, each
# with what clears it. Three are known (#799 F53): a cancelled run (a
# description edited right after a push starts its checks again, and the run
# it overlaps stays cancelled while `gh pr checks` reads pass), a job GitHub
# left in progress with its conclusion set or its run completed, and a head
# behind its base. GET calls only: it re-runs and updates nothing, never stops
# the run and never changes the exit status. A read that fails says, in one
# line, which cause was not looked for. Every check run on the head is read
# (filter=all), not only the newest of each name: the run a description edit
# cancelled can sit beside a newer one of the same name that passed. The
# head's Actions runs are read as well, for a run cancelled before any job.
causes() {
  local runs rs found=0 unread=0 shown=" that no check run shows" base n id name st co url run job seen_job="" cancelled="" line
  if runs="$(gh api --paginate "repos/$repo/commits/$head/check-runs?filter=all&per_page=100" \
      --jq '.check_runs[] | [.id, .name, .status, (.conclusion // "-"), (.details_url // "")] | @tsv' 2>/dev/null)"; then
    # A cancelled run: one line per Actions run, its cancelled jobs named.
    while IFS=$'\t' read -r id name st co url; do
      [ "$st" = completed ] && [ "$co" = cancelled ] || continue
      if [[ "$url" =~ /actions/runs/([0-9]+) ]]; then run="${BASH_REMATCH[1]}"; else run="-"; fi
      cancelled+="$run"$'\t'"$name"$'\n'
    done <<<"$runs"
    while IFS=$'\t' read -r run line; do
      [ -n "$run" ] || continue
      found=1
      if [ "$run" = - ]; then echo "causes: a cancelled check on $head that no Actions run holds: $line. Re-run it where it ran."
      else echo "causes: a cancelled run on $head: $line (run $run). Re-run it: gh run rerun $run --repo $(sq "$repo")"; fi
    done < <(awk -F'\t' 'NF { if ($1 in names) names[$1] = names[$1] ", " $2; else { order[++k] = $1; names[$1] = $2 } }
                         END { for (i = 1; i <= k; i++) print order[i] "\t" names[order[i]] }' <<<"$cancelled")
    # A job left in progress: its conclusion already set, or its run completed.
    while IFS=$'\t' read -r id name st co url; do
      [ -n "$id" ] && [ "$st" != completed ] || continue
      [[ "$url" =~ /actions/runs/([0-9]+)/job/([0-9]+) ]] || continue
      run="${BASH_REMATCH[1]}"; job="${BASH_REMATCH[2]}"
      case " $seen_job " in *" $job "*) continue ;; esac; seen_job+=" $job"
      if [ "$co" != - ]; then line="its conclusion is already $co"
      elif ! rs="$(gh api "repos/$repo/actions/runs/$run" --jq .status 2>/dev/null)"; then
        unread=1; echo "causes: whether run $run has completed could not be read, so $name (job $job) was not judged left in progress"; continue
      elif [ "$rs" = completed ]; then line="its run $run has completed"
      else continue; fi
      found=1
      echo "causes: $name (job $job) is left in progress though $line. Re-run the job: gh run rerun $run --job $job --repo $(sq "$repo")"
    done <<<"$runs"
  else
    unread=1; shown=""; echo "causes: the check runs of $head could not be read, so a cancelled run or a job left in progress was not looked for"
  fi
  # A run cancelled before its first job has no check run (#1469, #799 F58):
  # read the head's Actions runs too. Every cancelled one is named, even when a
  # newer run of the same workflow on the head passed: the cancelled one still
  # refuses the merge. A run the check runs already named is not named again.
  if rs="$(gh api --paginate -X GET "repos/$repo/actions/runs" -f "head_sha=$head" -F per_page=100 \
      --jq ".workflow_runs[] | select(.head_sha == \"$head\" and .status == \"completed\" and .conclusion == \"cancelled\") | [.id, .name] | @tsv" 2>/dev/null)"; then
    while IFS=$'\t' read -r run name; do
      [ -n "$run" ] || continue
      case "$cancelled" in "$run"$'\t'*|*$'\n'"$run"$'\t'*) continue ;; esac
      found=1
      echo "causes: a cancelled run on $head$shown: $name (run $run). Re-run it: gh run rerun $run --repo $(sq "$repo")"
    done <<<"$rs"
  else
    unread=1; echo "causes: the Actions runs of $head could not be read, so a run cancelled before its first job was not looked for"
  fi
  # A head behind its base.
  base="${eh_base:-${base_ref:-}}"
  [ -n "$base" ] || base="$(gh pr view "$pr" -R "$repo" --json baseRefName --jq .baseRefName 2>/dev/null)" || base=""
  if [ -n "$base" ] && n="$(gh api "repos/$repo/compare/$base...$head" --jq .behind_by 2>/dev/null)" && [[ "$n" =~ ^[0-9]+$ ]]; then
    [ "$n" = 0 ] || { found=1; echo "causes: $head is $n commit(s) behind $base, which refuses it where the base requires branches to be up to date. Run this again with --update to bring it up to date."; }
  else
    unread=1; echo "causes: whether $head is behind ${base:-its base branch} could not be read"
  fi
  [ "$found" = 1 ] || [ "$unread" = 1 ] \
    || echo "causes: none of the three known ones found (a cancelled run, a job left in progress, a head behind its base)"
  return 0
}

# -- checks ----------------------------------------------------------------
# Wait while any check is pending, up to MERGE_CHECKS_WAIT seconds (2 hours by
# default); what is still pending then is not green, below. GitHub can leave a
# job in progress after its run has completed, and that job never ends (#1264):
# a pending check whose Actions run reads `completed` for MERGE_STALL_WAIT
# seconds (5 minutes by default) stops the wait with the job and the command
# that re-runs it. Nothing is re-run here: that needs a login that can write to
# the repository's Actions, and a person should see a hang that is real. A read
# that fails ends the wait, and the read below decides.
checks_wait="${MERGE_CHECKS_WAIT:-7200}"; stall_wait="${MERGE_STALL_WAIT:-300}"; cause_wait="${MERGE_CAUSE_WAIT:-1800}"
t0=$SECONDS; stalled=""   # "<job>\t<first seen completed>" lines, kept between polls
read_causes=0
while :; do
  waiting="$(gh pr checks "$pr" -R "$repo" --json name,state,link \
    --jq "$pending_def"' .[] | select(pending) | "\(.name)\t\(.link // "")"' 2>/dev/null)" || break
  [ -n "$waiting" ] || break
  still=""
  while IFS=$'\t' read -r name link; do
    [[ "$link" =~ /actions/runs/([0-9]+)/job/([0-9]+) ]] || continue
    run_id="${BASH_REMATCH[1]}"; job="${BASH_REMATCH[2]}"
    [ "$(gh api "repos/$repo/actions/runs/$run_id" --jq .status 2>/dev/null)" = completed ] || continue
    since="$(awk -F'\t' -v j="$job" '$1 == j {print $2}' <<<"$stalled")"; since="${since:-$SECONDS}"
    still+="$job"$'\t'"$since"$'\n'
    [ $((SECONDS - since)) -lt "$stall_wait" ] \
      || stop "check-job-hung$(kv run "$run_id")$(kv job "$job")" "checks: $name (job $job) is still in progress, though its run $run_id has completed: GitHub left the job hanging." \
              "Re-run that job, then run this again:" \
              "  gh run rerun $run_id --job $job --repo $(sq "$repo")" \
              "Nothing was re-run here: that needs a login that can write to the repository's Actions."
  done <<<"$waiting"
  stalled="$still"
  # A required check still pending after MERGE_CAUSE_WAIT seconds (30 minutes
  # by default): the known causes, read once in a wait (#1407). A read of the
  # required checks that fails counts as one pending, since the line only reads.
  if [ "$read_causes" = 0 ] && [ $((SECONDS - t0)) -ge "$cause_wait" ]; then
    if ! req="$(gh pr checks "$pr" -R "$repo" --required --json name,state --jq "$pending_def"' .[] | select(pending) | .name' 2>/dev/null)" || [ -n "$req" ]; then
      read_causes=1; causes
    fi
  fi
  if [ $((SECONDS - t0)) -ge "$checks_wait" ]; then
    echo "checks: still pending after $((checks_wait / 60)) minute(s), so they are not green:"
    printf '%s\n' "$waiting" | cut -f1 | sed 's/^/  /'
    break
  fi
  sleep "$poll"
done
# One line per check name. A name can carry several runs on the head: a
# review that lands after the review check gave up starts a new run that
# passes beside the failed one (#369, #363).
checks="$(gh pr checks "$pr" -R "$repo" --json name,state,startedAt,completedAt,workflow --jq "$latest_jq")" || stop not-readable "cannot read the checks"
[ -n "$checks" ] || stop no-checks "no checks reported on $head"
# A skipped calling job a later run answered (#1500) is said, and is no check of its own.
rerun="$(awk -F'\t' '$1=="RERUN"' <<<"$checks")"
[ -z "$rerun" ] || while IFS=$'\t' read -r _ name at; do
  echo "checks: $name: skipped at $at, then run again by a later $name / <job> run on this head, whose checks speak for it"
done <<<"$rerun"
checks="$(awk -F'\t' '$1!="RERUN"' <<<"$checks")"
bad="$(awk -F'\t' '$1!="SUCCESS"' <<<"$checks")"
# A neutral `CodeQL` (#872): code scanning could not compare this pull
# request's alerts with the base branch's, usually because no analysis ran
# for this head. Default setup starts none for an event Dependabot causes, so
# every Dependabot pull request carries one; there alone, and only while no
# analysis exists on the head, it passes, and the push to the base branch runs
# the analysis this script then waits for. Anywhere else it stops.
neutral_codeql=no
if grep -qxF "NEUTRAL	CodeQL" <<<"$bad"; then
  rest="$(grep -vxF "NEUTRAL	CodeQL" <<<"$bad")"
  why_not=""
  if [ -n "$rest" ]; then
    why_not="other checks are not green either"
  elif ! author="$(gh api "repos/$repo/pulls/$pr" --jq .user.login)"; then
    stop not-readable "cannot read the author of $pr, so the neutral CodeQL cannot be judged"
  elif [ "$author" != "dependabot[bot]" ]; then
    why_not="the author is $author, not dependabot[bot]"
  elif ! found="$(analyses "$head")"; then
    stop not-readable "cannot read the Actions runs on $head, so whether an analysis ran there is unknown"
  elif [ -n "$found" ]; then
    why_not="an analysis exists on this head, so its result speaks, not the exception:"$'\n'"$found"
  else
    neutral_codeql=dependabot
    bad=""
  fi
  [ "$neutral_codeql" = dependabot ] || stop checks-red "checks not green:" "$bad" \
    "A neutral CodeQL is not a pass: code scanning could not tell which alerts this pull request adds (open the check for why; often no analysis ran for this head). It passes only on a Dependabot pull request with no analysis on its head; here $why_not"
fi
# Every one not green still pending (the wait above ran out) is a wait, not a failure.
if [ -n "$bad" ] && ! awk -F'\t' '$1 !~ /^(PENDING|QUEUED|IN_PROGRESS|WAITING|REQUESTED|EXPECTED)$/ {f = 1} END {exit !f}' <<<"$bad"; then
  stop checks-pending "checks not green:" "$bad"
fi
[ -z "$bad" ] || not_green "checks not green:" "$bad"
if [ "$neutral_codeql" = dependabot ]; then
  echo "checks: $(($(wc -l <<<"$checks") - 1)) green, and CodeQL neutral on a Dependabot pull request with no analysis on its head: default setup does not analyse Dependabot's pull requests, and the push to the base branch runs the analysis, which this script waits for after the merge"
else
  echo "checks: $(wc -l <<<"$checks" | tr -d ' ') green"
fi

# -- the reviewer ----------------------------------------------------------
if grep -qxF "SUCCESS	third-party / review" <<<"$checks"; then
  echo "reviewer: third-party / review is green on this head"
elif [ "$reviewer" = none ]; then
  echo "reviewer: none on this repository (--no-reviewer)"
else
  stop no-reviewer "no third-party / review check on $head; pass --no-reviewer to merge without one"
fi

# -- every inline comment answered -------------------------------------------
comments="$(gh api --paginate "repos/$repo/pulls/$pr/comments" --jq "$comments_jq")" \
  || stop not-readable "cannot read the inline comments"
open="$(unanswered <<<"$comments")"
[ -z "$open" ] || stop review-unanswered "inline comments with no reply (fix, answer or move each, and reply):" "$open"

# -- merge -------------------------------------------------------------------
body="$(gh pr view "$pr" -R "$repo" --json body --jq .body)" || stop not-readable "cannot read the description"
[ -n "$body" ] || stop description-empty "the description is empty; it becomes the squash commit"
# An `update` rule on the pull request's base branch whose ruleset this login
# can never bypass. Any read that fails says no.
reserved_to_admin() {
  local base id
  base="$(gh pr view "$pr" -R "$repo" --json baseRefName --jq .baseRefName 2>/dev/null)" && [ -n "$base" ] || return 1
  for id in $(gh api "repos/$repo/rules/branches/$base" --jq '.[] | select(.type == "update" and .ruleset_source_type == "Repository") | .ruleset_id' 2>/dev/null); do
    [ "$(gh api "repos/$repo/rulesets/$id" --jq .current_user_can_bypass 2>/dev/null)" = never ] && return 0
  done
  return 1
}
# Behind again means another pull request merged while this one waited. No
# second update: that is how two sessions keep pushing each other behind.
if [ "$update" = 1 ]; then
  behind="$(behind_by "$head")" || exit 1
  [ "$behind" = 0 ] || stop behind-again "$head is behind $base_ref again ($behind commit(s)): something merged while this waited. It does not update twice." \
    "Run this again with --update once nothing else is merging; only one session merges, one pull request at a time."
fi
# --expect-head: the base the comparison used is the base this merges into
# (see the header for the window that stays open after this read).
if [ -n "$expect" ]; then
  now="$(gh pr view "$pr" -R "$repo" --json baseRefName --jq .baseRefName 2>/dev/null)" && [ -n "$now" ] \
    || stop not-readable "expect-head: the base branch could not be read again just before the merge; nothing merges"
  [ "$now" = "$eh_base" ] || stop "expect-base-differs$(kv base "$now")" "expect-head: the pull request's base branch is now $now, not $eh_base, the one $head was compared against: it was retargeted. Nothing merges."
  if [ -n "$eh_in" ]; then
    now="$(gh api "repos/$repo/git/ref/heads/$eh_base" --jq .object.sha 2>/dev/null)" && [[ "$now" =~ ^[0-9a-f]{40}$ ]] \
      || stop not-readable "expect-head: the tip of $eh_base could not be read again just before the merge; nothing merges"
    for c in $eh_in; do
      rel="$(gh api "repos/$repo/compare/$c...$now" --jq .status 2>/dev/null)" || stop not-readable "expect-head: whether $eh_base still holds $c could not be read just before the merge; nothing merges"
      case "$rel" in ahead|identical) ;; *) stop "base-rewound$(kv base "$eh_base")" "expect-head: $eh_base, now at $now, no longer holds $c, which a merge in $head brought in from it: the base was rewound. Nothing merges." ;; esac
    done
  fi
fi
if ! refused="$(gh pr merge "$pr" -R "$repo" --squash --match-head-commit "$head" --body "$body" 2>&1)"; then
  printf '%s\n' "$refused" >&2
  causes >&2   # what GitHub's words do not say (#1407); it changes no stop below
  # Under the ruleset that reserves the merge to the admin (#568), a login
  # without the admin role is refused however often it retries: gh's own
  # check reads the pull request as blocked, the API answers with the rule
  # violation (#569). gh says the same for any block (a missing approval, an
  # unresolved thread), so the line needs the role read as not admin and an
  # `update` rule on the base branch from a ruleset GitHub says this login
  # can never bypass.
  if grep -qiE 'base branch policy prohibits the merge|repository rule violations|cannot update this protected ref' <<<"$refused" \
     && [ "$(gh api "repos/$repo" --jq '.permissions.admin' 2>/dev/null)" = false ] \
     && reserved_to_admin; then
    # Only this login's answer is read: whether the admin is still exempt is
    # in bypass actors a non-admin cannot read, so that is said, not assumed.
    stop merge-reserved-to-admin "GitHub refused the merge: this login is not the repository's admin, and GitHub says it can never bypass the ruleset that restricts updates to the base branch." \
         "Do not retry. The person merges: the merge button on the pull request's page, or their own login outside this session." \
         "Whether the person's merge goes through was not read with this login; if it is refused too, /plinth:floor-check with the person's login reads that ruleset."
  fi
  stop refused-by-host "gh pr merge refused"
fi
[ -z "$refused" ] || printf '%s\n' "$refused"
after="$(gh pr view "$pr" -R "$repo" --json state,mergeCommit --jq '"\(.state) \(.mergeCommit.oid)"')"
after_rc=$?
echo "$after"
if [ -n "$expect" ]; then
  now="$(gh pr view "$pr" -R "$repo" --json baseRefName --jq .baseRefName 2>/dev/null)" || now=""
  if [ -z "$now" ]; then echo "WARNING: expect-head: the branch $head merged into could not be read again; it was compared against $eh_base. Read the pull request's base now." >&2
  elif [ "$now" != "$eh_base" ]; then echo "WARNING: expect-head: merged into $now, not $eh_base, the base $head was compared against: the pull request was retargeted between the last read and the merge. A merge cannot be undone here: tell the person now." >&2; fi
fi

# -- the named issues (#490) ---------------------------------------------------
# After the merge: the issues GitHub closes through this pull request and those
# its description names on a `Part of #N` line. For each, the acceptance
# criteria still unticked and, for one the merge closed, a
# body with no `## Outcome` (or `## Decision`; `###` too, as an issue form
# writes its fields). Which criterion the change met
# is the merger's call, so nothing is ticked here, and a failed read prints
# "not read" and leaves the exit status as it was without this section.
#
# The reads are GET calls. The section makes one kind of write (#1161): from an
# issue the merge closed, once it reads as closed, it removes the triage-state
# labels the issue carries (`DELETE /issues/{n}/labels/{name}`, one call for
# each), so a label search does not return finished work. Every other label
# stays, `wontfix` among them, and so do the labels of a `Part of` issue, which
# stays open. GitHub closes the issue a moment after the merge, so one that
# still reads as open is read again for MERGE_CLOSE_WAIT seconds (10 by
# default); still open then, its labels are left and one line says so. A
# removal that fails prints one line naming the issue and leaves the exit
# status as it was.
triage_labels="needs-triage needs-info ready-for-agent ready-for-human"
untriage() { # <owner/name> <number> <state> <the issue's label names, tab-separated>
  local r="$1" n="$2" st="$3" l t have="" left="" t0=$SECONDS
  while IFS= read -r l; do
    for t in $triage_labels; do [ "$l" != "$t" ] || have="$have $t"; done
  done < <(tr '\t' '\n' <<<"$4")
  [ -n "$have" ] || return 0
  while [ "$st" != closed ] && [ $((SECONDS - t0)) -lt "${MERGE_CLOSE_WAIT:-10}" ]; do
    sleep 2
    st="$(gh api "repos/$r/issues/$n" --jq .state 2>/dev/null)" || st=""
  done
  if [ "$st" != closed ]; then
    echo "$r#$n: does not read as closed (${st:-state not read}), so its triage labels are left:$have"
    return 0
  fi
  for l in $have; do
    gh api -X DELETE "repos/$r/issues/$n/labels/$l" --silent 2>/dev/null || left="$left $l"
  done
  [ -z "$left" ] || echo "$r#$n: closed, and its triage labels could not be removed:$left"
}
named() {
  local refs parts said=0 kind r n ib meta todo end
  refs="$(gh pr view "$pr" -R "$repo" --json closingIssuesReferences \
    --jq '(.closingIssuesReferences // [])[] | "closes\t\(.repository.owner.login)/\(.repository.name)\t\(.number)"' 2>/dev/null)" \
    || { echo "issues this merge closed: not read"; said=1; refs=""; }
  # A `Part of` link line, in the grammar `ci / docs` reads (closing-references.py).
  parts="$(python3 "$(dirname "${BASH_SOURCE[0]}")/closing-references.py" --part-of "$repo" <<<"$body" 2>/dev/null)" \
    || { echo "Part of lines: not read"; said=1; parts=""; }
  parts="$(awk -F'\t' 'NF == 2 {printf "part\t%s\t%s\n", $1, $2}' <<<"$parts")"
  while IFS=$'\t' read -r kind r n; do
    [ -n "$n" ] || continue
    # First line: the state, then the label names, tab-separated. The body follows.
    if ! ib="$(gh api "repos/$r/issues/$n" \
      --jq '([.state] + [(.labels // [])[].name] | join("\t")) + "\n" + (.body // "")' 2>/dev/null)"; then
      echo "$r#$n: not read"; said=1; continue
    fi
    ib="${ib//$'\r'/}"
    meta="${ib%%$'\n'*}"
    case "$ib" in *$'\n'*) ib="${ib#*$'\n'}" ;; *) ib="" ;; esac
    [ "$kind" != closes ] || untriage "$r" "$n" "${meta%%$'\t'*}" "$(cut -sf2- <<<"$meta")"
    # `##` headings, or `###` as an issue form writes its fields (#978); a
    # heading deeper than the criteria's own stays inside their section.
    todo="$(awk '/^###? /{l = index($0, " "); if (in_ac && l > lvl) next
                           in_ac = ($0 ~ /^###? Acceptance criteria[[:space:]]*$/); lvl = l; next}
                 in_ac && /^[[:space:]]*[-*] \[ \]/' <<<"$ib")"
    end=yes
    [ "$kind" = part ] || grep -qE '^###? (Outcome|Decision)([^[:alnum:]]|$)' <<<"$ib" || end=no
    [ -n "$todo" ] || [ "$end" = no ] || continue
    if [ "$kind" = closes ]; then echo "$r#$n, closed by this merge:"; else echo "$r#$n, part of this change:"; fi
    [ -z "$todo" ] || { echo "  unticked acceptance criteria:"; sed 's/^[[:space:]]*/    /' <<<"$todo"; }
    [ "$end" = yes ] || echo "  no ## Outcome (or ## Decision for a record) in the body"
    said=1
  done < <(printf '%s\n%s\n' "$refs" "$parts" | awk -F'\t' 'NF == 3 && !seen[tolower($2) "#" $3]++')
  [ "$said" = 0 ] || echo "Whoever merged ticks the criteria this change met and writes the ending of an issue it closed (docs/agents/issue-tracker.md)."
}
# A merge queue takes the pull request without merging it yet: the issues are
# read only once it reads as merged.
case "$after" in
  MERGED*) named ;;
  *) echo "Not merged yet (${after:-state not read}): read its issues' criteria once it has." ;;
esac

# -- the base branch's analysis, after a neutral CodeQL passed (#872) ----------
# The analysis the pull request never had runs on the push to the base branch.
# Wait for its `Analyze (...)` jobs on the merge commit (MERGE_ANALYZE_WAIT
# seconds, 20 minutes by default) and say how they ended. A failure is the base
# branch's now, and exits 1; not started, not finished or not read is said as
# not confirmed, and leaves the exit status as it was.
base_analysis() {
  local sha="$1" base wait="${MERGE_ANALYZE_WAIT:-1200}" t0=$SECONDS lines where
  base="$(gh pr view "$pr" -R "$repo" --json baseRefName --jq .baseRefName 2>/dev/null)" && [ -n "$base" ] || base="the base branch"
  where="code scanning on $base at $sha"
  while :; do
    if ! lines="$(analyses "$sha")"; then
      echo "$where: not read (the Actions runs could not be read), so this merge's analysis is not confirmed: https://github.com/$repo/security/code-scanning"
      return 0
    fi
    [ -n "$lines" ] && ! awk -F'\t' '$1 != "completed" {f = 1} END {exit !f}' <<<"$lines" && break
    [ $((SECONDS - t0)) -lt "$wait" ] || break
    sleep "$poll"
  done
  if [ -z "$lines" ]; then
    echo "$where: not started within $((wait / 60)) minute(s), so this merge's analysis is not confirmed. Look for a run named 'Push on $base' in https://github.com/$repo/actions, and at the tool status under https://github.com/$repo/security/code-scanning"
  elif awk -F'\t' '$1 != "completed" {f = 1} END {exit !f}' <<<"$lines"; then
    echo "$where: not finished within $((wait / 60)) minute(s), so this merge's analysis is not confirmed; read it there once it ends:"
    printf '%s\n' "$lines"
  elif awk -F'\t' '$2 != "success" {f = 1} END {exit !f}' <<<"$lines"; then
    echo "FAIL: code scanning failed on $base at $sha, after this merge. The pull request is merged, so the failure is on $base now:"
    printf '%s\n' "$lines"
    echo "Read the failed job's log. If it reports alerts (https://github.com/$repo/security/code-scanning?query=is%3Aopen+ref%3Arefs%2Fheads%2F$base), fix them, or revert this merge, in a new pull request. If the job itself broke, run it again: gh run rerun <run id from the URL> --failed --repo $repo"
    return 1
  else
    echo "$where: passed"
    printf '%s\n' "$lines"
  fi
}
if [ "$neutral_codeql" = dependabot ]; then
  case "$after" in
    MERGED*) base_analysis "${after#MERGED }" || after_rc=1 ;;
    *) echo "Not merged yet: once it has, read the analysis on the base branch's merge commit, since this pull request had none." ;;
  esac
fi
exit "$after_rc"
