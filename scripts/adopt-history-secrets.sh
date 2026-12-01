#!/usr/bin/env bash
# Read the secrets in a repository's history before adopting plinth's template
# (#1106), the way the adopt pull request's `ci / secrets` will: `gitleaks git
# --redact` over every ref, at the gitleaks version python-ci.yml pins. Each
# finding is named by file, commit and rule, never by its value. Reads only:
# nothing is written to the repository.
#
#   adopt-history-secrets.sh [--root <dir>]
#
# It does not run on a repository plinth made: `ci / secrets` has read its
# history since the first commit. That exemption is the last gate, asked only
# of a history found whole here; any doubt on the way reads the history. Where gitleaks is not installed, or is not
# the pinned version, it says so and that the first pull request's
# `ci / secrets` reads the history; a scan by another version may find other
# things than CI will. A key found is revoked at its issuer first: removing it
# from the history does not undo its exposure. A `.gitleaksignore` line goes
# into the adopt pull request only for a key the person says is revoked.
# The exit is 0 whatever is found (2 for a usage error): the lines are the answer.
set -uo pipefail

usage="usage: adopt-history-secrets.sh [--root <dir>]"
root="."
while [ $# -gt 0 ]; do
  case "$1" in
    --root) root="${2:?$usage}"; shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/copier-answers.sh
. "$here/lib/copier-answers.sh"

top="$(GIT_CONFIG_NOSYSTEM=1 git -C "$root" -c core.fsmonitor=false -c core.hooksPath=/dev/null rev-parse --show-toplevel 2>/dev/null)" \
  || { echo "history read: not run: $root is not a git checkout"; exit 0; }
template_repo="$(sed -nE 's/^template_repo="([^"]+)"$/\1/p' "$here/new-project.sh")"
gitr() { GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1 git -C "$top" -c core.fsmonitor=false -c core.hooksPath=/dev/null "$@"; }
want="$(sed -nE 's/^ *GITLEAKS_VERSION: "([0-9.]+)"$/\1/p' "$here/../.github/workflows/python-ci.yml" | head -1)"
[ -n "$want" ] || { echo "history read: not run: the gitleaks version python-ci.yml pins could not be read; the adopt pull request's ci / secrets reads the history"; exit 0; }
have="$(gitleaks version 2>/dev/null | head -1)"; have="${have#v}"
if [ -z "$have" ]; then
  echo "history read: not run here: gitleaks $want is not installed; the adopt pull request's ci / secrets reads the history"
  exit 0
fi
if [ "$have" != "$want" ]; then
  echo "history read: not run here: gitleaks $have is installed, and ci / secrets runs $want, which may find other things; the adopt pull request's ci / secrets reads the history"
  exit 0
fi

# A history not all here cannot be read whole, and gitleaks says "no leaks" when git log fails
# inside it (#1106 review): a shallow or partial clone, or any object missing, is not verified.
shallow="$(gitr rev-parse --is-shallow-repository 2>/dev/null)"
promisor="$(gitr config --get-regexp '^(extensions\.partialclone|remote\..*\.promisor)$' 2>/dev/null)"
if [ "$shallow" != false ] || [ -n "$promisor" ]; then
  echo "history read: not verified: this checkout is shallow or a partial clone, so its history is not all here; the adopt pull request's ci / secrets reads the history"
  exit 0
fi
objects="$(gitr rev-list --all --objects --missing=print 2>/dev/null)" && ! grep -q '^?' <<<"$objects" \
  || { echo "history read: not verified: objects of the history are missing or unreadable here; the adopt pull request's ci / secrets reads the history"; exit 0; }

# gitleaks runs `git log -p`: no program the repository's own config names may run (#1278).
# Text conversion and external diffs are off on that git log itself (--no-textconv
# --no-ext-diff through --log-opts: an emptied textconv stops git log, #1106 review), every
# filter it configures is emptied through GIT_CONFIG_* (git 2.31+), signatures are not
# checked (gpg.program would run), replace refs are not followed, and there is no fsmonitor,
# hook or system config.
envs=(GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1)
n=0
add() { envs+=("GIT_CONFIG_KEY_$n=$1" "GIT_CONFIG_VALUE_$n=$2"); n=$((n + 1)); }
add core.fsmonitor false; add core.hooksPath /dev/null; add log.showSignature false
add gpg.program ""; add gpg.ssh.program ""; add gpg.x509.program ""
while IFS= read -r key; do
  case "$key" in
    filter.*) d="${key%.*}"; add "$d.clean" ""; add "$d.smudge" ""; add "$d.process" ""; add "$d.required" false ;;
    diff.*.textconv|diff.*.command) add "$key" "" ;;
    diff.*.cachetextconv) add "$key" false ;;
  esac
