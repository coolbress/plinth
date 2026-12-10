#!/usr/bin/env python3
"""The adopt plan, the adopt pull request's body and its .plinth-adoption.yml (#1106).

    adopt-plan.py --floor <floor-check --format json output> --preview <adopt-preview.sh output>
                  --archetype <archetype> [--root .] [--origin none] [--today YYYY-MM-DD]
                  (--plan | --body | --record | --paths)

Reads what floor-check.py and adopt-preview.sh printed and writes nothing: it
prints one of three texts. The plan is what the person approves once; it shows
the body and the record byte for byte as --body and --record print them, so
what is sent is what was approved. --paths prints what scripts/adopt-apply.sh
writes, one `new<TAB>path` or `untrack<TAB>path` line each.

The body and the record are built from the checker's ids, its registry's own
names for them, the preview's paths and fixed sentences only. No message,
reason or value the checker printed goes in (they may quote the repository's
text or this machine), and no result from the machine area does: its paths,
accounts and settings stay on this machine. Unsure, it stops: a path that is
not a plain repository path, or input it cannot read, exits 1 with nothing
printed.
"""
from __future__ import annotations

import argparse
import datetime as dt
import importlib.util
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ARCHETYPES = ("cli", "library", "backend", "data-ml", "web", "dashboard")
# The areas whose items the adopt pull request answers. The wall is later (it
# needs repository administration and a first green run); the machine and the
# records are not the repository's files.
ANSWERED_AREAS = ("files", "agent", "project", "ci")
OPEN_STATES = ("fail", "warn", "unknown")
PREVIEW_LINE = re.compile(r"^  (new|there|leftover) +(\S.*?)(?:  \(.*\))?$")
REPO_PATH = re.compile(r"^(?![/~])(?!.*(?:^|/)\.\.(?:/|$))[\x21-\x7e][\x20-\x7e]*$")


# git deletes a file another checkout pulls as removed from the index: say so where it is decided.
DOTENV_PULL = ("In every other checkout, pulling this change once merged deletes these files from disk: "
               "copy them aside before pulling.")


class Unsure(Exception):
    """Input this does not read with certainty: nothing is printed."""


def checker():
    """floor-check.py as a module: its registry and its git(), never a run."""
    # Not "floor_check": that is the package of the checker's areas, beside it (#1521).
    spec = importlib.util.spec_from_file_location("floor_check_entry", HERE / "floor-check.py")
    if spec is None or spec.loader is None:
        raise Unsure("floor-check.py could not be loaded beside this script")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["floor_check_entry"] = mod
    spec.loader.exec_module(mod)
    return mod


def plain_path(p: str) -> str:
    if not REPO_PATH.match(p):
        raise Unsure(f"a path that is not a plain repository path: {p!r}")
    return p


def read_preview(text: str, archetype: str) -> dict[str, list[str]]:
    """adopt-preview.sh's lines: new, there (left untouched) and leftover paths,
    of a preview rendered for the archetype the plan names."""
    out: dict[str, list[str]] = {"new": [], "there": [], "leftover": [], "from": [text.split("\n", 1)[0][3:].removesuffix(" (nothing written)")]}
    if not text.startswith("-- preview: ") or not re.search(r"^-- new \d+ · ", text, re.MULTILINE):
        raise Unsure("the preview is not adopt-preview.sh's complete output")
    if not re.match(rf"-- preview: \S+ \S+, archetype {re.escape(archetype)}, ", text):
        raise Unsure(f"the preview was not rendered for the archetype {archetype}")
    for line in text.splitlines():
        if line.startswith("-- "):
            continue
        m = PREVIEW_LINE.match(line)
        if not m:
            raise Unsure(f"a preview line not read: {line!r}")
        out[m.group(1)].append(plain_path(m.group(2)))
    return out


