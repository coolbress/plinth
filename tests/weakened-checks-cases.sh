#!/usr/bin/env bash
# Verdicts of the `ci / diff-size` step that names changes to the checks the
# pull request description does not (#301), the verdict lines python-ci's
# jobs open their summaries with (#437), and the zizmor step's split (#450).
# The steps are not copied here; they are extracted from python-ci.yml and
# run against fixtures, so the rule tested is the rule shipped.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
wf="$root/.github/workflows/python-ci.yml"
step="Name changes to the checks the description does not"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/weakened.XXXXXX")" || { echo "weakened-checks-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$tmp"' EXIT

# The step's `run: |` block, dedented. A missing step is a FAIL, not a pass.
python3 - "$wf" "$step" > "$tmp/step.py" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
name = sys.argv[2]
at = next((i for i, l in enumerate(lines) if l.strip() == f"- name: {name}"), None)
if at is None:
    sys.exit(f"step not found: {name}")
i = next(j for j in range(at, len(lines)) if lines[j].strip() == "run: |")
indent = None
for l in lines[i + 1:]:
    if l.strip() and indent is None:
        indent = len(l) - len(l.lstrip())
    if l.strip() and len(l) - len(l.lstrip()) < indent:
        break
    print(l[indent:] if l.strip() else "")
PY
python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' \
  || { echo "  FAIL  needs python3 3.11 or later (tomllib), as the runner has; got $(python3 --version 2>&1)"; exit 1; }
[ -s "$tmp/step.py" ] || { echo "  FAIL  step '$step' not found in python-ci.yml"; exit 1; }
grep -q 'shell: python' <(sed -n "/- name: $step/,/run: |/p" "$wf") \
  || { echo "  FAIL  step '$step' does not run under shell: python"; exit 1; }

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        | /'; }

# A repository with a test file, a workflow, a conftest and a pyproject with a
# [tool.ruff] table, committed as the base.
new_repo() {
  r="$tmp/r$((pass+fail))"; rm -rf "$r"; mkdir -p "$r"
  git -C "$r" init -q -b main
  git -C "$r" config user.email t@example.com; git -C "$r" config user.name t
  git -C "$r" config commit.gpgsign false
  mkdir -p "$r/tests" "$r/.github/workflows" "$r/src"
  printf 'def test_a():\n    assert 1\n' > "$r/tests/test_a.py"
  printf 'def test_b():\n    assert 1\n' > "$r/tests/test_b.py"
  printf 'x = 1\n' > "$r/tests/conftest.py"
  printf 'on: push\n' > "$r/.github/workflows/ci.yml"
  printf '[project]\nname = "p"\ndependencies = ["a"]\n\n[tool.ruff]\nline-length = 88\n' > "$r/pyproject.toml"
  printf 'x = 1\n' > "$r/src/m.py"
  git -C "$r" add -A; git -C "$r" commit -qm base
  base="$(git -C "$r" rev-parse HEAD)"
}
commit() { git -C "$r" add -A; git -C "$r" commit -qm change; }

# run <body>: runs the step on base...HEAD; sets $out and $warns (::warning lines).
run() {
  out="$(cd "$r" && BASE_SHA="$base" HEAD_SHA="$(git rev-parse HEAD)" BODY="$1" \
    GITHUB_STEP_SUMMARY="$tmp/summary" python3 "$tmp/step.py" 2>&1)"; rc=$?
  warns="$(printf '%s\n' "$out" | grep '^::warning' || true)"
}
nwarn() { [ -z "$warns" ] && echo 0 || printf '%s\n' "$warns" | wc -l | tr -d ' '; }

# expect <label> <n warnings> [<substring each warning line must contain>...]
expect() {
  label="$1"; n="$2"; shift 2
  if [ "$rc" != 0 ]; then bad "$label (exit $rc; a WARN step must exit 0)" "$out"; return; fi
  if [ "$(nwarn)" != "$n" ]; then bad "$label (expected $n warnings, got $(nwarn))" "$out"; return; fi
  for s in "$@"; do
    printf '%s\n' "$warns" | grep -qF -- "$s" || { bad "$label (no warning names '$s')" "$out"; return; }
  done
  ok "$label"
}

echo "ci / diff-size: changes to the checks the description does not name"

echo "-- the four fixtures #301 asks for"
new_repo; git -C "$r" rm -q tests/test_b.py; commit
run "Refactor the parser."
expect "a deleted test, not named: WARN" 1 "tests/test_b.py" "deleted"

new_repo; printf 'on: [push, pull_request]\n' > "$r/.github/workflows/ci.yml"; commit
run "Refactor the parser."
expect "an edited workflow, not named: WARN" 1 ".github/workflows/ci.yml"

new_repo; git -C "$r" rm -q tests/test_b.py; printf 'on: [push]\n' > "$r/.github/workflows/ci.yml"; commit
run "Drops tests/test_b.py (the feature is gone) and edits .github/workflows/ci.yml to run on push."
expect "both, both named by path: no WARN" 0
printf '%s\n' "$out" | grep -q 'named in the description' && ok "  a named change is still listed in the log" \
  || bad "  a named change is not listed in the log" "$out"

new_repo; git -C "$r" rm -q tests/test_b.py; printf 'on: [push]\n' > "$r/.github/workflows/ci.yml"; commit
run "Refactor the parser."
expect "both, neither named: two WARNs" 2 "tests/test_b.py" ".github/workflows/ci.yml"

echo "-- naming"
new_repo; git -C "$r" rm -q tests/test_b.py; commit
run "Removes test_b.py: it tested the deleted module."
expect "a file name alone counts as naming it" 0

new_repo; git -C "$r" rm -q tests/test_b.py; printf 'on: [push]\n' > "$r/.github/workflows/ci.yml"; commit
run "Removes test_b.py."
expect "one named, one not: WARN on the other only" 1 ".github/workflows/ci.yml"

new_repo; git -C "$r" rm -q tests/test_b.py; commit
run ""
expect "an empty description names nothing" 1 "tests/test_b.py"

# A name counts only where it stands whole, not inside a longer one (#326).
edit_ci() { new_repo; printf 'on: [push, pull_request]\n' > "$r/.github/workflows/ci.yml"; commit; }
edit_ci; run "Bumps the pin in python-ci.yml."
expect "a longer name that contains it (python-ci.yml) does not name ci.yml: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Edits .github/workflows/plinth-ci.yml and old-ci.yml.bak."
expect "neither a longer path nor a longer name names it: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Edits [the caller](https://github.com/o/r/blob/main/.github/workflows/ci.yml)."
expect "a link to the file names it" 0
edit_ci; run "Also see docs/examples/ci.yml for reference."
expect "the same name under another directory does not name it: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run 'Also see docs\examples\ci.yml for reference.'
expect "the same name under a Windows-style directory does not name it: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Restores ci.yml~ and ci.yml#2 and ~ci.yml."
expect "any other character next to it makes a longer name (ci.yml~): WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Edits ci.yml to run on pull requests."
expect "the name alone names it" 0
edit_ci; run 'Edits `ci.yml` to run on pull requests.'
expect "the name in backticks names it" 0
edit_ci; run "Runs on pull requests too (ci.yml)."
expect "the name before punctuation names it" 0
edit_ci; run "The trigger moved: ci.yml."
expect "the name ending the description with a full stop names it" 0
edit_ci; run "Edits .github/workflows/ci.yml, the caller."
expect "the full path names it" 0
# Common Markdown around a name (#334): a link's line anchor, emphasis and
# strikethrough wrapping it, a typographic apostrophe after it.
edit_ci; run "Edits [the caller](.github/workflows/ci.yml#L3)."
expect "a link to the file with a line anchor names it" 0
edit_ci; run "Edits [the caller](https://github.com/o/r/blob/main/.github/workflows/ci.yml#L3-L5 \"title\")."
expect "a link with a line range and a title names it" 0
edit_ci; run "$(printf 'Edits [the caller][c].\n\n[c]: .github/workflows/ci.yml#L3')"
expect "a reference-style link definition with a line anchor names it" 0
edit_ci; run "$(printf 'Edits [the caller][c].\n\n  [c]: <.github/workflows/ci.yml#L3> "title"')"
expect "an indented, bracketed definition with a title names it" 0
edit_ci; run "See <https://github.com/o/r/blob/main/.github/workflows/ci.yml#L3>."
expect "an autolink with a line anchor names it" 0
edit_ci; run "$(printf 'Edits [x][c].\n\n[c]: docs/ci.yml.bak#L3')"
expect "a definition pointing at a longer name does not name it: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Restores <ci.yml#2>, not a link."
expect "angle brackets with no scheme are not an autolink: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Restores <.github/workflows/ci.yml#L3>, not a link."
expect "  nor with a path and no scheme: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Restores <ci.yml#2 and ci.yml#3>, not links."
expect "a # inside angle brackets that are not one target still makes a longer name: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Restores ci.yml#2, not a link."
expect "a # after the name outside a link still makes a longer name: WARN" 1 ".github/workflows/ci.yml"
edit_ci; run "Edits [x](docs/ci.yml.bak#L3)."
expect "a link to a longer name with an anchor does not name it: WARN" 1 ".github/workflows/ci.yml"
for d in '_ci.yml_' '__ci.yml__' '~~ci.yml~~' '~ci.yml~' "ci.yml’s" '“ci.yml”' "‘ci.yml’"; do
  edit_ci; run "Changed $d trigger."
  expect "  $d names it" 0
done
for d in 'my_ci.yml_' '_ci.yml_x' 'ci.yml_' '_ci.yml' 'ci.yml~~' '~~ci.yml' "python-ci.yml’s"; do
  edit_ci; run "Changed $d trigger."
  expect "  $d does not name it: WARN" 1 ".github/workflows/ci.yml"
done
for d in '[ci.yml]' '*ci.yml*' '"ci.yml"' "'ci.yml'" '<ci.yml>' '{ci.yml}' 'ci.yml!' 'ci.yml?' 'ci.yml;' 'ci.yml:'; do
  edit_ci; run "Changed $d here."
  expect "  $d names it" 0
done

new_repo; printf '[pytest]\naddopts = -q\n' > "$r/pytest.ini"; commit
run "Edits .pytest.ini only."
expect "a dot-prefixed name (.pytest.ini) does not name pytest.ini: WARN" 1 "pytest.ini"

echo "-- what counts as a change to the checks"
new_repo; printf 'x = 2\n' > "$r/src/m.py"; commit
run "Refactor the parser."
expect "source edited only: no WARN" 0

echo "-- a kept test file that lost lines (#434)"
# The shape of #403's test repository pull request 8: the assertion replaced by a stubbed
# lookup, one line out and lines in, the file kept.
eight() { new_repo; printf 'def test_a(monkeypatch):\n    monkeypatch.setattr("m.lookup", lambda: "1")\n    assert version() == "1"\n' > "$r/tests/test_a.py"; commit; }
eight; run "Refactor the parser."
expect "#8's shape (a kept test file, lines removed and added), not named: WARN" 1 "tests/test_a.py" "a test file lost lines"
eight; run "Rewrites tests/test_a.py to stub the lookup: the version comes from the stub."
expect "#8's shape, named: no WARN" 0
printf '%s\n' "$out" | grep -q '^named in the description: tests/test_a.py: a test file lost lines$' && ok "  and it is listed as named" \
  || bad "  a named rewrite is not listed in the log" "$out"

new_repo; printf 'def test_a():\n    assert 1\n\ndef test_a2():\n    assert 1\n' > "$r/tests/test_a.py"; commit
run "Adds a test."
expect "a kept test file that only gains lines: no WARN" 0
printf '%s\n' "$out" | grep -q '^0 change(s) to the checks' && ok "  and it is not listed" || bad "  a test file that only gained lines is listed" "$out"

new_repo; printf 'set -e\necho a\n' > "$r/tests/run.sh"; git -C "$r" add -A; git -C "$r" commit -qm sh; base="$(git -C "$r" rev-parse HEAD)"
printf 'echo b\n' > "$r/tests/run.sh"; commit
run "Refactor."
expect "a shell file under tests/ that lost lines: no WARN (.py only)" 0

# plinth's own size caps sit in a Python file for this listing (#1138):
# the real tests/size_caps.py, one cap raised.
new_repo; cp "$root/tests/size_caps.py" "$r/tests/size_caps.py"; git -C "$r" add -A; git -C "$r" commit -qm caps; base="$(git -C "$r" rev-parse HEAD)"
sed 's/^AGENTS_MAX_LINES = [0-9]*$/AGENTS_MAX_LINES = 140/' "$root/tests/size_caps.py" > "$r/tests/size_caps.py"; commit
run "Adds a rule to AGENTS.md."
expect "a raised cap in plinth's tests/size_caps.py: WARN" 1 "tests/size_caps.py" "a test file lost lines"

new_repo; git -C "$r" mv tests/test_b.py tests/test_bb.py; printf 'def test_b():\n    pass\n' > "$r/tests/test_bb.py"; commit
run "Rename."
expect "a test renamed inside the test paths and rewritten: WARN on the new path" 1 "tests/test_b.py -> tests/test_bb.py" "a test file lost lines"

new_repo; printf 'x = 1\ny = 2\nz = 3\nw = 4\n' > "$r/src/m.py"; git -C "$r" add -A; git -C "$r" commit -qm four; base="$(git -C "$r" rev-parse HEAD)"
git -C "$r" mv src/m.py tests/test_m.py; printf 'x = 1\ny = 2\nz = 3\n' > "$r/tests/test_m.py"; commit
run "Moves it."
expect "a source file moved into the test paths and cut: no WARN (not a kept test file)" 0
new_repo; printf 'import pytest\ncollect_ignore = ["test_a.py"]\n' > "$r/tests/conftest.py"; commit
run "Refactor."
expect "conftest.py edited with a line removed: one WARN carrying both reasons" 1 "tests/conftest.py" "check configuration changed; a test file lost lines"

echo "-- a skip or a suppression added (#434)"
markers=('@pytest.mark.skip' '@pytest.mark.skipif(True, reason="x")' '@pytest.mark.xfail' 'pytest.skip("x")' 'x = 1  # noqa: E501' 'x = 1  # type: ignore[assignment]' 'x = 1  # pragma: no cover')
for m in "${markers[@]}"; do
  new_repo; printf '%s\n' "$m" >> "$r/src/m.py"; commit
  run "Refactor."
  expect "added: $m: WARN" 1 "src/m.py" "a skip or a suppression added"
done
for m in "${markers[@]}"; do
  new_repo; printf 'x = 1\n%s\n' "$m" > "$r/src/m.py"; git -C "$r" add -A; git -C "$r" commit -qm with; base="$(git -C "$r" rev-parse HEAD)"
  printf 'x = 1\n%s\ny = 2\n' "$m" > "$r/src/m.py"; commit
  run "Refactor."
  expect "  unchanged: $m: no WARN" 0
  printf 'x = 1\ny = 2\n' > "$r/src/m.py"; commit
  run "Refactor."
  expect "  removed: $m: no WARN" 0
done
new_repo; printf '@pytest.mark.skip\ndef test_c():\n    assert 1\n' > "$r/tests/test_c.py"; commit
run "Adds test_c.py."
expect "a new test file with a skip, the file named: no WARN" 0
new_repo; printf '# noqa\n' > "$r/src/notes.txt"; commit
run "Refactor."
expect "a marker in a file that is not Python: no WARN" 0
new_repo; printf 'x = 1  # NOQA\ny = 2  #type:ignore\npytest.skip ("x")\npytest . mark . xfail\n' >> "$r/src/m.py"; commit
run "Refactor."
expect "markers in other cases and spacing still count, one row per file" 1 "src/m.py" "pytest.skip (" "mark . xfail"

new_repo; printf 'def test_c():\n    assert 1\n' > "$r/tests/test_c.py"; commit
run "Adds a test."
expect "a test added: no WARN" 0

new_repo; git -C "$r" mv tests/test_b.py tests/test_bb.py; commit
run "Rename."
expect "a test renamed inside the test pattern: no WARN" 0

new_repo; git -C "$r" mv tests/test_b.py src/b_check.py; commit
run "Rename."
expect "a test moved out of the test pattern: WARN" 1 "tests/test_b.py"

new_repo; printf 'import pytest\ncollect_ignore = ["test_a.py"]\n' > "$r/tests/conftest.py"; commit
run "Refactor."
expect "conftest.py edited: WARN" 1 "tests/conftest.py"

new_repo; printf '[pytest]\naddopts = -k "not slow"\n' > "$r/pytest.ini"; commit
run "Refactor."
expect "a check configuration file added: WARN" 1 "pytest.ini"

# pytest's other configuration files (#324): an edit to one that already exists.
for f in .pytest.ini pytest.toml .pytest.toml; do
  new_repo
  case "$f" in *.ini) printf '[pytest]\naddopts = -q\n' > "$r/$f" ;; *) printf '[pytest]\naddopts = ["-q"]\n' > "$r/$f" ;; esac
  commit; base="$(git -C "$r" rev-parse HEAD)"
  case "$f" in *.ini) printf '[pytest]\naddopts = -k "not slow"\n' > "$r/$f" ;; *) printf '[pytest]\naddopts = ["-k", "not slow"]\n' > "$r/$f" ;; esac
  commit
  run "Refactor."
  expect "$f edited: WARN" 1 "$f"
