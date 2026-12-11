#!/usr/bin/env bash
# scripts/adopt-merge.py (#1115): the merge plan for files a repository plinth did
# not make already had, read against the template's render. No network: the render
# is a folder written here, as adopt-preview.sh --keep would leave one.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "adopt-merge-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
merge="$root/scripts/adopt-merge.py"

pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$work/out" 2>/dev/null | head -40; }
run() { python3 "$merge" --render "$render" --root "$repo" "$@" > "$work/out" 2> "$work/err"; rc=$?; }
refused() { # <description> [args...]
  local d="$1"; shift; run "$@"
  [ "$rc" = 1 ] && [ ! -s "$work/out" ] && grep -qF "nothing printed" "$work/err" && ok "$d" || bad "$d (rc $rc)"
}

# An adopted repository: its own .gitignore, README, LICENSE, code and pyproject.toml, and the
# record the adopt pull request wrote, keeping the README and pyproject.toml.
repo="$work/project"; mkdir -p "$repo/src"
printf 'dist/\n*.log\n# mine\n.venv\n' > "$repo/.gitignore"
printf '# my project\n\nWhat it does.\n\n### development\n\nmake run\n\n## Usage\n\nrun it\n' > "$repo/README.md"
printf 'Apache License 2.0\n' > "$repo/LICENSE"; printf 'print(1)\n' > "$repo/src/app.py"
printf '[project]\nname = "mine"\n' > "$repo/pyproject.toml"; printf '# Changelog\n' > "$repo/CHANGELOG.md"
cat > "$repo/.plinth-adoption.yml" <<'REC'
schema: 1
plinth: v2.50.0
origin: none
archetype: cli
started: 2026-12-02
step: files
wall_due: 2027-01-01
kept:
  - id: FC-A02
    path: "README.md"
    reason: deliberately-different
    why: "the repository's own file, left untouched by the adopt pull request"
  - id: FC-C01
    path: "pyproject.toml"
    reason: deliberately-different
    why: "the repository's own file, left untouched by the adopt pull request"
REC
git -C "$repo" init -q && git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm init
render="$work/render"; mkdir -p "$render/src" "$render/tests"
printf '# Python\n__pycache__/\n.venv\n!dist/\n*.log\n.env\n' > "$render/.gitignore"
printf '# mine\n\nA project.\n\n## Development\n\nuv sync\n\n## Usage\n\nthe template says\n\n## Security\n\nsee SECURITY.md\n\n```sh\n## not a heading\n```\n\n### Reporting\n\nemail\n\n## Licence\n\nMIT\n' > "$render/README.md"
printf 'MIT License\n' > "$render/LICENSE"; printf 'print(2)\n' > "$render/src/app.py"
printf '[project]\nname = "x"\n' > "$render/pyproject.toml"; printf '# Changelog\n' > "$render/CHANGELOG.md"
printf 'x\n' > "$render/AGENTS.md"; printf 'answers\n' > "$render/.copier-answers.yml"
before="$(git -C "$repo" status --porcelain=v1 --ignored; git -C "$repo" rev-parse HEAD; cksum "$repo/.gitignore" "$repo/README.md" "$repo/.plinth-adoption.yml")"

echo "-- the plan: stays, comes in, conflict, for each file both have"
run --plan
[ "$rc" = 0 ] && grep -qxF ".gitignore: merged" "$work/out" && grep -qxF "README.md: merged" "$work/out" \
  && grep -qxF "LICENSE: not merged: a licence is never overwritten" "$work/out" \
  && grep -qxF "    the template's licence text differs from yours; yours is kept and the template's is not written" "$work/out" \
  && grep -qxF "src/app.py: not merged: the project's code and tests are never touched" "$work/out" \
  && grep -qxF "pyproject.toml: nothing to merge: no table of the template's is missing from yours" "$work/out" \
  && grep -qxF "    \`[project]\` \`name\`: yours stays; the template's line is \`name = \"x\"\`" "$work/out" \
  && grep -qxF "CHANGELOG.md: nothing to merge: the same as the template's" "$work/out" \
  && ! grep -qF "AGENTS.md" "$work/out" && ! grep -qF ".copier-answers.yml" "$work/out" \
  && ok "each file both have, with its verdict: merged, a licence never overwritten, code never touched, a later step, the same" || bad "plan verdicts (rc $rc)"
grep -qxF "    \`!dist/\`: it would undo a line of yours; not added" "$work/out" && grep -qxF "    \`__pycache__/\`" "$work/out" \
  && grep -qxF "    the section \`## Security\`" "$work/out" && grep -qxF "    the section \`## Licence\`" "$work/out" \
  && ! grep -qF "## Usage" "$work/out" && ! grep -qF "## Development" "$work/out" && ! grep -qF "not a heading" "$work/out" \
  && ok "comes in and conflict lines: the template's lines and sections the repository lacks, a line that would undo one of its own" || bad "comes in / conflict"
grep -qxF ".plinth-adoption.yml: \`README.md\` (\`FC-A02\`) leave kept" "$work/out" && ok "the plan says which kept file leaves kept" || bad "kept line"

