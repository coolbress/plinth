"""floor-check: The network, and the public write gate (#1119).

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import http.client
import json
import os
import re
import shutil
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from . import core, registry, render

# ── network ──────────────────────────────────────────────────────────────


# One repository per run (#1119): every API call names the audited
# repository, its owner's `.github` (what GitHub inherits), plinth or the
# template plinth pins, and nothing else. The checker reads text other people
# can write; a call to any other repository is a defect or an injection, and
# it stops the run before it is made.
audited: str | None = None


class ForeignRepository(Exception):
    """An API call naming a repository this run does not audit."""


def allowed_repositories() -> set[str]:
    allowed = {core.PLINTH_REPO.lower()}
    pin = leftovers.new_project_pin()
    if pin:
        allowed.add(pin[0].lower())
    if audited:
        allowed |= {audited.lower(), f"{audited.split('/')[0]}/.github".lower()}
    return allowed


def guard_repository(path: str, prefix: str = "repos/") -> None:
    """Stop the run when `path` names a repository other than the allowed
    ones: `repos/<owner>/<name>` on GitHub, `projects/<owner%2Fname>` on GitLab."""
    if prefix == "repos/":
        m = re.match(r"repos/([^/?#]+)/([^/?#]+)", path)
        slug = f"{m.group(1)}/{m.group(2)}" if m else None
    else:
        m = re.match(r"projects/([^/?#]+)", path)
        slug = urllib.parse.unquote(m.group(1)) if m else None
    if slug is not None and slug.lower() not in allowed_repositories():
        raise ForeignRepository(f"a request for {slug} ({path.split('?')[0]}), which this run does not audit "
                                f"(--repo {audited or 'not given'})")
    if slug is not None:
        repositories_read.add(slug.lower())


# ── the public write gate (#1119) ───────────────────────────────────────
# Every public write (a pull-request body, an issue append) goes through
# public_write(). The text is the checker's own values in fixed templates; the
# gate refuses it when it holds what a record, an injected instruction or this
# machine could have put there, and says which rule and on which line, never
# the match. It reads the whole text, not line by line: Markdown and HTML
# both span lines. Links are allowed only as plain URLs into the audited
# repository; every other link form is refused, whatever it points at.
repositories_read: set[str] = set()   # every slug a request named, lowercased (guard_repository)


class WriteRefused(Exception):
    def __init__(self, kind: str, reasons: list[str]):
        super().__init__(f"{kind} not written: " + "; ".join(reasons))
        self.kind, self.reasons = kind, reasons


OUTSIDE = "a link outside the audited repository"
LOCAL_NAME = "this machine's user, host, account or folder name"
# The one boundary of every rule that matches a name, a path or a value (#1293):
# a match may not continue a word of letters, digits or hyphens on either side.
# Anything else beside it, Markdown emphasis (`_`, `*`), a code span, brackets,
# a dot or a slash, is no boundary of the name, so it does not hide it.
WRITE_LEFT, WRITE_RIGHT = r"(?<![A-Za-z0-9-])", r"(?![A-Za-z0-9-])"
WRITE_RULES = (
    ("an image", re.compile(r"!\[", re.IGNORECASE)),
    ("an HTML comment", re.compile(r"<!--")),
    # Any `<`: a tag, a tag split across lines, or an autolink. A `<` in code is refused too.
    ("HTML or an autolink", re.compile(r"<")),
    ("a Markdown link", re.compile(r"\]\s*[(\[]|^[ \t]{0,3}\[[^\]\n]+\]:", re.MULTILINE)),
    (OUTSIDE, re.compile(r"\b(?:mailto|xmpp|javascript|data|vbscript|file|ftp|tel|irc):(?=\S)|www\.", re.IGNORECASE)),
    ("an email address", re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]*[A-Za-z]")),
    ("a token prefix", re.compile(r"(?<![A-Za-z0-9])(?:ghp_|github_pat_|gho_|ghu_|ghs_|ghr_|sk-ant-|glpat-)")),
    # After the prefix, Markdown or quotes before the name (`~/`x`/`, `/Users/(x)`), or a
    # line break, do not hide it (#1293 review); the prefix is read in any case.
    # A prefix that starts with `/` is its own boundary, so it is read anywhere, after a
    # letter too (`/mnt/c/Users/x`, `/var/home/x`); `~/` and `C:\Users\` take WRITE_LEFT.
    ("a home path", re.compile(r"(?:(?i:/Users/|/home/)|" + WRITE_LEFT + r"(?:[A-Za-z]:[\\/](?i:Users)[\\/]|~/))"
                               r"[\s`'\"<>()\[\]*_]*?[^\s/\\`'\"<>()\[\]]")),
    # Text GitHub renders as another character: an entity (`&#126;` is `~`) or an
    # escape (`\#` is `#`) can spell what the rules read, so neither is written.
    ("an HTML entity", re.compile(r"&(?:#\d+|#x[0-9a-f]+|[a-z][a-z0-9]*);", re.IGNORECASE)),
    ("a backslash escape", re.compile(r"\\[!-/:-@\[-`{-~]")),
)
WRITE_URL = re.compile(r"[A-Za-z][\w+.-]*://[^\s<>()\[\]`'\"]*|(?<![:/\w])//[^\s<>()\[\]`'\"]+")
# Another repository named the way GitHub or GitLab links it: owner/name (or a
# GitLab group path) before #N, !N or @<sha>, or after github.com/.
WRITE_SLUG = re.compile(WRITE_LEFT + r"((?:[A-Za-z0-9][\w.-]*/)+[\w.-]+?)(?=[#!]\d|@[0-9a-f]{7})"
                        r"|github\.com/([A-Za-z0-9][\w-]*/[\w.-]+)", re.IGNORECASE)
WRITE_WORD = re.compile(r"[^\s,;:()\[\]{}'\"`/\\]+")   # a path's parts, on Windows too
LOCAL_NAMES_SKIPPED = {"root", "runner"}


def local_names() -> set[str]:
    """This machine's user and host names, which no public write holds."""
    import getpass
    import socket
    names = set()
    for get in (getpass.getuser, socket.gethostname):
        try:
            n = get()
        except (OSError, KeyError):
            continue
        names |= {n, n.split(".", 1)[0]}
    # Two characters and up: a one-letter name is also a word of the text ("a").
    return {n for n in names if len(n) >= 2 and n.lower() not in LOCAL_NAMES_SKIPPED}