def open_ids(floor: dict, registry: dict, areas: dict) -> list[str]:
    """The ids the adopt pull request answers: open, in an answered area, the
    agent's to do, and registered (an id the registry lacks is not named)."""
    if not isinstance(floor, dict) or floor.get("schema") != "floor-check/1" or not isinstance(floor.get("results"), list):
        raise Unsure("the floor-check output is not floor-check/1 JSON")
    ids: list[str] = []
    for r in floor["results"]:
        cid = r.get("id") if isinstance(r, dict) else None
        if not isinstance(cid, str) or cid not in registry:
            continue
        c = registry[cid]
        if areas.get(c["area"]) in ANSWERED_AREAS and c["handoff"] == "agent" and r.get("state") in OPEN_STATES and cid not in ids:
            ids.append(cid)
    return ids


def presence_ids(registry: dict, areas: dict, keepable: bool = False) -> dict[str, str]:
    """A file's path to the id that reads its presence (`<path> present` or
    `<path> committed`); with
    keepable, only those .plinth-adoption.yml may keep."""
    out = {}
    for cid, c in registry.items():
        m = re.fullmatch(r"(\S+) (?:present|committed)", c["name"])
        if m and areas.get(c["area"]) in ANSWERED_AREAS and (c["keepable"] or not keepable):
            out[m.group(1)] = cid
    return out


def tracked_dotenv(fc, root: Path) -> list[str]:
    """Tracked .env files, read as the checker's FC-A28 reads them."""
    r = fc.git(root, "ls-files", "-z", capture_output=True, timeout=30, encoding="utf-8", errors="replace")
    if r is None or r.returncode != 0:
        raise Unsure("git could not list the tracked files")
    return sorted(plain_path(f) for f in r.stdout.split("\0") if f
                  and (n := f.rsplit("/", 1)[-1]) not in fc.DOTENV_PLACEHOLDERS and (n == ".env" or n.startswith(".env.")))


def record(a, preview, kept_map) -> str:
    today = dt.date.fromisoformat(a.today)
    plinth = json.loads((HERE.parent / ".claude-plugin" / "plugin.json").read_text(encoding="utf-8"))["version"]
    lines = ["schema: 1", f"plinth: v{plinth}", f"origin: {a.origin}", f"archetype: {a.archetype}",
             f"started: {today}", "step: files", f"wall_due: {today + dt.timedelta(days=30)}"]
    kept = [(kept_map[p], p) for p in preview["there"] if p in kept_map]
    if kept:
        lines.append("kept:")
        for cid, p in kept:
            lines += [f"  - id: {cid}", f"    path: {json.dumps(p)}", "    reason: deliberately-different",
                      '    why: "the repository\'s own file, left untouched by the adopt pull request"']
    return "\n".join(lines) + "\n"


def body(a, preview, ids, registry, kept_map, present, dotenv) -> str:
    n = {k: len(preview[k]) for k in ("new", "there", "leftover")}
    # An id is answered here only when this pull request adds the file it reads
    # (or untracks the .env it names); every other open id stays open, named as such.
    answered = [cid for cid in ids if any(present.get(p) == cid for p in preview["new"]) or (cid == "FC-A28" and dotenv)]
    still = [cid for cid in ids if cid not in answered]
    out = [f"Adopts plinth's template (archetype `{a.archetype}`) into this repository: new files only"
           + (", and the tracked `.env` files untracked (kept on disk)." if dotenv else "."),
           "",
           (f"Your code and tests: 0 lines changed · new {n['new']} · left untouched {n['there']} · "
            f"retirement candidates {n['leftover']}"),
           "", "## Change map", ""]
    out += [f"- new: `{p}`" for p in [*preview["new"], ".plinth-adoption.yml"]]
    out += [f"- unchanged: `{p}`" + (f" (kept as `{kept_map[p]}`)" if p in kept_map else "") for p in preview["there"]]
    out += [f"- untracked only: `{p}` (removed from git, kept on disk here)" for p in dotenv]
    out += [f"- retirement candidate: `{p}` (not changed here)" for p in preview["leftover"]]
    out += ["", "## Why each change", ""]
    out += [f"- `{cid}`: {registry[cid]['name']}" for cid in answered] or ["- none of floor-check's open items is answered by a new file"]
    if still:
        out += ["", "## Still open after this pull request", ""]
        out += [f"- `{cid}`: {registry[cid]['name']}" for cid in still]
    if dotenv:
        out += ["", DOTENV_PULL]
    out += ["", "## What stays", "",
            ("Every other file this repository already has is left as it is. The ones marked `kept as` above are listed "
             "under `kept` in `.plinth-adoption.yml`. The wall (the default branch's rules) is later: it is set after "
             "the first green `ci / *` run on the default branch."),
            "", "Merging starts the `ci / *` checks. Closing this pull request unmerged changes nothing.",
            "", "## Expected to fail on this pull request", "",
            ("- `ci / diff-size`: the template's files are more than the 400 lines one pull request is held to; "
             "this one is not split, so that all the files and the record arrive together."),
            ("- `ci / deps`: GitHub's dependency graph is off on a repository that never turned it on, and dependency "
             "review answers Forbidden until a repository admin turns it on in the repository's security settings.")]
    return "\n".join(out) + "\n"


