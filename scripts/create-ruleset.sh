#!/usr/bin/env bash
# Create the main ruleset (ruleset.json, shaped for the archetype) on an
# existing repository that has none, without locking it (#1107). Run by a
# person; needs repository administration.
#
#   create-ruleset.sh [--dry-run] --archetype <archetype> <owner/name>
#
# Rulesets' evaluate mode is Enterprise only, so plinth keeps the order
# itself: a check is made required only after it has reported under its exact
# name, since a required name that never arrives means nothing merges, ever.
# It stops, creating nothing and saying why, when:
#   - a branch ruleset already carries the pull_request or required checks
#     rule (upgrade-ruleset.sh edits that one; this script never does);
#   - any required check name has not reported, from GitHub Actions, on the
#     head of a pull request merged into the default branch whose ci.yml is
#     the very file the default branch holds now (the same blob): what has run on pull requests is what the ruleset will wait
#     for, whatever ci.yml's triggers or conditions say (a run on the default
#     branch alone proves nothing for pull requests; an open or unmerged pull
#     request may carry a ci.yml main does not have);
#   - the workflow that reports them (.github/workflows/ci.yml on the default
#     branch) has no pull_request trigger, filters its pull_request runs (paths,
#     branches, or types without synchronize), which leaves some pull requests
#     with a required check that never runs, is written in a form this script
#     does not read for certain (only two-space block style is), or cannot be
#     read;
#   - ci.yml's caller job is not `ci` calling plinth's python-ci.yml (the
#     names are `<caller job> / <job>`), or it carries an `if:` (a condition
#     may skip some pull requests) or a `name:` (it renames every check);
#   - the repository allows none of the merge methods the ruleset allows
#     (squash only): no pull request could merge;
#   - a ruleset turns the merge queue on and that workflow has no merge_group
#     trigger (with no merge queue, merge_group is never sent, so it is not
#     asked for);
#   - CodeQL's default setup is not configured (the code_scanning rule would
#     wait for results that never come);
#   - the repository is private (the door's private path, with or without
#     GitHub Code Security, is not handled here) or cannot be read.
# Any read that fails stops it too: creating nothing is the safe answer.
#
# What it cannot rule out (a workflow whose runs some pull requests skip in a
# way the guards above do not read) is recoverable: a locked repository is
# unlocked by deleting the ruleset, one admin command. So before writing it
# says which checks become required and on what evidence, and its last line
# after writing is that command with the new ruleset's id. After it, watch the
# first pull request: if a required check never reports, run that line.
#
# Everyday tokens get a 403 here. Run it through the wrapper that asks for an
# admin token at the terminal (never on a command line or in history):
#   scripts/with-admin-token.sh scripts/create-ruleset.sh --archetype cli <owner/name>
set -euo pipefail

usage="usage: create-ruleset.sh [--dry-run] --archetype <archetype> <owner/name>"
dry=0; arch=""
while :; do
  case "${1:-}" in
    --dry-run) dry=1; shift ;;
    --archetype) arch="${2:?$usage}"; shift 2 ;;
    *) break ;;
  esac
done
repo="${1:?$usage}"
[ -n "$arch" ] || { echo "$usage" >&2; exit 2; }
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo "$usage" >&2; exit 2; }

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/rulesets.sh
. "$here/lib/rulesets.sh"
stop() { echo "-- $repo: $1; nothing created" >&2; shift; for l in "$@"; do echo "   $l" >&2; done; exit 1; }

body="$(python3 "$here/floor-check.py" --print-ruleset --ruleset "$here/../ruleset.json" --archetype "$arch")" \
  || stop "could not shape the ruleset for the archetype $arch (scripts/floor-check.py --print-ruleset)"
names=()
while IFS= read -r n; do names+=("$n"); done < <(jq -r '.rules[] | select(.type == "required_status_checks")
                                                       | .parameters.required_status_checks[].context' <<<"$body")
[ "${#names[@]}" -gt 0 ] || stop "the shaped ruleset names no required check"

meta="$(gh api "repos/$repo" 2>/dev/null)" || stop "the repository could not be read"
private="$(jq -r '.private' <<<"$meta")"; branch="$(jq -r '.default_branch // empty' <<<"$meta")"
[ "$private" = false ] || stop "a private repository (or its visibility unread): the door's private path is not handled here"
[ -n "$branch" ] || stop "no default branch reported"
# The ruleset allows these merge methods only; the repository must allow one of them (#1372 review).
allowed="$(jq -r '.rules[] | select(.type == "pull_request") | .parameters.allowed_merge_methods // [] | .[]' <<<"$body")"
ok_method=""
for m in $allowed; do
  case "$m" in squash) key=allow_squash_merge ;; merge) key=allow_merge_commit ;; rebase) key=allow_rebase_merge ;; *) key="" ;; esac
  [ -n "$key" ] && [ "$(jq -r ".$key" <<<"$meta")" = true ] && ok_method=1
