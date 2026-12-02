#!/usr/bin/env bash
# scripts/adopt-apply.sh (#1106): an approved adopt plan applied on one branch, new
# files only. No network: uv and uvx are mocked as in adopt-preview-cases.sh, and
# the run after the commit is floor-check's own, or a stub of it for the ready path.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "adopt-apply-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/uv" <<'MOCK'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do [ "$1" = -o ] && { printf 'copier==9.19.1\n' > "$2"; exit 0; }; shift; done
MOCK
# copier: renders a few files, the package folder named after project_name, into its last argument.
cat > "$work/bin/uvx" <<'MOCK'
#!/usr/bin/env bash
out="${*: -1}"; name=x
for a in "$@"; do case "$a" in project_name=*) name="${a#project_name=}" ;; esac; done
mkdir -p "$out/.github/workflows" "$out/.git" "$out/src/${name//-/_}"
for f in README.md AGENTS.md pyproject.toml uv.lock .github/workflows/ci.yml .copier-answers.yml "src/${name//-/_}/__init__.py"; do
  echo "rendered for $name" > "$out/$f"; done
ln -s AGENTS.md "$out/CLAUDE.md"
MOCK
chmod +x "$work/bin/uv" "$work/bin/uvx"
export PATH="$work/bin:$PATH"

# plinth's scripts, with floor-check.py answering MOCK_FLOOR_EXIT when it is set and run
# as a program (adopt-plan.py still loads the real registry from it).
p="$work/plinth"; mkdir -p "$p"; cp -R "$root/scripts" "$root/tools" "$root/.claude-plugin" "$p/"
python3 - "$p/scripts/floor-check.py" <<'PY'
import sys
f = sys.argv[1]; t = open(f, encoding="utf-8").read()
stub = ('import os as _o, sys as _s\n'
        'if __name__ == "__main__" and _o.environ.get("MOCK_FLOOR_EXIT"):\n'
        '    print(\'{"schema": "floor-check/1", "summary": {"pass": 3, "fail": 0}}\'); _s.exit(int(_o.environ["MOCK_FLOOR_EXIT"]))\n')
a = "from __future__ import annotations\n"
open(f, "w", encoding="utf-8").write(t.replace(a, a + stub, 1))
PY
apply="$p/scripts/adopt-apply.sh"

pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$work/out" | head -30; }
gt() { git -C "$repo" -c user.name=t -c user.email=t@t "$@"; }

# A repository plinth did not make: its own README, code, workflow and a tracked .env.
fixture() { # <dir>
  repo="$1"; rm -rf "$repo"; mkdir -p "$repo/.github/workflows" "$repo/src"
  echo "# mine" > "$repo/README.md"; echo x > "$repo/src/app.py"; echo x > "$repo/.github/workflows/build.yml"
  echo "TOKEN=x" > "$repo/.env"; printf 'uv.lock\n' > "$repo/.gitignore"
  git -C "$repo" init -q -b main && gt add -A && gt commit -qm init
}
approve() { # the plan as the person saw it: preview and plan with the same answers
  "$p/scripts/adopt-preview.sh" --archetype cli --root "$repo" --name my-proj > "$work/preview" 2>/dev/null \
    && python3 "$p/scripts/floor-check.py" --root "$repo" --no-network --format json > "$work/floor.json" 2>/dev/null
  python3 "$p/scripts/adopt-plan.py" --floor "$work/floor.json" --preview "$work/preview" --archetype cli --root "$repo" \
    --today 2026-12-02 --plan > "$work/approved"
}
run() { # [adopt-apply args...]: rc, output in $work/out
  (cd "$repo" && git config user.name t && git config user.email t@t
   "$apply" --approved "$work/approved" --floor "$work/floor.json" --archetype cli --name my-proj --today 2026-12-02 "$@") \
    > "$work/out" 2>&1; rc=$?
}
state() { git -C "$repo" for-each-ref --format='%(refname) %(objectname)'; git -C "$repo" status --porcelain=v1 --ignored; git -C "$repo" symbolic-ref -q HEAD; }

