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
  && grep -qxF -- "-- where things stand: on plinth/adopt, made by this run; it started from main; it wrote one commit on plinth/adopt, and the pull request's body in $(git -C "$repo" rev-parse --absolute-git-dir)/plinth-adopt-body.md. Going back is yours: no command is printed for it" "$work/out" \
  && grep -qF -- "-- floor-check on plinth/adopt: exit 0 (pass 3)" "$work/out" \
  && ok "floor-check run on the branch, then the push and pull-request lines printed, not run, and where things stand" || bad "ready output"

echo "-- a key of the history's the person says is revoked: its fingerprint in a new .gitleaksignore"
fp="0123456789abcdef0123456789abcdef01234567:config/old.env:generic-api-key:3"
printf 'history read: 1 secrets found by gitleaks 8.30.1 in the history, named by file, commit and rule (never the value):\n  config/old.env, commit 0123456, rule generic-api-key, fingerprint %s\n' "$fp" > "$work/history"
fixture "$work/project"; approve
python3 "$p/scripts/adopt-plan.py" --floor "$work/floor.json" --preview "$work/preview" --archetype cli --root "$repo" \
  --today 2026-12-02 --history "$work/history" --revoked "$fp" --plan > "$work/approved"
MOCK_FLOOR_EXIT=0 run --history "$work/history" --revoked "$fp"
[ "$rc" = 0 ] && git -C "$repo" diff --no-renames --name-status main plinth/adopt | grep -qxF "$(printf 'A\t.gitleaksignore')" \
  && [ "$(git -C "$repo" show plinth/adopt:.gitleaksignore | grep -v '^#')" = "$fp" ] \
  && ok "the approved plan with a revoked key: .gitleaksignore committed with its fingerprint only" || bad "the .gitleaksignore (rc $rc)"
fixture "$work/project"; approve
python3 "$p/scripts/adopt-plan.py" --floor "$work/floor.json" --preview "$work/preview" --archetype cli --root "$repo" \
  --today 2026-12-02 --history "$work/history" --revoked "$fp" --plan > "$work/approved"
before="$(state)"; MOCK_FLOOR_EXIT=0 run --history "$work/history"
[ "$rc" = 1 ] && grep -qF "is not the approved one" "$work/out" && [ "$(state)" = "$before" ] \
  && ok "a revoked key the plan named, left out of the apply: nothing written" || bad "revoked left out (rc $rc)"

echo "-- a kept file's reason the person named"
fixture "$work/project"; approve
python3 "$p/scripts/adopt-plan.py" --floor "$work/floor.json" --preview "$work/preview" --archetype cli --root "$repo" \
  --today 2026-12-02 --kept README.md=later --plan > "$work/approved"
MOCK_FLOOR_EXIT=0 run --kept README.md=later
[ "$rc" = 0 ] && git -C "$repo" show plinth/adopt:.plinth-adoption.yml | grep -qxF "    reason: later" \
  && [ -z "$(git -C "$repo" diff main plinth/adopt -- README.md src/app.py)" ] \
  && ok "--kept README.md=later: the record keeps it as later; the README and the code: 0 lines changed" || bad "--kept applied (rc $rc)"
fixture "$work/project"; approve
python3 "$p/scripts/adopt-plan.py" --floor "$work/floor.json" --preview "$work/preview" --archetype cli --root "$repo" \
  --today 2026-12-02 --kept README.md=later --plan > "$work/approved"
before="$(state)"; MOCK_FLOOR_EXIT=0 run
[ "$rc" = 1 ] && grep -qF "is not the approved one" "$work/out" && [ "$(state)" = "$before" ] \
  && ok "a reason the plan named, left out of the apply: nothing written" || bad "kept left out (rc $rc)"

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
  && grep -qF -- "-- where things stand: on plinth/adopt, made by this run; it started from main; it wrote one commit on plinth/adopt" "$work/out" \
  && ok "the real floor-check failing on the branch: no pull-request line, the branch kept, where things stand said" || bad "not ready (rc $rc)"
# There is no way back in the script (#1403 review rounds 6 to 9): no command for it is printed.
! grep -qiE -- "--undo|git (switch|checkout|reset|branch -D)|rm " "$work/out" \
  && ok "no command for going back printed" || bad "a way-back command printed"

# A stop after writing says what is written and not committed.
fixture "$work/project"; approve; git -C "$repo" config user.name ""
(cd "$repo" && HOME="$work/nohome" GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME="" GIT_COMMITTER_NAME="" "$apply" --approved "$work/approved" --floor "$work/floor.json" --archetype cli --name my-proj --today 2026-12-02) > "$work/out" 2>&1; rc=$?
[ "$rc" = 1 ] && grep -qF "stopped after writing: the commit failed" "$work/out" \
  && grep -qF -- "-- where things stand: on plinth/adopt, made by this run; it started from main; it wrote on plinth/adopt, not committed: .github/workflows/ci.yml" "$work/out" \
  && ok "a stop after writing (here the commit): where things stand names the files written, not committed" || bad "stop after writing (rc $rc)"

