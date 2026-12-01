#!/usr/bin/env bash
# Preview what adopting plinth's template would bring to a repository plinth
# did not make (#1106): render the template into a temporary folder, compare
# it with the repository's files, and list each path as new, already there
# (left untouched: the adopt pull request adds new files only), or a leftover
# candidate (a workflow of the repository's own the template does not render).
# Writes nothing to the repository; the temporary folder is removed after.
#
#   adopt-preview.sh --archetype <archetype> [--root <dir>]
#
# It stops without rendering when the working tree has changes: a preview of
# files that are about to change says nothing reliable, and the adopt plan
# that follows works from a clean tree. The render is the door's own: the
# template at the commit scripts/new-project.sh pins, through copier at the
# version tools/copier pins (copier_pinned), with the archetype the person
# confirms. Rendering needs the network (copier fetches the template).
set -euo pipefail

usage="usage: adopt-preview.sh --archetype <archetype> [--root <dir>]"
root="."; arch=""
while [ $# -gt 0 ]; do
  case "$1" in
    --archetype) arch="${2:?$usage}"; shift 2 ;;
    --root) root="${2:?$usage}"; shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
[ -n "$arch" ] || { echo "$usage" >&2; exit 2; }
case "$arch" in cli|library|backend|data-ml|web|dashboard) ;; *) echo "adopt-preview: no archetype $arch" >&2; exit 2 ;; esac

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
changes="$(gitq status --porcelain --untracked-files=normal 2>/dev/null)" \
  || { echo "adopt-preview: the working tree's state could not be read; nothing rendered" >&2; exit 1; }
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
name="$(basename "$root" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n' '-' | sed -E 's/^-+//; s/-+$//')"
started=$SECONDS
if ! copier_pinned "$here/.." env -u GH_TOKEN -u GITHUB_TOKEN uvx --quiet --from "copier==$copier_version" \
    copier copy --defaults --quiet --data "project_name=${name:-project}" --data "license=MIT" --data "archetype=$arch" \
    --vcs-ref "$template_sha" "gh:$template_repo" "$tmp/render" < /dev/null >/dev/null 2>"$tmp/err"; then
  echo "adopt-preview: copier could not render the template ($(tail -1 "$tmp/err")); nothing compared" >&2
  exit 1
fi
rm -rf "$tmp/render/.git"

new=0; there=0; left=0
echo "-- preview: plinth-template ${template_sha:0:7}, archetype $arch, against $(basename "$root") (nothing written)"
while IFS= read -r p; do
  if [ -e "$root/$p" ]; then echo "  there    $p  (the repository has it: left untouched)"; there=$((there + 1))
  else echo "  new      $p"; new=$((new + 1)); fi
done < <(cd "$tmp/render" && find . -type f ! -name .copier-answers.yml | sed 's|^\./||' | LC_ALL=C sort)
# The repository's own workflows the template does not render: ci.yml may take their role.
while IFS= read -r w; do
  [ -e "$tmp/render/$w" ] || { echo "  leftover $w  (a workflow the template does not render: ci.yml may take its role)"; left=$((left + 1)); }
done < <(cd "$root" && find .github/workflows -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) 2>/dev/null | LC_ALL=C sort)
echo "-- new $new · already there $there · leftover candidates $left; your code and tests: 0 lines changed ($((SECONDS - started)) s)"
