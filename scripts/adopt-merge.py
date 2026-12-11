#!/usr/bin/env python3
"""The merge plan for files a repository plinth did not make already had (#1115).

    adopt-merge.py --render <the template's render, as adopt-preview.sh --keep leaves it>
                   [--root .] [--remove <path>]... [--checks <check runs>]
                   (--plan | --paths | --file <path> | --record | --body)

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

Decided 2026-12-11 on #1115, the next piece: `pyproject.toml` gets each table the
template's has and it lacks, appended as text, read again after (merge_pyproject);
`requirements.txt` is compared with its `[project]` `dependencies` and offered for
removal only when the two say the same and no other tracked file names it, removed
only on --remove (plan_requirements). Both need tomllib (Python 3.11 or later); without
it they are a check needed.

Decided 2026-12-11 on #1115, then: a workflow of the repository's the template does
not render is offered for removal only when every part of it is on the list of what
the template's ci.yml does, no other tracked file names it, and `ci` is green on the
default branch in the check runs given with --checks (gh api --paginate's output; this
uses no network); removed only on --remove (plan_workflow).

--plan prints the plan; --paths one `merge<TAB>path` line per merged file;
--file the merged text of one; --record .plinth-adoption.yml with each merged
file's entry taken out of `kept`; --body the merge pull request's body (the
plan's lines). scripts/adopt-merge-apply.sh writes them after the person's yes. Unsure, it stops: input it cannot read exits
1 with nothing printed.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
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
# A TOML table header this reads: `[a.b-c]`, bare keys only. Any other header (`[[x]]`, a
# quoted key) is reported, never appended.
TABLE = re.compile(r"^[ \t]*\[(?!\[)[ \t]*([A-Za-z0-9_-]+(?:[ \t]*\.[ \t]*[A-Za-z0-9_-]+)*)[ \t]*\][ \t]*(?:#.*)?$")
HEADER = re.compile(r"^[ \t]*\[")
NO_TOML = ("check needed: this Python cannot read TOML (no tomllib before 3.11): run the plan again with "
           "Python 3.11 or later")
# A requirement line read whole: a name, extras, version specifiers, an environment marker.
REQUIREMENT = re.compile(r"^([A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?)[ \t]*(?:\[([^\]]*)\])?[ \t]*([^;]*?)[ \t]*(?:;[ \t]*(.*))?$")
SPECIFIER = re.compile(r"^(?:(?:===|==|!=|~=|<=|>=|<|>)[ \t]*[A-Za-z0-9.*+!_-]+)$")
REQUIREMENTS = "requirements.txt"
PACKAGING = ("project", "build-system")
# What could use requirements.txt besides its name written out (#1544 review): any spelling of
# a requirements*.txt name in any case, or a glob of .txt files.
NAMES_IT = re.compile(rb"(?i)requirements[^\s'\"`]*\.txt|\*\.txt")
# Files whose tool reads requirements.txt by its presence, without naming it.
BY_PRESENCE = ("Procfile", "app.json", "runtime.txt", "render.yaml", "vercel.json")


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


def toml():
    """tomllib (Python 3.11's), or None on an older Python."""
    try:
        return importlib.import_module("tomllib")
    except ImportError:
        return None


def at(d: dict, path: tuple[str, ...]):
    """The value at a table path, or None when any part of it is absent."""
    for k in path:
        if not isinstance(d, dict) or k not in d:
            return None
        d = d[k]
    return d


def keeps(mine: dict, merged: dict) -> bool:
    """Does every key the repository's file had read the same in the merged file?"""
    for k, v in mine.items():
        if k not in merged:
            return False
        if isinstance(v, dict) and isinstance(merged[k], dict):
            if not keeps(v, merged[k]):
                return False
        elif merged[k] != v:
            return False
    return True


def toml_blocks(text: str) -> list[tuple[str, tuple[str, ...] | None, int, int]]:
    """Each table of a TOML text: its header, its path (None when not a plain table), and
    its lines (from the comment lines just above its header to the next block)."""
    lines = text.splitlines()
    heads = [n for n, line in enumerate(lines) if HEADER.match(line)]
    starts = []
    for n in heads:
        s = n
        while s > 0 and lines[s - 1].strip().startswith("#") and s - 1 not in heads:
            s -= 1
        starts.append(s)
    out = []
    for i, n in enumerate(heads):
        end = starts[i + 1] if i + 1 < len(heads) else len(lines)
        m = TABLE.match(lines[n])
        path = tuple(k.strip() for k in m.group(1).split(".")) if m else None
        out.append((lines[n].strip(), path, starts[i], end))
    return out


def key_line(lines: list[str], key: str) -> str:
    """The template's line for a key, as written (`…` when its value goes on)."""
    for line in lines:
        if re.match(rf"^[ \t]*\"?{re.escape(key)}\"?[ \t]*=", line):
            s = line.strip()
            return s + " …" if s.count("[") > s.count("]") or s.count("{") > s.count("}") or s.endswith('"""') else s
    return f"{key} = …"


def merge_pyproject(mine: str, theirs: str) -> dict:
    """Decided 2026-12-11 on #1115: each table the template's version has and the
    repository's does not is appended as text, with the comment lines above its header;
    nothing the repository's file holds is rewritten or reordered. Where both have a table,
    the repository's values stay, and a key only the template's has, or a value that
    differs, is reported with the template's line. The merged file is read again: every key
    the repository had must read the same and each appended table as the template's, or
    nothing is merged."""
    lib = toml()
    if lib is None:
        return {"check": NO_TOML}
    try:
        md, td = lib.loads(mine), lib.loads(theirs)
    except ValueError:
        return {"check": "check needed: yours or the template's does not read as TOML"}
    tlines = theirs.splitlines()
    blocks = toml_blocks(theirs)
    headed = {b[1] for b in blocks if b[1] is not None}
    comes: list[str] = []
    conflict: list[str] = []
    added: list[str] = []
    appended: list[tuple[str, ...]] = []
    for header, path, start, end in blocks:
        if path is None:
            conflict.append(f"`{header}`: a table this does not read; not added")
            continue
        name = ".".join(path)
        if at(md, path) is None and path[0] in PACKAGING:
            # Decided 2026-12-11 on #1115 (narrowing the append): packaging metadata is never
            # appended, so a Poetry or setup.py package, or a field yours lists in `dynamic`,
            # does not change how it builds.
            conflict.append(f"`[{name}]`: packaging metadata, never appended; not added")
            continue
        if at(md, path) is None:
            comes.append(f"the table `[{name}]`")
            added.append("\n".join(tlines[start:end]).rstrip("\n"))
            appended.append(path)
            continue
        mt, tt = at(md, path), at(td, path)
        if not isinstance(mt, dict) or not isinstance(tt, dict):
            conflict.append(f"`[{name}]`: not a table on both sides; yours stays")
            continue
        for k, v in tt.items():
            if isinstance(v, dict) and path + (k,) in headed:
                continue
            line = key_line(tlines[start:end], k)
            if k not in mt:
                conflict.append(f"`[{name}]` `{k}`: only the template's has it (`{line}`); not added")
            elif mt[k] != v:
                conflict.append(f"`[{name}]` `{k}`: yours stays; the template's line is `{line}`")
    merged = with_newline(mine) + "".join(f"\n{b}\n" for b in added) if added else mine
    if added:
        try:
            after = lib.loads(merged)
        except ValueError:
            after = None
        if after is None or not keeps(md, after) or any(at(after, p) != at(td, p) for p in appended):
            return {"check": "check needed: with the template's tables appended it does not read as yours plus "
                             "those tables", "conflict": conflict}
    return {"stays": f"all of yours ({len(mine.splitlines())} lines)", "comes": comes, "conflict": conflict,
            "merged": merged, "keep_kept": bool(conflict)}


def marker(text: str) -> tuple | None:
    """An environment marker compared as written inside its quotes, and with spacing and the
    quote mark itself left out outside them (#1544 review); None when a quote is not closed."""
    out: list[tuple[str, str]] = []
    i, plain = 0, ""
    while i < len(text):
        c = text[i]
        if c in "'\"":
            j = text.find(c, i + 1)
            if j < 0:
                return None
            out += [("o", "".join(plain.split())), ("s", text[i + 1:j])]
            plain, i = "", j + 1
            continue
        plain += c
        i += 1
    out.append(("o", "".join(plain.split())))
    return tuple(x for x in out if x != ("o", ""))


def requirement(line: str) -> tuple | None:
    """A requirement line read whole (the name normalized as PEP 503 says, the extras, the
    version specifiers, the marker), or None when it is not one this reads."""
    m = REQUIREMENT.match(line)
    if not m:
        return None
    name, extras, specs, mk = m.groups()
    spec = [s.strip() for s in specs.split(",")] if specs.strip() else []
    if any(not SPECIFIER.match(s) for s in spec):
        return None
    mark = marker(mk or "")
    if mark is None:
        return None
    return (re.sub(r"[-_.]+", "-", name).lower(),
            tuple(sorted(re.sub(r"[-_.]+", "-", e.strip()).lower() for e in (extras or "").split(",") if e.strip())),
            tuple(sorted(re.sub(r"[ \t]+", "", s) for s in spec)), mark)


def requirement_lines(text: str) -> tuple[dict, str | None]:
    """requirements.txt's lines, read whole, or why one is not read (a check needed)."""
    out = {}
    for n, raw in enumerate(text.splitlines(), 1):
        line = re.sub(r"(^|[ \t])#.*$", "", raw).strip()
        if not line:
            continue
        if line.startswith("-"):
            return {}, f"line {n} is an option line (`{line}`)"
        if "://" in line or "@" in line or line.endswith("\\") or line.startswith((".", "/")):
            return {}, f"line {n} is a URL, a path or a VCS line, or goes on (`{line}`)"
        r = requirement(line)
        if r is None:
            return {}, f"line {n} does not read as a requirement (`{line}`)"
        out[r] = line
    return out, None


def names_it(path: Path) -> bool:
    """Do a file's bytes (any size, read in parts) hold a requirements*.txt name or a .txt
    glob? NUL bytes are left out first, so the name is found in UTF-16 and UTF-32 too, with
    or without a BOM (#1544 review round 2). A binary file is read the same way and is not a
    check needed: only a match keeps requirements.txt, so an image does not stop the offer."""
    tail = b""
    with path.open("rb") as f:
        while chunk := f.read(1 << 20):
            data = tail + chunk.replace(b"\0", b"")
            if NAMES_IT.search(data):
                return True
            tail = data[-256:]
    return False


def users(root: Path, tracked: set[str]) -> tuple[list[str], str | None]:
    """What else in the repository could use requirements.txt, each as a line for the plan,
    or why that is not known (fail-safe, #1544 review)."""
    req = (root / REQUIREMENTS).resolve()
    out = []
    for p in sorted(tracked - {REQUIREMENTS}):
        f = root / p
        if f.is_symlink():
            try:
                if f.resolve() == req:
                    out.append(f"`{p}` is a symlink to `{REQUIREMENTS}`")
            except (OSError, RuntimeError):
                return [], f"the symlink `{p}` does not resolve"
            continue
        if f.is_dir():
            return [], f"a submodule (`{p}`) is not read, so what uses `{REQUIREMENTS}` is not known"
        if not f.is_file():
            continue
        if p.rsplit("/", 1)[-1] in BY_PRESENCE or (p.endswith("dependabot.yml") and b"pip" in f.read_bytes()):
            out.append(f"`{p}` is read by a tool that uses it by its presence")
        elif names_it(f):
            out.append(f"`{p}` names `{REQUIREMENTS}`")
    return out, None


def plan_requirements(root: Path, tracked: set[str], pyproject: str | None, remove: bool) -> dict:
    """Decided 2026-12-11 on #1115: requirements.txt is compared with pyproject.toml's
    [project] dependencies, never written into it, and offered for removal only when the
    two say the same and no other tracked file names it; removed only on --remove."""
    none = {"stays": "yours, as it is"}
    text = text_of(root / REQUIREMENTS)
    if text is None:
        return {**none, "verdict": "check needed: not a UTF-8 text file (a symlink, perhaps); not offered for removal"}
    if pyproject is None:
        return {**none, "verdict": "check needed: no `pyproject.toml` here to compare it with; not offered for removal"}
    lib = toml()
    if lib is None:
        return {**none, "verdict": NO_TOML + "; not offered for removal"}
    reqs, why = requirement_lines(text)
    if why:
        return {**none, "verdict": f"check needed: {why}; not offered for removal"}
    try:
        deps = (lib.loads(pyproject).get("project") or {}).get("dependencies") or []
    except ValueError:
        return {**none, "verdict": "check needed: `pyproject.toml` does not read as TOML; not offered for removal"}
    have = {}
    for d in deps:
        r = requirement(d) if isinstance(d, str) and "@" not in d else None
        if r is None:
            return {**none, "verdict": f"check needed: `pyproject.toml`'s dependency `{d}` is not one this reads; "
                                       "not offered for removal"}
        have[r] = d
    if set(reqs) != set(have):
        return {**none, "verdict": "not offered for removal: it differs from `pyproject.toml`'s `[project]` `dependencies`",
                "conflict": [f"only in `{REQUIREMENTS}`: `{reqs[r]}`" for r in reqs if r not in have]
                + [f"only in `pyproject.toml`: `{have[r]}`" for r in have if r not in reqs]}
    named, why = users(root, tracked)
    if why:
        return {**none, "verdict": f"check needed: {why}; not offered for removal"}
    if named:
        return {**none, "verdict": "not offered for removal: the same requirements as `pyproject.toml`'s, "
                                   "but other tracked files name it",
                "conflict": named}
    same = "the same requirements as `pyproject.toml`'s `[project]` `dependencies`"
    if remove:
        return {"verdict": f"removed: {same}", "stays": "nothing: the file is removed", "remove": True}
    return {**none, "verdict": f"offered for removal: {same}; removed only with `--remove {REQUIREMENTS}`",
            "offered": True}


# An overlapping workflow (Decided 2026-12-11 on #1115): a workflow of the repository's the
# template does not render, offered for removal only when every part of it is on the list of
# what the template's ci.yml does, nothing else names it, and `ci` is green on the default branch.
WORKFLOW = re.compile(r"^\.github/workflows/[^/]+\.ya?ml$")
CI = ".github/workflows/ci.yml"
TRIGGERS = ("push", "pull_request")
TRIGGER_KEYS = ("branches", "branches-ignore", "paths", "paths-ignore", "types")
STEP_USES = re.compile(r"^(?:actions/checkout|actions/setup-python|astral-sh/setup-uv|actions/cache)@[\w.-]+$")
# A run command on the list, read token by token in time linear in its length (#1545 CodeQL:
# the one regular expression it replaces backtracked exponentially on `uv run --- --- …`).
# The arguments are read by value too (#1545 review round 2): after each tool, only options that
# change no check (output, stopping early) and, for ruff and mypy, `.`; anything else (an option
# that adds checks, a path, a marker) is what ci.yml does not do. An install takes package names
# and `.`, `-e .`, `-r <file>`, never an index or a URL.
TOOLS = {("pytest",): ("-q", "-v", "-vv", "-x", "--quiet", "--verbose", "--exitfirst", "--tb=short", "--color=yes"),
         ("ruff", "check"): ("-q", "--quiet", "--output-format=github", "."),
         ("ruff", "format", "--check"): ("-q", "--quiet", "."),
         ("mypy",): (".",)}
UV_RUN = ("--frozen", "--locked")
INSTALLS = {("pip", "install"): ("-e", "-r", "-U", "--upgrade", "-q", "--quiet"),
            ("uv", "pip", "install"): ("-e", "-r", "-U", "--upgrade", "-q", "--quiet"),
            ("uv", "sync"): ("--frozen", "--locked", "--all-extras", "--dev", "-q", "--quiet"),
            ("uv", "venv"): ()}
PACKAGE = re.compile(r"^(?:\.|\.\[[\w,-]+\]|[A-Za-z0-9][A-Za-z0-9._-]*(?:\[[\w,-]+\])?(?:[=<>!~]=?[\w.*+!-]+)?|[\w./-]+\.txt)$")
# No `env` anywhere: a variable can carry options (PYTEST_ADDOPTS) (#1545 review round 2).
TOP_KEYS = ("name", "on", "jobs", "permissions", "concurrency")
JOB_KEYS = ("name", "runs-on", "steps", "timeout-minutes", "needs", "permissions", "if", "concurrency")
STEP_KEYS = ("name", "id", "uses", "with", "run", "shell", "timeout-minutes", "if")
# The values the template's ci.yml runs with (#1115 review): its runner, and the inputs of the
# actions on the list it would set the same way. A python-version is the repository's
# .python-version; any other value or input is what ci.yml does not do.
RUNNER = "ubuntu-latest"
WITH_KEYS = {"actions/checkout": ("fetch-depth", "persist-credentials"),
             "actions/setup-python": ("python-version", "python-version-file", "cache"),
             "astral-sh/setup-uv": ("enable-cache", "cache-dependency-glob"),
             "actions/cache": ("path", "key", "restore-keys")}


class NotRead(Exception):
    """A workflow line this reader does not read: the file is a check needed."""


def yaml_text(raw: str) -> str:
    """A line with its comment left out (a # after a space, outside quotes)."""
    q = None
    for i, c in enumerate(raw):
        if q:
            q = None if c == q else q
        elif c in "'\"":
            q = c
        elif c == "#" and (i == 0 or raw[i - 1] in " \t"):
            return raw[:i].rstrip()
    return raw.rstrip()


def yaml_scalar(s: str, n: int):
    s = s.strip()
    if not s:
        return None
    if s[0] in "{&*!?@`|>%" or s.startswith("<<"):
        raise NotRead(n)
    if s[0] == "[":
        if not s.endswith("]"):
            raise NotRead(n)
        inner = s[1:-1].strip()
        return [yaml_scalar(x, n) for x in inner.split(",")] if inner else []
    if s[0] in "'\"":
        if len(s) < 2 or s[-1] != s[0] or s[0] in s[1:-1]:
            raise NotRead(n)
        return s[1:-1]
    return s


def yaml_split(s: str, n: int) -> tuple[str, str] | None:
    """`key: rest` outside quotes, or None when the line is not a mapping entry."""
    m = re.match(r"^([A-Za-z0-9_.-]+|\"[^\"]*\"|'[^']*'):(?:[ \t]+(.*)|)$", s)
    if not m:
        return None
    k = m.group(1).strip("\"'")
    if k == "<<":
        raise NotRead(n)
    return k, (m.group(2) or "")


def yaml_block(lines: list[tuple[int, int, str]], i: int, indent: int):
    """A restricted block-YAML reader: mappings, sequences, plain and quoted scalars, flow
    lists of scalars, and | or > text. Anything else is NotRead (a check needed)."""
    if i >= len(lines) or lines[i][1] < indent:
        return None, i
    n, ind, s = lines[i]
    if s == "-" or s.startswith("- "):
        out = []
        while i < len(lines) and lines[i][1] == ind and (lines[i][2] == "-" or lines[i][2].startswith("- ")):
            n, _, s = lines[i]
            rest = s[1:].lstrip()
            sub = ind + (len(s) - len(rest))
            if yaml_split(rest, n):
                lines[i] = (n, sub, rest)
                v, i = yaml_block(lines, i, sub)
            elif rest:
                v, i = yaml_scalar(rest, n), i + 1
            else:
                v, i = yaml_block(lines, i + 1, ind + 1)
            out.append(v)
        if i < len(lines) and lines[i][1] > ind:
            raise NotRead(lines[i][0])
        return out, i
    out_d: dict = {}
    while i < len(lines) and lines[i][1] == ind:
        n, _, s = lines[i]
        kv = yaml_split(s, n)
        if kv is None or kv[0] in out_d:
            raise NotRead(n)
        k, rest = kv
        if rest[:1] in ("|", ">"):
            if not re.fullmatch(r"[|>][-+]?", rest):
                raise NotRead(n)
            j, text = i + 1, []
            while j < len(lines) and lines[j][1] > ind:
                text.append(lines[j][2])
                j += 1
            out_d[k], i = "\n".join(text), j
        elif rest:
            out_d[k], i = yaml_scalar(rest, n), i + 1
        else:
            out_d[k], i = yaml_block(lines, i + 1, ind + 1)
    if i < len(lines) and lines[i][1] > ind:
        raise NotRead(lines[i][0])
    return out_d, i


def read_workflow(text: str) -> dict:
    lines = []
    raw_lines = text.splitlines()
    block_at = None
    for n, raw in enumerate(raw_lines, 1):
        body = raw.rstrip()
        ind = len(body) - len(body.lstrip(" "))
        if block_at is not None and (not body.strip() or ind > block_at):
            lines.append((n, ind if body.strip() else block_at + 1, body.strip()))
            continue
        block_at = None
        s = yaml_text(raw)
        if not s.strip():
            continue
        if "\t" in s[: len(s) - len(s.lstrip())] or s.strip() in ("---", "..."):
            raise NotRead(n)
        lines.append((n, ind, s.strip()))
        if re.search(r":[ \t]+[|>][-+]?$", s):
            block_at = ind if not s.lstrip().startswith("- ") else ind + 2
    v, i = yaml_block(lines, 0, 0)
    if i != len(lines) or not isinstance(v, dict):
        raise NotRead(lines[i][0] if i < len(lines) else 0)
    return v


def read_only(perm) -> bool:
    return perm in (None, {}, "read-all") or (isinstance(perm, dict) and all(v in ("read", "none") for v in perm.values()))


def not_ci(wf: dict, text: str, python: str | None = None) -> list[str]:
    """What the workflow does that the template's ci.yml does not, as lines for the plan."""
    out = []
    on = wf.get("on")
    trig = {on: None} if isinstance(on, str) else dict.fromkeys(on) if isinstance(on, list) else on
    if not isinstance(trig, dict) or not trig:
        out.append("triggers this does not read")
    else:
        for k, v in trig.items():
            if k not in TRIGGERS:
                out.append(f"the trigger `{k}`")
            elif v is not None and (not isinstance(v, dict) or any(x not in TRIGGER_KEYS for x in v)):
                out.append(f"the trigger `{k}` with settings beyond branches, paths and types")
    out += [f"`{k}` at the top" for k in wf if k not in TOP_KEYS]
    if not read_only(wf.get("permissions")):
        out.append("write `permissions`")
    if re.search(r"\$\{\{[^}]*\bsecrets\b", text):
        out.append("secrets")
    jobs = wf.get("jobs")
    if not isinstance(jobs, dict) or not jobs:
        return out + ["jobs this does not read"]
    for j, job in jobs.items():
        if not isinstance(job, dict):
            out.append(f"job `{j}`, which this does not read")
            continue
        for k in job:
            if k not in JOB_KEYS:
                out.append(f"`{'strategy.matrix' if k == 'strategy' else k}` in job `{j}`")
        if not read_only(job.get("permissions")):
            out.append(f"write `permissions` in job `{j}`")
        if job.get("runs-on") != RUNNER:
            out.append(f"`runs-on: {job.get('runs-on')}` in job `{j}`")
        for s in job.get("steps") or []:
            if not isinstance(s, dict):
                out.append(f"a step in job `{j}` this does not read")
                continue
            out += [f"`{k}` on a step in job `{j}`" for k in s if k not in STEP_KEYS]
            if "uses" in s and not STEP_USES.match(str(s["uses"])):
                out.append(f"`uses: {s['uses']}` in job `{j}`")
            elif "uses" in s:
                allowed = WITH_KEYS[str(s["uses"]).split("@")[0]]
                w = s.get("with") or {}
                if not isinstance(w, dict):
                    out.append(f"`with` on `{s['uses']}` in job `{j}`, which this does not read")
                    w = {}
                for k, val in w.items():
                    if k not in allowed or (k == "python-version" and (python is None or str(val) != python)) \
                            or (k == "python-version-file" and str(val) != ".python-version"):
                        out.append(f"`{k}: {val}` on `{s['uses']}` in job `{j}`")
            elif "with" in s:
                out.append(f"`with` on a step without `uses` in job `{j}`")
            if s.get("shell", "bash") != "bash":
                out.append(f"`shell: {s['shell']}` in job `{j}`")
            for cmd in re.split(r"\n|&&", str(s.get("run") or "")):
                cmd = " ".join(cmd.split())
                if cmd and not run_allowed(cmd):
                    out.append(f"`run: {cmd}` in job `{j}`")
    return out


def run_allowed(cmd: str) -> bool:
    """Is a run command one of what ci.yml does: pytest, ruff or mypy, alone or after
    `python -m`, `uvx` or `uv run --frozen/--locked`, with only the options that change no
    check; or a pip or uv install of packages? No `;`, `&`, `|`, `<`, `>`, backtick or `$`.
    Read token by token, in time linear in its length (#1545 CodeQL)."""
    if any(c in cmd for c in ";&|<>`$"):
        return False
    tok = cmd.split()

    def tool(rest: list[str], table: dict[tuple[str, ...], tuple[str, ...]], packages: bool = False) -> bool:
        for name, allowed in table.items():
            if tuple(rest[:len(name)]) == name:
                args = rest[len(name):]
                return all(a in allowed or (packages and not a.startswith("-") and PACKAGE.match(a) is not None)
                           for a in args)
        return False

    if tok[:2] in (["python", "-m"], ["python3", "-m"]):
        pip: dict[tuple[str, ...], tuple[str, ...]] = {("pip", "install"): INSTALLS[("pip", "install")]}
        return tool(tok[2:], TOOLS) or tool(tok[2:], pip, packages=True)
    if tok[:1] == ["uvx"]:
        return tool(tok[1:], TOOLS)
    if tok[:2] == ["uv", "run"]:
        i = 2
        while i < len(tok) and tok[i] in UV_RUN:
            i += 1
        return tool(tok[i:], TOOLS)
    return tool(tok, TOOLS) or tool(tok, INSTALLS, packages=tok[:2] != ["uv", "venv"])


def ci_green(checks: Path | None, head: str) -> str | None:
    """Why `ci` is not green on the default branch, or None when it is: every check run read
    is of `head`, at least one is `ci / …`, and every `ci / …` run completed with success."""
    if checks is None:
        return "`ci` on the default branch is not read (the plan was built without --checks)"
    try:
        text, dec, i, runs = checks.read_text(encoding="utf-8"), json.JSONDecoder(), 0, []
        while i < len(text):
            if text[i].isspace():
                i += 1
                continue
            page, i = dec.raw_decode(text, i)
            runs += page["check_runs"]
    except (OSError, ValueError, KeyError, TypeError):
        return "the check runs given with --checks do not read"
    if not isinstance(runs, list) or any(not isinstance(r, dict) for r in runs):
        return "the check runs given with --checks do not read"
    if any(r.get("head_sha") != head for r in runs):
        return f"the check runs given are not all of this checkout's commit `{head[:12]}`"
    ci = [r for r in runs if str(r.get("name", "")).startswith("ci / ")]
    if not ci:
        return "no `ci / …` check ran on the default branch's commit"
    bad = [r["name"] for r in ci if r.get("status") != "completed" or r.get("conclusion") != "success"]
    return f"`ci` is not green on the default branch: {', '.join(f'`{b}`' for b in bad)}" if bad else None


def names_text(path: Path, needle: bytes) -> bool:
    """Do a file's bytes, NUL bytes left out, hold `needle` (any case) as a whole word?"""
    data = path.read_bytes().replace(b"\0", b"")
    return re.search(rb"(?i)(?<![\w-])" + re.escape(needle) + rb"(?![\w-])", data) is not None


def plan_workflow(root: Path, render: Path, tracked: set[str], path: str, checks: Path | None, head: str,
                  remove: bool) -> dict:
    none = {"stays": "yours, as it is"}
    text = text_of(root / path)
    if text is None:
        return {**none, "verdict": "check needed: not a UTF-8 text file (a symlink, perhaps); not offered for removal"}
    try:
        wf = read_workflow(text)
    except NotRead as e:
        return {**none, "verdict": f"check needed: line {e.args[0]} is not read here; not offered for removal"}
    why = []
    mine_ci, their_ci = text_of(root / CI), text_of(render / CI)
    if mine_ci is None or their_ci is None or mine_ci != their_ci:
        why.append("`ci.yml` here is not the template's as it renders, so it does not take this file's role")
    pv = text_of(root / ".python-version") if ".python-version" in tracked else None
    why += [f"it does what `ci.yml` does not: {x}" for x in not_ci(wf, text, pv.strip() if pv else None)]
    base = path.rsplit("/", 1)[-1].encode()
    name = wf.get("name")
    for p in sorted(tracked - {path}):
        f = root / p
        if f.is_symlink() or not f.is_file():
            continue
        if names_text(f, base):
            why.append(f"`{p}` names `{path.rsplit('/', 1)[-1]}`")
        elif isinstance(name, str) and WORKFLOW.match(p) and names_text(f, name.encode()):
            why.append(f"`{p}` names the workflow `{name}`")
    green = ci_green(checks, head)
    if green:
        why.append(green)
    if why:
        return {**none, "verdict": "not offered for removal", "conflict": why}
    jobs = wf["jobs"]
    # The check names a ruleset requires are the jobs' `name:`, or the job id without one.
    notes = ["its checks: " + ", ".join(f"`{job.get('name') or j}`" for j, job in jobs.items()),
             "if a ruleset requires these check names, take that requirement out first"]
    same = "`ci.yml` does all it does, and `ci` is green on the default branch"
    if remove:
        return {"verdict": f"removed: {same}", "stays": "nothing: the file is removed", "remove": True, "note": notes}
    return {**none, "verdict": f"offered for removal: {same}; removed only with `--remove {path}`", "note": notes}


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
    rule = {".gitignore": merge_gitignore, "README.md": merge_readme, "pyproject.toml": merge_pyproject}.get(path)
    if rule is None:
        return {"verdict": "not merged in this step", "stays": "yours, as it is"}
    r = rule(mine, theirs)
    if "check" in r:
        return {"verdict": r["check"] + "; not merged", "stays": "yours, as it is", "conflict": r.get("conflict", [])}
    if not r["merged"].startswith(mine):
        raise Unsure(f"{path}: the merged text does not keep yours as its start")
    done = r["merged"] != mine
    nothing = ("nothing to merge: no table of the template's is missing from yours" if path == "pyproject.toml"
               else "nothing to merge: the template's has nothing yours lacks")
    return {"verdict": "merged" if done else nothing, "stays": r["stays"], "comes": r["comes"],
            "conflict": r["conflict"], "merged": r["merged"] if done else None, "keep_kept": r.get("keep_kept", False)}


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


def build(root: Path, render: Path, fc, remove: list[str] | None = None,
          checks: Path | None = None) -> tuple[dict, str, list[str]]:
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
    if REQUIREMENTS in tracked and REQUIREMENTS not in files:
        py = files.get("pyproject.toml", {}).get("merged") or (text_of(root / "pyproject.toml")
                                                               if "pyproject.toml" in tracked else None)
        files[REQUIREMENTS] = plan_requirements(root, tracked, py, REQUIREMENTS in (remove or []))
    leftovers = sorted(p for p in tracked if WORKFLOW.match(p) and p != CI
                       and not ((render / p).exists() or (render / p).is_symlink()))
    if leftovers:
        h = fc.git(root, "rev-parse", "HEAD", capture_output=True, timeout=30, encoding="utf-8")
        if h is None or h.returncode != 0:
            raise Unsure("git could not read HEAD")
        for p in leftovers:
            files[p] = plan_workflow(root, render, tracked, p, checks, h.stdout.strip(), p in (remove or []))
    files = dict(sorted(files.items()))
    for p in remove or []:
        if not files.get(p, {}).get("remove"):
            raise Unsure(f"--remove {p}: the plan does not offer it for removal")
    # A pyproject.toml merged with a conflict left keeps its kept entry (Decided 2026-12-11).
    merged = {p for p, f in files.items() if f.get("merged") is not None and not f.get("keep_kept")}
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
        if f.get("note"):
            out += ["  note:"] + [f"    {c}" for c in f["note"]]
    if not files:
        out.append("No file this repository has is one the template also renders.")
    kept_on = [p for p, f in files.items() if f.get("merged") is not None and f.get("keep_kept")]
    if kept_on:
        out += ["", f"{RECORD}: " + ", ".join(f"`{p}`" for p in kept_on) + " stays kept: a conflict is left"]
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
            "tests are not touched."
            + "".join(f" `{p}` is removed: it says what `pyproject.toml`'s `[project]` `dependencies` say."
                      if p == REQUIREMENTS else
                      f" `{p}` is removed: `ci.yml` does all it did, and `ci` was green on the default branch."
                      for p, f in files.items() if f.get("remove"))
            + f"\n\n{fence}text\n{lines}\n{fence}\n")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--render", required=True)
    ap.add_argument("--root", default=".")
    ap.add_argument("--remove", action="append", default=[], help="a file the plan offers for removal")
    ap.add_argument("--checks", help="the default branch's check runs, as gh api --paginate prints them")
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--plan", action="store_true")
    mode.add_argument("--paths", action="store_true")
    mode.add_argument("--record", action="store_true")
    mode.add_argument("--body", action="store_true")
    mode.add_argument("--file")
    a = ap.parse_args(argv)
    try:
        fc = checker()
        files, new_record, gone = build(Path(a.root), Path(a.render), fc, a.remove,
                                        Path(a.checks) if a.checks else None)
        if a.file is not None:
            if files.get(a.file, {}).get("merged") is None:
                raise Unsure(f"{a.file} is not a file this plan merges")
            text = files[a.file]["merged"]
        elif a.paths:
            text = "".join(f"merge\t{p}\n" for p, f in files.items() if f.get("merged") is not None)
            text += "".join(f"remove\t{p}\n" for p, f in files.items() if f.get("remove"))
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
