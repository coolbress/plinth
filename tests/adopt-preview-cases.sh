#!/usr/bin/env bash
# scripts/adopt-preview.sh (#1106): the preview of adopting plinth's template on a
# repository plinth did not make. No network: uv and uvx are mocked, and the
# mocked copier writes a small render. Each case reads what the preview says and
# that the repository is left as it was.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "adopt-preview-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
# uv export writes copier's pins; uvx stands in for copier and renders a few files
# into its last argument. Each call is logged, so a case can see none was made.
cat > "$work/bin/uv" <<'MOCK'
#!/usr/bin/env bash
echo "uv $*" >> "$MOCK_LOG"
while [ $# -gt 0 ]; do [ "$1" = -o ] && { printf 'copier==9.19.1\n' > "$2"; exit 0; }; shift; done
MOCK
cat > "$work/bin/uvx" <<'MOCK'
#!/usr/bin/env bash
echo "uvx $*" >> "$MOCK_LOG"
[ -z "${MOCK_COPIER_FAIL:-}" ] || { echo "copier: could not fetch the template" >&2; exit 1; }
out="${*: -1}"; mkdir -p "$out/.github/workflows" "$out/.git"
for f in README.md AGENTS.md pyproject.toml uv.lock .github/workflows/ci.yml .copier-answers.yml; do echo x > "$out/$f"; done
[ -z "${MOCK_BINARY:-}" ] || printf 'a\0b' > "$out/logo.bin"
ln -s AGENTS.md "$out/CLAUDE.md"   # the template renders CLAUDE.md as a symlink (_preserve_symlinks)
MOCK
chmod +x "$work/bin/uv" "$work/bin/uvx"
export PATH="$work/bin:$PATH" MOCK_LOG="$work/calls"

pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$work/out"; }

# A repository plinth did not make: its own README and two workflows of its own.
repo="$work/project"; mkdir -p "$repo/.github/workflows" "$repo/src"
printf '# mine\nmore\nx\n' > "$repo/README.md"; echo x > "$repo/src/app.py"
echo x > "$repo/.github/workflows/build.yml"; echo x > "$repo/.github/workflows/ci.yml"
printf 'uv.lock\n' > "$repo/.gitignore"
git -C "$repo" init -q && git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm init
echo local > "$repo/uv.lock"   # ignored, so not the repository's: the template's is new
before="$(cd "$repo" && find . -path ./.git -prune -o -type f -print | sort | xargs cksum)"

run() { : > "$MOCK_LOG"; "$root/scripts/adopt-preview.sh" "$@" > "$work/out" 2>&1; }

run --archetype cli --root "$repo"; rc=$?
if [ "$rc" = 0 ] && grep -qxF "  new      AGENTS.md" "$work/out" && grep -qxF "  new      pyproject.toml" "$work/out" \
   && grep -qxF "  there    README.md  (the repository has it: left untouched; the template's differs: +0 -2 lines)" "$work/out" \
   && grep -qxF "  there    .github/workflows/ci.yml  (the repository has it: left untouched; the same as the template's)" "$work/out" \
   && grep -qxF "  new      CLAUDE.md" "$work/out" && grep -qxF "  new      uv.lock" "$work/out" \
   && ! grep -qF ".copier-answers.yml" "$work/out"; then
  ok "a clean tree: each rendered path, a symlink too, is new or tracked here (left untouched, compared with the template's: lines it adds and removes, or the same); an ignored local file is not the repository's"
else bad "clean tree (exit $rc)"; fi
if grep -qxF "  leftover .github/workflows/build.yml  (a workflow the template does not render; the repository's own ci.yml stays)" "$work/out"; then
  ok "the repository's own workflow the template does not render is a leftover candidate; its own ci.yml stays"
else bad "leftover workflow"; fi
# A binary file both have; and a repository setting that would change a diff (an external diff
# conversion, here one that writes a file) reaches no comparison.
cp "$work/out" "$work/out.main"; bin="$work/project-bin"; cp -R "$repo" "$bin"; printf 'a\0c' > "$bin/logo.bin"
printf '*.md diff=evil\n' > "$bin/.gitattributes"; git -C "$bin" config diff.evil.textconv "touch $work/evil-ran; cat"
git -C "$bin" add -A && git -C "$bin" -c user.name=t -c user.email=t@t commit -qm bin
: > "$MOCK_LOG"; MOCK_BINARY=1 "$root/scripts/adopt-preview.sh" --archetype cli --root "$bin" > "$work/out" 2>&1
grep -qxF "  there    logo.bin  (the repository has it: left untouched; the template's differs: binary)" "$work/out" \
  && grep -qxF "  there    README.md  (the repository has it: left untouched; the template's differs: +0 -2 lines)" "$work/out" && [ ! -e "$work/evil-ran" ] \
  && ok "a binary file compared as binary; the repository's text conversion not run, its counts as without it" || bad "binary and diff driver"
# A file both have that differs in its mode only (the executable bit), not counted as +0 -0 lines.
mode="$work/project-mode"; cp -R "$repo" "$mode"; echo x > "$mode/AGENTS.md"; chmod +x "$mode/AGENTS.md"
git -C "$mode" add -A && git -C "$mode" -c user.name=t -c user.email=t@t commit -qm mode
"$root/scripts/adopt-preview.sh" --archetype cli --root "$mode" > "$work/out" 2>&1
grep -qxF "  there    AGENTS.md  (the repository has it: left untouched; the template's differs: file mode only)" "$work/out" \
  && ok "a file differing in its mode only: said so, not +0 -0 lines" || bad "mode only"
cp "$work/out.main" "$work/out"
grep -qE '^-- new 4 · already there 2 · leftover candidates 1; your code and tests: 0 lines changed' "$work/out" \
  && ok "one summary line: new, already there, leftover candidates" || bad "summary line"
grep -qF -- "--archetype" "$work/out" && bad "the archetype flag leaked into the output" || :
grep -qF -- "--data archetype=cli" "$MOCK_LOG" && grep -qF -- "--data project_name=preview-project" "$MOCK_LOG" && grep -qF -- "--vcs-ref $(sed -nE 's/^template_sha="([0-9a-f]{40})"$/\1/p' "$root/scripts/new-project.sh")" "$MOCK_LOG" \
  && ok "the render is the door's: the confirmed archetype, the template at new-project.sh's pin" || bad "render arguments"
after="$(cd "$repo" && find . -path ./.git -prune -o -type f -print | sort | xargs cksum)"
[ "$before" = "$after" ] && [ -z "$(git -C "$repo" status --porcelain)" ] && ok "nothing in the repository changed" || bad "the repository changed"
left=("${TMPDIR:-/tmp}"/plinth-adopt-preview.*)
if [ -e "${left[0]}" ]; then bad "a temporary render was left behind: ${left[*]}"; else ok "the temporary render is removed"; fi

# With no ci.yml of its own, the template's would be added: it may take the leftover's role.
git -C "$repo" rm -q .github/workflows/ci.yml && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm no-ci
run --archetype cli --root "$repo"
grep -qxF "  leftover .github/workflows/build.yml  (a workflow the template does not render; ci.yml may take its role)" "$work/out" \
  && ok "no ci.yml of its own: the template's ci.yml may take the leftover's role" || bad "leftover wording without ci.yml"
# A file marked skip-worktree hides its state: not verified, nothing rendered.
git -C "$repo" update-index --skip-worktree README.md
run --archetype cli --root "$repo"; rc=$?
[ "$rc" = 1 ] && grep -qF "1 files are marked assume-unchanged or skip-worktree" "$work/out" && ! grep -q '^uvx' "$MOCK_LOG" \
  && ok "a skip-worktree file stops it without rendering" || bad "skip-worktree (exit $rc)"
git -C "$repo" update-index --no-skip-worktree README.md
# A dirty working tree: stop before rendering.
echo change >> "$repo/src/app.py"
run --archetype cli --root "$repo"; rc=$?
if [ "$rc" = 1 ] && grep -qF "the working tree has changes (1 paths); commit or set them aside first" "$work/out" && ! grep -q '^uvx' "$MOCK_LOG"; then
  ok "a dirty working tree stops it without rendering (copier never runs)"
else bad "dirty tree (exit $rc)"; fi
git -C "$repo" checkout -q -- src/app.py
echo new > "$repo/untracked.txt"
run --archetype cli --root "$repo"; rc=$?
[ "$rc" = 1 ] && ! grep -q '^uvx' "$MOCK_LOG" && ok "an untracked file counts as a change too" || bad "untracked (exit $rc)"
rm -f "$repo/untracked.txt"

# A filter driver the repository configures is never run (#1278).
git -C "$repo" config filter.evil.clean "touch $work/ran-filter"
printf '*.py filter=evil\n' > "$repo/.gitattributes"; git -C "$repo" add .gitattributes
git -C "$repo" -c user.name=t -c user.email=t@t -c filter.evil.clean=cat commit -qm attrs
rm -f "$work/ran-filter"; touch "$repo/src/app.py"
git -C "$repo" status --porcelain >/dev/null 2>&1; [ -e "$work/ran-filter" ] || bad "the fixture's filter does not run under plain git status, so this case tests nothing"
rm -f "$work/ran-filter"; sleep 1; touch "$repo/src/app.py"
run --archetype cli --root "$repo"
[ ! -e "$work/ran-filter" ] && ok "the repository's filter driver is not run" || bad "the filter ran"
git -C "$repo" config --unset filter.evil.clean

# The answers the render takes, and a render kept for adopt-apply.sh.
run --archetype cli --root "$repo" --name my-proj --owner someone --license Apache-2.0 --keep "$work/kept"; rc=$?
[ "$rc" = 0 ] && grep -qF -- "--data project_name=my-proj --data owner=someone --data license=Apache-2.0" "$MOCK_LOG" \
  && [ -e "$work/kept/AGENTS.md" ] && [ -L "$work/kept/CLAUDE.md" ] && [ ! -e "$work/kept/.git" ] \
  && grep -qE "^-- preview: plinth-template [0-9a-f]{7}, archetype cli, against project, answers name=my-proj owner=someone license=Apache-2.0 \(nothing written\)$" "$work/out" \
  && ok "--name, --owner and --license reach the render; --keep leaves it, without its .git" || bad "answers and --keep (exit $rc)"
run --archetype cli --root "$repo" --keep "$work/kept"; rc=$?
[ "$rc" = 2 ] && grep -qF "already exists; nothing rendered" "$work/out" && ! grep -q '^uvx' "$MOCK_LOG" \
  && ok "--keep naming a folder that exists: nothing rendered" || bad "--keep existing (exit $rc)"
run --archetype cli --root "$repo" --name '../x'; rc=$?
[ "$rc" = 2 ] && ! grep -q '^uvx' "$MOCK_LOG" && ok "a --name not in the template's form: nothing rendered" || bad "bad --name (exit $rc)"

MOCK_COPIER_FAIL=1 run --archetype cli --root "$repo"; rc=$?
[ "$rc" = 1 ] && grep -qF "copier could not render the template (copier: could not fetch the template); nothing compared" "$work/out" \
  && ok "copier failing: said, and nothing compared" || bad "copier fail (exit $rc)"
run --archetype nope --root "$repo"; [ $? = 2 ] && ok "an archetype that does not exist: usage, exit 2" || bad "bad archetype"
run --archetype cli --root "$work"; [ $? = 1 ] && grep -qF "is not a git checkout" "$work/out" && ok "a folder that is no checkout: said, nothing rendered" || bad "not a checkout"

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
