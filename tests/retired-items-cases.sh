#!/usr/bin/env bash
# scripts/retired-items.json, the list of what plinth and plinth-template
# retired (#1450), and scripts/retired-items.py, which reads it:
#   - the list in this commit reads, and has an entry for scripts/heavy.sh
#     with its release and an action;
#   - each way the format breaks is refused with its reason, a host kind
#     among them (no reader yet);
#   - `since` names a rendered file or a plinth script the render named that
#     left with no entry, and passes with one, on a repository built here.
# make-release.sh's stop on `since` is tests/make-release-guards.sh's.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tool="$root/scripts/retired-items.py"
work="$(mktemp -d)" || { echo "retired-items-cases: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        /'; return 0; }

echo "-- the list in this commit"
out="$(python3 "$tool" check "$root" 2>&1)" && ok "the list reads" || bad "the list reads" "$out"
python3 - "$root/scripts/retired-items.json" <<'PY' && ok "scripts/heavy.sh has an entry with its release and an action" || bad "scripts/heavy.sh has an entry"
import json, sys
items = json.load(open(sys.argv[1]))["items"]
e = next(e for e in items if e.get("path") == "scripts/heavy.sh")
assert e["retired_in"] == "plinth-template v1.55.0" and e["action"].strip()
PY

echo "-- a list that does not read"
mkdir -p "$work/bad/scripts"
refused() { # <name> <items JSON> <expected text>
  printf '{"items": %s}\n' "$2" > "$work/bad/scripts/retired-items.json"
  local o; o="$(python3 "$tool" check "$work/bad" 2>&1)"
  if [ $? -ne 0 ] && grep -qF -- "$3" <<<"$o"; then ok "$1"; else bad "$1" "$o"; fi
}
good='"retired_in": "plinth v1.0.0", "issue": "#1", "action": "do it"'
refused "a host kind is refused (no reader yet)"      "[{\"kind\": \"label\", \"names\": [\"old-label\"], $good}]" "kind is not one of"
refused "an item with neither a path nor names"       "[{\"kind\": \"path\", $good}]"                              "neither a path nor names"
refused "a path that leaves the repository"           "[{\"kind\": \"path\", \"path\": \"../x\", $good}]"          "not a relative path"
refused "an absolute path"                            "[{\"kind\": \"path\", \"path\": \"/etc/x\", $good}]"        "not a relative path"
refused "a name too short to look for"                "[{\"kind\": \"setting\", \"names\": [\"ab\"], $good}]"      "three characters or more"
refused "a release that is not plinth's or the template's" "[{\"kind\": \"path\", \"path\": \"x\", \"retired_in\": \"v1\", \"issue\": \"#1\", \"action\": \"a\"}]" "retired_in is not"
refused "no issue"                                    "[{\"kind\": \"path\", \"path\": \"x\", \"retired_in\": \"plinth v1.0.0\", \"action\": \"a\"}]" "issue is not"
refused "no action"                                   "[{\"kind\": \"path\", \"path\": \"x\", \"retired_in\": \"plinth v1.0.0\", \"issue\": \"#1\", \"action\": \" \"}]" "no action"
refused "an unknown key"                              "[{\"kind\": \"path\", \"path\": \"x\", \"when\": 1, $good}]" "unknown key \`when\`"
printf 'not json\n' > "$work/bad/scripts/retired-items.json"
o="$(python3 "$tool" check "$work/bad" 2>&1)"; [ $? -ne 0 ] && grep -qF "does not read" <<<"$o" && ok "a file that is not JSON" || bad "a file that is not JSON" "$o"

echo "-- since: what left with no entry"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
r="$work/repo"; mkdir -p "$r/scripts" "$r/canary-template/scripts"
g() { git -C "$r" "$@"; }
printf '{"items": []}\n' > "$r/scripts/retired-items.json"
printf 'run scripts/helper.sh, then scripts/kept.sh\n' > "$r/canary-template/README.md"
printf 'x\n' > "$r/canary-template/scripts/helper.sh"
printf 'x\n' > "$r/scripts/helper.sh"; printf 'x\n' > "$r/scripts/internal.sh"; printf 'x\n' > "$r/scripts/kept.sh"
g init -q -b main; g add -A; g commit -q -m before; before="$(g rev-parse HEAD)"
o="$(python3 "$tool" since "$r" "$before" 2>&1)" && ok "nothing left: nothing asked" || bad "nothing left: nothing asked" "$o"
g rm -q canary-template/scripts/helper.sh scripts/helper.sh scripts/internal.sh; g commit -q -m after
o="$(python3 "$tool" since "$r" "$before" 2>&1)"; rc=$?
[ $rc -ne 0 ] && ok "a rendered file gone with no entry is refused" || bad "a rendered file gone with no entry is refused" "$o"
grep -qF "the template's render no longer has scripts/helper.sh" <<<"$o" && ok "  and the rendered file is named" || bad "  and the rendered file is named" "$o"
grep -qF "plinth's scripts/helper.sh is gone and the template's render named it" <<<"$o" && ok "  and plinth's script the render named" || bad "  and plinth's script the render named" "$o"
grep -qF "internal.sh" <<<"$o" && bad "  a plinth script the render never named is not asked for" "$o" || ok "  a plinth script the render never named is not asked for"
printf '{"items": [{"kind": "script", "path": "scripts/helper.sh", "retired_in": "plinth v1.0.0", "issue": "#1", "action": "delete it"}]}\n' > "$r/scripts/retired-items.json"
o="$(python3 "$tool" since "$r" "$before" 2>&1)" && ok "one entry with the path covers both" || bad "one entry with the path covers both" "$o"
o="$(python3 "$tool" since "$r" no-such-commit 2>&1)"; [ $? -ne 0 ] && ok "a commit git cannot read stops it, not read as nothing left" || bad "a commit git cannot read stops it" "$o"
# The render's old README unreadable (a partial clone, a lost object): git grep
# says so only on stderr and exits 1, which alone reads as "never named".
blob="$(g rev-parse "$before:canary-template/README.md")"; obj="$r/.git/objects/${blob:0:2}/${blob:2}"
mv "$obj" "$work/hidden-object"
o="$(python3 "$tool" since "$r" "$before" 2>&1)"; rc=$?
if [ $rc -ne 0 ] && grep -qF "did not read every file" <<<"$o"; then ok "an old render file git cannot read stops it, not read as never named"
else bad "an old render file git cannot read stops it" "rc=$rc $o"; fi
mv "$work/hidden-object" "$obj"
o="$(python3 "$tool" since "$r" "$before" 2>&1)" && ok "  and with it readable again, it passes" || bad "  and with it readable again, it passes" "$o"

echo "-- $pass passed, $fail failed"
[ "$fail" -eq 0 ]
