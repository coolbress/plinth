#!/usr/bin/env bash
# The reason tokens of scripts/merge-when-green.sh (#1467), read from the
# script and from docs/reference/merge-when-green-reasons.md:
#   - every token ever released, held in tests/fixtures/merge-when-green-reasons.txt,
#     is still a row of the page: a token is never renamed or removed
#     (`--write` adds the page's new ones to the held list);
#   - every `stop` call in the script names, as its first argument, a token
#     the page lists, and every listed token is printed by some stop unless its
#     row says it no longer is;
#   - the page says an unknown token is "reason not known".
# That each stop prints exactly one `reason:` line when it runs is
# tests/merge-when-green-cases.sh's, which reads every run of its cases.
#
#   tests/merge-when-green-reasons.sh           check
#   tests/merge-when-green-reasons.sh --write   add the page's tokens the held list lacks
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$root" "${1:-}" <<'PY'
import re, sys
from pathlib import Path

root, mode = Path(sys.argv[1]), sys.argv[2]
page = (root / "docs/reference/merge-when-green-reasons.md").read_text(encoding="utf-8")
held_file = root / "tests/fixtures/merge-when-green-reasons.txt"
script = (root / "scripts/merge-when-green.sh").read_text(encoding="utf-8")
passed = failed = 0


def ok(m):
    global passed
    passed += 1
    print(f"  PASS  {m}")


def bad(m, items=()):
    global failed
    failed += 1
    print(f"  FAIL  {m}")
    for i in items:
        print(f"        {i}")


rows = {m.group(1): m.group(0) for m in re.finditer(r"^\| `([a-z0-9-]+)` \|.*$", page, re.M)}
held = [t for t in held_file.read_text(encoding="utf-8").split() if t]
if mode == "--write":
    new = [t for t in rows if t not in held]
    held_file.write_text("".join(t + "\n" for t in held + new), encoding="utf-8")
    print(f"  wrote {held_file.relative_to(root)}: {len(new)} added")
    held = held + new

print("-- the held tokens")
gone = [t for t in held if t not in rows]
ok(f"all {len(held)} held tokens are rows of the page") if not gone else bad(
    "held tokens the page no longer lists (a token is never renamed or removed)", gone)
new = [t for t in rows if t not in held]
ok("every token of the page is held") if not new else bad(
    "tokens of the page not held (rerun with --write)", new)

print("-- the script's stops")
# A `stop` in command position: at a line's start, or after ||, &&, ;, {, ),
# then, else or do. Comment lines are left out.
code = [ln for ln in script.splitlines() if not ln.lstrip().startswith("#")]
call = re.compile(r"(?:^|\|\||&&|;|\{|\)|\bthen|\belse|\bdo)\s*stop\s+(.*)")
# The token, bare or quoted with its keys: "<token>$(kv <key> "$<var>")...".
shape = re.compile(r'^(?:([a-z0-9-]+)|"([a-z0-9-]+)(?:\$\(kv [a-z]+ "\$[a-z_]+"\))*")(?:\s|$)')
used, wrong = set(), []
calls = 0
for ln in code:
    for m in call.finditer(ln):
        calls += 1
        s = shape.match(m.group(1))
        t = s and (s.group(1) or s.group(2))
        if t and t in rows:
            used.add(t)
        else:
            wrong.append(ln.strip()[:120])
ok(f"all {calls} stop calls name a listed token first") if calls and not wrong else bad(
    "stop calls whose first argument is not a listed token", wrong or ["no stop call found"])
defn = re.search(r"^stop\(\) \{(.*)\}$", script, re.M)
ok("stop() prints one reason: line after the STOP: lines") if defn and defn.group(1).count("reason: ") == 1 \
    and defn.group(1).index("STOP: ") < defn.group(1).index("reason: ") else bad("stop() and its reason: line")
unused = [t for t in rows if t not in used and "no longer printed" not in rows[t]]
ok("every listed token is printed by some stop") if not unused else bad(
    "listed tokens no stop prints (mark the row 'no longer printed')", unused)

print("-- the page")
ok('the page says an unknown token is "reason not known"') if '"stopped, reason not known"' in page else bad(
    'the page does not say an unknown token is "reason not known"')

print(f"-- {passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
PY
