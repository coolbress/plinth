#!/usr/bin/env bash
# Apply an adopt plan the person approved (#1106): one branch, the template's new
# files only, the tracked .env files untracked (kept on disk), .plinth-adoption.yml,
# one commit, and floor-check run again on the branch. It opens nothing: it prints
# the push and the pull-request lines, with the body the plan showed.
#
#   adopt-apply.sh --approved <plan file> --floor <floor-check json> --archetype <a>
#                  --name <project> [--owner <owner>] [--license <spdx>]
#                  [--origin none] --today <YYYY-MM-DD> [--repo <owner/name>] [--root .]
#   adopt-apply.sh --undo [--root .]
#
# The plan is built again from a new render, with the same answers, and must be the
# approved one byte for byte: a plan that changed was not approved, and nothing is
# written. Before writing, every new path is checked: none may exist on disk (tracked,
# ignored or untracked), and none may lie under a symlinked folder. The approved plan
# is the only approval it reads; it is the caller's to run only after the person's yes.
#
# Every git call goes through g(), which runs no program the repository could name: no
# hook, fsmonitor, filter, pager, editor or signer (#1403 review rounds 3 to 5). A program
# key g() cannot turn off, in the checkout's own config, stops it before writing. The way
# back is not a git line to paste: it is --undo, which goes through g() too. It returns to
# the branch the run started from, removes plinth/adopt and the files the run wrote, and
# undoes nothing when the tree holds a change the run did not make.
set -euo pipefail

usage="usage: adopt-apply.sh --approved <plan> --floor <json> --archetype <a> --name <project> --today <date> [--owner <o>] [--license <spdx>] [--origin none] [--repo <owner/name>] [--root <dir>]"
root="."; approved=""; floor=""; arch=""; name=""; owner=""; license="MIT"; origin="none"; today=""; repo=""; undo=0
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
    --undo) undo=1; shift ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
[ "$undo" = 1 ] || { [ -n "$approved" ] && [ -n "$floor" ] && [ -n "$arch" ] && [ -n "$name" ] && [ -n "$today" ]; } || { echo "$usage" >&2; exit 2; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
say() { echo "adopt-apply: $*" >&2; }
# The one git: no system config, and no hook, fsmonitor, filter (every driver any config names is
# emptied, as adopt-preview.sh's gitq does, #1278), pager, editor or signer. Reading the config
# to empty the filters runs no program.
g() {
  local args=() f
  while IFS= read -r f; do
    [ -n "$f" ] && args+=(-c "filter.$f.clean=" -c "filter.$f.smudge=" -c "filter.$f.process=" -c "filter.$f.required=false")
  done < <(GIT_CONFIG_NOSYSTEM=1 git -C "$root" config --name-only --get-regexp '^filter\.' 2>/dev/null | sed -E 's/^filter\.(.*)\.[^.]+$/\1/' | sort -u)
  GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1 GIT_PAGER=cat GIT_EDITOR=: GIT_SEQUENCE_EDITOR=: GIT_TERMINAL_PROMPT=0 \
    git -C "$root" -c core.fsmonitor=false -c core.hooksPath=/dev/null -c core.pager=cat -c core.editor=: \
    -c commit.gpgSign=false -c tag.gpgSign=false ${args[@]+"${args[@]}"} "$@"
}
root="$(g rev-parse --show-toplevel 2>/dev/null)" || { say "$root is not a git checkout; nothing written"; exit 1; }
# A path's content as git would store it: a blob id, the link's target hashed as git hashes it.
content() { if [ -L "$root/$1" ]; then readlink "$root/$1" | tr -d '\n' | g hash-object --stdin; else g hash-object --no-filters -- "$1"; fi; }
branch="plinth/adopt"
state="$(g rev-parse --absolute-git-dir)/plinth-adopt.state"
body="${state%.state}-body.md"
undo_line="$(printf '%q --undo --root %q' "$here/adopt-apply.sh" "$root")"

if [ "$undo" = 1 ]; then
  [ -f "$state" ] || { say "no adopt run to undo here; nothing undone"; exit 1; }
  from=""; wrote=(); untracked=(); sums=()
  while IFS=$'\t' read -r kind v rest; do
    case "$kind" in
      from) from="$v" ;; new) wrote+=("$v") ;; untrack) wrote+=("$v"); untracked+=("$v") ;; sum) sums+=("$v"$'\t'"$rest") ;;
      *) say "the run's record is not read; nothing undone"; exit 1 ;;
    esac
  done < "$state"
  [ -n "$from" ] && g rev-parse -q --verify "refs/heads/$from" >/dev/null \
    || { say "the branch the run started from is gone; nothing undone"; exit 1; }
  head="$(g symbolic-ref -q --short HEAD)" || head=""
  [ "$head" = "$branch" ] || [ "$head" = "$from" ] || { say "HEAD is on neither $branch nor the branch the run started from; nothing undone"; exit 1; }
  # Only what the run made may differ: a change of the person's since stops it.
  # The states the run leaves: a path it wrote, untracked or added; a .env it untracked, removed
  # from the index and on disk. Any other (an edit of the person's since) stops it.
  while IFS= read -r -d '' e; do
    xy="${e:0:2}"; p="${e:3}"; mine=0
    for w in ${wrote[@]+"${wrote[@]}"}; do [ "$w" = "$p" ] && mine=1; done
    if [ "$mine" = 0 ] || { [ "$xy" != "??" ] && [ "$xy" != "A " ] && [ "$xy" != "D " ]; }; then
      say "$p changed since the run ($xy): commit it or set it aside first; nothing undone"; exit 1
    fi
  done < <(g status --porcelain=v1 -z --untracked-files=all --ignore-submodules=all)
  # A file whose content is not what the run left would be overwritten or removed: an edit of the
  # person's since the run is never lost, it stops it and is named (#1403 review round 6).
  edited=()
  for p in ${untracked[@]+"${untracked[@]}"}; do
    { [ -e "$root/$p" ] || [ -L "$root/$p" ]; } || continue
    [ "$(content "$p")" = "$(g rev-parse -q --verify "$from:$p" 2>/dev/null)" ] || edited+=("$p")
  done
  for s in ${sums[@]+"${sums[@]}"}; do
    p="${s#*$'\t'}"; { [ -e "$root/$p" ] || [ -L "$root/$p" ]; } || continue
    [ "$(content "$p")" = "${s%%$'\t'*}" ] || edited+=("$p")
  done
  [ "${#edited[@]}" = 0 ] || { say "changed since the run: ${edited[*]}: undoing would overwrite or remove it; commit it or set it aside first; nothing undone"; exit 1; }
  if [ "$head" = "$branch" ]; then g switch -q -f "$from" || { say "the switch back failed; nothing undone"; exit 1; }; fi
  if g rev-parse -q --verify "refs/heads/$branch" >/dev/null; then g branch -q -D "$branch" || { say "$branch could not be removed"; exit 1; }; fi
  for w in ${wrote[@]+"${wrote[@]}"}; do
    # A file the run wrote is new by the check before writing: one $from does not track is removed.
    if { [ -e "$root/$w" ] || [ -L "$root/$w" ]; } && ! g ls-files --error-unmatch -- "$w" >/dev/null 2>&1; then rm -f -- "$root/$w"; fi
  done
  rm -f -- "$state" "$body"
  echo "-- undone: on $from again, $branch removed (a pushed copy is not touched), the files the run wrote removed"
  exit 0
