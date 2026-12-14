"""floor-check: The records (#1109): the state file, the windows, the changelog and the story's anchor.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import datetime
import json
import os
import re
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path

from . import registry

# records-check.py's rule names, and the id each comes out as.
RECORD_RULES = {"home-path": "FC-R01", "ending": "FC-R11", "ref": "FC-R12", "body-size": "FC-R12",
                "trailer": "FC-R13", "criteria": "FC-R14", "parent": "FC-R03", "unticked": "FC-R04", "unsure": "FC-R18", "reversal": "FC-R02", "voice": "FC-R19", "decisions-page": "FC-R05", "same-work": "FC-R08", "resolved": "FC-R10", "story": "FC-R09", "questions": "FC-R00", "old-debt": "FC-R00", "release-pull": "FC-R00",
                "hidden": "FC-R15", "history": "FC-R16", "repo-name": "FC-R17"}
RECORD_STATES = {"PASS": "pass", "WARN": "warn", "INFO": "info", "SKIP": "unknown"}


def records_state_path(repo: str) -> Path:
    """The records' state file (#1109), outside the repository, beside floor-report's note:
    the same folder name, `%`, `-` and `/` percent-encoded in the owner and the repository (#1225)."""
    base = os.environ.get("XDG_CACHE_HOME") or str(Path.home() / ".cache")
    owner, _, name = repo.partition("/")
    enc = lambda x: x.replace("%", "%25").replace("-", "%2D").replace("/", "%2F")
    return Path(base) / "plinth" / f"github-{enc(owner)}-{enc(name)}" / "records.json"


# The state file's start for "every record again": a run that read every record (no start)
# and left questions or records unread keeps them for the next run (#1350 review).
EVERY_AGAIN = "1970-01-01T00:00:00Z"

# Decided 2026-12-13 (#1109): the window moves forward, and the records a run leaves (not
# verified, or with a question waiting) are read again by number, at most this many. Over it
# the window is kept, so nothing is dropped. A page of 20 is one query.
AGAIN_MAX = 200


def records_again(d: dict) -> list[int] | None:
    """The numbers the state file says to read again: [] when it names none, None when its list
    is not one this version writes (its window is then not trusted either)."""
    got = d.get("again", [])
    ok = isinstance(got, list) and len(got) <= AGAIN_MAX and all(type(x) is int and x > 0 for x in got)
    return got if ok else None


def write_state(path: Path, state: dict) -> None:
    """The window and the numbers to read again go in one write: a new file takes the old one's
    place whole, so a write cut short leaves the last run's."""
    path.parent.mkdir(parents=True, exist_ok=True)
    new = path.with_name(f"{path.name}.{os.getpid()}.new")
    try:
        new.write_text(json.dumps(state) + "\n")
        os.replace(new, path)
    except OSError:
        new.unlink(missing_ok=True)
        raise


def records_cutoffs(root: Path, base: list[str]) -> list[str]:
    """Each convention rule's cut-off (#1109): when any of its texts, as records-check.py reads
    them from this checkout's own files, first entered the history in any file (`git log -S`
    with no path, so a rule moved between files keeps its first date), the earliest of the
    author and committer times (a rewrite moves only the second). A merge commit is read against
    its first parent, so a rule first written in the merge itself is dated by it (#1379). Always the earliest, so as
    little as possible counts as old debt. A shallow clone's history is cut, a rule whose text
    no commit added has none, and one read that fails gives the rule none: every record of
    that rule is then judged, never counted away (#1109 review). Returns the --cutoff args."""
    try:
        r = subprocess.run([*base, "--conventions"], capture_output=True, text=True, timeout=120, check=False)
        rules = json.loads(r.stdout).get("rules") or {}
        shallow = experimental.git(root, "rev-parse", "--is-shallow-repository", capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired, ValueError, AttributeError):
        registry.emit("FC-R00", "info", "line", {"msg": "old debt: the conventions' history not read, so every record is judged"})
        return []
    if shallow.returncode != 0 or shallow.stdout.strip() != "false":
        registry.emit("FC-R00", "info", "line", {"msg": "old debt: this checkout's history is shallow or not read, so every "
                                               "record is judged"})
        return []
    args, shown = [], []
    # Every commit with its earlier time, read once: what a slow search is narrowed to.
    commits: list[tuple[int, str]] = []

    def earliest(pick: list[str], until: int | None) -> int | None:
        """The earliest time a commit the search finds has, among those up to `until`; raises when not read."""
        walk = [] if until is None else ["--no-walk", "--stdin"]
        g = experimental.git(root, "log", "--no-textconv", "--diff-merges=first-parent", "--no-patch",
                "--format=%at %ct", *pick, *walk, capture_output=True, text=True, timeout=120,
                input="".join(f"{c}\n" for t, c in commits if t <= until) if until is not None else None)
        if g.returncode != 0:
            raise ValueError("git log failed")
        return min((min(int(a), int(c)) for a, c in (ln.split() for ln in g.stdout.splitlines())), default=None)

    for rule in ("ending", "criteria", "trailer"):
        times: list[tuple[int, str]] = []
        failed = False
        found: dict[str, int | None] = {}   # this rule's searches made, by pattern: files share a name
        # The texts first (a second or two each). A pattern takes minutes over a whole history, and
        # only a commit no later than the earliest found can change the answer, so it reads those alone.
        for item in sorted(rules.get(rule) or [], key=lambda x: "regex" in x):
            if "unsure" in item:   # a name the history search cannot hold for certain: no cut-off
                failed = True
                break
            try:
                if "regex" in item:
                    if not commits:
                        g = experimental.git(root, "log", "--format=%H %at %ct", capture_output=True, text=True, timeout=120)
                        if g.returncode != 0:
                            raise ValueError("git log failed")
                        # A commit with a time git cannot read is always searched: 0 is no later than any.
                        commits = [(min(map(int, at)) if len(at) == 2 else 0, h)
                                   for h, *at in (ln.split() for ln in g.stdout.splitlines())]
                    pick = ["--pickaxe-regex", "-i", f"-S{item['regex']}"]
                    until = min(times)[0] if times else None
                else:
                    pick, until = [f"-S{item['text']}"], None
                if pick[-1] not in found:
                    found[pick[-1]] = earliest(pick, until)
                t = found[pick[-1]]
            except (OSError, subprocess.TimeoutExpired, KeyError, TypeError, ValueError):
                failed = True
                break
            if t is not None:
                times.append((t, item["path"]))
        if failed:
            shown.append(f"{rule} not read")
        elif times:
            t, path = min(times)
            when = datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            args += ["--cutoff", f"{rule}={when}"]
            shown.append(f"{rule} {when[:10]} ({path})")
    registry.emit("FC-R00", "info", "line", {"msg": "cut-off: " + ("; ".join(shown) if shown else "none read, so every "
                                                          "record is judged") + "; older records are old debt"})
    return args


def records_window(repo: str, since: str | None, every: bool) -> tuple[str | None, str, bool]:
    """The window `floor-check records` judges, where it came from, and whether
    the run may move the state file forward: --all (every record, yes), --since
    (no: a window the person chose would leave a gap before it), the last run's
    time from the state file, or with none the last 90 days. A state file that
    cannot be read, or that names another repository, counts as none."""
    if every:
        return None, "every record (--all)", True
    if since:
        return since, f"records updated since {since} (--since; the state file's window is left as it is)", False
    try:
        d = json.loads(records_state_path(repo).read_text())
        when = d.get("when") if d.get("repo") == repo and records_again(d) is not None else None
    except (OSError, ValueError, AttributeError):
        when = None
    if when == EVERY_AGAIN:
        return None, "every record again: the last run left questions or records for this one (the state file)", True
    if isinstance(when, str) and re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", when):
        return when, f"records updated since the last run, {when}", True
    start = (adoption_record.today() - datetime.timedelta(days=90)).isoformat()
    return start, f"records updated in the last 90 days, since {start} (no earlier run on this machine)", True


# A bare #N right after owner/name#M in one list: likely that repository's N (#1109, FC-R06).
QUALIFIED_THEN_BARE = re.compile(r"(?<![\w/.-])([A-Za-z0-9][\w.-]*/[\w.-]+)#\d+((?:\s*(?:,|;|\band\b|&)\s*#\d+)+)")
QUALIFIED = re.compile(r"(?<![\w/.-])([A-Za-z0-9][\w.-]*/([\w.-]+))#\d")


def bare_names(text: str, own: str | None) -> tuple[dict[str, str], re.Pattern | None]:
    """`name #N` with the owner left out (`plinth-template #16`), for a name CHANGELOG.md itself writes as
    `owner/name#N` elsewhere, with one owner: any other word before a number is only a word (#1109).
    Never the audited repository's own name, whoever its owner is (a fork names the original's), so
    nothing when `own` is not known. Returns each name's `owner/name`, and the pattern."""
    owners: dict[str, set[str]] = {}
    for slug, name in QUALIFIED.findall(text) if own else ():
        owners.setdefault(name, set()).add(slug)
    one = {n: min(s) for n, s in owners.items() if len(s) == 1 and n.lower() != (own or "").rpartition("/")[2].lower()}
    return one, re.compile(rf"(?<![\w/.-])({'|'.join(map(re.escape, sorted(one, key=len, reverse=True)))})\s*"
                           r"(#\d+(?:\s*(?:,|;|\band\b|&)\s*#\d+)*)") if one else None


# A release heading in the forms changelogs use: `## [1.2.0]`, `## [v1.2.0]`, `## v1.2.0 (date)`,
# `# [1.2.0](link)` (semantic-release). Any other `#`/`##` heading but the title and Unreleased is
# a section not recognised, which leaves FC-R07 unread, never a pass (#1109 review).
RELEASE_HEADING = re.compile(r"^#{1,2}\s+\[?v?\d+\.\d+\.\d+")
SECTION_HEADING = re.compile(r"^#{1,2}\s+(.*)$")
# A version in a heading of any level or indent, or at the start of a line (a heading underlined below
# it): under Unreleased, a release the two patterns above leave inside it. No line from there is drafted.
RELEASE_INSIDE = re.compile(r"^\s{0,3}(?:#{1,6}\s.*|[\[*v]*)\d+\.\d+\.\d+")


def code_fence_lines(lines: list[str]) -> tuple[set[int], bool]:
    """The lines inside fenced code (fence lines included), by CommonMark's
    rules in one place (#1338 review, the #1316 rule): an opening fence is up
    to three spaces then three or more backticks or tildes (a backtick fence's
    info string holds no backtick); a closing fence is the same character, at
    least as long, followed by nothing but whitespace. Also whether a fence
    was left open at the end, which leaves the rest of the file uncertain.
    #1322 may read Markdown with a parser instead; this is the one place."""
    inside: set[int] = set()
    fence: str | None = None
    for i, ln in enumerate(lines):
        if fence is None:
            m = re.match(r"^ {0,3}(`{3,}|~{3,})(.*)$", ln)
            if m and not (m.group(1)[0] == "`" and "`" in m.group(2)):
                fence = m.group(1)
                inside.add(i)
            continue
        inside.add(i)
        m = re.match(r"^ {0,3}(`{3,}|~{3,})[ \t]*$", ln)
        if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence):
            fence = None
    return inside, fence is not None


