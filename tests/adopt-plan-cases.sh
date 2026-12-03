#!/usr/bin/env bash
# scripts/adopt-plan.py (#1106): the adopt plan, the adopt pull request's body
# and its .plinth-adoption.yml, built from floor-check's JSON and adopt-preview's
# lines. No network: the floor-check run is offline and the preview is a fixture.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "adopt-plan-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
plan="$root/scripts/adopt-plan.py"

pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$work/out" 2>/dev/null | head -40; }
run() { # [adopt-plan args...]: sets rc; stdout in $work/out, stderr in $work/err
  python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$repo" --today 2026-12-02 "$@" \
    > "$work/out" 2> "$work/err"; rc=$?
}

# A Python repository plinth did not make: its own README, a requirements.txt, a
# workflow of its own and a tracked .env.
repo="$work/project"; mkdir -p "$repo/.github/workflows" "$repo/src"
echo "# mine" > "$repo/README.md"; echo "requests" > "$repo/requirements.txt"; echo x > "$repo/src/app.py"
echo x > "$repo/.github/workflows/build.yml"; echo "TOKEN=x" > "$repo/.env"
git -C "$repo" init -q && git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm init
floor="$work/floor.json"
python3 "$root/scripts/floor-check.py" --root "$repo" --no-network --format json > "$floor" 2>/dev/null
pv="$work/preview.txt"
cat > "$pv" <<'PV'
-- preview: plinth-template abc1234, archetype cli, against project (nothing written)
  new      AGENTS.md
  new      .github/workflows/ci.yml
  new      pyproject.toml
  new      uv.lock
  there    README.md  (the repository has it: left untouched)
  leftover .github/workflows/build.yml  (a workflow the template does not render; ci.yml runs the tests)
-- new 4 · already there 1 · leftover candidates 1; your code and tests: 0 lines changed (5 s)
PV
before="$(git -C "$repo" status --porcelain=v1 --ignored; git -C "$repo" rev-parse HEAD)"

echo "-- the plan, the body and the record"
run --body; cp "$work/out" "$work/body"
run --record; cp "$work/out" "$work/record"
run --plan
[ "$rc" = 0 ] && python3 - "$work/out" "$work/body" "$work/record" <<'PY' && ok "the plan shows the body and the record byte for byte as --body and --record print them" || bad "plan vs body and record"
import sys
plan, body, rec = (open(p, encoding="utf-8").read() for p in sys.argv[1:])
sys.exit(0 if body in plan and rec in plan and body.strip() and rec.strip() else 1)
PY
grep -qxF "  .env" "$work/out" && grep -qF 'untracked with `git rm --cached` (kept on disk here, never deleted)' "$work/out" \
  && ok "the plan names the tracked .env: untracked, never deleted" || bad "tracked .env in the plan"
grep -qF "Nothing is written before your yes" "$work/out" && grep -qF "archetype \`cli\` (confirm it" "$work/out" \
  && grep -qxF "From the preview: plinth-template abc1234, archetype cli, against project" "$work/out" \
  && ok "the plan asks for the archetype and says nothing is written before the yes" || bad "plan's question"
[ "$(git -C "$repo" status --porcelain=v1 --ignored; git -C "$repo" rev-parse HEAD)" = "$before" ] \
  && ok "the repository is as it was: nothing written" || bad "the repository changed"
grep -qxF -- "- new: \`.plinth-adoption.yml\`" "$work/body" && grep -qxF -- "- unchanged: \`README.md\` (kept as \`FC-A02\`)" "$work/body" \
  && grep -qxF -- "- retirement candidate: \`.github/workflows/build.yml\` (not changed here)" "$work/body" \
  && grep -qxF -- "- untracked only: \`.env\` (removed from git, kept on disk here)" "$work/body" \
  && grep -qxF "In every other checkout, pulling this change once merged deletes these files from disk: copy them aside before pulling." "$work/body" \
  && grep -qF "Your code and tests: 0 lines changed · new 4 · left untouched 1 · retirement candidates 1" "$work/body" \
  && ok "the body's change map: new, unchanged (kept), untracked only, retirement candidate, and the summary line" || bad "change map"
# Only an id whose file this pull request adds (or the .env it untracks) is a reason;
# every other open one is named as still open (#1106 review: LICENSE is not added here).
why="$(sed -n '/^## Why each change/,/^## /p' "$work/body")"; still="$(sed -n '/^## Still open/,/^## /p' "$work/body")"
grep -qxF -- "- \`FC-A04\`: AGENTS.md present" <<<"$why" && grep -qxF -- "- \`FC-A28\`: no dotenv file is tracked" <<<"$why" \
  && grep -qxF -- "- \`FC-C02\`: uv.lock committed" <<<"$why" && ! grep -qF "FC-A01" <<<"$why" && grep -qxF -- "- \`FC-A01\`: LICENSE present" <<<"$still" \
  && ! grep -qE '`FC-E|`FC-G|`FC-F' "$work/body" \
  && ok "a reason only for what the pull request adds or untracks; the rest still open; no wall, machine or plinth item" || bad "why each change"
