"""Write a recorded checker run the same on every machine (#1103, #1456).

    python3 floor_golden_norm.py <root> <home> <tmp>  < text  > normalised text

tests/floor-check-golden.sh imports norm() for the records it compares;
tests/floor-golden-norm-cases.sh feeds it lines. <tmp> is the TMPDIR the
cases test ran with: the fixtures' temporary directories are made in it.

- A directory mktemp made (tmp.XXXXXXXXXX under $TMPDIR, /tmp or macOS's
  /var/folders/.../T, which it uses whatever $TMPDIR says), with every
  directory above it, written as it was passed or as resolved, is $WORK.
- A `not yet confirmed:` line cut at 300 characters inside a temporary path
  is cut at another place on another machine, whose path is longer or
  shorter: from that path on, the cut is written as one placeholder. The cut
  can fall after the path's `tmp.` part, or, when <tmp> is long, before it;
  a line cut before the path begins, or inside a path that is not under
  <tmp> (as written or as resolved), is kept as it is.
- This checkout is $ROOT, and the home folder $HOME.
"""

from __future__ import annotations

import os
import re
import sys

WORK = re.compile(r"(?:/[^/\s'\"=:]+)*/tmp\.[A-Za-z0-9]{6,}")
_TAIL = r"(; run /plinth:floor-check where it can read this: \S+)$"
# Cut after the temporary directory's own `tmp.` part.
CUT = re.compile(r"^(not yet confirmed: .*?)/\S*tmp\..*?\.\.\." + _TAIL, re.MULTILINE)
# Cut in the last word, a path: a temporary one if it is the start of <tmp>/tmp.
CUT_EARLY = re.compile(r"^(not yet confirmed: .*?)(/\S*)\.\.\." + _TAIL, re.MULTILINE)
PLACEHOLDER = "<a temporary path, then cut>"


def norm(s: str, root: str, home: str, tmp: str) -> str:
    # <tmp> as written and as resolved (macOS: /tmp is /private/tmp).
    starts = {t.rstrip("/") + "/tmp." for t in (tmp, os.path.realpath(tmp))}
    s = CUT.sub(r"\1" + PLACEHOLDER + r"\2", s)
    s = CUT_EARLY.sub(lambda m: m[1] + PLACEHOLDER + m[3] if any(x.startswith(m[2]) for x in starts) else m[0], s)
    s = WORK.sub("$WORK", s)
    return s.replace(root, "$ROOT").replace(home, "$HOME")


if __name__ == "__main__":
    sys.stdout.write(norm(sys.stdin.read(), *sys.argv[1:4]))