echo "-- the merged text: the repository's every byte first, then only what it lacks"
run --file .gitignore; gi="$(cat "$work/out")"
[ "$rc" = 0 ] && [ "$(head -c "$(wc -c < "$repo/.gitignore")" "$work/out")" = "$(cat "$repo/.gitignore")" ] \
  && [ "$(tail -n +5 "$work/out")" = "$(printf "\n# From plinth's template\n__pycache__/\n.env")" ] \
  && ok ".gitignore: yours as it was, then the template's lines you lack under one comment; no duplicate, no conflicting line" || bad ".gitignore merged: $gi"
run --file README.md
mine_len="$(wc -c < "$repo/README.md")"
[ "$rc" = 0 ] && [ "$(head -c "$mine_len" "$work/out")" = "$(cat "$repo/README.md")" ] \
  && ! grep -qF "## Development" "$work/out" && ! grep -qF "uv sync" "$work/out" \
  && [ "$(grep -c '^## Usage' "$work/out")" = 1 ] && ! grep -qF "the template says" "$work/out" \
  && [ "$(tail -n +12 "$work/out")" = "$(printf '\n## Security\n\nsee SECURITY.md\n\n```sh\n## not a heading\n```\n\n### Reporting\n\nemail\n\n## Licence\n\nMIT')" ] \
  && ok "README.md: all of yours, then each of the template's ## sections no heading of yours has (### development counts), whole: a fence and a ### inside it kept" || bad "README merged"
run --paths
[ "$rc" = 0 ] && [ "$(cat "$work/out")" = "$(printf 'merge\t.gitignore\nmerge\tREADME.md')" ] && ok "--paths: the merged files only" || bad "--paths"

run --body
[ "$rc" = 0 ] && head -1 "$work/out" | grep -qF "Merges plinth's template into files this repository already had" \
  && grep -qxF '```text' "$work/out" && grep -qxF "README.md: merged" "$work/out" && [ "$(tail -1 "$work/out")" = '```' ] \
  && ! grep -qF "Nothing is written before your yes" "$work/out" \
  && ok "--body: what it does, then the plan's lines in a fence" || bad "--body"

echo "-- the record: a merged kept file leaves kept, every other line as it was"
run --record; cp "$work/out" "$work/record"
diff <(cat "$repo/.plinth-adoption.yml") "$work/record" | grep -E '^[<>]' > "$work/diff"
[ "$rc" = 0 ] && [ "$(grep -c '^<' "$work/diff")" = 4 ] && ! grep -q '^>' "$work/diff" && grep -qxF "  - id: FC-C01" "$work/record" \
  && ok "README.md's entry taken out, pyproject.toml's kept, nothing else changed" || { cp "$work/diff" "$work/out"; bad "record"; }
adopt="$work/adopted"; cp -R "$repo" "$adopt"; cp "$work/record" "$adopt/.plinth-adoption.yml"
python3 "$root/scripts/floor-check.py" --root "$adopt" --print-adoption > "$work/adopt.json" 2>/dev/null \
  && python3 "$root/tests/lib/json-schema-check.py" "$root/scripts/plinth-adoption.schema.json" "$work/adopt.json" > /dev/null 2>&1 \
  && ok "floor-check reads the record after, and it passes the schema" || bad "record after"
# Every kept file merged: kept is the empty list.
one="$work/one"; cp -R "$repo" "$one"; python3 - "$one/.plinth-adoption.yml" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
open(p, "w").write(t[:t.index("  - id: FC-C01")])
PY
git -C "$one" -c user.name=t -c user.email=t@t commit -qam one
python3 "$merge" --render "$render" --root "$one" --record > "$work/out" 2>&1
grep -qxF "kept: []" "$work/out" && ! grep -qF "FC-A02" "$work/out" && ok "the last kept file merged: kept: []" || bad "empty kept"

[ "$(git -C "$repo" status --porcelain=v1 --ignored; git -C "$repo" rev-parse HEAD; cksum "$repo/.gitignore" "$repo/README.md" "$repo/.plinth-adoption.yml")" = "$before" ] \
  && ok "the repository is as it was: nothing written" || bad "the repository changed"

echo "-- forms the reading must not miss (#1115 review)"
# A setext heading counts as a heading of the repository's; a negation written with or
# without a leading or trailing slash still undoes the repository's own line.
forms="$work/forms"; cp -R "$repo" "$forms"
printf 'My tool\n=======\n\nSecurity\n--------\n\nmine\n\n---\n\nnot a heading above\n' > "$forms/README.md"
printf 'dist/\n' > "$forms/.gitignore"; git -C "$forms" -c user.name=t -c user.email=t@t commit -qam forms
formsr="$work/forms-render"; cp -R "$render" "$formsr"; printf '!/dist/\n!dist\nbuild/\n' > "$formsr/.gitignore"
python3 "$merge" --render "$formsr" --root "$forms" --plan > "$work/out" 2>&1
grep -qxF "    the section \`## Licence\`" "$work/out" && ! grep -qF "the section \`## Security\`" "$work/out" \
  && grep -qxF "    \`!/dist/\`: it would undo a line of yours; not added" "$work/out" && grep -qxF "    \`!dist\`: it would undo a line of yours; not added" "$work/out" \
  && grep -qxF "    \`build/\`" "$work/out" \
  && ok "a setext heading is one of the repository's; !/dist/ and !dist undo its dist/ (a conflict, not added)" || bad "setext and negation forms"

# A four-backtick fence holding a three-backtick one: the inner fence does not close the outer,
# so a "## Security" inside it is not a heading of the repository's (#1541 review).
fence4="$work/fence4"; cp -R "$repo" "$fence4"
printf '# my project\n\n````md\n```python\n## Security\n```\n````\n\n~~~\n## Licence\n~~~~\n' > "$fence4/README.md"
git -C "$fence4" -c user.name=t -c user.email=t@t commit -qam fence4
python3 "$merge" --render "$render" --root "$fence4" --plan > "$work/out" 2>&1
grep -qxF "    the section \`## Security\`" "$work/out" && grep -qxF "    the section \`## Licence\`" "$work/out" \
  && ok "a ## line inside a longer fence, or a ~~~ fence closed by a longer one, is not a heading: the template's section comes in" || bad "fence length"

# A README that ends inside a fence never closed: a section appended would read as code, so
# it is not merged, shown as a check needed, and stays in kept (fail-safe; #1541 review).
openf="$work/openf"; cp -R "$repo" "$openf"; printf '# my project\n\n```python\nprint(1)\n' > "$openf/README.md"
git -C "$openf" -c user.name=t -c user.email=t@t commit -qam openf
python3 "$merge" --render "$render" --root "$openf" --plan > "$work/out" 2>&1
plan_open="$(cat "$work/out")"
python3 "$merge" --render "$render" --root "$openf" --record > "$work/rec-open" 2>&1
python3 "$merge" --render "$render" --root "$openf" --paths > "$work/paths-open" 2>&1
grep -qxF "README.md: check needed: yours: it ends inside a code fence that is not closed, so a section appended would read as code; not merged" <<<"$plan_open" \
  && ! grep -qF "README.md" "$work/paths-open" && grep -qxF "  - id: FC-A02" "$work/rec-open" \
  && ok "a README ending inside an unclosed fence: check needed, not merged, still kept" || { printf '%s\n' "$plan_open" > "$work/out"; bad "unclosed fence"; }

# Headings not read with certainty, on either side: an HTML comment or block outside fences
# is a check needed, not merged, and README.md stays kept (fail-safe; #1541 review round 3).
# An autolink at the start of a line is not HTML, and a heading indented up to three spaces
# is one of the repository's.
for c in "comment|yours: line 3|# my project\n\n<!--\n## Security\nTODO\n-->\n" \
         "block|yours: line 3|# my project\n\n<details>\n\n## Security\n\n</details>\n" \
         "pi|yours: line 3|# my project\n\n<?php echo 1; ?>\n"; do
  IFS='|' read -r label where text <<<"$c"
  h="$work/html-$label"; cp -R "$repo" "$h"; printf "$text" > "$h/README.md"
  git -C "$h" -c user.name=t -c user.email=t@t commit -qam html
  python3 "$merge" --render "$render" --root "$h" --plan > "$work/out" 2>&1
  python3 "$merge" --render "$render" --root "$h" --record > "$work/rec-html" 2>&1
  grep -qxF "README.md: check needed: $where starts an HTML block or comment, whose headings are not read here; not merged" "$work/out" \
    && grep -qxF "  - id: FC-A02" "$work/rec-html" \
    && ok "an HTML $label in yours: check needed, not merged, still kept" || bad "html $label"
done
hr="$work/html-render"; cp -R "$render" "$hr"; printf '# x\n\n## Security\n\n<div>\n\n## Hidden\n\n</div>\n' > "$hr/README.md"
python3 "$merge" --render "$hr" --root "$repo" --plan > "$work/out" 2>&1
grep -qxF "README.md: check needed: the template's: line 5 starts an HTML block or comment, whose headings are not read here; not merged" "$work/out" \
  && ok "an HTML block in the template's: check needed too" || bad "html in the template's"
al="$work/autolink"; cp -R "$repo" "$al"; printf '# my project\n\n<https://example.org> is the site.\n\n   ## Security\n' > "$al/README.md"
git -C "$al" -c user.name=t -c user.email=t@t commit -qam al
python3 "$merge" --render "$render" --root "$al" --plan > "$work/out" 2>&1
grep -qxF "README.md: merged" "$work/out" && ! grep -qF "the section \`## Security\`" "$work/out" && grep -qxF "    the section \`## Licence\`" "$work/out" \
  && ok "an autolink is not HTML, and a heading indented three spaces is yours: merged without it" || bad "autolink and indented heading"

echo "-- pyproject.toml: the template's tables yours lacks appended, yours never rewritten (Decided 2026-12-11)"
variant() { # <name>: a copy of the repository, to change and commit
  v="$work/v-$1"; rm -rf "$v"; cp -R "$repo" "$v"; }
commit() { git -C "$v" -c user.name=t -c user.email=t@t add -A && git -C "$v" -c user.name=t -c user.email=t@t commit -qm v; }
vrender() { # <name>: a copy of the render
  vr="$work/r-$1"; rm -rf "$vr"; cp -R "$render" "$vr"; }
mplan() { python3 "$merge" --render "$vr" --root "$v" "$@" > "$work/out" 2> "$work/err"; rc=$?; }
nottoml="$work/no-tomllib"; mkdir -p "$nottoml"; printf 'raise ImportError("not in this Python")\n' > "$nottoml/tomllib.py"

variant py; vrender py
printf '[project]\nname = "mine"\ndependencies = ["requests>=2"]\n\n[tool.black]\nline-length = 88\n' > "$v/pyproject.toml"; commit
printf '[project]\nname = "x"\nrequires-python = ">=3.12"\ndependencies = ["requests>=2"]\n\n# Lint settings, read by ruff.\n[tool.ruff]\nline-length = 100\n\n[tool.ruff.lint]\nselect = ["E"]\n' > "$vr/pyproject.toml"
mplan --plan; cp "$work/out" "$work/plan-py"
grep -qxF "pyproject.toml: merged" "$work/plan-py" && grep -qxF "    the table \`[tool.ruff]\`" "$work/plan-py" && grep -qxF "    the table \`[tool.ruff.lint]\`" "$work/plan-py" \
  && grep -qxF "    \`[project]\` \`name\`: yours stays; the template's line is \`name = \"x\"\`" "$work/plan-py" \
  && grep -qxF "    \`[project]\` \`requires-python\`: only the template's has it (\`requires-python = \">=3.12\"\`); not added" "$work/plan-py" \
  && ! grep -qF "dependencies" "$work/plan-py" \
  && ok "the plan: each table appended, a differing key yours stays, a key only the template's has not added" || { cp "$work/plan-py" "$work/out"; bad "pyproject plan"; }
mplan --file pyproject.toml
mine_len="$(wc -c < "$v/pyproject.toml")"
[ "$rc" = 0 ] && [ "$(head -c "$mine_len" "$work/out")" = "$(cat "$v/pyproject.toml")" ] \
  && [ "$(tail -n +7 "$work/out")" = "$(printf '\n# Lint settings, read by ruff.\n[tool.ruff]\nline-length = 100\n\n[tool.ruff.lint]\nselect = ["E"]')" ] \
  && ok "the merged file: all of yours byte for byte, then the tables with the comment above them" || bad "pyproject merged"
mplan --record
grep -qxF "  - id: FC-C01" "$work/out" && grep -qxF ".plinth-adoption.yml: \`pyproject.toml\` stays kept: a conflict is left" "$work/plan-py" \
  && ok "a conflict left: pyproject.toml stays kept, and the plan says so" || bad "kept with a conflict"
variant pyclean; vrender pyclean; printf '[project]\nname = "x"\n' > "$v/pyproject.toml"; commit
printf '[project]\nname = "x"\n\n[tool.ruff]\nline-length = 100\n' > "$vr/pyproject.toml"
mplan --record; rec="$(cat "$work/out")"; mplan --plan
! grep -qF "FC-C01" <<<"$rec" && grep -qxF "pyproject.toml: merged" "$work/out" && ! grep -qF "stays kept" "$work/out" \
  && ok "no conflict left: pyproject.toml leaves kept" || bad "leaves kept"
variant pypkg; vrender pypkg
printf '[tool.poetry]\nname = "mine"\nversion = "1.2.0"\n' > "$v/pyproject.toml"; commit
printf '[project]\nname = "x"\nversion = "0.1.0"\n\n[project.urls]\nHomepage = "https://example.org"\n\n[build-system]\nrequires = ["hatchling"]\n\n[tool.ruff]\nline-length = 100\n' > "$vr/pyproject.toml"
mplan --plan; cp "$work/out" "$work/plan-pkg"; mplan --file pyproject.toml
grep -qxF "    the table \`[tool.ruff]\`" "$work/plan-pkg" && ! grep -qF "the table \`[project" "$work/plan-pkg" && ! grep -qF "the table \`[build-system]\`" "$work/plan-pkg" \
  && grep -qxF "    \`[project]\`: packaging metadata, never appended; not added" "$work/plan-pkg" \
  && grep -qxF "    \`[project.urls]\`: packaging metadata, never appended; not added" "$work/plan-pkg" \
  && grep -qxF "    \`[build-system]\`: packaging metadata, never appended; not added" "$work/plan-pkg" \
  && ! grep -qF "hatchling" "$work/out" && ! grep -qF "[project" "$work/out" && grep -qF "pyproject.toml\` stays kept" "$work/plan-pkg" \
  && ok "no [project] or [build-system] of yours (a Poetry package): neither appended, each reported; [tool.ruff] appended; still kept" || { cp "$work/plan-pkg" "$work/out"; bad "packaging tables"; }
variant pyinline; vrender pyinline; printf '[project]\nname = "x"\n\n[tool]\nruff = { line-length = 88 }\n' > "$v/pyproject.toml"; commit
printf '[project]\nname = "x"\n\n[tool.ruff.lint]\nselect = ["E"]\n' > "$vr/pyproject.toml"
mplan --plan; mplan --paths
grep -qxF "merge	.gitignore" "$work/out" && ! grep -qF "pyproject" "$work/out" && mplan --plan \
  && grep -qxF "pyproject.toml: check needed: with the template's tables appended it does not read as yours plus those tables; not merged" "$work/out" \
  && ok "a table appended that would not read (yours an inline table): check needed, the file as it was" || bad "re-read fails"
variant pyarr; vrender pyarr; printf '[project]\nname = "x"\n' > "$v/pyproject.toml"; commit
printf '[project]\nname = "x"\n\n[[tool.mypy.overrides]]\nmodule = "a"\n' > "$vr/pyproject.toml"
mplan --plan
grep -qxF "    \`[[tool.mypy.overrides]]\`: a table this does not read; not added" "$work/out" && ok "an array of tables: reported, not added" || bad "array of tables"
variant pybad; vrender pybad; printf '[project\nname = "x"\n' > "$v/pyproject.toml"; commit
mplan --plan
grep -qxF "pyproject.toml: check needed: yours or the template's does not read as TOML; not merged" "$work/out" && ok "yours does not read as TOML: check needed" || bad "bad toml"
variant py; vrender py; printf '[project]\nname = "mine"\n' > "$v/pyproject.toml"; commit
printf '[project]\nname = "x"\n\n[tool.ruff]\nline-length = 100\n' > "$vr/pyproject.toml"
PYTHONPATH="$nottoml" python3 "$merge" --render "$vr" --root "$v" --plan > "$work/out" 2>&1
grep -qxF "pyproject.toml: check needed: this Python cannot read TOML (no tomllib before 3.11): run the plan again with Python 3.11 or later; not merged" "$work/out" \
  && ok "no tomllib: check needed, saying to run it again with Python 3.11 or later" || bad "no tomllib"

echo "-- requirements.txt: compared whole with [project] dependencies, removed only on --remove (Decided 2026-12-11)"
req() { # <name> <requirements.txt> <dependencies array>: a repository with both
  variant "$1"; printf -- "$2" > "$v/requirements.txt"
  printf '[project]\nname = "x"\ndependencies = %s\n' "$3" > "$v/pyproject.toml"; commit; vr="$render"; }
req same '# runtime\nRequests[Socks,security] >= 2.0, <3 ; python_version >= '"'"'3.9'"'"'\n\nclick==8.1.7  # cli\n' \
  '["click == 8.1.7", "requests[security,socks]<3,>=2.0; python_version >= \"3.9\""]'
mplan --plan
grep -qxF "requirements.txt: offered for removal: the same requirements as \`pyproject.toml\`'s \`[project]\` \`dependencies\`; removed only with \`--remove requirements.txt\`" "$work/out" \
  && mplan --paths && ! grep -qF "requirements.txt" "$work/out" \
  && ok "the same requirements (name per PEP 503, extras, specifiers and marker in any order; comments left out): offered, not removed unasked" || bad "same"
mplan --remove requirements.txt --plan; p1="$(cat "$work/out")"; mplan --remove requirements.txt --paths
grep -qxF "requirements.txt: removed: the same requirements as \`pyproject.toml\`'s \`[project]\` \`dependencies\`" <<<"$p1" && grep -qxF "remove	requirements.txt" "$work/out" \
  && ok "--remove requirements.txt: the plan removes it" || bad "--remove"
mplan --remove requirements.txt --body
head -1 "$work/out" | grep -qF "\`requirements.txt\` is removed: it says what \`pyproject.toml\`'s \`[project]\` \`dependencies\` say." \
  && ok "--body says requirements.txt is removed, in its prose" || bad "body removal"
for c in "spec|requests>=2.0,<4\n|[\"requests<3,>=2.0\"]|only in \`requirements.txt\`: \`requests>=2.0,<4\`" \
         "extra|requests[socks]>=2\n|[\"requests>=2\"]|only in \`pyproject.toml\`: \`requests>=2\`" \
         "marker|requests>=2; sys_platform == \"linux\"\n|[\"requests>=2\"]|only in \`requirements.txt\`: \`requests>=2; sys_platform == \"linux\"\`"; do
  IFS='|' read -r label rt deps line <<<"$c"; req "d-$label" "$rt" "$deps"; mplan --plan
  grep -qxF "requirements.txt: not offered for removal: it differs from \`pyproject.toml\`'s \`[project]\` \`dependencies\`" "$work/out" && grep -qxF "    $line" "$work/out" \
    && ok "a different $label: not offered, the line only one side has named" || bad "differs: $label"
done
for c in "opt|-r base.txt\nrequests\n|line 1 is an option line (\`-r base.txt\`)" \
         "index|--index-url https://example.org/simple\nrequests\n|line 1 is an option line (\`--index-url https://example.org/simple\`)" \
         "hash|requests==2.0 --hash=sha256:abc\n|line 1 does not read as a requirement (\`requests==2.0 --hash=sha256:abc\`)" \
         "url|pkg @ https://example.org/pkg.whl\n|line 1 is a URL, a path or a VCS line, or goes on (\`pkg @ https://example.org/pkg.whl\`)" \
         "vcs|git+https://example.org/pkg.git\n|line 1 is a URL, a path or a VCS line, or goes on (\`git+https://example.org/pkg.git\`)" \
         "bad|requests >>> 2\n|line 1 does not read as a requirement (\`requests >>> 2\`)"; do
  IFS='|' read -r label rt why <<<"$c"; req "u-$label" "$rt" '["requests"]'; mplan --plan
  grep -qxF "requirements.txt: check needed: $why; not offered for removal" "$work/out" && ok "a $label line: check needed" || bad "unsure: $label"
done
req named 'requests>=2\n' '["requests>=2"]'; mkdir -p "$v/.github/workflows"
printf 'COPY requirements.txt .\n' > "$v/Dockerfile"; printf 'run: pip install -r requirements.txt\n' > "$v/.github/workflows/build.yml"; commit
mplan --plan
grep -qxF "requirements.txt: not offered for removal: the same requirements as \`pyproject.toml\`'s, but other tracked files name it" "$work/out" \
  && grep -qxF "    \`.github/workflows/build.yml\` names \`requirements.txt\`" "$work/out" && grep -qxF "    \`Dockerfile\` names \`requirements.txt\`" "$work/out" \
  && ok "the same, but a Dockerfile and a workflow name it: not offered, both named" || bad "named elsewhere"
python3 "$merge" --render "$vr" --root "$v" --remove requirements.txt --plan > "$work/out" 2> "$work/err"
[ "$?" = 1 ] && [ ! -s "$work/out" ] && grep -qF "does not offer it for removal" "$work/err" && ok "--remove for a file not offered: refused, nothing printed" || bad "remove refused"
# What "the same" and "nothing else uses it" must not miss (#1544 review): quoted marker text is
# compared as written; a symlink to it, a file naming it in another encoding or case or past
# 1 MB, a glob that could match it, a tool that reads it by its presence, or a submodule
# whose files are not read, each keep it from being offered.
req quoted 'demo; platform_version == "#1 SMP  PREEMPT"\n' '["demo; platform_version == \"#1 SMP PREEMPT\""]'
mplan --plan
grep -qxF "requirements.txt: not offered for removal: it differs from \`pyproject.toml\`'s \`[project]\` \`dependencies\`" "$work/out" \
  && ok "two spaces inside a quoted marker value are not one: not the same" || bad "quoted marker"
req quoted2 'demo; python_version>="3.9"\n' '["demo ; python_version >= '"'"'3.9'"'"'"]'
mplan --plan
grep -qF "requirements.txt: offered for removal" "$work/out" && ok "spacing and quote marks outside the quoted value do not count" || bad "marker outside quotes"
req symlink 'requests>=2\n' '["requests>=2"]'; ln -s requirements.txt "$v/deploy.txt"; printf 'RUN pip install -r deploy.txt\n' > "$v/Dockerfile"; commit
mplan --plan
grep -qxF "    \`deploy.txt\` is a symlink to \`requirements.txt\`" "$work/out" && grep -qF "requirements.txt: not offered for removal" "$work/out" \
  && ok "a tracked symlink to it: not offered, the symlink named" || bad "symlink"
for c in "latin1|Procfile.in|\xe9 pip install -r requirements.txt\n|names \`requirements.txt\`" \
         "case|Makefile|install:\n\tpip install -r REQUIREMENTS.TXT\n|names \`requirements.txt\`" \
         "glob|Dockerfile|COPY *.txt /app/\n|names \`requirements.txt\`" \
         "presence|Procfile|web: gunicorn app:app\n|is read by a tool that uses it by its presence"; do
  IFS='|' read -r label file body how <<<"$c"
  req "n-$label" 'requests>=2\n' '["requests>=2"]'; printf -- "$body" > "$v/$file"; commit; mplan --plan
  grep -qxF "    \`$file\` $how" "$work/out" \
    && grep -qF "requirements.txt: not offered for removal" "$work/out" && ok "$label: not offered, $file named" || bad "named: $label"
done
# A file in UTF-16 or UTF-32 holds the name with NUL bytes between its letters (#1544 review
# round 2): read with the NULs left out. An image beside it does not make it a check needed.
for enc in utf-16 utf-16-be utf-32; do
  req "w-$enc" 'requests>=2\n' '["requests>=2"]'
  python3 -c "import sys; open(sys.argv[1],'wb').write('pip install -r requirements.txt\r\n'.encode(sys.argv[2]))" "$v/install.ps1" "$enc"
  printf '\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\x01\0' > "$v/logo.png"; commit; mplan --plan
  grep -qxF "    \`install.ps1\` names \`requirements.txt\`" "$work/out" && ! grep -qF "logo.png" "$work/out" \
    && ok "$enc: the name found, the file named; a binary image beside it named nowhere" || bad "encoding: $enc"
done
req image 'requests>=2\n' '["requests>=2"]'; printf '\x89PNG\r\n\x1a\n\0\0\0\rIHDR' > "$v/logo.png"; commit; mplan --plan
grep -qF "requirements.txt: offered for removal" "$work/out" && ok "a binary image alone: still offered" || bad "image alone"
req big 'requests>=2\n' '["requests>=2"]'; python3 -c "import sys; open(sys.argv[1],'w').write('x'*1_100_000 + '\npip install -r requirements.txt\n')" "$v/setup.sh"; commit
mplan --plan
grep -qxF "    \`setup.sh\` names \`requirements.txt\`" "$work/out" && ok "a file past 1 MB is read too" || bad "big file"
req sub 'requests>=2\n' '["requests>=2"]'; inner="$work/inner"; rm -rf "$inner"; git init -q "$inner"; printf 'x\n' > "$inner/f"
git -C "$inner" -c user.name=t -c user.email=t@t add -A; git -C "$inner" -c user.name=t -c user.email=t@t commit -qm i
git -C "$v" -c protocol.file.allow=always submodule add -q "$inner" vendor/inner 2>/dev/null; commit
mplan --plan
grep -qxF "requirements.txt: check needed: a submodule (\`vendor/inner\`) is not read, so what uses \`requirements.txt\` is not known; not offered for removal" "$work/out" \
  && ok "a submodule: check needed" || bad "submodule"
req notoml 'requests>=2\n' '["requests>=2"]'
PYTHONPATH="$nottoml" python3 "$merge" --render "$vr" --root "$v" --plan > "$work/out" 2>&1
grep -qxF "requirements.txt: check needed: this Python cannot read TOML (no tomllib before 3.11): run the plan again with Python 3.11 or later; not offered for removal" "$work/out" \
  && ok "no tomllib: requirements.txt is a check needed too" || bad "requirements no tomllib"

echo "-- an overlapping workflow: offered for removal only when ci.yml does all it does, nothing names it, and ci is green (Decided 2026-12-11)"
CIYML='name: ci\non: [push, pull_request]\njobs:\n  ci:\n    uses: coolbress/plinth/.github/workflows/python-ci.yml@v1\n'
TESTYML='name: Tests\non:\n  push:\n    branches: [main]\n  pull_request:\njobs:\n  test:\n    name: Unit tests\n    runs-on: ubuntu-latest\n    permissions:\n      contents: read\n    steps:\n      - uses: actions/checkout@v4\n      - uses: actions/setup-python@v5\n        with:\n          python-version: "3.12"\n          cache: pip\n      - uses: astral-sh/setup-uv@v5\n      - name: Install\n        run: |\n          uv sync --locked\n\n      - run: pytest -q  # the tests\n      - run: ruff check .\n  types:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: astral-sh/setup-uv@v5\n      - run: uv run mypy .\n'
wf() { # <name> <test.yml text>: a repository with the template's ci.yml and its own test.yml
  variant "w-$1"; vrender "w-$1"; mkdir -p "$v/.github/workflows" "$vr/.github/workflows"
  printf -- "$CIYML" > "$vr/.github/workflows/ci.yml"; cp "$vr/.github/workflows/ci.yml" "$v/.github/workflows/ci.yml"
  printf -- "$2" > "$v/.github/workflows/test.yml"; printf '3.12\n' > "$v/.python-version"; commit
  green "$work/checks-$1"; checks="$work/checks-$1"; }
green() { # <file> [conclusion] [sha]: the check runs gh api --paginate prints, two pages
  local sha="${3:-$(git -C "$v" rev-parse HEAD)}"
  printf '{"total_count":3,"check_runs":[{"name":"ci / lint","head_sha":"%s","status":"completed","conclusion":"success"}]}\n{"total_count":3,"check_runs":[{"name":"ci / test","head_sha":"%s","status":"completed","conclusion":"%s"},{"name":"label","head_sha":"%s","status":"completed","conclusion":"failure"}]}\n' \
    "$sha" "$sha" "${2:-success}" "$sha" > "$1"; }
wplan() { python3 "$merge" --render "$vr" --root "$v" --checks "$checks" "$@" > "$work/out" 2> "$work/err"; rc=$?; }
wl() { grep -qxF -- "$1" "$work/out"; }

wf same "$TESTYML"; wplan --plan
wl ".github/workflows/test.yml: offered for removal: \`ci.yml\` does all it does, and \`ci\` is green on the default branch; removed only with \`--remove .github/workflows/test.yml\`" \
  && wl "    its checks: \`Unit tests\`, \`types\`" && wl "    if a ruleset requires these check names, take that requirement out first" \
  && wplan --paths && ! grep -qF "test.yml" "$work/out" \
  && ok "push and pull_request, checkout, setup (python-version as .python-version), install, pytest, ruff, mypy; ci green over two pages: offered, its check names and the ruleset line printed, not removed unasked" || bad "workflow offered"
wplan --remove .github/workflows/test.yml --paths; p1="$(cat "$work/out")"; wplan --remove .github/workflows/test.yml --body
grep -qxF "remove	.github/workflows/test.yml" <<<"$p1" && head -1 "$work/out" | grep -qF "\`.github/workflows/test.yml\` is removed: \`ci.yml\` does all it did" \
  && ok "--remove: the plan removes it, and the body says so" || bad "workflow remove"
python3 "$merge" --render "$vr" --root "$v" --plan > "$work/out" 2>&1
wl "    \`ci\` on the default branch is not read (the plan was built without --checks)" && ok "no --checks: not offered, and why" || bad "no checks"
for c in "skipped|    \`ci\` is not green on the default branch: \`ci / test\`" "neutral|    \`ci\` is not green on the default branch: \`ci / test\`" \
         "failure|    \`ci\` is not green on the default branch: \`ci / test\`"; do
  IFS='|' read -r concl line <<<"$c"; green "$checks" "$concl"; wplan --plan
  wl "$line" && ! grep -qF "offered for removal:" "$work/out" && ok "ci / test $concl: not green, not offered" || bad "conclusion $concl"
done
green "$checks" success 0000000000000000000000000000000000000000; wplan --plan
wl "    the check runs given are not all of this checkout's commit \`$(git -C "$v" rev-parse HEAD | cut -c1-12)\`" && ok "check runs of another commit: not offered" || bad "other sha"
printf '{"total_count":1,"check_runs":[{"name":"ci / lint","head_sha":"%s","status":"in_progress","conclusion":null}]}' "$(git -C "$v" rev-parse HEAD)" > "$checks"; wplan --plan
wl "    \`ci\` is not green on the default branch: \`ci / lint\`" && ok "a ci run in progress: not green" || bad "in progress"
printf '{"total_count":1,"check_runs":[{"name":"build","head_sha":"%s","status":"completed","conclusion":"success"}]}' "$(git -C "$v" rev-parse HEAD)" > "$checks"; wplan --plan
wl "    no \`ci / …\` check ran on the default branch's commit" && ok "no ci / check: not green" || bad "no ci check"
printf 'not json' > "$checks"; wplan --plan
wl "    the check runs given with --checks do not read" && ok "check runs that do not read: not offered" || bad "bad checks"

for c in "schedule|name: T\non:\n  push:\n  schedule:\n    - cron: \"0 0 * * *\"\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: the trigger \`schedule\`" \
         "dispatch|name: T\non: [push, workflow_dispatch]\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: the trigger \`workflow_dispatch\`" \
         "target|name: T\non: pull_request_target\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: the trigger \`pull_request_target\`" \
         "matrix|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    strategy:\n      matrix:\n        py: [\"3.11\", \"3.12\"]\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: \`strategy.matrix\` in job \`t\`" \
         "environment|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    environment: prod\n    services:\n      db:\n        image: postgres\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: \`environment\` in job \`t\`" \
         "continue|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    continue-on-error: true\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: \`continue-on-error\` in job \`t\`" \
         "secrets|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: pytest\n        env:\n          TOKEN: \${{ secrets.TOKEN }}\n|it does what \`ci.yml\` does not: secrets" \
         "write|name: T\non: push\npermissions:\n  contents: write\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: write \`permissions\`" \
         "upload|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: pytest --cov\n      - uses: codecov/codecov-action@v4\n|it does what \`ci.yml\` does not: \`uses: codecov/codecov-action@v4\` in job \`t\`" \
         "artifact|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    steps:\n      - uses: actions/upload-artifact@v4\n|it does what \`ci.yml\` does not: \`uses: actions/upload-artifact@v4\` in job \`t\`" \
         "publish|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: twine upload dist/*\n|it does what \`ci.yml\` does not: \`run: twine upload dist/*\` in job \`t\`" \
         "windows|name: T\non: push\njobs:\n  t:\n    runs-on: windows-latest\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: \`runs-on: windows-latest\` in job \`t\`" \
         "gpu|name: T\non: push\njobs:\n  t:\n    runs-on: [self-hosted, gpu]\n    steps:\n      - run: pytest -m gpu\n|it does what \`ci.yml\` does not: \`runs-on: ['self-hosted', 'gpu']\` in job \`t\`" \
         "otherrepo|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n        with:\n          repository: org/other\n      - run: pytest\n|it does what \`ci.yml\` does not: \`repository: org/other\` on \`actions/checkout@v4\` in job \`t\`" \
         "workdir|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    defaults:\n      run:\n        working-directory: services/api\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: \`defaults\` in job \`t\`" \
         "oldpy|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/setup-python@v5\n        with:\n          python-version: \"3.8\"\n      - run: pytest\n|it does what \`ci.yml\` does not: \`python-version: 3.8\` on \`actions/setup-python@v5\` in job \`t\`" \
         "shell|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: pytest\n        shell: python {0}\n|it does what \`ci.yml\` does not: \`shell: python {0}\` in job \`t\`" \
         "bracket|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: pytest tests/integration\n        env:\n          API_KEY: \${{ secrets['API_KEY'] }}\n|it does what \`ci.yml\` does not: secrets" \
         "piped|name: T\non: push\njobs:\n  t:\n    runs-on: x\n    steps:\n      - run: pytest > log\n|it does what \`ci.yml\` does not: \`run: pytest > log\` in job \`t\`"; do
  IFS='|' read -r label text line <<<"$c"; wf "$label" "$text"; wplan --plan
  wl "    $line" && ! grep -qF "offered for removal:" "$work/out" && ok "$label: not offered, reported as what ci.yml does not do" || bad "not ci: $label"
done
# Options and inputs are read by their values, not by their names (#1545 review round 2): an
# option that adds checks, a python-version-file other than .python-version, and env, which
# can carry options (PYTEST_ADDOPTS), are what ci.yml does not do.
for c in "doctest|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: pytest --doctest-modules tests\n|it does what \`ci.yml\` does not: \`run: pytest --doctest-modules tests\` in job \`t\`" \
         "pvfile|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/setup-python@v5\n        with:\n          python-version-file: .python-version-min\n      - run: pytest\n|it does what \`ci.yml\` does not: \`python-version-file: .python-version-min\` on \`actions/setup-python@v5\` in job \`t\`" \
         "env|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: pytest\n        env:\n          PYTEST_ADDOPTS: --doctest-modules\n|it does what \`ci.yml\` does not: \`env\` on a step in job \`t\`" \
         "jobenv|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    env:\n      MYPYFLAGS: --strict\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: \`env\` in job \`t\`" \
         "topenv|name: T\non: push\nenv:\n  X: 1\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: pytest\n|it does what \`ci.yml\` does not: \`env\` at the top" \
         "uvpython|name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: uv run --python 3.11 pytest\n|it does what \`ci.yml\` does not: \`run: uv run --python 3.11 pytest\` in job \`t\`"; do
  IFS='|' read -r label text line <<<"$c"; wf "$label" "$text"; wplan --plan
  wl "    $line" && ! grep -qF "offered for removal:" "$work/out" && ok "$label: not offered, reported" || bad "value: $label"
done
wf pvsame 'name: T\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/setup-python@v5\n        with:\n          python-version-file: .python-version\n      - run: pytest -q\n'; wplan --plan
grep -qF ".github/workflows/test.yml: offered for removal:" "$work/out" && ok "python-version-file: .python-version and pytest -q: still offered" || bad "pv same"

# An install is taken only when it is the one the rendered ci.yml runs (Decided 2026-12-11 on #1115):
# python-ci.yml's own install lines, which ci.yml calls, are `uv sync --locked` and nothing else.
# Every line that runs `uv sync`, a `run:` value or a line of a `run: |` block, is read.
installs="$(grep -E '^ +(run: |- run: )?uv sync' "$root/.github/workflows/python-ci.yml" | sed -E 's/^ +(- )?(run: )?//; s/ +$//' | sort -u)"
syncs="$(grep -cE '^ +(run: |- run: )?uv sync' "$root/.github/workflows/python-ci.yml")"
[ "$installs" = "uv sync --locked" ] && [ "$syncs" -ge 1 ] && ok "every uv sync line of python-ci.yml, in a block or not, is uv sync --locked, the one install taken" || bad "python-ci installs: $installs"
wf extras "$(printf -- "$TESTYML" | sed 's/uv sync --locked/uv sync --locked --all-extras/')"; wplan --plan
wl "    it does what \`ci.yml\` does not: \`run: uv sync --locked --all-extras\` in job \`test\`" && ! grep -qF "offered for removal:" "$work/out" \
  && ok "an install with --all-extras: reported, not offered" || bad "all-extras"

# A run line read in time linear in its length (#1545 CodeQL): `uv run ---` and ` --- ---` many
# times ends at once, as not on the list; the forms the list takes still read the same.
python3 - "$merge" <<'PY2'
import importlib.util, sys, time
s = importlib.util.spec_from_file_location("m", sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
t0 = time.monotonic()
bad = m.run_allowed("uv run ---" + " --- ---" * 40 + " !")
ok = (not bad and time.monotonic() - t0 < 1
      and all(m.run_allowed(c) for c in ["pytest -q", "python -m pytest", "uv run --frozen pytest -x", "uv run --locked mypy .",
                                         "ruff format --check .", "ruff check --output-format=github .",
                                         "uv sync --locked", "pytest -v --tb=short", "python -m pytest -q"])
      and not any(m.run_allowed(c) for c in ["make lint", "uv run python x.py", "uvx twine upload", "pytest > log",
                                             "pytestx", "uv run --opt", "python -m twine", "uv pip list",
                                             "pytest --doctest-modules", "pytest -m gpu", "pytest -k slow", "pytest tests/integration",
                                             "mypy --strict .", "mypy src", "uv run --with hypothesis pytest",
                                             "uv run --python=3.11 pytest", "ruff check --select ALL .", "ruff check --fix .",
                                             "pip install --index-url https://x/simple pkg", "pip install git+https://x/p.git",
                                             "uv sync --group integration", "uv sync --frozen", "uv sync",
                                             "uv sync --all-extras", "uv sync --locked --all-extras", "uv sync --locked --dev",
                                             "pip install pytest-django", "pip install -r requirements-dev.txt", "pip install -e .",
                                             "python3 -m pip install -e .", "uv pip install hypothesis", "uv venv",
                                             "uvx ruff check .", "uvx pytest", "python -m pip install -e ."]))
sys.exit(0 if ok else 1)
PY2
[ "$?" = 0 ] && ok "a run line of uv run --- and --- --- repeated ends at once; the listed forms read as before" || bad "run line time"
wf badge "$TESTYML"; printf '# mine\n\n![tests](https://github.com/o/r/actions/workflows/test.yml/badge.svg)\n' > "$v/README.md"; commit; green "$checks"; wplan --plan
wl "    \`README.md\` names \`test.yml\`" && ok "a README badge names the file: not offered, README.md named" || bad "badge"
wf run "$TESTYML"; printf 'name: After\non:\n  workflow_run:\n    workflows: [Tests]\njobs:\n  a:\n    runs-on: x\n    steps:\n      - run: pytest\n' > "$v/.github/workflows/after.yml"; commit; green "$checks"; wplan --plan
wl "    \`.github/workflows/after.yml\` names the workflow \`Tests\`" && ok "a workflow_run names its name: not offered, that workflow named" || bad "workflow_run"
wf ownci "$TESTYML"; printf 'name: ci\non: push\njobs: {}\n' > "$v/.github/workflows/ci.yml"; commit; green "$checks"; wplan --plan
wl "    \`ci.yml\` here is not the template's as it renders, so it does not take this file's role" && ok "a ci.yml of the repository's own: not offered" || bad "own ci"
wf anchor 'name: T\non: push\njobs:\n  t: &base\n    runs-on: x\n' ; wplan --plan
wl ".github/workflows/test.yml: check needed: line 4 is not read here; not offered for removal" && ok "YAML this does not read (an anchor): check needed" || bad "anchor"
wf flow 'name: T\non: push\njobs: { t: { runs-on: x } }\n'; wplan --plan
wl ".github/workflows/test.yml: check needed: line 3 is not read here; not offered for removal" && ok "a flow mapping: check needed" || bad "flow"
wf refuse "$TESTYML"; printf 'jobs: []\n' > /dev/null; green "$checks" failure
python3 "$merge" --render "$vr" --root "$v" --checks "$checks" --remove .github/workflows/test.yml --plan > "$work/out" 2> "$work/err"
[ "$?" = 1 ] && [ ! -s "$work/out" ] && grep -qF "does not offer it for removal" "$work/err" && ok "--remove for a workflow not offered: refused, nothing printed" || bad "workflow remove refused"

echo "-- nothing to merge, and unsure: nothing printed"
same="$work/same"; cp -R "$repo" "$same"; cp "$render/.gitignore" "$same/.gitignore"; printf '# mine\n\n## Development\n\n## Usage\n\n## Security\n\n## licence\n' > "$same/README.md"
git -C "$same" -c user.name=t -c user.email=t@t commit -qam same
python3 "$merge" --render "$render" --root "$same" --plan > "$work/out" 2>&1
grep -qxF ".gitignore: nothing to merge: the same as the template's" "$work/out" \
  && grep -qxF "README.md: nothing to merge: the template's has nothing yours lacks" "$work/out" \
  && grep -qxF ".plinth-adoption.yml: unchanged (no kept file is merged)" "$work/out" \
  && ok "nothing the repository lacks: not merged, and the record unchanged" || bad "nothing to merge"
refused "--file a file the plan does not merge (LICENSE)" --file LICENSE
refused "--file a path the plan does not name" --file nowhere.md
norec="$work/norec"; cp -R "$repo" "$norec"; git -C "$norec" rm -q .plinth-adoption.yml; git -C "$norec" -c user.name=t -c user.email=t@t commit -qm norec
repo_saved="$repo"; repo="$norec"; refused "no .plinth-adoption.yml: the adopt pull request is not merged here" --plan; repo="$repo_saved"
mkdir -p "$work/notgit"; cp "$repo/.plinth-adoption.yml" "$work/notgit/"
repo_saved="$repo"; repo="$work/notgit"; refused "not a git checkout" --plan; repo="$repo_saved"
render_saved="$render"; render="$work/nowhere"; refused "no render folder" --plan; render="$render_saved"

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