def template_chars() -> set[str]:
    """The characters outside printable ASCII that the checker's fixed message text uses."""
    return {ch for e in registry.REGISTRY.values() for t in e["messages"].values() for ch in t if not " " <= ch <= "~"}


def template_words() -> set[str]:
    """Every word of the checker's fixed message text, lowercased."""
    return {w.lower().strip(".") for e in registry.REGISTRY.values() for t in e["messages"].values()
            for w in WRITE_WORD.findall(re.sub(r"\{[^{}]*\}", " ", t))}


# Placeholders that hold an identity: kept whole whatever their length or
# words, since a login may be a common word or a number.
IDENTITY_PLACEHOLDERS = {"login", "user", "account", "host"}
MACHINE_MIN = 2   # the shortest machine value or word kept: see machine_values


def machine_values(rs: list[dict]) -> set[str]:
    """What a machine-area result filled into its message: each captured
    value whole (two characters or more, or any identity placeholder's),
    and each of its words of two characters or more that the checker's fixed
    text does not hold (a login inside a composite value, a path's parts).
    Two is the minimum (#1293): a one-character word ("a", "I", "x") would
    refuse nearly every text, so a one-character folder of a machine path
    (`/tmp/x/`) is let through; a two-character one (`/tmp/xy/`) is not. The values are what lies
    between the template's fixed words; when the message does not match the
    template, every word of it counts."""
    fixed = template_words()
    out: set[str] = set()
    for r in rs:
        e = registry.REGISTRY.get(r["id"])
        if e is None or e["area"] != "G":
            continue
        msg = r["msg"]
        prefix = f"kept by choice ({r['kept']['reason']}): " if r.get("kept") else ""
        if prefix and msg.startswith(prefix):
            msg = msg[len(prefix):]
        tpl = e["messages"].get(r.get("key") or "", "")
        m = re.fullmatch("(.*?)".join(re.escape(p) for p in re.split(r"\{[^{}]*\}", tpl)), msg, re.DOTALL) if tpl else None
        names = re.findall(r"\{([^{}]*)\}", tpl)
        for name, v in (zip(names, m.groups()) if m and m.groups() else [("", msg)]):
            whole = v.strip().lower()
            if whole and (len(whole) >= MACHINE_MIN or name.split(".")[0].split("!")[0] in IDENTITY_PLACEHOLDERS):
                out.add(whole)
            out |= {w for w in (x.lower().strip(".") for x in WRITE_WORD.findall(v))
                    if len(w) >= MACHINE_MIN and w not in fixed and not w.isdigit()}
    return out