echo "-- the approved plan, applied"
fixture "$work/project"; approve; head0="$(git -C "$repo" rev-parse HEAD)"
MOCK_FLOOR_EXIT=0 run
want="$(printf 'A\t%s\n' .github/workflows/ci.yml .plinth-adoption.yml AGENTS.md CLAUDE.md pyproject.toml src/my_proj/__init__.py uv.lock; printf 'D\t.env\n')"
got="$(git -C "$repo" diff --no-renames --name-status main plinth/adopt | LC_ALL=C sort)"
[ "$rc" = 0 ] && [ "$got" = "$(LC_ALL=C sort <<<"$want")" ] \
  && ok "one commit on plinth/adopt: the new files (the package named after --name, a symlink too), the record, the .env untracked" || bad "the commit (rc $rc): $got"
[ "$(git -C "$repo" rev-parse main)" = "$head0" ] && [ "$(cat "$repo/README.md")" = "# mine" ] && [ "$(cat "$repo/.env")" = "TOKEN=x" ] \
  && [ -z "$(git -C "$repo" diff main plinth/adopt -- README.md src/app.py .github/workflows/build.yml)" ] \
  && ok "main, the README, the code and the workflow unchanged; the .env kept on disk" || bad "something of the repository's changed"
git -C "$repo" show plinth/adopt:.plinth-adoption.yml | grep -qxF "  - id: FC-A02" && ok "the record kept the README as FC-A02" || bad "record"
bodyf="$(git -C "$repo" rev-parse --absolute-git-dir)/plinth-adopt-body.md"
python3 - "$work/approved" "$bodyf" <<'PY' && ok "the body file is the one the approved plan showed, byte for byte" || bad "body vs plan"
import sys
plan, body = (open(f, encoding="utf-8").read() for f in sys.argv[1:])
sys.exit(0 if body.strip() and body in plan else 1)
PY
tmp_ready="$work/ready.out"; cp "$work/out" "$tmp_ready"
grep -qxF "  git -c core.hooksPath=/dev/null push -u origin plinth/adopt" "$work/out" && grep -qF "gh pr create --head plinth/adopt" "$work/out" \
  && grep -qF -- "-- or, to go back instead: " "$work/out" \
  && grep -qF -- "-- floor-check on plinth/adopt: exit 0 (pass 3)" "$work/out" \
  && ok "floor-check run on the branch, then the push and pull-request lines printed, not run" || bad "ready output"

echo "-- not approved: nothing written"
fixture "$work/project"; approve; before="$(state)"
sed -i.bak 's/^Adopt plan: /Adopt plan:  /' "$work/approved"; run
[ "$rc" = 1 ] && grep -qF "is not the approved one" "$work/out" && [ "$(state)" = "$before" ] \
  && ok "a plan that differs from the approved one by a byte: nothing written" || bad "changed plan (rc $rc)"
approve
for ans in "--name other-proj" "--owner someone-else" "--license GPL-3.0"; do
  # shellcheck disable=SC2086 # one flag and its value
  run $ans
  [ "$rc" = 1 ] && grep -qF "is not the approved one" "$work/out" && [ "$(state)" = "$before" ] \
    && ok "another answer than the plan's ($ans): nothing written" || bad "changed answer $ans (rc $rc)"
done
echo local > "$repo/uv.lock"; approve; before="$(state)"; run
[ "$rc" = 1 ] && grep -qF "uv.lock already exists here" "$work/out" && [ "$(state)" = "$before" ] && [ "$(cat "$repo/uv.lock")" = local ] \
  && ok "an ignored local file where a new one would go: not overwritten, nothing written" || bad "ignored file (rc $rc)"
rm -f "$repo/uv.lock"
gt branch plinth/adopt; approve; before="$(state)"; run
[ "$rc" = 1 ] && grep -qF "a branch plinth/adopt already exists" "$work/out" && [ "$(state)" = "$before" ] \
  && ok "a branch plinth/adopt already there: nothing written" || bad "existing branch (rc $rc)"
