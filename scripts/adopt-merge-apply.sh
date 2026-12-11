#!/usr/bin/env bash
# Apply a merge plan the person approved (#1115): after the adopt pull request is merged,
# the files the repository already had are merged with the template's version on one
# branch, in one commit, with .plinth-adoption.yml taking each merged file out of `kept`.
# It opens nothing: it prints the push and the pull-request lines, with the body.
#
#   adopt-merge-apply.sh --approved <plan file> --archetype <a> --name <project>
#                        [--owner <owner>] [--license <spdx>] [--root .] [--remove <path>]...
#                        [--checks <file>]
#
# --remove is the person's answer for a file the plan offers for removal (requirements.txt
# when it says what pyproject.toml says, a workflow ci.yml does all of): the same answer the
# approved plan was built with. --checks is the check-runs file the plan was built with.
#
# The plan is built again from a new render, with the same answers, and must be the
# approved one byte for byte (scripts/adopt-merge.py --plan): a plan that changed was not
# approved, and nothing is written. Each merged file must be a tracked regular file, and
# after the commit each must hold its old bytes as its start. Its git is lib/adopt-git.sh's,
# which runs no program the repository could name. There is no way back in the script: when
# it stops after writing, it says where things stand, and going back is the person's.
set -euo pipefail

usage="usage: adopt-merge-apply.sh --approved <plan> --archetype <a> --name <project> [--owner <o>] [--license <spdx>] [--root <dir>] [--remove <path>]... [--checks <file>]"
root="."; approved=""; arch=""; name=""; owner=""; license="MIT"; remove=(); checks=()
while [ $# -gt 0 ]; do
  case "$1" in
    --approved) approved="${2:?$usage}"; shift 2 ;;
    --archetype) arch="${2:?$usage}"; shift 2 ;;
    --name) name="${2:?$usage}"; shift 2 ;;
    --owner) owner="${2:?$usage}"; shift 2 ;;
    --license) license="${2:?$usage}"; shift 2 ;;
    --root) root="${2:?$usage}"; shift 2 ;;
    --remove) remove+=(--remove "${2:?$usage}"); shift 2 ;;
    --checks) checks=(--checks "${2:?$usage}"); shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
{ [ -n "$approved" ] && [ -n "$arch" ] && [ -n "$name" ]; } || { echo "$usage" >&2; exit 2; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
say() { echo "adopt-merge-apply: $*" >&2; }
# shellcheck source=scripts/lib/adopt-git.sh
. "$here/lib/adopt-git.sh"
root="$(g rev-parse --show-toplevel 2>/dev/null)" || { say "$root is not a git checkout; nothing written"; exit 1; }
branch="plinth/adopt-merge"
body="$(g rev-parse --absolute-git-dir)/plinth-adopt-merge-body.md"
if g rev-parse -q --verify "refs/heads/$branch" >/dev/null; then say "a branch $branch already exists; nothing written"; exit 1; fi
from="$(g symbolic-ref -q --short HEAD)" || { say "HEAD is not on a branch; nothing written"; exit 1; }
adopt_git_checked adopt-merge-apply || exit 1
# It starts from the default branch as origin has it, so the merge pull request holds the merge
# alone (#1115 review): not from plinth/adopt before that pull request is merged, and not from
# local commits nobody pushed. A default branch it cannot read is not guessed.
base="$(g symbolic-ref -q --short refs/remotes/origin/HEAD)" \
  || { say "origin's default branch is not known here (git remote set-head origin --auto sets it); nothing written"; exit 1; }
[ "$from" = "${base#origin/}" ] \
  || { say "on $from, not on the default branch ${base#origin/}: the merge starts there once the adopt pull request is merged; nothing written"; exit 1; }
[ "$(g rev-parse HEAD)" = "$(g rev-parse "$base")" ] \
  || { say "$from is not where $base is (pull, or push what is yours first); nothing written"; exit 1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/plinth-adopt-merge.XXXXXX")" || { say "no temporary folder"; exit 1; }
trap 'rm -rf "$tmp"' EXIT
# The render again, with the answers the plan was approved with. adopt-preview.sh stops on a
# dirty tree, so nothing has changed since the plan was shown that it would not see.
"$here/adopt-preview.sh" --archetype "$arch" --root "$root" --name "$name" ${owner:+--owner "$owner"} --license "$license" \
  --keep "$tmp/render" > /dev/null || { say "the preview did not run; nothing written"; exit 1; }
merge() { python3 "$here/adopt-merge.py" --render "$tmp/render" --root "$root" ${remove[@]+"${remove[@]}"} ${checks[@]+"${checks[@]}"} "$@"; }
merge --plan > "$tmp/plan" || { say "the plan could not be built again; nothing written"; exit 1; }
cmp -s "$tmp/plan" "$approved" || { say "the plan built now is not the approved one (the repository, the template or an answer changed): show the new plan and ask again; nothing written"; exit 1; }
{ merge --paths > "$tmp/paths" && merge --record > "$tmp/record" && merge --body > "$tmp/body"; } \
  || { say "the plan's parts could not be built; nothing written"; exit 1; }

# Every check before the first write: each path a tracked regular file, each merged text built.
paths=(); gone=(); mkdir -p "$tmp/merged"
while IFS=$'\t' read -r kind p; do
  case "$kind" in merge|remove) ;; *) say "a path line not read; nothing written"; exit 1 ;; esac
  [ -n "$(g ls-files -- "$p")" ] && [ -f "$root/$p" ] && [ ! -L "$root/$p" ] \
    || { say "$p is not a tracked regular file here; nothing written"; exit 1; }
  if [ "$kind" = remove ]; then gone+=("$p"); continue; fi
  merge --file "$p" > "$tmp/merged/$((${#paths[@]}))" || { say "$p's merged text could not be built; nothing written"; exit 1; }
  paths+=("$p")
