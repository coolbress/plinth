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
#   - any required check name has not reported on a recent commit of the
#     default branch or a pull request's head;
#   - the workflow that reports them (.github/workflows/ci.yml on the default
#     branch) filters its pull_request runs by paths or branches, which leaves
#     some pull requests with a required check that never runs, or cannot be
#     read;
#   - a ruleset turns the merge queue on and that workflow has no merge_group
#     trigger (with no merge queue, merge_group is never sent, so it is not
#     asked for);
#   - CodeQL's default setup is not configured (the code_scanning rule would
#     wait for results that never come);
#   - the repository is private (the door's private path, with or without
#     GitHub Code Security, is not handled here) or cannot be read.
# Any read that fails stops it too: creating nothing is the safe answer.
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
# The pull_request trigger's own block: its lines indented under it, up to the next trigger.
filters="$(awk '/^on:/ {on=1; next} on && /^[^ #]/ {on=0}
                on && /^  pull_request:/ {pr=1; next} on && /^  [a-z_]+:/ {pr=0}
                pr && /^    (paths|paths-ignore|branches|branches-ignore):/ {print $1}' <<<"$ci")"
[ -z "$filters" ] || stop "ci.yml filters its pull_request runs ($(tr '\n' ' ' <<<"$filters" | sed 's/ $//')): a required check would never run on some pull requests"
grep -qE '^on:' <<<"$ci" || stop "ci.yml has no 'on:' block this script reads (a one-line or quoted form): its triggers not verified"
if [ "$queue" = 1 ] && ! awk '/^on:/ {on=1; next} on && /^[^ #]/ {on=0} on && /^  merge_group:/ {f=1} END {exit !f}' <<<"$ci"; then
  stop "a ruleset turns the merge queue on and ci.yml has no merge_group trigger: a queued merge would wait for checks that never run"
fi

setup="$(gh api "repos/$repo/code-scanning/default-setup" --jq .state 2>/dev/null)" || setup=""
[ "$setup" = configured ] || stop "CodeQL's default setup is ${setup:-unread}, not configured: the code_scanning rule would wait for results that never come" \
  "turn it on in Settings → Code security, then run this again"

# Has every required name reported? Recent commits of the default branch and
# pull request heads: some checks report on pull requests only.
seen="$( {
  gh api "repos/$repo/commits?sha=$branch&per_page=3" --jq '.[].sha' || echo "unread"
  gh api "repos/$repo/pulls?state=all&per_page=5" --jq '.[].head.sha' || echo "unread"
} 2>/dev/null | sort -u | while read -r sha; do
  [ -n "$sha" ] || continue
  [ "$sha" != unread ] || { echo "<unread>"; continue; }
  gh api "repos/$repo/commits/$sha/check-runs?per_page=100" --jq '.check_runs[].name' 2>/dev/null || echo "<unread>"
done | sort -u )"
grep -qxF '<unread>' <<<"$seen" && stop "the checks that reported could not all be read"
unseen=()
for n in "${names[@]}"; do grep -qxF "$n" <<<"$seen" || unseen+=("$n"); done
[ "${#unseen[@]}" = 0 ] || stop "these required names have not reported on a recent commit or pull request: ${unseen[*]}" \
  "a required name that never arrives means nothing merges; let ci run on a pull request and on $branch first"

echo "-- $repo: every required name has reported (${#names[@]}); ci.yml's pull_request runs are not filtered"
if [ "$dry" = 1 ]; then echo "   would create '$(jq -r .name <<<"$body")' on $branch  (--dry-run: nothing written)"; exit 0; fi
file="$(mktemp)"; trap 'rm -f "$file"' EXIT
printf '%s' "$body" > "$file"
id="$(gh api "repos/$repo/rulesets" -X POST --input "$file" --jq .id)" || stop "GitHub refused the ruleset"
# Written, then read back: a 200 is not proof that it took.
if got="$(ruleset_reads_as "$repo" "$id" "$file")"; then
  echo "   created ruleset $id; scripts/floor-check.py --repo $repo reads it next"
else
  echo "-- $repo: ruleset $id reads back as ${got:-nothing}, not as written" >&2; exit 1
fi
