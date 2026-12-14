#!/usr/bin/env python3
"""records-write: one line on one issue, drafted before the person is asked and written once approved (#1109).

    records-write.py --repo owner/name --offer < asks.json   # make the drafts, write nothing public
    records-write.py --repo owner/name --draft ID            # write the one draft the person approved

floor-check.py --records runs `--offer` once its questions are known, so each draft is shown with its
question; the floor-check skill runs `--draft` in a later turn. `--offer` reads {"asks": [{"kind", "record", "by"}], "ending": [...], "read": [...]}, and "lines" (below): what the person
was asked, the headings this repository ends an issue under, and the repositories whose content the run
read (records-check.py's `read`; asking whether one is public is not reading it, #1109). It
fixes at most three drafts in the records' state file, outside the repository: each one's record, text,
place, and the record's time and hash as they stood, so what is approved later is what was shown. A
draft's text is a fixed template filled with numbers and a date, never words of a record, and the
public write gate's rules (#1119) read it first, with the names this script reads itself: gh's logins and
the folders of the checkout's path. A body is only added to: every byte that was there stays.

"lines" are lines of files in the checkout, already corrected: {"file", "line", "when", "text", "why"}. They are
read for what the screen would not show and for this machine's names, and given back. They are in no state file
and have no id, so none can be written.

`--draft` takes one of those drafts, and only one. It reads that record alone, and when it is as it was
when the draft was made, shows the difference and sends those bytes through public_write(); then it reads
the record again and says what GitHub holds. GitHub has no conditional write for an issue, so an edit made
in the moment between that read and the write would be replaced; the issue's edit history keeps it.
"""
from __future__ import annotations

import argparse
import difflib
import hashlib
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
import unicodedata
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
NAMES_UNREAD = "the login gh uses, or this folder's path, could not be read, so a line holding its name could not be refused"
# An older gh answers `unknown flag: --json` there. The version is from gh's release notes (v2.81.0, 2025-10-01).
GH_TOO_OLD = NAMES_UNREAD + ": this gh does not know `auth status --json`, new in gh 2.81.0. Upgrade gh, then run floor-check records again"
# HTML a blank line does not end, and the line under a heading written without `#`: what follows either is
# not where the headings say it is, so such a body gets no draft.
RAW_HTML = re.compile(r"\s{0,3}<(?:pre|script|style|textarea|\?|![A-Z\[])", re.IGNORECASE)
# gh rewrites control characters in an answer, and their written form (`\\u001b`), as a caret and a
# character (measured, gh 2.103.3). A body with such a pair may not be the body GitHub holds.
REWRITTEN = re.compile(r"\^[@-_]")
UNDERLINE = re.compile(r"\s{0,3}(?:=+|-+)\s*$")


def render(d: dict) -> str:
    """The draft's text from its slots alone."""
    if type(d["by"]) is not int or type(d["new"]) is not bool or not adoption_record.DATE.fullmatch(d["date"]):
        raise ValueError("a slot holds something other than a number or a date")
    return (NEW_SECTION if d["new"] else "") + TEMPLATES[d["kind"]].format(date=d["date"], by=d["by"])


def draft_id(d: dict) -> str:
    """A hash of all the draft fixes, so an approval names these bytes in this place and no others."""
    return hashlib.sha256(json.dumps({k: v for k, v in d.items() if k not in ("id", "written")}, sort_keys=True).encode()).hexdigest()[:8]


