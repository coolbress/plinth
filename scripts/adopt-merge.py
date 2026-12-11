#!/usr/bin/env python3
"""The merge plan for files a repository plinth did not make already had (#1115).

    adopt-merge.py --render <the template's render, as adopt-preview.sh --keep leaves it>
                   [--root .] (--plan | --paths | --file <path> | --record | --body)

After the adopt pull request (#1106) is merged, each file the repository has
that the template also renders is still the repository's own. This reads both
versions and prints, for each, what stays (the repository's), what comes in
(the template's) and any conflict, and the merged text of the files it merges.
It writes nothing.

Decided 2026-12-11 on #1115: copier only renders the template's version; every
rule by kind of file is this script's, on the standard library. This piece
merges `.gitignore` (a union: the template's lines the repository lacks are
appended) and `README.md` (all of the repository's text stays; the template's
`## ` sections it lacks are appended), and reports a different `LICENSE`, never
written. The project's code and tests are never touched. Every other file is
named as not merged here. The repository's text is kept byte for byte as the
start of a merged file, or the file is not merged.

--plan prints the plan; --paths one `merge<TAB>path` line per merged file;
--file the merged text of one; --record .plinth-adoption.yml with each merged
file's entry taken out of `kept`; --body the merge pull request's body (the
plan's lines). scripts/adopt-merge-apply.sh writes them after the person's yes. Unsure, it stops: input it cannot read exits
1 with nothing printed.
"""
from __future__ import annotations

import argparse
import importlib.util
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
RECORD = ".plinth-adoption.yml"
CODE_TOPS = ("src", "tests")
HEADING = re.compile(r"^ {0,3}(#{1,6})[ \t]+(.*?)[ \t]*#*[ \t]*$")
# A line outside fences that starts an HTML block or comment (CommonMark's kinds: a comment,
# a processing instruction, a declaration, CDATA, or a tag). What is inside one is not read
# as headings here, so a README with one is a check needed (#1541 review round 3). An
# autolink (`<https://...>`) is not a tag: its name stops at the colon.
HTML_START = re.compile(r"^ {0,3}<(?:!--|\?|![A-Za-z]|!\[CDATA\[|/?[A-Za-z][A-Za-z0-9-]*(?:[ \t/>]|$))")
# A fence's whole run of backticks or tildes, and what follows it: a fence closes only on
# the same character, at least as long, with nothing after it (CommonMark; #1541 review).
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})(.*)$")
SETEXT = re.compile(r"^ {0,3}(=+|-+)[ \t]*$")
REPO_PATH = re.compile(r"^(?![/~])(?!.*(?:^|/)\.\.(?:/|$))[\x21-\x7e][\x20-\x7e]*$")
FROM_TEMPLATE = "# From plinth's template"


class Unsure(Exception):
    """Input this does not read with certainty: nothing is printed."""


def checker():
    spec = importlib.util.spec_from_file_location("floor_check_entry", HERE / "floor-check.py")
    if spec is None or spec.loader is None:
        raise Unsure("floor-check.py could not be loaded beside this script")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["floor_check_entry"] = mod
    spec.loader.exec_module(mod)
    return mod


def text_of(path: Path) -> str | None:
    """A regular file's text, or None (a symlink, not a file, not UTF-8)."""
    if path.is_symlink() or not path.is_file():
        return None
    try:
        return path.read_bytes().decode("utf-8")
    except (OSError, UnicodeDecodeError):
        return None


def with_newline(text: str) -> str:
    return text if not text or text.endswith("\n") else text + "\n"


def merge_gitignore(mine: str, theirs: str) -> dict:
    """A union: the template's pattern lines the repository lacks, appended under one
    comment. A line that would undo one of the repository's (`!x` against `x`, or `x`
    against `!x`, the same pattern up to a leading or trailing slash) is a conflict,
    reported and not added."""
    have = {line.rstrip() for line in mine.splitlines()}
    base = lambda line: line.lstrip("!").strip("/")
    ignored = {base(h) for h in have if h.strip() and not h.startswith(("#", "!"))}
    unignored = {base(h) for h in have if h.startswith("!")}
    comes: list[str] = []
    conflict: list[str] = []
    for line in (raw.rstrip() for raw in theirs.splitlines()):
        if not line.strip() or line.lstrip().startswith("#") or line in have or line in comes:
            continue
        undo = base(line) in (ignored if line.startswith("!") else unignored)
        (conflict if undo else comes).append(line)
    merged = with_newline(mine) + "\n".join(["", FROM_TEMPLATE, *comes]) + "\n" if comes else mine
    return {"stays": f"all of yours ({len(mine.splitlines())} lines)",
            "comes": [f"`{c}`" for c in comes], "conflict": [f"`{c}`: it would undo a line of yours; not added"
                                                            for c in conflict], "merged": merged}