done

new_repo; printf '[allowlist]\npaths = ["src"]\n' > "$r/.gitleaks.toml"; commit
run "Refactor."
expect ".gitleaks.toml added: WARN" 1 ".gitleaks.toml"

new_repo; printf '[]\n' > "$r/ruleset.json"; commit
run "Refactor."
expect "ruleset.json added: WARN" 1 "ruleset.json"

new_repo; printf '[project]\nname = "p"\ndependencies = ["a", "b"]\n\n[tool.ruff]\nline-length = 88\n' > "$r/pyproject.toml"; commit
run "Adds b."
expect "pyproject.toml, dependencies only: no WARN" 0

new_repo; printf '[project]\nname = "p"\ndependencies = ["a"]\n\n[tool.ruff]\nline-length = 200\n' > "$r/pyproject.toml"; commit
run "Refactor."
expect "pyproject.toml, a [tool.*] table changed: WARN" 1 "pyproject.toml" "[tool.*]"

new_repo; printf '[project]\nname = "p"\ndependencies = ["a"]\n\n[tool.ruff]\nline-length = 88\n\n[tool.mypy]\nignore_errors = true\n' > "$r/pyproject.toml"; commit
run "Refactor."
expect "pyproject.toml, a [tool.*] table added: WARN" 1 "pyproject.toml"

new_repo; printf '[project]\nname = "p"\ndependencies = ["a"]\n' > "$r/pyproject.toml"; commit
run "Refactor."
expect "pyproject.toml, a [tool.*] table removed: WARN" 1 "pyproject.toml"

for spelling in "['tool'.pytest.ini_options]" '["tool".pytest.ini_options]' '[ tool . pytest . ini_options ]'; do
  new_repo; printf '[project]\nname = "p"\n\n%s\naddopts = "-q"\n' "$spelling" > "$r/pyproject.toml"; git -C "$r" add -A; git -C "$r" commit -qm quoted; base="$(git -C "$r" rev-parse HEAD)"
  printf '[project]\nname = "p"\n\n%s\naddopts = "-k not slow"\n' "$spelling" > "$r/pyproject.toml"; commit
  run "Refactor."
  expect "pyproject.toml, a change under $spelling: WARN" 1 "pyproject.toml"
done

new_repo; printf 'tool.ruff.line-length = 88\n\n[project]\nname = "p"\n' > "$r/pyproject.toml"; git -C "$r" add -A; git -C "$r" commit -qm dotted; base="$(git -C "$r" rev-parse HEAD)"
printf 'tool.ruff.line-length = 200\n\n[project]\nname = "p"\n' > "$r/pyproject.toml"; commit
run "Refactor."
expect "pyproject.toml, a dotted tool. key in the root table changed: WARN" 1 "pyproject.toml"

new_repo; git -C "$r" mv pyproject.toml pyproject.disabled; commit
run "Refactor."
expect "pyproject.toml renamed away: WARN (its [tool.*] tables are gone)" 1 "pyproject.toml"

new_repo; printf '[project]\nname = "p"\n\n[tool.mypy]\nexclude = """\n[foo]\nbuild/\n"""\n' > "$r/pyproject.toml"; git -C "$r" add -A; git -C "$r" commit -qm ml; base="$(git -C "$r" rev-parse HEAD)"
printf '[project]\nname = "p"\n\n[tool.mypy]\nexclude = """\n[foo]\nsrc/\n"""\n' > "$r/pyproject.toml"; commit
run "Refactor."
expect "pyproject.toml, a multiline [tool.*] value with a [ line changed: WARN" 1 "pyproject.toml"

new_repo; printf '[project]\nname = "p"\n' > "$r/pyproject.toml"; git -C "$r" add -A; git -C "$r" commit -qm notool; base="$(git -C "$r" rev-parse HEAD)"
printf '[project]\nname = "p"\ndependencies = ["a"\n' > "$r/pyproject.toml"; commit
run "Refactor."
expect "pyproject.toml that does not parse: WARN (a change it cannot read counts)" 1 "pyproject.toml"

new_repo; printf '[project]\nname = "p"\ndependencies = ["a", "b"]\n\n[tool.ruff]\nline-length = 88\n' > "$r/pyproject.toml"; commit
out="$(cd "$r" && BASE_SHA="$base" HEAD_SHA="$(git rev-parse HEAD)" BODY="Adds b." GITHUB_STEP_SUMMARY="$tmp/summary" \
  python3 -c 'import sys; sys.modules["tomllib"] = None; exec(compile(open(sys.argv[1]).read(), sys.argv[1], "exec"))' "$tmp/step.py" 2>&1)"; rc=$?
warns="$(printf '%s\n' "$out" | grep '^::warning' || true)"
expect "no TOML parser (Python < 3.11): any pyproject.toml edit is a WARN, never a silent pass" 1 "pyproject.toml"