def as_shown(text: str) -> str:
    """`text` as GitHub shows its words: emphasis and code markers taken out,
    and a doubled `/` in a path made one (not a URL's `://`)."""
    return re.sub(r"(?<![:/])/{2,}", "/", re.sub(r"[*_`]", "", text))


def write_refusals(text: str, repo: str, machine: frozenset[str] | set[str] = frozenset(),
                   names: set[str] | None = None) -> list[str]:
    """Why `text` may not be written in `repo`'s records: one reason per rule
    and line, naming neither the match nor the value."""
    repo_l = repo.lower()
    own = f"https://github.com/{repo_l}"
    names = local_names() if names is None else names
    found: list[tuple[int, str]] = []

    def at(i: int, why: str) -> None:
        found.append((text.count("\n", 0, i) + 1, why))

    for why, rx in WRITE_RULES:
        for m in rx.finditer(text):
            at(m.start(), why)
    # Only printable ASCII and the characters the checker's own text uses are
    # written (#1293 review): an invisible, a fullwidth or a look-alike character
    # can spell a name no rule reads, and no list of them is ever whole.
    allowed = template_chars()
    for m in re.finditer(r"[^\x20-\x7e\n]", text):
        if m.group(0) not in allowed:
            at(m.start(), "a character outside the checker's own text")
    for m in WRITE_URL.finditer(text):
        u = m.group(0).lower()
        rest = u[len(own):]
        if not (u.startswith(own) and (rest == "" or rest[0] in "/?#")) \
                or re.search(r"/\.\.?(?:[/?#]|$)|%2e", rest):
            at(m.start(), OUTSIDE)
    # A URL is judged whole above; its path is no slug (`github.com/o/r#5` read
    # from after `//` would name `github.com/o/r`). Blanked to the same length.
    # Only a URL's scheme and host are blanked: its path, query and fragment are
    # read for a slug like any text (#1293 review: `github.com/o/r?x/y#3`).
    def host_only(u: re.Match) -> str:
        head = re.match(r"[^/]*//[^/?#]*", u.group(0))
        n = len(head.group(0)) if head else 0
        return " " * n + u.group(0)[n:]
    for m in WRITE_SLUG.finditer(WRITE_URL.sub(host_only, text)):
        if (m.group(1) or m.group(2)).lower() != repo_l:
            at(m.start(), "another repository's slug")
    # The audited repository's own name is public: its owner may be this
    # machine's user or the gh login, and a link to it is not a leak. Only
    # the whole slug is blanked, and only a name or value that is the owner
    # exactly is let through: a longer one holding it (`owner.local`) is not.
    def blank(m: re.Match) -> str:
        return " " * len(m.group(0))   # same length: offsets still name the line

    owner = repo.split("/", 1)[0].lower()
    plain = re.sub(WRITE_LEFT + re.escape(repo) + WRITE_RIGHT, blank, text, flags=re.IGNORECASE)
    names = {x for x in names if x.lower() != owner}
    machine = {v for v in machine if v not in (owner, repo.lower())}
    for x in names:
        # Bounded as machine values are: `_name_` emphasis does not hide it.
        for m in re.finditer(WRITE_LEFT + re.escape(x) + WRITE_RIGHT, plain, re.IGNORECASE):
            at(m.start(), LOCAL_NAME)
    # Every machine value, wherever it stands: Markdown markers or punctuation
    # around it (`**login**`, `login!`) do not hide it.
    for v in sorted(machine):
        for m in re.finditer(WRITE_LEFT + re.escape(v) + WRITE_RIGHT, plain, re.IGNORECASE):
            at(m.start(), "a value from the machine area")
    out = [f"line {n}: {w}" for n, w in dict.fromkeys(sorted(found))]
    # Read again as GitHub shows it (#1293 review): emphasis and code markers
    # inside a word (`ali**c**e`, `/Us**er**s/`) and a doubled `/` in a path do
    # not hide what they split. What that adds is refused too.
    shown = as_shown(text)
    if shown != text:
        out += [r for r in write_refusals(shown, repo, machine, names) if r not in out]
    return out