# A branch name git allows that is shell syntax is only named, never part of a command (round 1).
fixture "$work/project"; gt switch -q -c 'main;touch${IFS}PWNED'; approve; run
[ "$rc" = 1 ] && [ ! -e "$repo/PWNED" ] && grep -qF 'it started from main;touch${IFS}PWNED;' "$work/out" \
  && ok "a branch name of shell syntax: named as it is, nothing run" || bad "branch of shell syntax (rc $rc)"

echo "-- the repository's own config: an allowlist, read before any write (#1403 review rounds 1, 3 to 5 and 10)"
# Each key below would change the git the run uses (here every program deletes an ignored local
# file): outside the allowlist, it stops the run before writing, named, and runs nothing.
printf '#!/bin/sh\nrm -f "%s"\nexit 1\n' "$work/project/notes.local" > "$work/signer"; chmod +x "$work/signer"
keyed() { # <case> <key named in the output> <git config args...>
  local c="$1" k="$2"; shift 2
  fixture "$work/project"; echo keep > "$repo/notes.local"; printf 'notes.local\n' >> "$repo/.gitignore"; gt commit -qam ignore
  git -C "$repo" config "$@"; approve; before="$(state)"; MOCK_FLOOR_EXIT=0 run
  [ "$rc" = 1 ] && [ "$(state)" = "$before" ] && grep -qF "keys outside the few adopt-apply knows are harmless" "$work/out" \
    && grep -qiF "$k" "$work/out" && [ "$(cat "$repo/notes.local" 2>/dev/null)" = keep ] \
    && ok "$c: nothing written, the key named, nothing run" || bad "$c (rc $rc)"
}
keyed "gc.recentObjectsHook, which the commit's automatic gc would run" gc.recentobjectshook gc.recentObjectsHook "$work/signer"
keyed "a signer (commit.gpgSign)" commit.gpgsign commit.gpgSign true
keyed "a filter driver" filter.evil.smudge filter.evil.smudge "rm -f $work/project/notes.local"
keyed "core.fsmonitor (here off, so the test's own reads run nothing)" core.fsmonitor core.fsmonitor false
keyed "an include, whatever the included file holds" include.path include.path inc/cfg
keyed "a key that names no program (color.ui): outside the list, so stopped too" color.ui color.ui auto
# A replace ref makes git read another object for a commit or a tree: stopped, named.
fixture "$work/project"; gt replace "$(git -C "$repo" rev-parse HEAD:README.md)" "$(git -C "$repo" rev-parse HEAD:src/app.py)"
approve; before="$(state)"; MOCK_FLOOR_EXIT=0 run
[ "$rc" = 1 ] && [ "$(state)" = "$before" ] && grep -qF "the checkout has replace refs (refs/replace/" "$work/out" \
  && ok "a replace ref: nothing written, named" || bad "replace ref (rc $rc)"
# What git clone writes, and the identity, are on the list: a clone's checkout applies.
fixture "$work/project"; git -C "$repo" config remote.origin.url https://example.invalid/o/r.git
git -C "$repo" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'; git -C "$repo" config branch.main.remote origin
git -C "$repo" config branch.main.merge refs/heads/main; approve; MOCK_FLOOR_EXIT=0 run
[ "$rc" = 0 ] && git -C "$repo" rev-parse -q --verify plinth/adopt >/dev/null \
  && ok "remote.*, branch.* and user.* keys, as a clone has: applied" || bad "clone keys (rc $rc)"

echo "-- no program of the repository's runs in the apply (#1403 review rounds 3 to 5)"
# A hook is a file, not a key: the one git runs none, so they are let through.
fixture "$work/project"; echo keep > "$repo/notes.local"; printf 'notes.local\n' >> "$repo/.gitignore"; gt commit -qam ignore
hook() { printf '#!/bin/sh\nrm -f "%s"\n' "$repo/notes.local" > "$repo/.git/hooks/$1"; chmod +x "$repo/.git/hooks/$1"; }
hook reference-transaction; hook post-checkout; hook pre-commit; hook post-commit
approve; run
[ "$rc" = 1 ] && grep -qF -- "-- not ready to open" "$work/out" && [ "$(cat "$repo/notes.local" 2>/dev/null)" = keep ] \
  && ok "hooks: the apply runs, none of them run" || bad "hooks during the apply (rc $rc)"
grep -qF "git -c core.hooksPath=/dev/null push -u origin plinth/adopt" "$tmp_ready" \
  && ok "the printed push runs no hook of the repository's" || bad "push line"

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
