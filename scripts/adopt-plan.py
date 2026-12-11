#!/usr/bin/env python3
"""The adopt plan, the adopt pull request's body and its .plinth-adoption.yml (#1106).

    adopt-plan.py --floor <floor-check --format json output> --preview <adopt-preview.sh output>
                  --archetype <archetype> [--root .] [--origin none] [--today YYYY-MM-DD]
                  [--history <adopt-history-secrets.sh output> [--revoked <fingerprint>]...]
                  [--kept <path>=<reason>]...
                  (--plan | --body | --record | --paths | --gitleaksignore)

Reads what floor-check.py and adopt-preview.sh printed and writes nothing: it
prints one of three texts. The plan is what the person approves once; it shows
the body and the record byte for byte as --body and --record print them, so
what is sent is what was approved. --paths prints what scripts/adopt-apply.sh
writes, one `new<TAB>path`, `untrack<TAB>path` or `write<TAB>.gitleaksignore`
line each.

A file the repository has and the template also renders is left untouched and
shown with its comparison to the template's version. One that differs is kept in
.plinth-adoption.yml as deliberately-different, unless --kept names another
reason for it (not-applicable, or later, due with the wall); one the same as the
template's is not kept.

--history shows the history's secrets read in the plan, as printed. A key the
person says is revoked at its issuer is named by its --revoked fingerprint, one
the history read printed: those go into a new .gitleaksignore, which
--gitleaksignore prints. When the repository already has a .gitleaksignore, the
adopt pull request leaves it untouched and the plan lists the lines to add by hand.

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
PREVIEW_LINE = re.compile(r"^  (new|there|leftover) +(\S.*?)(?:  \((.*)\))?$")
# A there line's comparison with the template's version (adopt-preview.sh's compare()).
THERE_CLAUSE = re.compile(r"the repository has it: left untouched; (the same as the template's|"
                          r"the template's differs: (?:\+(\d+) -(\d+) lines|binary|file mode only)|not compared)")
KEPT_WHY = {"deliberately-different": "the repository's own file, left untouched by the adopt pull request",
            "not-applicable": "the repository's own file, left untouched: the template's version does not apply here",
            "later": "the repository's own file, left untouched until it is compared with the template's"}
# A finding's line; its fingerprint is captured only in the shape adopt-history-secrets.sh builds
# (full commit, file, rule, line): "fingerprint not read" has none, so nothing to revoke (#1537 review).
HISTORY_FINDING = re.compile(r"^  (?:\S.*), commit [0-9a-f]{7}, rule \S+, "
                             r"(?:fingerprint not read|fingerprint ([0-9a-f]{40}(?:[0-9a-f]{24})?:\S.*:[A-Za-z0-9_.-]{1,80}:\d+))$")
REPO_PATH = re.compile(r"^(?![/~])(?!.*(?:^|/)\.\.(?:/|$))[\x21-\x7e][\x20-\x7e]*$")


# git deletes a file another checkout pulls as removed from the index: say so where it is decided.
DOTENV_PULL = ("In every other checkout, pulling this change once merged deletes these files from disk: "
               "copy them aside before pulling.")
# Untracking keeps a value out of later commits only: rotation is the person's (Decided 2026-12-11 on #1115).
DOTENV_ROTATE = ("These files are still in the git history: untracking keeps their values out of later commits only. "
                 "Rotate every key and password in them at its issuer (make a new one, revoke the old), "
                 "whether or not the history read above found it.")
# The body shows no history read, so its line names none above (Decided 2026-12-11 on #1115).
DOTENV_ROTATE_BODY = DOTENV_ROTATE.replace("the history read above found it", "the history read found it")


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
    out: dict = {"new": [], "there": [], "leftover": [], "compare": {},
                 "from": [text.split("\n", 1)[0][3:].removesuffix(" (nothing written)")]}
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
        if m.group(1) == "there":
            c = THERE_CLAUSE.fullmatch(m.group(3) or "")
            if not c:
                raise Unsure(f"a there line with no comparison read: {line!r}")
            out["compare"][m.group(2)] = ("same" if c.group(1).startswith("the same") else
                                          (int(c.group(2)), int(c.group(3))) if c.group(2) else
                                          "binary" if c.group(1).endswith("binary") else
                                          "mode" if c.group(1).endswith("file mode only") else "unread")
    return out


def compared(c) -> str:
    """A there path's comparison, in the body's words: numbers and fixed sentences only."""
    if c == "same":
        return "the same as the template's version"
    if c == "binary":
        return "the template's version differs (binary)"
    if c == "mode":
        return "the template's version differs in file mode only"
    if c == "unread":
        return "not compared with the template's version"
    return f"the template's version adds {c[0]} lines and removes {c[1]} against this one"


def kept_entries(preview: dict, kept_map: dict, asked: list[str], reasons: tuple) -> dict:
    """The files .plinth-adoption.yml keeps: each one the repository has, that a keepable
    id reads, and that is not the same as the template's; its reason deliberately-different
    unless the person named another with --kept <path>=<reason>."""
    kept = {p: [kept_map[p], "deliberately-different"] for p in preview["there"]
            if p in kept_map and preview["compare"][p] != "same"}
    seen = set()
    for item in asked:
        p, sep, reason = item.rpartition("=")
        if not sep or p not in kept or reason not in reasons or p in seen:
            raise Unsure(f"--kept {item!r} is not <a kept path>=<one of {', '.join(reasons)}>, once each")
        seen.add(p)
        kept[p][1] = reason
    return kept


def reached(fc, root: Path, fp: str | None) -> bool:
    """Does ci / secrets fail on this finding? Only one whose commit HEAD reaches
    (the adopt branch starts at HEAD); one only another ref holds is a warning there.
    A finding with no fingerprint, or a commit git cannot place, counts as reached, as there."""
    if fp is None:
        return True
    r = fc.git(root, "merge-base", "--is-ancestor", fp.split(":", 1)[0], "HEAD", capture_output=True, timeout=30)
    return r is None or r.returncode != 1


def read_history(text: str | None, revoked: list[str], root: Path, fc) -> dict:
    """adopt-history-secrets.sh's lines, the secrets ci / secrets would fail on, and
    the fingerprints the person says are revoked: written into a new .gitleaksignore,
    or listed to add by hand when the repository has one."""
    out: dict = {"lines": [], "red": 0, "write": [], "by_hand": []}
    if text is None:
        if revoked:
            raise Unsure("--revoked names a fingerprint, with no --history it was read from")
        return out
    lines = text.splitlines()
    if not lines or not lines[0].startswith("history read: "):
        raise Unsure("the history read is not adopt-history-secrets.sh's output")
    m = re.match(r"history read: (\d+) secrets found ", lines[0])
    findings = [f.group(1) for line in lines[1:] if (f := HISTORY_FINDING.match(line))]
    fps = [fp for fp in findings if fp]
    if m and int(m.group(1)) != len(findings):
        raise Unsure("the history read's count is not its number of findings")
    for fp in revoked:
        if fp not in fps:
            raise Unsure(f"--revoked {fp!r} is not a fingerprint the history read printed")
    chosen = list(dict.fromkeys(revoked))
    here = root / ".gitleaksignore"
    out["by_hand" if here.exists() or here.is_symlink() else "write"] = chosen
    # Counted by finding, not by fingerprint: two findings can share one, and one line silences both.
    out.update(lines=lines, red=sum(1 for fp in findings if fp not in out["write"] and reached(fc, root, fp)))
    return out


def gitleaksignore(history: dict) -> str:
    if not history["write"]:
        return ""
    return "\n".join(["# Keys revoked at their issuer: gitleaks (ci / secrets) reads these as no leak.",
                      *history["write"]]) + "\n"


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


# The body's line in place of FC-D01 when zizmor in ci / lint blocks every pin it names (Decided
# 2026-12-11 on #1106): zizmor 1.33.1 at medium reports an action or reusable workflow pinned to a
# tag or branch (unpinned-uses, high), not a docker:// image pinned to a tag; FC-D01 stays when it
# names a docker:// image or a uses: it could not read.
ZIZMOR_PINS = ("- actions or reusable workflows not pinned to a commit: `ci / lint` fails on them at zizmor "
               "(`unpinned-uses`), which reads this repository's own workflows once its earlier steps pass")
ZIZMOR_PLAN = ("The repository's own workflows are read by zizmor in `ci / lint` once its earlier steps pass: "
               "first on this pull request.")
ZIZMOR_KEPT_CI = ("The repository keeps its own .github/workflows/ci.yml, so plinth's `ci / lint`, and the zizmor "
                  "read of the repository's workflows in it, do not run on this pull request.")
CI_CALLER = ".github/workflows/ci.yml"
ZIZMOR_CONFIG = re.compile(r"^(?:\.github/)?zizmor\.ya?ml$")


def zizmor_tuned(fc, root: Path) -> bool:
    """Does the repository's own zizmor setup reach the audit: a zizmor config it
    tracks, or a `zizmor: ignore` comment in a workflow? Either can turn unpinned-uses
    off, and the adopt pull request leaves both as they are. Unread is tuned."""
    r = fc.git(root, "ls-files", "-z", capture_output=True, timeout=30, encoding="utf-8", errors="replace")
    if r is None or r.returncode != 0:
        return True
    files = [f for f in r.stdout.split("\0") if f]
    if any(ZIZMOR_CONFIG.match(f) for f in files):
        return True
    for f in files:
        if re.fullmatch(r"\.github/workflows/[^/]+\.ya?ml", f):
            try:
                if "zizmor:" in (root / f).read_text(encoding="utf-8", errors="replace"):
                    return True
            except OSError:
                return True
    return False


def pins_zizmor_blocks(floor: dict, preview: dict, fc, root: Path) -> bool:
    """FC-D01 open only for actions or reusable workflows not pinned to a commit (its
    open result is `bad`, and each pin it names has the `sha` hint), on a pull request
    that adds the template's ci.yml (whose `ci / lint` runs zizmor), in a repository whose
    own zizmor setup does not reach the audit. An image (`docker`), a ref not in
    owner/repo@ref form (`form`) or a uses not read (`unread`) keeps FC-D01."""
    rows = [r for r in floor["results"] if isinstance(r, dict) and r.get("id") == "FC-D01"]
    keys = {r.get("key") for r in rows if r.get("state") != "pass"}
    return ("bad" in keys and "sha" in keys and keys <= {"bad", "sha"} and CI_CALLER in preview["new"]
            and not zizmor_tuned(fc, root))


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


def tracked_files(fc, root: Path) -> list[str]:
    r = fc.git(root, "ls-files", "-z", capture_output=True, timeout=30, encoding="utf-8", errors="replace")
    if r is None or r.returncode != 0:
        raise Unsure("git could not list the tracked files")
    return [f for f in r.stdout.split("\0") if f]


def tracked_dotenv(fc, files: list[str]) -> list[str]:
    """Tracked .env files, read as the checker's FC-A28 reads them."""
    return sorted(plain_path(f) for f in files
                  if (n := f.rsplit("/", 1)[-1]) not in fc.DOTENV_PLACEHOLDERS and (n == ".env" or n.startswith(".env.")))