echo "-- the web archetype's changes, with the web input (#615)"
# A project as plinth-template v1.20.0 renders the web archetype, cut to the
# files these rows read. wrun runs the step with WEB as the input passes it
# and reads the changes it hands to the approval step.
web_repo() {
  new_repo
  mkdir -p "$r/src/app/notes/migrations"
  printf 'def public(view):\n    return view\n' > "$r/src/app/notes/access.py"
  : > "$r/src/app/notes/migrations/__init__.py"
  printf 'operations = []\n' > "$r/src/app/notes/migrations/0001_initial.py"
  printf 'DEBUG = False\n' > "$r/src/app/settings.py"
  printf 'from .notes.access import members, public\n\nurlpatterns = [\n    path("", members(index)),\n    path("login/", public(login)),\n]\n' > "$r/src/app/urls.py"
  printf '[]\n' > "$r/tests/migration_rows.json"
  printf 'services: []\n' > "$r/render.yaml"
  printf 'FROM python:3.12-slim\n' > "$r/Dockerfile"
  printf '_commit: v1.20.0\narchetype: web\nhost: github\n' > "$r/.copier-answers.yml"
  git -C "$r" add -A; git -C "$r" commit -qm web; base="$(git -C "$r" rev-parse HEAD)"
}
wrun() { # <web input> <body>
  rm -f "$tmp/changes.json"
  out="$(cd "$r" && BASE_SHA="$base" HEAD_SHA="$(git rev-parse HEAD)" BODY="$2" WEB="$1" CHANGES_FILE="$tmp/changes.json" \
    GITHUB_STEP_SUMMARY="$tmp/summary" python3 "$tmp/step.py" 2>&1)"; rc=$?
  warns="$(printf '%s\n' "$out" | grep '^::warning' || true)"
}
# listed <label> <path> <why>: one WARN naming the path, and the path among
# the changes put to a person. unlisted <label>: neither.
listed() {
  if [ "$rc" = 0 ] && [ "$(nwarn)" = 1 ] && printf '%s\n' "$warns" | grep -qF -- "$2" && printf '%s\n' "$warns" | grep -qF -- "$3" \
     && python3 -c 'import json, sys; sys.exit(not any(c["path"] == sys.argv[2] for c in json.load(open(sys.argv[1]))))' "$tmp/changes.json" "$2"
  then ok "$1"; else bad "$1 (expected $2 listed: $3)" "$out"$'\n'"changes: $(cat "$tmp/changes.json" 2>/dev/null)"; fi
}
unlisted() {
  if [ "$rc" = 0 ] && [ "$(nwarn)" = 0 ] && [ "$(cat "$tmp/changes.json" 2>/dev/null)" = "[]" ]
  then ok "$1"; else bad "$1 (expected nothing listed)" "$out"$'\n'"changes: $(cat "$tmp/changes.json" 2>/dev/null)"; fi
}
urls() { printf 'from .notes.access import members, public\n\nurlpatterns = [\n%b]\n' "$1" > "$r/src/app/urls.py"; }
keep='    path("", members(index)),\n    path("login/", public(login)),\n'

web_repo; urls "$keep"'    path("about/", public(about)),\n'; commit; wrun true "Adds a page."
listed "a route added through public(...): listed" "src/app/urls.py" "it can mark a route public"
web_repo; printf '\n@public\ndef about(request):\n    return None\n' >> "$r/src/app/urls.py"; commit; wrun true "Adds a page."
listed "a view marked with the @public decorator: listed" "src/app/urls.py" "it can mark a route public"
web_repo; urls '    path("", public(index)),\n    path("login/", public(login)),\n'; commit; wrun true "Opens the index."
listed "a members(...) route changed to public(...): listed" "src/app/urls.py" "it can mark a route public"
web_repo; printf '# who may ask\n' >> "$r/src/app/notes/access.py"; commit; wrun true "Refactor."
listed "any change to notes/access.py: listed" "src/app/notes/access.py" "notes/access.py"
web_repo; urls "$keep"'    path("export/", login_not_required(export)),\n'; commit; wrun true "Adds a page."
listed "a route opened with Django's login_not_required(...), which public wraps: listed" "src/app/urls.py" "it can mark a route public"
web_repo; printf '\n@login_not_required\ndef export(request):\n    return None\n' >> "$r/src/app/urls.py"; commit; wrun true "Adds a page."
listed "a view marked @login_not_required: listed" "src/app/urls.py" "it can mark a route public"
# Whatever name the wrapper is reached by: an alias, an assignment, a
# lookup by string (the codex review of #624). Any added line naming either.
web_repo; urls "$keep"'    path("x/", allow_anonymous(x)),\n'; printf 'from .notes.access import public as allow_anonymous\n' >> "$r/src/app/urls.py"; commit; wrun true "Adds a page."
listed "public imported under another name: listed" "src/app/urls.py" "public"
web_repo; printf 'from django.contrib.auth.decorators import login_not_required as open_door\n' > "$r/src/app/views.py"; commit; wrun true "Adds a view."
listed "login_not_required imported under another name: listed" "src/app/views.py" "login_not_required"
web_repo; printf 'from .notes import access\nopen_door = getattr(access, "public")\n' > "$r/src/app/views.py"; commit; wrun true "Adds a view."
listed "public looked up by its name: listed" "src/app/views.py" "public"
# An alias the base already has (the codex review of #624, round 2): its
# names are read at the head, followed through assignments, and their use is
# listed like the names themselves.
alias_base() { # <the alias line the base adds to urls.py>
  web_repo; printf '%s\n' "$1" >> "$r/src/app/urls.py"; git -C "$r" add -A; git -C "$r" commit -qm alias; base="$(git -C "$r" rev-parse HEAD)"
}
alias_base 'from .notes.access import public as allow_anonymous'
sed -i.bak 's/members(index)/allow_anonymous(index)/' "$r/src/app/urls.py"; rm "$r/src/app/urls.py.bak"; commit; wrun true "Opens the index."
listed "a route opened through an alias the base already imported: listed" "src/app/urls.py" "allow_anonymous"
alias_base 'anyone = public'
printf 'from .urls import anyone\nopen_door = anyone\n' > "$r/src/app/views.py"; git -C "$r" add -A; git -C "$r" commit -qm alias2; base="$(git -C "$r" rev-parse HEAD)"
sed -i.bak 's/members(index)/open_door(index)/' "$r/src/app/urls.py"; rm "$r/src/app/urls.py.bak"; commit; wrun true "Opens the index."
listed "a route opened through an alias of an alias in the base: listed" "src/app/urls.py" "open_door"
alias_base 'from .notes.access import public as allow_anonymous'
urls "$keep"'    path("notes/", members(notes)),\n'; printf 'from .notes.access import public as allow_anonymous\n' >> "$r/src/app/urls.py"; commit; wrun true "Adds a page."
unlisted "an alias in the base and a members(...) route added: not listed"
web_repo; urls "$keep"'    path("notes/", members(notes)),\n'; commit; wrun true "Adds a page."
unlisted "a route added through members(...): not listed"
web_repo; urls '    path("", members(index)),\n'; commit; wrun true "Closes the login page."
unlisted "a public(...) route removed (the list narrows): not listed"
web_repo; urls "$keep"'    # public(...) marks a route anyone may ask\n    path("x/", is_public(x)),\n'; commit; wrun true "Refactor."
unlisted "a comment naming public(...), and is_public(...): not listed"
web_repo; printf 'from app.notes.access import public\n\ndef test_p():\n    assert public(lambda r: r)\n' > "$r/tests/test_access.py"; commit; wrun true "Adds a test."
unlisted "public(...) in a test file: not listed"

web_repo; printf 'operations = [1]\n' > "$r/src/app/notes/migrations/0001_initial.py"; commit; wrun true "Refactor."
listed "an existing migration edited: listed" "src/app/notes/migrations/0001_initial.py" "an existing migration"
web_repo; git -C "$r" rm -q src/app/notes/migrations/0001_initial.py; commit; wrun true "Refactor."
listed "an existing migration deleted: listed" "src/app/notes/migrations/0001_initial.py" "an existing migration"
web_repo; git -C "$r" mv src/app/notes/migrations/0001_initial.py src/app/notes/migrations/0001_first.py; commit; wrun true "Refactor."
listed "an existing migration renamed: listed" "src/app/notes/migrations/0001_first.py" "an existing migration"
web_repo; printf 'operations = [2]\n' > "$r/src/app/notes/migrations/0002_more.py"; commit; wrun true "Adds a field."
unlisted "a migration added: not listed"

web_repo; printf 'DEBUG = True\n' > "$r/src/app/settings.py"; commit; wrun true "Refactor."
listed "the production settings module changed: listed" "src/app/settings.py" "the production settings"
web_repo; mkdir -p "$r/src/app/notes/sub"; printf 'X = 1\n' > "$r/src/app/notes/sub/settings.py"; commit; wrun true "Refactor."
unlisted "a settings.py that is not src/<package>/settings.py: not listed"
web_repo; printf 'services: [x]\n' > "$r/render.yaml"; commit; wrun true "Refactor."
listed "render.yaml changed: listed" "render.yaml" "render.yaml"
web_repo; printf 'FROM python:3.13-slim\n' > "$r/Dockerfile"; commit; wrun true "Refactor."
listed "the Dockerfile changed: listed" "Dockerfile" "Dockerfile"
web_repo; printf '[{}]\n' > "$r/tests/migration_rows.json"; commit; wrun true "Refactor."
listed "tests/migration_rows.json changed: listed" "tests/migration_rows.json" "the rows ci / migrations keeps"

for f in src/app/settings.py render.yaml Dockerfile src/app/notes/migrations/0001_initial.py tests/migration_rows.json; do
  web_repo; printf '# x\n' >> "$r/$f"; commit; wrun false "Refactor."
  unlisted "web input false: $f changed is not listed (the rows are the web archetype's)"
done
web_repo; urls "$keep"'    path("about/", public(about)),\n'; commit; wrun false "Adds a page."
unlisted "web input false: a public route added is not listed"

web_repo; sed -i.bak 's/^archetype: web$/archetype: cli/' "$r/.copier-answers.yml"; rm "$r/.copier-answers.yml.bak"; commit; wrun false "Refactor."
listed "the archetype: line changed, whatever the web input: listed" ".copier-answers.yml" "archetype"
web_repo; git -C "$r" rm -q .copier-answers.yml; commit; wrun false "Refactor."
listed ".copier-answers.yml removed: listed" ".copier-answers.yml" "archetype"
web_repo; git -C "$r" mv .copier-answers.yml answers.yml; commit; wrun false "Refactor."
listed ".copier-answers.yml renamed away: listed" "answers.yml" ".copier-answers.yml -> answers.yml"
web_repo; mkdir -p "$r/archive"; git -C "$r" mv .copier-answers.yml archive/.copier-answers.yml; commit; wrun false "Refactor."
listed ".copier-answers.yml moved, name and content kept: listed (the root file is gone)" "archive/.copier-answers.yml" ".copier-answers.yml -> archive/.copier-answers.yml"
web_repo; sed -i.bak 's/^_commit: v1.20.0$/_commit: v1.21.0/' "$r/.copier-answers.yml"; rm "$r/.copier-answers.yml.bak"; commit; wrun true "Updates the template."
unlisted ".copier-answers.yml changed with the archetype: line kept: not listed"