def unsure_headings(text: str) -> str | None:
    """Why the headings of this Markdown are not read with certainty, or None. Fail-safe:
    a README is merged only when nothing in it could hide or fake a heading."""
    _, fence, html = scan(text)
    if fence is not None:
        return "it ends inside a code fence that is not closed, so a section appended would read as code"
    if html is not None:
        return f"line {html + 1} starts an HTML block or comment, whose headings are not read here"
    return None


def sections(text: str) -> list[tuple[int, str, int, int]]:
    """Headings outside code fences, ATX (`## Title`) and setext (a title over `===` or
    `---`): (level, title, first line, line after the section)."""
    heads, _, _ = scan(text)
    lines = text.splitlines()
    out = []
    for i, (level, title, start) in enumerate(heads):
        end = next((s for lv, _, s in heads[i + 1:] if lv <= level), len(lines))
        out.append((level, title, start, end))
    return out


def scan(text: str) -> tuple[list[tuple[int, str, int]], str | None, int | None]:
    """The headings outside fences, the fence still open at the end (None if none), and
    the first line outside fences that starts HTML (None if none)."""
    lines, fence, html = text.splitlines(), None, None
    heads: list[tuple[int, str, int]] = []
    for n, line in enumerate(lines):
        f = FENCE.match(line)
        if f and fence is None and not (f.group(1)[0] == "`" and "`" in f.group(2)):
            fence = f.group(1)
            continue
        if f and fence is not None:
            if f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence) and not f.group(2).strip():
                fence = None
            continue
        if fence is not None:
            continue
        if html is None and HTML_START.match(line):
            html = n
        h = HEADING.match(line)
        under = SETEXT.match(lines[n + 1]) if n + 1 < len(lines) else None
        if h and h.group(2):
            heads.append((len(h.group(1)), h.group(2), n))
        elif under and line.strip() and not FENCE.match(line) and not SETEXT.match(line):
            heads.append((1 if under.group(1)[0] == "=" else 2, line.strip(), n))
    return heads, fence, html


def key(title: str) -> str:
    return " ".join(title.casefold().split())


def merge_readme(mine: str, theirs: str) -> dict:
    """All of the repository's text stays; each of the template's `## ` sections whose
    title no heading of the repository's has is appended, as the template words it."""
    have = {key(t) for _, t, _, _ in sections(mine)}
    lines = theirs.splitlines()
    comes, blocks = [], []
    for level, title, start, end in sections(theirs):
        if level == 2 and key(title) not in have:
            comes.append(f"the section `## {title}`")
            blocks.append("\n".join(lines[start:end]).rstrip("\n"))
    merged = with_newline(mine) + "".join(f"\n{b}\n" for b in blocks) if blocks else mine
    return {"stays": f"all of yours ({len(mine.splitlines())} lines)", "comes": comes, "conflict": [], "merged": merged}


def plan_file(path: str, mine: str | None, theirs: str | None) -> dict:
    """One file both have: what stays, what comes in, any conflict, and the merged text
    (None when nothing is written)."""
    if path.split("/", 1)[0] in CODE_TOPS:
        return {"verdict": "not merged: the project's code and tests are never touched", "stays": "yours, as it is"}
    if mine is None or theirs is None:
        return {"verdict": "not merged: not a UTF-8 text file on both sides (a symlink, perhaps)", "stays": "yours, as it is"}
    if mine == theirs:
        return {"verdict": "nothing to merge: the same as the template's", "stays": "yours, as it is"}
    if path == "LICENSE":
        return {"verdict": "not merged: a licence is never overwritten", "stays": "yours, as it is",
                "conflict": ["the template's licence text differs from yours; yours is kept and the template's is not written"]}
    if path == "README.md":
        # Fail-safe (#1541 review): merged only when the headings of both are read with certainty.
        for side, text in (("yours", mine), ("the template's", theirs)):
            why = unsure_headings(text)
            if why:
                return {"verdict": f"check needed: {side}: {why}; not merged", "stays": "yours, as it is"}
    rule = {".gitignore": merge_gitignore, "README.md": merge_readme}.get(path)
    if rule is None:
        return {"verdict": "not merged in this step", "stays": "yours, as it is"}
    r = rule(mine, theirs)
    if not r["merged"].startswith(mine):
        raise Unsure(f"{path}: the merged text does not keep yours as its start")
    done = r["merged"] != mine
    return {"verdict": "merged" if done else "nothing to merge: the template's has nothing yours lacks",
            "stays": r["stays"], "comes": r["comes"], "conflict": r["conflict"], "merged": r["merged"] if done else None}