def place(body: str, closed: bool, ending: set[str], text: str) -> tuple[int, str, str | None] | None:
    """Where `text` goes in `body`: (offset, what is inserted there, the heading it is under). After the
    last line of the last ending (a closed record's) or `## Decisions`; None for the heading when neither
    is there, and the text then goes at the end under a new one. None when the line might not show as a
    list item of that section."""
    lines = body.splitlines(keepends=True)
    shown = rc.clean(body)[0]
    heads = rc.headings(shown)
    eol = "\r\n" if "\r\n" in body else "\n"
    filled_at = lambda i: bool(lines[i].strip(" \t\r\n"))   # blank as Markdown reads it
    before = dict(rc.outside_fences(shown))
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
        under: str | None = rc.HEADING.match(shown.splitlines()[start - 1]).group(1)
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
    try:
        status, d = rc.rest(f"repos/{repo}/issues/{number}")
        json.dumps(d, ensure_ascii=False).encode()
    except ValueError:   # not UTF-8, or half a character: it could not be sent back as it is
        status, d = 0, None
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
    """Of the repositories whose content the run asked for, those not known to be public. One of this owner's
    that GitHub answers 404 for gave this login nothing to read; only `gh`'s own answer says so, since a
    request without the login gets a 404 for every private one."""
    out = []
    for slug in sorted({str(s).lower() for s in read} - {repo.lower()}):
        path, private = f"repos/{slug}", None
        try:
            if slug.split("/")[0] == repo.split("/")[0].lower():
                if rc.fixture_dir():   # a test's files stand for gh's answer
                    status, d = rc.rest_answer(path, visibility=True)
                else:
                    r = rc.gh(["api", "-i", path], slug, 60, path)
                    head, _, body = r.stdout.replace("\r\n", "\n").partition("\n\n")
                    m = re.match(r"HTTP/\S+ (\d{3})", head)
                    status = int(m.group(1)) if m else 0
                    d = json.loads(body) if status == 200 else None
                private = False if status == 404 else d["private"] if status == 200 else None
            else:
                private = web.repository_is_private(slug)
        except (rc.ForeignRepository, web.ForeignRepository, OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError):
            pass
        if private is not False:
            out.append(slug)
    return out


def own_names(repo: str, root: str) -> set[str] | str:
    """The names no public write holds (#1109): this machine's user and host, every account gh has for github.com,
    and the folders of the checkout's path, as typed (the shell's own path for this folder,
    in PWD) and with links followed. Why not, as text, when an account or the path
    could not be read: a name that is not known cannot be refused."""
    try:
        d = rc.fixture_dir()   # a test's files stand for gh's answer
        if d:
            said = (d / "gh-auth-status.json").read_text(encoding="utf-8")
        else:
            r = rc.gh(["auth", "status", "--hostname", "github.com", "--json", "hosts"], repo, 30)
            if r.returncode and re.search(r"^unknown flag: --json\b", r.stderr, re.MULTILINE):
                return GH_TOO_OLD
            said = r.stdout
        accounts = json.loads(said)["hosts"]["github.com"]
        logins = {a["login"] for a in accounts}
        if not any(a.get("active") for a in accounts) or not all(isinstance(x, str) and x.strip() for x in logins):
            return NAMES_UNREAD
        here, typed = os.getcwd(), os.environ.get("PWD") or ""
        paths = [Path(here, root), Path(root).resolve(), *([Path(typed, root)] if os.path.realpath(typed) == os.path.realpath(here) else [])]
    except (OSError, RuntimeError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError, AttributeError):
        return NAMES_UNREAD
    # Two characters and up, as the gate's other names: a one-letter folder is also a word of a text.
    return web.local_names() | logins | {x for p in paths for x in p.parts if x != p.anchor and len(x) >= 2}


def shown_line(repo: str, x: dict, names: set[str] | str, root: str) -> dict:
    """A file's corrected line as the person is shown it, or why it is not (`why`, else empty). The text is the
    repository's own, so of the public write's rules only the one on names holds here."""
    text, why = x["text"], x["why"]
    nfc = lambda s: unicodedata.normalize("NFC", s)   # one name has two spellings in Unicode; macOS folders may use the other
    try:
        raw = Path(root, x["file"]).read_text(encoding="utf-8", errors="replace")
        # The whole file is cleaned, since a comment may start on a line above.
        was, seen = (s.splitlines()[x["line"] - 1] for s in (raw, rc.clean(raw)[0]))
        apart = len("".join(raw.splitlines(keepends=True)[:x["line"]]).rstrip("\n").split("\n")) != x["line"]
    except (OSError, IndexError):
        was, seen, apart = "", "", True
    if why:
        pass
    elif apart:   # a form feed and the like end a line for Python and not for an editor
        why = "the file could not be read again, or holds a character that breaks a line in some editors only, so the line's number is not known"
    elif was != seen or not all(c.isprintable() or c == "\t" for c in text):
        why = "it holds a comment or a character the screen does not show, which a corrected line would lose"
    elif isinstance(names, str):
        why = names
    elif any(r.endswith(web.LOCAL_NAME) for r in web.write_refusals(nfc(text), repo, names={nfc(n) for n in names})):
        why = f"it holds {web.LOCAL_NAME}"
    return {"file": x["file"], "line": x["line"], "when": x["when"], "text": None if why else text.rstrip(), "why": why}


