#!/usr/bin/env bash
# docs/reference/floor-check-scorecard.md has one row for every check id in
# scripts/floor-check.py's REGISTRY (#1157), a row for no other id, a last
# column that names a Scorecard check or `plinth-specific`, and states the rule
# for a new general check. Offline; a check id added without its row fails here.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
py="$(command -v python3)" || { echo "  FAIL  no python3"; exit 1; }
"$py" -c 'import sys; sys.exit(sys.version_info < (3, 11))' \
  || { echo "  FAIL  needs python3 3.11 or later, as the runner has; got $("$py" --version 2>&1)"; exit 1; }

"$py" -I - "$root" <<'PY'
import importlib.util, re, sys
from pathlib import Path
root = Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("floor_check", root / "scripts/floor-check.py")
fc = importlib.util.module_from_spec(spec); spec.loader.exec_module(fc)
page = root / "docs/reference/floor-check-scorecard.md"
passed = failed = 0
def ok(msg):
    global passed; passed += 1; print(f"  PASS  {msg}")
def bad(msg, detail=()):
    global failed; failed += 1; print(f"  FAIL  {msg}")
    for d in detail: print(f"        {d}")
if not page.is_file():
    bad(f"no {page.relative_to(root)}"); print(f"-- 0 passed, 1 failed"); sys.exit(1)
text = page.read_text(encoding="utf-8")
SCORECARD = {"Binary-Artifacts", "Branch-Protection", "CI-Tests", "CII-Best-Practices", "Code-Review",
             "Contributors", "Dangerous-Workflow", "Dependency-Update-Tool", "Fuzzing", "License", "Maintained",
             "Packaging", "Pinned-Dependencies", "SAST", "SBOM", "Security-Policy", "Signed-Releases",
             "Token-Permissions", "Vulnerabilities", "Webhooks", "plinth-specific"}
rows = {}; dup = []; badcol = []
for ln in text.splitlines():
    m = re.match(r"^\| (FC-[A-Z]\d{2}) \| .* \| ([^|]+) \|$", ln)
    if not m: continue
    cid, last = m.group(1), m.group(2).strip()
    if cid in rows: dup.append(cid)
    rows[cid] = last
    if last not in SCORECARD: badcol.append(f"{cid}: {last}")
missing = sorted(set(fc.REGISTRY) - set(rows))
extra = sorted(set(rows) - set(fc.REGISTRY))
if not missing: ok(f"every one of {len(fc.REGISTRY)} registered check ids has a row")
else: bad("check ids with no row", missing)
if not extra: ok("no row names an id the registry lacks")
else: bad("rows for ids the registry lacks", extra)
if not dup: ok("no id has two rows")
else: bad("ids with two rows", dup)
if not badcol: ok("every last column is a Scorecard check or plinth-specific")
else: bad("last columns that name no Scorecard check", badcol)
if "## The rule for a new general check" in text and "why Scorecard, zizmor or the CI wall does not already cover it" in text:
    ok("the page states the rule for a new general check")
else:
    bad("the page does not state the rule for a new general check")
print(f"-- {passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
PY