TOP_SHOWN = 50


def rest_of_tree(files: list[str], listed: list[str], new: list[str]) -> list[str]:
    """The change map's rest of the repository's tree: every tracked file the lines above
    do not name, unchanged, by top-level entry (Decided 2026-12-11 on #1106: a top-level
    file as itself, a folder with its count, so the body's size does not grow with the
    repository). Past TOP_SHOWN top-level files, or folders, they are one counted line too, so
    the body stays within GitHub's limit whatever the repository holds. A name that is
    not a plain repository path, or holds a backtick, is counted, not shown. A folder
    with a path named above (new ones included) counts its other files as more."""
    named = set(listed)
    tops_named = {p.split("/", 1)[0] for p in [*listed, *new] if "/" in p}
    folders: dict[str, int] = {}
    tops: list[str] = []
    hidden = 0
    for f in files:
        if f in named:
            continue
        top, sep, _ = f.partition("/")
        if not REPO_PATH.match(top) or "`" in top:
            hidden += 1
        elif sep:
            folders[top] = folders.get(top, 0) + 1
        else:
            tops.append(top)
    out = []
    many = len(tops) > TOP_SHOWN
    many_dirs = len(folders) > TOP_SHOWN
    for name in sorted((set() if many else set(tops)) | (set() if many_dirs else set(folders))):
        if name in folders and not many_dirs:
            n = folders[name]
            out.append(f"- unchanged: `{name}/` ({n} {'more ' if name in tops_named else ''}file{'s' * (n != 1)})")
        if name in tops and not many:
            out.append(f"- unchanged: `{name}`")
    if many_dirs:
        n = sum(folders.values())
        out.append(f"- unchanged: {n} more file{'s' * (n != 1)} in {len(folders)} top-level folders, not named one by one")
    if many:
        out.append(f"- unchanged: {len(tops)} more files at the top level, not named one by one")
    if hidden:
        out.append(f"- unchanged: {hidden} more file{'s' * (hidden != 1)}, under names not shown here")
    return out