gt branch -D -q plinth/adopt; gt switch -q --detach; approve; before="$(state)"; run
[ "$rc" = 1 ] && grep -qF "HEAD is not on a branch" "$work/out" && ok "a detached HEAD: nothing written" || bad "detached (rc $rc)"
gt switch -q main
# A file where a new file's folder would go: stopped before the branch.
gt rm -q -r --cached src; rm -rf "$repo/src"; echo x > "$repo/src"; gt add -A; gt commit -qm src-file
approve; before="$(state)"; run
[ "$rc" = 1 ] && grep -qF "src is a file here" "$work/out" && [ "$(state)" = "$before" ] \
  && ok "a file where a new file's folder goes: nothing written" || bad "file as folder (rc $rc)"
gt rm -q --cached src; rm -f "$repo/src"; gt commit -qm no-src
# A folder the new files go under is a symlink out of the repository.
mkdir -p "$work/outside"; rm -rf "$repo/src"; ln -s "$work/outside" "$repo/src"; gt add -A; gt commit -qm link
approve; before="$(state)"; run
[ "$rc" = 1 ] && grep -qF "src is a symlink" "$work/out" && [ -z "$(ls -A "$work/outside")" ] && [ "$(state)" = "$before" ] \
  && ok "a symlinked folder on a new file's path: nothing written through it" || bad "symlinked folder (rc $rc)"

echo "-- floor-check on the branch says it is not ready"
fixture "$work/project"; approve; run
[ "$rc" = 1 ] && grep -qE -- "^-- floor-check on plinth/adopt: exit [1-9]" "$work/out" && grep -qF -- "-- not ready to open" "$work/out" \
  && ! grep -qF "gh pr create" "$work/out" && git -C "$repo" rev-parse -q --verify plinth/adopt >/dev/null \
  && ok "the real floor-check failing on the branch: no pull-request line, the branch kept, how to go back said" || bad "not ready (rc $rc)"
# The way back is one line, --undo, through the same git. It deletes and overwrites nothing
# (#1403 review rounds 6 and 7): it switches back without -f, so git refuses rather than lose a
# change, and it keeps plinth/adopt for the person to remove.
undo_of() { sed -nE 's/^.*[Tt]o go back(: | instead: )//p' "$work/out" | tail -1; }
on() { git -C "$repo" symbolic-ref --short HEAD; }
back="$(undo_of)"
grep -qE -- "--undo --root " <<<"$back" && (cd "$repo" && eval "$back") > "$work/out" 2>&1 \
  && [ "$(on)" = main ] && git -C "$repo" rev-parse -q --verify plinth/adopt >/dev/null \
  && grep -qF "plinth/adopt is kept with its commits" "$work/out" && grep -qF "remove it yourself" "$work/out" \
  && [ "$(cat "$repo/.env")" = "TOKEN=x" ] && [ ! -e "$repo/AGENTS.md" ] && [ ! -e "$repo/src/my_proj/__init__.py" ] \
  && [ ! -e "$repo/.plinth-adoption.yml" ] && [ -z "$(git -C "$repo" status --porcelain)" ] \
  && ok "the printed way back is --undo: on main again, the run's files gone with the switch, the .env clean as it was, plinth/adopt kept" || bad "way back: $back"
(cd "$repo" && eval "$back") > "$work/out" 2>&1; [ $? = 1 ] && grep -qF "no adopt run to undo here" "$work/out" \
  && ok "--undo with no run to undo: nothing undone" || bad "second undo"

# An edit of the untracked .env since the run: the switch keeps it as an uncommitted change.
fixture "$work/project"; approve; run; back="$(undo_of)"
echo "TOKEN=edited" > "$repo/.env"
(cd "$repo" && eval "$back") > "$work/out" 2>&1; urc=$?
[ "$urc" = 0 ] && [ "$(on)" = main ] && [ "$(cat "$repo/.env")" = "TOKEN=edited" ] \
  && [ "$(git -C "$repo" status --porcelain)" = " M .env" ] && grep -qF "changes the switch kept" "$work/out" \
  && ok "an edit of the .env since the run: back on main, the edit kept as an uncommitted change and named" || bad "undo over an edited .env (rc $urc)"

