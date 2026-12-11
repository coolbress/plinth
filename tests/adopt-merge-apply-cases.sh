#!/usr/bin/env bash
# scripts/adopt-merge-apply.sh (#1115): an approved merge plan applied on one branch, in one
# commit. No network: uv and uvx are mocked as in adopt-apply-cases.sh, and the mock copier
# copies a render folder written here.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "adopt-merge-apply-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/uv" <<'MOCK'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do [ "$1" = -o ] && { printf 'copier==9.19.1\n' > "$2"; exit 0; }; shift; done
MOCK
cat > "$work/bin/uvx" <<'MOCK'
#!/usr/bin/env bash
out="${*: -1}"; mkdir -p "$out/.git"; cp -R "$MOCK_RENDER/." "$out/"
MOCK
chmod +x "$work/bin/uv" "$work/bin/uvx"
export PATH="$work/bin:$PATH"
p="$work/plinth"; mkdir -p "$p"; cp -R "$root/scripts" "$root/tools" "$root/.claude-plugin" "$p/"
apply="$p/scripts/adopt-merge-apply.sh"

pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$work/out" | head -30; }
gt() { git -C "$repo" -c user.name=t -c user.email=t@t "$@"; }

# The template's render: a README with a section the repository lacks, a .gitignore line it
# lacks, another licence, and code of its own.
export MOCK_RENDER="$work/render"; mkdir -p "$MOCK_RENDER/src"
printf '# x\n\n## Usage\n\nthe template says\n\n## Security\n\nReport privately.\n' > "$MOCK_RENDER/README.md"
printf '__pycache__/\n.venv\n' > "$MOCK_RENDER/.gitignore"; printf 'MIT License\n' > "$MOCK_RENDER/LICENSE"
printf 'print(2)\n' > "$MOCK_RENDER/src/app.py"; printf 'x\n' > "$MOCK_RENDER/AGENTS.md"

# An adopted repository: the adopt pull request merged, README.md kept.
fixture() { # <dir>
  repo="$1"; rm -rf "$repo"; mkdir -p "$repo/src"
  printf '# mine\n\n## Usage\n\nrun it\n' > "$repo/README.md"; printf '.venv\n' > "$repo/.gitignore"
  printf 'Apache License 2.0\n' > "$repo/LICENSE"; printf 'print(1)\n' > "$repo/src/app.py"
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
REC
  git -C "$repo" init -q -b main && gt add -A && gt commit -qm init
  # The identity the script's commit uses, in the test repository alone (user.* is on the
  # allowed list): a CI runner has none of its own, and no global setting is touched.
  git -C "$repo" config user.name t && git -C "$repo" config user.email t@t
  gt update-ref refs/remotes/origin/main HEAD && gt symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
}
approve() { # the plan as the person saw it
  rm -rf "$work/seen"
  "$p/scripts/adopt-preview.sh" --archetype cli --root "$repo" --name my-proj --keep "$work/seen" > /dev/null 2>&1
  python3 "$p/scripts/adopt-merge.py" --render "$work/seen" --root "$repo" --plan > "$work/approved"
}
run() { bash "$apply" --approved "$work/approved" --archetype cli --name my-proj --root "$repo" > "$work/out" 2>&1; rc=$?; }
untouched() { # <head before>: no branch made, HEAD and the tree as they were
  [ "$(gt rev-parse HEAD)" = "$1" ] && [ "$(gt symbolic-ref --short HEAD)" = main ] \
    && ! gt rev-parse -q --verify refs/heads/plinth/adopt-merge >/dev/null && [ -z "$(gt status --porcelain)" ]
}

echo "-- the approved plan applied: one branch, one commit, each file's old text its start"
fixture "$work/a"; approve; old_readme="$(cat "$repo/README.md")"; run
diffs="$(gt diff --name-status HEAD~1 HEAD | LC_ALL=C sort)"
[ "$rc" = 0 ] && [ "$(gt symbolic-ref --short HEAD)" = plinth/adopt-merge ] && [ "$(gt rev-list --count main..HEAD)" = 1 ] \
  && [ "$diffs" = "$(printf 'M\t.gitignore\nM\t.plinth-adoption.yml\nM\tREADME.md')" ] \
  && ok "exit 0 on plinth/adopt-merge: one commit changing .gitignore, README.md and the record only" || bad "apply (rc $rc): $diffs"