def public_write(kind: str, text: str, *, plan: bytes, repo: str, public: bool, send,
                 visibility=None, rs: list[dict] | None = None, names: set[str] | None = None):
    """Send `text` (`send(text)`) as `kind` in `repo`, or raise WriteRefused.
    Refused: bytes other than the approved `plan`'s; a public `repo` in a run
    that read a repository not known to be public (`visibility(slug)` is
    True for private, None for unknown); and what write_refusals names."""
    reasons = []
    if text.encode("utf-8") != plan:
        reasons.append("its bytes differ from the approved plan")
    if public:
        look = visibility or repository_is_private
        if any(look(s) is not False for s in sorted(repositories_read - {repo.lower()})):
            reasons.append("this run read a repository that is private or not known to be public, and "
                           f"{repo} is public")
    reasons += write_refusals(text, repo, machine_values(registry.results if rs is None else rs), names)
    if reasons:
        raise WriteRefused(kind, reasons)
    return send(text)


def repository_is_private(slug: str) -> bool | None:
    """True or False from GitHub's `private`, None when not read."""
    got = api(f"repos/{slug}", True)
    return got["private"] if isinstance(got, dict) and isinstance(got.get("private"), bool) else None


ABSENT = object()   # 404: the resource does not exist
ERROR = object()    # anything else went wrong: do not conclude


def json_pages(text: str):
    """The answer `gh api --paginate` prints: one JSON value per page, one
    after another ("Each page is a separate JSON array or object", gh api
    --help). One value is returned as it is; several arrays are one list. A
    value that is not an array among several pages is a ValueError: no page
    of it is guessed at."""
    dec, i, pages = json.JSONDecoder(), 0, []
    while True:
        while i < len(text) and text[i].isspace():
            i += 1
        if i == len(text):
            break
        value, i = dec.raw_decode(text, i)
        pages.append(value)
    if len(pages) == 1:
        return pages[0]
    if pages and all(isinstance(p, list) for p in pages):
        return [x for p in pages for x in p]
    raise ValueError(f"{len(pages)} pages, not all of them arrays")


NEXT_LINK = re.compile(r'<([^>]+)>;\s*rel="next"')


# GitHub's own words for a 403, by the path asked (#1343): what the plan
# refuses is a fact a line can say, where any other ERROR is only unread.
REFUSALS: dict[str, str] = {}
PLAN_REFUSAL = "make this repository public"