def offer(repo: str, asked: dict, root: str = ".") -> dict:
    """Fix the drafts the person will be shown, and say which questions got none and why."""
    drafts, shown, dropped = [], [], []   # type: list[dict], list[dict], list[dict]
    ending = {x for x in asked["ending"] if isinstance(x, str)}
    asks = [a for a in asked["asks"] if a.get("kind") in TEMPLATES]
    date, later = adoption_record.today().isoformat(), []   # type: str, list[int]
    given = asked.get("lines") or []
    names = own_names(repo, root) if asks or given else set()
    lines = [shown_line(repo, x, names, root) for x in given]
    if given and not asks:   # nothing to fix for a later write, so the state file stays as it is
        return {"drafts": [], "dropped": [], "later": 0, "lines": lines}
    for a in asks:
        n, by = a.get("record"), a.get("by")
        if type(n) is not int or type(by) is not int or n == by:
            dropped.append({"record": None, "why": "the question names no two records"})
            continue
        if isinstance(names, str):
            dropped.append({"record": n, "why": names})
            continue
        # A second line for one record waits: the first changes the body the second was drafted on.
        if len(drafts) == WRITES_PER_RUN or any(x["record"] == n for x in drafts):
            later.append(n)
            continue
        (issue, why), (named, why_not) = live(repo, n), live(repo, by)
        if issue is None or named is None:
            dropped.append({"record": n, "why": why or f"#{by}: {why_not}"})
            continue
        body = issue["body"]
        if REWRITTEN.search(body):
            dropped.append({"record": n, "why": "its body has a ^ and a character where gh may have rewritten one, so it could not be sent back as it is"})
            continue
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
        if refused := web.write_refusals(render(d), repo, names=names):
            dropped.append({"record": n, "why": "; ".join(refused)})
            continue
        d["id"] = draft_id(d)
        drafts.append(d)
        shown.append({"id": d["id"], "record": n, "url": issue["html_url"], "under": under, "text": render(d),
                      "by": rc.quoted_by({"authorAssociation": issue.get("author_association")}) if under else ""})   # the heading is the record's words
    # What this read counts too: GitHub answers for a moved issue with its new repository's. Kept for the
    # write: a repository private now may be public by then.
    hidden = not_public(repo, [*asked["read"], *rc.content_read]) if drafts else []
    if hidden and is_public(repo):
        dropped += [{"record": n, "why": f"this run read a repository that is private or not known to be public, and {repo} is public"}
                    for n in [*(d["record"] for d in drafts), *later]]
        drafts, shown, later = [], [], []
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
    return {"drafts": shown, "dropped": dropped, "later": len(later), "lines": lines}


