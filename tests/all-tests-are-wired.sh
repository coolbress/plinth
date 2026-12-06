#!/usr/bin/env bash
# Every tests/*.sh is a `run:` step in a workflow. A test file that is committed
# but never wired runs zero times while CI stays green.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# A test may instead be run by one other test that is itself a step: it says
# so in a line `# Wired through tests/<other>.sh`, and <other> must be a step
# and run it as "$root/tests/<name>" on a line that keeps its exit code
# (`|| <var>=$?`). tests/floor-check-cases.sh is the one
# (#1483): tests/floor-check-golden.sh runs it and fails on its verdict.
wired() { grep -q -E "^[[:space:]]*run: \./tests/$1\b" "$root"/.github/workflows/*.yml; }
missing=""
for f in "$root"/tests/*.sh; do
  name="$(basename "$f")"
  wired "$name" && continue
  via="$(sed -nE 's|^# Wired through tests/([a-z0-9_-]+\.sh)$|\1|p' "$f" | head -1)"
  if [ -n "$via" ] && [ "$via" != "$name" ] && wired "$via" && grep -F "\"\$root/tests/$name\"" "$root/tests/$via" | grep -qE '\|\| [A-Za-z_]+=\$\?'; then
    continue
  fi
  missing="$missing  $name${via:+ (says it is wired through $via, which is not a step or does not run it keeping its exit code)}"$'\n'
done
if [ -n "$missing" ]; then
  echo "  FAIL  tests not wired into .github/workflows/*.yml (they never run):"
  printf '%s' "$missing"; exit 1
fi
n="$(find "$root/tests" -maxdepth 1 -name '*.sh' | wc -l | tr -d ' ')"
echo "  PASS  all $n tests are wired"
