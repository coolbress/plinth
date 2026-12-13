#!/usr/bin/env python3
"""records-write: the line a records run drafts for one issue, fixed before the person is asked (#1109).

    records-write.py --repo owner/name --offer < asks.json   # make the drafts, write nothing public

`--offer` reads {"asks": [{"kind", "record", "by"}], "ending": [...], "read": [...]}: what the person
was asked, the headings this repository ends an issue under, and the repositories the run read. It
fixes at most three drafts in the records' state file, outside the repository: each one's record, text,
place, and the record's time and hash as they stood, so what is approved later is what was shown. A
draft's text is a fixed template filled with numbers and a date, never words of a record, and the
public write gate's rules (#1119) read it first. A body is only added to: every byte that was there stays.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

_here = Path(__file__).resolve().parent
sys.path.insert(0, str(_here))
from floor_check import adoption_record, records, web

_spec = importlib.util.spec_from_file_location("records_check", _here / "records-check.py")
if _spec is None or _spec.loader is None:
    sys.exit("records-write: records-check.py is not beside this file")
rc: Any = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rc)

WRITES_PER_RUN = 3   # #1109: drafts, and so public-record writes, in a run; the rest wait for a later one
# What a write may say, by the question it answers. Slots: a date and this repository's numbers.
TEMPLATES = {"reversal": "- {date}: reversed by #{by}."}
NEW_SECTION = "## Decisions\n\n"   # for a record with neither of the sections a line goes under
# HTML a blank line does not end, and the line under a heading written without `#`: what follows either is
# not where the headings say it is, so such a body gets no draft.
RAW_HTML = re.compile(r"\s{0,3}<(?:pre|script|style|textarea|\?|![A-Z\[])", re.IGNORECASE)
UNDERLINE = re.compile(r"\s{0,3}(?:=+|-+)\s*$")


def render(d: dict) -> str:
    """The draft's text from its slots alone."""
    return (NEW_SECTION if d["new"] else "") + TEMPLATES[d["kind"]].format(date=d["date"], by=d["by"])


def draft_id(d: dict) -> str:
    """A hash of all the draft fixes, so an approval names these bytes in this place and no others."""
    return hashlib.sha256(json.dumps({k: v for k, v in d.items() if k != "id"}, sort_keys=True).encode()).hexdigest()[:8]


def place(body: str, closed: bool, ending: set[str], text: str) -> tuple[int, str, str | None] | None:
    """Where `text` goes in `body`: (offset, what is inserted there, the heading it is under). After the
    last line of the last ending (a closed record's) or `## Decisions`; None for the heading when neither
    is there, and the text then goes at the end under a new one. None when the line might not show as a
    list item of that section."""
    lines = body.splitlines(keepends=True)
    heads = rc.headings(rc.clean(body)[0])
    eol = "\r\n" if "\r\n" in body else "\n"
    filled_at = lambda i: bool(lines[i].strip(" \t\r\n"))   # blank as Markdown reads it
    before = dict(rc.outside_fences(rc.clean(body)[0]))
    if any(RAW_HTML.match(ln) or (UNDERLINE.match(ln) and before.get(i - 1, "").strip()) for i, ln in before.items()):
        return None
    for names in ([ending] if closed and ending else []) + [{"decisions"}]:
        found = [i for i, h in enumerate(heads) if h[2] in names] or [i for i, h in enumerate(heads) if rc.named(h[2], names)]
        if not found:
            continue
        k = found[-1]
        start = heads[k][0]   # 1-based, so also the index of the line after it
        stop = heads[k + 1][0] - 1 if k + 1 < len(heads) else len(lines)
        filled = [i for i in range(start, stop) if filled_at(i)]
        last = filled[-1] if filled else start - 1
        top = next((i + 1 for i in range(last - 1, start - 1, -1) if not filled_at(i)), min(start, last))
        # A list item may follow any text but HTML, which runs to the next blank line.
        gap = not filled or any(x.lstrip().startswith("<") for x in lines[top:last + 1])
        at = sum(map(len, lines[:last + 1]))
        ended = lines[last].endswith(("\n", "\r"))
        insert, row = ("" if ended else eol) + (eol if gap else "") + text + (eol if ended else ""), last + 2 + gap
        under: str | None = rc.HEADING.match(rc.clean(lines[start - 1])[0].rstrip("\r\n")).group(1)
        break
    else:
        at, under = len(body), None
        insert, row = ("" if body.endswith("\n") else eol) + eol + (NEW_SECTION + text).replace("\n", eol) + eol, len(lines) + 4
    new = body[:at] + insert + body[at:]
    after = dict(rc.outside_fences(rc.clean(new)[0]))
    code, unclosed = records.code_fence_lines(new.splitlines())
    grown = len(new.splitlines()) - len(lines)
    moved = {i if i <= len(body[:at].splitlines()) else i + grown: ln for i, ln in before.items()}
    if unclosed or row - 1 in code or after.get(row) != text or any(after.get(i) != ln for i, ln in moved.items()):
        return None
    return at, insert, under


