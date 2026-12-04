#!/usr/bin/env python3
"""The list of what plinth and plinth-template retired (#1450),
scripts/retired-items.json, as docs/reference/retired-items.md describes it.

  retired-items.py check <root>
      Exit 1, with one line per fault, when the list does not read.
  retired-items.py since <root> <commit>
      Exit 1, with one line per item, when something left since <commit>
      (the release before) has no entry: a file of canary-template/ (the
      template's `cli` render at the pin, tests/template-render.sh), or a
      plinth `scripts/` file that render named. make-release.sh runs it.

Read-only: it reads the list and git's trees, and writes nothing."""
import json
import re
import subprocess
import sys
from pathlib import Path

LIST = "scripts/retired-items.json"
RENDER = "canary-template/"
# A kind the checker reads in the repository itself. A host object (a label,
# a ruleset, a repository setting) has no reader yet, so an entry for one
# would be listed and never looked for: refused until FC-A31 reads it.
KINDS = {"path", "script", "setting", "command", "input"}
KEYS = {"kind", "path", "names", "retired_in", "issue", "action"}
RELEASE = re.compile(r"(?:plinth|plinth-template) v\d+\.\d+\.\d+")
ISSUE = re.compile(r"(?:[\w.-]+/[\w.-]+)?#\d+")


def faults(data: object) -> list[str]:
    """One line per way the list's data breaks the format."""
    if not isinstance(data, dict) or not isinstance(data.get("items"), list):
        return ["the list is not an object with an `items` array"]
    out = []
    for i, e in enumerate(data["items"]):
        at = f"item {i + 1}"
        if not isinstance(e, dict):
            out.append(f"{at} is not an object")
            continue
        out += [f"{at}: unknown key `{k}`" for k in sorted(set(e) - KEYS)]
        if e.get("kind") not in KINDS:
            out.append(f"{at}: kind is not one of {', '.join(sorted(KINDS))}")
        path, names = e.get("path"), e.get("names")
        if path is None and names is None:
            out.append(f"{at}: neither a path nor names, so nothing would be looked for")
        if path is not None and not (isinstance(path, str) and path and not path.startswith("/")
                                     and ".." not in path.split("/")):
            out.append(f"{at}: path is not a relative path inside the repository")
        if names is not None and not (isinstance(names, list) and names
                                      and all(isinstance(n, str) and len(n.strip()) >= 3 for n in names)):
            out.append(f"{at}: names is not a list of names of three characters or more")
        if not (isinstance(e.get("retired_in"), str) and RELEASE.fullmatch(e["retired_in"])):
            out.append(f"{at}: retired_in is not `plinth vX.Y.Z` or `plinth-template vX.Y.Z`")
        if not (isinstance(e.get("issue"), str) and ISSUE.fullmatch(e["issue"])):
            out.append(f"{at}: issue is not `#N` or `owner/repo#N`")
        if not (isinstance(e.get("action"), str) and e["action"].strip()):
            out.append(f"{at}: no action")
    return out


def load(root: Path) -> tuple[list[dict], list[str]]:
    try:
        data = json.loads((root / LIST).read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        return [], [f"{LIST} does not read: {e}"]
    bad = faults(data)
    return ([] if bad else data["items"]), bad


def git(root: Path, *args: str) -> str:
    r = subprocess.run(["git", "-C", str(root), *args], check=False, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def files(root: Path, commit: str, under: str) -> set[str]:
    return set(filter(None, git(root, "ls-tree", "-r", "--name-only", "-z", commit, "--", under).split("\0")))


def missing(root: Path, old: str, items: list[dict]) -> list[str]:
    """What left between <old> and HEAD with no entry in <items>."""
    paths = {e["path"] for e in items if "path" in e}
    names = {n for e in items for n in e.get("names", ())}
    out = []
    for f in sorted(files(root, old, RENDER) - files(root, "HEAD", RENDER)):
        rendered = f[len(RENDER):]
        if rendered not in paths:
            out.append(f"the template's render no longer has {rendered}, and {LIST} has no entry with that path")
    for f in sorted(files(root, old, "scripts/") - files(root, "HEAD", "scripts/")):
        if f in names or f in paths:
            continue
        named = subprocess.run(["git", "-C", str(root), "grep", "-q", "-F", "-e", f, old, "--", RENDER],
                               check=False, capture_output=True)
        # A blob git cannot read is said only on stderr, with exit 0 or 1: a
        # search that did not read every file is no answer either way.
        if named.stderr.strip():
            raise RuntimeError(f"git grep {f} at {old} did not read every file: "
                               f"{named.stderr.decode(errors='replace').strip()}")
        if named.returncode == 0:
            out.append(f"plinth's {f} is gone and the template's render named it, and {LIST} has no entry naming it")
        elif named.returncode != 1:
            raise RuntimeError(f"git grep {f} at {old}: {named.stderr.decode(errors='replace').strip()}")
    return out


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[0] not in ("check", "since") or (argv[0] == "since") != (len(argv) == 3):
        print(__doc__, file=sys.stderr)
        return 2
    root = Path(argv[1])
    items, bad = load(root)
    for b in bad:
        print(f"  {b}")
    if bad or argv[0] == "check":
        return 1 if bad else 0
    try:
        gone = missing(root, argv[2], items)
    except RuntimeError as e:
        print(f"  {e}")
        return 1
    for g in gone:
        print(f"  {g}")
    return 1 if gone else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