done
[ -n "$ok_method" ] || stop "the repository allows none of the merge methods the ruleset allows ($(tr '\n' ' ' <<<"$allowed" | sed 's/ $//')), or its settings are unread: no pull request could merge" \
  "turn squash merging on in Settings → General → Pull Requests, then run this again"

# A wall already there is edited by upgrade-ruleset.sh, never created twice.
ids="$(gh api --paginate "repos/$repo/rulesets?per_page=100" --jq '.[] | select(.target == "branch") | .id' 2>/dev/null)" \
  || stop "its rulesets could not be listed"
queue=0
for id in $ids; do
  types="$(gh api "repos/$repo/rulesets/$id" --jq '[.rules[].type] | join(" ")' 2>/dev/null)" \
    || stop "ruleset $id could not be read"
  case " $types " in
    *" pull_request "*|*" required_status_checks "*)
      stop "ruleset $id already carries the pull_request or required checks rule" \
           "add checks to it with scripts/upgrade-ruleset.sh" ;;
  esac
  case " $types " in *" merge_queue "*) queue=1 ;; esac
done

# The workflow that reports the ci / * names, as the default branch holds it.
ci="$(gh api "repos/$repo/contents/.github/workflows/ci.yml?ref=$branch" --jq .content 2>/dev/null | base64 -d 2>/dev/null)" \
  && [ -n "$ci" ] || stop ".github/workflows/ci.yml on $branch could not be read"
grep -qE '^on:[[:space:]]*(#.*)?$' <<<"$ci" || stop "ci.yml has no 'on:' block this script reads (a one-line or quoted form): its triggers not verified"
# The triggers, read only in two-space block style; anything else is a stop, never a guess
# (#1107 review): every line of the on: block is blank, a comment, a trigger at two spaces
# with nothing after its colon, or a line under one at four or more. Under pull_request,
# only `types:` as a one-line list, holding synchronize: anything else filters its runs.
verdict="$(awk '
  /^on:/ {on=1; next}
  on && /^[^ #]/ {on=0}
  !on {next}
  /^[[:space:]]*(#.*)?$/ {next}
  /^  [a-z_]+:[[:space:]]*(#.*)?$/ {pr = ($1 == "pull_request:"); if (pr) seen=1; trig=1; next}
  /^  [^ ]/ {print "form: " $0; exit}
  !/^    / || !trig {print "form: " $0; exit}
  pr && /^    types:[[:space:]]*\[[^]]*\][[:space:]]*(#.*)?$/ {
    list = $0; sub(/^[^[]*\[/, "", list); sub(/\].*$/, "", list); n = split(list, ev, ",")
    has = 0; for (i = 1; i <= n; i++) { e = ev[i]; gsub(/[[:space:]"'"'"']/, "", e); if (e == "synchronize") has = 1 }
    if (!has) print "filter: types without synchronize"
    next }
  pr {print "filter: " $1; exit}
  END {if (!seen) print "none"}' <<<"$ci")"
case "$verdict" in
  "") ;;
  none) stop "ci.yml has no pull_request trigger: a required check would never run on a pull request" ;;
  filter:*) stop "ci.yml filters its pull_request runs (${verdict#filter: }): a required check would never run on some pull requests" ;;
  *) stop "ci.yml's triggers are in a form this script does not read for certain (${verdict#form: }): not verified" \
          "it reads two-space block style; check the triggers by hand, then create the ruleset from ruleset.json" ;;
esac
if [ "$queue" = 1 ] && ! awk '/^on:/ {on=1; next} on && /^[^ #]/ {on=0} on && /^  merge_group:/ {f=1} END {exit !f}' <<<"$ci"; then
  stop "a ruleset turns the merge queue on and ci.yml has no merge_group trigger: a queued merge would wait for checks that never run"
fi

# The names are `<caller job> / <job>`: the caller must be `ci`, calling plinth's python-ci.yml.
awk '/^jobs:/ {j=1; next} j && /^[^ #]/ {j=0} j && /^  ci:[[:space:]]*(#.*)?$/ {c=1; next} j && /^  [^ #]/ {c=0}
     c && /^    uses:[[:space:]]*coolbress\/plinth\/\.github\/workflows\/python-ci\.yml@/ {f=1} END {exit !f}' <<<"$ci" \
  || stop "ci.yml has no caller job named ci that uses coolbress/plinth's python-ci.yml: the required ci / * names would never report"
! awk '/^jobs:/ {j=1; next} j && /^[^ #]/ {j=0} j && /^  ci:/ {c=1; next} j && /^  [^ #]/ {c=0}
       c && /^    if:/ {f=1} END {exit !f}' <<<"$ci" \
  || stop "ci.yml's ci job carries an if: condition, which may skip it on some pull requests" \
          "the required checks would never report there; remove the condition, or create the ruleset by hand"
! awk '/^jobs:/ {j=1; next} j && /^[^ #]/ {j=0} j && /^  ci:/ {c=1; next} j && /^  [^ #]/ {c=0}
       c && /^    name:/ {f=1} END {exit !f}' <<<"$ci" \
  || stop "ci.yml's ci job carries a name:, which renames every check it reports: the ruleset's ci / * names would not arrive"