QUESTIONS_PER_RUN = 3   # #1109: one cap for a `floor-check records` run, its local reads and records-check together


def check_changelog_records(root: Path, room: int = QUESTIONS_PER_RUN, own: str | None = None) -> tuple[int, int, list[dict]]:
    """FC-R06 and FC-R07 (#1109), local reads of CHANGELOG.md and git's tags,
    questions for the person, at most three between them. FC-R07: release
    sections and no tag; sections none of which is a recognisable release
    are not verified, never a pass. FC-R06: a bare `#N` right after
    `owner/name#M` in one list, or after such a repository's name alone (bare_names; not `own`,
    the audited one), read per section with its lines joined (a list may wrap), outside code.
    No CHANGELOG.md: both an INFO. Returns the questions asked, those left over, and the corrected line of each asked about under Unreleased, for offer_drafts: a released
    section is never drafted."""
    path = root / "CHANGELOG.md"
    if not path.is_file():
        for cid in ("FC-R06", "FC-R07"):
            registry.emit(cid, "info", "line", {"msg": "no CHANGELOG.md: not read"})
        return 0, 0, []
    sections: list[tuple[str, list[tuple[int, str]]]] = [("top", [])]
    releases, other, titled = 0, 0, False
    all_lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    code, unclosed = code_fence_lines(all_lines)
    if unclosed:
        # A fence left open: the rest is code by CommonMark, or a mistake; neither check is judged.
        for cid, rule in (("FC-R06", "changelog"), ("FC-R07", "tags")):
            registry.emit(cid, "info", "line", {"msg": f"{rule}: CHANGELOG.md has a code fence that never closes: not judged"})
        return 0, 0, []
    for i, ln in enumerate(all_lines):
        if i in code:
            continue
        m = SECTION_HEADING.match(ln)
        if m:
            title = m.group(1).strip()
            sections.append((re.sub(r"^\[([^\]]+)\].*", r"\1", title), []))
            if RELEASE_HEADING.match(ln):
                releases += 1
            elif ln.startswith("# ") and not titled:
                titled = True   # the file's one title
            elif not re.match(r"^\[?unreleased\]?\b", title, re.IGNORECASE):
                other += 1      # any other section, either level, is one not recognised
            continue
        sections[-1][1].append((i, ln))
    asks: list[str] = []
    tags = leftovers.git_lines(root, "tag", "--list")
    if tags is None:
        registry.emit("FC-R07", "info", "line", {"msg": "tags: git's tags not read"})
    elif not releases and other:
        registry.emit("FC-R07", "info", "line", {"msg": f"tags: {other} sections and none a release heading this check "
                                               "knows: tags not judged"})
    elif releases and not tags:
        asks.append("FC-R07")
        registry.emit("FC-R07", "review", "line", {"msg": f"tags: CHANGELOG.md has {releases} release section"
                                                 f"{'s' if releases != 1 else ''} and git has no tag: tag them, "
                                                 "or write why not?"},
             reader="the person, who knows how releases are cut")
    else:
        registry.emit("FC-R07", "pass", "line", {"msg": f"tags: {len(tags)} tag{'s' if len(tags) != 1 else ''} beside "
                                               f"{releases} release section{'s' if releases != 1 else ''}"})
    refs: list[tuple[str, tuple[int, int, str, int] | None]] = []   # the question; line, column, slug and cut of a fix
    prose = "\n".join(x for _, lines in sections for _, x in lines)
    slug_of, alone = bare_names(prose, own)
    for name, lines in sections:
        text = " ".join(x.strip() for _, x in lines)   # a list wrapped over lines is read whole
        place = [(i, k) for i, x in lines for k in [*range(len(x) - len(x.lstrip()), len(x.rstrip())), -1]] if lines else []
        until = next((i for i, x in lines if RELEASE_INSIDE.match(x)), len(all_lines)) if name.lower() == "unreleased" else 0
        seen: set[tuple[int, int]] = set()   # a number both patterns match (a repository named `and`) is the list's
        found = [*QUALIFIED_THEN_BARE.finditer(text), *(alone.finditer(text) if alone else ())]
        for q in sorted(found, key=lambda q: q.start()):
            (at, col), to = place[q.start()], place[q.start(2)][0]
            if q.re is alone and to != at and (to != at + 1 or all_lines[at].lstrip().startswith("#")):
                continue   # a blank line or a heading's end between the name and the number: two sentences
            slug = slug_of.get(q.group(1), q.group(1))
            after = q.group(1) if slug != q.group(1) else f"{slug}#..."
            for b in re.finditer(r"#(\d+)", q.group(2)):
                n, (i, k) = b.group(1), place[q.start(2) + b.start()]
                if (i, k) in seen:
                    continue
                seen.add((i, k))
                # The corrected line writes the whole reference in place of the name alone, when they are on one line.
                cut = k - col if slug != q.group(1) and not b.start() and at == i else 0
                refs.append((f"changelog: [{name}] names #{n} right after {after}: is it {slug}#{n}?", (i, k, slug, cut) if i < until else None))
    left = max(0, room - len(asks))   # the room this read was given; the caller counts what is left over
    fixes: dict[int, dict] = {}   # two numbers asked about on one line are one corrected line
    for msg, fix in reversed(refs[:left]):   # from the right, so a column read before still holds
        if fix:
            i, k, slug, cut = fix
            d = fixes.setdefault(i, {"file": "CHANGELOG.md", "line": i + 1, "text": all_lines[i], "why": "", "when": ""})
            n = re.match(r"#\d+", d["text"][k:]).group(0)   # type: ignore[union-attr]
            d.update(text=d["text"][:k - cut] + slug + d["text"][k:], when=f"if {n} is {slug}'s" + (", and " + d["when"][3:] if d["when"] else ""))
    for msg, _ in refs[:left]:
        registry.emit("FC-R06", "review", "line", {"msg": msg}, reader="the person, who knows which repository it meant")
    if not refs:
        registry.emit("FC-R06", "pass", "line", {"msg": "changelog: no bare #N follows another repository's reference"})
    return len(asks) + min(len(refs), left), max(0, len(refs) - left), [fixes[i] for i in sorted(fixes)]