def live(repo: str, number: int) -> tuple[dict | None, str]:
    """The issue as GitHub has it now, or why it may not be written."""
    status, d = rc.rest(f"repos/{repo}/issues/{number}")
    if status != 200 or not isinstance(d, dict) or not isinstance(d.get("updated_at"), str):
        return None, "it could not be read"
    if not isinstance(d.get("body"), str) or not d["body"].strip():
        return None, "its body came back empty"
    # A moved issue or a renamed repository is followed by GitHub: the answer is another record's.
    if "pull_request" in d or str(d.get("html_url")).casefold() != f"https://github.com/{repo}/issues/{number}".casefold():
        return None, f"it is not an issue of {repo}"
    return d, ""


def is_public(repo: str) -> bool:
    """Anything but a plain "private": the stricter rules hold when it is not known."""
    status, d = rc.rest(f"repos/{repo}")
    return not (status == 200 and isinstance(d, dict) and d.get("private") is True)


def not_public(repo: str, read: list) -> list[str]:
    """Of the repositories the run named in a request, those not known to be public. One of this owner's
    that GitHub answers 404 for gave this login nothing to read; only `gh`'s own answer says so, since a
    request without the login gets a 404 for every private one."""
    out = []
    for slug in sorted({str(s).lower() for s in read} - {repo.lower()}):
        path, private = f"repos/{slug}", None
        try:
            if slug.split("/")[0] == repo.split("/")[0].lower():
                r = rc.gh(["api", "-i", path], slug, 60, path)
                head, _, body = r.stdout.replace("\r\n", "\n").partition("\n\n")
                m = re.match(r"HTTP/\S+ (\d{3})", head)
                private = False if m and m.group(1) == "404" else json.loads(body)["private"] if m and m.group(1) == "200" else None
            else:
                private = web.repository_is_private(slug)
        except (rc.ForeignRepository, web.ForeignRepository, OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError):
            pass
        if private is not False:
            out.append(slug)
    return out


def offer(repo: str, asked: dict) -> dict:
    """Fix the drafts the person will be shown, and say which questions got none and why."""
    drafts, shown, dropped = [], [], []   # type: list[dict], list[dict], list[dict]
    ending = {x for x in asked["ending"] if isinstance(x, str)}
    asks = [a for a in asked["asks"] if a.get("kind") in TEMPLATES]
    # Kept for the write too: a repository private now may be public by then.
    hidden = not_public(repo, asked["read"]) if asks else []
    barred = bool(hidden) and is_public(repo)
    date, later = adoption_record.today().isoformat(), 0
    for a in asks:
        n, by = a.get("record"), a.get("by")
        if type(n) is not int or type(by) is not int or n == by:
            dropped.append({"record": None, "why": "the question names no two records"})
            continue
        # A second line for one record waits: the first changes the body the second was drafted on.
        if len(drafts) == WRITES_PER_RUN or any(x["record"] == n for x in drafts):
            later += 1
            continue
        if barred:
            dropped.append({"record": n, "why": f"this run read a repository that is private or not known to be public, and {repo} is public"})
            continue
        (issue, why), (named, why_not) = live(repo, n), live(repo, by)
        if issue is None or named is None:
            dropped.append({"record": n, "why": why or f"#{by}: {why_not}"})
            continue
        body = issue["body"]
        if rc.says_reversed(rc.clean(body)[0], by):
            dropped.append({"record": n, "why": f"it already says #{by}"})
            continue
        d: dict[str, Any] = {"kind": a["kind"], "record": n, "by": by, "date": date, "new": False}
        where = place(body, issue.get("state") == "closed", ending, render(d))
        if where is None:
            dropped.append({"record": n, "why": "no place in its body where the line would show (raw HTML, an underlined heading, or a code block or comment left open)"})
            continue
        at, insert, under = where
        d.update(new=under is None, at=at, insert=insert, updated=issue["updated_at"], body=hashlib.sha256(body.encode()).hexdigest())
        if refused := web.write_refusals(render(d), repo):
            dropped.append({"record": n, "why": "; ".join(refused)})
            continue
        d["id"] = draft_id(d)
        drafts.append(d)
        shown.append({"id": d["id"], "record": n, "url": issue["html_url"], "under": under, "text": render(d)})
    path, state = records.records_state_path(repo), None
    try:
        state = json.loads(path.read_text())
    except (OSError, ValueError):
        pass
    if not isinstance(state, dict) or state.get("repo") != repo:
        state = {"schema": "records-state/1", "repo": repo}
    state.pop("drafts", None)
    if drafts:
        state["drafts"] = {"made": drafts, "not_public": hidden}
    try:
        records.write_state(path, state)
    except OSError as e:
        # Nothing is fixed, so nothing can be approved.
        dropped += [{"record": d["record"], "why": f"the state file was not written ({e.strerror})"} for d in drafts]
        shown = []
    return {"drafts": shown, "dropped": dropped, "later": later}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=(__doc__ or "").split("\n\n")[0])
    ap.add_argument("--repo", required=True, metavar="OWNER/NAME")
    ap.add_argument("--offer", action="store_true", required=True, help="fix the drafts for the questions on standard input; writes nothing public")
    a = ap.parse_args(argv)
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", a.repo):
        ap.error("--repo is not owner/name")
    rc.audited = web.audited = a.repo
    try:
        asked = json.load(sys.stdin)
    except ValueError:
        asked = None
    if not isinstance(asked, dict) or not all(isinstance(asked.get(k), list) for k in ("asks", "ending", "read")):
        print("records-write: --offer reads a JSON object with the lists asks, ending and read on standard input", file=sys.stderr)
        return 2
    print(json.dumps(offer(a.repo, asked)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