fi
[ ! -e "$state" ] || { say "a run's record is here: run $undo_line first; nothing written"; exit 1; }
if g rev-parse -q --verify "refs/heads/$branch" >/dev/null; then say "a branch $branch already exists; nothing written"; exit 1; fi
from="$(g symbolic-ref -q --short HEAD)" || { say "HEAD is not on a branch; nothing written"; exit 1; }
# A key git runs as a program (floor-check.py's GIT_PROGRAM_KEYS) that g() does not turn off, in
# the checkout's local or worktree config or a file they include, stops it before writing.
keys="$( { g config --local --includes --name-only --list && { g config --worktree --includes --name-only --list 2>/dev/null || :; }; } )" \
  || { say "the checkout's config could not be read; nothing written"; exit 1; }
judge='import importlib.util, sys
spec = importlib.util.spec_from_file_location("floor_check", sys.argv[1])
fc = importlib.util.module_from_spec(spec); sys.modules["floor_check"] = fc; spec.loader.exec_module(fc)
for k in sorted({k.strip().lower() for k in sys.stdin if k.strip()}):
    off = k.startswith(("filter.", "pager.", "gpg.")) or k in ("core.fsmonitor", "core.pager", "core.editor", "sequence.editor")
    if fc.GIT_PROGRAM_KEYS.fullmatch(k) and not off:
        print(k)'
named="$(python3 -c "$judge" "$here/floor-check.py" <<<"$keys")" || { say "the checkout's config could not be judged; nothing written"; exit 1; }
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

# The run's record, for --undo: where it started and each path it writes, kept as it goes.
# A branch name and a plain path hold no tab or newline (git and adopt-plan.py refuse them).
{ printf 'from\t%s\n' "$from"; for p in ${untrack[@]+"${untrack[@]}"}; do printf 'untrack\t%s\n' "$p"; done; } > "$state" \
  || { say "the run's record could not be written; nothing written"; exit 1; }
stopped() { say "stopped after writing: $*. To go back: $undo_line"; exit 1; }
g switch -q -c "$branch" || { rm -f -- "$state"; say "the branch could not be made; nothing written"; exit 1; }
for p in ${new[@]+"${new[@]}"} .plinth-adoption.yml; do
  printf 'new\t%s\n' "$p" >> "$state" || stopped "the run's record could not be kept"
  src="$tmp/render/$p"; [ "$p" != .plinth-adoption.yml ] || src="$tmp/record"
  if ! { mkdir -p "$root/$(dirname "$p")" && cp -P "$src" "$root/$p"; }; then stopped "$p could not be written"; fi
  printf 'sum\t%s\t%s\n' "$(content "$p")" "$p" >> "$state" || stopped "the run's record could not be kept"
done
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
  echo "-- not ready to open: run /plinth:floor-check on $branch for the open items; to go back: $undo_line"
  exit 1
fi
cp "$tmp/body" "$body"
echo "-- to open it, the body being the one the plan showed (the push runs no hook of the repository's):"
printf '  git -c core.hooksPath=/dev/null push -u origin %s\n' "$branch"
printf "  gh pr create --head %s --title '%s' --body-file %q\n" "$branch" "$title" "$body"
echo "-- or, to go back instead: $undo_line"