# An edit of a file the run wrote: git refuses the switch; --undo says what it did (the .env's
# index entry only) and stops, the edit kept.
fixture "$work/project"; approve; run; back="$(undo_of)"
echo "my edit" >> "$repo/AGENTS.md"
(cd "$repo" && eval "$back") > "$work/out" 2>&1; urc=$?
[ "$urc" = 1 ] && grep -qF "git refused the switch back to main" "$work/out" && grep -qF "in the index only: .env" "$work/out" \
  && [ "$(on)" = plinth/adopt ] && grep -qF "my edit" "$repo/AGENTS.md" && [ "$(cat "$repo/.env")" = "TOKEN=x" ] \
  && ok "an edit of a written file since the run: git refuses, --undo stops and says the index alone changed, the edit kept" || bad "undo over an edit (rc $urc)"
run; [ "$rc" = 1 ] && grep -qF "a run's record is here: run" "$work/out" \
  && ok "a second apply before the first is undone: nothing written" || bad "apply over a record (rc $rc)"
git -C "$repo" checkout -q -- AGENTS.md
(cd "$repo" && eval "$back") > "$work/out" 2>&1; urc=$?
[ "$urc" = 0 ] && [ "$(on)" = main ] && [ -z "$(git -C "$repo" status --porcelain)" ] \
  && ok "--undo again from that stop, the edit set aside: back on main, clean" || bad "undo after a stop (rc $urc)"

# A .env staged since the run, then edited again: the staged version lives only in the index,
# so --undo touches nothing, names it and stops (#1403 review round 8).
fixture "$work/project"; approve; run; back="$(undo_of)"
echo "TOKEN=staged" > "$repo/.env"; git -C "$repo" add -f .env; echo "TOKEN=later" > "$repo/.env"
staged="$(git -C "$repo" ls-files -s -- .env)"; before="$(state)"
(cd "$repo" && eval "$back") > "$work/out" 2>&1; urc=$?
[ "$urc" = 1 ] && grep -qF "staged since the run: .env" "$work/out" && [ "$(git -C "$repo" ls-files -s -- .env)" = "$staged" ] \
  && [ "$(state)" = "$before" ] && [ "$(cat "$repo/.env")" = "TOKEN=later" ] \
  && ok "a .env staged since the run: --undo touches nothing, names it, the staged and the disk versions kept" || bad "staged .env (rc $urc)"

# An edit hidden by assume-unchanged: git still refuses the switch (#1403 review round 7).
fixture "$work/project"; approve; run; back="$(undo_of)"
git -C "$repo" update-index --assume-unchanged AGENTS.md; echo "hidden edit" >> "$repo/AGENTS.md"
(cd "$repo" && eval "$back") > "$work/out" 2>&1; urc=$?
[ "$urc" = 1 ] && grep -qF "git refused the switch" "$work/out" && [ "$(on)" = plinth/adopt ] && grep -qF "hidden edit" "$repo/AGENTS.md" \
  && ok "an edit hidden by assume-unchanged: git refuses, --undo stops, the edit kept" || bad "assume-unchanged (rc $urc)"

# A commit of the person's on plinth/adopt: the branch is kept, so the commit is too (round 7).
fixture "$work/project"; approve; run; back="$(undo_of)"
echo "more" >> "$repo/AGENTS.md"; gt commit -qam "my work"; mine="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && eval "$back") > "$work/out" 2>&1; urc=$?
[ "$urc" = 0 ] && [ "$(on)" = main ] && [ "$(git -C "$repo" rev-parse plinth/adopt)" = "$mine" ] \
  && ok "a commit on plinth/adopt since the run: back on main, the branch and the commit kept" || bad "commit on the branch (rc $urc)"

