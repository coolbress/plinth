#!/usr/bin/env bash
# Preview what adopting plinth's template would bring to a repository plinth
# did not make (#1106): render the template into a temporary folder, compare
# it with the repository's files, and list each path as new, already there
# (left untouched: the adopt pull request adds new files only), or a leftover
# candidate (a workflow of the repository's own the template does not render).
# Writes nothing to the repository; the temporary folder is removed after.
#
#   adopt-preview.sh --archetype <archetype> [--root <dir>] [--name <project name>]
#                    [--owner <owner>] [--license <spdx>] [--keep <new dir>]
#
# --name, --owner and --license are the answers the render takes (default a
# placeholder name, no owner, MIT): the package's folder is named after the
# project, so the adopt plan passes the repository's own. --keep leaves the
# render in a new folder for scripts/adopt-apply.sh instead of removing it.
#
# It stops without rendering when the working tree has changes: a preview of
# files that are about to change says nothing reliable, and the adopt plan
# that follows works from a clean tree. The render is the door's own: the
# template at the commit scripts/new-project.sh pins, through copier at the
# version tools/copier pins (copier_pinned), with the archetype the person
# confirms. Rendering needs the network (copier fetches the template).
set -euo pipefail

usage="usage: adopt-preview.sh --archetype <archetype> [--root <dir>] [--name <name>] [--owner <owner>] [--license <spdx>] [--keep <new dir>]"
root="."; arch=""; name="preview-project"; owner=""; license="MIT"; keep=""
while [ $# -gt 0 ]; do
  case "$1" in
    --archetype) arch="${2:?$usage}"; shift 2 ;;
    --root) root="${2:?$usage}"; shift 2 ;;
    --name) name="${2:?$usage}"; shift 2 ;;
    --owner) owner="${2:?$usage}"; shift 2 ;;
    --license) license="${2:?$usage}"; shift 2 ;;
    --keep) keep="${2:?$usage}"; shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
[ -n "$arch" ] || { echo "$usage" >&2; exit 2; }
case "$arch" in cli|library|backend|data-ml|web|dashboard) ;; *) echo "adopt-preview: no archetype $arch" >&2; exit 2 ;; esac
# The answers as new-project.sh checks them: a name and an owner of GitHub's characters, an SPDX-like licence.
[[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && "$owner" =~ ^([A-Za-z0-9][A-Za-z0-9-]*)?$ && "$license" =~ ^[A-Za-z0-9][A-Za-z0-9.+-]*$ ]] \
  || { echo "adopt-preview: --name, --owner or --license is not in the form the template takes" >&2; exit 2; }
if [ -n "$keep" ] && { [ -e "$keep" ] || [ -L "$keep" ]; }; then echo "adopt-preview: --keep $keep already exists; nothing rendered" >&2; exit 2; fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/copier-pin.sh
. "$here/lib/copier-pin.sh"

# git with no program the repository's own config could start: no fsmonitor, no
# hooks, no system config, and every filter driver it configures emptied (as
# floor-check.py's git() does, #1278). A config read runs no program.
gitq() {
  local args=() name
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    args+=(-c "filter.$name.clean=" -c "filter.$name.smudge=" -c "filter.$name.process=" -c "filter.$name.required=false")
  done < <(GIT_CONFIG_NOSYSTEM=1 git -C "$root" config --name-only --get-regexp '^filter\.' 2>/dev/null \
             | sed -E 's/^filter\.(.*)\.[^.]+$/\1/' | sort -u)
  GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1 git -C "$root" -c core.fsmonitor=false -c core.hooksPath=/dev/null \
    ${args[@]+"${args[@]}"} "$@"
}

top="$(gitq rev-parse --show-toplevel 2>/dev/null)" || { echo "adopt-preview: $root is not a git checkout; nothing rendered" >&2; exit 1; }
root="$top"
# Not into submodules: their own config could name a program (#1106 review); their changes
# are not what the preview compares.
changes="$(gitq status --porcelain --untracked-files=normal --ignore-submodules=all 2>/dev/null)" \
  || { echo "adopt-preview: the working tree's state could not be read; nothing rendered" >&2; exit 1; }
# A file marked assume-unchanged or skip-worktree (a sparse checkout marks every file outside
# its cone so) hides its state from status: not verified, so nothing rendered.
hidden="$(gitq ls-files -v 2>/dev/null | grep -cE '^([a-z]|S) ' || true)"
[ "$hidden" = 0 ] || { echo "adopt-preview: $hidden files are marked assume-unchanged or skip-worktree (a sparse checkout, perhaps), so their state is not read: nothing rendered" >&2; exit 1; }
if [ -n "$changes" ]; then
  echo "adopt-preview: the working tree has changes ($(grep -c . <<<"$changes") paths); commit or set them aside first, then run this again: nothing rendered" >&2
  exit 1
