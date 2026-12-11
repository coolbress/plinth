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
  && grep -qxF "pyproject.toml: not merged in this step" "$work/out" \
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
