#!/usr/bin/env python3
"""The short report /plinth:floor-check gives, made from one run of
scripts/floor-check.py --format json (read on stdin or from a file).

    floor-check.py ... --format json | floor-report.py --root .
    floor-report.py --root . [--all | --area <area>] [--no-note] [run.json]
    floor-report.py --standards [--level 1|2|3] [run.json]

It prints, in English for the skill to say in the person's language:
  - one verdict line;
  - at most five action rows, those that cannot be undone or reach others
    first, each one of three kinds: do it yourself, one pull request, later;
    a line of this machine's or of an experimental check is a row only when
    it cannot be kept, and ranks below every other finding;
  - "N more" naming every other finding;
  - "Not ranked here" naming the machine's and experimental findings the rows
    leave out, and where they print;
  - since the last run, when there is one: fixed, still missing, new, by id;
  - one line for what could not be read, saying they are not failures and
    what would read them;
  - one line for what was not checked, saying it is not a problem;
  - whether the merge is guidance or a boundary for the agent's login;
  - the passes as one line;
  - where to go next, `/plinth:guide`;
  - one question, last.
No check id appears in it. --all prints every result the run reported, the
PASS lines included; --area one area's results the same way.

--standards prints the standards view instead (#1116): the run's results
grouped by OSPS Baseline control, for levels 1 to --level (1 when
not given): each control floor-check reads as pass, fail, not evaluated or not
applicable, the controls it has no read for on one line, and what a
one-person project cannot meet on one line, never as a failure. No score,
badge or file comes of it, and it reads and writes no note.

The last run is kept in one note on this machine,
$XDG_CACHE_HOME/plinth/<host>-<owner>-<repo>/floor.json (~/.cache without
it; `%`, `-` and `/` in the owner and the repository written as `%25`,
`%2D` and `%2F`, so no two repositories share a note), and written only from a run on the repository's default branch with a
clean working tree; nothing is written in the repository. --no-note neither
reads nor writes it. Standard library only.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROWS = 5
# A check's hand-off, as the row's kind: what the person reads in the row.
KINDS = {"agent": "pr", "person": "you", "admin": "you", "ci": "later"}
KIND_TEXT = {"pr": "I can do it in one pull request",
             "live": "I can do it now, on your word, with these commands",
             "you": "Do it yourself",
             "later": "Later, after the next `ci / floor-check` run on the default branch"}
# An agent's fix that is a live change, not a file, so no pull request makes
# it (#1225): the repository's labels, and the records (an issue or pull
# request edited in place). Its row keeps every command.
LIVE = {"FC-E05"}
LIVE_AREAS = {"records"}


def kind_of(f: dict) -> str:
    if f["handoff"] == "agent" and (f["id"] in LIVE or f["area"] in LIVE_AREAS):
        return "live"
    return KINDS[f["handoff"]]


# Results the report leaves to the JSON and --all: facts, not findings (#1105).
JSON_ONLY = {("FC-G10", "github"), ("FC-G10", "gitlab"), ("FC-G10", "askpass"),
             ("FC-E06", "expect"), ("FC-E30", "good"), ("FC-G02", "current"), ("FC-G02", "other"),
             ("FC-C03", "none"), ("FC-C26", "good"), ("FC-E07", "where"),
             # The checker does not read whether the owner's shared set has a
             # form the local set lacks, the one case #1105 shows it in.
             ("FC-A11", "info")}
JSON_ONLY_IDS = {"FC-G06", "FC-G07", "FC-G08", "FC-G09", "FC-G11"}   # the clean-credential INFOs


def json_only(r: dict) -> bool:
    if (r["id"], r["key"]) in JSON_ONLY:
        return True
    return r["id"] in JSON_ONLY_IDS and r["state"] in ("info", "pass")


def first_line(r: dict) -> str:
    return r["message"].split("\n", 1)[0].strip()


# The machine's lines about what merged work left (#1230).
LEFTOVERS = ("FC-G13", "FC-G14", "FC-G15")


def findings(results: list[dict]) -> list[dict]:
    """Each failed or warned check once, in the run's order, with the
    indented lines under it (its fix lines) and the parts that failed."""
    out: dict[str, dict] = {}
    last = None
    for r in results:
        indented = r["message"].startswith("  ")
        if r["state"] in ("fail", "warn") and not json_only(r):
            f = out.setdefault(r["id"], {"id": r["id"], "name": r["name"], "state": r["state"],
                                         "handoff": r["handoff"], "keepable": r["keepable"],
                                         "ci_visible": r["ci_visible"], "area": r["area"],
                                         # This machine's, or a check still measured (#1117).
                                         "aside": r["area"] == "machine" or r.get("lifecycle") == "experimental",
                                         "fix": r["fix"], "parts": [], "lines": []})
            if r["state"] == "fail":
                f["state"] = "fail"
            f["parts"].append(first_line(r))
            last = f
        elif indented and last is not None and r["id"] == last["id"]:
            # A diff is not plain words: its file and patch lines are --all's (#1395).
            if not (r["id"] == "FC-F01" and r.get("key") in ("file", "patch")):
                last["lines"].append(r["message"].strip())
        else:
            last = None
    return list(out.values())


def rank(f: dict) -> tuple:
    # A stable finding before one of this machine's or a check still measured
    # (#1117); then irreversible or reaching others first, then failures, then
    # what CI does not show (the reads only this run makes), then the run's order.
    return (f["aside"], f["keepable"], f["state"] != "fail", f["ci_visible"])


def ranked(fs: list[dict]) -> tuple[list[dict], list[dict]]:
    """The findings the rows rank, and those left to `floor-check machine` and
    "show everything" (#1117): this machine's lines and the experimental ones,
    unless they cannot be kept (an irreversible risk keeps its row)."""
    left = [f for f in fs if f["aside"] and f["keepable"]]
    return [f for f in fs if f not in left], left


def rows(fs: list[dict]) -> list[dict]:
    """The action rows: every pull-request finding is one row; each other
    finding is its own."""
    out: list[dict] = []
    pr: dict | None = None
    for f in sorted(fs, key=rank):
        kind = kind_of(f)
        # One that cannot be kept (a tracked secret, say) keeps its own row
        # and its lines: what the pull request cannot undo is in them.
        if kind == "pr" and f["keepable"]:
            if pr is None:
                pr = {"kind": "pr", "members": []}
                out.append(pr)
            pr["members"].append(f)
        else:
            out.append({"kind": kind, "members": [f]})
    return out


def row_text(row: dict, branch: str | None = None) -> list[str]:
    if row["kind"] == "pr" and (len(row["members"]) > 1 or row["members"][0]["keepable"]):
        parts = "; ".join("; ".join(f["parts"]) for f in row["members"])
        return [f"{KIND_TEXT['pr']}: {parts}."]
    f = row["members"][0]
    on = f" (the wall is read on {branch})" if branch and f["area"] == "wall" else ""
    text = [f"{KIND_TEXT[row['kind']]}: {'; '.join(f['parts'])}{on}."]
    # A live change's commands are the change itself: every one is kept.
    text += [f"   {line}" for line in (f["lines"] if row["kind"] == "live" else f["lines"][:3])]
    return text


# What stands in, in the repository's own checks, for a read no change here clears.
STANDS_IN = {"FC-E09": "`ci / secrets` stands in for push protection",
             "FC-E21": "`ci / lint`'s security rules stand in for CodeQL",
             "FC-E23": "`ci / lint`'s security rules stand in for CodeQL"}


def reasons(unknowns: list[dict]) -> str:
    out = []
    for r in unknowns:
        if r["state"] == "review":
            why = f"a run of {r['reader']}"
        elif r["cannot_be_read_here"]:
            why = STANDS_IN.get(r["id"], "nothing on this machine or in this repository can read it")
        else:
            why = r["reason"]
        if why not in out:
            out.append(why)
    return "; ".join(out)


def cache_dir() -> Path:
    base = os.environ.get("XDG_CACHE_HOME") or str(Path.home() / ".cache")
    return Path(base) / "plinth"


def note_key(host: str, repo: str) -> str:
    """`<host>-<owner>-<repo>`, with `%`, `-` and `/` in the owner and the
    repository percent-encoded (#1225): `a-b/c` and `a/b-c` are two notes. As
    guide-state.sh and floor-check.py's records_state_path write it."""
    owner, _, name = repo.partition("/")
    enc = lambda x: x.replace("%", "%25").replace("-", "%2D").replace("/", "%2F")
    return f"{host}-{enc(owner)}-{enc(name)}"


def note_path(doc: dict) -> Path | None:
    if not doc.get("repo"):
        return None
    return cache_dir() / note_key(doc["host"], doc["repo"]) / "floor.json"


def filters_off(listing: bytes) -> dict[str, str]:
    """As floor-check.py's: GIT_CONFIG_KEY_n/VALUE_n pairs emptying every filter
    driver a config other than the global and system ones names (#1278)."""
    parts = listing.split(b"\0")
    names = {kv.split(b"\n", 1)[0].decode("utf-8", "surrogateescape")[len("filter."):].rsplit(".", 1)[0]
             for scope, kv in zip(parts[0::2], parts[1::2]) if scope not in (b"global", b"system")}
    try:
        n = int(os.environ.get("GIT_CONFIG_COUNT") or 0)
    except ValueError:
        n = 0
    out: dict[str, str] = {}
    for name in sorted(names):
        for key, value in (("clean", ""), ("smudge", ""), ("process", ""), ("required", "false")):
            out[f"GIT_CONFIG_KEY_{n}"], out[f"GIT_CONFIG_VALUE_{n}"] = f"filter.{name}.{key}", value
            n += 1
    return {**out, "GIT_CONFIG_COUNT": str(n)} if out else {}


def git(root: str, *args: str, filters: bool = True) -> str | None:
    """A git read that runs no program of the repository it reads (#1119, #1278):
    no fsmonitor, no hook, no system config, no lazy fetch and no filter driver
    the checkout configures, as floor-check.py's git(). None when that config
    is unread, or when status would need a missing object fetched."""
    env = {**os.environ, "GIT_CONFIG_NOSYSTEM": "1", "GIT_NO_LAZY_FETCH": "1"}
    if filters:
        f = git(root, "config", "--show-scope", "--null", "--get-regexp", r"^filter\.", filters=False)
        if f is None:
            return None
        env.update(filters_off(f.encode("utf-8", "surrogateescape")))
    p = subprocess.run(["git", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-C", root, *args],
                       env=env, capture_output=True, text=True, errors="surrogateescape", check=False)
    if p.returncode == 1 and args[:1] == ("config",):   # config: 1 is no such key
        return ""
    return p.stdout.strip() if p.returncode == 0 else None


def default_branch(doc: dict, root: str) -> str | None:
    """The branch the wall was read on (from GitHub), else origin's HEAD."""
    for r in doc["results"]:
        if r["id"] == "FC-E07" and r["key"] == "where":
            return r["message"].split("the wall is checked on ", 1)[-1].split(",", 1)[0].strip()
    head = git(root, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
    return head.split("/", 1)[1] if head and "/" in head else None


def may_write_note(doc: dict, root: str) -> str | None:
    """None when this run may be the note; otherwise why not."""
    if doc.get("crashed"):
        return "the run stopped early"
    status = git(root, "status", "--porcelain", "--ignore-submodules=all")  # a submodule's own config: #1278
    if status is None:
        return "not a git checkout"
    if status:
        return "the working tree has changes"
    branch, want = git(root, "rev-parse", "--abbrev-ref", "HEAD"), default_branch(doc, root)
    if not want:
        return "the default branch could not be read"
    if branch != want:
        return f"not on the default branch ({want})"
    return None


def unread_ids(doc: dict) -> set[str]:
    """Checks this run did not read: those it could not read, and those it
    did not evaluate at all (offline, the wall is one SKIP and its checks
    report nothing). A finding of the last run among them is neither fixed
    nor forgotten."""
    return ({r["id"] for r in doc["results"] if r["state"] in ("unknown", "review")}
            | {n["id"] for n in doc.get("not_evaluated", [])})


def note_of(doc: dict, root: str, prev: dict | None) -> dict:
    # Not the machine, and not the records: `floor-check records` reads a window (--since)
    # or nothing at all (the default run), so a record finding absent from one run is not fixed.
    fs = findings([r for r in doc["results"] if r["area"] not in ("machine", "records")])
    kept = {i: n for i, n in (prev or {}).get("findings", {}).items() if i in unread_ids(doc)}
    return {"schema": "floor-note/1", "when": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "commit": git(root, "rev-parse", "HEAD"), "plinth": plinth_version(),
            "findings": {**kept, **{f["id"]: f["name"] for f in fs}}}


def plinth_version() -> str | None:
    """The installed plinth's version, which /plinth:guide compares with the note's (#1113)."""
    try:
        v = json.loads((Path(__file__).resolve().parent.parent / ".claude-plugin" / "plugin.json").read_text()).get("version")
    except (OSError, ValueError):
        return None
    return v if isinstance(v, str) else None


def since(prev: dict, now: dict, doc: dict) -> str:
    a, b, unread = set(prev["findings"]), set(now["findings"]), unread_ids(doc)
    fixed, still, new = a - b - unread, a & b - unread, b - a
    gone = a & unread - {f["id"] for f in findings(doc["results"])}
    return (f"Since the last run ({prev['when'][:10]}): {len(fixed)} fixed, {len(still)} still missing, "
            f"{len(new)} new" + (f"; {len(gone)} not read this time, so not counted" if gone else "") + ".")


def full(results: list[dict]) -> list[str]:
    return [f"  {r['shown']:5} {r['message']}" for r in results]


def adoptable(doc: dict) -> bool:
    """A GitHub checkout plinth did not make and has not adopted yet, the one the run read
    (#1106): its file items come as one pull request through /plinth:adopt, not from this
    session, which stays read-only. Any read that fails keeps the question as it was. With
    no Python packaging metadata (FC-C30) no adopt offer is made: the template would wrap
    a package around files that may not be one, a question /plinth:adopt asks, not this."""
    root = Path(doc.get("root") or "/nonexistent")
    if doc.get("host") != "github" or not (root / ".git").exists() or (root / ".plinth-adoption.yml").exists():
        return False
    if any(r.get("id") == "FC-C30" for r in doc.get("results", [])):
        return False
    try:
        # Not "floor_check": that is the package of the checker's areas, beside it (#1521).
        spec = importlib.util.spec_from_file_location("floor_check_entry", Path(__file__).with_name("floor-check.py"))
        if spec is None or spec.loader is None:
            return False
        mod = importlib.util.module_from_spec(spec)
        sys.modules["floor_check_entry"] = mod
        spec.loader.exec_module(mod)
        origin, _ = mod.repository_origin(root)
    except (OSError, ImportError, SyntaxError, AttributeError, ValueError):
        return False
    return origin == "none" or origin.startswith("other-template:")


def report(doc: dict, prev: dict | None, now: dict | None, adopt: bool = False, unasked: bool = False) -> list[str]:
    res = doc["results"]
    machine = [r for r in res if r["area"] == "machine"]
    fs, aside = ranked(findings(res))
    rs = rows(fs)
    fails = sum(f["state"] == "fail" for f in fs)
    warns = len(fs) - fails
    out = []
    if doc.get("crashed"):
        out.append(f"The check stopped early ({doc['crashed']['error']}): this is what it read before. Nothing was changed.")
    elif fails:
        out.append(f"{fails} thing{'s' if fails != 1 else ''} to fix"
                   + (f" and {warns} to look at" if warns else "") + ". Nothing was changed.")
    elif warns:
        out.append(f"No check failed in what was read; {warns} thing{'s' if warns != 1 else ''} to look at. Nothing was changed.")
    elif aside:
        out.append("No check failed in what was read, and nothing ranked here needs a look. Nothing was changed.")
    else:
        out.append("No check failed in what was read, and nothing needs a look. Nothing was changed.")
    branch = next((r["message"].split("the wall is checked on ", 1)[-1].split(",", 1)[0].strip()
                   for r in res if r["id"] == "FC-E07" and r["key"] == "where"), None)
    for i, row in enumerate(rs[:ROWS], 1):
        text = row_text(row, branch)
        out.append(f"{i}. {text[0]}")
        out += text[1:]
    if len(rs) > ROWS:
        rest = [f["name"] for row in rs[ROWS:] for f in row["members"]]
        out.append(f"{len(rest)} more: {'; '.join(rest)}.")
    if aside:
        where = ("`floor-check machine` prints them" if all(f["area"] == "machine" for f in aside)
                 else "\"show everything\" prints them" if not any(f["area"] == "machine" for f in aside)
                 else "`floor-check machine` and \"show everything\" print them")
        out.append(f"Not ranked here: {len(aside)} to look at on this machine or from checks still being measured "
                   f"({'; '.join(f['name'] for f in aside)}); {where}.")
    if prev and now and not doc.get("crashed"):
        out.append(since(prev, now, doc))
    # Whether "merge on your word" is guidance or a boundary for the login
    # the agent inherits: a fact the person needs, not a finding.
    merge = next((r for r in res if r["id"] == "FC-E26" and r["state"] in ("pass", "info")), None)
    if merge:
        out.append(first_line(merge)[0].upper() + first_line(merge)[1:])
    # What .plinth-adoption.yml holds off (#1112): said on any machine, not counted.
    later = next((r for r in res if r["id"] == "FC-E12" and r["key"] == "later"), None)
    if later:
        out.append(first_line(later)[0].upper() + first_line(later)[1:] + ".")
    kept = [r for r in res if r.get("kept")]
    if kept:
        out.append("Kept by you in .plinth-adoption.yml, not counted: "
                   + "; ".join(f"{r['name']} ({r['kept']['reason']})" for r in kept) + ".")
    # What plinth or the template retired and this repository still carries
    # (#1450): an INFO each, said here as one line, not counted. A mention
    # is a path, or a line naming a name (a line naming two is two); a name's
    # lines past the five shown are counted on its "more" line.
    a31 = [r for r in res if r["id"] == "FC-A31"]
    places = sum(1 for r in a31 if r["key"] in ("path", "named")) + sum(
        int(m.group(1)) for r in a31 if r["key"] == "more" and (m := re.search(r"and (\d+) more", r["message"])))
    if places:
        out.append(f"Retired by plinth or its template and still here, not counted: {places} "
                   f"mention{'s' if places != 1 else ''}; \"show everything\" names them, with what to do. "
                   "Removing one is yours to decide.")
    for r in a31:
        if r["key"] == "unread":
            out.append(first_line(r)[0].upper() + first_line(r)[1:] + "; not a failure.")
    unknowns = [r for r in res if r["state"] in ("unknown", "review") and r["area"] != "machine" and not json_only(r)]
    if unknowns:
        names = []
        for r in unknowns:
            if r["name"] not in names:
                names.append(r["name"])
        out.append(f"Could not be read, and these are not failures: {'; '.join(names)}. What would read them: {reasons(unknowns)}.")
    # A question the machine's leftovers put to the person (#1230): a dirty
    # worktree, a branch the remote still has. Said, each in its own words.
    asks = [r for r in machine if r["state"] == "review" and r["id"] in LEFTOVERS]
    if asks:
        out.append("For you to decide, on this machine: " + "; ".join(first_line(r) for r in asks) + ".")
    skipped = ["checks for another host, archetype or flag"] if doc["not_evaluated"] else []
    if any(r["state"] == "not_applicable" and r["id"] == "FC-C30" for r in res):
        skipped.append("the packaging items, which do not apply: no Python packaging metadata was found")
    if any(r["state"] == "not_applicable" and r["id"] != "FC-C30" for r in res):
        skipped.append("the Python items, which do not apply: plinth has no checks for this repository's language")
    if any(r["id"] == "FC-G01" for r in machine):
        skipped.append("this machine's sandbox (`floor-check machine` says what it closes and breaks)")
    if any(r["state"] == "unknown" and r["area"] == "machine" and r["id"] not in ("FC-G01", *LEFTOVERS)
           for r in machine):
        skipped.append("what this machine's settings do not say (SSH keys among them)")
    left = [r for r in machine if r["state"] == "unknown" and r["id"] in LEFTOVERS]
    if left:
        skipped.append("what merged work left on this machine: " + "; ".join(dict.fromkeys(first_line(r) for r in left)))
    if not any(r["area"] == "records" for r in res):
        skipped.append("the issue and pull-request records (`floor-check records` reads them, in minutes)")
    if skipped:
        out.append(f"Not checked, and not a problem: {'; '.join(skipped)}.")
    passed = sum(r["state"] == "pass" for r in res)
    if passed:
        out.append(f"Passed: {passed} check{'s' if passed != 1 else ''} (say \"show everything\" to see each).")
    out.append("Next: type `/plinth:guide`; it names in plain words the one command to type next.")
    # Only what the rows above show is asked about: a row in "N more" has no commands here (#1225 review).
    shown = rs[:ROWS]
    pr, live = any(row["kind"] == "pr" for row in shown), any(row["kind"] == "live" for row in shown)
    # A run the person did not start in this turn (another skill, the agent's own choice, a
    # background or cloud session) asks nothing and offers nothing (#1106): it names the
    # command the person can type, and the "Next" line above stays its last line otherwise.
    if unasked:
        if pr and adopt:
            out.append("The file items can be one pull request: type `/plinth:adopt` when you want it; "
                       "it shows the plan first and writes nothing before your yes.")
        return out
    if pr and adopt:
        out.append(("Shall I run the commands of the row that waits for your word, and do you want "
                    if live else "Do you want ")
                   + "the file items as one pull request, through `/plinth:adopt`, which shows the plan first "
                   "and writes nothing before your yes?")
    elif pr and live:
        out.append("Shall I prepare the file items as one pull request for you to approve, and run the commands "
                   "of the row that waits for your word?")
    elif pr:
        out.append("Shall I prepare the file items as one pull request for you to approve?")
    elif live:
        out.append("Shall I run the commands of the row that waits for your word?")
    elif rs:
        out.append("Which of these do you want to start with?")
    else:
        out.append("Do you want to see everything the check read?")
    return out


# The view's four states, and a check's states under each (#1116): a WARN is
# a fail here, its line keeping the check's own mark.
FAILING, UNREAD = ("fail", "warn"), ("unknown", "review")
# What a one-person project cannot meet outside Baseline, on the same line.
ONE_PERSON_ELSE = "two-person review, SLSA Source level 4's two-person agreement and a bus factor of 2"


def control(rs: list[dict]) -> tuple[str, str]:
    """One control's state and its line's words, from the results of the
    checks that read it: any FAIL or WARN fails it, then any SKIP leaves it
    not evaluated, then any PASS passes it, then an INFO leaves it not
    evaluated with what it said; N/A alone does not apply. A
    failing or unread line says what the checks said; a passing one names them."""
    tops = [r for r in rs if not r["message"].startswith("  ")]
    def said(states: tuple[str, ...]) -> str:
        return "; ".join(f"{r['shown']} {first_line(r)}" for r in tops if r["state"] in states)
    states = {r["state"] for r in tops}
    if states & set(FAILING):
        return "fail", said(FAILING)
    if states & set(UNREAD):
        return "not evaluated", said(UNREAD)
    if "pass" in states:
        return "pass", "; ".join(dict.fromkeys(r["name"] for r in tops if r["state"] == "pass"))
    # An INFO is a fact, not a verdict: the check ran, so its words are shown.
    if "info" in states:
        return "not evaluated", said(("info",))
    if "not_applicable" in states:
        return "not applicable", said(("not_applicable",))
    return "not evaluated", "not read in this run"


def standards(doc: dict, level: int) -> list[str]:
    # beside this file; the view is the only reader of it here
    from floor_check import registry
    controls = [c for n in range(1, level + 1) for c in registry.OSPS_LEVELS[n]]
    readers: dict[str, list[str]] = {}
    for i, e in registry.REGISTRY.items():
        for c in e["baseline"]:
            readers.setdefault(c, []).append(i)
    lines, counts = [], dict.fromkeys(("pass", "fail", "not evaluated", "not applicable"), 0)
    unread, alone = [], [c for c in controls if c in registry.ONE_PERSON]
    for c in controls:
        if c in registry.ONE_PERSON:
            continue
        if c in ("OSPS-QA-01.01", "OSPS-QA-01.02") and doc.get("private") is True:
            state, words = "not applicable", "a private repository: Baseline asks a publicly readable one"
        elif c in readers:
            state, words = control([r for r in doc["results"] if r["id"] in readers[c]])
            if words == "not read in this run":
                names = "; ".join(registry.REGISTRY[i]["name"] for i in readers[c])
                words += f" (another host, archetype or flag): {names}"
        else:
            unread.append(c)
            continue
        counts[state] += 1
        lines.append(f"  {state:<15} {c}  {words}")
    out = []
    if doc.get("crashed"):
        out.append(f"The check stopped early ({doc['crashed']['error']}): this is what it read before. Nothing was changed.")
    out.append(f"OSPS Baseline {registry.OSPS_BASELINE}, level {level}: its {len(controls)} controls, by what "
               "floor-check reads. No score and no badge: a signal, not a certification.")
    out.append(f"Of the controls floor-check reads, {sum(counts.values())} at this level: "
               + ", ".join(f"{n} {s}" for s, n in counts.items()) + ".")
    out += lines
    if unread:
        out.append(f"Not evaluated, floor-check has no read for them ({len(unread)}): {', '.join(unread)}.")
    named = "".join(f"{c} ({registry.ONE_PERSON[c]}), " for c in alone)
    out.append(f"Not for a one-person project, never a failure here: {named}{ONE_PERSON_ELSE}; "
               "plinth's agent reviewer is not a second person.")
    if level < 3:
        out.append("Level 3 adds more: `/plinth:floor-check standards 3`." if level == 2 else
                   "Levels 2 and 3 add more: `/plinth:floor-check standards 2` or `/plinth:floor-check standards 3`.")
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("run", nargs="?", help="the --format json document; stdin when left out")
    ap.add_argument("--root", default=".", help="the checkout the run read, for the note's git state")
    ap.add_argument("--all", action="store_true", help="every result, the PASS lines included")
    ap.add_argument("--area", help="one area's results, every line")
    ap.add_argument("--no-note", action="store_true", help="neither read nor write the last-run note")
    ap.add_argument("--standards", action="store_true", help="the standards view: OSPS Baseline controls by level")
    ap.add_argument("--level", type=int, choices=(1, 2, 3), default=1,
                    help="with --standards, the controls of levels 1 to this one (default 1)")
    ap.add_argument("--unasked", action="store_true",
                    help="the person did not start this check in this turn: end with no question and no offer")
    a = ap.parse_args()
    text = Path(a.run).read_text(encoding="utf-8") if a.run else sys.stdin.read()
    try:
        doc = json.loads(text)
    except ValueError:
        print("The check printed no report this can read (it may have stopped on a usage error). Nothing was changed.")
        return 2
    if a.standards:
        print("\n".join(standards(doc, a.level)))
        return 0
    if a.all or a.area:
        res = [r for r in doc["results"] if not a.area or r["area"] == a.area]
        if a.area and not res:
            areas = sorted({r["area"] for r in doc["results"]})
            print(f"No result in the area \"{a.area}\"; this run's areas: {', '.join(areas)}.")
            return 2
        # A stopped run is said first, as the short report says it (#1225).
        if doc.get("crashed"):
            print(f"The check stopped early ({doc['crashed']['error']}): this is what it read before. Nothing was changed.")
        print("\n".join(full(res)))
        # --area counts its own results; --all the run's (#1225).
        n = doc["summary"] if not a.area else {s: sum(r["state"] == s for r in res) for s in ("fail", "unknown")}
        print(f"-- {n['fail']} failed, {n['unknown']} not verified" + (f" in the area {a.area}" if a.area else ""))
        return 0
    prev = now = None
    path = None if a.no_note else note_path(doc)
    if path:
        try:
            prev = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            prev = None
        now = note_of(doc, a.root, prev)
    print("\n".join(report(doc, prev, now, adoptable(doc), a.unasked)))
    if path and now and may_write_note(doc, a.root) is None:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(now, indent=2) + "\n", encoding="utf-8")
        tmp.replace(path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