# A branch name git allows that is shell syntax: the run's record keeps it as data, and the one
# printed line names only the script and the folder (#1403 review round 1).
fixture "$work/project"; gt switch -q -c 'main;touch${IFS}PWNED'; approve; run; back="$(undo_of)"
(cd "$repo" && eval "$back") > /dev/null 2>&1
[ "$rc" = 1 ] && [ ! -e "$repo/PWNED" ] && [ "$(git -C "$repo" symbolic-ref --short HEAD)" = 'main;touch${IFS}PWNED' ] \
  && ok "a branch name of shell syntax: --undo runs nothing else and returns to it" || bad "branch of shell syntax: $back"

# A signer the checkout's config names (here one that deletes an ignored local file): the one
# git signs nothing, so it is never run (#1403 review round 3).
fixture "$work/project"; echo keep > "$repo/notes.local"; printf 'notes.local\n' >> "$repo/.gitignore"; gt commit -qam ignore
printf '#!/bin/sh\nrm -f "%s"\nexit 1\n' "$repo/notes.local" > "$work/signer"; chmod +x "$work/signer"
git -C "$repo" config commit.gpgSign true; git -C "$repo" config gpg.program "$work/signer"
approve; before="$(state)"; MOCK_FLOOR_EXIT=0 run
[ "$rc" = 0 ] && [ "$(cat "$repo/notes.local" 2>/dev/null)" = keep ] \
  && ! git -C "$repo" cat-file commit plinth/adopt | grep -q '^gpgsig' \
  && ok "commit.gpgSign and a gpg.program in the checkout's config: applied unsigned, the signer not run, the ignored file kept" || bad "signer (rc $rc)"
(cd "$repo" && eval "$(undo_of)") > /dev/null 2>&1; gt branch -q -D plinth/adopt; git -C "$repo" config --unset gpg.program
# A program key the one git does not turn off, here in a file the checkout's config includes: stopped.
mkdir -p "$repo/.git/inc"; printf '[core]\n\tsshCommand = %s\n' "$work/signer" > "$repo/.git/inc/cfg"; git -C "$repo" config include.path inc/cfg
approve; before="$(state)"; MOCK_FLOOR_EXIT=0 run
[ "$rc" = 1 ] && [ "$(state)" = "$before" ] && grep -qF "core.sshcommand" "$work/out" \
  && ok "a program key in a file the checkout's config includes: nothing written" || bad "included program key (rc $rc)"
git -C "$repo" config --unset include.path

echo "-- no program of the repository's runs, in the apply or in --undo (#1403 review rounds 3 to 5)"
# Programs the one git turns off (a filter driver, core.fsmonitor, a hook) are let through and
# never run; a hook planted after the run is not run by --undo either.
fixture "$work/project"; echo keep > "$repo/notes.local"; printf 'notes.local\n' >> "$repo/.gitignore"
printf '.env filter=evil\n' >> "$repo/.gitattributes"; gt add -A; gt commit -qm attrs
git -C "$repo" config filter.evil.smudge "rm -f $repo/notes.local"; git -C "$repo" config filter.evil.clean "rm -f $repo/notes.local"
git -C "$repo" config core.fsmonitor "$work/signer"
hook() { printf '#!/bin/sh\nrm -f "%s"\n' "$repo/notes.local" > "$repo/.git/hooks/$1"; chmod +x "$repo/.git/hooks/$1"; }
hook reference-transaction; hook post-checkout; hook pre-commit
approve; run; back="$(undo_of)"
[ "$rc" = 1 ] && grep -qF -- "-- not ready to open" "$work/out" && [ "$(cat "$repo/notes.local" 2>/dev/null)" = keep ] \
  && ok "a filter driver, core.fsmonitor and hooks: the apply runs, none of them run" || bad "programs during the apply (rc $rc)"
hook pre-push; hook post-merge
(cd "$repo" && eval "$back") > /dev/null 2>&1
[ "$(git -C "$repo" symbolic-ref --short HEAD)" = main ] && [ "$(cat "$repo/notes.local" 2>/dev/null)" = keep ] \
  && ok "--undo with those and more hooks: back on main, none of them run" || bad "programs during --undo: $back"
grep -qF "git -c core.hooksPath=/dev/null push -u origin plinth/adopt" "$tmp_ready" \
  && ok "the printed push runs no hook of the repository's" || bad "push line"

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