def send_body(repo: str, number: int, body: str) -> bool | None:
    """The one request that writes: the issue's whole body. public_write() alone calls it. True when GitHub
    took it, False when GitHub refused it, None with no clear answer: it may have been written."""
    rc.guard(repo)
    if rc.fixture_dir():
        return False   # the records read were a test's files, not GitHub's
    try:
        r = subprocess.run(["gh", "api", "-X", "PATCH", f"repos/{repo}/issues/{number}", "--input", "-"],
                           input=json.dumps({"body": body}).encode(), capture_output=True, timeout=60, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return True if r.returncode == 0 else False if re.search(rb"HTTP 4\d\d", r.stderr) else None


def kept(repo: str) -> tuple[dict, list[dict]]:
    """The records' state file, and the drafts in it whose id still names all they hold."""
    try:
        state = json.loads(records.records_state_path(repo).read_text())
        made = state["drafts"]["made"] if state["repo"] == repo else []
        return state, [d for d in made if d["id"] == draft_id(d)]
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return {}, []


def write(repo: str, wanted: str, root: str = ".") -> tuple[int, str]:
    """Write the one approved draft: the exit code and the line that says what happened."""
    state, made = kept(repo)
    d = next((x for x in made if x["id"] == wanted), None)
    if d is None:
        return 2, f"no draft {wanted} for {repo} from the last run on this machine: nothing written"
    n, by = d["record"], d["by"]
    if d.get("written"):
        return 1, f"skipped: #{n}'s draft was already written"
    issue, why = live(repo, n)
    if issue is None:
        return 1, f"skipped: #{n} was not written: {why}"
    old = issue["body"]
    if issue["updated_at"] != d["updated"] or hashlib.sha256(old.encode()).hexdigest() != d["body"]:
        return 1, f"skipped: #{n} changed since its draft was shown, so it was not written: run floor-check records again"
    names = own_names(repo, root)
    if isinstance(names, str):
        return 1, f"skipped: #{n} was not written: {names}"
    new = old[:d["at"]] + d["insert"] + old[d["at"]:]
    print(f"{repo}#{n}, the change:")
    # Shown as records-check.py reads a body: hidden text and control characters stay out of the chat.
    was, now = (rc.clean(x)[0].splitlines() for x in (old, new))
    for ln in list(difflib.unified_diff(was, now, lineterm="", n=1))[2:]:
        print("  " + "".join(c for c in ln if c.isprintable() or c == "\t")[:200], flush=True)
    web.repositories_read.update(state["drafts"].get("not_public") or [])
    try:
        sent = web.public_write(f"#{n}'s line", d["insert"].replace("\r\n", "\n").strip("\n"), plan=render(d).encode(), repo=repo, names=names,
                                public=is_public(repo), visibility=lambda _: True, send=lambda _: send_body(repo, n, new))
    except (web.WriteRefused, KeyError, ValueError) as e:
        return 1, f"skipped: {e}"
    after, why = live(repo, n)
    moved = after is not None and after["body"] != old
    # The line counts where the checker reads a reversal: not in a comment or a code block (#1565 review).
    seen = [ln for _, ln in rc.outside_fences(rc.clean(after["body"])[0])] if after is not None else []
    there = moved and sent is not False and render(d).splitlines()[-1] in seen
    if sent or there:
        # Read again first: another run may have moved the window since.
        state, made = kept(repo)
        for x in made:
            x.update({"written": True} if x["id"] == wanted else {})
        try:
            if made:
                records.write_state(records.records_state_path(repo), state)
        except OSError:
            pass   # the record's new time stops a second write of this draft
    if sent is False:
        return 1, f"still open: GitHub refused the line for #{n}, so it was not written"
    if after is None or not moved or (sent is None and not there):
        why = why or ("it has changed, without that line" if moved else "it read back as it was")
        return 1, f"not verified: GitHub {'took' if sent else 'gave no clear answer on'} the line for #{n}, and then {why}: open it and look"
    if not there:
        return 1, f"still open: GitHub took the line for #{n}, and it was changed again since: open it and look"
    if live(repo, by)[0] is None:
        return 1, f"still open: #{n} says #{by}, which could not be read"
    left = sum(not x.get("written") for x in made)
    return 0, f"written: 1 connected (#{n} says #{by}), 0 still open, 0 skipped; {left} more drafts not written"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=(__doc__ or "").split("\n\n")[0])
    ap.add_argument("--repo", required=True, metavar="OWNER/NAME")
    what = ap.add_mutually_exclusive_group(required=True)
    what.add_argument("--offer", action="store_true", help="fix the drafts for the questions on standard input; writes nothing public")
    what.add_argument("--draft", metavar="ID", action="append", help="write this one draft, which the person approved")
    ap.add_argument("--root", default=".", metavar="DIR", help="the checkout, whose folder names no line may hold (default: this folder)")
    a = ap.parse_args(argv)
    if isinstance(sys.stdout, io.TextIOWrapper):
        sys.stdout.reconfigure(errors="backslashreplace")   # a record's character the terminal cannot show stops nothing
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", a.repo):
        ap.error("--repo is not owner/name")
    if len(a.draft or []) > 1:
        ap.error("one --draft at a time: each record is approved and written on its own")
    rc.audited = web.audited = a.repo
    if a.draft:
        code, said = write(a.repo, a.draft[0], a.root)
        print(said)
        return code
    try:
        asked = json.load(sys.stdin)
    except ValueError:
        asked = None
    if not isinstance(asked, dict) or not all(isinstance(asked.get(k), list) for k in ("asks", "ending", "read")):
        print("records-write: --offer reads a JSON object with the lists asks, ending and read on standard input", file=sys.stderr)
        return 2
    print(json.dumps(offer(a.repo, asked, a.root)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
