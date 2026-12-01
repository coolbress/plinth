#!/usr/bin/env bash
# Every uv release a workflow downloads is one version and one checksum (#841): the
# copies in this repository, and the template's rendered release workflows at
# the tag scripts/new-project.sh pins. Dependabot never raises a version written
# in an environment variable, so nothing else keeps them together; two that
# disagree fail here, and so does a checksum that is not the release's own. The
# `ghcr.io/astral-sh/uv` images in Dockerfiles are not these: they are pinned by
# digest, and this test does not read them.
#
# The order of a raise follows from it: the template's copies first, in a
# template release, then plinth's copies and `template_ref` in one pull request.
# Before that tag exists, read the template's branch:
#   TEMPLATE_REF=<branch> tests/uv-pin.sh
# or a checkout whose HEAD is it: PLINTH_TEMPLATE_DIR=<path> TEMPLATE_REF=<branch>.
# The template is read from one checkout at the pinned commit
# (tests/lib/template-checkout.sh); the release's checksum over the network.
# The template unreadable is a FAIL; the release unreadable for the network's
# reasons is a FAIL except on a pull request, where it is a warning and not
# verified (#1377). The must-not-pass cases run first.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib/template-checkout.sh
. "$root/tests/lib/template-checkout.sh"
tarball="uv-x86_64-unknown-linux-gnu.tar.gz"
work="$(mktemp -d)" || { echo "uv-pin: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

cat >"$work/pins.py" <<'PY'
# pins.py <tree>: stdout "<version> <sha256> <copies>" and, on stderr, one line
# per file; exit 1 with the reason when the tree's copies are not one pin. A
# file counts when it downloads uv or names a pin; Markdown only describes one,
# tests/ holds this test's own fixtures, and canary-template/ is a render of
# the template, whose copies are read below as the template's.
import os, re, sys
TARBALL = 'f="uv-x86_64-unknown-linux-gnu.tar.gz"'
URL = "astral-sh/uv/releases/download/"
SKIP = {".git", ".claude", ".venv", "node_modules", "tests", "evidence", "canary-template"}
tree = sys.argv[1]
problems, versions, shas, copies = [], set(), set(), 0
for d, dirs, names in os.walk(tree):
    dirs[:] = [x for x in dirs if x not in SKIP]
    for name in sorted(names):
        if name.endswith(".md"):
            continue
        path = os.path.join(d, name)
        if os.path.islink(path):  # not a copy, and a template's may dangle
            continue
        with open(path, errors="ignore") as fh:
            text = fh.read()
        v = re.findall(r'\bUV_VERSION: "([^"]*)"', text)
        s = re.findall(r'\bUV_SHA256: "([^"]*)"', text)
        urls = text.count(URL)
        if not (v or s or urls):
            continue
        rel = os.path.relpath(path, tree)
        through_pin = text.count(URL + "${UV_VERSION}/$f")
        if not len(v) == len(s) == urls == through_pin == text.count(TARBALL):
            problems.append(f"{rel}: {urls} download(s), {through_pin} through ${{UV_VERSION}}, "
                            f"{text.count(TARBALL)} of the linux tarball, {len(v)} UV_VERSION, {len(s)} UV_SHA256")
        bad = [x for x in s if not re.fullmatch(r"[0-9a-f]{64}", x)]
        if bad:
            problems.append(f"{rel}: UV_SHA256 is not a sha256: {bad[0]!r}")
        versions.update(v); shas.update(s); copies += len(v)
        print(f"        {rel}: {len(v)}", file=sys.stderr)
if copies == 0:
    problems.append("no uv pin found")
if len(versions) > 1:
    problems.append("versions disagree: " + ", ".join(sorted(versions)))
if len(shas) > 1:
    problems.append("checksums disagree: " + ", ".join(sorted(shas)))
if problems:
    print("; ".join(problems))
    sys.exit(1)
print(versions.pop(), shas.pop(), copies)
PY
pins() { python3 "$work/pins.py" "$1"; }

# copy <dir> <file> <version> <sha>: one install step, in the shape the workflows use.
A="1111111111111111111111111111111111111111111111111111111111111111"
B="2222222222222222222222222222222222222222222222222222222222222222"
copy() {
  mkdir -p "$(dirname "$1/$2")"
  cat >>"$1/$2" <<EOF
          UV_VERSION: "$3"
          UV_SHA256: "$4"
          f="$tarball"
          curl -o "\$d/\$f" "https://github.com/astral-sh/uv/releases/download/\${UV_VERSION}/\$f"
EOF
}

# The release's checksum, read over the network (#1377). checksum <version> <sha>
# [<base URL>]: PASS when the release publishes <sha>; FAIL when it publishes
# another, or when there is no such release (a 404), everywhere. When it cannot
# be read for the network's reasons after the retries, the reason is said: on a
# pull request (GITHUB_EVENT_NAME pull_request or pull_request_target, the
# release pull request included) it is not verified, as a warning annotation,
# and the job goes on; on the push to main that a merge makes, and on a local
# run, it is a FAIL. scripts/make-release.sh does not run this test: the push
# to main is where an unverified pin turns red before a release.
release_base="${UV_PIN_RELEASE_BASE:-https://github.com/astral-sh/uv/releases/download}"
checksum() {
  local v="$1" want="$2" base="${3:-$release_base}" got="" err why out
  err="$work/curl.err"; : > "$err"; out="$work/checksum.txt"; rm -f "$out"
  # To a file, not a pipe: curl resets a file between its retries, while a
  # pipe keeps what an attempt cut short had sent (#1380 review). The file is
  # read only after a download that succeeded, its first line's first field.
  if curl -fsSL --retry "${UV_PIN_RETRIES:-5}" --retry-all-errors --retry-delay 5 --max-time 60 \
      -o "$out" "$base/$v/$tarball.sha256" 2>"$err"; then
    got="$(awk 'NR == 1 { print $1 }' "$out")"
  fi
  why="$(tail -1 "$err" | tr -d '\r')"; why="${why:-an empty answer}"
  if [ -n "$got" ] && [ "$got" = "$want" ]; then ok "the checksum is the one uv $v's release publishes for $tarball"
  elif [ -n "$got" ]; then bad "uv $v's release publishes $got for $tarball; the pin says $want"
  elif grep -q 'error: 404' "$err"; then bad "uv $v has no release with $tarball.sha256 ($why): the pin names a version that does not exist"
  else
    case "${GITHUB_EVENT_NAME:-}" in
      pull_request|pull_request_target)
        echo "::warning title=uv pin not verified::uv $v's checksum could not be read from its release ($why); the push to main checks it again"
        echo "  SKIP  uv $v's checksum not verified: its release could not be read ($why); a pull request goes on, the push to main and a local run fail" ;;
      *) bad "could not read uv $v's checksum from its release ($why); cannot verify" ;;
    esac
  fi
}
# The three answers, against a release served from a folder (file://), before the real one.
mkdir -p "$work/release/9.9.9"; printf '%s  %s\n' "$(printf 'a%.0s' $(seq 64))" "$tarball" > "$work/release/9.9.9/$tarball.sha256"
# The retries are for the network; a folder answers at once (UV_PIN_RETRIES=0).
# The job's own GITHUB_EVENT_NAME is not the cases': each case sets its own.
cases_out="$(pass=0; fail=0; export UV_PIN_RETRIES=0; unset GITHUB_EVENT_NAME
  checksum 9.9.9 "$(printf 'a%.0s' $(seq 64))" "file://$work/release"
  checksum 9.9.9 "$(printf 'b%.0s' $(seq 64))" "file://$work/release"
  GITHUB_EVENT_NAME=pull_request checksum 9.9.9 "$(printf 'b%.0s' $(seq 64))" "file://$work/release"
  GITHUB_EVENT_NAME=pull_request checksum 8.8.8 x "file://$work/release"
  GITHUB_EVENT_NAME=push checksum 8.8.8 x "file://$work/release"
  checksum 8.8.8 x "file://$work/release"
  # A release that does not exist (a 404) fails on a pull request too.
  mkdir -p "$work/curl404"; printf '#!/bin/sh\necho "curl: (56) The requested URL returned error: 404" >&2\nexit 56\n' > "$work/curl404/curl"
  chmod +x "$work/curl404/curl"
  PATH="$work/curl404:$PATH" GITHUB_EVENT_NAME=pull_request checksum 0.0.999 x
  echo "counts $pass $fail")"