def record(a, kept) -> str:
    today = dt.date.fromisoformat(a.today)
    plinth = json.loads((HERE.parent / ".claude-plugin" / "plugin.json").read_text(encoding="utf-8"))["version"]
    lines = ["schema: 1", f"plinth: v{plinth}", f"origin: {a.origin}", f"archetype: {a.archetype}",
             f"started: {today}", "step: files", f"wall_due: {today + dt.timedelta(days=30)}"]
    if kept:
        lines.append("kept:")
        for p, (cid, reason) in kept.items():
            lines += [f"  - id: {cid}", f"    path: {json.dumps(p)}", f"    reason: {reason}",
                      f"    why: {json.dumps(KEPT_WHY[reason])}"]
            if reason == "later":
                lines.append(f"    until: {today + dt.timedelta(days=30)}")
    return "\n".join(lines) + "\n"


def body(a, preview, ids, registry, kept, present, dotenv, history, zizmor, files) -> str:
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
    if history["write"]:
        out.append(f"- new: `.gitleaksignore` ({len(history['write'])} keys of the history's, revoked at their issuer)")
    out += [f"- unchanged: `{p}`" + (f" (kept as `{kept[p][0]}`, {kept[p][1]})" if p in kept else "")
            + f": {compared(preview['compare'][p])}" for p in preview["there"]]
    out += [f"- untracked only: `{p}` (removed from git, kept on disk here)" for p in dotenv]
    out += [f"- retirement candidate: `{p}` (not changed here)" for p in preview["leftover"]]
    out += rest_of_tree(files, [*preview["there"], *dotenv, *preview["leftover"]], preview["new"])
    out += ["", "## Why each change", ""]
    out += [f"- `{cid}`: {registry[cid]['name']}" for cid in answered] or ["- none of floor-check's open items is answered by a new file"]
    if zizmor and "FC-D01" in still:
        still.remove("FC-D01")
    else:
        zizmor = False
    if still or zizmor:
        out += ["", "## Still open after this pull request", ""]
        out += [f"- `{cid}`: {registry[cid]['name']}" for cid in still] + ([ZIZMOR_PINS] if zizmor else [])
    if dotenv:
        out += ["", DOTENV_PULL, "", DOTENV_ROTATE_BODY]
    out += ["", "## What stays", "",
            ("Every file marked unchanged above is left as it is. The ones marked `kept as` are listed "
             "under `kept` in `.plinth-adoption.yml`. The wall (the default branch's rules) is later: it is set after "
             "the first green `ci / *` run on the default branch."),
            "", "Merging starts the `ci / *` checks. Closing this pull request unmerged changes nothing.",
            "", "## Expected to fail on this pull request", "",
            ("- `ci / diff-size`: the template's files are more than the 400 lines one pull request is held to; "
             "this one is not split, so that all the files and the record arrive together."),
            ("- `ci / deps`: GitHub's dependency graph is off on a repository that never turned it on, and dependency "
             "review answers Forbidden until a repository admin turns it on in the repository's security settings.")]
    if history["red"]:
        out.append(f"- `ci / secrets`: gitleaks finds {history['red']} secrets that `.gitleaksignore` does not list in the "
                   "commits this pull request reaches. Revoke each at its issuer first: removing it from the history does "
                   "not undo its exposure.")
    return "\n".join(out) + "\n"


