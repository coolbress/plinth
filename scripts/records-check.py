#!/usr/bin/env python3
"""Records check: what is out of place in a repository's issue and
pull-request records, counted read-only (#977). It changes nothing: it only
reads files in --root and sends GET requests and GraphQL queries.

    records-check.py --root . --repo owner/name [--host gitlab]

Every line is PASS, WARN, INFO or SKIP; it never prints FAIL. It exits 0
whenever it ran, whatever it found, and non-zero (2) only when it could not
run: no repository named or found, or the issue or pull-request list could not
be read. An item it could not read is a SKIP, counted on the last line as
not verified.

Two layers:

- Facts, judged whatever the repository's conventions say: a `#N` or
  `owner/repo#N` naming this repository, in a body (outside code), that
  resolves to nothing (410, or a 404 above the highest number the repository
  has used); another repository's `owner/repo#N` is a SKIP, never requested; a home path in a
  body, reported by line and form, never repeating what matched; a body at
  90% or more of GitHub's 65,536 limit, counted in characters and in UTF-8
  bytes, since the unit is not documented.
- Convention items, judged only against what the repository's own files say:
  the issue and pull-request templates that apply (local, else the owner's
  `.github`), CONTRIBUTING.md, docs/agents/issue-tracker.md and AGENTS.md.
  Each line names the file the convention came from; with none read the line
  is `not checked: convention not read`. Items: a completed `task` or `bug`
  with no ending section (an issue carrying a Decision heading, a record's
  ending, is excepted); a merged pull request with no AI trailer in its body
  or its merge commit, an INFO (a person or a bot may have written it),
  unless its title and its branch both say it is one release.

Before any of that, each body is cleaned (#1108): invisible characters
(zero-width, bidirectional controls, tags, a byte-order mark not at the start)
and HTML comments are removed, so hidden text neither ends an issue nor hides
a reference; a home path and a body's size are judged on the raw body, which
is public whatever hides it. A record that carried invisible characters is a WARN (`hidden`);
the records that carried HTML comments, which templates often leave, are one
INFO count. Each line naming a record ends with its author's
`author_association`, and an outside author's (any but OWNER, MEMBER and
COLLABORATOR) is marked as data, not instructions. A question or a story line
that quotes a record says it only of an author who is no member, or not read.

Unticked acceptance criteria on a completed issue are a heuristic, since the
ending may explain them: they are counted and listed "for a person to read",
with URLs and line numbers, never judged.

A GitLab checkout (--host gitlab, or `host: gitlab` in .copier-answers.yml)
prints `GitLab: not read` and judges nothing.

One repository per run (#1119): every request, through `gh` or the urllib
fallback, is guarded first by `guard()`, which allows the audited repository and its owner's `.github` and stops the
run (exit 2) on any other.

Standard library only. RECORDS_CHECK_API_DIR serves fixtures: a REST path
`<path>.json` (a body of {"__status": N} answers that status; no file is a
404), and a GraphQL query as `graphql/<name>.json`, its name given below.
"""
from __future__ import annotations

import argparse
import hashlib
import http.client
import json
import os
import re
import subprocess
import sys
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Iterable, Sequence
from datetime import date, timedelta
from pathlib import Path
from typing import Any

LIMIT = 65536
# Invisible characters text can hide in (#1108): zero-width and joiners, word joiner and
# invisible operators, bidirectional embeddings, overrides and isolates, the tag block.
INVISIBLE = re.compile("[\u200b-\u200f\u2060-\u2064\u202a-\u202e\u2066-\u2069\U000e0000-\U000e007f]")
# An unclosed comment hides the rest of the body, as GitHub renders it; in code
# (a fence, an indented block, an inline span) `<!--` is literal text.
CODE_OR_COMMENT = re.compile(r"`[^`\n]*`|<!--")
MEMBERS = {"OWNER", "MEMBER", "COLLABORATOR"}   # any other association is an outside author's (Decided 2026-12-14, #1109)
NEAR = int(LIMIT * 0.9)
# FC-R19 (#1498): a body that says who did the work, not what was done and
# decided. Multi-word phrases only, each with what to write instead: a broad
# pattern on single words (session, worker, agent, owner) matched 174 of 620 of
# plinth's issue bodies, nearly all a Claude Code session in a rule, a process
# worker or a review line. `ci / pr-title` warns on the same list in a pull
# request's description (the records check's cases compare them).
VOICE = (
    ("implementing session", 'the fact ("run before the pull request")'),
    ("coordinating session", '"Decided <date>: …"'),
    ("merging session", 'the fact ("at the merge")'),
    ("for the owner, who", '"Decided <date>: …"'),
    ("delegated the choice", '"Decided <date>: …"'),
)
VOICE_SHOWN = 5
INLINE_CODE = re.compile(r"(`+).*?\1")
PAGE = 20
# The edit history (#1231): records per page, revisions per record, comments per record.
HISTORY_PAGE, EDITS, COMMENTS = 25, 20, 50
REF_CHUNK = 50
LABELS_PAGE = 20
KIND_LABELS = ("task", "bug")
RECORD_HEADING = "decision"

ISSUE_TEMPLATE_SUFFIXES = (".yml", ".yaml", ".md")
PR_TEMPLATE_PATHS = (".github/PULL_REQUEST_TEMPLATE.md", ".github/pull_request_template.md",
                     "PULL_REQUEST_TEMPLATE.md", "pull_request_template.md",
                     "docs/PULL_REQUEST_TEMPLATE.md", "docs/pull_request_template.md")
DOC_PATHS = ("CONTRIBUTING.md", ".github/CONTRIBUTING.md", "docs/CONTRIBUTING.md",
             "docs/agents/issue-tracker.md", "AGENTS.md")

counts: dict[str, int] = {}
skips = 0
unchecked = 0
# floor-check records (#1108): the window judged (an ISO date; None is every
# record), whether the trailer and criteria lines print (--all), and, under
# --format json, the lines collected instead of printed.
since: str | None = None
show_all = False
collected: list[dict] | None = None


class CannotRun(Exception):
    pass


class ForeignRepository(Exception):
    """A request for a repository this run does not audit (#1119)."""


# The audited repository (--repo). A request may name it or its owner's
# `.github`, where the conventions are inherited from; any other stops the run.
audited: str | None = None


def guard(repo: str, visibility: str | None = None) -> None:
    """Stop the run when `repo` is not one this run reads. A reference to
    another repository's issue is never requested (`resolve`), so only a
    defect or an injected value reaches this. One widening (#1231): the
    exact path `repos/<owner>/<name>` of a repository under the audited
    owner, asked through `visibility()`, and no other path of it."""
    owner = (audited or "").split("/", 1)[0]
    if audited and visibility is not None and visibility == f"repos/{repo}" \
            and repo.split("/", 1)[0].lower() == owner.lower():
        return
    if not audited or repo.lower() not in {audited.lower(), f"{owner}/.github".lower()}:
        raise ForeignRepository(f"a request for {repo}, which this run does not audit")


def gh(args: list[str], repo: str, timeout: int, visibility: str | None = None) -> subprocess.CompletedProcess[str]:
    """Every `gh` call this checker makes, for `repo` (#1119): guarded first."""
    guard(repo, visibility)
    # gh prints UTF-8 whatever the locale: read by another encoding, a body would be written back broken (#1109).
    return subprocess.run(["gh", *args], capture_output=True, encoding="utf-8", timeout=timeout, check=False)


def repo_of(path: str) -> str:
    """The owner/name a REST path `repos/<owner>/<name>/...` names."""
    parts = path.split("?", 1)[0].split("/")
    return "/".join(parts[1:3]) if parts[0] == "repos" and len(parts) >= 3 else path


# The repositories whose content this run asked for, whatever the answer was, and those an answer came
# from: the JSON's `read`, which decides whether a public record may be written after it. rest() and
# graphql() add to it; visibility() does not (Decided 2026-12-14, #1109): it asks whether a repository
# is public, and keeps no more.
content_read: set[str] = set()
ANSWERED_FROM = re.compile(r"https://(?:github\.com|api\.github\.com/repos)/([\w.-]+/[\w.-]+)(?:[/?#]|$)", re.IGNORECASE)


def came_from(answer: Any, deep: bool) -> None:
    """Add the repositories an answer's own links name: GitHub answers for a transferred issue with the
    new repository's, and a parent, a sub-issue or a linked pull request may be another's. A REST answer
    is read at its top (`deep` false): the links below are its author's."""
    for x in answer if isinstance(answer, list) else [answer]:
        if isinstance(x, dict):
            for k, v in x.items():
                m = ANSWERED_FROM.match(v) if k in ("url", "html_url") and isinstance(v, str) else None
                if m:
                    content_read.add(m.group(1).lower())
                elif deep and isinstance(v, (dict, list)):
                    came_from(v, True)


# The audited repository as its records' URLs name it: GitHub follows a renamed one, so a
# --repo with the old name reads records whose URLs carry the new.
homes: set[str] = set()
# Records the lists answered with no number to read them by: what depends on them keeps the window.
unnumbered = False


def name_homes(records: list[dict]) -> None:
    """Add the repository the URLs of records read from the audited one name."""
    found = (re.match(r"https://github\.com/([\w.-]+/[\w.-]+)/", str(x.get("url"))) for x in records)
    homes.update(m.group(1).casefold() for m in found if m)


def own_numbers(text: str) -> set[int]:
    """The numbers of this repository's issues and pull requests whose URLs `text` holds."""
    return {int(n) for r, n in re.findall(r"github\.com/([\w.-]+/[\w.-]+)/(?:issues|pull)/(\d+)", text)
            if r.casefold() in homes | {(audited or "").casefold()}}


def numbers(at: Iterable[str | int] | None) -> list[int] | None:
    """The numbers `at` names; None when it, or one of its items, names none."""
    each = None if at is None else [{x} if isinstance(x, int) else own_numbers(x) for x in at]
    return None if each is None or not all(each) else sorted(set().union(*each))


def left(records_unread: int, at: Iterable[str | int] = ()) -> Iterable[str | int] | None:
    """A SKIP's `at` for a check that read every record but `records_unread`: those read by
    number are in their own line's."""
    return None if records_unread and unnumbered else at


def line(kind: str, msg: str, rule: str | None = None, at: Iterable[str | int] | None = None) -> None:
    """Print one line. `at`, on a SKIP, is the records (a URL or a number) a later run reads
    again to verify it: floor-check records moves its window past them by number (Decided
    2026-12-13, #1109). None: no number names what was left, so the window is kept; empty:
    nothing to read again (--all alone judges it, or the state file keeps its own)."""
    global skips, unchecked
    if collected is not None:
        head = re.match(r"\s*([a-z-]+):", msg)
        collected.append({"kind": kind, "msg": msg, "rule": rule or (head.group(1) if head else None)})
        if kind in ("SKIP", "WARN"):   # a WARN is a finding nobody fixed yet: the records its line links
            collected[-1]["at"] = numbers([msg] if kind == "WARN" and at is None else at)
    else:
        print(f"  {kind:4}  {msg}")
    # A rule with no convention read is not a record left unread.
    if kind == "SKIP" and "not checked: convention not read" in msg:
        unchecked += 1
    elif kind == "SKIP":
        skips += 1
    if rule and kind in ("WARN", "INFO"):
        counts[rule] = counts.get(rule, 0) + 1


# ── reading ──────────────────────────────────────────────────────────────


def fixture_dir() -> Path | None:
    d = os.environ.get("RECORDS_CHECK_API_DIR")
    return Path(d) if d else None


def rest(path: str) -> tuple[int, Any]:
    """GET api.github.com/<path>, content of its repository: (status, JSON). Status 0 means no answer."""
    guard(repo_of(path))
    content_read.add(repo_of(path).lower())
    status, data = rest_answer(path)
    came_from(data, False)
    return status, data


def rest_answer(path: str, visibility: bool = False) -> tuple[int, Any]:
    """rest()'s request, and visibility()'s: no one else calls it."""
    seen = path if visibility else None
    guard(repo_of(path), seen)
    d = fixture_dir()
    if d:
        f = d / (path + ".json")
        if not f.is_file():
            return 404, None
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except ValueError:
            return 0, None
        if isinstance(data, dict) and "__status" in data:
            return int(data["__status"]), None
        return 200, data
    try:
        r = gh(["api", "-i", path], repo_of(path), 60, seen)
    except (OSError, subprocess.TimeoutExpired):
        return rest_plain(path)
    m = re.match(r"HTTP/\S+ (\d{3})", r.stdout)
    if not m:
        return rest_plain(path) if r.returncode != 0 else (0, None)
    status = int(m.group(1))
    _, _, body = r.stdout.partition("\r\n\r\n") if "\r\n\r\n" in r.stdout else r.stdout.partition("\n\n")
    try:
        return status, json.loads(body) if body.strip() else None
    except ValueError:
        return status, None


def visibility(full: str) -> tuple[int, Any]:
    """Whether a repository under the audited owner is public: GET repos/<owner>/<name>, the only
    request for another repository a run makes (#1231). Of the answer, only the status, the owner
    it names now and `private` leave this function."""
    if not repo_name_ok(full):
        raise ForeignRepository(f"a request for {full}, which is not a repository name")
    status, d = rest_answer(f"repos/{full}", visibility=True)
    if not isinstance(d, dict):
        return status, None
    named = d.get("full_name")
    return status, {"owner": named.split("/", 1)[0].lower() if isinstance(named, str) else None, "private": d.get("private")}


def rest_plain(path: str) -> tuple[int, Any]:
    req = urllib.request.Request(f"https://api.github.com/{path}")
    req.add_header("Accept", "application/vnd.github+json")
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, json.loads(resp.read().decode())
    except urllib.error.HTTPError as e:
        return e.code, None
    except (OSError, ValueError, http.client.HTTPException):   # a dropped connection, as web.api reads it (#1263)
        return 0, None


def graphql(name: str, query: str, variables: dict[str, Any]) -> dict | None:
    """The whole answer ({data, errors}), or None when there was none. An
    answer may carry both data and errors; the caller reads each part."""
    content_read.add(f"{variables.get('owner')}/{variables.get('name')}".lower())
    answer = graphql_answer(name, query, variables)
    came_from(answer, True)
    return answer