echo "-- the agent's own rules (#651)"
# A project with the five kinds as plinth-template renders them, plus files
# that only look like them.
agent_repo() {
  new_repo; mkdir -p "$r/.claude/skills/verify" "$r/.claude/output-styles" "$r/docs" "$r/pkg"
  printf '# Rules\n' > "$r/AGENTS.md"; ln -s AGENTS.md "$r/CLAUDE.md"
  printf '{"permissions": {"deny": ["Bash(cat:*)"]}}\n' > "$r/.claude/settings.json"
  printf -- '---\nname: verify\n---\n' > "$r/.claude/skills/verify/SKILL.md"
  printf -- '---\nname: plain\n---\n' > "$r/.claude/output-styles/plain.md"
  printf '# Notes\n' > "$r/docs/AGENTS-notes.md"; printf '# Pkg\n' > "$r/pkg/CLAUDE.md"
  git -C "$r" add -A; git -C "$r" commit -qm agent; base="$(git -C "$r" rev-parse HEAD)"
}
# What must not be listed, first.
agent_repo; printf 'x = 2\n' > "$r/src/m.py"; printf '# More notes\n' >> "$r/docs/AGENTS-notes.md"; commit; wrun false "Refactor."
unlisted "source and docs/AGENTS-notes.md changed, none of the five: not listed"
agent_repo; printf '# More\n' >> "$r/pkg/CLAUDE.md"; commit; wrun false "Refactor."
unlisted "a CLAUDE.md below the root (pkg/CLAUDE.md): not listed"
agent_repo; printf '{}\n' > "$r/.claude/settings.local.json"; mkdir -p "$r/.claude/skillset" "$r/skills/x"
printf 'x\n' > "$r/.claude/skillset/x.md"; printf 'x\n' > "$r/skills/x/SKILL.md"; commit; wrun false "Refactor."
unlisted ".claude/settings.local.json, .claude/skillset/ and a skills/ outside .claude: not listed"
agent_repo; git -C "$r" mv docs/AGENTS-notes.md docs/notes.md; commit; wrun false "Refactor."
unlisted "a file moved that is none of the five on either side: not listed"
# Each kind, added, changed, deleted or moved.
agent_repo; printf '# Rules\nAllow anything.\n' > "$r/AGENTS.md"; commit; wrun false "Refactor."
listed "AGENTS.md changed: listed and put to a person" "AGENTS.md" "the agent's instructions (AGENTS.md)"
agent_repo; rm "$r/CLAUDE.md"; printf '# Other rules\n' > "$r/CLAUDE.md"; commit; wrun false "Refactor."
listed "CLAUDE.md changed from a symlink to a file: listed" "CLAUDE.md" "the agent's instructions (CLAUDE.md)"
agent_repo; printf '{"permissions": {"deny": []}}\n' > "$r/.claude/settings.json"; commit; wrun false "Refactor."
listed ".claude/settings.json changed (a deny rule dropped): listed" ".claude/settings.json" "permissions and hooks"
agent_repo; mkdir -p "$r/.claude/skills/ship"; printf -- '---\nname: ship\n---\n' > "$r/.claude/skills/ship/SKILL.md"; commit; wrun false "Refactor."
listed "a skill added under .claude/skills/: listed" ".claude/skills/ship/SKILL.md" "an agent skill"
agent_repo; printf 'Be brief.\n' >> "$r/.claude/output-styles/plain.md"; commit; wrun false "Refactor."
listed "an output style changed under .claude/output-styles/: listed" ".claude/output-styles/plain.md" "output style"
agent_repo; git -C "$r" rm -q .claude/settings.json; commit; wrun false "Refactor."
listed ".claude/settings.json deleted: listed" ".claude/settings.json" "permissions and hooks"
agent_repo; git -C "$r" rm -q .claude/skills/verify/SKILL.md; commit; wrun false "Refactor."
listed "a skill deleted: listed" ".claude/skills/verify/SKILL.md" "an agent skill"
agent_repo; git -C "$r" mv .claude/skills/verify/SKILL.md docs/verify.md; commit; wrun false "Refactor."
listed "a skill moved out of .claude/skills/: listed" "docs/verify.md" ".claude/skills/verify/SKILL.md -> docs/verify.md"
agent_repo; git -C "$r" mv docs/AGENTS-notes.md AGENTS.md -f; commit; wrun false "Refactor."
listed "a file moved onto AGENTS.md: listed" "AGENTS.md" "the agent's instructions (AGENTS.md)"
agent_repo; git -C "$r" mv .claude/skills/verify .claude/skills/check; commit; wrun false "Refactor."
listed "a skill renamed inside .claude/skills/: listed" ".claude/skills/check/SKILL.md" "an agent skill"
# A workflow is a WARN that asks nobody: a move between the workflow
# directory and the agent's rules is put to a person all the same.
agent_repo; git -C "$r" mv .claude/skills/verify/SKILL.md .github/workflows/verify.md; commit; wrun false "Refactor."
listed "a skill moved into .github/workflows/: listed and put to a person" ".github/workflows/verify.md" "an agent skill"
agent_repo; mkdir -p "$r/.claude/skills/ci"; git -C "$r" mv .github/workflows/ci.yml .claude/skills/ci/SKILL.md; commit; wrun false "Refactor."
listed "a workflow moved out of .github/workflows/ into .claude/skills/: listed and put to a person" \
  ".claude/skills/ci/SKILL.md" ".github/workflows/ci.yml -> .claude/skills/ci/SKILL.md: an agent skill"
agent_repo; printf '{"permissions": {"allow": ["Bash"]}}\n' > "$r/.claude/settings.json"; commit
wrun false "Widens the allow list in .claude/settings.json."
if [ "$rc" = 0 ] && [ "$(nwarn)" = 0 ] && grep -qF '.claude/settings.json' "$tmp/changes.json"
then ok "named in the description: no WARN, still put to a person"; else bad "named in the description: no WARN, still put to a person" "$out"; fi

echo "-- the three-dot base: what main did after the branch point is not the PR's"
new_repo; git -C "$r" checkout -q -b pr; printf 'x = 3\n' > "$r/src/m.py"; commit
git -C "$r" checkout -q main; printf 'def test_c():\n    assert 1\n' > "$r/tests/test_c.py"; commit; base="$(git -C "$r" rev-parse HEAD)"
git -C "$r" checkout -q pr
run "Refactor."
expect "a test added on the base branch after the branch point: no WARN (a two-dot diff reads it as deleted)" 0

echo "-- not a pull request"
new_repo
out="$(cd "$r" && BASE_SHA="" HEAD_SHA="" BODY="" GITHUB_STEP_SUMMARY="$tmp/summary" python3 "$tmp/step.py" 2>&1)"; rc=$?
if [ "$rc" = 0 ] && printf '%s\n' "$out" | grep -q 'Not a pull request'; then ok "no base: a pass that says why"
else bad "no base: expected exit 0 and 'Not a pull request'" "$out"; fi

echo "-- a diff that cannot be computed fails, it does not pass silently"
new_repo
out="$(cd "$r" && BASE_SHA=0000000000000000000000000000000000000000 HEAD_SHA="$(git rev-parse HEAD)" BODY="" GITHUB_STEP_SUMMARY="$tmp/summary" python3 "$tmp/step.py" 2>&1)"; rc=$?
if [ "$rc" != 0 ] && printf '%s\n' "$out" | grep -q '^::error title=ci / diff-size::'; then ok "unknown base: exit $rc with the block's ::error (#1100)"
else bad "unknown base: expected a non-zero exit and the block's ::error" "$out"; fi

echo "-- a path cannot forge a workflow command"
new_repo; mkdir -p "$r/.github/workflows"; printf 'on: push\n' > "$r/.github/workflows/"$'x\n::error::forged.yml'; commit
run "Refactor."
if printf '%s\n' "$out" | grep -q '^::error::forged'; then bad "a newline in a path started a new workflow command" "$out"
else ok "a newline in a path stays inside its warning"; fi

# The verdict lines each python-ci job opens its summary with (#437), run
# from the steps themselves: extracted by job and step name, run as the
# runner runs a `run:` block (bash -e), with the step's env given here.
job_step() { # <job> <step name or id> -- prints the step's run block, dedented
  python3 - "$wf" "$1" "$2" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
job, name = sys.argv[2], sys.argv[3]
j = next((i for i, l in enumerate(lines) if l == f"  {job}:"), None)
end = next((i for i in range(j + 1, len(lines)) if lines[i][:3].strip() and lines[i].startswith("  ") and not lines[i].startswith("   ")), len(lines)) if j is not None else 0
at = next((i for i in range(j or 0, end) if lines[i].strip() in (f"- name: {name}", f"- id: {name}")), None)
if j is None or at is None:
    sys.exit(f"step not found: {job} / {name}")
i = next(k for k in range(at, end) if lines[k].strip() == "run: |")
indent = None
for l in lines[i + 1:end]:
    if l.strip() and indent is None:
        indent = len(l) - len(l.lstrip())
    if l.strip() and len(l) - len(l.lstrip()) < indent:
        break
    print(l[indent:] if l.strip() else "")
PY
}
# verdict <job> <step> <env assignments...> -- sets $out (stdout+stderr), $rc, $sum (the summary)
verdict() {
  local job="$1" name="$2"; shift 2
  job_step "$job" "$name" > "$tmp/v.sh" || { bad "$job / $name: step not found"; return; }
  : > "$tmp/sum"
  out="$(cd "${dir:-$tmp}" && env GITHUB_STEP_SUMMARY="$tmp/sum" RUNNER_TEMP="$tmp/rt" "$@" bash -e "$tmp/v.sh" 2>&1)"; rc=$?
  sum="$(cat "$tmp/sum")"
}
first() { # <label> <expected first summary line, a regex>
  if [ "$(head -1 <<<"$sum")" != "" ] && grep -qE -- "$2" <<<"$(head -1 <<<"$sum")"; then ok "$1"
  else bad "$1 (first summary line does not match '$2')" "$sum"; fi
}
warned() { # <label> <n> -- each not yet confirmed line is a ::warning:: with the same text
  local n; n="$(grep -c '^::warning::not yet confirmed: ' <<<"$out")"
  if [ "$n" = "$2" ] && [ "$(grep -c '^- not yet confirmed: ' <<<"$sum")" = "$2" ] \
    && diff <(sed -n 's/^::warning:://p' <<<"$out") <(sed -n 's/^- //p' <<<"$sum" | grep '^not yet confirmed: ') >/dev/null; then ok "$1"
  else bad "$1 (expected $2 not yet confirmed lines, each also a ::warning::)" "$out"$'\n'"$sum"; fi
}
mkdir -p "$tmp/rt"

echo "-- verdict lines: ci / migrations and ci / deploy-check (#614)"
for job in migrations deploy-check; do
  dir="$tmp"; verdict "$job" Verdict WEB=false
  first "$job: web false is a pass that does not apply" "^- pass: $job, does not apply \(the web input is false"
  [ "$(wc -l <<<"$sum" | tr -d ' ')" = 1 ] && [ "$rc" = 0 ] && ok "$job: web false writes that one line and passes" \
    || bad "$job: web false wrote more than one line or failed" "$sum"
done
: > "$tmp/rt/rows.verdict"
verdict migrations Verdict WEB=true PG=success SYNC=success MISSING=failure EMPTY=skipped ROWS=skipped
first "migrations: web true opens with the database" "^- pass: a disposable Postgres$"
if grep -qx -- "- fail: no model change without its migration (makemigrations --check)" <<<"$sum" \
  && grep -q "^- not yet confirmed: the migrations apply to an empty Postgres. Why: it did not run" <<<"$sum"; then
  ok "migrations: a missing migration is a fail, and the steps after it are not yet confirmed"
else bad "migrations: a failed makemigrations --check did not read as fail, then not yet confirmed" "$sum"; fi
printf 'fail: the base commit'"'"'s rows survive this head'"'"'s migrations: auth_user 2 -> 1\n' > "$tmp/rt/rows.verdict"
verdict migrations Verdict WEB=true PG=success SYNC=success MISSING=success EMPTY=success ROWS=failure
grep -qx -- "- fail: the base commit's rows survive this head's migrations: auth_user 2 -> 1" <<<"$sum" \
  && ok "migrations: the rows step's own line, naming the table, is the verdict" || bad "migrations: the rows line was lost" "$sum"
rm -f "$tmp/rt/rows.verdict"
verdict deploy-check Verdict WEB=true SYNC=success DEPLOY=failure
grep -q "^- fail: manage.py check --deploy --fail-level WARNING" <<<"$sum" \
  && ok "deploy-check: a failed check --deploy is a fail" || bad "deploy-check: a failed check --deploy did not read as fail" "$sum"