expect() { grep -qF -- "$2" <<<"$(sed -n "${1}p" <<<"$cases_out")"; }
if expect 1 "PASS  the checksum is the one uv 9.9.9's release publishes" \
   && expect 2 "FAIL  uv 9.9.9's release publishes" && expect 3 "FAIL  uv 9.9.9's release publishes" \
   && expect 4 "::warning title=uv pin not verified::uv 8.8.8's checksum could not be read from its release (curl:" \
   && expect 5 "SKIP  uv 8.8.8's checksum not verified: its release could not be read (curl:" \
   && expect 6 "FAIL  could not read uv 8.8.8's checksum from its release (curl:" \
   && expect 7 "FAIL  could not read uv 8.8.8's checksum" \
   && expect 8 "FAIL  uv 0.0.999 has no release with $tarball.sha256 (curl: (56) The requested URL returned error: 404)" \
   && expect 9 "counts 1 5"
then ok "the checksum: a match passes; a mismatch or a missing release fails, on a pull request too; an unread release is a warning and not verified on a pull request, with curl's reason, and fails on a push and locally"
else bad "the checksum's verdicts:"; sed 's/^/        /' <<<"$cases_out"; fi

# Must not pass.
t="$work/same"; copy "$t" a.yml 1.2.3 "$A"; copy "$t" a.yml 1.2.3 "$A"; copy "$t" 'b/{% if x %}c.yml{% endif %}' 1.2.3 "$A"
if out="$(pins "$t" 2>/dev/null)" && [ "$out" = "1.2.3 $A 3" ]; then ok "three copies of one pin read as one, whatever the file is called"
else bad "three copies of one pin: $out"; fi

