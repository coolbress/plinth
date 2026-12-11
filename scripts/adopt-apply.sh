#!/usr/bin/env bash
# Apply an adopt plan the person approved (#1106): one branch, the template's new
# files only, the tracked .env files untracked (kept on disk), .plinth-adoption.yml,
# a .gitleaksignore for the history's keys the person says are revoked, one commit, and floor-check run again on the branch. It opens nothing: it prints
# the push and the pull-request lines, with the body the plan showed.
#
#   adopt-apply.sh --approved <plan file> --floor <floor-check json> --archetype <a>
#                  --name <project> [--owner <owner>] [--license <spdx>]
#                  [--origin none] --today <YYYY-MM-DD> [--repo <owner/name>] [--root .]
#                  [--history <adopt-history-secrets.sh output> [--revoked <fingerprint>]...]
#                  [--kept <path>=<reason>]...
#
# The plan is built again from a new render, with the same answers, and must be the
# approved one byte for byte: a plan that changed was not approved, and nothing is
# written. Before writing, every new path is checked: none may exist on disk (tracked,
# ignored or untracked), and none may lie under a symlinked folder. The approved plan
# is the only approval it reads; it is the caller's to run only after the person's yes.
#
# Every git call goes through g(), which runs no program the repository could name: no
# hook, fsmonitor, filter, pager, editor or signer (#1403 review rounds 3 to 5). A program
# key g() cannot turn off, in the checkout's own config, stops it before writing. There is no
# way back in the script (#1403 review rounds 6 to 9: each one touched the person's work): when
# it ends or stops after writing, it says where things stand (the branch it is on, the branch it
# started from, what it wrote) and going back is the person's, with no command printed for it.
set -euo pipefail

usage="usage: adopt-apply.sh --approved <plan> --floor <json> --archetype <a> --name <project> --today <date> [--owner <o>] [--license <spdx>] [--origin none] [--repo <owner/name>] [--root <dir>] [--history <file> [--revoked <fingerprint>]...] [--kept <path>=<reason>]..."
root="."; approved=""; floor=""; arch=""; name=""; owner=""; license="MIT"; origin="none"; today=""; repo=""; history=(); revoked=(); kept=()
while [ $# -gt 0 ]; do
  case "$1" in
    --approved) approved="${2:?$usage}"; shift 2 ;;
    --floor) floor="${2:?$usage}"; shift 2 ;;
    --archetype) arch="${2:?$usage}"; shift 2 ;;
    --name) name="${2:?$usage}"; shift 2 ;;
    --owner) owner="${2:?$usage}"; shift 2 ;;
    --license) license="${2:?$usage}"; shift 2 ;;
    --origin) origin="${2:?$usage}"; shift 2 ;;
    --today) today="${2:?$usage}"; shift 2 ;;
    --repo) repo="${2:?$usage}"; shift 2 ;;
    --root) root="${2:?$usage}"; shift 2 ;;
    --history) history=(--history "${2:?$usage}"); shift 2 ;;
    --revoked) revoked+=(--revoked "${2:?$usage}"); shift 2 ;;
    --kept) kept+=(--kept "${2:?$usage}"); shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
{ [ -n "$approved" ] && [ -n "$floor" ] && [ -n "$arch" ] && [ -n "$name" ] && [ -n "$today" ]; } || { echo "$usage" >&2; exit 2; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
say() { echo "adopt-apply: $*" >&2; }
# The one git: no system config, and no hook, fsmonitor, filter (every driver any config names is
# emptied, as adopt-preview.sh's gitq does, #1278), pager, editor, signer, replace object, or
# automatic gc or maintenance (#1403 review round 10). Reading the config to empty the filters
# runs no program.
g() {
  local args=() f
  while IFS= read -r f; do
    [ -n "$f" ] && args+=(-c "filter.$f.clean=" -c "filter.$f.smudge=" -c "filter.$f.process=" -c "filter.$f.required=false")
  done < <(GIT_CONFIG_NOSYSTEM=1 git -C "$root" config --name-only --get-regexp '^filter\.' 2>/dev/null | sed -E 's/^filter\.(.*)\.[^.]+$/\1/' | sort -u)
  GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1 GIT_PAGER=cat GIT_EDITOR=: GIT_SEQUENCE_EDITOR=: GIT_TERMINAL_PROMPT=0 \
    git -C "$root" -c core.fsmonitor=false -c core.hooksPath=/dev/null -c core.pager=cat -c core.editor=: \
    -c commit.gpgSign=false -c tag.gpgSign=false -c gc.auto=0 -c maintenance.auto=false ${args[@]+"${args[@]}"} "$@"
}
root="$(g rev-parse --show-toplevel 2>/dev/null)" || { say "$root is not a git checkout; nothing written"; exit 1; }
branch="plinth/adopt"
body="$(g rev-parse --absolute-git-dir)/plinth-adopt-body.md"
if g rev-parse -q --verify "refs/heads/$branch" >/dev/null; then say "a branch $branch already exists; nothing written"; exit 1; fi
from="$(g symbolic-ref -q --short HEAD)" || { say "HEAD is not on a branch; nothing written"; exit 1; }
# The repository's own config is read as a list of keys allowed, not of keys refused (#1403
# review rounds 1, 3, 4, 5 and 10 were each one more key that changed the git it runs). Any
# local key outside the list, and any replace ref, stops it before writing, named. The list is
# what `git init` and `git clone` write and the identity: none of it names a program this
# script's git calls run (no fetch or push is run here; remote.* is read by those alone).
keys="$(g config --local --name-only --list)" || { say "the checkout's config could not be read; nothing written"; exit 1; }
named=()
while IFS= read -r k; do
  [ -n "$k" ] || continue
  case "$(tr '[:upper:]' '[:lower:]' <<<"$k")" in
    core.repositoryformatversion|core.filemode|core.bare|core.logallrefupdates|core.ignorecase|core.precomposeunicode) ;;
    remote.*|branch.*|user.*) ;;
    *) named+=("$k") ;;
  esac