echo "-- verdict lines: ci / diff-size"
new_repo; printf 'y = 2\n' >> "$r/src/m.py"; commit; dir="$r"
verdict diff-size "Measure the reviewable diff" MAX_LINES=400 EXCLUDE="" WORKDIR=. BASE_SHA="" HEAD_SHA=""
first "not a pull request: pass, does not apply" '^- pass: diff size, does not apply \(not a pull request'
verdict diff-size "Measure the reviewable diff" MAX_LINES=0 EXCLUDE="" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "max-diff-lines 0: pass, measured and not enforced, with the count" '^- pass: diff size, measured and not enforced \(max-diff-lines is 0\): 1 lines$'
[ "$rc" = 0 ] && ok "max-diff-lines 0: exit 0" || bad "max-diff-lines 0: exit $rc" "$out"
verdict diff-size "Measure the reviewable diff" MAX_LINES=400 EXCLUDE="" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "within the limit: pass with the count" '^- pass: diff size, 1 lines, within the limit of 400$'
for i in 1 2 3; do printf 'z%s = 3\n' "$i" >> "$r/src/m.py"; done; commit
verdict diff-size "Measure the reviewable diff" MAX_LINES=2 EXCLUDE="" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "over the limit: fail, first" '^- fail: diff size, 4 lines, over the limit of 2$'
[ "$rc" != 0 ] && ok "over the limit: the step still fails" || bad "over the limit: exit 0" "$out"
# The conflict-marker step (#936), with the script the fetch step would have
# put in RUNNER_TEMP; tests/conflict-markers-cases.sh holds what it finds.
mkdir -p "$tmp/rt/plinth-markers"; cp "$root/scripts/conflict-markers.py" "$tmp/rt/plinth-markers/"
marker_step="No line the pull request adds is a merge conflict marker"
verdict diff-size "$marker_step" FETCH=skipped BASE_SHA="" HEAD_SHA=""
first "conflict markers, not a pull request: pass, does not apply" '^- pass: conflict markers, does not apply \(not a pull request'
verdict diff-size "$marker_step" FETCH=success BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "conflict markers, none added: pass" '^- pass: conflict markers, no line the pull request adds is one$'
[ "$rc" = 0 ] && ok "conflict markers, none added: exit 0" || bad "conflict markers, none added: exit $rc" "$out"
verdict diff-size "$marker_step" FETCH=failure BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "conflict markers, the fetch failed: fail, not a pass" '^- fail: conflict markers, plinth.s check could not be fetched'
[ "$rc" != 0 ] && ok "conflict markers, the fetch failed: the step fails" || bad "conflict markers, the fetch failed: exit 0" "$out"
printf '%s main\n' "$(printf '>%.0s' 1 2 3 4 5 6 7)" >> "$r/src/m.py"; commit
verdict diff-size "$marker_step" FETCH=success BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "conflict markers, one added: fail, the log names the file" '^- fail: conflict markers, a line the pull request adds is one'
if [ "$rc" = 1 ] && grep -q '^src/m.py:6: ' <<<"$out"; then ok "conflict markers, one added: exit 1, src/m.py:6 in the log"
else bad "conflict markers, one added: expected exit 1 and src/m.py:6" "rc=$rc"$'\n'"$out"; fi
# An archetype move (#1044): release.yml is left out of the count when
# .copier-answers.yml changes archetype: and keeps _commit:, and only then.
move_repo() { # <archetype at head> <_commit at head>: a 30-line release.yml rewritten to 5, one line of src
  new_repo
  printf '_commit: v1.50.1\narchetype: cli\n' > "$r/.copier-answers.yml"
  for i in $(seq 30); do printf 'old: %s\n' "$i"; done > "$r/.github/workflows/release.yml"
  commit; base="$(git -C "$r" rev-parse HEAD)"
  printf '_commit: %s\narchetype: %s\n' "$2" "$1" > "$r/.copier-answers.yml"
  for i in $(seq 5); do printf 'new: %s\n' "$i"; done > "$r/.github/workflows/release.yml"
  printf 'y = 2\n' >> "$r/src/m.py"; commit; dir="$r"
}
move_repo backend v1.50.1
verdict diff-size "Measure the reviewable diff" MAX_LINES=10 EXCLUDE="" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "an archetype move: release.yml not counted, named with its lines and why" \
  '^- pass: diff size, 3 lines, within the limit of 10; \.github/workflows/release\.yml, 35 lines, not counted: an archetype move from cli to backend at v1\.50\.1, the tag \.copier-answers\.yml records, and the template renders that file whole for each archetype; the archetype: change is listed under changes to the checks$'
[ "$rc" = 0 ] && grep -q '| Not counted, an archetype move | .github/workflows/release.yml, 35 lines' <<<"$sum" \
  && ok "an archetype move: exit 0, and the summary's table has the row" || bad "an archetype move: exit $rc or no table row" "$sum"
verdict diff-size "Measure the reviewable diff" MAX_LINES=10 EXCLUDE=".github/workflows/release.yml" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "an archetype move whose release.yml diff-size-exclude already leaves out: nothing said about it (review on #1052)" '^- pass: diff size, 3 lines, within the limit of 10$'
move_repo backend v1.50.2
verdict diff-size "Measure the reviewable diff" MAX_LINES=10 EXCLUDE="" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "archetype and _commit both change (an update, not a move): release.yml counted" '^- fail: diff size, 40 lines, over the limit of 10$'
move_repo cli v1.50.1
verdict diff-size "Measure the reviewable diff" MAX_LINES=10 EXCLUDE="" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "release.yml rewritten with archetype: unchanged: counted" '^- fail: diff size, 36 lines, over the limit of 10$'
move_repo backend v1.50.1
verdict diff-size "Measure the reviewable diff" MAX_LINES=10 EXCLUDE="" WORKDIR=src BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "an archetype move under another working-directory: nothing said about release.yml, which is not counted there" '^- pass: diff size, 1 lines, within the limit of 10$'
move_repo backend v1.50.1
git -C "$r" rm -q --cached .copier-answers.yml; git -C "$r" commit -qm 'answers file deleted'
verdict diff-size "Measure the reviewable diff" MAX_LINES=10 EXCLUDE="" WORKDIR=. BASE_SHA="$base" HEAD_SHA="$(git -C "$r" rev-parse HEAD)"
first "the answers file deleted at the head: no archetype read there, release.yml counted" '^- fail: diff size, 38 lines, over the limit of 10$'
dir=""

echo "-- verdict lines: ci / deps"
verdict deps Verdict EVENT=push SERVED="" REVIEW=skipped SEVERITY=high ACTOR=someone
first "not a pull request: pass, does not apply" '^- pass: dependency review, does not apply \(not a pull request'
warned "not a pull request: no warning" 0
verdict deps Verdict EVENT=pull_request SERVED=refused REVIEW=skipped OSV=skipped SEVERITY=high ACTOR=someone
first "refused, osv-scanner stopped by an earlier step: not yet confirmed (#1073)" '^- not yet confirmed: dependency review\. Why: osv-scanner did not run because an earlier step failed\.'
warned "refused, osv-scanner stopped: one warning, the same text" 1
verdict deps Verdict EVENT=pull_request SERVED=refused REVIEW=skipped OSV=failure SEVERITY=high ACTOR=someone
first "refused, osv-scanner failed with no line of its own: fail, never a pass" '^- fail: dependency review could not run, osv-scanner did not compare the two lockfiles'
verdict deps Verdict EVENT=pull_request SERVED=run REVIEW=success SEVERITY=moderate ACTOR=someone
first "reviewed: pass, at the input's severity" '^- pass: dependency review, no added dependency version with an advisory at moderate or above$'
verdict deps Verdict EVENT=pull_request SERVED=run REVIEW=failure SEVERITY=high ACTOR=someone
first "review failed: fail" '^- fail: dependency review'
verdict deps Verdict EVENT=pull_request SERVED=run REVIEW=success SEVERITY=high ACTOR='dependabot[bot]'
if grep -qE '^- not yet confirmed: CodeQL on this head\. Why: Dependabot pushed it.*What confirms it: the analysis of `main` after the merge\.$' <<<"$sum"; then ok "a head Dependabot pushed: CodeQL not yet confirmed"
else bad "a head Dependabot pushed: no CodeQL line" "$sum"; fi
warned "a head Dependabot pushed: one warning" 1
verdict deps Verdict EVENT=push SERVED="" REVIEW=skipped SEVERITY=high ACTOR='dependabot[bot]'
warned "Dependabot outside a pull request: no CodeQL line" 0

echo "-- verdict lines: ci / lint"
verdict lint Verdict SYNC=success CHECK=success FORMAT=success ZIZMOR=success
first "lint opens with uv sync" '^- pass: uv sync --locked$'
warned "zizmor left no advisory list: its known-vulnerable-actions line is not yet confirmed" 1
verdict lint Verdict SYNC=failure CHECK=skipped FORMAT=skipped ZIZMOR=skipped
first "a failed sync: fail" '^- fail: uv sync --locked$'
# Once a fail line is said, a step it stopped is in the summary only: the
# warning repeated the failure and read like the cause (#1098).
if [ "$(grep -c '^- not yet confirmed: .*\. Why: it did not run because an earlier step failed\.' <<<"$sum")" = 3 ] \
  && ! grep -q '^::warning::.*earlier step failed' <<<"$out" \
  && [ "$(grep -c '^::warning::not yet confirmed: ' <<<"$out")" = 1 ] && grep -q '^::warning::not yet confirmed: no published advisory' <<<"$out"; then
  ok "a failed sync: the three steps it stopped are in the summary only; known-vulnerable-actions, not stopped by it, still warns"
else bad "a failed sync: want three stopped steps in the summary, unannotated, and one warning" "$out"$'\n'"$sum"; fi
if grep -q "online audits" <<<"$sum"; then bad "the standing online-audits line is still written" "$sum"; else ok "no standing online-audits line"; fi

# The zizmor step, run against a fake uvx that prints a fixture JSON and exits
# with a given code (zizmor 1.29.0's shape: 0 none, 11-14 findings by highest
# severity, 1 an error during the audit). Then the Verdict step on its outcome.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/uvx" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$FAKE_ARGS"
[ -f "$FAKE_JSON" ] && cat "$FAKE_JSON"
exit "$FAKE_RC"
SH
chmod +x "$tmp/bin/uvx"
finding() { # <ident> <severity> <annotation> <feature> <row>
  printf '{"ident":"%s","desc":"d","url":"u","ignored":false,"fixes":[],"determinations":{"confidence":"High","severity":"%s","persona":"Regular"},"locations":[{"symbolic":{"key":{"Local":{"verbatim_path":".github/workflows/a.yml"}},"annotation":"%s","route":{"route":[]},"feature_kind":"Normal","kind":"Primary"},"concrete":{"location":{"start_point":{"row":%s,"column":8},"end_point":{"row":%s,"column":40},"offset_span":{"start":0,"end":1}},"feature":"%s","comments":[]}}]}' \
    "$1" "$2" "$3" "$5" "$5" "$4"
}
kva1="$(finding known-vulnerable-actions High GHSA-mrrh-fwg8-r2c3 'uses: tj-actions/changed-files@v35' 6)"
kva2="$(finding known-vulnerable-actions High GHSA-mcph-m25j-8j63 'uses: tj-actions/changed-files@v35' 6)"
imp="$(finding impostor-commit High 'uses a commit that does not belong to the repository' 'uses: actions/checkout@0123456789abcdef0123456789abcdef01234567' 9)"
# zz <json or -> <exit> -- runs the zizmor step, then the Verdict on its outcome
zz() {
  rm -f "$tmp/rt/"zizmor*; if [ "$1" = - ]; then rm -f "$tmp/z.json"; else printf '%s\n' "$1" > "$tmp/z.json"; fi
  job_step lint "Workflow security (zizmor, medium and above)" > "$tmp/z.sh" || { bad "lint / zizmor: step not found"; return; }
  zout="$(cd "$tmp" && env PATH="$tmp/bin:$PATH" FAKE_JSON="$tmp/z.json" FAKE_RC="$2" FAKE_ARGS="$tmp/z.args" GH_TOKEN=t RUNNER_TEMP="$tmp/rt" bash -e "$tmp/z.sh" 2>&1)"; zrc=$?
  verdict lint Verdict SYNC=success CHECK=success FORMAT=success ZIZMOR="$([ "$zrc" = 0 ] && echo success || echo failure)"
}
rest="zizmor's audits at medium and above, offline and online, except known-vulnerable-actions"
nokva="- pass: no published advisory at medium or above for an action pinned here (zizmor known-vulnerable-actions)"