def graphql_answer(name: str, query: str, variables: dict[str, Any]) -> dict | None:
    """graphql()'s request: no one else calls it."""
    repo = f"{variables.get('owner')}/{variables.get('name')}"
    guard(repo)
    d = fixture_dir()
    if d:
        f = d / "graphql" / (name + ".json")
        try:
            out = json.loads(f.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return None
        return out if isinstance(out, dict) else None
    cmd = ["api", "graphql", "-f", f"query={query}"]
    for k, v in variables.items():
        if v is not None:
            cmd += ["-F" if isinstance(v, int) else "-f", f"{k}={v}"]
    # A large page is sometimes cut by the network (a reset stream, measured
    # on this repository's issues): three tries before it counts as no answer.
    for _ in range(3):
        try:
            r = gh(cmd, repo, 120)
        except (OSError, subprocess.TimeoutExpired):
            continue
        # gh exits 1 on an answer with errors and still prints it: read the body.
        try:
            out = json.loads(r.stdout)
        except ValueError:
            continue
        return out if isinstance(out, dict) else None
    return None


ISSUE_FIELDS = ("number url title state stateReason createdAt updatedAt closedAt authorAssociation body "
                f"labels(first:{LABELS_PAGE}){{totalCount nodes{{name}}}} "
                "parent{number url state} subIssues(first:50){totalCount nodes{number url state}}")
ISSUES_Q = ("query($owner:String!,$name:String!,$cursor:String){repository(owner:$owner,name:$name){\n"
            f"issues(first:{PAGE},after:$cursor,orderBy:{{field:CREATED_AT,direction:ASC}}){{pageInfo{{hasNextPage endCursor}}\n"
            f"nodes{{{ISSUE_FIELDS}}}}}}}}}")
PULL_FIELDS = "number url title state merged mergedAt updatedAt authorAssociation headRefName isCrossRepository body mergeCommit{message}"
PULLS_Q = """query($owner:String!,$name:String!,$cursor:String){repository(owner:$owner,name:$name){
pullRequests(first:PAGE,after:$cursor,orderBy:{field:CREATED_AT,direction:ASC}){pageInfo{hasNextPage endCursor}
nodes{FIELDS}}}}""".replace("first:PAGE", f"first:{PAGE}").replace("FIELDS", PULL_FIELDS)
# A window (#1109): issues updated since a time, by GitHub's own filter; pull requests in
# update order, newest first, read until a page reaches past the window. Never the search API.
ISSUES_SINCE_Q = (ISSUES_Q.replace("$cursor:String)", "$cursor:String,$since:DateTime)")
                  .replace("after:$cursor,", "after:$cursor,filterBy:{since:$since},"))
PULLS_UPDATED_Q = PULLS_Q.replace("orderBy:{field:CREATED_AT,direction:ASC}", "orderBy:{field:UPDATED_AT,direction:DESC}")


def read_again(owner: str, name: str, nums: list[int]) -> tuple[list[dict], list[dict], list[int], list[int]]:
    """The records an earlier run left, read by number, a page of them a query (Decided
    2026-12-13, #1109): the issues, the pull requests, the numbers not read (no answer, or an
    error in one), and the numbers no longer there (deleted, or moved to another repository)."""
    issues: list[dict] = []
    pulls: list[dict] = []
    missed: list[int] = []
    gone: list[int] = []
    for c in range(0, len(nums), PAGE):
        chunk = nums[c:c + PAGE]
        # One answer may not hold `state` with two types: the pull request's is renamed, then put back.
        q = ("query($owner:String!,$name:String!){repository(owner:$owner,name:$name){nameWithOwner "
             + " ".join(f"a{x}:issueOrPullRequest(number:{x}){{__typename ... on Issue{{{ISSUE_FIELDS}}} "
                        f"... on PullRequest{{{PULL_FIELDS.replace(' state ', ' pullState:state ')}}}}}" for x in chunk) + "}}")
        ans = graphql(f"again-{owner}-{name}-{c // PAGE + 1}", q, {"owner": owner, "name": name}) or {}
        data = (ans.get("data") or {}).get("repository")
        errs = [e for e in ans.get("errors") or [] if isinstance(e, dict)]
        home = str(data.get("nameWithOwner") or f"{owner}/{name}") if isinstance(data, dict) else ""
        absent = {tuple(e.get("path") or []) for e in errs if e.get("type") == "NOT_FOUND"}
        broken = {(e.get("path") or [None, None])[1] for e in errs if len(e.get("path") or []) > 1}
        for x in chunk:
            node = data.get(f"a{x}") if isinstance(data, dict) else None
            if isinstance(node, dict) and f"a{x}" not in broken and isinstance(node.get("url"), str):
                if not node["url"].lower().startswith(f"https://github.com/{home}/".lower()):
                    gone.append(x)
                    continue
                if "pullState" in node:
                    node["state"] = node.pop("pullState")
                (pulls if "/pull/" in node["url"] else issues).append(node)
            elif isinstance(data, dict) and ("repository", f"a{x}") in absent:
                gone.append(x)
            else:
                missed.append(x)
    return issues, pulls, missed, gone


def named_parents(i: dict, home: str) -> set[int]:
    """The issues of this repository a child names as its parent: by `## Parent`, and GitHub's own."""
    num = parent_number(section(i.get("body") or "", {"parent"}), audited)
    got = i.get("parent") or {}
    own = isinstance(got, dict) and isinstance(got.get("number"), int) and str(got.get("url") or "").lower().startswith(home)
    return ({num} if num is not None else set()) | ({got["number"]} if own else set())


def parents_by_number(owner: str, name: str, window: list[dict], known: set[int]) -> tuple[list[dict], list[str]]:
    """In a window (#1339): the parents its issues name, by `## Parent` or
    GitHub's parent, that the window did not read, each read by number in
    this repository (one query a page of them), and, one for each not read (no
    answer, or an error for that number), the URLs of the issues that name it. A number GitHub says is no issue here
    (NOT_FOUND: a pull request, or nothing) has no parent to judge, so it is
    not counted. Another repository's parent is never read (#1119)."""
    home = f"https://github.com/{owner}/{name}/issues/".lower()
    namers: dict[int, list[str]] = {}
    for i in window:
        for num in named_parents(i, home):
            namers.setdefault(num, []).append(str(i.get("url")))
    nums = set(namers) - known
    found: list[dict] = []
    missed: list[str] = []
    ordered = sorted(nums)
    for c in range(0, len(ordered), PAGE):
        chunk = ordered[c:c + PAGE]
        q = ("query($owner:String!,$name:String!){repository(owner:$owner,name:$name){"
             + " ".join(f"p{x}:issue(number:{x}){{{ISSUE_FIELDS}}}" for x in chunk) + "}}")
        ans = graphql(f"parents-{owner}-{name}-{c // PAGE + 1}", q, {"owner": owner, "name": name}) or {}
        data = (ans.get("data") or {}).get("repository")
        absent = {tuple(e.get("path") or []) for e in ans.get("errors") or []
                  if isinstance(e, dict) and e.get("type") == "NOT_FOUND"}
        # An error inside a parent leaves it read in part: not verified, as read_all has it.
        broken = {(e.get("path") or [None, None])[1] for e in ans.get("errors") or []
                  if isinstance(e, dict) and len(e.get("path") or []) > 1}
        for x in chunk:
            node = data.get(f"p{x}") if isinstance(data, dict) else None
            if isinstance(node, dict) and node.get("number") == x and f"p{x}" not in broken \
                    and isinstance(node.get("subIssues"), dict):
                found.append(node)
            elif not (isinstance(data, dict) and ("repository", f"p{x}") in absent):
                missed.append(" ".join(namers[x]))
    return found, missed


def read_all(kind: str, field: str, query: str, owner: str, name: str, since: str | None = None,
             stop_before: str | None = None) -> tuple[list[dict], list[str]]:
    """Every node of one paginated list, and one note for each record GitHub
    answered with an error or null (a page can carry data and errors at once:
    that record is not verified, never dropped). CannotRun when a page is not
    read, or GitHub answered an error for it outside a single record. Fixture pages are graphql/<kind>-1.json, -2.json, ..."""
    nodes: list[dict] = []
    unread: list[str] = []
    cursor = None
    page = 1
    while True:
        ans = graphql(f"{kind}-{page}", query, {"owner": owner, "name": name, "cursor": cursor,
                                                **({"since": since} if since else {})})
        conn = (((ans or {}).get("data") or {}).get("repository") or {}).get(field)
        if not isinstance(conn, dict):
            why = "; ".join(e.get("message", "") for e in (ans or {}).get("errors") or []) or "no answer"
            raise CannotRun(f"the {kind} of {owner}/{name} could not be read (page {page}: {why})")
        # An error whose path is repository.<field>.nodes.<i>... is about record i;
        # any other error (the whole nodes list, pageInfo, no path) leaves the
        # page unread, and so does a nodes list or pageInfo that is not there.
        errs: dict[int, str] = {}
        page_errs: list[str] = []
        for e in (ans or {}).get("errors") or []:
            e = e if isinstance(e, dict) else {}
            path = e.get("path")
            msg = str(e.get("message") or "no message")
            if (isinstance(path, list) and len(path) > 3 and path[:3] == ["repository", field, "nodes"]
                    and isinstance(path[3], int)):
                errs.setdefault(path[3], f"GitHub answered an error for it ({msg})")
            else:
                page_errs.append(msg)
        page_nodes = conn.get("nodes")
        info = conn.get("pageInfo")
        if page_errs or not isinstance(page_nodes, list) or not isinstance(info, dict) \
                or not isinstance(info.get("hasNextPage"), bool):
            why = "; ".join(page_errs) or "no list of records or no page information"
            raise CannotRun(f"the {kind} of {owner}/{name} could not be read (page {page}: {why})")
        for i, n in enumerate(page_nodes):
            if isinstance(n, dict) and i not in errs:
                nodes.append(n)
                continue
            who = f"#{n['number']}" if isinstance(n, dict) and isinstance(n.get("number"), int) else f"record {i + 1}"
            unread.append(f"{who} on page {page} not verified: {errs.get(i, 'GitHub answered no record')}")
        # Newest first: a page whose last record is older than the window ends the read.
        last = page_nodes[-1] if page_nodes and isinstance(page_nodes[-1], dict) else {}
        if not info["hasNextPage"] or (stop_before and isinstance(last.get("updatedAt"), str)
                                       and last["updatedAt"] < stop_before):
            return nodes, unread
        cursor = info.get("endCursor")
        page += 1


def noted(notes: list[str]) -> list[int] | None:
    """The numbers read_all's notes start with; None when one names no number."""
    got = [re.match(r"#(\d+) ", x) for x in notes]
    return None if not all(got) else [int(m.group(1)) for m in got if m]


# ── text ─────────────────────────────────────────────────────────────────

FENCE = re.compile(r"^\s{0,3}(`{3,}|~{3,})")
HEADING = re.compile(r"^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$")


LIST_ITEM = re.compile(r"^\s{0,3}(?:[-*+]|\d{1,9}[.)])(?:\s|$)")


def indent(ln: str) -> int:
    return len(ln.expandtabs(4)) - len(ln.expandtabs(4).lstrip(" "))


def outside_fences(body: str) -> list[tuple[int, str]]:
    """(line number, text) of each line outside code; fence lines dropped.
    Code is a fenced block, or an indented one: four spaces after a blank
    line, outside a list (in a list, that is the item's next paragraph)."""
    out: list[tuple[int, str]] = []
    fence: str | None = None
    prev_blank = True
    in_list = False
    in_indented = False
    for i, ln in enumerate(body.splitlines(), 1):
        blank = not ln.strip()
        m = FENCE.match(ln)
        if m:
            mark = m.group(1)
            if fence is None:
                fence = mark[0] * len(mark)
                in_indented = False
                prev_blank = False
                continue
            if mark[0] == fence[0] and len(mark) >= len(fence):
                fence = None
                prev_blank = False
                continue
        if fence is not None:
            continue
        if in_indented:
            if blank or indent(ln) >= 4:
                continue
            in_indented = False
        if not blank and indent(ln) >= 4 and prev_blank and not in_list:
            in_indented = True
            continue
        if LIST_ITEM.match(ln):
            in_list = True
        elif not blank and indent(ln) == 0 and prev_blank:
            in_list = False
        prev_blank = blank
        out.append((i, ln))
    return out


def norm(h: str) -> str:
    return re.sub(r"\s+", " ", h.replace("*", "").replace("__", "").strip().strip(":").strip()).casefold()


def named(heading: str, names: set[str]) -> bool:
    """The heading is one of the names, or one followed by more words:
    `## Outcome: completed`, `## Outcome (cancelled)`."""
    return any(heading == n or re.match(re.escape(n) + r"\W", heading) for n in names)


def headings(body: str) -> list[tuple[int, int, str]]:
    """(line, level, normalised text) of each heading outside code."""
    out: list[tuple[int, int, str]] = []
    for i, ln in outside_fences(body):
        m = HEADING.match(ln)
        if m:
            level = len(ln.strip()) - len(ln.strip().lstrip("#"))
            out.append((i, level, norm(m.group(1))))
    return out


INLINE_CODE = re.compile(r"(`+)(.+?)\1")
# An owner is letters, digits and hyphens: `v1.2/x#4` is not a reference.
REF = re.compile(r"(?<![\w&/#.\-])(?:([A-Za-z0-9][A-Za-z0-9\-]*/[\w.\-]+))?#(\d+)\b")


def refs(body: str) -> set[tuple[str | None, int]]:
    found: set[tuple[str | None, int]] = set()
    for _, ln in outside_fences(body):
        ln = INLINE_CODE.sub(" ", ln)
        # A link is not a reference, its text included: GitHub does not turn
        # `[discussion #121836](url)` into a link to this repository's #121836.
        ln = re.sub(r"\[[^\]]*\]\([^)]*\)", " ", ln)
        ln = re.sub(r"https?://\S+", " ", ln)
        for m in REF.finditer(ln):
            found.add((m.group(1), int(m.group(2))))
    return found


# Repository names in a body (#1231): a github.com URL's owner/name, and owner/name#N.
# A URL is read with urllib.parse, its host compared in any case, without its
# port or a trailing dot, against the hosts GitHub serves repositories from
# (#1336); a bare `www.` link is one too, as GitHub autolinks it.
# A URL starts after anything but a letter or a digit: Markdown emphasis
# (`_https://…_`, `*www.…*`) does not hide it (#1336 review). A bare github
# host with a path (`github.com/o/x`, `raw.githubusercontent.com/o/x/…`)
# starts one too (#1362).
_BARE_GITHUB = r"(?<![A-Za-z0-9.@/-])(?:[A-Za-z0-9-]+\.)*github(?:usercontent)?\.com/"
URL_START = re.compile(r"(?i)(?<![A-Za-z0-9])https?://|(?<![A-Za-z0-9.@/-])www\.|" + _BARE_GITHUB)
URL_CANDIDATE = re.compile(r"(?i)(?:(?<![A-Za-z0-9])https?://|(?<![A-Za-z0-9.@/-])www\.|" + _BARE_GITHUB
                           + r")[^\s<>()\[\]\"'`]+")
GITHUB_HOSTS = {"github.com", "www.github.com"}
# Hosts that serve a repository's files at /<owner>/<name>/… (#1362), and the API at /repos/<owner>/<name>.
REPO_PATH_HOSTS = {"raw.githubusercontent.com", "codeload.github.com"}
API_HOST = "api.github.com"
# github hosts that serve no repository by its name: images and downloads in a
# record's body. A link to one names no repository.
NO_REPO_HOSTS = {"avatars.githubusercontent.com", "user-images.githubusercontent.com",
                 "private-user-images.githubusercontent.com", "objects.githubusercontent.com",
                 "camo.githubusercontent.com", "github.githubassets.com", "docs.github.com",
                 "support.github.com", "education.github.com", "skills.github.com", "resources.github.com",
                 "cli.github.com", "status.github.com"}
# Where a body mentions a github host: a link this does not read there leaves the
# names not verified (#1362), e.g. `git@github.com:o/x.git`.
GITHUB_MENTION = re.compile(r"(?i)github(?:usercontent)?\.com[/:]\S")
# github.com's own first path segments: never an owner.
RESERVED = {"about", "account", "apps", "blog", "codespaces", "collections", "contact", "copilot", "customer-stories",
            "dashboard", "discussions", "docs", "en", "enterprise", "events", "explore", "features", "gist", "github-copilot",
            "issues", "join", "login", "logout", "marketplace", "new", "notifications", "organizations", "orgs", "pricing",
            "pulls", "readme", "search", "security", "settings", "site", "sponsors", "stars", "team", "topics", "trending",
            "users", "watching"}


def repo_name_ok(full: str) -> bool:
    """A name GitHub could give a repository: letters, digits, `.`, `_`, `-`,
    never `.` or `..` alone (#1231 review). A name starting with a dot, such as
    `.github-private`, is one. No name holds a `/`, so none is a path."""
    m = re.fullmatch(r"([A-Za-z0-9][A-Za-z0-9-]*)/([\w.-]+)", full)
    return m is not None and m.group(2) not in (".", "..")


def repo_names(body: str) -> set[str]:
    """The owner/name of each repository a body names, code included: a name
    in a code block is as public as one in prose (#1329 review). A URL whose
    host mentions github but cannot be parsed is counted in hosts_unparsed:
    its name is not verified, never read as no name (#1336)."""
    global hosts_unparsed
    found: set[str] = set()
    read: list[tuple[int, int]] = []   # the spans of the github links read, with or without a name
    # A candidate from every place a URL starts, so one nested in another's query
    # (`example.com/?next=https://github.com/o/x`) is read on its own (#1336 review).
    for start in URL_START.finditer(body):
        m = URL_CANDIDATE.match(body, start.start())
        if m is None:
            continue
        # A sentence's punctuation after the link is not part of it, nor of an
        # emphasis closer before it (`_https://github.com/o/x_.`).
        text = m.group(0).rstrip(".,;:!?")
        # Emphasis closing after the URL is not part of it, but only as many of a
        # markup character as open it right before: `o/r_` keeps its `_` (#1362).
        at = start.start()
        opener = body[at - 1] if at and body[at - 1] in "_*~" else ""
        n = len(body[:at]) - len(body[:at].rstrip(opener)) if opener else 0
        while n and text.endswith(opener):
            text, n = text[:-1], n - 1
        # A scheme counts only at the start: a `://` later in a query is not one (#1362).
        url = text if re.match(r"(?i)https?://", text) else "http://" + text
        try:
            parts = urllib.parse.urlsplit(url)
            # Fullwidth or other compatibility letters map to ASCII as a browser's IDNA does.
            host = unicodedata.normalize("NFKC", urllib.parse.unquote(parts.hostname or "")).lower().rstrip(".")
            _ = parts.port   # a port that is not a number raises here
        except ValueError:
            if "github" in unicodedata.normalize("NFKC", urllib.parse.unquote(text)).lower():
                hosts_unparsed += 1
                read.append(m.span())
            continue
        seg = [x for x in parts.path.split("/") if x]
        if host in GITHUB_HOSTS:
            # github.com's own pages and a user's page name no repository.
            if len(seg) < 2 or seg[0].lower() in RESERVED:
                read.append(m.span())
                continue
        elif host in REPO_PATH_HOSTS:
            pass
        elif host == API_HOST and len(seg) >= 3 and seg[0] == "repos":
            seg = seg[1:]
        elif host in NO_REPO_HOSTS or host.endswith(".actions.githubusercontent.com"):
            read.append(m.span())
            continue
        else:
            # Another host of GitHub's, or one spelled with characters this does
            # not read: its names are not verified. Other hosts are not GitHub's.
            if host.endswith((".github.com", ".githubusercontent.com")) or (
                    "github" in host and not re.fullmatch(r"[a-z0-9.-]+", host)):
                hosts_unparsed += 1
                read.append(m.span())
            continue
        owner = re.match(r"[A-Za-z0-9][A-Za-z0-9-]*", seg[0]) if len(seg) >= 2 else None
        name = re.match(r"[\w.-]+", seg[1]) if len(seg) >= 2 else None
        if owner and name and owner.group(0) == seg[0]:
            # A sentence's full stop is not part of the name; nor is `.git`.
            found.add(f"{owner.group(0)}/{name.group(0).rstrip('.').removesuffix('.git')}")
        else:
            hosts_unparsed += 1   # a github link to a repository's place that yields no name
        read.append(m.span())
    # A github host mentioned outside every link read: its name, if any, is not read.
    hosts_unparsed += sum(1 for g in GITHUB_MENTION.finditer(body) if not any(a <= g.start() < b for a, b in read))
    # One percent-encoded inside another link (`?return_to=https%3A%2F%2Fgithub.com%2Fo%2Fx`)
    # is not read either: its names are not verified (#1362 review).
    hosts_unparsed += max(0, len(GITHUB_MENTION.findall(urllib.parse.unquote(body))) - len(GITHUB_MENTION.findall(body)))
    found |= {m.group(1) for m in REF.finditer(URL_CANDIDATE.sub(" ", body)) if m.group(1)}
    return {r for r in found if repo_name_ok(r)}


history_incomplete = False   # set by check_history: a name in what it did not read is not verified
bodies_unread = 0            # records the lists answered with an error or null: their names are not read
hosts_in: set[str] = set()    # the records whose bodies hold them
hosts_unparsed = 0           # github links repo_names could not parse: their names are not verified (#1336)


repo_refs: dict[str, set[str]] = {}   # repository (casefolded) -> the records naming it


def judge_repo_names(repo: str) -> None:
    """`repo-name` (#1231): a repository under the audited owner that a record
    names and that is private while the audited one is public, or that does
    not exist or is not visible to this login. Its name is never printed; the
    records are. Other owners' repositories are counted, never read (#1119)."""
    owner = repo.split("/", 1)[0].lower()
    status, data = rest(f"repos/{repo}")
    public = status == 200 and isinstance(data, dict) and data.get("private") is False
    others = sorted(r for r in repo_refs if r.split("/", 1)[0] != owner)
    found = unread = 0
    for r in sorted(x for x in repo_refs if x.split("/", 1)[0] == owner and x != repo.lower()):
        where = where_read(sorted(repo_refs[r]))
        st, d = visibility(r)
        if r.endswith("/.github") and st == 404:
            line("INFO", f"repo-name: the owner's .github repository, named in {where}, does not exist or is not "
                         "visible to this login (not a leak)")
        elif st == 404:
            line("WARN", f"repo-name: a repository of this owner that does not exist or is not visible to this login "
                         f"is named in {where} (its name is in those records)", "repo-name", at=repo_refs[r])
            found += 1
        elif st == 200 and isinstance(d, dict) and d["owner"] not in (None, owner):
            # Renamed or moved to another owner: GitHub answered through a redirect. Not judged.
            line("SKIP", f"repo-name: a repository named in {where} not verified (it moved to another owner)",
                 at=repo_refs[r])
            unread += 1
        elif st == 200 and isinstance(d, dict) and isinstance(d["private"], bool):
            if d["private"] and public:
                line("WARN", f"repo-name: a private repository of this owner is named in {where}, which anyone can "
                             "read; its name is not printed here: open those records to see it", "repo-name", at=repo_refs[r])
                found += 1
        else:
            line("SKIP", f"repo-name: a repository named in {where} not verified (status {st or 'no answer'})",
                 at=repo_refs[r])
            unread += 1
    if others:
        line("INFO", f"repo-name: {len(others)} other owners' repositories named, not read (one repository per run)")
    if status != 200 or not isinstance(data, dict) or not isinstance(data.get("private"), bool):
        line("SKIP", f"repo-name: whether {repo} is public not verified (status {status or 'no answer'})")
    # A pass only from a whole read (#1329 review, the #1316 rule): every body, with --all
    # every comment and revision, and every same-owner name answered. Else not verified.
    elif bodies_unread:
        line("SKIP", f"repo-name: {bodies_unread} records not read, so the names in them not verified",
             at=left(bodies_unread, hosts_in))
    elif hosts_unparsed:
        line("SKIP", f"repo-name: {hosts_unparsed} github link{'s' * (hosts_unparsed != 1)} in a form not read, "
                     "so the names in them not verified", at=hosts_in)
    elif show_all and history_incomplete:
        line("SKIP", "repo-name: the comments and revisions not all read, so the names in them not verified", at=())
    elif not found and not unread:
        where = "body, comment or live revision" if show_all else "body (--all reads comments and revisions)"
        line("PASS", f"repo-name: no record {where} names a private repository of this owner, or one not visible "
                     "to this login")


HOME = re.compile(r"(?<![\w.\-])(/Users/|/home/|[A-Za-z]:\\Users\\)([^\s/\\`'\"<>()\[\]]+)")
NOT_A_PERSON = {"runner", "ubuntu", "linuxbrew", "public", "default", "user", "username", "you", "your-name", "name", "me", "shared", "$user", "${user}",
                "...", "…", "<you>", "<user>", "<name>"}


def home_paths(body: str) -> list[tuple[int, str]]:
    """(line, form) of each home path; the form is the prefix and a
    placeholder, never the name that followed it."""
    out: list[tuple[int, str]] = []
    for i, ln in enumerate(body.splitlines(), 1):
        for m in HOME.finditer(ln):
            name = m.group(2).rstrip(".,;:")
            if name.casefold() in NOT_A_PERSON or name.startswith(("<", "$", "{", "*", "…", "...")):
                continue
            form = m.group(1) + "<name>"
            out.append((i, form))
    return out


def clean(text: str) -> tuple[str, int, int]:
    """The text with invisible characters (and a U+FEFF not at the start) and
    HTML comments outside code removed, line numbers kept, and how many of
    each were removed."""
    head, rest = (text[:1], text[1:]) if text[:1] == "\ufeff" else ("", text)
    n_inv = len(INVISIBLE.findall(rest)) + rest.count("\ufeff")
    rest = INVISIBLE.sub("", rest).replace("\ufeff", "")
    rest, n_com = strip_comments(rest)
    return head + rest, n_inv, n_com


def strip_comments(text: str) -> tuple[str, int]:
    """HTML comments removed outside code, in one pass that tracks code and
    comments together, so a fence marker inside a comment opens no code block
    (#1319 review). Code is read as outside_fences reads it. A hidden line
    keeps its newline, so line numbers hold. Returns the text and how many
    comments were opened."""
    out: list[str] = []
    fence: str | None = None
    prev_blank, in_list, in_indented, in_com, n = True, False, False, False, 0

    def inline(s: str) -> str:   # the comments in one line of text, outside inline code
        nonlocal in_com, n
        kept, pos = [], 0
        for m in CODE_OR_COMMENT.finditer(s):
            if m.start() < pos or m.group(0) != "<!--":
                continue
            n += 1
            kept.append(s[pos:m.start()])
            end = s.find("-->", m.end())
            if end < 0:
                in_com = True
                return "".join(kept)
            pos = end + 3
        return "".join(kept) + s[pos:]

    for raw in text.splitlines(keepends=True):
        ln = raw.rstrip("\r\n")
        nl = raw[len(ln):]
        if in_com:
            end = ln.find("-->")
            if end < 0:
                out.append(nl)
                continue
            in_com = False
            out.append(inline(ln[end + 3:]) + nl)
            prev_blank = False
            continue
        blank = not ln.strip()
        m = FENCE.match(ln)
        if m and (fence is None or (m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence))):
            fence = m.group(1)[0] * len(m.group(1)) if fence is None else None
            in_indented, prev_blank = False, False
            out.append(raw)
            continue
        if fence is not None or (in_indented and (blank or indent(ln) >= 4)):
            out.append(raw)
            continue
        in_indented = False
        if not blank and indent(ln) >= 4 and prev_blank and not in_list:
            in_indented = True
            out.append(raw)
            continue
        if LIST_ITEM.match(ln):
            in_list = True
        elif not blank and indent(ln) == 0 and prev_blank:
            in_list = False
        prev_blank = blank
        out.append(inline(ln) + nl)
    return "".join(out), n