t="$work/version"; copy "$t" a.yml 1.2.3 "$A"; copy "$t" b.yml 1.2.4 "$A"
if out="$(pins "$t" 2>/dev/null)"; then bad "two versions pass: $out"; else ok "two versions fail ($out)"; fi

t="$work/sum"; copy "$t" a.yml 1.2.3 "$A"; copy "$t" b.yml 1.2.3 "$B"
if out="$(pins "$t" 2>/dev/null)"; then bad "two checksums pass: $out"; else ok "two checksums fail ($out)"; fi

t="$work/short"; copy "$t" a.yml 1.2.3 "abc"
if out="$(pins "$t" 2>/dev/null)"; then bad "a checksum that is no sha256 passes: $out"; else ok "a checksum that is no sha256 fails ($out)"; fi

t="$work/hardcoded"; copy "$t" a.yml 1.2.3 "$A"
printf '%s\n' 'curl -o x https://github.com/astral-sh/uv/releases/download/9.9.9/uv.tar.gz' >>"$t/a.yml"
if out="$(pins "$t" 2>/dev/null)"; then bad "a download past the pin passes: $out"; else ok "a download past the pin fails ($out)"; fi

t="$work/nosum"; mkdir -p "$t"; printf '          UV_VERSION: "1.2.3"\n' >"$t/a.yml"
if out="$(pins "$t" 2>/dev/null)"; then bad "a version with no checksum passes: $out"; else ok "a version with no checksum fails ($out)"; fi

t="$work/none"; mkdir -p "$t"; printf 'nothing here\n' >"$t/a.yml"
if out="$(pins "$t" 2>/dev/null)"; then bad "a tree with no pin passes: $out"; else ok "a tree with no pin fails ($out)"; fi

t="$work/skipped"; copy "$t" a.yml 1.2.3 "$A"; copy "$t" tests/fixture.yml 0.0.1 "$B"
printf 'UV_VERSION: "0.0.1"\n' >"$t/notes.md"
if out="$(pins "$t" 2>/dev/null)" && [ "$out" = "1.2.3 $A 1" ]; then ok "fixtures under tests/ and Markdown are not pins"
else bad "fixtures under tests/ and Markdown: $out"; fi

# The real files.
echo "  plinth's copies:"
if here="$(pins "$root")"; then
  read -r version sha copies <<<"$here"
  ok "plinth's $copies copies name uv $version"
else
  version=""; bad "plinth's copies are not one pin: $here"
fi

[ -z "$version" ] || checksum "$version" "$sha"

if template_checkout "$work"; then
  echo "  the template's copies at $template_at:"
  if there="$(pins "$template_dir")"; then
    if [ -n "$version" ] && [ "${there% *}" = "$version $sha" ]; then ok "the template at $template_at names the same pin (${there##* } copies)"
    else bad "the template at $template_at pins ${there% *}; plinth pins ${version:-nothing agreed}. Raise the template's first, release it, then raise plinth's and template_ref in one pull request"; fi
  else
    bad "the template's copies at $template_at are not one pin: $there"
  fi
else
  bad "no checkout of the template: $template_error"
fi

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