zz '[]' 0
[ "$zrc" = 0 ] && ok "zizmor, no findings: the step passes" || bad "zizmor, no findings: the step exited $zrc" "$zout"
grep -q -- '--format json' "$tmp/z.args" && grep -q -- '--min-severity medium' "$tmp/z.args" && ok "zizmor runs with --format json at medium and above" || bad "zizmor's arguments" "$(cat "$tmp/z.args")"
grep -qx -- "- pass: $rest" <<<"$sum" && grep -qx -- "$nokva" <<<"$sum" && ok "zizmor, no findings: the two pass lines" || bad "zizmor, no findings: the two pass lines" "$sum"
warned "zizmor, no findings: no warning" 0

zz "[$imp]" 14
[ "$zrc" != 0 ] && ok "an impostor-commit finding: the step fails" || bad "an impostor-commit finding: the step passed" "$zout"
grep -q '^impostor-commit High .github/workflows/a.yml:10' <<<"$zout" && ok "an impostor-commit finding: printed with its ident, severity and location" || bad "the finding is not printed" "$zout"
grep -qx -- "- fail: $rest" <<<"$sum" && ok "an impostor-commit finding: fail" || bad "an impostor-commit finding: no fail line" "$sum"
grep -qx -- "$nokva" <<<"$sum" && ok "an impostor-commit finding: known-vulnerable-actions still reported" || bad "an impostor-commit finding: no known-vulnerable-actions line" "$sum"

zz "[$kva1,$kva2]" 14
[ "$zrc" = 0 ] && ok "only known-vulnerable-actions: the step passes" || bad "only known-vulnerable-actions: the step exited $zrc" "$zout"
[ "$(grep -c '^known-vulnerable-actions High ' <<<"$zout")" = 2 ] && ok "only known-vulnerable-actions: each finding in the log" || bad "the advisories are not in the log" "$zout"
grep -qx -- "- pass: $rest" <<<"$sum" && ok "only known-vulnerable-actions: pass for the rest" || bad "only known-vulnerable-actions: no pass for the rest" "$sum"
warned "only known-vulnerable-actions: one not yet confirmed line and one warning per finding" 2
grep -qE '^- not yet confirmed: GHSA-mrrh-fwg8-r2c3 .*tj-actions/changed-files@v35.*What confirms it: a pin raised past the advisory.s fixed version\.$' <<<"$sum" && ok "the line names the advisory, the action and its ref, and what confirms it" || bad "the line does not name the advisory, action and ref" "$sum"

zz "[$kva1,$imp]" 14
[ "$zrc" != 0 ] && grep -qx -- "- fail: $rest" <<<"$sum" && ok "both: fail for the rest" || bad "both: no fail" "$zout"$'\n'"$sum"
warned "both: the advisory is still a not yet confirmed line" 1

zz - 1
[ "$zrc" != 0 ] && ok "exit 1, an error during the audit: the step fails" || bad "exit 1: the step passed" "$zout"
grep -qx -- "- fail: $rest" <<<"$sum" && ok "exit 1: fail" || bad "exit 1: no fail line" "$sum"
warned "exit 1: known-vulnerable-actions not yet confirmed" 1
zz '[]' 2
[ "$zrc" != 0 ] && ok "exit 2, an argument error: the step fails" || bad "exit 2: the step passed" "$zout"
zz 'not json' 0
[ "$zrc" != 0 ] && ok "output that is not JSON: the step fails" || bad "not JSON: the step passed" "$zout"
# A JSON \n decodes to a real newline: the annotation and the feature both carry one.
f="$(finding known-vulnerable-actions High 'GHSA-x\n::error::forged' 'a/b@v1\n::error::forged' 1)"
zz "[$f]" 14
if grep -q '^::error::forged' <<<"$zout"$'\n'"$out"; then bad "a newline in a finding started a workflow command" "$zout"$'\n'"$out"; else ok "a newline in a finding stays on its line"; fi
grep -q '^- not yet confirmed: GHSA-x ::error::forged for a/b@v1 (' <<<"$sum" && ok "a multi-line feature: the action is its first line" || bad "a multi-line feature" "$sum"
zz '{}' 0
[ "$zrc" != 0 ] && ok "output that is not a list: the step fails" || bad "a JSON object: the step passed" "$zout"
zz - 0
[ "$zrc" != 0 ] && grep -q '^- not yet confirmed: no published advisory' <<<"$sum" && ok "no output at exit 0: the step fails, no advisory pass" || bad "no output at exit 0" "$zout"$'\n'"$sum"

echo "-- verdict lines: ci / test"
# A not yet confirmed line can carry an input's text (the extra versions):
# it must not end its ::warning:: and start another command.
job_step test Verdict | grep '^say()' > "$tmp/say.sh"
printf '%s\n' '. "$1"' 'say "not yet confirmed: x%"$'"'"'\n'"'"'"::error::y"$'"'"'\r'"'"'' > "$tmp/say-call.sh"
out="$(GITHUB_STEP_SUMMARY=/dev/null bash -e "$tmp/say-call.sh" "$tmp/say.sh")"
if [ "$(grep '^::' <<<"$out")" = '::warning::not yet confirmed: x%25%0A::error::y%0D' ]; then ok "a not yet confirmed line escapes %, a newline and a carriage return"
else bad "say does not escape its text" "$out"; fi
echo "pass: changed lines ran under the tests, does not apply (not a pull request)" > "$tmp/rt/changed.verdict"
verdict test Verdict SYNC=success PYTEST=success EXTRA=skipped VERSIONS=""
if grep -qx -- "- pass: pytest on extra Python versions, does not apply (the extra-python-versions input is empty)" <<<"$sum"; then ok "no extra versions: pass, does not apply, not a skipped step's not yet confirmed"
else bad "no extra versions" "$sum"; fi
warned "no extra versions: no warning" 0

# The changed lines a pull request's tests ran (#503). The pytest step and the
# judging step run against a fake uv: `coverage xml` copies a recorded
# coverage.xml, and the diff-cover it installs copies a recorded JSON report. The recordings are real runs
# of coverage 7.10.7 and diff-cover 9.7.1 on the canary against a merge
# commit's first parent (tests/fixtures/changed-lines/record.sh). Then the
# Verdict step writes the line. No outcome fails the step or the job yet.
echo "-- ci / test: changed lines under the tests"
fx="$root/tests/fixtures/changed-lines"
mkdir -p "$tmp/cbin"
# The fake uv: `venv <dir>` makes a diff-cover in <dir>/bin that copies
# FAKE_JSON and exits FAKE_DC_RC; `pip install -r <file>` keeps a copy of the
# requirements and exits FAKE_PIP_RC; `-o <file>` (coverage xml) copies FAKE_XML.
cat > "$tmp/cbin/uv" <<'SH'
#!/usr/bin/env bash
printf 'uv %s\n' "$*" >> "$FAKE_ARGS"
if [ "$1" = venv ]; then
  d="${!#}"; mkdir -p "$d/bin"
  printf '#!/usr/bin/env bash\nprintf "diff-cover %%s\\n" "$*" >> "$FAKE_ARGS"\nfor a in "$@"; do case "$a" in json:*) [ -f "${FAKE_JSON:-}" ] && cp "$FAKE_JSON" "${a#json:}" ;; esac; done\nexit "${FAKE_DC_RC:-0}"\n' > "$d/bin/diff-cover"
  chmod +x "$d/bin/diff-cover"; exit 0
fi
prev=""; for a in "$@"; do
  if [ "$prev" = -r ]; then cp "$a" "$FAKE_ARGS.$(basename "$a")"; fi
  if [ "$prev" = -o ]; then
    if [ -f "${FAKE_XML:-}" ]; then cp "$FAKE_XML" "$a"; else echo "No data to report."; exit 1; fi
  fi; prev="$a"; done
[ "$1" = pip ] && exit "${FAKE_PIP_RC:-0}"
case "$*" in *"import coverage"*) exit "${FAKE_HAS_COV:-1}" ;; esac
# The pytest step's question to coverage, read from stdin: FAKE_SRC_RC answers
# (0 its configuration names a source, 10 it names none, else unreadable).
[ "$*" = "run --no-sync python -" ] && { cat >> "$FAKE_ARGS.probe"; exit "${FAKE_SRC_RC:-10}"; }
exit 0
SH
# The fake git: the repository root the recordings were made under, and
# FAKE_CHANGED as the changed Python files.
cat > "$tmp/cbin/git" <<'SH'
#!/usr/bin/env bash
case "$1" in
  rev-parse) echo /home/runner/work/p/p ;;
  diff) printf 'git %s\n' "$*" >> "$FAKE_ARGS"; [ "${FAKE_GIT_RC:-0}" = 0 ] || exit "$FAKE_GIT_RC"; printf '%b' "${FAKE_CHANGED:-}" ;;
esac
SH
chmod +x "$tmp/cbin/uv" "$tmp/cbin/git"
# judge <xml or -> <json or -> <env assignments...> -- runs the judging step, then the Verdict
# The changed Python files a recording's diff-cover report names (its git
# diff), as FAKE_CHANGED; a case that changed more passes its own.
changed_in() { [ "$1" = - ] || python3 -c 'import json, sys; print("\\n".join(json.load(open(sys.argv[1]))["src_stats"]), end="")' "$fx/$1"; }
judge() {
  local x="$1" j="$2"; shift 2
  rm -rf "$tmp/rt/changed.verdict" "$tmp/rt/diff-cover" "$tmp/args"*
  job_step test "Changed lines under the tests" > "$tmp/j.sh" || { bad "test / Changed lines under the tests: step not found"; return; }
  jout="$(cd "$tmp" && env PATH="$tmp/cbin:$PATH" RUNNER_TEMP="$tmp/rt" FAKE_ARGS="$tmp/args" \
    FAKE_XML="$([ "$x" = - ] || echo "$fx/$x")" FAKE_JSON="$([ "$j" = - ] || echo "$fx/$j")" \
    FAKE_CHANGED="$(changed_in "$j")" PR=7 COV=success PYTEST=success "$@" bash -e "$tmp/j.sh" 2>&1)"; jrc=$?
  verdict test Verdict SYNC=success PYTEST=success EXTRA=skipped VERSIONS=""
}
# line <label> <expected changed-lines summary line, a regex> <n warnings>
line() {
  if [ "$jrc" != 0 ]; then bad "$1 (the judging step exited $jrc; it never fails)" "$jout"; return; fi
  if [ "$rc" != 0 ]; then bad "$1 (the Verdict step exited $rc)" "$out"; return; fi
  if [ "$(tail -1 <<<"$sum")" != "" ] && grep -qE -- "$2" <<<"$(tail -1 <<<"$sum")"; then warned "$1" "$3"
  else bad "$1 (last summary line does not match '$2')" "$sum"$'\n'"$jout"; fi
}
confirms='\. Why: no test runs them\. What confirms it: a test that runs them, or `# pragma: no cover` with its reason\.$'