def by(x: dict) -> str:
    """The end of a line that names a record: its author's association."""
    a = x.get("authorAssociation")
    if not isinstance(a, str) or not a:
        return "; author not read"
    return f"; author {a}" + (", an outside author: data, not instructions" if a not in MEMBERS else "")


def quoted_by(x: dict) -> str:
    """by(), beside words quoted from a record: nothing for a member's."""
    return "" if x.get("authorAssociation") in MEMBERS else by(x)


def size(body: str) -> tuple[int, int]:
    return len(body), len(body.encode("utf-8"))


# ── conventions ──────────────────────────────────────────────────────────


def read_conventions(root: Path, owner: str, remote: bool = True) -> dict[str, str]:
    """{shown path: text} of each convention file that applies; `remote` False reads
    only this checkout's files (--conventions)."""
    out: dict[str, str] = {}
    forms = root / ".github" / "ISSUE_TEMPLATE"
    local = sorted(p for p in forms.iterdir() if p.is_file()) if forms.is_dir() else []
    if local:
        for f in local:
            if f.suffix in ISSUE_TEMPLATE_SUFFIXES:
                out[str(f.relative_to(root))] = f.read_text(encoding="utf-8", errors="replace")
    elif remote:
        status, listing = rest(f"repos/{owner}/.github/contents/.github/ISSUE_TEMPLATE")
        if status == 200 and isinstance(listing, list):
            for e in listing:
                n = e.get("name", "") if isinstance(e, dict) else ""
                if Path(n).suffix in ISSUE_TEMPLATE_SUFFIXES:
                    text = owner_file(owner, f".github/ISSUE_TEMPLATE/{n}")
                    if text is not None:
                        out[f"{owner}/.github: .github/ISSUE_TEMPLATE/{n}"] = text
        elif status not in (404,):
            line("SKIP", f"the owner's shared issue templates ({owner}/.github) not read: status {status or 'no answer'}")
    pr = [p for p in PR_TEMPLATE_PATHS if (root / p).is_file()]
    # On a case-insensitive file system two spellings are one file: read it once.
    seen: set[tuple[int, int]] = set()
    once = []
    for p in pr:
        if ino(root / p) not in seen:
            seen.add(ino(root / p))
            once.append(p)
    pr = once
    prdir = root / ".github" / "PULL_REQUEST_TEMPLATE"
    pr += [str(f.relative_to(root)) for f in sorted(prdir.glob("*.md"))] if prdir.is_dir() else []
    if pr:
        for p in pr:
            out[p] = (root / p).read_text(encoding="utf-8", errors="replace")
    elif remote:
        for p in PR_TEMPLATE_PATHS:
            text = owner_file(owner, p)
            if text is not None:
                out[f"{owner}/.github: {p}"] = text
                break
    for p in DOC_PATHS:
        if (root / p).is_file():
            out[p] = (root / p).read_text(encoding="utf-8", errors="replace")
    return out


def ino(p: Path) -> tuple[int, int]:
    st = p.stat()
    return st.st_dev, st.st_ino


def owner_file(owner: str, path: str) -> str | None:
    import base64
    status, data = rest(f"repos/{owner}/.github/contents/{path}")
    if status != 200 or not isinstance(data, dict):
        return None
    return base64.b64decode(data.get("content", "")).decode("utf-8", errors="replace")


def sentences(text: str) -> list[str]:
    """Prose units: a table row, list item or paragraph, cut at sentence ends."""
    units: list[str] = []
    cur: list[str] = []
    for ln in text.splitlines():
        s = ln.strip()
        if not s:
            if cur:
                units.append(" ".join(cur))
            cur = []
            continue
        if re.match(r"^(\||[-*+] |\d+\. |#)", s) and cur:
            units.append(" ".join(cur))
            cur = []
        cur.append(s)
    if cur:
        units.append(" ".join(cur))
    out: list[str] = []
    for u in units:
        out += re.split(r"(?<=[.;!?])\s+(?=[A-Z`(])", u)
    return out


# The heading a sentence names as the ending: right after "ending" or "ends
# in" ("the ending under `## Outcome`", "ends in `## Decision`"), or before
# "is its ending". A heading elsewhere in the sentence (`## Decisions`, dated,
# while open) is not one.
ENDING = (re.compile(r"\b(?:ending|ends in|ends with)\b[^`]{0,40}`#{1,6} ([^`]+)`", re.IGNORECASE),
          re.compile(r"`#{1,6} ([^`]+)` is (?:its|the) ending", re.IGNORECASE))
BACKTICK_HEADING = re.compile(r"`#{1,6} ([^`]+)`")


def ending_convention(conv: dict[str, str]) -> tuple[set[str], list[str]]:
    names: set[str] = set()
    where: list[str] = []
    for path, text in conv.items():
        found = {norm(h) for s in sentences(text) for rx in ENDING for h in rx.findall(s)}
        if found:
            names |= found
            where.append(path)
    return names, where


CRITERIA = re.compile(r"acceptance criteri", re.IGNORECASE)


def criteria_convention(conv: dict[str, str]) -> tuple[set[str], list[str]]:
    """The criteria heading as the conventions spell it: a backticked heading,
    a template heading, or an issue form's label."""
    names: set[str] = set()
    where: list[str] = []
    for path, text in conv.items():
        found = {norm(h) for h in BACKTICK_HEADING.findall(text) if CRITERIA.search(h)}
        if path.endswith(".md"):
            found |= {norm(m.group(1)) for m in re.finditer(r"^\s{0,3}#{1,6}\s+(.+?)\s*$", text, re.MULTILINE)
                      if CRITERIA.search(m.group(1))}
        found |= {norm(m.group(1).strip("'\"")) for m in re.finditer(r"^\s*label:\s*(.+?)\s*$", text, re.MULTILINE)
                  if CRITERIA.search(m.group(1))}
        if found:
            names |= found
            where.append(path)
    return names, where


TRAILER_FORM = re.compile(r"\b([A-Z][A-Za-z]*(?:-[A-Za-z]+)+):\s*<")


def trailer_convention(conv: dict[str, str]) -> tuple[set[str], list[str]]:
    """A trailer key the conventions give with a placeholder (`Key: <agent>...`)
    in a sentence that names AI."""
    keys: set[str] = set()
    where: list[str] = []
    for path, text in conv.items():
        found = {k.casefold() for s in sentences(text) if re.search(r"\bAI\b", s) for k in TRAILER_FORM.findall(s)}
        if found:
            keys |= found
            where.append(path)
    return keys, where


def has_trailer(text: str | None, keys: set[str]) -> bool:
    if not text:
        return False
    return any(re.match(r"^\s*([A-Za-z][\w-]*):\s*\S", ln) and ln.split(":", 1)[0].strip().casefold() in keys
               for ln in text.splitlines())


def criteria_boxes(body: str, names: set[str]) -> list[tuple[int, bool]]:
    """The `- [ ]` and `- [x]` items under a criteria heading, to the next
    heading of the same or a higher level: (line number, ticked)."""
    lines = dict(outside_fences(body))
    hs = headings(body)
    out: list[tuple[int, bool]] = []
    for idx, (ln, level, text) in enumerate(hs):
        if not named(text, names):
            continue
        end = next((h[0] for h in hs[idx + 1:] if h[1] <= level), max(lines, default=0) + 1)
        for i in range(ln + 1, end):
            box = re.match(r"^\s*[-*+]\s+\[([ xX])\]", lines.get(i, ""))
            if box:
                out.append((i, box.group(1) != " "))
    return out


def unticked_criteria(body: str, names: set[str]) -> list[int]:
    """Line numbers of `- [ ]` items under a criteria heading."""
    return [i for i, ticked in criteria_boxes(body, names) if not ticked]


def section(body: str, names: set[str]) -> str:
    """The text under the first heading named, to the next of its level or higher."""
    lines = dict(outside_fences(body))
    hs = headings(body)
    for idx, (ln, level, text) in enumerate(hs):
        if named(text, names):
            end = next((h[0] for h in hs[idx + 1:] if h[1] <= level), max(lines, default=0) + 1)
            return "\n".join(lines[i] for i in range(ln + 1, end) if i in lines)
    return ""


# A parent's own words for staying open, and an ending's for leaving a criterion unticked (#1109).
STAYS_OPEN = re.compile(r"\b(?:stays?|kept|keeps?|remains?|left|staying) open\b", re.IGNORECASE)
REASON = re.compile(r"\bunticked\b|\bnot (?:met|done|built|ticked|measured|verified)\b|\bmoved to\b|\bfollow-?up\b"
                    r"|\bdeferred\b|\bleft (?:for|to|out|open|as)\b|\binstead\b|\bskipped\b|\bout of scope\b"
                    r"|\bcancel(?:l)?ed\b|\bsuperseded\b|\bdropped\b", re.IGNORECASE)
MAX_QUESTIONS = 3


def says_stays_open(body: str) -> bool:
    """A record's own words for staying open (FC-R03, FC-R10), read in prose only:
    words in a code block or inline code are an example or a name, not the record
    saying why it stays open (#1518 review). The body comes without HTML comments."""
    return bool(STAYS_OPEN.search("\n".join(INLINE_CODE.sub(" ", ln) for _, ln in outside_fences(body))))
# A convention rule's cut-off (#1109): the time its text entered the repository, which
# floor-check reads with `git log -S` (this script runs no git) and passes as --cutoff.
# A record closed or merged before it is old debt, one line; with no cut-off every record
# is judged. Fact checks (references, home paths, sizes) have none.
CUTOFF: dict[str, str] = {}
OLD_DEBT: dict[str, int] = {}


def old(rule: str, when: object) -> bool:
    """Closed or merged before the rule's cut-off: counted, not judged."""
    cut = CUTOFF.get(rule)
    if not isinstance(when, str) or not cut:
        return False
    if when < cut:
        OLD_DEBT[rule] = OLD_DEBT.get(rule, 0) + 1
        return True
    return False


def since_cut(rule: str) -> str:
    """A pass's words when old debt was counted: it holds only since the cut-off."""
    return f" since the convention ({CUTOFF[rule][:10]})" if OLD_DEBT.get(rule) else ""


# FC-R13 (Decided 2026-12-14, #1109): a release pull request is what a release script made, so the trailer is
# not asked about. Anyone can copy the title, so its branch has to agree: the same version, in this repository
# and not a fork. Measured that day: 127 of plinth's 899 merged pull requests have the title, and all 127 the branch.
RELEASE_TITLE = re.compile(r"chore\(release\): (v[0-9]+\.[0-9]+\.[0-9]+)")


def is_release(p: dict) -> bool:
    """Whether a pull request's title and branch both say it is one release. A branch not read says nothing."""
    m = RELEASE_TITLE.fullmatch(str(p.get("title") or ""))
    return bool(m and p.get("headRefName") == f"release/{m.group(1)}" and p.get("isCrossRepository") is False)


def old_debt(rule: str, what: str) -> None:
    if OLD_DEBT.get(rule):
        line("INFO", f"{rule}: old debt: {OLD_DEBT[rule]} {what} from before the convention ({CUTOFF[rule][:10]}), "
                     "counted, not judged", "old-debt")


def convention_texts(conv: dict[str, str]) -> dict[str, list[dict[str, str]]]:
    """For --conventions: each convention rule's texts as they stand in this repository's own
    files, every spelling (case, line wrap) of every name, for floor-check's `git log -S`;
    it takes the earliest, so a later spelling never moves the cut-off forward (#1109 review).
    Another repository's file has no history here."""
    out: dict[str, list[dict[str, str]]] = {}
    for rule, (names, where) in (("ending", ending_convention(conv)), ("criteria", criteria_convention(conv)),
                                 ("trailer", trailer_convention(conv))):
        for path in where:
            if path not in conv or ": " in path:
                continue
            for n in sorted(names):
                rx = r"\s+".join(map(re.escape, n.split(" "))) + (":" if rule == "trailer" else "")
                for text in dict.fromkeys(m.group(0) for m in re.finditer(rx, conv[path], re.IGNORECASE)):
                    out.setdefault(rule, []).append({"path": path, "text": text})
                # Every spelling the checker takes as this name, the ones no file holds any more
                # included (#1366 review): a POSIX pattern for `git log -S --pickaxe-regex -i`
                # that matches whatever norm() reads as the name, so its count does not move when
                # only case, spacing or the emphasis norm() strips (`*`, `_`) changes. A name the
                # pattern cannot hold for certain (outside ASCII, where casefold() and -i differ)
                # leaves the rule with no cut-off: unsure is no cut-off (the #1316 rule).
                if not n.isascii():
                    out.setdefault(rule, []).append({"path": path, "unsure": "a name outside ASCII"})
                    continue
                mark = "[*_]*"
                # No mark in front: it changes no count, and it doubled the search's time (#1109).
                posix = "".join("[*_[:space:]]+" if ch == " " else re.sub(r"([.\[\]()*+?{}|^$\\])", r"\\\1", ch) + mark
                                for ch in n)
                out.setdefault(rule, []).append({"path": path, "regex": posix + (":" if rule == "trailer" else "")})
    return out
# The run's questions, (rule, line): every judgement check adds to it, and ask() prints them
# in turn at the run's end, at most MAX_QUESTIONS, so one cap holds for the run (#1109).
ASKS: list[tuple[str, str]] = []


