#!/usr/bin/env bash
# tests/floor-check-golden.sh writes each recorded run the same on every
# machine (#1456): tests/lib/floor_golden_norm.py is fed `not yet confirmed:`
# lines that scripts/floor-check.py's own cut at 300 characters made, with a
# short and a long TMPDIR, cut before the temporary path, inside it (before
# and after its `tmp.` part) and after it. The whole golden is not run here.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
py="$(command -v python3)" || { echo "  FAIL  no python3"; exit 1; }
"$py" -c 'import sys; sys.exit(sys.version_info < (3, 11))' \
  || { echo "  FAIL  needs python3 3.11 or later, as the runner has; got $("$py" --version 2>&1)"; exit 1; }

"$py" - "$root" <<'PY'
import importlib.util, sys
root = sys.argv[1]
def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m
fc = load("floor_check", f"{root}/scripts/floor-check.py")
norm = load("floor_golden_norm", f"{root}/tests/lib/floor_golden_norm.py").norm

PLACE = "<a temporary path, then cut>"
SHORT = "/tmp/floor-golden.AbC123/tmp"                       # CI's length
LONG = "/private/var/folders/rv/" + "x" * 100 + "/T/floor-golden.AbC123/tmp"   # cut falls before tmp.
passed = failed = 0
def check(name, ok, detail=""):
    global passed, failed
    if ok: passed += 1; print(f"  PASS  {name}")
    else: failed += 1; print(f"  FAIL  {name}"); detail and print("        " + detail.replace("\n", "\n        "))

def line(msg):
    """The checker's own --verdicts line for an unknown with this message."""
    (out,) = fc.verdict_lines({"state": "unknown", "msg": msg})
    return out
def both(msg_for, tmps=(SHORT, LONG)):
    """The line made and normalised under the short and the long TMPDIR."""
    return [(line(msg_for(t)), norm(line(msg_for(t)), root, "/home/nobody", t)) for t in tmps]

mkt = "plugins not checked: the plinth marketplace's copy and its marketplace.json not read through "
path = "/tmp.Xy12ab34Cd/pconf/plugins/known_marketplaces.json (KeyError)"

# Inside the temporary path: after its tmp. part with the short TMPDIR,
# before it with the long one; written the same.
(rs, ns), (rl, nl) = both(lambda t: mkt + t + path)
check("cut inside the temporary path: the short TMPDIR cuts after tmp., the long one before it",
      "tmp." in rs.split("...")[0][-60:] and "tmp." not in rl.rsplit("...", 1)[0], f"{rs}\n{rl}")
check("cut inside the temporary path, before or after tmp.: one placeholder, the same line",
      ns == nl and f"through {PLACE}; run " in ns, f"{ns}\n{nl}")

# The same line as resolved: the checker resolves a root, so on macOS a path
# under /tmp comes out under /private/tmp. The golden gives both forms; this
# case gives them as text, so it reads no symlink and is the same on Linux.
written = "/tmp/folders/rv/" + "x" * 100 + "/T/floor-golden.AbC123/tmp"
real = "/private" + written
rs = line(mkt + real + path)
ns = norm(rs, root, "/home/nobody", written, real)
only = norm(rs, root, "/home/nobody", written)
check("cut before tmp. in the resolved form, both forms given: the placeholder; the written form alone keeps it",
      f"through {PLACE}; run " in ns and "tmp." not in rs.rsplit("...", 1)[0] and PLACE not in only, f"{ns}\n{only}")

# The whole message a path: the long TMPDIR cuts inside the folders above it.
deep = "/tmp.Xy12ab34Cd/pconf/" + "p" * 120 + "/known_marketplaces.json (KeyError)"
(rs, ns), (rl, nl) = both(lambda t: t + deep)
check("a message that is only a path, cut in the folders above the temporary one: the same line",
      "tmp." not in rl.rsplit("...", 1)[0] and ns == nl and ns.startswith(f"not yet confirmed: {PLACE}; run "), f"{ns}\n{nl}")

# After the temporary path: the cut falls in the words that follow it.
after = " and then " + "w" * 200
(rs, ns), (rl, nl) = both(lambda t: "sandbox.enabled is not true in " + t + path + after)
check("cut after the temporary path (short TMPDIR) or inside it (long): one placeholder from the path on, the same line",
      "KeyError" in rs and ns == nl and f"true in {PLACE}; run " in ns, f"{ns}\n{nl}")

# Before the temporary path: the cut falls in the words before it, which no
# machine changes; the line is kept as the checker wrote it.
before = "settings not read: " + "v" * 160 + " in "
(rs, ns), (rl, nl) = both(lambda t: before + t + path)
check("cut before the temporary path: the line is kept as it is, the same on both",
      ns == nl == rs and PLACE not in ns, f"{ns}\n{nl}")

# A path that is not under TMPDIR, cut inside: kept, so a cut that moved
# there is seen.
other = lambda t: mkt + "/usr/local/share/" + "d" * 100 + "/known_marketplaces.json"
(rs, ns), (rl, nl) = both(other)
check("cut inside a path that is not a temporary one: kept as it is",
      ns == rs and PLACE not in ns and ns.endswith(fc.SKIP_NEXT), ns)

# A line that is not cut: the path is $WORK, no placeholder.
MID = "/private/var/folders/rv/" + "x" * 30 + "/T/floor-golden.AbC123/tmp"
(rs, ns), (rl, nl) = both(lambda t: "sandbox.enabled is not true in " + t + "/tmp.Xy12ab34Cd/s.json", (SHORT, MID))
check("a line that is not cut: the temporary path is $WORK, the same on both",
      ns == nl and "in $WORK/s.json; run " in ns and PLACE not in ns, ns)

print(f"-- {passed} passed, {failed} failed")
sys.exit(failed != 0)
PY
