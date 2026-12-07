#!/usr/bin/env bash
# `scripts/create-tag-ruleset.sh`. No network: `gh` is mocked.
#
# Four properties:
#   1 creation is not blocked; blocking it blocks releases. Only deletion and
#     moving (non-fast-forward) are.
#   2 zero bypass actors, the same discipline as the branch ruleset.
#   3 never created twice: two rulesets on one target and nobody knows which
#     one holds.
#   4 written, then read back: a 200 is not proof that it took (measured).
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "tag-ruleset: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

cat > "$work/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -u
# The tag rulesets' ids: before the write, one when ALREADY=1, and one on the
# second page when ON_PAGE_2=1, seen only with --paginate; after it, AFTER_COUNT.
case "$*" in
  *"-X POST"*)  cat >/dev/null; : > "$WRITTEN"; exit 0 ;;
  *".id"*)
    [ "${GH_FAIL:-0}" = 1 ] && { echo "HTTP 502" >&2; exit 1; }
    if [ -e "$WRITTEN" ]; then for _ in $(seq 1 "${AFTER_COUNT:-1}"); do echo 7; done; exit 0; fi
    [ "${ALREADY:-0}" = 1 ] && echo 7
    case "$*" in *--paginate*) [ "${ON_PAGE_2:-0}" = 1 ] && echo 9 ;; esac ;;
esac
exit 0
MOCK
chmod +x "$work/bin/gh"; export PATH="$work/bin:$PATH"; export WRITTEN="$work/written"

pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

# The body, extracted from the script itself and run.
BODY="$(sed -n '/^body() {/,/^}/p' "$root/scripts/create-tag-ruleset.sh" | sed '1d;$d' | bash)"
if echo "$BODY" | jq -e '.target == "tag"' >/dev/null; then ok "targets tags"; else bad "target is not tag"; fi
if echo "$BODY" | jq -e '(.bypass_actors | length) == 0' >/dev/null; then ok "zero bypass actors"; else bad "bypass actors present; the branch ruleset has none"; fi
if echo "$BODY" | jq -e '[.rules[].type] | sort == ["deletion","non_fast_forward"]' >/dev/null; then ok "blocks deletion and moving only"; else bad "rules differ"; fi
if echo "$BODY" | jq -e '[.rules[].type] | index("creation") == null' >/dev/null; then ok "creation is not blocked (blocking it blocks releases)"; else bad "creation is blocked"; fi
if echo "$BODY" | jq -e '.enforcement == "active"' >/dev/null; then ok "enforcement is active"; else bad "enforcement is not active"; fi

# Never twice.
rm -f "$WRITTEN"; ALREADY=1 "$root/scripts/create-tag-ruleset.sh" r/r >"$work/out" 2>&1
if grep -q "already exists" "$work/out"; then ok "an existing tag ruleset is left alone"; else bad "created twice"; fi
# Every page of the list is read (#1484): one on the second page is still one.
rm -f "$WRITTEN"; ON_PAGE_2=1 "$root/scripts/create-tag-ruleset.sh" r/r >"$work/out" 2>&1
if grep -q "already exists" "$work/out" && [ ! -e "$WRITTEN" ]; then ok "a tag ruleset on the list's second page is left alone"
else bad "a tag ruleset on the second page was not seen: $(cat "$work/out")"; fi
# A list that cannot be read writes nothing and fails.
rm -f "$WRITTEN"
if GH_FAIL=1 "$root/scripts/create-tag-ruleset.sh" r/r >"$work/out" 2>&1; then bad "an unread list passed"
elif [ ! -e "$WRITTEN" ] && grep -q "could not be read" "$work/out"; then ok "a list that cannot be read writes nothing and fails"
else bad "an unread list: $(cat "$work/out")"; fi

# Written, then read back.
rm -f "$WRITTEN"
if AFTER_COUNT=0 "$root/scripts/create-tag-ruleset.sh" r/r >"$work/out" 2>&1
then bad "a silent no-op passed"
elif grep -q "not applied" "$work/out"; then ok "a write that did not take fails and says so"
else bad "failed without saying why"; fi

# ruleset-tags.json, the one /plinth:new-project applies to a releasing
# archetype (#772): v* tags, and a uv workspace member's own tags of the
# shape <prefix>-v<version> (#931), deletion and every update blocked (a
# non_fast_forward rule would let a tag move to a later commit), creation
# not, and no bypass.
t="$root/ruleset-tags.json"
if [ "$(jq -c '[.target, .enforcement, .conditions.ref_name.include, .conditions.ref_name.exclude, ([.rules[].type] | sort), .bypass_actors]' "$t")" \
   = '["tag","active",["refs/tags/v*","refs/tags/*-v*"],[],["deletion","update"],[]]' ]
then ok "ruleset-tags.json: v* and *-v* tags, deletion and update blocked, creation not, no bypass"
else bad "ruleset-tags.json is not the tag ruleset #772 and #931 ask for: $(jq -c . "$t")"; fi

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]