done < <(GIT_CONFIG_NOSYSTEM=1 git -C "$top" config --name-only --get-regexp '^(filter|diff)\.' 2>/dev/null | sort -u)
envs+=("GIT_CONFIG_COUNT=$n")
# gitleaks' own git log, with conversion off. gitleaks says "no leaks" when git log fails
# inside it (#1106 review), so the same git log runs first, alone: if it fails, not verified.
log_opts=(--full-history --all --diff-filter=tuxdb --no-textconv --no-ext-diff)
if ! env "${envs[@]}" git -C "$top" log -p -U0 "${log_opts[@]}" > /dev/null 2>&1; then
  echo "history read: not verified: git log could not read the whole history here; the adopt pull request's ci / secrets reads the history"
  exit 0
fi

# The one exemption, decided last (#1106 review, #1316): only a history every gate above has
# found whole (not shallow, not partial, no object missing, its git log read to the end) is
# asked whether plinth made it, so a history not all here never lends the exemption a root it
# lacks. Anything that cannot be read on the way reads the history.
# Plinth made it from its first commit: the answers file in every root commit, read as that
# commit holds it, names the door's template, and so does today's. An answers
# file added later, or one that named another template at first, says nothing of the history
# before plinth's ci / secrets, so the history is read. The roots are those of every ref, the
# scan's own scope (--all), not HEAD's alone: a branch or tag keeping the history from before an
# orphan plinth branch is read too (#1106 review).
from_first=yes
roots="$(gitr rev-list --max-parents=0 --all 2>/dev/null)" || from_first=no
[ -n "$roots" ] || from_first=no
root_answers="$(mktemp "${TMPDIR:-/tmp}/plinth-root-answers.XXXXXX")" || from_first=no
for r in $roots; do
  [ "$from_first" = yes ] || break
  gitr cat-file blob "$r:.copier-answers.yml" > "$root_answers" 2>/dev/null \
    && [ -n "$template_repo" ] && made_by_plinth "$root_answers" "$template_repo" || from_first=no
done
[ -z "$root_answers" ] || rm -f "$root_answers"
if [ -n "$template_repo" ] && [ "$from_first" = yes ] && made_by_plinth "$top/.copier-answers.yml" "$template_repo"; then
  echo "history read: not run: plinth made this repository, and ci / secrets has read its history since the first commit"
  exit 0
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/plinth-history-secrets.XXXXXX")" || { echo "history read: not run: no temporary folder"; exit 0; }
trap 'rm -rf "$tmp"' EXIT
rc=0
env "${envs[@]}" gitleaks git "$top" --no-banner --redact --log-opts="${log_opts[*]}" --exit-code 3 --report-format json \
  --report-path "$tmp/report.json" > /dev/null 2>"$tmp/err" || rc=$?
case "$rc" in
  0) echo "history read: no secret found by gitleaks $have in any ref's history"; exit 0 ;;
  3) ;;
  *) echo "history read: not verified: gitleaks stopped (exit $rc: $(tail -1 "$tmp/err" | cut -c1-120)); the adopt pull request's ci / secrets reads the history"; exit 0 ;;
esac
# By file, commit and rule only: the report's Secret, Match and Line fields are never read.
lines="$(python3 - "$tmp/report.json" <<'PY'
import json, re, sys
try:
    found = json.load(open(sys.argv[1], encoding="utf-8"))
except (OSError, ValueError):
    sys.exit(1)
if not isinstance(found, list) or not found:
    sys.exit(1)
safe = lambda v, rx: v if isinstance(v, str) and re.fullmatch(rx, v) else "(unreadable)"
for x in found:
    x = x if isinstance(x, dict) else {}
    f = x.get("File") if isinstance(x.get("File"), str) and x["File"].isprintable() else "(unreadable)"
    print(f"  {f}, commit {safe(x.get('Commit'), r'[0-9a-f]{7,64}')[:7]}, rule {safe(x.get('RuleID'), r'[A-Za-z0-9_.-]{1,80}')}")
PY
)" || { echo "history read: not verified: gitleaks reported a leak and its report could not be read; the adopt pull request's ci / secrets reads the history"; exit 0; }
echo "history read: $(grep -c . <<<"$lines") secrets found by gitleaks $have in the history, named by file, commit and rule (never the value):"
printf '%s\n' "$lines"
echo "  revoke each key at its issuer first: removing it from the history does not undo its exposure"
echo "  a .gitleaksignore line goes into the adopt pull request only for a key you say is revoked"
