#!/usr/bin/env bash
# Apply an adopt plan the person approved (#1106): one branch, the template's new
# files only, the tracked .env files untracked (kept on disk), .plinth-adoption.yml,
# one commit, and floor-check run again on the branch. It opens nothing: it prints
# the push and the pull-request lines, with the body the plan showed.
#
#   adopt-apply.sh --approved <plan file> --floor <floor-check json> --archetype <a>
#                  --name <project> [--owner <owner>] [--license <spdx>]
#                  [--origin none] --today <YYYY-MM-DD> [--repo <owner/name>] [--root .]
#
# The plan is built again from a new render, with the same answers, and must be the
# approved one byte for byte: a plan that changed was not approved, and nothing is
# written. Before writing, every new path is checked: none may exist on disk (tracked,
# ignored or untracked), and none may lie under a symlinked folder. The approved plan
# is the only approval it reads; it is the caller's to run only after the person's yes.
set -euo pipefail

usage="usage: adopt-apply.sh --approved <plan> --floor <json> --archetype <a> --name <project> --today <date> [--owner <o>] [--license <spdx>] [--origin none] [--repo <owner/name>] [--root <dir>]"
root="."; approved=""; floor=""; arch=""; name=""; owner=""; license="MIT"; origin="none"; today=""; repo=""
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
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
[ -n "$approved" ] && [ -n "$floor" ] && [ -n "$arch" ] && [ -n "$name" ] && [ -n "$today" ] || { echo "$usage" >&2; exit 2; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
say() { echo "adopt-apply: $*" >&2; }
# git with no hook, fsmonitor, system config or filter program of the repository's, as
# adopt-preview.sh's gitq (#1278): a filter driver it configures is emptied.
g() {
  local args=() f
  while IFS= read -r f; do
    [ -n "$f" ] && args+=(-c "filter.$f.clean=" -c "filter.$f.smudge=" -c "filter.$f.process=" -c "filter.$f.required=false")
  done < <(GIT_CONFIG_NOSYSTEM=1 git -C "$root" config --name-only --get-regexp '^filter\.' 2>/dev/null | sed -E 's/^filter\.(.*)\.[^.]+$/\1/' | sort -u)
  GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1 git -C "$root" -c core.fsmonitor=false -c core.hooksPath=/dev/null ${args[@]+"${args[@]}"} "$@"
}
root="$(g rev-parse --show-toplevel 2>/dev/null)" || { say "$root is not a git checkout; nothing written"; exit 1; }
branch="plinth/adopt"
if g rev-parse -q --verify "refs/heads/$branch" >/dev/null; then say "a branch $branch already exists; nothing written"; exit 1; fi
from="$(g symbolic-ref -q --short HEAD)" || { say "HEAD is not on a branch; nothing written"; exit 1; }
# No program the checkout's own config names runs here, nor in the git the person runs after it,
# the printed way back included (#1403 review rounds 3 and 4): rather than turn keys off one by
# one, any key git runs as a program (floor-check.py's GIT_PROGRAM_KEYS), in the local or worktree
# config or a file they include, stops it before writing, a filter driver and core.fsmonitor too.
keys="$( { g config --local --includes --name-only --list && { g config --worktree --includes --name-only --list 2>/dev/null || :; }; } )" \
  || { say "the checkout's config could not be read; nothing written"; exit 1; }
judge='import importlib.util, sys
spec = importlib.util.spec_from_file_location("floor_check", sys.argv[1])
fc = importlib.util.module_from_spec(spec); sys.modules["floor_check"] = fc; spec.loader.exec_module(fc)
for k in sorted({k.strip().lower() for k in sys.stdin if k.strip()}):
    if fc.GIT_PROGRAM_KEYS.fullmatch(k):
        print(k)'
named="$(python3 -c "$judge" "$here/floor-check.py" <<<"$keys")" || { say "the checkout's config could not be judged; nothing written"; exit 1; }
# A hook is a program the checkout carries as a file (#1403 review round 5): an executable one,
# in the folder git would read hooks from, stops it as well.
# (g turns hooks off, so the folder is read with plain git: rev-parse runs no program.)
hooks="$(GIT_CONFIG_NOSYSTEM=1 git -C "$root" rev-parse --path-format=absolute --git-path hooks)" || { say "the hooks folder could not be read; nothing written"; exit 1; }
if [ -d "$hooks" ]; then
  carried="$(find "$hooks" -maxdepth 1 \( -type f -o -type l \) -perm -u+x ! -name '*.sample' -exec basename {} \; | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
  [ -z "$carried" ] || { say "the checkout carries hooks git would run ($carried): adopt-apply runs none; set them aside, or apply by hand; nothing written"; exit 1; }
fi
[ -z "$named" ] || { say "the checkout's config names a program git would run ($(tr '\n' ' ' <<<"$named" | sed 's/ $//')): adopt-apply runs none; set it aside, or apply by hand; nothing written"; exit 1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/plinth-adopt-apply.XXXXXX")" || { say "no temporary folder"; exit 1; }
trap 'rm -rf "$tmp"' EXIT
# The render again, with the answers the plan was approved with. adopt-preview.sh stops on a
# dirty tree, so nothing has changed since the plan was shown that it would not see.
"$here/adopt-preview.sh" --archetype "$arch" --root "$root" --name "$name" ${owner:+--owner "$owner"} --license "$license" \
  --keep "$tmp/render" > "$tmp/preview" || { say "the preview did not run; nothing written"; exit 1; }
plan() { python3 "$here/adopt-plan.py" --floor "$floor" --preview "$tmp/preview" --archetype "$arch" --root "$root" \
           --origin "$origin" --today "$today" "$@"; }
plan --plan > "$tmp/plan" || { say "the plan could not be built again; nothing written"; exit 1; }
cmp -s "$tmp/plan" "$approved" || { say "the plan built now is not the approved one (the repository, the template or an answer changed): show the new plan and ask again; nothing written"; exit 1; }
if ! { plan --paths > "$tmp/paths" && plan --record > "$tmp/record" && plan --body > "$tmp/body"; }; then
  say "the plan's parts could not be built; nothing written"; exit 1
fi

# Every check before the first write: a new path that exists, or under a symlinked folder, stops it.
new=(); untrack=()
while IFS=$'\t' read -r kind p; do
  case "$kind" in new) new+=("$p") ;; untrack) untrack+=("$p") ;; *) say "a path line not read; nothing written"; exit 1 ;; esac