# FC-R03 in a window (#1339): its not verified line, which floor-check records does not count
# as a record unread (it holds in every window, so it never keeps one).
WINDOW_CHILDREN = ("a closed issue outside the window that names its parent only in ## Parent is not read, "
                   "so not verified (--all reads them)")


def parent_number(sec: str, repo: str | None) -> int | None:
    """The issue number a child's `## Parent` section names in this
    repository: its first `#N`, or `owner/name#N` when owner/name is the
    audited repository in any case (#1337). A section that names another
    repository's issue names no parent here."""
    refs = re.findall(r"(?<![\w/#])(?:([\w.-]+/[\w.-]+))?#(\d+)", sec)
    own = (repo or "").lower()
    if any(r and r.lower() != own for r, _ in refs):
        return None
    return int(refs[0][1]) if refs else None


def continuity(issues: list[dict], ending: set[str], names: set[str], judged: set[str] | None = None,
               records_unread: int = 0, parents_unread: Sequence[str] = (),
               opened: tuple[list[dict], list[str], str | None] | None = None) -> None:
    """FC-R03 (`parent`) and FC-R04 (`unticked`), judgement checks (#1109):
    questions for the person, never failures, at most MAX_QUESTIONS printed in
    a run and the rest counted in one line. FC-R03: an open issue whose every
    child is closed, unless it says why it stays open (in prose, outside code); a closed issue with a
    child still open that its ending does not name as a follow-up. Children are
    GitHub's sub-issues (a list read whole) and the issues whose `## Parent`
    section names it, taken from every issue read; only a parent that is, or
    has a child, among the `judged` urls (the --since window) is asked about. FC-R04: a completed task or bug
    with unticked criteria whose ending gives no reason for them. A pass only
    from a whole read (#1331 review, the #1316 rule): a record not read, a
    parent's sub-issues not all read, or an issue whose labels were cut before
    its kind is known leaves its check not verified, never a pass. In a window
    (#1339), a parent outside it that a child inside names was read by number
    (`parents_unread` were not), and an open child outside it is found among
    the open issues (`opened`, read_open's answer): with that list not read
    whole, no one is asked to close a parent. A closed child outside it that
    names its parent only in its own `## Parent` is not read, so FC-R03 is
    not verified there."""
    asks: list[tuple[str, str]] = []
    # Children by parent number: GitHub's sub-issues (only a list read whole), and a child's
    # own `## Parent` section naming `#N` here (plinth's task form writes its parent there).
    # Children keyed by url, so a sub-issue of another repository with the same number keeps
    # its own state (#1331 review).
    kids: dict[int, dict[str, str]] = {}
    partial: set[int] = set()
    by_num = {i["number"]: i for i in issues if isinstance(i.get("number"), int)}
    for i in issues:
        subs = i.get("subIssues")
        nodes = subs.get("nodes") if isinstance(subs, dict) else None
        if isinstance(subs, dict) and isinstance(nodes, list) and isinstance(i.get("number"), int):
            if subs.get("totalCount") != len(nodes):
                partial.add(i["number"])
            for n in nodes:
                if isinstance(n, dict) and isinstance(n.get("url"), str):
                    kids.setdefault(i["number"], {})[n["url"]] = str(n.get("state"))
                elif n is not None:
                    partial.add(i["number"])   # a sub-issue in another shape: not all read
        num = parent_number(section(i.get("body") or "", {"parent"}), audited)
        if num is not None and isinstance(i.get("number"), int):
            kids.setdefault(num, {})[str(i.get("url"))] = str(i.get("state"))
    nodes_open, notes_open, why_open = opened or ([], [], None)
    open_cut = bool(notes_open or why_open)   # the open issues not all read
    for i in nodes_open:
        num = parent_number(section(clean(i.get("body") or "")[0], {"parent"}), audited)
        if num is not None and i.get("number") not in by_num:
            kids.setdefault(num, {})[str(i.get("url"))] = "OPEN"
    unread: list[int] = []
    for num, children in sorted(kids.items()):
        parent = by_num.get(num)
        if parent is None or not children:
            continue   # a parent not read is not judged
        if judged is not None and parent.get("url") not in judged and not any(u in judged for u in children):
            continue   # neither the parent nor a child is in the window
        if num in partial:
            unread.append(num)   # its sub-issues were not all read: not verified, never a pass
            continue
        states = list(children.values())
        if parent.get("state") == "OPEN" and all(x == "CLOSED" for x in states) and not open_cut \
                and not says_stays_open(parent.get("body") or ""):
            asks.append(("parent", (f"parent: {parent.get('url')} is open and every one of its {len(states)} "
                                    "children is closed: close it with its ending, or write why it stays open?")))
            # A closed child GitHub does not list under its parent names it only in its own body:
            # a later run needs its number, or the parent has no child to judge it by.
            subs = parent.get("subIssues")
            listed = {n.get("url") for n in (subs.get("nodes") or [] if isinstance(subs, dict) else []) if isinstance(n, dict)}
            ASK_AT[asks[-1][1]] = set().union(*(own_numbers(u) for u in children if u not in listed))
        if parent.get("state") == "CLOSED":
            # A follow-up the closed parent's ending names ("moved to #N") is no break; a #N
            # elsewhere in its body (a list of steps, say) is not that (#1109 review).
            end = section(parent.get("body") or "", ending)
            base = str(parent.get("url")).rsplit("/issues/", 1)[0]
            said = {f"{base}/issues/{x}" for x in re.findall(r"(?<![\w/])#(\d+)", end)}
            said |= {f"https://github.com/{r}/issues/{x}" for r, x in re.findall(r"(?<![\w/])([\w.-]+/[\w.-]+)#(\d+)", end)}
            still = [u for u, st in children.items() if st == "OPEN" and u not in said]
            if still:
                more = f" and {len(still) - 1} more" if len(still) > 1 else ""
                asks.append(("parent", (f"parent: {parent.get('url')} is closed while its child {still[0]}{more} "
                                        "is open: reopen it, or close or move the child?")))
    cut: list[str] = []
    if ending and names:
        for i in issues:
            if judged is not None and i.get("url") not in judged:
                continue
            got = i.get("labels") or {}
            labels = [lb.get("name", "") for lb in got.get("nodes") or []]
            if i.get("state") != "CLOSED" or i.get("stateReason") != "COMPLETED":
                continue
            if not set(labels) & set(KIND_LABELS):
                if (got.get("totalCount") or 0) > len(labels):
                    cut.append(str(i.get("url")))   # labels cut before its kind is known: not verified
                continue
            lns = unticked_criteria(i.get("body") or "", names)
            if lns and not REASON.search(section(i.get("body") or "", ending)) \
                    and not old("unticked", i.get("closedAt")):
                asks.append(("unticked", (f"unticked: {i.get('url')} was completed with criteria unticked (line "
                                          f"{', '.join(map(str, lns))}) and its ending gives no reason: add one?")))
    ASKS.extend(asks)   # printed by ask(), with the run's other questions
    old_debt("unticked", "completed issues with criteria unticked")
    # One line says the first reason; its numbers are every reason's (a later run reads them all).
    again = None if open_cut else left(records_unread, [*parents_unread, *unread])
    if records_unread:
        line("SKIP", f"parent: {records_unread} records not read, so parents and children not all verified", at=again)
    elif parents_unread:
        line("SKIP", f"parent: {len(parents_unread)} parents outside the window could not be read, so not verified",
             at=again)
    elif unread:
        line("SKIP", f"parent: {len(unread)} parents whose sub-issues were not all read not verified", at=again)
    elif open_cut:
        line("SKIP", "parent: the open issues were not all read, so not verified")
    elif any(r == "parent" for r, _ in asks):
        pass
    elif judged is not None:
        line("SKIP", f"parent: {WINDOW_CHILDREN}")
    else:
        line("PASS", "parent: every parent's state agrees with its children")
    if not (ending and names):
        return
    if records_unread:
        line("SKIP", f"unticked: {records_unread} records not read, so their criteria not verified", at=left(records_unread, cut))
    elif cut:
        line("SKIP", f"unticked: {len(cut)} completed issues whose labels were cut before their kind is known not verified", at=cut)
    elif not any(r == "unticked" for r, _ in asks):
        line("PASS", f"unticked: every completed issue{since_cut('unticked')}'s unticked criteria have a reason in its ending")


READY_LABEL = "ready-for-agent"
# guide-state.sh's `unsure` (#1389), line for line, so the two count alike: any
# heading ends a section, and a level-2 or -3 "Not sure yet" starts one.
NS_HEADING = re.compile(r"^#{1,6}[ \t]")
NS_START = re.compile(r"^#{2,3}[ \t]+Not sure yet[ \t]*$", re.IGNORECASE)
NS_ITEM = re.compile(r"^[ \t]*(?:[-*]|[0-9]+[.)])[ \t]+")
NS_NONE = re.compile(r"^(?:[-*][ \t]+)?(?:_no response_|none)(?:[^a-z]|$)", re.IGNORECASE)
NS_DEFAULT = re.compile(r"\bdefault[ \t]*:", re.IGNORECASE)
# A line that says only that nothing is open ("Nothing open.") is no question (#1527); one that
# goes on ("Nothing open, but: should x?") is read as any other line.
NS_NOTHING = re.compile(r"^[ \t]*(?:[-*+][ \t]+)?(?:nothing(?: is)?(?: left)? open|no open questions?|nothing to ask)[ \t]*[.!]?[ \t]*$",
                        re.IGNORECASE)


def open_questions(body: str) -> int:
    """The questions with no default under a body's "Not sure yet" heading, as
    scripts/guide-state.sh's `unsure` counts them on the raw body (#1389):
    every such section's non-blank lines; none when there are none or the
    first is `_No response_` or `None`; else, past the lines that say nothing
    is open (#1527), its list items (or its lines, when it has none) that do
    not state a `Default:`. FC-R18 and the story both count with it."""
    sec, on = [], False
    for ln in body.split("\n"):
        ln = ln.removesuffix("\r")
        if NS_HEADING.match(ln):
            on = bool(NS_START.match(ln))
        elif on and ln.strip():
            sec.append(ln)
    if not sec or NS_NONE.match(sec[0]):
        return 0
    sec = [ln for ln in sec if not NS_NOTHING.match(ln)]
    items = [ln for ln in sec if NS_ITEM.match(ln)] or sec
    return sum(not NS_DEFAULT.search(ln) for ln in items)


def voice_phrases(body: str) -> list[str]:
    """The VOICE phrases a body holds outside code, read across line breaks (#1498)."""
    text = "\n".join(INLINE_CODE.sub(" ", ln) for _, ln in outside_fences(body))
    return [phrase for phrase, _ in VOICE
            if re.search(r"\b" + r"\s+".join(map(re.escape, phrase.split())) + r"\b", text, re.IGNORECASE)]


def voice(items: list[tuple[dict, str]], records_unread: int = 0) -> None:
    """FC-R19 (`voice`): the records whose body says who did the work, open or
    closed, for a person to read (#1498). It never judges: a phrase can be
    quoted on purpose. A count per phrase and the first VOICE_SHOWN records."""
    found = [(x, voice_phrases(x.get("body") or "")) for x, _ in items]
    found = [(x, ps) for x, ps in found if ps]
    if found:
        per = ", ".join(f'"{phrase}" {sum(phrase in ps for _, ps in found)}' for phrase, _ in VOICE
                        if any(phrase in ps for _, ps in found))
        line("INFO", f"voice: for a person to read: {len(found)} records say who did the work ({per}); write what "
                     "was done and decided instead (docs/agents/issue-tracker.md, What a record has to carry)", "voice")
        for x, ps in found[:VOICE_SHOWN]:
            shown = ", ".join(f'"{p}"' for p in ps)
            line("INFO", f"  voice: {x.get('url')} ({shown}){by(x)}")
        if len(found) > VOICE_SHOWN:
            line("INFO", f"  voice: and {len(found) - VOICE_SHOWN} more")
    counts["voice"] = len(found)   # records, not lines
    if records_unread:
        line("SKIP", f"voice: {records_unread} records not read, so what they say not verified", at=left(records_unread))
    elif not found:
        line("PASS", "voice: no issue or pull-request body says who did the work")


def not_sure(issues: list[dict], judged: set[str] | None = None, records_unread: int = 0) -> None:
    """FC-R18 (`unsure`), a judgement check (#1389): an open `ready-for-agent`
    issue whose "Not sure yet" holds a question with no default. The rule
    (docs/agents/triage-labels.md) is that such an issue is `needs-info` until
    the answer is in its body; only the person can answer, so a question,
    never a failure. A pass only from a whole read: a record not read, or an
    open issue whose labels were cut before the label is known, is not
    verified."""
    asks: list[tuple[str, str]] = []
    cut: list[str] = []
    for i in issues:
        if i.get("state") != "OPEN" or (judged is not None and i.get("url") not in judged):
            continue
        got = i.get("labels") or {}
        labels = [lb.get("name", "") for lb in got.get("nodes") or []]
        if READY_LABEL not in labels:
            if (got.get("totalCount") or 0) > len(labels):
                cut.append(str(i.get("url")))
            continue
        n = open_questions(i.get("raw") or i.get("body") or "")   # the body as the guide reads it
        if n:
            asks.append(("unsure", (f"unsure: {i.get('url')} is {READY_LABEL} and its Not sure yet holds {n} "
                                    "question(s) with no default: write the answers or defaults in it, or move it "
                                    "to needs-info?")))
    ASKS.extend(asks)
    if records_unread:
        line("SKIP", f"unsure: {records_unread} records not read, so their Not sure yet not verified", at=left(records_unread, cut))
    elif cut:
        line("SKIP", f"unsure: {len(cut)} open issues whose labels were cut before {READY_LABEL} is known not verified", at=cut)
    elif not asks:
        line("PASS", f"unsure: no open {READY_LABEL} issue holds a question with no default in Not sure yet")


# FC-R02 (#1109): a later record's own words that it reverses an earlier one: an active verb,
# then the first reference after it in that sentence. A past participle ("superseded by #N",
# "a replaced bar", "Order reversed") says this record was the one reversed, or is an
# adjective: read on real records (2026-12-08), those were most of a looser rule's questions.
# "replaces" counts only when "decision" stands between it and the reference.
REVERSES = re.compile(r"\b(?:revers(?:e|es|ing)|supersed(?:es|ing)|overturn(?:s|ing)|overrid(?:es|ing)"
                      r"|(?P<rep>replac(?:es|ing)))\b", re.IGNORECASE)
# The earlier record's own line, read generously: a reversal word and the later issue's
# number on one line, in any order ("reversed for `map` ... (#1087)", "narrowed by #1076").
REVERSED_BY = re.compile(r"\b(?:revers|supersed|replac|overturn|overrid|narrow)\w*", re.IGNORECASE)
NEGATED = re.compile(r"\b(?:not|never|nothing|no)\b(?:\s+\w+){0,2}\s*$|n't\s*$", re.IGNORECASE)
SENTENCE_END = re.compile(r"[.;!?](?:\s|$)")
# Two forms that claim no reversal (Decided 2026-12-14, #1109). An adjective: "the reversing record", one of the
# four -ing words between an article or a possessive and a noun; "its reversing #12", "the reversing of #12" and
# "its reversing the decision" still claim, as does "it's reversing"; "its reversing decision #12" reads either way
# and is taken for the adjective. And whether it can be undone: "hard to reverse".
BEFORE_ADJECTIVE = re.compile(r"(?:\b(?:the|an?|its|their|our|your|my|his|her|whose)|(?<!\bit)(?<!\bthat)(?<!\bthis)(?<!\bwhat)"
                              r"(?<!here)(?<!\bhe)(?<!\bshe)(?<!\bwho)(?<!\blet)(?<!one)(?<!body)['\u2019]s|\w{2}s['\u2019])\s+[*_]*$", re.IGNORECASE)
AFTER_ADJECTIVE = re.compile(r"[*_]*\s+[*_]*(?!(?:of|the|an?|this|that|these|those|its|their|our|your|my|his|her|any|all|both|each"
                             r"|every|some|parts?|one|it|them|what)\b)[a-z]", re.IGNORECASE)
CAN_BE_UNDONE = re.compile(r"\b(?:hard(?:er|est)?|eas(?:y|ier|iest)|difficult|costl(?:y|ier|iest)|(?:im)?possible)[*_]*\s+to\s+[*_]*$",
                           re.IGNORECASE)
REVERSAL_READS = 20   # earlier records read one by one, past the window, in a run
QUOTE = 160


def words_only(text: str) -> str:
    """One line's text with inline code, links and URLs blanked, as refs() blanks them."""
    text = re.sub(r"\[[^\]]*\]\([^)]*\)", " ", INLINE_CODE.sub(" ", text))
    return re.sub(r"https?://\S+", " ", text)


def prose_units(body: str) -> list[str]:
    """A body's prose outside code, a paragraph or a list item to one string: Markdown's
    soft line breaks joined (#1505 review), broken at a blank line, before and after a heading, a new
    list item, a quote's start and a code block. Inline code and links are blanked as
    refs() blanks them: a link's text is not a reference."""
    units: list[list[str]] = []
    last, heading = -1, False
    for n, ln in outside_fences(body):
        bare = ln.strip()
        if not bare or heading or n != last + 1 or re.match(r"#{1,6}\s|(?:[-*+]|\d+[.)])\s|>", bare) or not units:
            units.append([])
        if bare:
            units[-1].append(bare)
        last, heading = n, bool(re.match(r"#{1,6}\s", bare))
    return [t for t in (words_only(" ".join(u)) for u in units) if t.strip()]


def reversal_claims(body: str) -> list[tuple[int, str]]:
    """(the earlier issue's number, the sentence) for each sentence of a body that says
    it reverses an earlier record of this repository, outside code; one per number."""
    out: dict[int, str] = {}
    own = (audited or "").casefold()
    for text in prose_units(body):
        for m in REVERSES.finditer(text):
            if NEGATED.search(text[:m.start()]):
                continue
            if m.group(0).lower() == "reverse" and re.search(r"\b(?:the|a|in|its|their)\s+$", text[:m.start()], re.IGNORECASE):
                continue   # the noun: "or the reverse"
            if m.group("rep") is None and (
                    m.group(0).lower().endswith("ing") and BEFORE_ADJECTIVE.search(text[:m.start()]) and AFTER_ADJECTIVE.match(text[m.end():])
                    or m.group(0).lower() == "reverse" and CAN_BE_UNDONE.search(text[:m.start()])):
                continue
            after = text[m.end():]
            end = SENTENCE_END.search(after)
            ref = REF.search(after[:end.start() if end else len(after)])
            if not ref or (ref.group(1) is not None and ref.group(1).casefold() != own):
                continue
            if m.group("rep") and not re.search(r"\bdecision", after[:ref.start()], re.IGNORECASE):
                continue
            starts = [x.end() for x in SENTENCE_END.finditer(text[:m.start()])]
            stop = m.end() + ref.end() + len(after[ref.end():]) - len(re.sub(r"^[^\s,;:]*", "", after[ref.end():]))
            quote = text[starts[-1] if starts else 0:stop].strip()
            if len(quote) > QUOTE:
                quote = "..." + quote[-(QUOTE - 3):]
            out.setdefault(int(ref.group(2)), quote)
    return list(out.items())