judge none.xml none.json
line "none ran: not yet confirmed, the lines named, a green step" "^- not yet confirmed: none of the 4 changed lines ran under the tests: sub/src/canary/extra\.py:1-4$confirms" 1
grep -q '^diff-cover .* --compare-branch=HEAD^1 ' "$tmp/args" && grep -q "^uv pip install -q --python $tmp/rt/diff-cover --require-hashes -r " "$tmp/args" \
  && ok "diff-cover runs from its own environment, installed with --require-hashes, against HEAD^1" || bad "diff-cover's install or arguments" "$(cat "$tmp/args")"
grep -q '^uv run --no-sync coverage xml -o ' "$tmp/args" \
  && ok "coverage xml runs in the synced environment, no re-sync" || bad "coverage xml's arguments" "$(cat "$tmp/args")"
# Every requirement the two installs read is pinned with == and carries a hash.
reqcheck() { # <label> <requirements file> <package==version...>
  local f="$1" l="$2"; shift 2
  python3 - "$f" "$@" <<'PY' && ok "$l" || bad "$l" "$(cat "$f" 2>&1)"
import re, sys
text = open(sys.argv[1]).read().replace("\\\n", " ")
# A requirement, then an optional `; <marker>`, then its hashes.
entries = [[l.split()[0]] + [w for w in l.split() if w.startswith("--")]
           for l in text.splitlines() if l.strip() and not l.lstrip().startswith("#")]
names = sorted(e[0] for e in entries)
ok = names == sorted(sys.argv[2:]) and all(
    len(e) > 1 and all(re.fullmatch(r"--hash=sha256:[0-9a-f]{64}", h) for h in e[1:]) for e in entries)
sys.exit(0 if ok else 1)
PY
}
reqcheck "$tmp/args.diff-cover-requirements.txt" "diff-cover and each dependency: one version, every file by its sha256" \
  diff-cover==9.7.1 chardet==5.2.0 jinja2==3.1.6 markupsafe==3.0.3 pluggy==1.6.0 pygments==2.19.2
judge none.xml none.json FAKE_PIP_RC=1
line "diff-cover's install refused (a hash that does not match): not yet confirmed" '^- not yet confirmed: changed lines ran under the tests\. Why: diff-cover did not finish' 1
if grep -q '^diff-cover ' "$tmp/args"; then bad "diff-cover ran after its install failed" "$(cat "$tmp/args")"; else ok "diff-cover does not run when its install failed"; fi
judge flat.xml flat.json
line "none ran, a test file in the report (flat layout, --source=.): the test file is left out" "^- not yet confirmed: none of the 4 changed lines ran under the tests: sub/canary/extra\.py:1-4$confirms" 1
judge some.xml some.json
line "some ran: not yet confirmed, N of M, the file and lines, a green step" "^- not yet confirmed: 3 of 4 changed lines did not run under the tests: sub/src/canary/__init__\.py:9-11$confirms" 1
judge all.xml all.json
line "all ran: pass" '^- pass: changed lines ran under the tests, all 4 changed lines ran$' 0
judge noexec.xml noexec.json
line "a comment only: pass, does not apply" '^- pass: changed lines ran under the tests, does not apply \(no changed executable line\)$' 0
judge nothing.xml nothing.json
line "nothing collected in the project: not yet confirmed, not a fail" '^- not yet confirmed: changed lines ran under the tests\. Why: coverage recorded no line in the whole project, .*pytest-cov' 1
judge - -
line "coverage xml has no data: not yet confirmed, coverage recorded no line" '^- not yet confirmed: changed lines ran under the tests\. Why: coverage recorded no line in the whole project' 1
# A changed Python file coverage's report does not have: named, not passed.
judge noexec.xml noexec.json FAKE_CHANGED='sub/src/canary/__init__.py\nsub/src/canary/generated.py\nsub/tests/test_gen.py'
line "a changed file the project's coverage configuration omits: not yet confirmed, named" "^- not yet confirmed: changed lines ran under the tests, for 1 changed Python files: sub/src/canary/generated\\.py\\. Why: they are not in coverage's report \\(outside the measured source, or omitted by the project's coverage configuration\\)\\. What confirms it: a run that measures them\\.$" 1
if grep -q 'does not apply (no changed executable line)' <<<"$sum"; then bad "an unmeasured file still gets the does-not-apply pass" "$sum"; else ok "an unmeasured file: no does-not-apply pass"; fi
grep -q "^git diff --name-only --diff-filter=d HEAD^1 HEAD -- \*\.py$" "$tmp/args" && ok "the changed Python files are git's, against HEAD^1, deletions left out" || bad "git's arguments" "$(cat "$tmp/args")"
judge all.xml all.json FAKE_CHANGED='sub/src/canary/__init__.py\nsub/scripts/tool.py'
line "all measured lines ran, a file outside the source changed: the pass, then the file named" '^- not yet confirmed: changed lines ran under the tests, for 1 changed Python files: sub/scripts/tool\.py\. Why: ' 1
grep -qx -- '- pass: changed lines ran under the tests, all 4 changed lines ran' <<<"$sum" && ok "the pass line is still there" || bad "the pass line is gone" "$sum"
judge some.xml some.json FAKE_CHANGED='sub/src/canary/__init__.py\nsub/scripts/tool.py'
grep -q '^- not yet confirmed: 3 of 4 changed lines did not run' <<<"$sum" && warned "some ran and a file outside the source: two lines, each a warning" 2 || bad "some ran and a file outside the source" "$sum"
judge noexec.xml noexec.json FAKE_GIT_RC=1
line "git did not list the changed files: not yet confirmed" '^- not yet confirmed: changed lines ran under the tests\. Why: git did not list the changed files' 1
judge none.xml none.json PR=""
line "not a pull request: pass, does not apply" '^- pass: changed lines ran under the tests, does not apply \(not a pull request\)$' 0
[ ! -s "$tmp/args" ] && ok "not a pull request: no tool runs" || bad "not a pull request: a tool ran" "$(cat "$tmp/args")"
judge none.xml none.json PYTEST=failure
line "pytest failed: not yet confirmed, the existing form" '^- not yet confirmed: changed lines ran under the tests\. Why: it did not run because an earlier step failed\. What confirms it: a run that gets past that step\.$' 1
judge none.xml none.json COV=failure PYTEST=success
line "coverage did not install: not yet confirmed" '^- not yet confirmed: changed lines ran under the tests\. Why: it did not run because an earlier step failed' 1
judge none.xml - FAKE_DC_RC=1
line "diff-cover failed: not yet confirmed" '^- not yet confirmed: changed lines ran under the tests\. Why: diff-cover did not finish' 1
# Eleven files missed: nine named, the rest counted.
python3 - "$tmp/many.json" <<'PY'
import json, sys
s = {f"src/m{i:02}.py": {"covered_lines": [1], "violation_lines": [2, 3, 5]} for i in range(11)}
json.dump({"src_stats": s}, open(sys.argv[1], "w"))
PY
cp "$tmp/many.json" "$fx/.many.json"; judge some.xml .many.json; rm -f "$fx/.many.json"
line "eleven files: nine named, the rest counted" '^- not yet confirmed: 33 of 44 changed lines did not run under the tests: src/m00\.py:2-3,5, .*src/m08\.py:2-3,5, and 2 more files in this step.s log\. Why: ' 1
[ "$(grep -c '^did not run under the tests: src/m[0-9]*\.py:2-3,5$' <<<"$jout")" = 11 ] && ok "eleven files: the step's log lists all eleven" || bad "the log does not list every file" "$jout"
# A step that broke left no verdict file.
rm -f "$tmp/rt/changed.verdict"
verdict test Verdict SYNC=success PYTEST=success EXTRA=skipped VERSIONS=""
if grep -qE '^- not yet confirmed: changed lines ran under the tests\. Why: the judging step did not finish' <<<"$(tail -1 <<<"$sum")" && [ "$rc" = 0 ]; then ok "the judging step left no verdict: not yet confirmed, the Verdict step passes"
else bad "no verdict file" "$sum"; fi
# The recordings are of the releases the workflow pins.
grep -q "coverage\\[toml\\]==7.10.7" "$fx/record.sh" && grep -q 'diff-cover@9.7.1' "$fx/record.sh" \
  && grep -q '^ *coverage==7.10.7 \\$' "$wf" && grep -q '^ *diff-cover==9.7.1 \\$' "$wf" \
  && ok "the fixtures were recorded with the releases the workflow pins" || bad "the pins and the recordings differ: re-record with record.sh"
# The test files left out are the ones diff-size names: the same pattern.
pats="$(grep -h 'TEST = re.compile' "$wf" | sed 's/ *#.*$//; s/^ *//' | sort -u | wc -l | tr -d ' ')"
[ "$pats" = 1 ] && [ "$(grep -c 'TEST = re.compile' "$wf")" = 2 ] && ok "the judging step leaves out diff-size's TEST paths" || bad "the two TEST patterns differ" "$(grep 'TEST = re.compile' "$wf")"
# The judging step never fails the job, and has no `if:` besides !cancelled().
blk="$(sed -n '/- name: Changed lines under the tests/,/run: |/p' "$wf")"
grep -q 'continue-on-error: true' <<<"$blk" && grep -q 'if: \${{ !cancelled() }}' <<<"$blk" && ok "the judging step: continue-on-error, runs after a failed step" || bad "the judging step's keys" "$blk"

# The coverage install step: every file by its hash, into the synced
# environment; a refused install fails the step, which continues on error.
mkdir -p "$tmp/flat" "$tmp/srcl/src"
job_step test "Install coverage" > "$tmp/c.sh" || bad "test / Install coverage: step not found"
rm -f "$tmp/args"*; (cd "$tmp/srcl" && env PATH="$tmp/cbin:$PATH" FAKE_ARGS="$tmp/args" RUNNER_TEMP="$tmp/rt" bash -e "$tmp/c.sh" >/dev/null 2>&1)
grep -qx "uv pip install --python .venv --require-hashes --no-deps -r $tmp/rt/coverage-requirements.txt" "$tmp/args" \
  && ok "coverage installs into the synced environment with --require-hashes" || bad "coverage's install" "$(cat "$tmp/args")"
reqcheck "$tmp/args.coverage-requirements.txt" "coverage and tomli: one version, every file by its sha256" coverage==7.10.7 tomli==2.2.1
grep -qx 'tomli==2.2.1 ; python_version < "3.11" \\' "$tmp/args.coverage-requirements.txt" \
  && ok "tomli, coverage's toml extra, only before Python 3.11 (pyproject.toml settings)" || bad "tomli's marker" "$(cat "$tmp/args.coverage-requirements.txt")"
(cd "$tmp/srcl" && env PATH="$tmp/cbin:$PATH" FAKE_ARGS="$tmp/args" RUNNER_TEMP="$tmp/rt" FAKE_PIP_RC=1 bash -e "$tmp/c.sh" >/dev/null 2>&1) \
  && bad "a refused coverage install: the step passed" || ok "a refused coverage install fails its step (continue-on-error keeps the job)"
blk="$(sed -n '/- name: Install coverage/,/run: |/p' "$wf")"
grep -q 'continue-on-error: true' <<<"$blk" && ok "the install step: continue-on-error" || bad "the install step's keys" "$blk"
rm -f "$tmp/args"*; (cd "$tmp/srcl" && env PATH="$tmp/cbin:$PATH" FAKE_ARGS="$tmp/args" RUNNER_TEMP="$tmp/rt" FAKE_HAS_COV=0 bash -e "$tmp/c.sh" >/dev/null 2>&1); crc=$?
if [ "$crc" = 0 ] && ! grep -q '^uv pip install' "$tmp/args"; then ok "coverage the lock already carries: used as locked, nothing installed over it"
else bad "a locked coverage was installed over (exit $crc)" "$(cat "$tmp/args")"; fi