def record_without(text: str, paths: set[str], fc) -> tuple[str, list[str]]:
    """.plinth-adoption.yml with the kept entries of `paths` taken out, as text: every
    other line as it was. Read again after; it must still read, with those entries gone."""
    lines = text.splitlines(keepends=True)
    out: list[str] = []
    gone: list[str] = []
    entries = [e for e in fc.adoption_record.read_adoption(text).get("kept") or [] if e.get("path") in paths]
    ids = {(e.get("id"), e.get("path")) for e in entries}
    i = 0
    while i < len(lines):
        line = lines[i]
        if line.startswith("  - "):
            j = i + 1
            while j < len(lines) and lines[j].startswith("    "):
                j += 1
            block = "".join(lines[i:j])
            entry = fc.adoption_record.read_adoption("kept:\n" + block).get("kept") or [{}]
            if (entry[0].get("id"), entry[0].get("path")) in ids:
                gone.append(f"`{entry[0]['path']}` (`{entry[0]['id']}`)")
                i = j
                continue
            out.extend(lines[i:j])
            i = j
            continue
        out.append(line)
        i += 1
    new = "".join(out)
    if gone and not (fc.adoption_record.read_adoption(new).get("kept") or []):
        new = re.sub(r"(?m)^kept:[ \t]*\n", "kept: []\n", new, count=1)
    after = fc.adoption_record.read_adoption(new)
    if any(e.get("path") in paths for e in after.get("kept") or []) or fc.adoption_record.adoption_errors(after):
        raise Unsure(f"{RECORD} does not read as expected once the merged entries are taken out")
    return new, gone


def build(root: Path, render: Path, fc) -> tuple[dict, str, list[str]]:
    rec = root / RECORD
    record_text = text_of(rec)
    if record_text is None:
        raise Unsure(f"no {RECORD} here: the adopt pull request is not merged in this checkout")
    r = fc.git(root, "ls-files", "-z", capture_output=True, timeout=30, encoding="utf-8", errors="replace")
    if r is None or r.returncode != 0:
        raise Unsure("git could not list the tracked files")
    tracked = {f for f in r.stdout.split("\0") if f}
    if not render.is_dir():
        raise Unsure(f"no render at {render}")
    both = sorted(p.relative_to(render).as_posix() for p in render.rglob("*")
                  if (p.is_file() or p.is_symlink()) and p.name != ".copier-answers.yml"
                  and p.relative_to(render).as_posix() in tracked and p.relative_to(render).as_posix() != RECORD)
    files = {}
    for p in both:
        if not REPO_PATH.match(p):
            raise Unsure(f"a path that is not a plain repository path: {p!r}")
        files[p] = plan_file(p, text_of(root / p), text_of(render / p))
    merged = {p for p, f in files.items() if f.get("merged") is not None}
    new_record, gone = record_without(record_text, merged, fc)
    return files, new_record, gone


def plan(files: dict, gone: list[str]) -> str:
    out = [("Merge plan: each file this repository has that plinth's template also renders, read against the "
            "template's version. Nothing is written before your yes; then one pull request for the merged files."), ""]
    for p, f in files.items():
        out.append(f"{p}: {f['verdict']}")
        out.append(f"  stays: {f['stays']}")
        if f.get("comes"):
            out += ["  comes in:"] + [f"    {c}" for c in f["comes"]]
        if f.get("conflict"):
            out += ["  conflict:"] + [f"    {c}" for c in f["conflict"]]
    if not files:
        out.append("No file this repository has is one the template also renders.")
    out += ["", f"{RECORD}: " + (", ".join(gone) + " leave kept" if gone else "unchanged (no kept file is merged)")]
    return "\n".join(out) + "\n"


def body(files: dict, gone: list[str]) -> str:
    """The merge pull request's body: what it does, then the plan's lines as printed, in a
    fence longer than any run of backticks they hold."""
    lines = plan(files, gone).split("\n", 2)[2].rstrip("\n")
    fence = "`" * max(3, 1 + max((len(m) for m in re.findall(r"`+", lines)), default=0))
    return ("Merges plinth's template into files this repository already had when it adopted the template. "
            "Each merged file keeps all of its text, byte for byte, as its start: only what the template's "
            "version has and it lacks is appended. A licence is never written, and the project's code and "
            "tests are not touched.\n\n"
            f"{fence}text\n{lines}\n{fence}\n")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--render", required=True)
    ap.add_argument("--root", default=".")
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--plan", action="store_true")
    mode.add_argument("--paths", action="store_true")
    mode.add_argument("--record", action="store_true")
    mode.add_argument("--body", action="store_true")
    mode.add_argument("--file")
    a = ap.parse_args(argv)
    try:
        fc = checker()
        files, new_record, gone = build(Path(a.root), Path(a.render), fc)
        if a.file is not None:
            if files.get(a.file, {}).get("merged") is None:
                raise Unsure(f"{a.file} is not a file this plan merges")
            text = files[a.file]["merged"]
        elif a.paths:
            text = "".join(f"merge\t{p}\n" for p, f in files.items() if f.get("merged") is not None)
        elif a.record:
            text = new_record
        elif a.body:
            text = body(files, gone)
        else:
            text = plan(files, gone)
    except (Unsure, OSError, ValueError, KeyError) as exc:
        print(f"adopt-merge: {exc}; nothing printed", file=sys.stderr)
        return 1
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