# A dated line that says the record itself was reversed, in whatever words follow: no decision of its own.
WAS_REVERSED = re.compile(r"(?:\*\*)?(?:Decided\s+)?\d{4}-\d\d-\d\d\b[^:]*:(?:\*\*)?\s*"
                          r"(?:partly\s+)?(?:reversed|superseded|replaced|overturned|overridden|narrowed)\b", re.IGNORECASE)


def earlier_words(e: dict, claim: str) -> str:
    """What the question quotes from the earlier record, read and cut as the later one's words (`claim`),
    for the person's eyes alone. In this order: a dated decision of a date the claim names after its own; the
    newest `Decided <date>:` line; the first words under the Decision heading; the newest dated line under
    Decisions, or its first words. Of one day's lines the last. Which one is meant is the person's to say,
    so a quote from among several dated ones says how many there are."""
    body = e.get("body") or ""

    def plain(text: str) -> list[str]:   # its units without list marks, headings and link definitions, which GitHub does not show
        return [" ".join(re.sub(r"^(?:[-*+]|\d+[.)])\s+", "", u).split()) for u in prose_units(text)
                if not re.match(r"#{1,6}\s|\[[^\]]+\]:\s", u) and re.search(r"\w", u)]

    ending, under = plain(section(body, {"decision"})), plain(section(body, {"decisions"}))
    def bare(u: str) -> str:   # to match on only: `**Decided 2026-10-09:** x` is the same line as without the emphasis
        return re.sub(r"^(\*\*|__|\*|_)(?=\S)(.+?)\1", r"\2", u)

    dated = [(m.group(1), u) for u in plain(body) if (DECIDED.match(bare(u)) or u in under or u in ending)
             and (m := DATED.match(bare(u))) and not WAS_REVERSED.match(bare(u)) and re.search(r"\w", bare(u)[m.end():])]
    dated.sort(key=lambda x: x[0])
    named = set(re.findall(r"\d{4}-\d\d-\d\d", re.sub(r"^\W*Decided\s+\S+", "", claim, flags=re.IGNORECASE)))
    of_date, decided = [u for d, u in dated if d in named], [u for _, u in dated if DECIDED.match(bare(u))]
    first = [u for u in ending or under if not DATED.match(bare(u))]
    if of_date or decided or (dated and not (ending and first)):
        quote = (of_date or decided or [u for _, u in dated])[-1]
        which = "its decision" if len(dated) == 1 else f"one of its {len(dated)} dated decisions, " + (
            "of the date named" if of_date else "the newest `Decided` one" if decided and len(decided) < len(dated) else "the newest")
    elif first:
        # A dated first paragraph is the section's first words too, unless it is a date alone or says the record was reversed.
        quote, which = next((u for u in ending if u in first or u in [x for _, x in dated]), first[0]), "under its decision heading"
    else:
        return "no decision was read in it, so it is only linked"
    quote = quote if len(quote) <= QUOTE else quote[:QUOTE - 3] + "..."
    return f"{which}: \"{quote}\"" + quoted_by(e)


def says_reversed(body: str, later: int) -> bool:
    """Whether a record says it was reversed by issue `later`: a line with a reversal
    word (reversed, superseded, replaced, narrowed, ...) that names it. A
    qualified name starts at a boundary: other-o/r#N is another repository. Inline
    code and a link's text are blanked, as refs() blanks them (#1505 review); a
    link's http(s) URL stays, so a link to this repository's issue still says it;
    an in-page anchor or the link's title does not."""
    name = re.escape(audited or "")
    for _, ln in outside_fences(body):
        ln = re.sub(r"\[[^\]]*\]\(\s*(https?://[^\s)]+)?[^)]*\)", lambda m: f" {m.group(1) or ''} ", INLINE_CODE.sub(" ", ln))
        if REVERSED_BY.search(ln) and re.search(rf"(?<![\w/#])#{later}\b|(?<![\w./-]){name}#{later}\b|github\.com/{name}/issues/{later}\b", ln, re.IGNORECASE):
            return True
    return False


def reversals(issues: list[dict], judged: set[str] | None = None, records_unread: int = 0) -> None:
    """FC-R02 (`reversal`), a judgement check (#1109): an issue that says it reverses
    an earlier issue of this repository whose body does not say so. Decided
    2026-11-25: the reversal line is for a decision others may have relied on, so
    an earlier record made the same day or the day before is not asked about (it
    is rewritten as the current decision). Only a person knows whether it is a
    reversal, so a question that quotes both records' lines, never a failure. An earlier
    record outside the records read is read by number, at most REVERSAL_READS
    in a run; one that could not be read leaves the check not verified."""
    by_num = {i["number"]: i for i in issues if isinstance(i.get("number"), int)}
    asks: list[tuple[str, str]] = []
    unread: list[str] = []
    reads = 0
    for i in issues:
        if not isinstance(i.get("number"), int) or (judged is not None and i.get("url") not in judged):
            continue
        for n, ln in reversal_claims(i.get("body") or ""):
            if n == i["number"]:
                continue
            e = by_num.get(n)
            if e is None:
                if reads >= REVERSAL_READS:
                    unread.append(str(i.get("url")))
                    continue
                reads += 1
                status, data = rest(f"repos/{audited}/issues/{n}")
                if status in (404, 410):
                    continue   # a reference to nothing: FC-R12's
                if status != 200 or not isinstance(data, dict):
                    unread.append(str(i.get("url")))
                    continue
                if "pull_request" in data:
                    continue   # a pull request is not the record a decision is kept in
                e = {"number": n, "url": data.get("html_url"), "createdAt": data.get("created_at"),
                     "authorAssociation": data.get("author_association"), "body": clean(data.get("body") or "")[0]}
                by_num[n] = e
            if says_reversed(e.get("body") or "", i["number"]):
                continue
            made, later = str(e.get("createdAt") or "")[:10], str(i.get("updatedAt") or "")[:10]
            try:
                if date.fromisoformat(made) >= date.fromisoformat(later) - timedelta(days=1):
                    continue   # made the same day or the day before: rewritten, not marked
            except ValueError:
                pass   # a date not known: asked about
            quote = ln
            asks.append(("reversal", (f"reversal: {i.get('url')} says it reverses {e.get('url')} "
                                      f"(\"{quote}\"), and {e.get('url')} does not say so ({earlier_words(e, ln)}): add a dated "
                                      f"\"reversed by #{i['number']}\" line to it, or is it not a reversal?{by(i)}")))
            DRAFTABLE[asks[-1][1]] = {"kind": "reversal", "record": n, "by": i["number"]}
    ASKS.extend(asks)
    if records_unread:
        line("SKIP", f"reversal: {records_unread} records not read, so reversals not all verified", at=left(records_unread, unread))
    elif unread:
        line("SKIP", f"reversal: {len(unread)} reversed issues could not be read, so not verified", at=unread)
    elif not asks:
        line("PASS", "reversal: every issue read that says it reverses (supersedes, overturns, overrides) #N is said on #N")


DECISIONS_PAGE = "docs/reference/decisions-in-force.md"
# "reversed by #M" and its kin, past participles: the record says a later one replaced it.
SAYS_REPLACED = re.compile(r"\b(?:reversed|superseded|replaced|overturned|overridden)\b[^.;\n]*?\bby\b\s*"
                           r"(?:\[[^\]]*\]\(\s*https?://[^\s)]*/issues/(\d+)[^)]*\)|https?://\S*?/issues/(\d+)\b|"
                           r"(?<![\w&/#.\-])(?:([A-Za-z0-9][A-Za-z0-9\-]*/[\w.\-]+))?#(\d+)\b)", re.IGNORECASE)
NOT_BUILT = re.compile(r"\(decided; not built yet:[^)]*\)")
# A citation's own date on the decisions page: "YYYY-MM-DD, #N" or "YYYY-MM-DD, owner/name#N".
CITED_ON = re.compile(r"\b(\d{4}-\d\d-\d\d),\s*(?:([A-Za-z0-9][A-Za-z0-9\-]*/[\w.\-]+))?#(\d+)\b")
# The dated line docs/agents/issue-tracker.md gives: `- YYYY-MM-DD: reversed by #N.`, or "Decided YYYY-MM-DD: ...".
DATED = re.compile(r"\s*(?:[-*+]\s+)?(?:Decided\s+)?(\d{4}-\d\d-\d\d)\b", re.IGNORECASE)


def replaced_by(body: str) -> list[tuple[int, str, str]]:
    """(the later issue's number, the line, its date) for each dated line of a record,
    outside code, saying a later issue of this repository reversed or superseded
    it. Only the dated form is read: a narrative naming two other records
    ("#116 was superseded by #126") is not this record saying it."""
    out: list[tuple[int, str, str]] = []
    own = (audited or "").casefold()
    for _, ln in outside_fences(body):
        dated = DATED.match(ln)
        if not dated:
            continue
        bare = INLINE_CODE.sub(" ", ln)
        for m in SAYS_REPLACED.finditer(bare):
            url_n = m.group(1) or m.group(2)
            if url_n:
                if not re.search(rf"github\.com/{re.escape(audited or '')}/issues/{url_n}\b", m.group(0), re.IGNORECASE):
                    continue   # a link or URL to another repository
                n = int(url_n)
            elif m.group(3) is not None and m.group(3).casefold() != own:
                continue
            else:
                n = int(m.group(4))
            q = ln.strip()
            out.append((n, q if len(q) <= QUOTE else q[:QUOTE - 3] + "...", dated.group(1)))
    return out


def cited_now(ln: str, n: int, m: int, date: str) -> tuple[str, str]:
    """(the page's line with its citation of #n made #m, and the date written right before it `date`; ""), the
    rest as it is. Or ("", why not): which number, or which date, to change is not told by the line."""
    blank = lambda x: " " * len(x.group(0))   # same length: a place in `seen` is one in `ln`
    seen = re.sub(r"https?://\S+", blank, re.sub(r"\[[^\]]*\]\([^)]*\)", blank, INLINE_CODE.sub(blank, NOT_BUILT.sub(blank, ln))))
    own = (audited or "").casefold()
    found = [x for x in REF.finditer(seen) if int(x.group(2)) == n and (x.group(1) is None or x.group(1).casefold() == own)]
    if len(found) != 1:
        return "", f"it names #{n} more than once"
    at, end = found[0].span(2)
    dated = next((x for x in CITED_ON.finditer(seen) if x.span(3) == (at, end)), None)
    # A date that is not right before #n, or that another number after #n shares, may not be #n's alone.
    if (dated is None and re.search(r"\d{4}-\d\d-\d\d", seen)) or (dated and re.match(r"\s*(?:,|;|and\b|&)?\s*[\w./-]*#\d", seen[end:])):
        return "", f"which date goes with #{n} alone is not told by the line"
    new = ln[:at] + str(m) + ln[end:]
    return (new if dated is None else new[:dated.start(1)] + date + new[dated.end(1):]), ""


def shown_lines(fixes: list[dict]) -> list[dict]:
    """The corrected lines of the questions shown, one for each line of the page: two cited records
    reversed on one line are corrected together, since pasting one line would undo the other."""
    out: dict[int, dict] = {}
    for f in fixes:
        d = out.setdefault(f["line"], {"file": DECISIONS_PAGE, "line": f["line"], "text": f["raw"], "why": "", "by": []})
        d["by"].append(f"#{f['by']}")
        if not d["why"]:
            d["text"], d["why"] = cited_now(d["text"], f["cites"], f["by"], f["date"])
    return [{"file": d["file"], "line": n, "when": f"if its words still hold under {' and '.join(d['by'])}",
             "text": d["text"], "why": d["why"]} for n, d in sorted(out.items())]


def decisions_page(root: Path, issues: list[dict], records_unread: int = 0, judged: set[str] | None = None) -> None:
    """FC-R05 (`decisions-page`), a judgement check (#1109): a line of the decisions
    page (DECISIONS_PAGE, plinth's) citing an issue of this repository whose body
    says, in a dated line, that a later issue reversed or superseded it, while the
    page does not cite that later issue on any line and the citation's own date (the one
    written right before it, "YYYY-MM-DD, #N") is before that line (the same day is
    not asked: a line updated for the reversal carries its date; a citation with
    no date of its own is asked about). Only a person knows whether the line still holds (an issue may
    keep several decisions, and one reversed), so a question quoting both, never a
    failure. A cited issue outside the records read is read by number, at most
    REVERSAL_READS in a run; one that could not be read, a 404 or 410 included,
    leaves the check not verified. The page is read without HTML comments and
    code, as record bodies are. With --since (`judged`, the window's urls), a cited issue not
    updated in the window is not read: a reversed-by line added to it would
    have updated it. The
    `(decided; not built yet: #N)` marker names the issue building
    it, not the record: scripts/stale-decision-markers.sh reads it."""
    page = root / DECISIONS_PAGE
    if not page.is_file():
        line("INFO", f"decisions-page: no {DECISIONS_PAGE} in this checkout, so no decisions page read")
        return
    try:
        raw = page.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as err:
        line("SKIP", f"decisions-page: {DECISIONS_PAGE} could not be read ({err.__class__.__name__}), so not verified")
        return
    own = (audited or "").casefold()
    by_num = {i["number"]: i for i in issues if isinstance(i.get("number"), int)}
    asks: list[tuple[str, str]] = []
    unread: list[int] = []
    reads = cited = outside = 0
    asked: set[int] = set()
    # Read as a reader sees it, as record bodies are: a later issue or a date inside an HTML
    # comment does not stand in for one on the line (#1510 review). Line numbers hold.
    text = clean(raw)[0]
    # A line is read when it is outside code on the page as written or once comments are
    # removed: removing `<!-- x -->` before three backticks opens a fence the page does
    # not have, which would hide every line after it (#1513 review). Reading one line more
    # can only ask more, never pass in silence.
    kept = text.splitlines()
    shown = dict(outside_fences(text))
    for n, _ in outside_fences(raw):
        if n <= len(kept):
            shown.setdefault(n, kept[n - 1])
    # Every issue of this repository the page cites, on any line read: a line whose cited record
    # was reversed by one the page cites elsewhere is not asked about (Decided 2026-12-09 on #1109;
    # measured on plinth's page, each of the 8 lines asked about was such a line).
    on_page = {n for _, pl in shown.items() for r, n in refs(NOT_BUILT.sub(" ", pl)) if r is None or r.casefold() == own}
    for n_line, ln in sorted(shown.items()):
        if not re.match(r"\s*[-*+]\s", ln):
            continue
        nums = {n for r, n in refs(NOT_BUILT.sub(" ", ln)) if r is None or r.casefold() == own}
        dates: dict[int, list[str]] = {}
        for d in CITED_ON.finditer(INLINE_CODE.sub(" ", ln)):
            if d.group(2) is None or d.group(2).casefold() == own:
                dates.setdefault(int(d.group(3)), []).append(d.group(1))
        for n in sorted(nums):
            cited += 1
            e = by_num.get(n)
            if judged is not None and (e is None or e.get("url") not in judged):
                outside += 1
                continue
            if e is None:
                if reads >= REVERSAL_READS:
                    unread.append(n)
                    continue
                reads += 1
                status, data = rest(f"repos/{audited}/issues/{n}")
                # A 404 or 410 is not read either: FC-R12 reads references in record bodies only,
                # and resolve() leaves a 404 at or below the highest number not verified (#1510 review).
                if status != 200 or not isinstance(data, dict):
                    unread.append(n)
                    continue
                if "pull_request" in data:
                    continue   # a pull request is not the record a decision is kept in
                e = {"number": n, "url": data.get("html_url"), "authorAssociation": data.get("author_association"),
                     "body": clean(data.get("body") or "")[0]}
                by_num[n] = e
            # A citation dated on or after the reversal was written knowing it. Its date is the one
            # written right before it ("2026-11-25, #N"), never another date in the line's prose
            # ("look again on 2027-05-25", #1510 review); a citation with none is asked about.
            when = max(dates.get(n) or [""])
            later = [(m, q, d) for m, q, d in replaced_by(e.get("body") or "") if m != n and m not in on_page and d > when]
            if not later or n in asked:
                continue
            asked.add(n)
            m, q, day = later[0]
            quote = ln.strip()
            quote = quote if len(quote) <= QUOTE else quote[:QUOTE - 3] + "..."
            asks.append(("decisions-page", (f"decisions-page: {DECISIONS_PAGE} line {n_line} (\"{quote}\") cites "
                                            f"{e.get('url')}, which says \"{q}\": does the line still hold, or does "
                                            f"it now cite #{m}?{quoted_by(e)}")))
            LINE_FIXES[asks[-1][1]] = {"line": n_line, "raw": raw.splitlines()[n_line - 1], "cites": n, "by": m, "date": day}
    ASKS.extend(asks)
    if records_unread:
        line("SKIP", f"decisions-page: {records_unread} records not read, so the page's records not all verified", at=left(records_unread, unread))
    elif unread:
        line("SKIP", f"decisions-page: {len(unread)} cited issues could not be read, so not verified", at=unread)
    elif outside:
        # The page may have gained a line citing an issue reversed before the window: not a pass (#1109 review).
        line("INFO", f"decisions-page: {cited - outside} of {cited} citations read; {outside} cite "
                     "issues not updated since the window began, not read (--all reads them)")
    elif not asks:
        line("PASS", f"decisions-page: no issue {DECISIONS_PAGE} cites ({cited} citations) says a later issue "
                     "reversed or superseded it, unless the page cites that one too")