fi

template_repo="$(sed -nE 's/^template_repo="([^"]+)"$/\1/p' "$here/new-project.sh")"
template_sha="$(sed -nE 's/^template_sha="([0-9a-f]{40})"$/\1/p' "$here/new-project.sh")"
copier_version="$(copier_pin_version "$here/..")"
[ -n "$template_repo" ] && [ -n "$template_sha" ] && [ -n "$copier_version" ] \
  || { echo "adopt-preview: the template's pin could not be read from scripts/new-project.sh and tools/copier; nothing rendered" >&2; exit 1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/plinth-adopt-preview.XXXXXX")" || { echo "adopt-preview: no temporary folder" >&2; exit 1; }
trap 'rm -rf "$tmp"' EXIT
started=$SECONDS
if ! copier_pinned "$here/.." env -u GH_TOKEN -u GITHUB_TOKEN uvx --quiet --from "copier==$copier_version" \
    copier copy --defaults --quiet --data "project_name=$name" ${owner:+--data "owner=$owner"} --data "license=$license" --data "archetype=$arch" \
    --vcs-ref "$template_sha" "gh:$template_repo" "$tmp/render" < /dev/null >/dev/null 2>"$tmp/err"; then
  echo "adopt-preview: copier could not render the template ($(tail -1 "$tmp/err")); nothing compared" >&2
  exit 1
fi
rm -rf "$tmp/render/.git"

# What the repository has is what git tracks (#1106 review): an ignored or local file is not
# the repository's, and a symlink is a path like any other.
tracked="$(gitq ls-files 2>/dev/null)" || { echo "adopt-preview: the tracked files could not be read; nothing compared" >&2; exit 1; }
# A file both have, compared with the template's version: lines the template's adds and removes
# against the repository's (#1106: the body shows a kept file as a comparison). No setting of
# this repository or this machine reaches the diff: it runs outside the repository, with no
# global or system config, no text conversion and no external diff.
compare() { # <path>: one clause for the there line
  local o
  o="$(cd "$tmp" && GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null git diff --no-index --numstat --no-textconv --no-ext-diff \
         -- "$root/$1" "$tmp/render/$1" 2>/dev/null)"
  case $? in
    0) echo "the same as the template's" ;;
    1) if [[ "$o" =~ ^0$'\t'0$'\t' ]] && [ "$(grep -c . <<<"$o")" = 1 ]; then echo "the template's differs: file mode only"
       elif [[ "$o" =~ ^([0-9]+)$'\t'([0-9]+)$'\t' ]] && [ "$(grep -c . <<<"$o")" = 1 ]; then
         echo "the template's differs: +${BASH_REMATCH[1]} -${BASH_REMATCH[2]} lines"
       elif [[ "$o" == -$'\t'-$'\t'* ]]; then echo "the template's differs: binary"
       else echo "not compared"; fi ;;
    *) echo "not compared" ;;
  esac
}
new=0; there=0; left=0
echo "-- preview: plinth-template ${template_sha:0:7}, archetype $arch, against $(basename "$root"), answers name=$name owner=${owner:--} license=$license (nothing written)"
while IFS= read -r p; do
  if grep -qxF -- "$p" <<<"$tracked"; then echo "  there    $p  (the repository has it: left untouched; $(compare "$p"))"; there=$((there + 1))
  else echo "  new      $p"; new=$((new + 1)); fi
done < <(cd "$tmp/render" && find . \( -type f -o -type l \) ! -name .copier-answers.yml | sed 's|^\./||' | LC_ALL=C sort)
# The repository's own workflows the template does not render. Only where the template's
# ci.yml would be added (the repository has none) may it take their role.
role="ci.yml may take its role"; grep -qxF .github/workflows/ci.yml <<<"$tracked" && role="the repository's own ci.yml stays"
while IFS= read -r w; do
  [ -e "$tmp/render/$w" ] || [ -L "$tmp/render/$w" ] \
    || { echo "  leftover $w  (a workflow the template does not render; $role)"; left=$((left + 1)); }
done < <(grep -E '^\.github/workflows/[^/]+\.ya?ml$' <<<"$tracked" | LC_ALL=C sort)
echo "-- new $new · already there $there · leftover candidates $left; your code and tests: 0 lines changed ($((SECONDS - started)) s)"
if [ -n "$keep" ]; then mv "$tmp/render" "$keep" || { echo "adopt-preview: the render could not be kept at $keep" >&2; exit 1; }; fi