[ "$(head -c "${#old_readme}" "$repo/README.md")" = "$old_readme" ] && grep -qxF "## Security" "$repo/README.md" \
  && [ "$(grep -c '^## Usage' "$repo/README.md")" = 1 ] && [ "$(cat "$repo/LICENSE")" = "Apache License 2.0" ] \
  && [ "$(cat "$repo/src/app.py")" = "print(1)" ] && ! grep -qF "FC-A02" "$repo/.plinth-adoption.yml" \
  && grep -qxF "kept: []" "$repo/.plinth-adoption.yml" \
  && ok "README.md: yours whole, then ## Security; LICENSE and the code as they were; README.md left kept" || bad "contents"
b="$(git -C "$repo" rev-parse --absolute-git-dir)/plinth-adopt-merge-body.md"
grep -qF "  git -c core.hooksPath=/dev/null push -u origin plinth/adopt-merge" "$work/out" \
  && grep -qF -- "--body-file $b" "$work/out" && grep -qxF '```text' "$b" && grep -qxF "README.md: merged" "$b" \
  && grep -qF -- "-- where things stand: on plinth/adopt-merge, made by this run; it started from main" "$work/out" \
  && ok "the push and gh pr create lines, the body (the plan's lines) in .git, and where things stand" || bad "printed lines"
python3 "$p/scripts/floor-check.py" --root "$repo" --print-adoption > /dev/null 2>&1 && ok "floor-check reads the record on the branch" || bad "record read"

echo "-- nothing written"
fixture "$work/b"; approve; h="$(gt rev-parse HEAD)"; printf 'edited\n' >> "$work/approved"; run
[ "$rc" = 1 ] && grep -qF "is not the approved one" "$work/out" && untouched "$h" && ok "a plan that changed: nothing written" || bad "changed plan (rc $rc)"
fixture "$work/c"; approve; h="$(gt rev-parse HEAD)"; gt branch plinth/adopt-merge; run
[ "$rc" = 1 ] && grep -qF "already exists; nothing written" "$work/out" && [ "$(gt rev-parse HEAD)" = "$h" ] && ok "the branch already exists: nothing written" || bad "branch exists"
fixture "$work/d"; approve; h="$(gt rev-parse HEAD)"; echo x >> "$repo/README.md"; run
[ "$rc" = 1 ] && grep -qF "the preview did not run; nothing written" "$work/out" && [ "$(gt rev-parse HEAD)" = "$h" ] \
  && ! gt rev-parse -q --verify refs/heads/plinth/adopt-merge >/dev/null && ok "a dirty tree: nothing written" || bad "dirty (rc $rc)"
fixture "$work/e"; approve; h="$(gt rev-parse HEAD)"; gt config core.hooksPath .hooks; run
[ "$rc" = 1 ] && grep -qiF "keys outside the few adopt-merge-apply knows are harmless (core.hooksPath)" "$work/out" && untouched "$h" \
  && ok "a config key outside the allowed list: nothing written" || bad "config key (rc $rc)"
fixture "$work/f"; approve; h="$(gt rev-parse HEAD)"; gt checkout -q --detach; run
[ "$rc" = 1 ] && grep -qF "HEAD is not on a branch; nothing written" "$work/out" && [ "$(gt rev-parse HEAD)" = "$h" ] && ok "a detached HEAD: nothing written" || bad "detached"
fixture "$work/g"; cp "$MOCK_RENDER/README.md" "$repo/README.md"; cp "$MOCK_RENDER/.gitignore" "$repo/.gitignore"; gt commit -qam same; gt update-ref refs/remotes/origin/main HEAD
approve; h="$(gt rev-parse HEAD)"; run
[ "$rc" = 1 ] && grep -qF "the plan merges no file; nothing written" "$work/out" && untouched "$h" && ok "nothing to merge: nothing written" || bad "nothing to merge (rc $rc)"

# Only from the default branch where origin has it (#1115 review): on plinth/adopt before that
# pull request is merged, the merge pull request would carry the adopt commit too.
fixture "$work/i"; gt switch -q -c plinth/adopt; echo x > "$repo/AGENTS.md"; gt add AGENTS.md; gt commit -qm adopt; approve; h="$(gt rev-parse HEAD)"; run
[ "$rc" = 1 ] && grep -qF "on plinth/adopt, not on the default branch main" "$work/out" && [ "$(gt rev-parse HEAD)" = "$h" ] \
  && ! gt rev-parse -q --verify refs/heads/plinth/adopt-merge >/dev/null && ok "on plinth/adopt: nothing written" || bad "on plinth/adopt (rc $rc)"
fixture "$work/j"; echo y >> "$repo/src/app.py"; gt commit -qam local; approve; h="$(gt rev-parse HEAD)"; run
[ "$rc" = 1 ] && grep -qF "main is not where origin/main is" "$work/out" && untouched "$h" && ok "a local commit not pushed: nothing written" || bad "ahead (rc $rc)"
fixture "$work/k"; gt symbolic-ref --delete refs/remotes/origin/HEAD; approve; h="$(gt rev-parse HEAD)"; run
[ "$rc" = 1 ] && grep -qF "origin's default branch is not known here" "$work/out" && untouched "$h" && ok "no origin/HEAD: not guessed, nothing written" || bad "no origin/HEAD (rc $rc)"

# requirements.txt saying what pyproject.toml says: removed in the same commit only on --remove,
# the same answer the plan was approved with (Decided 2026-12-11 on #1115).
fixture "$work/r"; printf 'requests>=2\n' > "$repo/requirements.txt"; printf '[project]\nname = "x"\ndependencies = ["requests>=2"]\n' > "$repo/pyproject.toml"
gt add -A; gt commit -qm req; gt update-ref refs/remotes/origin/main HEAD
rm -rf "$work/seen"; "$p/scripts/adopt-preview.sh" --archetype cli --root "$repo" --name my-proj --keep "$work/seen" > /dev/null 2>&1
python3 "$p/scripts/adopt-merge.py" --render "$work/seen" --root "$repo" --remove requirements.txt --plan > "$work/approved"
h="$(gt rev-parse HEAD)"; run
[ "$rc" = 1 ] && grep -qF "is not the approved one" "$work/out" && untouched "$h" && ok "approved with --remove, applied without it: nothing written" || bad "remove not passed (rc $rc)"
bash "$apply" --approved "$work/approved" --archetype cli --name my-proj --root "$repo" --remove requirements.txt > "$work/out" 2>&1; rc=$?
[ "$rc" = 0 ] && [ "$(gt diff --name-status HEAD~1 HEAD | LC_ALL=C sort)" = "$(printf 'D\trequirements.txt\nM\t.gitignore\nM\t.plinth-adoption.yml\nM\tREADME.md')" ] \
  && [ ! -e "$repo/requirements.txt" ] && grep -qF "removed requirements.txt" "$work/out" \
  && ok "--remove requirements.txt: removed in the one commit, beside the merged files" || { gt diff --name-status HEAD~1 HEAD >> "$work/out"; bad "remove (rc $rc)"; }

# A workflow ci.yml does all of, with ci green: removed only on --remove, with the same check runs.
fixture "$work/w"; mkdir -p "$repo/.github/workflows" "$MOCK_RENDER/.github/workflows"
printf 'name: ci\non: [push, pull_request]\njobs:\n  ci:\n    uses: coolbress/plinth/.github/workflows/python-ci.yml@v1\n' > "$MOCK_RENDER/.github/workflows/ci.yml"
cp "$MOCK_RENDER/.github/workflows/ci.yml" "$repo/.github/workflows/ci.yml"
printf 'name: Tests\non: [push, pull_request]\njobs:\n  test:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n      - run: pytest\n' > "$repo/.github/workflows/test.yml"
gt add -A; gt commit -qm wf; gt update-ref refs/remotes/origin/main HEAD
printf '{"total_count":1,"check_runs":[{"name":"ci / test","head_sha":"%s","status":"completed","conclusion":"success"}]}\n' "$(gt rev-parse HEAD)" > "$work/checks"
rm -rf "$work/seen"; "$p/scripts/adopt-preview.sh" --archetype cli --root "$repo" --name my-proj --keep "$work/seen" > /dev/null 2>&1
python3 "$p/scripts/adopt-merge.py" --render "$work/seen" --root "$repo" --checks "$work/checks" --remove .github/workflows/test.yml --plan > "$work/approved"
bash "$apply" --approved "$work/approved" --archetype cli --name my-proj --root "$repo" --checks "$work/checks" --remove .github/workflows/test.yml > "$work/out" 2>&1; rc=$?
[ "$rc" = 0 ] && [ ! -e "$repo/.github/workflows/test.yml" ] && [ -e "$repo/.github/workflows/ci.yml" ] \
  && [ "$(gt diff --name-status HEAD~1 HEAD | grep -c '^D')" = 1 ] && grep -qF "removed .github/workflows/test.yml" "$work/out" \
  && ok "--checks and --remove a workflow: removed in the one commit, ci.yml kept" || { gt diff --name-status HEAD~1 HEAD >> "$work/out"; bad "workflow remove (rc $rc)"; }
rm -f "$MOCK_RENDER/.github/workflows/ci.yml"

echo "-- a README whose headings are not read with certainty stays as it is, and kept"
fixture "$work/h"; printf '# mine\n\n<!--\n## Security\n-->\n' > "$repo/README.md"; gt commit -qam html; gt update-ref refs/remotes/origin/main HEAD; approve
grep -qxF "README.md: check needed: yours: line 3 starts an HTML block or comment, whose headings are not read here; not merged" "$work/approved" \
  && run && [ "$(gt diff --name-status HEAD~1 HEAD)" = "$(printf 'M\t.gitignore')" ] && grep -qF "FC-A02" "$repo/.plinth-adoption.yml" \
  && ok "only .gitignore merged; README.md and the record as they were" || bad "html readme"

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
