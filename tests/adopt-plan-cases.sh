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
  there    README.md  (the repository has it: left untouched; the template's differs: +40 -1 lines)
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
grep -qxF -- "- new: \`.plinth-adoption.yml\`" "$work/body" && grep -qxF -- "- unchanged: \`README.md\` (kept as \`FC-A02\`, deliberately-different): the template's version adds 40 lines and removes 1 against this one" "$work/body" \
  && grep -qxF -- "- retirement candidate: \`.github/workflows/build.yml\` (not changed here)" "$work/body" \
  && grep -qxF -- "- untracked only: \`.env\` (removed from git, kept on disk here)" "$work/body" \
  && grep -qxF "In every other checkout, pulling this change once merged deletes these files from disk: copy them aside before pulling." "$work/body" \
  && grep -qF "Your code and tests: 0 lines changed · new 4 · left untouched 1 · retirement candidates 1" "$work/body" \
  && ok "the body's change map: new, unchanged (kept), untracked only, retirement candidate, and the summary line" || bad "change map"
# A tracked .env: key rotation is handed to the person, in the plan and the body (Decided 2026-12-11 on #1115).
rot="These files are still in the git history: untracking keeps their values out of later commits only. Rotate every key and password in them at its issuer (make a new one, revoke the old), whether or not the history read above found it."
rotb="${rot/ history read above / history read }"
grep -qxF "$rot" "$work/out" && grep -qxF "$rotb" "$work/body" && ! grep -qF "history read above" "$work/body" \
  && [ "$(grep -nxF "$rot" "$work/out" | head -1 | cut -d: -f1)" -gt "$(grep -nF "Tracked .env files, untracked" "$work/out" | cut -d: -f1)" ] && ok "a tracked .env: the plan (after the history read, which it names above) and the body (naming none above) hand key rotation to the person" || bad "rotation line"
noenv="$work/noenv"; cp -R "$repo" "$noenv"; git -C "$noenv" rm -q --cached .env && git -C "$noenv" -c user.name=t -c user.email=t@t commit -qm untrack
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$noenv" --today 2026-12-02 --plan > "$work/out" 2> "$work/err"
[ "$?" = 0 ] && ! grep -qF "Rotate every key" "$work/out" && ok "no tracked .env: no rotation line" || bad "rotation without .env"
map="$(sed -n '/^## Change map/,/^## /p' "$work/body")"
grep -qxF -- "- unchanged: \`requirements.txt\`" <<<"$map" && grep -qxF -- "- unchanged: \`src/\` (1 file)" <<<"$map" \
  && ! grep -qF '`.github/`' <<<"$map" && [ "$(grep -c '^- ' <<<"$map")" = 10 ] \
  && ok "the change map's rest of the tree: each tracked file not named above, unchanged, by top-level entry" || bad "rest of the tree: $map"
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

echo "-- FC-D01 and zizmor (Decided 2026-12-11): not reported twice in the body, the read itself unchanged"
run --plan; grep -qxF "The repository's own workflows are read by zizmor in \`ci / lint\` once its earlier steps pass: first on this pull request." "$work/out" \
  && ok "the plan says zizmor reads the repository's own workflows in ci / lint once its earlier steps pass" || bad "zizmor in the plan"
zline="- actions or reusable workflows not pinned to a commit: \`ci / lint\` fails on them at zizmor (\`unpinned-uses\`), which reads this repository's own workflows once its earlier steps pass"
pins() { # <name> <workflow steps...>: a copy of the fixture whose workflow uses them; floor JSON in $work/<name>.json
  local r="$work/pins-$1"; shift; rm -rf "$r"; cp -R "$repo" "$r"
  { printf 'on: [push]\njobs:\n  b:\n    runs-on: ubuntu-latest\n    steps:\n'; for u in "$@"; do printf '      - uses: %s\n' "$u"; done; } > "$r/.github/workflows/build.yml"
  git -C "$r" -c user.name=t -c user.email=t@t commit -qam pins
  python3 "$root/scripts/floor-check.py" --root "$r" --no-network --format json > "$work/$(basename "$r").json" 2>/dev/null
  floor="$work/$(basename "$r").json"; prepo="$r"
}
d01() { python3 -c 'import json,sys; print(" ".join(sorted({r["state"]+":"+r["key"] for r in json.load(open(sys.argv[1]))["results"] if r["id"]=="FC-D01"})))' "$floor"; }
pin="actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1"
pins actions actions/checkout@v4 someone/repo/.github/workflows/x.yml@v1
[ "$(d01)" = "info:sha warn:bad" ] && ok "floor-check's own read: actions and a reusable workflow on tags are FC-D01 warnings, as before" || bad "FC-D01 read: $(d01)"
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$prepo" --today 2026-12-02 --body > "$work/out" 2>&1
still="$(sed -n '/^## Still open/,/^## /p' "$work/out")"
grep -qxF -- "$zline" <<<"$still" && ! grep -qF "FC-D01" "$work/out" \
  && ok "FC-D01 open only for actions and reusable workflows: the zizmor line in its place under what is still open" || bad "zizmor line in place of FC-D01"
for c in "image docker://alpine:3" "both actions/checkout@v4 docker://alpine:3" "form weird@v1"; do
  # shellcheck disable=SC2086 # a name and its uses
  pins $c
  python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$prepo" --today 2026-12-02 --body > "$work/out" 2>&1
  [[ "$(d01)" == *warn:bad* ]] && grep -qxF -- "- \`FC-D01\`: every action is pinned to a commit" "$work/out" && ! grep -qF -- "$zline" "$work/out" \
    && ok "FC-D01 open for ${c%% *} (an image, or a pin zizmor is not known to block): FC-D01 stays, no zizmor line" || bad "FC-D01 stays (${c%% *}): $(d01)"
done
# A uses: FC-D01 could not read (here inside a flow mapping), beside a tag zizmor blocks: FC-D01 stays.
pins unread actions/checkout@v4; printf '      - {uses: someone/act@v1}\n' >> "$prepo/.github/workflows/build.yml"
git -C "$prepo" -c user.name=t -c user.email=t@t commit -qam unread
python3 "$root/scripts/floor-check.py" --root "$prepo" --no-network --format json > "$floor" 2>/dev/null
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$prepo" --today 2026-12-02 --body > "$work/out" 2>&1
[[ "$(d01)" == *unknown:unread* ]] && grep -qxF -- "- \`FC-D01\`: every action is pinned to a commit" "$work/out" && ! grep -qF -- "$zline" "$work/out" \
  && ok "FC-D01 names a uses: it could not read: FC-D01 stays, no zizmor line" || bad "unread uses: $(d01)"
# zizmor in ci / lint is what the line names: only on a pull request adding the template's ci.yml,
# and only where the repository's own zizmor setup cannot turn unpinned-uses off (#1106 review).
stays() { # <description>: FC-D01 named, no zizmor line, in $work/out
  [[ "$(d01)" == *warn:bad* ]] && grep -qxF -- "- \`FC-D01\`: every action is pinned to a commit" "$work/out" && ! grep -qF -- "$zline" "$work/out" \
    && ok "$1: FC-D01 stays, no zizmor line" || bad "$1: $(d01)"
}
pins ownci actions/checkout@v4
sed 's#^  new      .github/workflows/ci.yml$#  there    .github/workflows/ci.yml  (the repository has it: left untouched; the same as the template'"'"'s)#' "$pv" > "$work/pv-ownci"
python3 "$plan" --floor "$floor" --preview "$work/pv-ownci" --archetype cli --root "$prepo" --today 2026-12-02 --plan > "$work/out" 2>&1
stays "the repository keeps its own ci.yml, so ci / lint does not run"
grep -qxF "The repository keeps its own .github/workflows/ci.yml, so plinth's \`ci / lint\`, and the zizmor read of the repository's workflows in it, do not run on this pull request." "$work/out" \
  && ! grep -qF "are read by zizmor in" "$work/out" && ok "its own ci.yml kept: the plan says ci / lint and its zizmor read do not run here" || bad "plan with its own ci.yml"
for cfg in .github/zizmor.yml zizmor.yaml; do
  pins "cfg$RANDOM" actions/checkout@v4; mkdir -p "$prepo/.github"; printf 'rules:\n  unpinned-uses:\n    disable: true\n' > "$prepo/$cfg"
  git -C "$prepo" add -A && git -C "$prepo" -c user.name=t -c user.email=t@t commit -qm cfg
  python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$prepo" --today 2026-12-02 --body > "$work/out" 2>&1
  stays "a zizmor config of the repository's own ($cfg)"
done
pins ignore "actions/checkout@v4 # zizmor: ignore[unpinned-uses]"
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$prepo" --today 2026-12-02 --body > "$work/out" 2>&1
stays "a zizmor: ignore comment in a workflow"
pins pinned "$pin"
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$prepo" --today 2026-12-02 --body > "$work/out" 2>&1
! grep -qF "FC-D01" "$work/out" && ! grep -qF -- "$zline" "$work/out" && ok "every pin on a commit: neither FC-D01 nor the zizmor line" || bad "pinned"
floor="$work/floor.json"

refused() { # <description> [adopt-plan args...]
  local d="$1"; shift; run "$@"
  [ "$rc" = 1 ] && [ ! -s "$work/out" ] && grep -qF "nothing printed" "$work/err" && ok "$d" || bad "$d (rc $rc)"
}
echo "-- a file both have: shown as a comparison; kept as deliberately-different unless the person says otherwise"
run --plan; grep -qF "kept as deliberately-different unless you say not-applicable or later for it." "$work/out" \
  && ok "the plan says a kept file's reason is deliberately-different unless the person says otherwise" || bad "kept reason in the plan"
cp "$pv" "$work/pv.keep"
for c in "the same as the template's|the same as the template's version" "the template's differs: binary|the template's version differs (binary)" \
         "not compared|not compared with the template's version" \
         "the template's differs: file mode only|the template's version differs in file mode only"; do
  sed "s#; the template's differs: +40 -1 lines)#; ${c%%|*})#" "$work/pv.keep" > "$pv"
  run --body; b="$(cat "$work/out")"; run --record
  case "$c" in the\ same*) kept=no ;; *) kept=yes ;; esac
  grep -qxF -- "- unchanged: \`README.md\`$([ $kept = yes ] && echo " (kept as \`FC-A02\`, deliberately-different)"): ${c#*|}" <<<"$b" \
    && { [ $kept = yes ] && grep -qxF "  - id: FC-A02" "$work/out" || { [ $kept = no ] && ! grep -qF "kept:" "$work/out"; }; } \
    && ok "README.md ${c%%|*}: shown so in the body; kept: $kept" || bad "comparison ${c%%|*}: $b"
done
cp "$work/pv.keep" "$pv"
for r in not-applicable later; do
  run --record --kept "README.md=$r"; cp "$work/out" "$work/rec-$r"
  adopt2="$work/adopted-$r"; rm -rf "$adopt2"; cp -R "$repo" "$adopt2"; cp "$work/rec-$r" "$adopt2/.plinth-adoption.yml"
  python3 "$root/scripts/floor-check.py" --root "$adopt2" --print-adoption > "$work/adopt-$r.json" 2>/dev/null \
    && python3 "$root/tests/lib/json-schema-check.py" "$root/scripts/plinth-adoption.schema.json" "$work/adopt-$r.json" > /dev/null 2>&1 \
    && grep -qxF "    reason: $r" "$work/rec-$r" && { [ $r != later ] || grep -qxF "    until: 2027-01-01" "$work/rec-$r"; } \
    && run --body --kept "README.md=$r" && grep -qF "(kept as \`FC-A02\`, $r)" "$work/out" \
    && ok "--kept README.md=$r: the record says so$([ $r = later ] && echo ', due with the wall'), floor-check reads it, the body shows it" || { cp "$work/rec-$r" "$work/out"; bad "--kept $r"; }
done
refused "--kept a path the repository does not keep" --record --kept "src/app.py=later"
refused "--kept a reason the record does not take" --record --kept "README.md=because"
refused "--kept one path twice" --record --kept "README.md=later" --kept "README.md=not-applicable"
sed "s#; the template's differs: +40 -1 lines)#; the same as the template's)#" "$work/pv.keep" > "$pv"
refused "--kept a file the same as the template's (nothing to keep)" --record --kept "README.md=later"
sed "s#; the template's differs: +40 -1 lines)#)#" "$work/pv.keep" > "$pv"
refused "a there line with no comparison" --body
cp "$work/pv.keep" "$pv"

echo "-- the rest of the tree, by top-level entry, whatever the repository's size"
big="$work/big"; rm -rf "$big"; cp -R "$repo" "$big"; mkdir -p "$big/data" "$big/.github/actions"
for i in $(seq 1 1500); do echo x > "$big/data/f$i.txt"; done
echo x > "$big/.github/actions/a.yml"; echo x > "$big/$(printf '\xeb\xa9\x94\xeb\xaa\xa8').txt"; echo x > "$big/odd\`name.md"
git -C "$big" add -A && git -C "$big" -c user.name=t -c user.email=t@t commit -qm big
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$big" --today 2026-12-02 --body > "$work/out" 2>"$work/err"; rc=$?
map="$(sed -n '/^## Change map/,/^## /p' "$work/out")"
[ "$rc" = 0 ] && grep -qxF -- "- unchanged: \`data/\` (1500 files)" <<<"$map" && grep -qxF -- "- unchanged: \`.github/\` (1 more file)" <<<"$map" \
  && grep -qxF -- "- unchanged: 2 more files, under names not shown here" <<<"$map" && ! grep -qF 'odd' "$work/out" \
  && [ "$(wc -c < "$work/out")" -lt 6000 ] \
  && ok "1500 files in one folder: one line; a folder with a named path: its other files as more; a name not plain or with a backtick: counted, not shown" || bad "big tree (rc $rc)"
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$big" --today 2026-12-02 --plan > "$work/bigplan" 2>/dev/null
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$big" --today 2026-12-02 --body > "$work/bigbody" 2>/dev/null
# Many top-level files: one counted line past 50, so the body stays within GitHub's 65,536 characters (#1106 review).
flat="$work/flat"; rm -rf "$flat"; cp -R "$repo" "$flat"; for i in $(seq 1 3000); do echo x > "$flat/notes-$i.md"; done
git -C "$flat" add -A && git -C "$flat" -c user.name=t -c user.email=t@t commit -qm flat
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$flat" --today 2026-12-02 --body > "$work/out" 2>/dev/null
grep -qxF -- "- unchanged: 3001 more files at the top level, not named one by one" "$work/out" && ! grep -qF 'notes-1.md' "$work/out" \
  && grep -qxF -- "- unchanged: \`src/\` (1 file)" "$work/out" && [ "$(wc -c < "$work/out")" -lt 65536 ] \
  && ok "3001 top-level files: one counted line, folders still one line each, the body under GitHub's limit" || bad "many top-level files"
dirs="$work/dirs"; rm -rf "$dirs"; cp -R "$repo" "$dirs"; for i in $(seq 1 3000); do mkdir -p "$dirs/pkg$i"; echo x > "$dirs/pkg$i/a.py"; done
git -C "$dirs" add -A && git -C "$dirs" -c user.name=t -c user.email=t@t commit -qm dirs
python3 "$plan" --floor "$floor" --preview "$pv" --archetype cli --root "$dirs" --today 2026-12-02 --body > "$work/out" 2>/dev/null
grep -qxF -- "- unchanged: 3001 more files in 3001 top-level folders, not named one by one" "$work/out" && ! grep -qF 'pkg1/' "$work/out" \
  && grep -qxF -- "- unchanged: \`requirements.txt\`" "$work/out" && [ "$(wc -c < "$work/out")" -lt 65536 ] \
  && ok "3001 top-level folders: one counted line, the body under GitHub's limit" || bad "many top-level folders"
python3 - "$work/bigplan" "$work/bigbody" <<'PY2' && ok "the plan shows the same change map: the body, byte for byte" || bad "plan's change map"
import sys
plan, body = (open(p, encoding="utf-8").read() for p in sys.argv[1:])
sys.exit(0 if "## Change map" in body and body in plan else 1)
PY2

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

echo "-- the history's secrets: shown in the plan; a revoked key's fingerprint in a new .gitleaksignore"
fpa="0123456789abcdef0123456789abcdef01234567:config/old.env:generic-api-key:3"
fpb="89abcdef0123456789abcdef0123456789abcdef:notes.txt:aws-access-token:1"
cat > "$work/history" <<HIST
history read: 2 secrets found by gitleaks 8.30.1 in the history, named by file, commit and rule (never the value):
  config/old.env, commit 0123456, rule generic-api-key, fingerprint $fpa
  notes.txt, commit 89abcde, rule aws-access-token, fingerprint $fpb
  revoke each key at its issuer first: removing it from the history does not undo its exposure
  a .gitleaksignore line (its fingerprint) goes into the adopt pull request only for a key you say is revoked
HIST
run --plan --history "$work/history" --revoked "$fpa"; cp "$work/out" "$work/hplan"
run --body --history "$work/history" --revoked "$fpa"; cp "$work/out" "$work/hbody"
run --gitleaksignore --history "$work/history" --revoked "$fpa"; cp "$work/out" "$work/hignore"
run --paths --history "$work/history" --revoked "$fpa"
grep -qxF "  history read: 2 secrets found by gitleaks 8.30.1 in the history, named by file, commit and rule (never the value):" "$work/hplan" \
  && grep -qxF "    notes.txt, commit 89abcde, rule aws-access-token, fingerprint $fpb" "$work/hplan" \
  && grep -qxF ".gitleaksignore, a new file, for the keys you said are revoked:" "$work/hplan" \
  && ok "the plan shows the history read as printed, and the .gitleaksignore it adds" || { cp "$work/hplan" "$work/out"; bad "history in the plan"; }
[ "$(grep -v '^#' "$work/hignore")" = "$fpa" ] && grep -qxF "$fpa" "$work/hplan" && tail -1 "$work/out" | grep -qxF "$(printf 'write\t.gitleaksignore')" \
  && ok "only the revoked key's fingerprint goes into .gitleaksignore, which --paths names to write" || bad "the .gitleaksignore"
python3 - "$work/hplan" "$work/hbody" <<'PY2' && ok "the plan still shows the body byte for byte" || bad "plan vs body with the history"
import sys
plan, body = (open(p, encoding="utf-8").read() for p in sys.argv[1:])
sys.exit(0 if body in plan else 1)
PY2
grep -qxF -- "- new: \`.gitleaksignore\` (1 keys of the history's, revoked at their issuer)" "$work/hbody" \
  && grep -qF -- "- \`ci / secrets\`: gitleaks finds 1 secrets that \`.gitleaksignore\` does not list in the commits this pull request reaches." "$work/hbody" \
  && ! grep -qE 'notes\.txt|old\.env|0123456|89abcde' "$work/hbody" \
  && ok "the body names the new .gitleaksignore and the key left red, and no file, commit or fingerprint of the history" || { cp "$work/hbody" "$work/out"; bad "the body with the history"; }
run --body --history "$work/history" --revoked "$fpa" --revoked "$fpb"
! grep -qF "ci / secrets" "$work/out" && grep -qF "(2 keys of the history's" "$work/out" \
  && ok "every key revoked: ci / secrets is not expected to fail" || bad "all revoked"
# ci / secrets fails only on a finding whose commit HEAD reaches; one only another ref holds is a warning there.
side="$(git -C "$repo" -c user.name=t -c user.email=t@t commit-tree "HEAD^{tree}" -m side)"; head="$(git -C "$repo" rev-parse HEAD)"
cat > "$work/history-refs" <<HIST
history read: 3 secrets found by gitleaks 8.30.1 in the history, named by file, commit and rule (never the value):
  a.env, commit ${side:0:7}, rule r, fingerprint $side:a.env:r:1
  b.env, commit ${head:0:7}, rule r, fingerprint $head:b.env:r:1
  b.env, commit ${head:0:7}, rule r, fingerprint $head:b.env:r:1
HIST
run --body --history "$work/history-refs"
grep -qF "gitleaks finds 2 secrets that \`.gitleaksignore\` does not list in the commits this pull request reaches" "$work/out" \
  && run --body --history "$work/history-refs" --revoked "$head:b.env:r:1" && ! grep -qF "ci / secrets" "$work/out" \
  && ok "ci / secrets expected red only for findings HEAD reaches, counted by finding: two sharing a revoked fingerprint both silenced" || bad "reached findings"
echo "history read: no secret found by gitleaks 8.30.1 in any ref's history" > "$work/history-none"
run --body --history "$work/history-none"; b="$(cat "$work/out")"; run --body
[ "$b" = "$(cat "$work/out")" ] && run --paths --history "$work/history-none" && ! grep -qF gitleaksignore "$work/out" \
  && ok "nothing found: the body and the paths are those of no history read" || bad "nothing found"
refused "a --revoked fingerprint the history read did not print" --body --history "$work/history" --revoked "0123456789abcdef0123456789abcdef01234567:x:y:1"
refused "a --revoked with no --history" --body --revoked "$fpa"
# A finding whose fingerprint was not read has none to revoke: "not read" is not one (#1537 review).
printf 'history read: 1 secrets found by gitleaks 8.30.1 in the history, named by file, commit and rule (never the value):\n  b.env, commit 0123456, rule r, fingerprint not read\n' > "$work/history-notread"
refused "--revoked \"not read\", the words of a finding with no fingerprint" --gitleaksignore --history "$work/history-notread" --revoked "not read"
run --body --history "$work/history-notread"
grep -qF -- "- \`ci / secrets\`: gitleaks finds 1 secrets" "$work/out" && ok "a finding with no fingerprint stays counted as a ci / secrets red" || bad "no-fingerprint finding counted"
sed "1s/: 2 secrets/: 3 secrets/" "$work/history" > "$work/history-bad"
refused "a history read whose count is not its number of findings" --body --history "$work/history-bad"
echo "something else" > "$work/history-bad"; refused "a history file that is not the history read's output" --body --history "$work/history-bad"
echo "$fpb" > "$repo/.gitleaksignore"
run --plan --history "$work/history" --revoked "$fpa"
grep -qF "The repository's own .gitleaksignore is left untouched; add these lines to it yourself" "$work/out" && grep -qxF "  $fpa" "$work/out" \
  && run --paths --history "$work/history" --revoked "$fpa" && ! grep -qF gitleaksignore "$work/out" \
  && ok "a .gitleaksignore already there: left untouched, the lines listed to add by hand" || bad "existing .gitleaksignore"
rm -f "$repo/.gitleaksignore"

echo "-- unsure: nothing printed"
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