# FC-R08 and FC-R10 (#1109): every open issue, read once apart from the window, for two that
# may be the same work and for one that may be done. The pull requests GitHub links as closing
# an issue, the first CLOSERS: one merged among them is enough to ask.
CLOSERS = 5
OPEN_Q = """query($owner:String!,$name:String!,$cursor:String){repository(owner:$owner,name:$name){
issues(first:PAGE,after:$cursor,states:OPEN,orderBy:{field:CREATED_AT,direction:ASC}){pageInfo{hasNextPage endCursor}
nodes{number url title updatedAt authorAssociation body parent{number url} labels(first:LABELS){nodes{name}} subIssuesSummary{total completed}
closedByPullRequestsReferences(first:CLOSERS){totalCount nodes{url merged}}}}}}""".replace(
    "first:PAGE", f"first:{PAGE}").replace("first:CLOSERS", f"first:{CLOSERS}").replace("first:LABELS", f"first:{LABELS_PAGE}")
# A conventional prefix ("feat(x): ", "Record: ") says what kind of ticket, not what work.
TITLE_PREFIX = re.compile(r"^\s*[\w-]+(?:\([^)]*\))?!?:\s+")
TITLE_STOP = frozenset({"the", "and", "for", "with", "from", "that", "this", "when", "not", "its", "into", "than",
                        "then", "each", "one", "are", "was", "has", "have", "what", "which", "who", "how", "why",
                        "does", "all", "any", "can"})
SAME_WORK_SHARED = 3      # title words both titles hold, at least
# Of the words either holds. Measured on the open issues 2026-12-09: at 0.3, nexusbt's "Close the
# four gaps the session runner of #918 left" and "Close the gaps the thin backtest of #919 left"
# were asked, one title pattern and two pieces of work; at 0.4 they are not.
SAME_WORK_RATIO = 0.4


def title_words(title: str) -> set[str]:
    t = TITLE_PREFIX.sub("", title or "")
    return {w for w in re.findall(r"[a-z0-9][a-z0-9_.-]*[a-z0-9]", t.casefold()) if len(w) > 2 and w not in TITLE_STOP and not w.isdigit()}


def read_open(owner: str, name: str) -> tuple[list[dict], list[str], str | None]:
    """Every open issue, for FC-R08 and FC-R10: (nodes, notes on those not read, why
    the list could not be read at all)."""
    try:
        nodes, unread = read_all("open", "issues", OPEN_Q, owner, name)
    except CannotRun as err:
        return [], [], str(err).rsplit(" could not be read ", 1)[-1]   # "(page N: why)"
    return nodes, unread, None


def same_work(owner: str, name: str, got: tuple[list[dict], list[str], str | None]) -> None:
    """FC-R08 (`same-work`), a judgement check (#1109): two open issues whose
    titles share most of their words may be the same work. Only a person knows,
    and closing one as a duplicate is theirs, one at a time: a question, never a
    failure. Every open issue is read (a cheap list: number, title, body,
    parent), whatever the window; with --since, a pair is asked about only
    when one of the two was updated in it, and the pairs left are counted,
    never a pass. Not asked: a pair where one names
    the other in its body, or is the other's parent, since a person linked them
    already. A list not read whole is not verified."""
    nodes, unread, why = got
    unread = list(unread)
    if why:
        line("SKIP", f"same-work: the open issues of {owner}/{name} could not be read {why}, so not verified")
        return
    own = f"{owner}/{name}".casefold()
    issues = [n for n in nodes if isinstance(n.get("number"), int) and isinstance(n.get("title"), str)]
    untitled = [n.get("number") for n in nodes if n not in issues]
    known = [n for n in untitled if isinstance(n, int)]
    at = known if not unread and len(known) == len(untitled) else None
    unread += [f"#{n} with no title" for n in untitled]
    words = {i["number"]: title_words(i["title"]) for i in issues}
    names = {i["number"]: {n for r, n in refs(clean(i.get("body") or "")[0]) if r is None or r.casefold() == own}
             for i in issues}
    parent = {i["number"]: (i.get("parent") or {}).get("number") for i in issues}
    pairs: list[tuple[float, int, dict, dict]] = []
    outside = 0
    for x, a in enumerate(issues):
        for b in issues[x + 1:]:
            na, nb = a["number"], b["number"]
            shared = words[na] & words[nb]
            if len(shared) < SAME_WORK_SHARED or len(shared) / len(words[na] | words[nb]) < SAME_WORK_RATIO:
                continue
            if nb in names[na] or na in names[nb] or parent[na] == nb or parent[nb] == na:
                continue
            if since and not any(isinstance(i.get("updatedAt"), str) and i["updatedAt"] >= since for i in (a, b)) \
                    and not {na, nb} <= AGAIN:
                outside += 1   # asked in an earlier run, or by --all: said, never a pass (#1109 review)
                continue
            pairs.append((len(shared) / len(words[na] | words[nb]), len(shared), a, b))
    pairs.sort(key=lambda p: (-p[0], p[2]["number"], p[3]["number"]))
    for _, k, a, b in pairs:
        ASKS.append(("same-work", (f"same-work: {a.get('url')} (\"{a['title'][:QUOTE]}\"{quoted_by(a)}) and {b.get('url')} "
                                   f"(\"{b['title'][:QUOTE]}\"{quoted_by(b)}) are both open and share {k} title words: are they the "
                                   "same work? Closing one as a duplicate is yours, one at a time")))
    if unread:
        line("SKIP", f"same-work: {len(unread)} open issues not read, so not verified", at=at)
    elif outside:
        line("INFO", f"same-work: {outside} pairs of open issues sharing most of their title words, neither updated "
                     "since the window began, not asked (--all asks them)")
    elif not pairs:
        line("PASS", f"same-work: no two open issues ({len(issues)} read) share most of their title words, "
                     "unless one names the other or is its parent")


def resolved(owner: str, name: str, got: tuple[list[dict], list[str], str | None], names: set[str]) -> None:
    """FC-R10 (`resolved`), a judgement check (#1109): an open issue the work
    may already have done, by either of two signs in its own record: every
    acceptance criterion ticked (under the heading the conventions name), or a
    merged pull request GitHub links as closing it. Only a person knows whether
    it is done (a criterion may be ticked ahead, a pull request may have done
    part), so a question, never a failure. Not asked: an issue whose body says
    why it stays open (FC-R03's words, in prose: outside code blocks, inline
    code and HTML comments). With
    --since, an issue not updated in the window is counted, never a pass. A
    list not read whole, or an issue whose linked pull requests were not all
    read and none of the first merged, is not verified. Commits that mention
    an issue are not read: `Part of #N` names work still open."""
    nodes, unread, why = got
    if why:
        line("SKIP", f"resolved: the open issues of {owner}/{name} could not be read {why}, so not verified")
        return
    issues = [n for n in nodes if isinstance(n.get("number"), int)]
    unnamed = len(unread) + len(nodes) - len(issues)
    missed: list[int] = []
    asks: list[tuple[str, str]] = []
    outside = 0
    for i in issues:
        body = clean(i.get("body") or "")[0]
        if says_stays_open(body):
            continue
        prs = i.get("closedByPullRequestsReferences")
        got_prs = prs.get("nodes") if isinstance(prs, dict) else None
        if not isinstance(got_prs, list):
            missed.append(i["number"])   # its linked pull requests not read: not verified
            continue
        merged = [p for p in got_prs if isinstance(p, dict) and p.get("merged") is True]
        boxes = criteria_boxes(body, names) if names else []
        if merged:
            sign = f"while {merged[0].get('url')}, merged, says it closes it"
        elif boxes and all(t for _, t in boxes):
            sign = f"with every one of its {len(boxes)} acceptance criteria ticked"
        else:
            total = prs.get("totalCount") if isinstance(prs, dict) else None
            if (total or 0) > len(got_prs) or any(not isinstance(p, dict) for p in got_prs):
                missed.append(i["number"])   # a merged one may be among those not read
            continue
        if since and not (isinstance(i.get("updatedAt"), str) and i["updatedAt"] >= since) and i["number"] not in AGAIN:
            outside += 1   # asked in an earlier run, or by --all: said, never a pass
            continue
        title = str(i.get("title") or "")
        asks.append(("resolved", (f"resolved: {i.get('url')} (\"{title[:QUOTE]}\"{quoted_by(i)}) is open {sign}: is it done? "
                                  "Close it with its ending, or write why it stays open")))
    ASKS.extend(asks)
    crit = "every acceptance criterion ticked or " if names else ""
    if missed or unnamed:
        line("SKIP", f"resolved: {unnamed + len(missed)} open issues not read, so not verified", at=None if unnamed else missed)
    elif outside:
        line("INFO", f"resolved: {outside} open issues with {crit}a merged pull request that closes it, not updated "
                     "since the window began, not asked (--all asks them)")
    elif not asks:
        line("PASS", f"resolved: no open issue ({len(issues)} read) has {crit}a merged pull request that closes it, "
                     "unless it says why it stays open"
                     + ("" if names else " (criteria not read: no file names an acceptance-criteria heading)"))


# ── the project story (#1109) ────────────────────────────────────────────
# Five parts, each line quoted from a record and citing it, never a summary of the
# README: purpose, current direction, decisions in force, open threads, recent changes
# since a named commit. At most STORY_LINES lines (10), STORY_ALL (40) when the person
# asks for the whole story; each part has its share. Only ids go into the state file:
# the next run re-checks the decisions it showed (FC-R09).
STORY_LINES, STORY_ALL = 10, 40
STORY_SHARE = {10: {"purpose": 1, "direction": 2, "decisions": 3, "threads": 2, "recent": 2},
               40: {"purpose": 1, "direction": 10, "decisions": 17, "threads": 10, "recent": 2}}
# A decision is one line: its first sentence, cut at a word to STORY_WIDTH characters with
# "..." when longer. Measured 2026-12-09, plinth's "Decided" lines run to 224 characters at
# the median and 1,735 at most.
STORY_WIDTH = 140
STORY_TOPIC = 60   # a decision's record title, before the decision, at most
STORY_READS = 10   # earlier story lines' records read one by one, past the window, in a run
DECIDED = re.compile(r"^\s{0,3}(?:[-*+]\s+)?(?:\*\*)?Decided\s+(\d{4}-\d\d-\d\d)\b[^:\n]{0,80}:(?:\*\*)?\s*(.*)$")
STORY_PARTS = ("purpose", "direction", "decisions", "threads", "recent")
STORY: dict[str, Any] | None = None   # the JSON `story`, set by story()
STORY_ANCHOR: tuple[str, str] | None = None
STORY_WAS: list[str] = []
STORY_SIZE = STORY_LINES


def one_line(text: str, width: int = STORY_WIDTH) -> str:
    """A record's words as one story line: the first sentence, cut at a word to `width`."""
    text = " ".join(text.split())
    end = re.search(r"[.!?](?=\s|$)", text)
    text = text[:end.end()] if end else text
    if len(text) <= width:
        return text
    cut = text[:width - 3].rsplit(" ", 1)[0]
    return cut.rstrip(",;:") + "..."


def decided_lines(body: str) -> list[tuple[str, int, str]]:
    """(date, its count among that date's lines, the text) for each "Decided YYYY-MM-DD:"
    line of a body, outside code; a line wrapped onto the next ones is read whole, to a
    blank line, a heading or a new list item."""
    out: list[tuple[str, int, str]] = []
    lines = outside_fences(body)
    seen: dict[str, int] = {}
    for k, (n, ln) in enumerate(lines):
        m = DECIDED.match(ln)
        if not m:
            continue
        parts = [m.group(2)]
        for n2, nxt in lines[k + 1:]:
            if n2 != n + len(parts) or not nxt.strip() or re.match(r"\s{0,3}(?:#{1,6}\s|[-*+]\s|\d+[.)]\s)", nxt):
                break
            parts.append(nxt.strip())
        seen[m.group(1)] = seen.get(m.group(1), 0) + 1
        text = " ".join(p for p in parts if p)
        if text:
            out.append((m.group(1), seen[m.group(1)], text))
    return out


def story_id(n: int, date: str, k: int) -> str:
    return f"#{n}@{date}" + (f".{k}" if k > 1 else "")


def recheck(n: int, date: str, k: int, body: str) -> tuple[str, str] | None:
    """FC-R09 for one decision a story showed: None while it holds; else (kind, why).
    A later dated reversed-by line on the record is the record saying so (INFO: the
    line leaves the story, nothing to fix); the Decided line gone with no such line is the
    record changed in silence (WARN)."""
    # A reversed-by line of the decision's own day counts too: the story leaves out, it never
    # asserts (#1109 review); so does a Decided line that says in itself a later issue reversed it.
    later = [q for _, q, d in replaced_by(body) if d >= date]
    mine = [t for d, _, t in decided_lines(body) if d == date]
    there = len(mine) >= k
    if there and SAYS_REPLACED.search(INLINE_CODE.sub(" ", mine[k - 1])):
        later.insert(0, one_line(mine[k - 1]))
    if later:
        return "INFO", f"the record says a later issue reversed it (\"{later[0]}\")"
    if not there:
        return "WARN", (f"its \"Decided {date}\" line is gone and no line says a later issue reversed it: restore "
                        "the line, or add a dated reversed-by line")
    return None