grep -qF "Merging starts the \`ci / *\` checks. Closing this pull request unmerged changes nothing." "$work/body" \
  && ok "the body says merging starts the checks and closing changes nothing" || bad "closing line"
grep -qxF "## Expected to fail on this pull request" "$work/body" && grep -qF -- "- \`ci / diff-size\`: " "$work/body" \
  && grep -qF -- "- \`ci / deps\`: GitHub's dependency graph is off" "$work/body" \
  && ok "the body says why ci / diff-size and ci / deps are expected to fail" || bad "expected reds"

run --paths
[ "$rc" = 0 ] && [ "$(cat "$work/out")" = "$(printf 'new\tAGENTS.md\nnew\t.github/workflows/ci.yml\nnew\tpyproject.toml\nnew\tuv.lock\nuntrack\t.env')" ] \
  && ok "--paths: what adopt-apply.sh writes, one new or untrack line each" || bad "--paths"

echo "-- the record is the one floor-check reads"
adopt="$work/adopted"; cp -R "$repo" "$adopt"; cp "$work/record" "$adopt/.plinth-adoption.yml"
grep -qxF "  - id: FC-A02" "$work/record" && grep -qxF "    reason: deliberately-different" "$work/record" \
  && ok "the file left untouched is kept as deliberately-different" || bad "kept entry"
if python3 "$root/scripts/floor-check.py" --root "$adopt" --print-adoption > "$work/adopt.json" 2> "$work/out"; then
  python3 "$root/tests/lib/json-schema-check.py" "$root/scripts/plinth-adoption.schema.json" "$work/adopt.json" > "$work/out" 2>&1 \
    && ok "floor-check reads the record and it passes the schema" || bad "record vs schema"
else bad "floor-check did not read the record"; fi

echo "-- nothing from the machine, and nothing the checker quoted"
# The machine's results and every message carry a home path and an account name;
# a result the registry lacks, and a renamed one, try to put text in the body.
python3 - "$floor" "$work/planted.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
leak = "/Users/someone-home/.claude/settings.json acct-someone"
for r in d["results"]:
    r["message"] = leak
    if r["id"] == "FC-A01":
        r["name"] = "planted name " + leak
d["results"] += [{"id": "FC-G01", "state": "warn", "area": "machine", "message": leak, "name": leak},
                 {"id": "FC-Z99", "state": "fail", "area": "files", "message": leak, "name": "planted id"}]
d["repo"] = "acct-someone/repo"; d["root"] = "/Users/someone-home/project"
json.dump(d, open(sys.argv[2], "w"))
PY
floor="$work/planted.json"
leaks=0
for m in --plan --body --record; do
  run "$m"; [ "$rc" = 0 ] || leaks=1
  grep -qE 'someone-home|acct-someone|planted|FC-Z99|FC-G01' "$work/out" && leaks=1
done
[ "$leaks" = 0 ] && ok "a planted home path, account name, renamed item and unknown id appear in no plan, body or record" || bad "machine results leaked"
floor="$work/floor.json"

echo "-- unsure: nothing printed"
refused() { # <description> [adopt-plan args...]
  local d="$1"; shift; run "$@"
  [ "$rc" = 1 ] && [ ! -s "$work/out" ] && grep -qF "nothing printed" "$work/err" && ok "$d" || bad "$d (rc $rc)"
}
cp "$pv" "$work/pv.good"
sed 's#  new      AGENTS.md#  new      ../outside.md#' "$work/pv.good" > "$pv"; refused "a preview path leaving the repository" --body
sed 's#  new      AGENTS.md#  new      /etc/passwd#' "$work/pv.good" > "$pv"; refused "an absolute preview path" --body
sed '$d' "$work/pv.good" > "$pv"; refused "a preview with no summary line (cut short)" --body
sed 's#  new      AGENTS.md#  something AGENTS.md#' "$work/pv.good" > "$pv"; refused "a preview line it does not read" --body
cp "$work/pv.good" "$pv"
echo '{"results": []}' > "$work/notfloor.json"; floor="$work/notfloor.json"; refused "JSON that is not floor-check/1" --body
floor="$work/floor.json"
refused "an --origin not in the record's form" --record --origin "local path"
run --record --archetype library; [ "$rc" = 1 ] && [ ! -s "$work/out" ] && ok "a preview rendered for another archetype than --archetype" || bad "archetype mismatch (rc $rc)"
mkdir -p "$work/notgit"
for m in --plan --body --record; do
  run "$m" --root "$work/notgit"
  [ "$rc" = 1 ] && [ ! -s "$work/out" ] && ok "$m where git cannot list the tracked files" || bad "$m outside a checkout (rc $rc)"
done

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