done <<<"$keys"
[ "${#named[@]}" = 0 ] || { say "the checkout's config has keys outside the few adopt-apply knows are harmless (${named[*]}): set them aside, or apply by hand; nothing written"; exit 1; }
replaced="$(g for-each-ref --format='%(refname)' refs/replace/)" || { say "the checkout's refs could not be read; nothing written"; exit 1; }
[ -z "$replaced" ] || { say "the checkout has replace refs ($(tr '\n' ' ' <<<"$replaced" | sed 's/ $//')): they change what git reads; set them aside, or apply by hand; nothing written"; exit 1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/plinth-adopt-apply.XXXXXX")" || { say "no temporary folder"; exit 1; }
trap 'rm -rf "$tmp"' EXIT
# The render again, with the answers the plan was approved with. adopt-preview.sh stops on a
# dirty tree, so nothing has changed since the plan was shown that it would not see.
"$here/adopt-preview.sh" --archetype "$arch" --root "$root" --name "$name" ${owner:+--owner "$owner"} --license "$license" \
  --keep "$tmp/render" > "$tmp/preview" || { say "the preview did not run; nothing written"; exit 1; }
plan() { python3 "$here/adopt-plan.py" --floor "$floor" --preview "$tmp/preview" --archetype "$arch" --root "$root" \
           --origin "$origin" --today "$today" ${history[@]+"${history[@]}"} ${revoked[@]+"${revoked[@]}"} ${kept[@]+"${kept[@]}"} "$@"; }
plan --plan > "$tmp/plan" || { say "the plan could not be built again; nothing written"; exit 1; }
cmp -s "$tmp/plan" "$approved" || { say "the plan built now is not the approved one (the repository, the template or an answer changed): show the new plan and ask again; nothing written"; exit 1; }
if ! { plan --paths > "$tmp/paths" && plan --record > "$tmp/record" && plan --body > "$tmp/body" \
       && plan --gitleaksignore > "$tmp/gitleaksignore"; }; then
  say "the plan's parts could not be built; nothing written"; exit 1
fi

# Every check before the first write: a new path that exists, or under a symlinked folder, stops it.
new=(); untrack=(); own=(.plinth-adoption.yml)
while IFS=$'\t' read -r kind p; do
  case "$kind:$p" in
    new:*) new+=("$p") ;; untrack:*) untrack+=("$p") ;; write:.gitleaksignore) own+=("$p") ;;
    *) say "a path line not read; nothing written"; exit 1 ;;
  esac