def story(owner: str, name: str, issues: list[dict], pulls: list[dict],
          got: tuple[list[dict], list[str], str | None], anchor: tuple[str, str] | None,
          was: list[str], size: int) -> None:
    """The project story and FC-R09 (`story`), a fact check (#1109). Every line
    quotes a record and cites it; the decisions are read from the issues read
    (the window's, or every one with --all) and every open issue."""
    global STORY
    share = STORY_SHARE[STORY_ALL if size >= STORY_ALL else STORY_LINES]
    nodes, _, why = got
    opened = [n for n in nodes if isinstance(n.get("number"), int)] if not why else []
    by_num: dict[int, dict] = {}
    for o in opened:
        if "raw" not in o:
            o["raw"] = o.get("body") or ""
            o["body"] = clean(o["raw"])[0]
        by_num[o["number"]] = o
    for i in issues:
        if isinstance(i.get("number"), int):
            by_num[i["number"]] = {**by_num.get(i["number"], {}), **i}
    base = f"https://github.com/{owner}/{name}"
    parts: dict[str, list[dict]] = {p: [] for p in STORY_PARTS}
    labels = lambda i: {lb.get("name", "") for lb in ((i.get("labels") or {}).get("nodes") or []) if isinstance(lb, dict)}

    # FC-R09: the decisions the last run showed, re-checked before this run shows any.
    dropped: list[str] = []
    unread = reads = 0
    kept: list[str] = []   # not re-checked this run: kept for the next, never dropped under a pass
    for sid in was:
        m = re.fullmatch(r"#(\d+)@(\d{4}-\d\d-\d\d)(?:\.(\d+))?", sid)
        if not m:
            continue
        n, date, k = int(m.group(1)), m.group(2), int(m.group(3) or 1)
        e = by_num.get(n)
        if e is None:
            if reads >= STORY_READS:
                unread += 1
                kept.append(sid)
                continue
            reads += 1
            status, data = rest(f"repos/{owner}/{name}/issues/{n}")
            if status in (404, 410):
                line("WARN", f"story: the decision {sid} the last story showed cites {base}/issues/{n}, which is gone "
                             f"(status {status}): it leaves the story", "story")
                dropped.append(sid)
                continue
            if status != 200 or not isinstance(data, dict):
                unread += 1
                kept.append(sid)
                continue
            e = {"number": n, "url": data.get("html_url"), "title": data.get("title"),
                 "authorAssociation": data.get("author_association"), "body": clean(data.get("body") or "")[0]}
            by_num[n] = e
        bad = recheck(n, date, k, e.get("body") or "")
        if bad:
            kind, why_not = bad
            line(kind, f"story: the decision {sid} the last story showed no longer holds ({e.get('url') or f'{base}/issues/{n}'}): "
                       f"{why_not}; it leaves the story{quoted_by(e) if kind == 'INFO' else ''}", "story")   # the INFO quotes a line
            dropped.append(sid)

    # Purpose: the repository's own About line, else its oldest spec issue's title.
    status, data = rest(f"repos/{owner}/{name}")
    about = data.get("description") if status == 200 and isinstance(data, dict) else None
    if isinstance(about, str) and about.strip():
        parts["purpose"].append({"text": one_line(about), "id": f"{owner}/{name}", "link": base})
    else:
        specs = sorted((i for i in by_num.values() if "spec" in labels(i) and i.get("title")), key=lambda i: i["number"])
        if specs:
            parts["purpose"].append({"text": one_line(str(specs[0]["title"])), "id": f"#{specs[0]['number']}", "by": quoted_by(specs[0]),
                                     "link": f"{base}/issues/{specs[0]['number']}"})

    # Direction: open issues that hold sub-issues or are a spec or wayfinder record, last updated first.
    # Direction (#1523 review): where the work is going, not a record of what was found. An open
    # `wayfinder:map` or `spec` (the plan and the spec, docs/agents/issue-tracker.md), or an open
    # parent of open work: GitHub sub-issues, or open issues whose `## Parent` names it. A research,
    # grilling or prototype record (`wayfinder:research` and its kin) keeps findings, so it is not
    # direction even when issues name it as their parent. Most open children first.
    records_kind = {"wayfinder:research", "wayfinder:grilling", "wayfinder:prototype"}
    kids: dict[int, int] = {}
    for o in opened:
        up = {parent_number(section(o.get("body") or "", {"parent"}), f"{owner}/{name}"),
              (o.get("parent") or {}).get("number")}
        for p in up:
            if isinstance(p, int) and p != o["number"]:
                kids[p] = kids.get(p, 0) + 1
    ahead: list[tuple[int, str, dict]] = []
    for o in opened:
        ls = labels(o)
        s = o.get("subIssuesSummary") or {}
        subs = (s.get("total") or 0) - (s.get("completed") or 0) if isinstance(s, dict) else 0
        k = max(kids.get(o["number"], 0), subs)
        if not ls & records_kind and ("wayfinder:map" in ls or "spec" in ls or k):
            ahead.append((k, str(o.get("updatedAt") or ""), o))
    for k, _, o in sorted(ahead, key=lambda x: (x[0], x[1]), reverse=True):
        s = o.get("subIssuesSummary") or {}
        tail = (f" ({s.get('completed', 0)} of {s['total']} sub-issues closed)" if isinstance(s, dict) and s.get("total")
                else f" ({k} open child issue{'s' * (k != 1)})" if k else "")
        parts["direction"].append({"text": one_line(str(o.get("title") or "")) + tail, "id": f"#{o['number']}",
                                   "by": quoted_by(o), "link": o.get("url")})

    # Decisions in force: "Decided YYYY-MM-DD:" lines no later reversed-by line on their record undoes, newest first.
    found = []
    for i in by_num.values():
        body = i.get("body") or ""
        for date, k, text in decided_lines(body):
            sid = story_id(i["number"], date, k)
            if sid in dropped or recheck(i["number"], date, k, body):
                continue
            found.append((date, i["number"], k, text, sid, i.get("url") or f"{base}/issues/{i['number']}"))
    # A decision's first sentence often has no subject ("no undo mode."): the line leads with its
    # record's title, cut at a word, so it says what the decision is about (#1523 review).
    for date, n, _, text, sid, url in sorted(found, key=lambda f: (f[0], f[1], f[2]), reverse=True):
        title = " ".join(str(by_num[n].get("title") or "").split())
        head = title if len(title) <= STORY_TOPIC else title[:STORY_TOPIC - 3].rsplit(" ", 1)[0].rstrip(",;:") + "..."
        said = one_line(text, max(STORY_WIDTH - len(head) - 3, 60))
        parts["decisions"].append({"text": f"{head} — {said}" if head else said, "id": sid, "date": date, "by": quoted_by(by_num[n]),
                                   "link": url})

    # Open threads: open issues waiting on a person, last updated first.
    open_nums = {o["number"] for o in opened}
    for o in sorted(opened, key=lambda o: str(o.get("updatedAt") or ""), reverse=True):
        waits = []
        if "needs-info" in labels(o):
            waits.append("needs-info")
        # The raw body, as FC-R18 and the guide read it: one the comment scanner misreads (#1322)
        # still says its own "Nothing open." (#1523 review, #1527).
        q = open_questions(o.get("raw") or o.get("body") or "")
        if q:
            waits.append(f"{q} question(s) in Not sure yet")
        # Blocked by as /plinth:guide reads it: its section, unless that opens with "None", and a
        # first line "Blocked by: #N".
        sec = section(o.get("body") or "", {"blocked by"})
        sec = "" if re.match(r"\s*(?:[-*]\s+)?none\b", sec, re.IGNORECASE) else sec
        first = (o.get("body") or "").lstrip("\n").split("\n", 1)[0]
        sec += "\n" + first if re.match(r"blocked by:", first, re.IGNORECASE) else ""
        blockers = sorted({n for r, n in refs(sec)
                           if (r is None or r.casefold() == f"{owner}/{name}".casefold()) and n in open_nums and n != o["number"]})
        if blockers:
            waits.append("blocked by " + ", ".join(f"#{b}" for b in blockers))
        if waits:
            parts["threads"].append({"text": one_line(str(o.get("title") or "")) + f" ({'; '.join(waits)})",
                                     "id": f"#{o['number']}", "by": quoted_by(o), "link": o.get("url")})

    # Recent changes since the anchor commit, counted only: /plinth:guide lists the newest events.
    if anchor:
        sha, at = anchor
        frm = max(at, since) if since else at
        merged = [pr for pr in pulls if pr.get("merged") and isinstance(pr.get("mergedAt"), str) and pr["mergedAt"] >= frm]
        kinds: dict[str, int] = {}
        for pr in merged:
            prefix = re.match(r"\s*(feat|fix|docs|chore|refactor|test|ci|perf|build)\b", str(pr.get("title") or ""))
            word = prefix.group(1) if prefix else "other"
            kinds[word] = kinds.get(word, 0) + 1
        by = ", ".join(f"{v} {k}" for k, v in sorted(kinds.items(), key=lambda kv: (-kv[1], kv[0])))
        closed = sum(1 for i in issues if isinstance(i.get("closedAt"), str) and i["closedAt"] >= frm)
        # A window that starts after the anchor counts only from the window: its start is named
        # whenever it is later, hours included, never the anchor alone (#1523 review).
        if since and since > at:
            start = since[:10] if since[10:] in ("", "T00:00:00Z") else since[:16].replace("T", " ") + " UTC"
            frame = f"since {start}, the window's start (anchor {sha[:8]}, {at[:10]}; --all counts from the anchor)"
        else:
            frame = f"since {sha[:8]} ({at[:10]})"
        parts["recent"].append({"text": f"{frame}: {len(merged)} pull requests merged" + (f" ({by})" if by else ""),
                                "id": sha, "date": at[:10], "link": f"{base}/commit/{sha}"})
        parts["recent"].append({"text": f"{frame}: {closed} issues closed", "id": sha, "date": at[:10],
                                "link": f"{base}/commit/{sha}"})

    shown = {p: parts[p][:share[p]] for p in STORY_PARTS}
    total = sum(len(v) for v in parts.values())
    count = sum(len(v) for v in shown.values())
    more = "" if size >= STORY_ALL else f"; the whole story, up to {STORY_ALL}: --story all"
    line("INFO", f"story: the project from its records, {count} of {total} lines{more}")
    names = {"purpose": "purpose", "direction": "direction", "decisions": "decision", "threads": "open thread",
             "recent": "recent changes"}
    for p in STORY_PARTS:
        if not shown[p]:
            empty = ("not read: no anchor commit" if p == "recent" and not anchor
                     else "not read: the open issues were not read" if p in ("direction", "threads") and why
                     else "none recorded")
            line("INFO", f"  {names[p]}: {empty}")
        for x in shown[p]:
            cite = (f"{x['id'].split('@')[0]}, {x['date']}" if p == "decisions" else None if p == "recent"
                    else "About" if p == "purpose" and not x["id"].startswith("#") else x["id"])
            line("INFO", f"  {names[p]}: {x['text']}" + (f" ({cite})" if cite else "") + x.get("by", ""))
    if unread:
        line("SKIP", f"story: {unread} decisions the last story showed could not be re-checked, so not verified", at=())
    elif was and not dropped:
        line("PASS", f"story: every decision the last story showed still holds ({len(was)} re-checked)")
    elif not was:
        line("INFO", "story: no earlier story on this machine, so no line re-checked")
    STORY = {"anchor": {"sha": anchor[0], "date": anchor[1]} if anchor else None,
             "parts": {p: shown[p] for p in STORY_PARTS},
             "ids": [x["id"] for x in shown["decisions"]] + [x for x in kept if x not in
                                                             {y["id"] for y in shown["decisions"]}],
             "dropped": dropped,
             # The records the whole story's decisions come from: a later window reads them again.
             "records": sorted({int(x["id"][1:].split("@")[0]) for x in parts["decisions"][:STORY_SHARE[STORY_ALL]["decisions"]]})}


# The records a question needs read again beside those its line links, by its line (#1109).
ASK_AT: dict[str, set[int]] = {}
# The questions a fixed line answers, by question, and those of them this run showed: the JSON `asks`,
# which records-write.py --offer drafts from (#1109). Numbers alone. A parent is not here: closing it is
# the person's, after they wrote its ending.
DRAFTABLE: dict[str, dict] = {}
SHOWN_ASKS: list[dict] = []
# The line of a file that a question's yes would correct, the same way: the JSON `lines`, shown only (#1109).
LINE_FIXES: dict[str, dict] = {}
SHOWN_LINES: list[dict] = []
ENDED_UNDER: set[str] = set()   # the headings this repository ends an issue under
# The records earlier runs left, by number (--again): read and judged whatever the window.
AGAIN: set[int] = set()


def waiting() -> list[int]:
    """The records whose questions wait for an answer (Decided 2026-12-13, #1109): those each
    question links. Not for the trailer's, which --all alone asks, over every pull request."""
    out: set[int] = set()
    for rule, msg in ASKS:
        if rule != "trailer":
            out |= own_numbers(msg) | ASK_AT.get(msg, set())
    return sorted(out)


ASKED: set[str] = set()      # --asked: the questions the runs before showed, by key
ASKED_NOW: list[str] = []    # those still open, and this run's: the JSON `asked`, for the next run


def ask_key(rule: str, msg: str) -> str:
    """A question's key: a short hash of its rule and line, so the state file holds no text."""
    return hashlib.sha256(f"{rule}\0{msg}".encode()).hexdigest()[:16]


def ask() -> None:
    """The run's questions, taken in turn from each check, so every check with a
    question shows one (#1109 review); at most MAX_QUESTIONS, the rest one line."""
    # A question already shown goes after every one that was not, whatever its check (#1339):
    # left unanswered, three never keep a fourth from being asked.
    queues: dict[tuple[bool, str], list[str]] = {}
    for r, m in ASKS:
        queues.setdefault((ask_key(r, m) in ASKED, r), []).append(m)
    order: list[tuple[str, str]] = []
    for before in (False, True):
        turns = [(r, q) for (was, r), q in queues.items() if was == before]
        while any(q for _, q in turns):
            order += [(r, q.pop(0)) for r, q in turns if q]
    shown = order[:MAX_QUESTIONS]
    # The keys add up until every question was shown, then start again from this run's.
    now = [ask_key(r, m) for r, m in shown]
    told = [k for k in (ask_key(r, m) for r, m in ASKS) if k in ASKED or k in now]
    ASKED_NOW[:] = now if len(told) == len(ASKS) else told
    SHOWN_ASKS[:] = [DRAFTABLE[m] for _, m in shown if m in DRAFTABLE]
    SHOWN_LINES[:] = shown_lines([LINE_FIXES[m] for _, m in shown if m in LINE_FIXES])
    for rule, msg in shown:
        line("INFO", msg, rule)
    if len(ASKS) > len(shown):
        room = "at most 3 a run" if MAX_QUESTIONS == 3 else f"{MAX_QUESTIONS} left in this run"
        line("INFO", f"questions: {len(ASKS) - len(shown)} more for a later run ({room})")


# ── the check ────────────────────────────────────────────────────────────


def host_of(root: Path, given: str | None) -> str:
    if given:
        return given
    p = root / ".copier-answers.yml"
    if p.is_file():
        for ln in p.read_text(encoding="utf-8", errors="replace").splitlines():
            m = re.match(r"^host:\s*['\"]?(\w+)", ln)
            if m:
                return m.group(1)
    return "github"


def where_read(urls: list[str]) -> str:
    """The records a reference was read in: the first three, then "and more"."""
    return ", ".join(urls[:3]) + (" and more" if len(urls) > 3 else "")


def resolve(own: str, refs_by_repo: dict[str, dict[int, list[str]]], known: set[int]) -> None:
    """A reference that resolves to nothing: 410, or 404 above the highest
    number the repository has used (issues, pull requests, discussions)."""
    bad = 0
    for repo in sorted(refs_by_repo):
        nums = sorted(n for n in refs_by_repo[repo] if not (repo == own and n in known))
        if not nums:
            continue
        if repo.lower() != own.lower():
            # One repository per run (#1119): another repository's numbers are
            # not requested, so no reference planted in a record aims a read.
            # One line for the repository, not one per number.
            urls = list(dict.fromkeys(u for x in nums for u in refs_by_repo[repo][x]))
            shown = ", ".join(f"#{x}" for x in nums[:5]) + (f" and {len(nums) - 5} more" if len(nums) > 5 else "")
            # A repository of this owner may be private: its name is not printed (#1231).
            who = "a repository of this owner" if repo.split("/", 1)[0] == own.split("/", 1)[0] else repo
            line("SKIP", f"{who}: {len(nums)} reference{'s' if len(nums) != 1 else ''} not verified ({shown}): "
                         f"another repository, which this run does not read, referenced in {where_read(urls)}")
            continue
        o, n = repo.split("/", 1)
        seen = refs_by_repo[repo]
        for c in range(0, len(nums), REF_CHUNK):
            chunk = nums[c:c + REF_CHUNK]
            fields = " ".join(f"n{x}:issueOrPullRequest(number:{x}){{__typename}} d{x}:discussion(number:{x}){{number}}"
                              for x in chunk)
            q = ("query($owner:String!,$name:String!){repository(owner:$owner,name:$name){"
                 "i:issues(first:1,orderBy:{field:CREATED_AT,direction:DESC}){nodes{number}} "
                 "p:pullRequests(first:1,orderBy:{field:CREATED_AT,direction:DESC}){nodes{number}} "
                 "dd:discussions(first:1,orderBy:{field:CREATED_AT,direction:DESC}){nodes{number}} "
                 + fields + "}}")
            ans = graphql(f"refs-{o}-{n}-{c // REF_CHUNK + 1}", q, {"owner": o, "name": n}) or {}
            data = (ans.get("data") or {}).get("repository")
            errors = ans.get("errors") or []
            if not isinstance(data, dict):
                for x in chunk:
                    line("SKIP", f"{repo}#{x} not verified: {repo} could not be read "
                                 f"({'; '.join(e.get('type') or e.get('message', '') for e in errors) or 'no answer'}), "
                                 f"referenced in {where_read(seen[x])}", at=seen[x])
                continue
            # A NOT_FOUND error on one field is that field's answer, not the query's.
            other = {tuple(e.get("path") or []) for e in errors if e.get("type") != "NOT_FOUND"}
            highest = max([x.get("number", 0) for k in ("i", "p", "dd") for x in (data.get(k) or {}).get("nodes") or []]
                          or [0])
            for x in chunk:
                if data.get(f"n{x}") or data.get(f"d{x}"):
                    continue
                if any(p[:2] in (("repository", f"n{x}"), ("repository", f"d{x}")) for p in other):
                    line("SKIP", f"{repo}#{x} not verified: GitHub answered an error for it, "
                                 f"referenced in {where_read(seen[x])}", at=seen[x])
                    continue
                status, _ = rest(f"repos/{repo}/issues/{x}")
                where = where_read(seen[x])
                shown = f"#{x}" if repo == own else f"{repo}#{x}"
                if status == 410:
                    line("WARN", f"ref: {shown} was deleted (410), referenced in {where}", "ref", at=seen[x])
                    bad += 1
                elif status == 404 and x > highest:
                    line("WARN", f"ref: {shown} resolves to nothing (404, above {repo}'s highest number, {highest}), "
                                 f"referenced in {where}", "ref", at=seen[x])
                    bad += 1
                elif status in (200, 301):
                    continue
                else:
                    line("SKIP", f"{shown} not verified: status {status or 'no answer'} at or below the highest "
                                 f"number, {highest}, referenced in {where}", at=seen[x])
    if not bad:
        line("PASS", "ref: every #N and owner/repo#N read resolves, or is not verified above")


EDITS_FIELD = f"userContentEdits(first:{EDITS}){{pageInfo{{hasNextPage}} nodes{{editedAt deletedAt diff}}}}"
HISTORY_NODE = (f"nodes{{url authorAssociation body {EDITS_FIELD} comments(first:{COMMENTS}){{pageInfo{{hasNextPage}} "
                f"nodes{{url authorAssociation body {EDITS_FIELD}}}}}}}")
HISTORY_ISSUES_Q = ("query($owner:String!,$name:String!,$cursor:String){repository(owner:$owner,name:$name){"
                    f"issues(first:{HISTORY_PAGE},after:$cursor,orderBy:{{field:CREATED_AT,direction:ASC}})"
                    f"{{pageInfo{{hasNextPage endCursor}} {HISTORY_NODE}}}}}}}")
HISTORY_PULLS_Q = HISTORY_ISSUES_Q.replace("issues(", "pullRequests(")


def check_history(owner: str, name: str, urls: set[str]) -> None:
    """`history` (#1231): a home path in a live revision of an issue's, a pull
    request's or a conversation comment's edit history, or in such a comment's
    current body (review comments on lines are not read), by
    record, revision date and form, never what followed the prefix. Deleted
    revisions are skipped, and so is a revision equal to the current body
    (FC-R01 judges that). A history or a comment list longer than one page is
    not verified. Only the records in `urls` (the --since window) are judged.
    Reads only: the check never deletes a revision; a person does, in the web UI."""
    global history_incomplete
    try:
        issues, issues_unread = read_all("history-issues", "issues", HISTORY_ISSUES_Q, owner, name)
        pulls, pulls_unread = read_all("history-pulls", "pullRequests", HISTORY_PULLS_Q, owner, name)
    except CannotRun as e:
        line("SKIP", f"history: not verified: {e}", at=())   # --all alone reads it, every record
        history_incomplete = True
        return
    recs = issues + pulls
    found = unverified = 0
    # A record GitHub answered with an error or null is not verified, never dropped (#1231 review).
    for kind, notes in (("issue", issues_unread), ("pull request", pulls_unread)):
        for note in notes:
            line("SKIP", f"history: {kind} {note}", at=())
            unverified += 1
    # An allow-list (#1323 review): only an answer in the shape asked for is read. Any
    # connection, comment or revision in another shape is not verified, never skipped;
    # the silent skips are a revision GitHub marks deleted and one equal to the body read.
    def conn(c: Any) -> list | None:
        info = c.get("pageInfo") if isinstance(c, dict) else None
        ok = isinstance(c, dict) and isinstance(c.get("nodes"), list) and isinstance(info, dict) \
            and isinstance(info.get("hasNextPage"), bool)
        return c["nodes"] if ok else None

    def skip(url: Any, what: str) -> None:
        nonlocal unverified
        line("SKIP", f"history: {url}: {what} not verified", at=())
        unverified += 1

    for rec in recs:
        if rec.get("url") not in urls:
            continue
        coms = rec.get("comments")
        nodes = conn(coms)
        if nodes is None:
            skip(rec.get("url"), "the comments (GitHub answered another shape)")
            nodes = []
        elif isinstance(coms, dict) and coms["pageInfo"]["hasNextPage"]:
            skip(rec.get("url"), f"the comments past the first {COMMENTS}")
        comments = [c for c in nodes if isinstance(c, dict) and isinstance(c.get("url"), str)
                    and isinstance(c.get("body"), str)]
        if len(comments) < len(nodes):
            skip(rec.get("url"), f"{len(nodes) - len(comments)} comment(s) in another shape")
        for c in comments:
            for r in repo_names(c["body"]):
                repo_refs.setdefault(r.casefold(), set()).add(c["url"])
            for ln, form in home_paths(c["body"]):
                line("WARN", f"history: {c['url']} line {ln}: a home path ({form}) in the comment{by(c)}", "history")
                found += 1
        for x in [rec, *comments]:
            edits = x.get("userContentEdits")
            revs = conn(edits)
            if revs is None:
                skip(x.get("url"), "the revisions (GitHub answered another shape)")
                continue
            if isinstance(edits, dict) and edits["pageInfo"]["hasNextPage"]:
                skip(x.get("url"), f"the revisions past the first {EDITS}")
            odd = 0
            for ed in revs:
                if isinstance(ed, dict) and isinstance(ed.get("deletedAt"), str):
                    continue   # deleted: GitHub keeps no text
                if not isinstance(ed, dict) or not isinstance(ed.get("diff"), str):
                    odd += 1
                    continue
                if isinstance(x.get("body"), str) and ed["diff"] == x["body"]:
                    continue   # the current body, which FC-R01 judges
                for r in repo_names(ed["diff"]):
                    repo_refs.setdefault(r.casefold(), set()).add(str(x.get("url")))
                for form in sorted({f for _, f in home_paths(ed["diff"])}):
                    line("WARN", f"history: {x.get('url')} revision of {str(ed.get('editedAt'))[:10]}: a home path "
                                 f"({form}); a person deletes it in the web UI (the edited menu, Delete revision){by(x)}",
                         "history")
                    found += 1
            if odd:
                skip(x.get("url"), f"{odd} revision(s) in another shape")
    history_incomplete = bool(unverified)
    if not found and not unverified:
        line("PASS", "history: no home path in a live revision or a conversation comment (review comments not read)")