done < "$tmp/paths"
[ "$(( ${#paths[@]} + ${#gone[@]} ))" -gt 0 ] || { say "the plan merges no file; nothing written"; exit 1; }
own=(); cmp -s "$tmp/record" "$root/.plinth-adoption.yml" || own=(.plinth-adoption.yml)

wrote=(); committed=0
where() {
  local what
  if [ "$committed" = 1 ]; then what="one commit on $branch"; [ ! -f "$body" ] || what+=", and the pull request's body in $body"
  else what="on $branch, not committed: ${wrote[*]:-nothing yet}"; fi
  echo "-- where things stand: on $branch, made by this run; it started from $from; it wrote $what. Going back is yours: no command is printed for it"
}
stopped() { say "stopped after writing: $*"; where >&2; exit 1; }
g switch -q -c "$branch" || { say "the branch could not be made; nothing written"; exit 1; }
for i in ${paths[@]+"${!paths[@]}"}; do
  cp "$tmp/merged/$i" "$root/${paths[$i]}" || stopped "${paths[$i]} could not be written"
  wrote+=("${paths[$i]}")
done
if [ "${#own[@]}" = 1 ]; then cp "$tmp/record" "$root/.plinth-adoption.yml" || stopped ".plinth-adoption.yml could not be written"; wrote+=(.plinth-adoption.yml); fi
[ "$(( ${#paths[@]} + ${#own[@]} ))" = 0 ] || g add -- ${paths[@]+"${paths[@]}"} ${own[@]+"${own[@]}"} || stopped "the merged files could not be added"
[ "${#gone[@]}" = 0 ] || g rm -q -- "${gone[@]}" || stopped "a file offered for removal could not be removed"
title="chore: merge plinth's template into the files this repository already had"
g commit -q --no-gpg-sign -m "$title" || stopped "the commit failed (is git's user.name and user.email set?)"
committed=1
rm -f -- "$body"; cp "$tmp/body" "$body" || stopped "the pull request's body could not be written to $body"

# The commit holds exactly what the plan said, and each merged file starts with its old bytes.
expect="$( { for p in ${paths[@]+"${paths[@]}"} ${own[@]+"${own[@]}"}; do printf 'M\t%s\n' "$p"; done
             for p in ${gone[@]+"${gone[@]}"}; do printf 'D\t%s\n' "$p"; done; } | LC_ALL=C sort)"
got="$(g diff --no-renames --name-status HEAD~1 HEAD | LC_ALL=C sort)"
[ "$got" = "$expect" ] || stopped "the commit holds other changes than the plan's"
for p in ${paths[@]+"${paths[@]}"}; do
  g show "HEAD~1:$p" > "$tmp/old" || stopped "$p's old text could not be read"
  head -c "$(wc -c < "$tmp/old" | tr -d ' ')" "$root/$p" | cmp -s - "$tmp/old" || stopped "$p does not start with its old text"
done

echo "-- merged on $branch: ${#paths[@]} files (${paths[*]:-none})${own[*]:+, and .plinth-adoption.yml}${gone[*]:+, removed ${gone[*]}}; each merged file keeps all of its text as its start"
echo "-- to open it (the push runs no hook of the repository's):"
printf '  git -c core.hooksPath=/dev/null push -u origin %s\n' "$branch"
printf "  gh pr create --head %s --title %q --body-file %q\n" "$branch" "$title" "$body"
where