# The file the default branch holds now, by its blob: evidence counts only from runs of this very file.
blob="$(gh api "repos/$repo/contents/.github/workflows/ci.yml?ref=$branch" --jq .sha 2>/dev/null)" \
  && [[ "$blob" =~ ^[0-9a-f]{40}$ ]] || stop "ci.yml's blob on $branch could not be read"
# Evidence counts only from after ci.yml last changed on the default branch: a job renamed
# since reports under its new name, and older runs would vouch for names that never come again.
since="$(gh api "repos/$repo/commits?sha=$branch&path=.github/workflows/ci.yml&per_page=1" --jq '.[0].commit.committer.date // empty' 2>/dev/null)" \
  && [[ "$since" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T ]] || stop "when ci.yml last changed on $branch could not be read"

setup="$(gh api "repos/$repo/code-scanning/default-setup" --jq .state 2>/dev/null)" || setup=""
[ "$setup" = configured ] || stop "CodeQL's default setup is ${setup:-unread}, not configured: the code_scanning rule would wait for results that never come" \
  "turn it on in Settings → Code security, then run this again"

# Has every required name reported, from GitHub Actions (the app the ruleset
# pins, 15368)? Recent commits of the default branch, and the heads of pull
# requests merged into it: some checks report on pull requests only, and only a
# merged one ran the ci.yml main now holds (#1107 review).
# Only pull requests' heads: the ruleset waits for these names on pull requests, so what
# ran there is the evidence; a default-branch run says nothing about pull requests (#1372 review).
heads="$(gh api "repos/$repo/pulls?state=closed&base=$branch&per_page=10" \
  --jq ".[] | select(.merged_at != null and .merged_at >= \"$since\") | .head.sha" 2>/dev/null)" \
  || stop "the pull requests merged into $branch could not be read"
[ -n "$heads" ] || stop "no pull request has merged into $branch since ci.yml last changed ($since)" \
  "merge one with ci green first: what ran on it is what the ruleset will wait for"
# Only a head that ran today's ci.yml: a pull request that ran an older one and merged after the
# change carries checks the current file may never report again (#1372 review). Unread: not counted.
fresh=""
for h in $heads; do
  [ "$(gh api "repos/$repo/contents/.github/workflows/ci.yml?ref=$h" --jq .sha 2>/dev/null)" = "$blob" ] && fresh="$fresh $h"
done
[ -n "$fresh" ] || stop "no pull request merged into $branch ran the ci.yml it holds now" \
  "merge one with ci green first: what ran on it is what the ruleset will wait for"
heads="$fresh"
seen="$(printf '%s\n' "$heads" | sort -u | while read -r sha; do
  [ -n "$sha" ] || continue
  [ "$sha" != unread ] || { echo "<unread>"; continue; }
  gh api "repos/$repo/commits/$sha/check-runs?per_page=100" \
    --jq '.check_runs[] | select(.app.id == 15368) | .name' 2>/dev/null || echo "<unread>"
done | sort -u )"
grep -qxF '<unread>' <<<"$seen" && stop "the checks that reported could not all be read"
unseen=()
for n in "${names[@]}"; do grep -qxF "$n" <<<"$seen" || unseen+=("$n"); done
[ "${#unseen[@]}" = 0 ] || stop "these required names have not reported from GitHub Actions on a pull request merged into $branch since ci.yml last changed ($since): ${unseen[*]}" \
  "a required name that never arrives means nothing merges; merge a pull request with ci green first"

echo "-- $repo: every required name has reported (${#names[@]}); ci.yml runs on every pull request"
echo "   these become required on $branch (GitHub Actions): $(printf '%s, ' "${names[@]}" | sed 's/, $//')"
echo "   evidence: they reported on the heads of pull requests merged into $branch that ran today's ci.yml ($(for h in $heads; do printf '%s ' "${h:0:7}"; done | sed 's/ $//'); ci.yml blob ${blob:0:7})"
if [ "$dry" = 1 ]; then echo "   would create '$(jq -r .name <<<"$body")' on $branch  (--dry-run: nothing written)"; exit 0; fi
file="$(mktemp)"; trap 'rm -f "$file"' EXIT
printf '%s' "$body" > "$file"
id="$(gh api "repos/$repo/rulesets" -X POST --input "$file" --jq .id)" || stop "GitHub refused the ruleset"
undo="   undo, if a required check never reports on the next pull request (a login that administers the repository): gh api -X DELETE repos/$repo/rulesets/$id"
# Written, then read back: a 200 is not proof that it took.
if got="$(ruleset_reads_as "$repo" "$id" "$file")"; then
  echo "   created ruleset $id; scripts/floor-check.py --repo $repo reads it next"
  echo "$undo"
else
  echo "-- $repo: ruleset $id reads back as ${got:-nothing}, not as written" >&2
  echo "$undo" >&2; exit 1
fi