def check(root: Path, repo: str) -> None:
    owner, name = repo.split("/", 1)
    if since:
        issues, issues_unread = read_all("issues", "issues", ISSUES_SINCE_Q, owner, name, since=since)
        pulls, pulls_unread = read_all("pulls", "pullRequests", PULLS_UPDATED_Q, owner, name, stop_before=since)
    else:
        issues, issues_unread = read_all("issues", "issues", ISSUES_Q, owner, name)
        pulls, pulls_unread = read_all("pulls", "pullRequests", PULLS_Q, owner, name)
    again = AGAIN if since else set()
    missed: list[int] = []
    gone: list[int] = []
    if again:
        have = {x.get("number") for x in issues + pulls}
        more_issues, more_pulls, missed, gone = read_again(owner, name, sorted(again - have))
        issues, pulls = issues + more_issues, pulls + more_pulls
    line("INFO", f"{repo}: {len(issues)} issues and {len(pulls)} pull requests read")
    if missed:
        line("SKIP", f"{len(missed)} records an earlier run left, not read by number, so not verified", at=missed)
    if gone:
        line("INFO", f"{len(gone)} records an earlier run left are no longer in {repo} (deleted or moved): not read again")
    global bodies_unread, unnumbered
    unnumbered = noted(issues_unread + pulls_unread) is None
    name_homes(issues + pulls)
    for what, notes in (("issue", issues_unread), ("pull request", pulls_unread)):
        for note in notes:
            line("SKIP", f"{what} {note}", at=noted([note]))
    # One not read by number is unread for every check that reads records: never a pass.
    issues_unread = issues_unread + [f"#{n}" for n in missed]
    bodies_unread = len(issues_unread) + len(pulls_unread)
    # The numbers read resolve a reference without a request; others are asked for.
    # Only the window's records are judged (--since). One with no updatedAt is judged.
    known = {x["number"] for x in issues + pulls if isinstance(x.get("number"), int)}
    read_issues = issues   # every issue read: a parent's children come from them all (#1109)
    if since:
        start, every = since, issues + pulls
        fresh = lambda x: not isinstance(x.get("updatedAt"), str) or x["updatedAt"] >= start
        older = sum(not fresh(x) and x.get("number") in again for x in every)
        line("INFO", f"judged: {sum(map(fresh, issues))} issues and {sum(map(fresh, pulls))} pull requests updated since {since[:10]}"
                     + (f", and {older} an earlier run left" if older else ""))
        issues = [i for i in issues if fresh(i) or i.get("number") in again]
        pulls = [p for p in pulls if fresh(p) or p.get("number") in again]
    items = [(i, "issue") for i in issues] + [(p, "pull request") for p in pulls]
    # Clean every body before anything reads it: hidden text judges nothing.
    commented = 0
    for x, _ in items:
        # A home path or a body's size is in the public source whatever hides it: those read the raw body.
        x["raw"] = x.get("body") or ""
        x["body"], n_inv, n_com = clean(x["raw"])
        commented += n_com > 0
        if n_inv:
            line("WARN", f"hidden: {x.get('url', '')}: {n_inv} invisible character{'s' if n_inv != 1 else ''} "
                         f"removed before judging{by(x)}", "hidden")
        if isinstance((x.get("mergeCommit") or {}).get("message"), str):
            x["mergeCommit"]["message"] = clean(x["mergeCommit"]["message"])[0]
    if commented:
        line("INFO", f"hidden: {commented} record{'s' if commented != 1 else ''} carried HTML comments, removed before "
                     "judging (a template leaves them too)")
    elif not counts.get("hidden"):
        line("PASS", "hidden: no invisible character or HTML comment in a body")

    # Facts.
    refs_by_repo: dict[str, dict[int, list[str]]] = {}
    hp = big = 0
    for x, _ in items:
        body = x.get("body") or ""
        url = x.get("url", "")
        for r, n in refs(body):
            refs_by_repo.setdefault((r or repo).casefold(), {}).setdefault(n, []).append(url)
        # Names read from the raw body: one hidden in a comment is public in the source all the same.
        before = hosts_unparsed
        for r in repo_names(x["raw"]):
            repo_refs.setdefault(r.casefold(), set()).add(url)
        if hosts_unparsed > before:
            hosts_in.add(url)
        for ln, form in home_paths(x["raw"]):
            line("WARN", f"home-path: {url} line {ln}: a home path ({form}){by(x)}", "home-path")
            hp += 1
        chars, octets = size(x["raw"])
        if max(chars, octets) >= NEAR:
            line("WARN", f"body-size: {url}: {chars} characters, {octets} UTF-8 bytes of GitHub's {LIMIT}{by(x)}",
                 "body-size")
            big += 1
    if not hp:
        line("PASS", "home-path: no home path in a body")
    if not big:
        line("PASS", f"body-size: every body under 90% of {LIMIT}, in characters and in UTF-8 bytes")
    resolve(repo.casefold(), refs_by_repo, known)
    voice(items, len(issues_unread) + len(pulls_unread))

    # Conventions.
    conv = read_conventions(root, owner)
    completed = [i for i in issues if i.get("state") == "CLOSED" and i.get("stateReason") == "COMPLETED"]

    ending, ending_from = ending_convention(conv)
    ENDED_UNDER.update(ending)
    # A convention read from the owner's .github repository has no history here: the rule
    # gets no cut-off, whatever this checkout's copy says (#1109 review).
    for rule, (_, where) in (("ending", (ending, ending_from)), ("criteria", criteria_convention(conv)),
                             ("trailer", trailer_convention(conv))):
        if any(": " in w for w in where):
            CUTOFF.pop(rule, None)
            CUTOFF.pop("unticked", None) if rule in ("ending", "criteria") else None
    if not ending:
        line("SKIP", "ending: not checked: convention not read (no file says which heading ends an issue; "
                     "plinth's default is `## Outcome`, `## Decision` for a record, written in "
                     "docs/agents/issue-tracker.md)")
    else:
        miss = 0
        shown = ", ".join(f"`{h}`" for h in sorted(ending))
        for i in completed:
            labels = i.get("labels") or {}
            got = [lb.get("name", "") for lb in labels.get("nodes") or []]
            if (labels.get("totalCount") or 0) > len(got) and not set(got) & set(KIND_LABELS):
                line("SKIP", f"ending: {i.get('url')} not verified: its labels were cut at {LABELS_PAGE}", at=[str(i.get("url"))])
                continue
            if not set(got) & set(KIND_LABELS):
                continue
            hs = [h for _, _, h in headings(i.get("body") or "")]
            if any(named(h, ending | {RECORD_HEADING}) for h in hs) or old("ending", i.get("closedAt")):
                continue
            line("WARN", f"ending: {i.get('url')} closed completed with no ending section ({shown}, "
                         f"from {', '.join(ending_from)}){by(i)}", "ending")
            miss += 1
        old_debt("ending", "completed issues")
        if not miss:
            line("PASS", f"ending: every completed task or bug{since_cut('ending')} has an ending section ({shown}, from {', '.join(ending_from)})")

    # A parent outside the window that a child inside names is read by number (#1339).
    edge, edge_unread = parents_by_number(owner, name, issues, known) if since else ([], [])
    opened = read_open(owner, name)
    name_homes(opened[0])
    # Read once, for FC-R03 in a window and the checks after it
    read_issues = read_issues + edge
    # Every issue continuity reads is cleaned, the ones outside the window too (#1331 review).
    for i in read_issues:
        if "raw" not in i:
            i["raw"] = i.get("body") or ""
            i["body"] = clean(i["raw"])[0]
    continuity(read_issues, ending, criteria_convention(conv)[0], {str(i.get("url")) for i in issues} if since else None,
               len(issues_unread) + len(pulls_unread), edge_unread, opened if since else None)
    read_issues = read_issues[:len(read_issues) - len(edge)]   # the other checks read the window's issues, as before
    not_sure(read_issues, {str(i.get("url")) for i in issues} if since else None, len(issues_unread))
    reversals(read_issues, {str(i.get("url")) for i in issues} if since else None, len(issues_unread))
    decisions_page(root, read_issues, len(issues_unread), {str(i.get("url")) for i in issues} if since else None)
    same_work(owner, name, opened)
    resolved(owner, name, opened, criteria_convention(conv)[0])
    story(owner, name, read_issues, pulls, opened, STORY_ANCHOR, STORY_WAS, STORY_SIZE)

    keys, trailer_from = trailer_convention(conv)
    if not show_all:
        line("INFO", "history: the edit history and the comments not read; --all reads them")
        judge_repo_names(repo)
        return   # the trailer INFO and the criteria list are for --all (#1108)
    if not keys:
        line("SKIP", "trailer: not checked: convention not read (no file names an AI trailer; plinth's default is "
                     "`Assisted-by: <agent>:<model>`, written in CONTRIBUTING.md)")
    else:
        none = releases = 0
        for p in pulls:
            if not p.get("merged"):
                continue
            if has_trailer(p.get("body"), keys) or has_trailer((p.get("mergeCommit") or {}).get("message"), keys) \
                    or old("trailer", p.get("mergedAt")):
                continue
            if is_release(p):
                releases += 1
                continue
            # A judgement check (#1109): only the person knows whether AI made it, so a question.
            ASKS.append(("trailer", f"trailer: {p.get('url')}: no trailer: was it made without AI?{by(p)}"))
            none += 1
        old_debt("trailer", "merged pull requests with no trailer")
        if releases:
            line("INFO", f"trailer: {releases} release pull request{'s' * (releases != 1)} with no trailer not asked about "
                         "(titled `chore(release): vX.Y.Z`, from this repository's branch `release/vX.Y.Z`)", "release-pull")
        if not none:
            line("PASS", f"trailer: every {'other ' if releases else ''}merged pull request{since_cut('trailer')} carries one ({', '.join(sorted(keys))}, "
                         f"from {', '.join(trailer_from)})")

    names, crit_from = criteria_convention(conv)
    if not names:
        line("SKIP", "criteria: not checked: convention not read (no file names an acceptance-criteria heading; "
                     "plinth's default is `## Acceptance criteria`, in the task form)")
    else:
        found = [(i, unticked_criteria(i.get("body") or "", names)) for i in completed]
        found = [(i, lns) for i, lns in found if lns]
        counts["criteria"] = len(found)
        line("INFO", f"for a person to read: {len(found)} completed issues leave acceptance criteria unticked "
                     f"(heading from {', '.join(crit_from)}); whether each ending says why is not judged")
        for i, lns in found:
            line("INFO", f"  {i.get('url')} line {', '.join(map(str, lns))}{by(i)}")

    check_history(owner, name, {str(x.get("url")) for x, _ in items})
    judge_repo_names(repo)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=(__doc__ or "").split("\n\n")[0])
    ap.add_argument("--root", default=".")
    ap.add_argument("--repo")
    ap.add_argument("--host", choices=("github", "gitlab"))
    ap.add_argument("--since", metavar="DATE|SHA", help="judge only the records updated since this date or commit")
    ap.add_argument("--all", action="store_true", help="every record, and the trailer and criteria lines too")
    ap.add_argument("--format", choices=("text", "json"), default="text")
    # floor-check records passes the run's room left (#1109): its own questions come first.
    ap.add_argument("--questions", type=int, default=3, metavar="N",
                    help="print at most N questions (default 3)")
    ap.add_argument("--cutoff", action="append", default=[], metavar="RULE=TIME",
                    help="a convention rule's cut-off (ending, criteria, trailer), a UTC time: older records are old debt")
    ap.add_argument("--conventions", action="store_true",
                    help="print each convention rule's text and file, as JSON, and judge nothing")
    # floor-check records passes the story's size, the commit recent changes start from, and the
    # decisions the last story showed, from its state file (#1109).
    ap.add_argument("--story-lines", type=int, default=STORY_LINES, metavar="N",
                    help=f"the story's lines: {STORY_LINES} (default) or {STORY_ALL}, the whole story")
    ap.add_argument("--anchor", metavar="SHA=TIME", help="recent changes since this commit and its UTC time")
    ap.add_argument("--asked", default="", metavar="KEYS",
                    help="the questions earlier runs showed, comma-separated keys (the JSON `asked`): asked after the others")
    ap.add_argument("--story-was", default="", metavar="IDS",
                    help="the decisions the last story showed, comma-separated (#N@YYYY-MM-DD), re-checked first")
    ap.add_argument("--again", default="", metavar="NUMBERS",
                    help="with --since: the issues and pull requests an earlier run left, comma-separated, judged too")
    a = ap.parse_args(argv)
    global STORY_ANCHOR, STORY_WAS, STORY_SIZE, STORY
    STORY, STORY_SIZE = None, a.story_lines
    STORY_WAS = [x for x in a.story_was.split(",") if x]
    ASKED.clear()
    ASKED.update(x for x in a.asked.split(",") if re.fullmatch(r"[0-9a-f]{16}", x))
    ASKED_NOW.clear()
    ASK_AT.clear()
    AGAIN.clear()
    AGAIN.update(int(x) for x in a.again.split(",") if re.fullmatch(r"[1-9]\d{0,9}", x))
    STORY_ANCHOR = None
    if a.anchor:
        sha, _, at = a.anchor.partition("=")
        if not (re.fullmatch(r"[0-9a-f]{7,64}", sha) and re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", at)):
            print(f"records-check: --anchor {a.anchor}: not SHA=YYYY-MM-DDTHH:MM:SSZ", file=sys.stderr)
            return 2
        STORY_ANCHOR = (sha, at)
    CUTOFF.clear()
    OLD_DEBT.clear()
    for c in a.cutoff:
        rule, _, when = c.partition("=")
        if rule in ("ending", "criteria", "trailer") and re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", when):
            CUTOFF[rule] = when
        else:
            print(f"records-check: --cutoff {c}: not RULE=YYYY-MM-DDTHH:MM:SSZ for ending, criteria or trailer",
                  file=sys.stderr)
            return 2
    if CUTOFF.get("ending") and CUTOFF.get("criteria"):   # FC-R04 needs both conventions: the later one
        CUTOFF["unticked"] = max(CUTOFF["ending"], CUTOFF["criteria"])
    if a.conventions:
        if not a.repo or not re.fullmatch(r"[\w.-]+/[\w.-]+", a.repo):
            print("records-check: --conventions needs --repo owner/name", file=sys.stderr)
            return 2
        print(json.dumps({"rules": convention_texts(read_conventions(Path(a.root), a.repo.split("/")[0], remote=False))}))
        return 0
    global show_all, collected, MAX_QUESTIONS
    show_all = a.all
    MAX_QUESTIONS = max(0, a.questions)
    collected = [] if a.format == "json" else None
    code = run(a)
    if collected is not None:
        print(json.dumps({"results": collected, "summary": summary, "error": error, "exit": code, "story": STORY,
                          "asked": ASKED_NOW, "waiting": waiting(), "read": sorted(content_read),
                          "asks": SHOWN_ASKS, "lines": SHOWN_LINES, "ending": sorted(ENDED_UNDER)}))
    return code


summary: str | None = None
error: str | None = None


def run(a: argparse.Namespace) -> int:
    global since, audited, summary, error, hosts_unparsed
    since, summary, error, hosts_unparsed = None, None, None, 0
    hosts_in.clear()
    homes.clear()
    content_read.clear()
    DRAFTABLE.clear()
    SHOWN_ASKS.clear()
    LINE_FIXES.clear()
    SHOWN_LINES.clear()
    ENDED_UNDER.clear()
    root = Path(a.root)
    if host_of(root, a.host) == "gitlab":
        line("INFO", "GitLab: not read")
        return 0
    if not a.repo or not re.fullmatch(r"[\w.-]+/[\w.-]+", a.repo):
        error = "could not run: no --repo owner/name"
        print(f"records-check: {error}", file=sys.stderr)
        return 2
    audited = a.repo
    try:
        if a.since and not a.all:
            since = since_date(a.repo, a.since)
        ASKS.clear()
        check(root, a.repo)
        ask()
    except ForeignRepository as e:
        error = f"stopped: {e}"
        print(f"records-check: {error}", file=sys.stderr)
        return 2
    except CannotRun as e:
        error = f"could not run: {e}"
        print(f"records-check: {error}", file=sys.stderr)
        return 2
    rules = ("ref", "home-path", "body-size", "hidden", "ending", "trailer", "history", "repo-name", "parent", "unticked", "unsure", "reversal", "voice", "decisions-page", "same-work", "resolved", "story")
    per = ", ".join(f"{r} {counts.get(r, 0)}" for r in rules)
    summary = (f"-- {per}; for a person to read: criteria {counts.get('criteria', 0)}; "
               f"{unchecked} rules not checked; {skips} not verified")
    if collected is None:
        print(summary)
    return 0


def since_date(repo: str, value: str) -> str:
    """--since as an ISO timestamp: a date as given, a UTC timestamp as given (the
    state file's, #1109), or a commit's committer date."""
    if re.fullmatch(r"\d{4}-\d\d-\d\d", value):
        return f"{value}T00:00:00Z"
    if re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", value):
        return value
    if re.fullmatch(r"[0-9a-f]{7,40}", value):
        status, data = rest(f"repos/{repo}/commits/{value}")
        date = (((data or {}).get("commit") or {}).get("committer") or {}).get("date") if isinstance(data, dict) else None
        if status == 200 and isinstance(date, str):
            return date
        raise CannotRun(f"--since {value}: the commit could not be read (status {status or 'no answer'})")
    raise CannotRun(f"--since {value}: neither a date (YYYY-MM-DD), a UTC time nor a commit")


if __name__ == "__main__":
    sys.exit(main())