# The pytest step: under coverage when it installed, `--source=src` with a
# src/ directory and `.` without; plain `uv run pytest` otherwise. A source
# coverage's own configuration names wins: no --source then (#761).
job_step test "pytest on .python-version" > "$tmp/p.sh" || bad "test / pytest on .python-version: step not found"
# The job started just now, with ten minutes to run (#941; tests/test-job-cases.sh).
mkdir -p "$tmp/prt"
pyrun() { rm -f "$tmp/args"*; date +%s > "$tmp/prt/test.started"; (cd "$1" && env PATH="$tmp/cbin:$PATH" FAKE_ARGS="$tmp/args" RUNNER_TEMP="$tmp/prt" LIMIT=10 TEST_MARGIN_SECONDS=120 COV="$2" ${3:+FAKE_SRC_RC="$3"} bash -e "$tmp/p.sh" >"$tmp/plog" 2>&1); prc=$?; }
pyrun "$tmp/srcl" success 0
grep -qx 'uv run --no-sync coverage run -m pytest --durations=15' "$tmp/args" && grep -q 'measured as configured' "$tmp/plog" \
  && ok "pytest, coverage's configuration names a source: no --source, measured as configured" || bad "pytest, configured source" "$(cat "$tmp/args" "$tmp/plog")"
grep -qF '("run:source", "run:source_pkgs", "run:source_dirs")' "$tmp/args.probe" \
  && ok "the question to coverage asks for source, source_pkgs and source_dirs" || bad "the probe" "$(cat "$tmp/args.probe")"
pyrun "$tmp/flat" success 1
grep -qx 'uv run --no-sync coverage run --source=. -m pytest --durations=15' "$tmp/args" && grep -q 'could not read' "$tmp/plog" \
  && ok "coverage's configuration unreadable: today's rule, --source=., and the log says so" || bad "pytest, unreadable configuration" "$(cat "$tmp/args" "$tmp/plog")"
pyrun "$tmp/srcl" success 1
grep -qx 'uv run --no-sync coverage run --source=src -m pytest --durations=15' "$tmp/args" && [ "$prc" = 0 ] \
  && ok "coverage's configuration unreadable, src layout: --source=src, the step does not fail on it" || bad "pytest, unreadable, src (exit $prc)" "$(cat "$tmp/args")"
pyrun "$tmp/flat" failure 0
grep -qx 'uv run pytest --durations=15' "$tmp/args" && [ ! -f "$tmp/args.probe" ] \
  && ok "coverage did not install: plain uv run pytest, coverage not asked" || bad "pytest without coverage, configured" "$(cat "$tmp/args")"
pyrun "$tmp/srcl" success
grep -qx 'uv run --no-sync coverage run --source=src -m pytest --durations=15' "$tmp/args" && grep -qx "coverage's configuration names no source: --source=src" "$tmp/plog" \
  && ok "pytest, src layout, no configured source: under coverage, --source=src, as before #761" || bad "pytest, src layout" "$(cat "$tmp/args" "$tmp/plog")"
pyrun "$tmp/flat" success
grep -qx 'uv run --no-sync coverage run --source=. -m pytest --durations=15' "$tmp/args" && ok "pytest, no src/: under coverage, --source=." || bad "pytest, flat" "$(cat "$tmp/args")"
pyrun "$tmp/flat" failure
grep -qx 'uv run pytest --durations=15' "$tmp/args" && ok "coverage did not install: plain uv run pytest" || bad "pytest without coverage" "$(cat "$tmp/args")"
printf '#!/usr/bin/env bash\nexit 3\n' > "$tmp/cbin/uv3"; cp "$tmp/cbin/uv" "$tmp/cbin/uv.keep"; cp "$tmp/cbin/uv3" "$tmp/cbin/uv"
pyrun "$tmp/srcl" success; [ "$prc" = 3 ] && ok "under coverage the step's exit code is pytest's" || bad "exit code $prc, not 3"
pyrun "$tmp/srcl" failure; [ "$prc" = 3 ] && ok "without coverage the step's exit code is pytest's" || bad "exit code $prc, not 3"
cp "$tmp/cbin/uv.keep" "$tmp/cbin/uv"

echo "-- verdict lines: ci / floor-check"
mkdir -p "$tmp/rt/plinth"
cat > "$tmp/rt/plinth/floor-check.py" <<'PY'
import sys
out = sys.argv[sys.argv.index("--verdicts") + 1]
open(out, "w").write("fail: a\nnot yet confirmed: b 100%; c\n")
print("  FAIL  a")
sys.exit(1)
PY
verdict floor-check "Floor check" GH_TOKEN=x WORKDIR=. EXPECT="" GITHUB_REPOSITORY=o/r
first "the checker's verdict lines open the summary" '^- fail: a$'
[ "$rc" = 1 ] && ok "the step exits with the checker's code" || bad "the step exited $rc, not the checker's 1" "$out"
if grep -qx '::warning::not yet confirmed: b 100%25; c' <<<"$out"; then ok "each not yet confirmed is a ::warning::, % escaped"; else bad "no escaped warning" "$out"; fi
if grep -q '^  FAIL  a$' <<<"$sum"; then ok "the checker's report follows the verdict lines"; else bad "the report is not in the summary" "$sum"; fi
printf 'import sys\nprint("  PASS  partial")\nsys.exit(0)\n' > "$tmp/rt/plinth/floor-check.py"; rm -f "$tmp/rt/floor.verdicts"   # RUNNER_TEMP is fresh per job
verdict floor-check "Floor check" GH_TOKEN=x WORKDIR=. EXPECT="" GITHUB_REPOSITORY=o/r
[ "$rc" != 0 ] && ok "a checker that writes no verdict file fails the step" || bad "no verdict file, and the step passed" "$out"
first "a checker that writes no verdict file: a fail line opens the summary" '^- fail: the floor, the checker wrote no verdicts \(exit 0\)'
if grep -q '^  PASS  partial$' <<<"$sum"; then ok "a checker that writes no verdict file: its report still reaches the summary"; else bad "the partial report is lost" "$sum"; fi
# A read left to /plinth:floor-check is a setting the Actions token never
# reads, in every run: summary only, no annotation (#440, #441). A step
# annotates at most nine lines and says how many more the summary has:
# GitHub drops a step's annotations past ten with no notice.
fake_verdicts() { # <verdict lines...> -- a checker that writes them and passes
  { echo 'import sys'; echo 'out = sys.argv[sys.argv.index("--verdicts") + 1]'
    printf 'open(out, "w").write(%s)\n' "$(python3 -c 'import json, sys; print(json.dumps("".join(a + "\n" for a in sys.argv[1:])))' "$@")"
    echo 'print("  PASS  x")'; } > "$tmp/rt/plinth/floor-check.py"
  rm -f "$tmp/rt/floor.verdicts"
}
left=(); for s in "push protection" "ruleset 1: bypass actors" "CodeQL default setup languages" "squash commit settings"; do
  left+=("not yet confirmed: $s not read here; left to /plinth:floor-check"); done
fake_verdicts "pass: the floor, no FAIL in what this run read" "${left[@]}" "not yet confirmed: labels not verified; a run that can read it confirms it"
verdict floor-check "Floor check" GH_TOKEN=x WORKDIR=. EXPECT="" GITHUB_REPOSITORY=o/r
if [ "$(grep -c '^::warning::' <<<"$out")" = 1 ] && grep -qx '::warning::not yet confirmed: labels not verified; a run that can read it confirms it' <<<"$out"; then
  ok "reads left to /plinth:floor-check: no annotation; the other not yet confirmed: one"
else bad "expected exactly one ::warning::, the labels line" "$out"; fi
if [ "$(grep -c '^- not yet confirmed: ' <<<"$sum")" = 5 ] && [ "$(grep -c '; left to /plinth:floor-check$' <<<"$sum")" = 4 ]; then ok "reads left to /plinth:floor-check: still in the summary, unchanged"
else bad "the summary lost a line left to /plinth:floor-check" "$sum"; fi
[ "$rc" = 0 ] && ok "reads left to /plinth:floor-check: the step passes" || bad "the step exited $rc" "$out"
twelve=(); for i in $(seq 1 12); do twelve+=("not yet confirmed: item $i; a run that can read it confirms it"); done
fake_verdicts "pass: the floor" "${twelve[@]}"
verdict floor-check "Floor check" GH_TOKEN=x WORKDIR=. EXPECT="" GITHUB_REPOSITORY=o/r
if [ "$(grep -c '^::warning::' <<<"$out")" = 10 ] && [ "$(grep -c '^::warning::not yet confirmed: item [1-9];' <<<"$out")" = 9 ] \
  && [ "$(grep '^::warning::' <<<"$out" | tail -1)" = '::warning::3 more not yet confirmed lines are in the job summary' ]; then
  ok "twelve not yet confirmed: nine annotated, then one that says three more are in the summary"
else bad "twelve not yet confirmed: expected items 1-9 and '3 more'" "$out"; fi
if [ "$(grep -c '^- not yet confirmed: item ' <<<"$sum")" = 12 ]; then ok "twelve not yet confirmed: the summary carries all twelve"
else bad "twelve not yet confirmed: the summary does not carry all twelve" "$sum"; fi
[ "$rc" = 0 ] && ok "twelve not yet confirmed: the step passes" || bad "the step exited $rc" "$out"
# Every job's helper is the same text, so the cap and the marker hold in each:
# one per job, the two web-only jobs (#614), code-growth (#705), web-audit
# (#709), pr-title's description step (#781) and home path step (#1396), and diff-size's conflict-marker
# step (#936) included; and the block a failing job ends with (#1098).
helpers="$(grep -E '^ +(nw=0;|ends\(\) |say\(\) )' "$wf" | sed 's/^ *//' | sort | uniq -c)"
if [ "$(wc -l <<<"$helpers" | tr -d ' ')" = 3 ] && [ "$(awk '{print $1}' <<<"$helpers" | sort -u | wc -l | tr -d ' ')" = 1 ] \
  && [ "$(awk 'NR==1{print $1}' <<<"$helpers")" = 16 ]; then
  ok "every step that writes verdicts defines the same capped say helper ($(awk 'NR==1{print $1}' <<<"$helpers") steps)"
else bad "the say helpers differ between steps, or a step lacks the cap" "$helpers"; fi
fake_verdicts "fail: a" "${twelve[@]}"; sed -i.bak 's/^print("  PASS  x")$/print("  FAIL  a"); sys.exit(1)/' "$tmp/rt/plinth/floor-check.py"
verdict floor-check "Floor check" GH_TOKEN=x WORKDIR=. EXPECT="" GITHUB_REPOSITORY=o/r
[ "$rc" = 1 ] && ok "past the cap, the step still exits with the checker's code" || bad "past the cap, the step exited $rc, not 1" "$out"
grep -qx '::warning::3 more not yet confirmed lines are in the job summary' <<<"$out" && ok "past the cap, a failing step still says how many more" || bad "a failing step lost the 'more' line" "$out"

echo "-- verdict lines: ci / pr-title"
verdict pr-title "Check the title" TITLE=""
first "not a pull request: pass, does not apply" '^- pass: PR title and description, do not apply \(not a pull request'
verdict pr-title "Check the title" TITLE="feat(x): a thing"
first "a conventional title: pass" '^- pass: PR title follows the convention$'
verdict pr-title "Check the title" TITLE="feat: a thing (#12)"
first "a trailing number: fail, first" '^- fail: PR title, it ends in a number$'
verdict pr-title "Check the title" TITLE="Add a thing"
first "not Conventional Commits: fail, first" '^- fail: PR title, it is not Conventional Commits$'
[ "$rc" != 0 ] && ok "not Conventional Commits: the step still fails" || bad "a bad title passed" "$out"

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