done < "$tmp/paths"
for p in ${new[@]+"${new[@]}"} "${own[@]}"; do
  if [ -e "$root/$p" ] || [ -L "$root/$p" ]; then say "$p already exists here (tracked, ignored or untracked): it would be overwritten; nothing written"; exit 1; fi
  d="$(dirname "$p")"
  while [ "$d" != . ]; do
    [ ! -L "$root/$d" ] || { say "$d is a symlink: $p would be written through it; nothing written"; exit 1; }
    [ ! -e "$root/$d" ] || [ -d "$root/$d" ] || { say "$d is a file here: $p cannot be written under it; nothing written"; exit 1; }
    d="$(dirname "$d")"
  done
  case "$p" in .plinth-adoption.yml|.gitleaksignore) continue ;; esac
  [ -e "$tmp/render/$p" ] || [ -L "$tmp/render/$p" ] || { say "$p is not in the render; nothing written"; exit 1; }
done

# Where things stand, said when it ends or stops after writing; going back is the person's.
wrote=(); committed=0
where() {
  local what
  if [ "$committed" = 1 ]; then what="one commit on $branch"; [ ! -f "$body" ] || what+=", and the pull request's body in $body"
  else what="on $branch, not committed: ${wrote[*]:-nothing yet}"; fi
  echo "-- where things stand: on $branch, made by this run; it started from $from; it wrote $what. Going back is yours: no command is printed for it"
}
stopped() { say "stopped after writing: $*"; where >&2; exit 1; }
g switch -q -c "$branch" || { say "the branch could not be made; nothing written"; exit 1; }
for p in ${new[@]+"${new[@]}"} "${own[@]}"; do
  case "$p" in .plinth-adoption.yml) src="$tmp/record" ;; .gitleaksignore) src="$tmp/gitleaksignore" ;; *) src="$tmp/render/$p" ;; esac
  if ! { mkdir -p "$root/$(dirname "$p")" && cp -P "$src" "$root/$p"; }; then stopped "$p could not be written"; fi
  wrote+=("$p")
done
g add -f -- ${new[@]+"${new[@]}"} "${own[@]}" || stopped "the new files could not be added"
[ "${#untrack[@]}" = 0 ] || g rm -q --cached -- "${untrack[@]}" || stopped "a .env file could not be untracked"
title="chore: adopt the plinth template (archetype $arch)"
g commit -q --no-gpg-sign -m "$title" || stopped "the commit failed (is git's user.name and user.email set?)"
committed=1
rm -f -- "$body"; cp "$tmp/body" "$body" || stopped "the pull request's body could not be written to $body"

# The commit holds exactly what the plan said: each new path added, each .env removed from the index.
expect="$( { for p in ${new[@]+"${new[@]}"} "${own[@]}"; do printf 'A\t%s\n' "$p"; done
             for p in ${untrack[@]+"${untrack[@]}"}; do printf 'D\t%s\n' "$p"; done; } | LC_ALL=C sort)"
got="$(g diff --no-renames --name-status HEAD~1 HEAD | LC_ALL=C sort)"
[ "$got" = "$expect" ] || stopped "the commit holds other changes than the plan's"

echo "-- adopted on $branch: new ${#new[@]} files and ${own[*]}, untracked ${#untrack[@]} .env files, your code and tests: 0 lines changed"
python3 "$here/floor-check.py" --root "$root" ${repo:+--repo "$repo"} --format json > "$tmp/floor-after.json" 2>/dev/null && rc=0 || rc=$?
summary="$(python3 -c 'import json,sys; s=json.load(open(sys.argv[1]))["summary"]; print(", ".join(f"{k} {v}" for k, v in s.items() if v))' "$tmp/floor-after.json" 2>/dev/null)" || summary="not read"
echo "-- floor-check on $branch: exit $rc ($summary)"
if [ "$rc" != 0 ]; then
  echo "-- not ready to open: run /plinth:floor-check on $branch for the open items"
  where; exit 1
fi
echo "-- to open it, the body being the one the plan showed (the push runs no hook of the repository's):"
printf '  git -c core.hooksPath=/dev/null push -u origin %s\n' "$branch"
printf "  gh pr create --head %s --title '%s' --body-file %q\n" "$branch" "$title" "$body"
where