def plan(a, preview, rec, bod, dotenv, history, kept) -> str:
    out = [f"Adopt plan: archetype `{a.archetype}` (confirm it, or name another: the preview is rendered again).",
           f"From the {preview['from'][0]}", "",
           "New files:"] + [f"  {p}" for p in preview["new"]] + ["  .plinth-adoption.yml"]
    out += ["Left untouched (the repository's own):"] + ([f"  {p}" for p in preview["there"]] or ["  none"])
    if kept:
        out += [("Each one .plinth-adoption.yml keeps is not the same as the template's version (it differs, or was "
                 "not compared), and is kept as deliberately-different unless you say not-applicable or later for it.")]
    out += ["Retirement candidates, not changed:"] + ([f"  {p}" for p in preview["leftover"]] or ["  none"])
    out += ["Tracked .env files, untracked with `git rm --cached` (kept on disk here, never deleted):"] + ([f"  {p}" for p in dotenv] or ["  none"])
    if dotenv:
        out += [DOTENV_PULL]
    if history["lines"]:
        out += ["Secrets in the history, read as `ci / secrets` will read them (on this machine, not in the pull request):"]
        out += [f"  {line}" for line in history["lines"]]
    if history["write"]:
        out += [".gitleaksignore, a new file, for the keys you said are revoked:", "", gitleaksignore(history)]
    if history["by_hand"]:
        out += [("The repository's own .gitleaksignore is left untouched; add these lines to it yourself, for the keys "
                 "you said are revoked:")] + [f"  {fp}" for fp in history["by_hand"]]
    if dotenv:
        out += [DOTENV_ROTATE]  # after the history read it names
    out += ["", ".plinth-adoption.yml will say:", "", rec, "The pull request's body, as it will be sent:", "", bod,
            ZIZMOR_PLAN if CI_CALLER in preview["new"] else ZIZMOR_KEPT_CI, "",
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
    ap.add_argument("--history")
    ap.add_argument("--revoked", action="append", default=[])
    ap.add_argument("--kept", action="append", default=[])
    for m in ("plan", "body", "record", "paths", "gitleaksignore"):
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
        files = tracked_files(fc, Path(a.root))
        dotenv = tracked_dotenv(fc, files)
        history = read_history(None if a.history is None else Path(a.history).read_text(encoding="utf-8"),
                               a.revoked, Path(a.root), fc)
        if history["write"] and ".gitleaksignore" in preview["new"] + preview["there"]:
            raise Unsure("the template renders a .gitleaksignore: the revoked keys' file is not built over it")
        kept = kept_entries(preview, kept_map, a.kept, fc.adoption_record.KEEP_REASONS)
        rec = record(a, kept)
        bod = body(a, preview, open_ids(floor, registry, fc.AREAS), registry, kept,
                   presence_ids(registry, fc.AREAS), dotenv, history, pins_zizmor_blocks(floor, preview, fc, Path(a.root)), files)
        paths = "".join([f"new\t{p}\n" for p in preview["new"]] + [f"untrack\t{p}\n" for p in dotenv]
                        + (["write\t.gitleaksignore\n"] if history["write"] else []))
        text = (rec if a.record else bod if a.body else paths if a.paths else gitleaksignore(history) if a.gitleaksignore
                else plan(a, preview, rec, bod, dotenv, history, kept))
    except (Unsure, OSError, UnicodeDecodeError, ValueError, KeyError) as exc:
        print(f"adopt-plan: {exc}; nothing printed", file=sys.stderr)
        return 1
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