def plan(a, preview, rec, bod, dotenv) -> str:
    out = [f"Adopt plan: archetype `{a.archetype}` (confirm it, or name another: the preview is rendered again).",
           f"From the {preview['from'][0]}", "",
           "New files:"] + [f"  {p}" for p in preview["new"]] + ["  .plinth-adoption.yml"]
    out += ["Left untouched (the repository's own):"] + ([f"  {p}" for p in preview["there"]] or ["  none"])
    out += ["Retirement candidates, not changed:"] + ([f"  {p}" for p in preview["leftover"]] or ["  none"])
    out += ["Tracked .env files, untracked with `git rm --cached` (kept on disk here, never deleted):"] + ([f"  {p}" for p in dotenv] or ["  none"])
    if dotenv:
        out += [DOTENV_PULL]
    out += ["", ".plinth-adoption.yml will say:", "", rec, "The pull request's body, as it will be sent:", "", bod,
            "Nothing is written before your yes: then one branch and one pull request, with floor-check run again on the branch before it opens."]
    return "\n".join(out) + "\n"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--floor", required=True)
    ap.add_argument("--preview", required=True)
    ap.add_argument("--archetype", required=True, choices=ARCHETYPES)
    ap.add_argument("--root", default=".")
    ap.add_argument("--origin", default="none")
    ap.add_argument("--today", default=dt.date.today().isoformat())
    mode = ap.add_mutually_exclusive_group(required=True)
    for m in ("plan", "body", "record", "paths"):
        mode.add_argument(f"--{m}", action="store_true")
    a = ap.parse_args(argv)
    try:
        if not re.fullmatch(r"none|other-template:\S+", a.origin) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", a.today):
            raise Unsure("--origin or --today is not in the record's form")
        fc = checker()
        registry = fc.REGISTRY
        floor = json.loads(Path(a.floor).read_text(encoding="utf-8"))
        preview = read_preview(Path(a.preview).read_text(encoding="utf-8"), a.archetype)
        kept_map = presence_ids(registry, fc.AREAS, keepable=True)
        dotenv = tracked_dotenv(fc, Path(a.root))
        rec = record(a, preview, kept_map)
        bod = body(a, preview, open_ids(floor, registry, fc.AREAS), registry, kept_map,
                   presence_ids(registry, fc.AREAS), dotenv)
        paths = "".join([f"new\t{p}\n" for p in preview["new"]] + [f"untrack\t{p}\n" for p in dotenv])
        text = rec if a.record else bod if a.body else paths if a.paths else plan(a, preview, rec, bod, dotenv)
    except (Unsure, OSError, UnicodeDecodeError, ValueError, KeyError) as exc:
        print(f"adopt-plan: {exc}; nothing printed", file=sys.stderr)
        return 1
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