done < "$tmp/paths"
for p in ${new[@]+"${new[@]}"} .plinth-adoption.yml; do
  if [ -e "$root/$p" ] || [ -L "$root/$p" ]; then say "$p already exists here (tracked, ignored or untracked): it would be overwritten; nothing written"; exit 1; fi
  d="$(dirname "$p")"
  while [ "$d" != . ]; do
    [ ! -L "$root/$d" ] || { say "$d is a symlink: $p would be written through it; nothing written"; exit 1; }
    [ ! -e "$root/$d" ] || [ -d "$root/$d" ] || { say "$d is a file here: $p cannot be written under it; nothing written"; exit 1; }
    d="$(dirname "$d")"
  done
  [ "$p" = .plinth-adoption.yml ] || [ -e "$tmp/render/$p" ] || [ -L "$tmp/render/$p" ] || { say "$p is not in the render; nothing written"; exit 1; }
done

written=()
# The way back: -f, because the tree was clean before the run and an untracked .env here is the
# copy $from tracks, which a plain switch refuses to overwrite.
# Every name in a printed command is shell-quoted: a branch name git allows can be shell syntax
# (#1403 review round 1), and a line the person pastes must run only what it says.
# A hook is a file, not config: the way back runs with none.
back="git -c core.hooksPath=/dev/null switch -f $(printf %q "$from"); git -c core.hooksPath=/dev/null branch -D $branch"
listed() { [ "${#written[@]}" = 0 ] && echo none || { printf '%q ' "${written[@]}" | sed 's/ $//'; }; }
stopped() { say "stopped after writing: $*. To go back: $back; and remove these new files: $(listed)"; exit 1; }
g switch -q -c "$branch" || { say "the branch could not be made; nothing written"; exit 1; }
for p in ${new[@]+"${new[@]}"}; do
  if ! { mkdir -p "$root/$(dirname "$p")" && cp -P "$tmp/render/$p" "$root/$p"; }; then stopped "$p could not be copied"; fi
  written+=("$p")
done
cp "$tmp/record" "$root/.plinth-adoption.yml" || stopped ".plinth-adoption.yml could not be written"
written+=(.plinth-adoption.yml)
g add -f -- ${new[@]+"${new[@]}"} .plinth-adoption.yml || stopped "the new files could not be added"
[ "${#untrack[@]}" = 0 ] || g rm -q --cached -- "${untrack[@]}" || stopped "a .env file could not be untracked"
title="chore: adopt the plinth template (archetype $arch)"
g commit -q --no-gpg-sign -m "$title" || stopped "the commit failed (is git's user.name and user.email set?)"

# The commit holds exactly what the plan said: each new path added, each .env removed from the index.
expect="$( { for p in ${new[@]+"${new[@]}"} .plinth-adoption.yml; do printf 'A\t%s\n' "$p"; done
             for p in ${untrack[@]+"${untrack[@]}"}; do printf 'D\t%s\n' "$p"; done; } | LC_ALL=C sort)"
got="$(g diff --no-renames --name-status HEAD~1 HEAD | LC_ALL=C sort)"
[ "$got" = "$expect" ] || stopped "the commit holds other changes than the plan's"

echo "-- adopted on $branch: new ${#new[@]} files and .plinth-adoption.yml, untracked ${#untrack[@]} .env files, your code and tests: 0 lines changed"
python3 "$here/floor-check.py" --root "$root" ${repo:+--repo "$repo"} --format json > "$tmp/floor-after.json" 2>/dev/null && rc=0 || rc=$?
summary="$(python3 -c 'import json,sys; s=json.load(open(sys.argv[1]))["summary"]; print(", ".join(f"{k} {v}" for k, v in s.items() if v))' "$tmp/floor-after.json" 2>/dev/null)" || summary="not read"
echo "-- floor-check on $branch: exit $rc ($summary)"
if [ "$rc" != 0 ]; then
  echo "-- not ready to open: run /plinth:floor-check on $branch for the open items; to go back: $back; and remove these new files: $(listed)"
  exit 1
fi
body="$(g rev-parse --absolute-git-dir)/plinth-adopt-body.md"
cp "$tmp/body" "$body"
echo "-- to open it, the body being the one the plan showed:"
printf '  git push -u origin %s\n' "$branch"
printf "  gh pr create --head %s --title '%s' --body-file %q\n" "$branch" "$title" "$body"