def api(path: str, network: bool, paginate: bool = False):
    """GET api.github.com/<path>. Returns the JSON, ABSENT on 404, ERROR when
    offline or on any other failure. FLOOR_CHECK_API_DIR serves fixtures.

    Through `gh api` when gh is installed: the skill runs on the owner's
    machine, where the token lives in gh's keychain and never in the
    environment, and bypass actors are visible only to that token. Anything
    but a 404 from gh (not logged in, offline) falls back to a plain request.
    A path naming a repository the run does not audit stops it first."""
    guard_repository(path)
    fixture_dir = os.environ.get("FLOOR_CHECK_API_DIR")
    if fixture_dir:
        f = Path(fixture_dir) / (path + ".json")
        if not f.is_file():
            return ABSENT
        # Unparseable is ERROR, as an answer gh cannot parse is below: how a
        # fixture says the API failed.
        try:
            return json.loads(render.read(f))
        except ValueError:
            return ERROR
    if not network:
        return ERROR
    if shutil.which("gh"):
        try:
            # --paginate: GitHub returns 30 per page by default, and a repository
            # with the door's labels plus GitHub's own defaults is over that
            # (33 measured on plinth-template). One page would report labels
            # missing that are there.
            cmd = ["gh", "api", path] + (["--paginate"] if paginate else [])
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=30, check=False)
        except (OSError, subprocess.TimeoutExpired):
            r = None
        if r is not None and r.returncode == 0:
            # A 204 has no body (repos/{r}/vulnerability-alerts answers so when on): an empty object.
            if not r.stdout.strip():
                return {}
            try:
                return json_pages(r.stdout) if paginate else json.loads(r.stdout)
            except ValueError:
                return ERROR
        if r is not None and "HTTP 404" in r.stderr:
            return ABSENT
        if r is not None and "HTTP 403" in r.stderr:
            # GitHub's words for the refusal are kept (#1343); the plain
            # request below is still made, as for any answer but a 404.
            m = re.search(r"gh: (.+?) \(HTTP 403\)", r.stderr)
            if m:
                REFUSALS.setdefault(path, m.group(1).strip())
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    url: str | None = f"https://api.github.com/{path}"
    pages: list = []
    try:
        # With paginate, each page's `Link: <…>; rel="next"` is followed, as
        # gh does; a page that is not an array ends it as an ERROR.
        while url is not None and len(pages) < 100:
            req = urllib.request.Request(url)
            req.add_header("Accept", "application/vnd.github+json")
            if token:
                req.add_header("Authorization", f"Bearer {token}")
            with urllib.request.urlopen(req, timeout=20) as resp:
                body = resp.read().decode()
                link = NEXT_LINK.search(resp.headers.get("Link") or "") if paginate else None
            value = json.loads(body) if body.strip() else {}
            if not paginate or (link is None and not pages):
                return value
            if not isinstance(value, list):
                return ERROR
            pages.append(value)
            url = link.group(1) if link else None
        return ERROR if url is not None else [x for p in pages for x in p]
    except urllib.error.HTTPError as e:
        if e.code == 403:
            try:
                said = json.loads(e.read().decode("utf-8", "replace")).get("message")
            # A body cut short (http.client.IncompleteRead) is no words: the 403 stays an ERROR (#1343 review).
            except (OSError, ValueError, AttributeError, http.client.HTTPException):
                said = None
            if isinstance(said, str):
                REFUSALS.setdefault(path, said.strip())
        return ABSENT if e.code == 404 else ERROR
    # http.client.InvalidURL (a space or a control character in the path) is
    # an HTTPException, not a ValueError, and on Python 3.9 a read that times
    # out raises socket.timeout, an OSError: any request that cannot be built,
    # sent or read is an answer of ERROR, never a crash of the run (#1263).
    except (OSError, ValueError, http.client.HTTPException):
        return ERROR


def inherited_file(owner: str | None, path: str, network: bool):
    """A file from the owner's .github repository: its text, ABSENT or ERROR."""
    if owner is None:
        return ERROR
    data = api(f"repos/{owner}/.github/contents/{path}", network)
    if data in (ABSENT, ERROR) or not isinstance(data, dict):
        return data if data in (ABSENT, ERROR) else ERROR
    import base64
    return base64.b64decode(data.get("content", "")).decode("utf-8", errors="replace")


# The areas this one calls that read it at import time load after it (#1521).
from . import leftovers