def story_anchor(root: Path, prev: str | None) -> tuple[list[str], str | None]:
    """The commit the story's recent changes start from (#1109): the last run's head of
    this checkout's main when it is still an ancestor of it, else the last commit of main
    90 days ago (its first commit when it is younger). An anchor that is no longer an
    ancestor (a rewritten history, or one not fetched here) is FC-R09's INFO. Returns
    records-check's --anchor args and main's head now, the next run's anchor; none when
    main is not read."""
    def run(*args: str) -> subprocess.CompletedProcess | None:
        try:
            return experimental.git(root, *args, capture_output=True, text=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired):
            return None
    ref = head = None
    for cand in ("refs/remotes/origin/HEAD", "HEAD"):
        r = run("rev-parse", "--verify", "--quiet", f"{cand}^{{commit}}")
        if r is not None and r.returncode == 0 and re.fullmatch(r"[0-9a-f]{40,64}", r.stdout.strip()):
            ref, head = cand, r.stdout.strip()
            break
    if ref is None or head is None:
        registry.emit("FC-R00", "info", "line", {"msg": "story: this checkout's main not read, so no recent changes"})
        return [], None
    where = "main (origin/HEAD)" if ref.startswith("refs/remotes") else "this checkout's HEAD"
    sha = None
    if prev:
        r = run("merge-base", "--is-ancestor", prev, ref)
        if r is not None and r.returncode == 0:
            sha = prev
        else:
            registry.emit("FC-R09", "info", "line", {"msg": f"story: the last story's anchor {prev[:8]} is not an ancestor of "
                                                   f"{where} (a rewritten history, or not in this checkout), so recent "
                                                   "changes start 90 days back"})
    if sha is None:
        start = (adoption_record.today() - datetime.timedelta(days=90)).isoformat()
        r = run("rev-list", "-1", f"--before={start}T00:00:00Z", ref)
        sha = r.stdout.strip() if r is not None and r.returncode == 0 else ""
        if not sha:
            r = run("rev-list", "--max-parents=0", ref)
            sha = r.stdout.split()[-1] if r is not None and r.returncode == 0 and r.stdout.split() else ""
    r = run("show", "-s", "--format=%ct", sha) if sha else None
    if r is None or r.returncode != 0 or not r.stdout.strip().isdigit():
        registry.emit("FC-R00", "info", "line", {"msg": "story: the anchor commit not read, so no recent changes"})
        return [], head
    at = datetime.datetime.fromtimestamp(int(r.stdout.strip()), datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    return ["--anchor", f"{sha}={at}"], head


def check_records(root: Path, repo: str | None, host: str, since: str | None, every: bool, network: bool,
                  story: str = "short", given: str | None = None) -> None:
    """`floor-check records` (#1108): run scripts/records-check.py on the
    repository's records and give each line it prints as an FC-R result.
    It reads the window --since names (a date or a commit), or every record
    with --all; the trailer INFO and the criteria list come only with --all.
    The local reads (FC-R06, FC-R07) run first, on any host. `given` is --root as it was typed, where
    `root` has its links followed: a link's own name is a folder name too."""
    # One cap for the run (#1109): when the records are read, CHANGELOG.md's questions take one
    # slot and records-check the rest, so neither crowds the other out; one line counts the rest.
    reads = host != "gitlab" and bool(repo) and (network or bool(os.environ.get("RECORDS_CHECK_API_DIR")))
    asked, deferred, fixes = check_changelog_records(root, 1 if reads else QUESTIONS_PER_RUN, repo)

    def rest_line(extra: int = 0) -> None:
        if deferred + extra:
            registry.emit("FC-R00", "info", "line", {"msg": f"questions: {deferred + extra} more for a later run "
                                                   f"(at most {QUESTIONS_PER_RUN} a run)"})
    if host == "gitlab":
        rest_line()
        registry.emit("FC-R00", "info", "line", {"msg": "GitLab: records not read"})
        return
    if not repo:
        rest_line()
        registry.emit("FC-R00", "unknown", "notrun", {"why": "no --repo"}, reason="no --repo")
        return
    # --no-network holds here too: records-check.py reads GitHub, so it is not started
    # (RECORDS_CHECK_API_DIR serves its fixtures, as FLOOR_CHECK_API_DIR does the checker's).
    if not network and not os.environ.get("RECORDS_CHECK_API_DIR"):
        rest_line()
        registry.emit("FC-R00", "unknown", "notrun", {"why": "--no-network"}, reason="--no-network")
        return
    since, window, advance = records_window(repo, since, every)
    doc = read_records(root, repo, host, since, window, advance, every, story, asked, rest_line)
    if doc is not None:
        offer_drafts(given or str(root), repo, doc, fixes)


def offer_drafts(root: str, repo: str, doc: dict, fixes: list[dict]) -> None:
    """The line each question shown can be answered with, drafted before the person is asked (#1109):
    records-write.py --offer fixes the drafts in the state file, after this run wrote it, and the lines
    here show them. Nothing public is written; a later turn writes the one draft the person approves.
    The line of a file a question is about (`fixes`, and records-check.py's `lines`) is shown corrected and
    nothing more: no file, branch or pull request changes, and it has no id to approve."""
    asks, lines = (x if isinstance(x, list) else [] for x in (doc.get("asks"), doc.get("lines")))
    lines = fixes + lines
    if not asks and not lines:
        return
    say = lambda msg: registry.emit("FC-R00", "info", "line", {"msg": msg})
    cmd = [sys.executable, str(Path(__file__).resolve().parent.parent / "records-write.py"), "--repo", repo, "--offer", f"--root={root}"]
    # What the checks before this one read counts too (the owner's .github, for a file inherited from it); no
    # check after it reads another repository of the owner's.
    read = sorted({str(x) for x in doc.get("read") or []} | web.repositories_read)
    try:
        r = subprocess.run(cmd, input=json.dumps({"asks": asks, "ending": doc.get("ending"), "read": read, "lines": lines}), capture_output=True,
                           encoding="utf-8", timeout=600, check=False)
        got = json.loads(r.stdout)
        drafts, dropped, later, lines = got["drafts"], got["dropped"], got["later"], got["lines"]
    except (OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError):
        say("drafts: not made (records-write.py gave no answer), so nothing can be written from this run")
        return
    ready = [x for x in lines if not x["why"]]
    if lines:
        say(f"file drafts: {len(ready)} corrected line{'s' * (len(ready) != 1)}, shown only: no file, branch or pull request is changed"
            if ready else "file drafts: no corrected lines")
    for x in lines:
        say(f"  {x['file']} line {x['line']}, {x['when']}: \"{x['text']}\"" if not x["why"] else f"  no draft for {x['file']} line {x['line']}: {x['why']}")
    if not asks:
        return
    # A heading of the record is shown, never written: its control characters stay out of the report.
    plain = lambda s: "".join(c for c in s if c.isprintable())[:80]
    say(f"drafts: {len(drafts)} line{'s' * (len(drafts) != 1)} ready to add, each to one issue and written only after you "
        "approve that one" if drafts else "drafts: no lines ready to add")
    for d in drafts:
        where = f'under "{plain(d["under"])}"' + (f" ({d['by'][2:]})" if d["by"] else "") if d["under"] else 'under a new "Decisions" section at its end'
        say(f"  draft {d['id']}: {d['url']}, {where}: \"{d['text'].splitlines()[-1]}\"")
    for d in dropped:
        say(f"  no draft for {'a question' if d['record'] is None else '#' + str(d['record'])}: {d['why']}")
    if later:
        say(f"  {later} more next time")
    say("  not touched: released CHANGELOG sections, tags, comments, pull-request descriptions, whether an issue is open "
        "or closed, and every question without a draft. A line once written stays in the issue's edit history on GitHub")


def read_records(root: Path, repo: str, host: str, since: str | None, window: str, advance: bool, every: bool, story: str,
                 asked: int, rest_line: Callable[..., None]) -> dict | None:
    """check_records's read: records-check.py's lines as results, and the state file for the next run.
    Its JSON, or None when it did not run."""
    started = f"{adoption_record.today()}T00:00:00Z" if os.environ.get("FLOOR_CHECK_TODAY") else \
        datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")   # the tests fix the date
    registry.emit("FC-R00", "info", "line", {"msg": f"window: {window}; --all reads every record"})
    base = [sys.executable, str(Path(__file__).resolve().parent.parent / "records-check.py"), "--root", str(root),
            "--repo", repo, "--host", host]
    # The story (#1109): its anchor and the decisions the last run showed, from the state file.
    try:
        whole = json.loads(records_state_path(repo).read_text())
        whole = whole if isinstance(whole, dict) and whole.get("repo") == repo else {}
    except (OSError, ValueError):
        whole = {}
    got = whole.get("story")
    prev: dict = got if isinstance(got, dict) else {}
    # The questions earlier runs showed, asked after the others this time (#1339); --all asks in its own order.
    asked_keys = [x for x in whole.get("asked") or [] if isinstance(x, str) and re.fullmatch(r"[0-9a-f]{16}", x)]
    was_anchor = prev.get("anchor") if isinstance(prev.get("anchor"), str) \
        and re.fullmatch(r"[0-9a-f]{40,64}", prev["anchor"]) else None
    was = [x for x in prev.get("lines") or [] if isinstance(x, str) and re.fullmatch(r"#\d+@\d{4}-\d\d-\d\d(?:\.\d+)?", x)]
    # The records the last run left, read by number beside the window it moved to. --all reads every
    # record, and --since only the window it names: the list stays for the next default run.
    again = (records_again(whole) or []) if advance and not every and whole.get("when") == since else []
    anchor_args, head = story_anchor(root, was_anchor)
    cmd = base + ["--format", "json", "--questions", str(QUESTIONS_PER_RUN - asked)] + records_cutoffs(root, base) \
        + (["--all"] if every else []) + (["--since", since] if since else []) + anchor_args \
        + ["--story-lines", "40" if story == "all" else "10"] + (["--story-was", ",".join(was)] if was else []) \
        + (["--asked", ",".join(asked_keys)] if asked_keys and not every else []) \
        + (["--again", ",".join(map(str, again))] if again else [])
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=900, check=False)
        doc = json.loads(r.stdout)
    except (OSError, subprocess.TimeoutExpired, ValueError):
        registry.emit("FC-R00", "unknown", "notrun", {"why": "records-check.py gave no answer"}, reason="no answer")
        return None
    if doc.get("error"):
        rest_line()
        registry.emit("FC-R00", "unknown", "notrun", {"why": str(doc["error"])}, reason="records-check could not run")
        return None
    last, pending = "FC-R00", 0
    # The story comes first (#1109): its line and the lines under it, before the checks.
    results = [x for x in doc.get("results") or [] if isinstance(x, dict)]
    top = next((k for k, x in enumerate(results) if str(x.get("msg", "")).startswith("story: the project")), None)
    if top is not None:
        end = top + 1
        while end < len(results) and str(results[end].get("msg", "")).startswith("  "):
            end += 1
        results = results[top:end] + results[:top] + results[end:]
    for x in results:
        msg, kind = str(x.get("msg", "")), RECORD_STATES.get(str(x.get("kind")), "info")
        m = re.match(r"questions: (\d+) more for a later run", msg)
        if m:
            pending = int(m.group(1))   # records-check's deferred questions, counted with the CHANGELOG's below
            continue
        cid = RECORD_RULES.get(x.get("rule") or "")
        if cid is None and msg.startswith("for a person to read"):
            cid = "FC-R14"
        elif cid is None and msg.startswith("  "):
            cid = last   # an indented line belongs to the line above
        elif cid is None:
            cid = "FC-R12" if "reference" in msg else "FC-R00"
        # A judgement check's question is the person's to answer (#1109): review, reader person.
        if cid in ("FC-R02", "FC-R03", "FC-R04", "FC-R05", "FC-R08", "FC-R10", "FC-R13", "FC-R18") and kind == "info" \
                and (cid != "FC-R05" or "does the line still hold" in msg) \
                and (cid != "FC-R08" or "are they the same work" in msg) \
                and (cid != "FC-R10" or "is it done?" in msg):
            kind = "review"
        if kind not in registry.REGISTRY[cid]["states"]:
            kind = "unknown" if "unknown" in registry.REGISTRY[cid]["states"] else "info"
        registry.emit(cid, kind, "line", {"msg": msg.strip() if not msg.startswith("  ") else msg},
             reason="not verified" if kind == "unknown" else None,
             reader=(None if kind != "review" else "the person, who knows whether AI made it" if cid == "FC-R13"
                     else "the person, who knows whether it is a reversal" if cid == "FC-R02"
                     else "the person, who knows whether the line still holds" if cid == "FC-R05"
                     else "the person, who knows whether it is the same work" if cid == "FC-R08"
                     else "the person, who knows whether the work is done" if cid == "FC-R10" else "the person, who knows whether the record says enough"))
        last = cid
    rest_line(pending)
    # The next run starts where this one did, only when nothing in the window went unread:
    # a record not verified is read again next time (#1109). Ids and times only, no text.
    # Another repository's references are never read by design: they hold no window.
    unread = [x for x in doc.get("results") or [] if x.get("kind") == "SKIP" and "convention not read" not in str(x.get("msg", ""))
              and "which this run does not read" not in str(x.get("msg", ""))
              and "is not read, so not verified (--all reads them)" not in str(x.get("msg", ""))   # FC-R03 in any window
              ]
    shown = [x for x in doc.get("asked") or [] if isinstance(x, str) and re.fullmatch(r"[0-9a-f]{16}", x)]
    if every or not advance:
        # --all and --since do not go through the window's questions in turn: what the default
        # runs showed stays shown (a key no longer asked goes at the next default run).
        shown = list(dict.fromkeys(asked_keys + shown))
    asked_out = {"asked": shown} if shown else {}
    told = doc.get("story") if isinstance(doc.get("story"), dict) else None
    keep = {"anchor": head, "lines": [x for x in told.get("ids") or [] if isinstance(x, str)]} if told and head else None
    state = records_state_path(repo)
    if not advance:
        # A window the person chose (--since) leaves the window as it is, but the story it showed
        # is the one the next run re-checks (#1523 review): its anchor and ids are written, beside
        # the last run's window, or none (the next run then reads the default window).
        if keep:
            try:
                old = json.loads(state.read_text())
                old = old if isinstance(old, dict) and old.get("repo") == repo else {}
            except (OSError, ValueError):
                old = {}
            try:
                write_state(state, {"schema": "records-state/1", "repo": repo,
                                    **{k: old[k] for k in ("when", "again") if k in old}, "story": keep, **asked_out})
            except OSError as e:
                registry.emit("FC-R00", "info", "line", {"msg": f"the state file was not written ({e.strerror}): the next "
                                                       "run re-checks the story it last kept"})
        return doc
    # What was left is read again by number, beside a window that starts where this run did. A line
    # that names no record (a list not read whole) keeps the window, as does a list over AGAIN_MAX:
    # the window's own start is written, so a default window (the last 90 days) does not roll
    # forward past it (#1326 review), and the numbers it was read with stay beside it.
    ints = lambda x: {n for n in x if type(n) is int} if isinstance(x, list) else set()
    unsure = set().union(*(ints(x.get("at")) for x in unread))
    # A finding nobody fixed yet is read again too, or the next run would pass its rule.
    # history's is --all's alone, and story's is said once: the decision left the story.
    found = set().union(*(ints(x.get("at")) for x in doc.get("results") or []
                          if x.get("kind") == "WARN" and x.get("rule") not in ("history", "story")))
    asks, tells = ints(doc.get("waiting")), ints(told.get("records")) if told else set()
    waits, rest = unsure | asks, (found | tells) - unsure - asks
    unnamed = sum(not isinstance(x.get("at"), list) for x in unread)
    left, when, kept = sorted(waits | rest), started, None
    if unnamed or len(waits) > AGAIN_MAX:
        # A run that read every record keeps every record: its start is none (#1350 review).
        when = EVERY_AGAIN if since is None else since if "T" in since else f"{since}T00:00:00Z"
        kept = f"{unnamed} not verified" if unnamed else \
            f"{len(waits)} records not verified or with a question waiting, over the {AGAIN_MAX} a run reads by number"
        left = again
    elif len(left) > AGAIN_MAX:
        # Findings alone never hold the window, or a repository with many would be read whole every run.
        left = sorted(waits)
    try:
        write_state(state, {"schema": "records-state/1", "repo": repo, "when": when, **({"again": left} if left else {}),
                            **({"story": keep} if keep else {}), **asked_out})
    except OSError as e:
        registry.emit("FC-R00", "info", "line", {"msg": f"the state file was not written ({e.strerror}): the next run reads "
                                               "the same window again, and what this one left is not verified until then"})
        return doc
    if kept:
        where = "every record" if since is None else f"from {when}"
        registry.emit("FC-R00", "info", "line", {"msg": f"window kept: {kept}, so the next run reads {where} again"})
    elif waits or rest:
        dropped = len(rest) if len(waits | rest) > AGAIN_MAX else 0
        registry.emit("FC-R00", "info", "line", {"msg": "window moved: the next run reads the records updated since this one, and "
                                               f"{len(left)} again by number ({len(unsure)} not verified, {len(asks - unsure)} with "
                                               f"a question waiting" + ("" if dropped else f", {len(found - waits)} with a finding, "
                                               f"{len(tells - waits - found)} in the story") + ")"
                                               + (f"; {dropped} more with a finding or in the story are over the {AGAIN_MAX} a run "
                                                  "reads by number: --all reads them" if dropped else "")})
    return doc


# The areas this one calls that read it at import time load after it (#1521).
from . import adoption_record, experimental, leftovers, web
