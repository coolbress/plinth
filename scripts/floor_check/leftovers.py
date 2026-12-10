"""floor-check: What merged work leaves on this machine (#1230), with --credentials.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import base64
import math
import re
import shlex
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import cast

from . import core, experimental, registry, render, repofloor, web

# ── what merged work leaves on this machine (#1230), with --credentials ────
# Read only: nothing here removes, prunes or switches. A branch counts as
# merged by its pull (or merge) request's state, never by `git branch
# --merged`, which misses a squash merge and lists a branch with no commits
# of its own. A removal line is printed only when the local tip is the
# merged head, so no command drops a commit the request did not carry.


def git_lines(root: Path, *args: str) -> list[str] | None:
    try:
        r = experimental.git(root, *args, capture_output=True, timeout=30, encoding="utf-8", errors="replace")
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.splitlines() if r.returncode == 0 else None


def merged_head(repo: str, host: str, branch: str, network: bool):
    """The head commit of a merged request from `branch`, "" when none is
    merged, or None when the requests could not be read."""
    if host == "gitlab":
        got = repofloor.gl_api(f"projects/{urllib.parse.quote(repo, safe='')}/merge_requests?source_branch="
                     f"{urllib.parse.quote(branch, safe='')}&state=merged&per_page=20", network)
        if not isinstance(got, list):
            return None
        return next((m.get("sha") or "" for m in got if isinstance(m, dict)), "")
    owner = repo.split("/", 1)[0]
    got = web.api(f"repos/{repo}/pulls?state=closed&head={owner}:{urllib.parse.quote(branch, safe='')}&per_page=20",
              network)
    if not isinstance(got, list):
        return None
    return next(((p.get("head") or {}).get("sha") or "" for p in got if isinstance(p, dict) and p.get("merged_at")), "")


def check_remote_refs(root: Path, repo: str | None, host: str, network: bool) -> None:
    """FC-G13: remote-tracking refs (refs/remotes/origin/*) for branches the
    remote no longer has, counted against the remote's branch list read
    through the API (no fetch, no ssh), and whether fetch.prune is set."""
    refs = git_lines(root, "for-each-ref", "--format=%(refname)", "refs/remotes/origin/")
    if refs is None:
        registry.emit("FC-G13", "unknown", "unread", {"why": "git could not list the remote-tracking refs"}, reason="git failed")
        return
    local = {r[len("refs/remotes/origin/"):] for r in refs if r != "refs/remotes/origin/HEAD"}
    if not repo:
        registry.emit("FC-G13", "unknown", "unread", {"why": "no --repo to read the remote's branches"}, reason="no --repo")
        return
    got = (repofloor.gl_api(f"projects/{urllib.parse.quote(repo, safe='')}/repository/branches?per_page=100", network,
                  paginate=True) if host == "gitlab"
           else web.api(f"repos/{repo}/branches?per_page=100", network, paginate=True))
    if not isinstance(got, list):
        registry.emit("FC-G13", "unknown", "unread", {"why": "the remote's branches could not be read"}, reason="not read")
        return
    remote = {b.get("name") for b in got if isinstance(b, dict)}
    gone = sorted(local - remote)
    prune = (git_lines(root, "config", "--get", "fetch.prune") or [""])[0].strip().lower()
    values = {"count": len(gone), "s": "s" * (len(gone) != 1), "prune": "set" if prune == "true" else "not set"}
    if gone:
        registry.emit("FC-G13", "warn", "bad", values)
        registry.emit("FC-G13", "info", "fix")
    else:
        registry.emit("FC-G13", "info", "none", values)


def worktrees(root: Path) -> list[dict] | None:
    """`git worktree list --porcelain`, one dict per worktree but the first."""
    lines = git_lines(root, "worktree", "list", "--porcelain")
    if lines is None:
        return None
    out: list[dict] = []
    cur: dict = {}
    for ln in lines + [""]:
        if not ln:
            if cur:
                out.append(cur)
            cur = {}
            continue
        k, _, v = ln.partition(" ")
        cur[k] = v or True
    if out:
        out[0]["main"] = True   # the main worktree: git worktree remove refuses it
    return out


def default_branch_of(root: Path, repo: str, host: str, network: bool) -> str:
    """The default branch as the host says it, else origin/HEAD, else main."""
    got = (repofloor.gl_api(f"projects/{urllib.parse.quote(repo, safe='')}", network) if host == "gitlab"
           else web.api(f"repos/{repo}", network))
    if isinstance(got, dict) and isinstance(got.get("default_branch"), str):
        return got["default_branch"]
    head = (git_lines(root, "symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD") or ["origin/main"])[0]
    return head.split("/", 1)[-1]


# FC-G14 and FC-G15 recommend a removal only in the form git itself refuses
# while work is left: `git branch -d` (never -D) and `git worktree remove`
# (never --force). Where that refusal does not cover what would go (ignored
# files, a file whose change the index hides, the worktree's own refs and
# history, an operation's state), the checker reads it and, unless it can show
# nothing is left, prints a question for the person, never a command. Anything
# not shown safe, a read that fails included, is a question.
# The entries a linked worktree's own git directory holds when nothing is in progress.
QUIET_GIT_DIR = {"HEAD", "ORIG_HEAD", "FETCH_HEAD", "COMMIT_EDITMSG", "commondir", "gitdir", "index", "logs", "refs"}


def worktree_leftover(root: Path, w: dict) -> str:
    """Why removing a linked worktree may lose work, as a phrase for its
    question, or "" when it is shown safe: nothing git worktree remove would
    take that git's own refusal does not cover. The safe case is read as an
    allow-list (every index entry plain, nothing untracked or ignored, its git
    directory holding only QUIET_GIT_DIR, no ref and no history entry only it
    holds); anything else, or a read that fails, is not safe."""
    wt = Path(w["worktree"])
    if w.get("locked"):
        return "it is locked"
    stage = git_lines(wt, "ls-files", "--stage")
    if stage is None or any(x.startswith("160000 ") for x in stage):
        return "it holds submodules, which this check does not enter"
    # "H " is a plain tracked file; a lowercase tag (assume-unchanged), S (skip-worktree) or an
    # unmerged entry hides or holds a change that status does not show.
    flags = git_lines(wt, "ls-files", "-v")
    if flags is None or any(not x.startswith("H ") for x in flags):
        return "a file there is marked assume-unchanged or skip-worktree, or not plainly tracked"
    status = git_lines(wt, "status", "--porcelain", "--ignore-submodules=all", "--untracked-files=all")
    if status is None or status:
        return "it holds changed or untracked files"
    # Ignored files go without a refusal: any at all, .venv/ included, is the person's to weigh.
    ignored = git_lines(wt, "ls-files", "--others", "--ignored", "--exclude-standard", "--directory")
    if ignored is None or ignored:
        return f"it holds {len(ignored or [])} ignored entr{'y' if len(ignored or []) == 1 else 'ies'}, which a remove deletes"
    gitdir = (git_lines(wt, "rev-parse", "--absolute-git-dir") or [""])[0]
    try:
        entries = {e.name for e in Path(gitdir).iterdir()} if gitdir else None
    except OSError:
        entries = None
    if entries is None or entries - QUIET_GIT_DIR:
        return "its git directory holds more than a quiet worktree's (an unfinished merge, rebase or bisect, say)"
    # Refs only this worktree sees (refs/worktree, refs/bisect, refs/rewritten and any other),
    # compared by name and target: the checkout may have a private ref of the same name that
    # points elsewhere, and a name alone would mask this one (#1311 review).
    mine = git_lines(wt, "for-each-ref", "--format=%(refname) %(objectname)")
    shared = git_lines(root, "for-each-ref", "--format=%(refname) %(objectname)")
    if mine is None or shared is None or set(mine) - set(shared):
        return "it holds refs of its own, which go with it"
    # A commit its HEAD history alone holds (one reset away, say) goes with it.
    seen = git_lines(wt, "log", "-g", "--format=%H", "HEAD")
    if not seen:
        return "its HEAD history could not be read"
    only = git_lines(root, "rev-list", "--max-count=1", *sorted(set(seen)), "--not", "--branches", "--tags",
                     "--remotes")
    if only is None or only:
        return "its history holds a commit no branch, tag or remote ref holds"
    return ""


def check_merged_branches(root: Path, repo: str | None, host: str, network: bool) -> None:
    """FC-G14: a local branch whose pull (merge) request was merged, the
    local tip being the merged head and the remote no longer having it;
    FC-G15: a worktree on such a branch. A branch checked out in a worktree
    is FC-G15's; the main worktree and the default and current branches are
    not judged. A tip other than the merged head, a branch the remote still
    has (a long-lived one, say), a worktree not shown to hold nothing a
    remove would take (worktree_leftover), and every missing worktree are a
    question for the person (review), never a removal line. The
    command is in the item's own line, so the short report keeps each one."""
    heads = git_lines(root, "for-each-ref", "--format=%(refname:short) %(objectname)", "refs/heads/")
    wts = worktrees(root)
    if heads is None or wts is None:
        for cid in ("FC-G14", "FC-G15"):
            registry.emit(cid, "unknown", "unread", {"why": "git could not list the branches or worktrees"}, reason="git failed")
        return
    if not repo:
        for cid in ("FC-G14", "FC-G15"):
            registry.emit(cid, "unknown", "unread", {"why": "no --repo to read the merged requests"}, reason="no --repo")
        return
    current = (git_lines(root, "symbolic-ref", "--quiet", "--short", "HEAD") or [""])[0]
    default = default_branch_of(root, repo, host, network)
    in_wt = {w["branch"].removeprefix("refs/heads/"): w for w in wts if isinstance(w.get("branch"), str)}
    tips = dict(h.split(" ", 1) for h in heads if " " in h)
    got = (repofloor.gl_api(f"projects/{urllib.parse.quote(repo, safe='')}/repository/branches?per_page=100", network,
                  paginate=True) if host == "gitlab"
           else web.api(f"repos/{repo}/branches?per_page=100", network, paginate=True))
    on_remote = {b.get("name") for b in got if isinstance(b, dict)} if isinstance(got, list) else None
    found = {"FC-G14": 0, "FC-G15": 0}
    unread = False
    for gone in wts:
        if gone.get("prunable") and not gone.get("main"):
            # Its record may hold refs and history no git call in a missing folder lists, and
            # removing a record is never refused: a question, never a command.
            found["FC-G15"] += 1
            registry.emit("FC-G15", "review", "gone", {"path": gone["worktree"]},
                 reader="the person: its record may hold refs or history this check cannot read")
    for branch in sorted(tips):
        w = in_wt.get(branch)
        if branch in (current, default) or (w and (w.get("main") or w.get("prunable"))):
            continue
        head = merged_head(repo, host, branch, network)
        if head is None:
            unread = True
            continue
        if not head:
            continue
        cid = "FC-G15" if w else "FC-G14"
        found[cid] += 1
        where = {"branch": branch, "path": (w or {}).get("worktree", "")}
        if tips[branch] != head:
            registry.emit(cid, "review", "beyond", where, reader="the person, who knows whether the branch's other commits are kept")
            continue
        if on_remote is None or branch in on_remote:
            registry.emit(cid, "review", "kept", where, reader="the person: the remote still has the branch, which may be a "
                                                     "long-lived one")
            continue
        if not w:
            registry.emit("FC-G14", "warn", "bad", {"branch": branch, "quoted": shlex.quote(branch)})
            continue
        left = worktree_leftover(root, w)
        if left:
            registry.emit("FC-G15", "review", "left", dict(where, what=left),
                 reader="the person, who knows whether what is left there is kept")
            continue
        registry.emit("FC-G15", "warn", "bad", dict(where, quoted=shlex.quote(w["worktree"])))
    for cid in ("FC-G14", "FC-G15"):
        if unread:
            registry.emit(cid, "unknown", "unread", {"why": "the merged requests could not be read (a gh or glab login reads "
                                                   "them)"}, reason="requests not read")
        elif not found[cid]:
            registry.emit(cid, "info", "none")

USES_LINE = re.compile(r"""^\s*(?:-\s+)?uses:\s+(['"]?)([^'"\s#]+)\1\s*(?:#.*)?$""")


def action_is_pinned(value: str) -> bool:
    if value.startswith("./"):
        return True  # a local action or workflow: the commit is this repository's own
    if value.startswith("docker://"):
        return re.search(r"@sha256:[0-9a-f]{64}$", value) is not None
    return re.fullmatch(r"[^@]+@[0-9a-fA-F]{40}", value) is not None


# A line whose value is a block scalar indicator (`run: |`, `key: >-`), a
# comment after it allowed. The key is matched from the line's start, so a
# `: |` inside a trailing comment (`jobs:  # note: |`) is not one (#334): a
# plain key holds no `: ` and no ` #`, a quoted one runs to its closing quote.
# The key is optional: an explicit key's value line (`? run` then `: |`) has none.
BLOCK_LINE = re.compile(r"""^\s*(?:-\s+)*(?:'(?:[^']|'')*'|"(?:[^"\\]|\\.)*"|[^\s#'"](?:[^\s:#]|:(?=\S)|(?<=\S)#|\s+(?=[^\s:#]))*)?"""
                        r"""\s*:\s*[|>][-+0-9]*\s*(?:#.*)?$""")


def yaml_lines(text: str):
    """Yield (line number, indent, line) for each line of workflow YAML text
    that is syntax: blank lines, comments and the interior of a block scalar
    (`run: |`) are skipped. The line reader iter_uses and the caller item
    share, so both skip the same ground the same way."""
    block = None
    for n, line in enumerate(text.splitlines(), 1):
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip())
        if block is not None:
            if indent > block:
                continue  # inside a block scalar: shell, not workflow syntax
            block = None
        if line.lstrip().startswith("#"):
            continue
        if BLOCK_LINE.match(line):
            # The scalar's lines sit deeper than its key, and after `- ` the key starts past the dash.
            block = cast("re.Match[str]", re.match(r"\s*(?:-\s+)*", line)).end()  # matches every string, if only empty
        yield n, indent, line


def iter_uses(text: str):
    """Yield (line, value, readable) for every apparent `uses:` in workflow
    YAML text. Lines, not a YAML parser (standard library only): comments and
    the interior of a block scalar (`run: |`) are skipped. `readable` is False
    for a `uses` the line pattern cannot parse (flow style, an anchored or
    explicit key); `value` is None in that case. Shared by check_action_pins
    and #219's plinth-pin lookup, so both skip the same ground the same way."""
    for n, _, line in yaml_lines(text):
        m = USES_LINE.match(line)
        if m:
            yield n, m.group(2), True
        # The net is wider than any one spelling: the word anywhere in the key part
        # of the line (`? uses`, `&a uses:`, `"uses":`), or as a key inside a flow
        # mapping. A word inside a value (`run: grep uses:`) is not a key.
        elif re.search(r"\buses\b", re.split(r":(?:\s|$)", line, maxsplit=1)[0]) \
                or re.search(r"""[{,]\s*['"]?uses['"]?\s*:""", line):
            yield n, None, False


def workflow_files(root: Path) -> list[Path]:
    """.github/workflows/*.yml|yaml, sorted. Shared by check_action_pins and
    #219's plinth-pin lookup, so both scan exactly the same files."""
    d = root / ".github" / "workflows"
    return sorted(p for p in d.iterdir() if p.is_file() and p.suffix in {".yml", ".yaml"}) if d.is_dir() else []


def check_action_pins(root: Path) -> None:
    """Every `uses:` in .github/workflows/*.yml|yaml is a full commit SHA (a
    sha256 digest for docker://, anything for a local ./ path). A `uses` the
    line pattern cannot read (iter_uses) is a SKIP, not a pass. Composite
    actions under .github/actions are not read, and whether a SHA exists
    upstream is not asked."""
    files = workflow_files(root)
    if not files:
        registry.emit("FC-D01", "info", "none")
        return
    total, clean = 0, True
    for p in files:
        rel = p.relative_to(root).as_posix()
        unpinned, unread = [], []
        for n, value, readable in iter_uses(render.read(p)):
            if readable:
                total += 1
                if not action_is_pinned(value):
                    unpinned.append((n, value))
            else:
                unread.append(n)
        if unpinned:
            clean = False
            registry.emit("FC-D01", "warn", "bad", {"rel": rel, "lines": ", ".join(f"line {n} {v}" for n, v in unpinned)})
            for v in sorted({v for _, v in unpinned}):
                m = re.fullmatch(r"([^/@]+/[^/@]+)(?:/[^@]*)?@(.+)", v)
                if v.startswith("docker://"):
                    registry.emit("FC-D01", "info", "docker", {"value": v})
                elif m:
                    # Quoted: the line is pasted into a shell, and a ref may hold `$(...)` or `;`.
                    registry.emit("FC-D01", "info", "sha", {"path": shlex.quote(f"repos/{m.group(1)}/commits/{m.group(2)}")})
                else:
                    registry.emit("FC-D01", "info", "form", {"value": v})
        if unread:
            clean = False
            registry.emit("FC-D01", "unknown", "unread", {"rel": rel, "lines": ", ".join(map(str, unread))},
                 reason="uses in a form not read")
    if clean:
        registry.emit("FC-D01", "pass", "good", {"count": len(files), "s": "s" * (len(files) != 1), "total": total})


# The reusable workflow a consumer's `ci` job calls (#325). Its jobs report as
# `ci / <job>`, the names the ruleset requires, so a `ci` job that stops calling
# it can put plain jobs of the same names in its place and every required check
# goes green.
CALLER_WORKFLOW = f"{core.PLINTH_REPO}/.github/workflows/python-ci.yml"
# What coolbress/plinth's own `ci` job calls instead, by local path; accepted
# for that repository only, and no other local workflow is.
PLINTH_OWN_CALLER = "./.github/workflows/plinth-ci.yml"
# The keys a `ci` job that calls the workflow may carry: the ones the
# template's does. Any other key a caller job can take (`if`, `needs`, `name`,
# `strategy`, `concurrency`) can get it skipped, rename its checks or cut it
# short while plain jobs report the `ci / <job>` names. A list of what is
# allowed, not of what is not: each review round found one more (#332).
CALLER_KEYS = {"uses", "with", "secrets", "permissions"}
# The one job-level `if:` admitted (#1500): false only for an `edited` event on
# a closed pull request, which waits for no check (reopening it sends
# `reopened`, which runs everything on its head). Admitted as this line
# exactly, after the indentation: one character different, a quote, a
# comment, a trailing space or a value continued on the next line, and the
# `if:` is read as any other (the decision in docs/reference/decisions-in-force.md).
CLOSED_EDITED_IF = "if: ${{ !(github.event.action == 'edited' && github.event.pull_request.state == 'closed') }}"
# Where it is admitted: the `ci` job of ci.yml (FC-D02) and the `label` job of
# label.yml, the template's two pull-request jobs (FC-D11).
CLOSED_EDITED_JOBS = {(".github/workflows/ci.yml", "ci"), (".github/workflows/label.yml", "label")}


def closed_edited_if(line: str, after: str | None) -> bool:
    """Whether a job's `if:` line is CLOSED_EDITED_IF as written, `after`
    being the next syntax line (None at the end): a deeper one would continue
    the value, which is then not the one read here."""
    indent = len(line) - len(line.lstrip(" "))
    deeper = after is not None and len(after) - len(after.lstrip()) > indent
    return line[indent:] == CLOSED_EDITED_IF and not deeper
# One `key:` line: a plain or quoted key, then nothing but an optional comment
# (a mapping follows) or a value.
KEY_LINE = re.compile(r"""^\s*([A-Za-z_][\w-]*|'[^']*'|"[^"]*")\s*:(?:\s+(.*?))?\s*$""")


def key_line(line: str) -> tuple[str, str] | None:
    """(key, value) of a plain `key: value` line, quotes and a trailing
    comment dropped from both; None for any other form (flow style, an
    anchor, an alias, an explicit `? key`)."""
    m = KEY_LINE.match(line)
    if not m:
        return None
    key, value = m.group(1).strip("'\""), (m.group(2) or "")
    value = "" if value.startswith("#") else value
    if key == "<<" or value[:1] in {"&", "*", "{", "["}:
        return None
    return key, value


def caller_job(text: str) -> tuple[str, str, dict[str, str | None]]:
    """What the `ci` job of a ci.yml calls: ("uses", value), ("missing", why),
    ("skippable", keys) or ("unread", why), with the inputs its `with:` block
    passes for ("uses", ...): name to plain value, None for one this reader
    cannot read (a value that continues on the next line, a key it cannot
    parse that names an input, a key given twice). Skippable is any key on the job
    outside CALLER_KEYS. A line reader, not a YAML parser (standard library
    only): a top-level `jobs:` block, its `ci:` key, and a `uses:` key directly
    under it. Anything in those three places it cannot read -- flow style, an
    anchor, an alias, a merge key, a duplicate key, a double-quoted key with
    an escape -- is unread, never a pass: it could hold or hide the call."""
    lines = list(yaml_lines(text))
    # A document marker opening the file (yamllint's document-start rule asks
    # for it) starts the one document; any later one is a second (#334).
    if lines and re.fullmatch(r"---\s*(?:#.*)?", lines[0][2]):
        lines = lines[1:]
    # A double-quoted key may spell another key with an escape (`"jo\u0062s"`
    # is `jobs` to YAML): a second jobs or ci this reader would not see.
    if any(re.match(r'^\s*(?:-\s+)?"[^"]*\\', line) for _, _, line in lines):
        return "unread", "a double-quoted key holds an escape, which can spell jobs or ci", {}
    tops = [(i, line) for i, (_, indent, line) in enumerate(lines) if indent == 0]
    jobs = [i for i, line in tops if (m := KEY_LINE.match(line)) and m.group(1).strip("'\"") == "jobs"]
    # Every top-level line has to be a plain or quoted `key: ...`, whatever its
    # value: an alias key (`*j:`), a merge key, a tag, an explicit `? key`, a
    # flow mapping or a document marker can each supply a second jobs.
    odd = next((line for _, line in tops if not KEY_LINE.match(line)), None)
    if odd is not None:
        return "unread", f"a top-level line is written in a form this checker does not read: {odd.strip()}", {}
    if len(jobs) > 1:
        return "unread", "more than one top-level jobs key", {}
    if not jobs:
        return "missing", "no `ci` job (no jobs at all)", {}
    start = jobs[0]
    if key_line(lines[start][2]) != ("jobs", ""):
        return "unread", "jobs is not a block mapping", {}
    body = []
    for _, indent, line in lines[start + 1:]:
        if indent == 0:
            break
        body.append((indent, line))
    if not body:
        return "missing", "no `ci` job (jobs is empty)", {}
    col = body[0][0]
    found = []
    for k, (indent, line) in enumerate(body):
        if indent < col:
            return "unread", "the jobs block is indented unevenly", {}
        if indent > col:
            continue
        kv = key_line(line)
        if kv is None:
            return "unread", f"a job key is written in a form this checker does not read: {line.strip()}", {}
        if kv[0] == "ci":
            if kv[1]:
                return "unread", f"the ci job is not a block mapping: {line.strip()}", {}
            found.append(k)
    if len(found) > 1:
        return "unread", "jobs has more than one ci key", {}
    if not found:
        return "missing", "no `ci` job", {}
    job = []
    for indent, line in body[found[0] + 1:]:
        if indent <= col:
            break
        job.append((indent, line))
    if not job:
        return "missing", "the `ci` job is empty", {}
    inner = job[0][0]
    uses, gates, withs, ifs, admitted = [], [], 0, 0, False
    inputs: dict[str, str | None] = {}
    for k, (indent, line) in enumerate(job):
        if indent != inner:
            continue
        kv = key_line(line)
        if kv is None:
            return "unread", f"a key of the ci job is written in a form this checker does not read: {line.strip()}", {}
        if kv[0] == "if":
            ifs += 1
            admitted = closed_edited_if(line, job[k + 1][1] if k + 1 < len(job) else None)
        if kv[0] not in CALLER_KEYS:
            gates.append(f"{kv[0]}:")
        if kv[0] == "with":
            withs += 1
            inputs = with_inputs(job[k + 1:], inner) if not kv[1] else {UNREAD_LINE: line.strip()}
        if kv[0] == "uses":
            m = USES_LINE.match(line)
            if not m:
                return "unread", f"the ci job's uses is written in a form this checker does not read: {line.strip()}", {}
            # A deeper line right under it continues the plain scalar: YAML
            # folds it into the value, which is then not the one read here.
            if k + 1 < len(job) and job[k + 1][0] > inner:
                return "unread", f"the ci job's uses continues on the next line: {job[k + 1][1].strip()}", {}
            uses.append(m.group(2))
    if len(uses) > 1:
        return "unread", "the ci job has more than one uses key", {}
    if withs > 1:
        return "unread", "the ci job has more than one with key", {}
    if ifs == 1 and admitted:
        gates.remove("if:")   # #1500's one admitted condition, the job's only if:
    if not uses:
        return "missing", "the `ci` job calls no reusable workflow; it runs its own steps", {}
    if gates:
        return "skippable", " and ".join(gates), {}
    return "uses", uses[0], inputs


def with_inputs(lines: list[tuple[int, str]], parent: int) -> dict[str, str | None]:
    """The inputs a `with:` block passes: the lines deeper than `parent` that
    follow it, names in lower case. A key line carries its value; a deeper
    line under it continues that value, which is then not the one read. A
    line with no name this reader can take (`? key`, a merge key) is kept
    under UNREAD_LINE: it could pass either input."""
    out: dict[str, str | None] = {}
    block = []
    for indent, line in lines:
        if indent <= parent:
            break
        block.append((indent, line))
    if not block:
        return out
    col, last = block[0][0], None
    for indent, line in block:
        if indent > col:
            if last is not None:
                out[last] = None
            continue
        kv = key_line(line)
        if kv is None:
            name = re.match(r"""\s*['"]?([\w-]+)""", line)
            last = name.group(1).lower() if name else UNREAD_LINE
            out[last] = None if name else line.strip()
            continue
        last = kv[0].lower()
        value = re.sub(r"\s+#.*$", "", kv[1]).strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
            value = value[1:-1]
        out[last] = None if last in out else value
    return out


UNREAD_LINE = "<unread>"
# The inputs of python-ci.yml that set how much a check holds, and plinth's
# defaults for them (#435). A `with:` that loosens one past its default is a
# WARN every run: a project may choose the value, and the line keeps the choice
# visible after the pull request that set it. The other inputs have no agreed
# direction of "looser".
DEFAULT_MAX_DIFF_LINES = 400
# python-ci.yml's diff-size-exclude default; tests/floor-check-cases.sh holds the two in step.
DEFAULT_DIFF_SIZE_EXCLUDE = "*.md *.lock *lock.json *lock.yaml *lock.yml LICENSE"
DEFAULT_SEVERITY = "high"


def check_inputs(inputs: dict[str, str | None], where: str) -> None:
    """A WARN for each of the two inputs the `with:` loosens past plinth's
    default, a SKIP for each it passes in a form not read, and a SKIP for a
    line that could pass either."""
    if UNREAD_LINE in inputs:
        registry.emit("FC-D03", "unknown", "line", {"where": where, "line": inputs[UNREAD_LINE]}, reason="a with: line not read")
    for name in ("max-diff-lines", "deps-fail-on-severity"):
        if name not in inputs:
            continue
        value = inputs[name]
        if value is None or "${{" in value:
            registry.emit("FC-D03" if name == "max-diff-lines" else "FC-D04", "unknown", "value", {"where": where, "name": name},
                 reason="a value not read")
            continue
        if name == "max-diff-lines":
            try:
                n = float(value)
            except ValueError:
                n = math.nan
            if not math.isfinite(n) or n != int(n):
                registry.emit("FC-D03", "unknown", "number", {"where": where, "value": value}, reason="not a whole number")
                continue
            if n <= 0 or n > DEFAULT_MAX_DIFF_LINES:
                registry.suggest("FC-D03", "off" if n <= 0 else "above",
                        {"where": where, "value": value, "default": DEFAULT_MAX_DIFF_LINES})
        elif value == "critical":
            registry.suggest("FC-D04", "critical", {"where": where, "value": value, "default": DEFAULT_SEVERITY})
        elif value not in {"high", "moderate", "low"}:
            registry.emit("FC-D04", "unknown", "severity", {"where": where, "value": value}, reason="not a severity")


def check_web_input(inputs: dict[str, str | None], where: str, archetype: str | None) -> None:
    """A web project's ci job passes `web: true` (#614). Without it
    `ci / migrations` and `ci / deploy-check` pass as "does not apply" while
    the ruleset still requires them, so deleting the line would lower the
    standard with every check green. Only a literal true passes: missing,
    false, an expression or a form this checker does not read is a FAIL."""
    if archetype != "web":
        return
    value = inputs.get("web")
    if value is not None and value.strip().strip("'\"") in {"true", "True", "TRUE"}:
        registry.emit("FC-D05", "pass", "good", {"where": where})
        return
    seen = "no web: line" if "web" not in inputs else f"web: {value}" if value is not None else "a web: line this checker does not read"
    registry.emit("FC-D05", "fail", "bad", {"where": where, "seen": seen})
    registry.emit("FC-D05", "info", "add")


def check_caller(root: Path, repo: str | None, network: bool, from_checkout: bool = False,
                 archetype: str | None = None) -> None:
    """The `ci` job in .github/workflows/ci.yml calls plinth's python-ci.yml at
    a full commit SHA (#325). With --repo and the network, read from the
    default branch through the API (no ref), so a stale or feature-branch
    checkout does not hide a change that merged; otherwise from the checkout,
    and the line says so. from_checkout (--caller-from-checkout, what
    `ci / floor-check` passes) reads the checkout even then: in a pull
    request that is the pull request's own ci.yml, so a pull request that
    repairs a broken default branch is not failed by the file it repairs.
    coolbress/plinth calls its own plinth-ci.yml by local path; that one path
    is accepted, for that repository only. A pull request that removes the
    call removes `ci / floor-check` with it: only a run from outside the pull
    request's own workflows sees that, after the merge."""
    rel = ".github/workflows/ci.yml"
    if repo and network and not from_checkout:
        where = "on the default branch"
        data = web.api(f"repos/{repo}/contents/{rel}", network)
        if data is web.ABSENT:
            # A 404 is also what a repository that does not exist, or that
            # this token cannot see, answers for every file in it.
            if not isinstance(web.api(f"repos/{repo}", network), dict):
                registry.emit("FC-D02", "unknown", "repo", {"repo": repo}, reason="the repository could not be read")
                return
            # The adopt pull request's branch (#1106): the checkout's .plinth-adoption.yml at step
            # files, and none on the default branch, say the files, ci.yml among them, have not
            # merged yet. The ci.yml that merges with them is the checkout's, so that one is judged.
            # A record already on the default branch means the adoption merged (it stays at step
            # files until the wall): there, as anywhere else, no ci.yml on it is the FAIL (#1106 review).
            unmerged = (adoption_record.adoption is not None and adoption_record.adoption["step"] == "files" and (root / rel).is_file()
                        and web.api(f"repos/{repo}/contents/{adoption_record.ADOPTION_FILE}", network) is web.ABSENT)
            if not unmerged:
                registry.emit("FC-D02", "fail", "nofile", {"rel": rel, "repo": repo, "workflow": CALLER_WORKFLOW})
                return
            where = ("in the checkout (none on the default branch until the adopt pull request merges: "
                     ".plinth-adoption.yml's step files)")
            try:
                data = {"encoding": "base64", "content": base64.b64encode((root / rel).read_bytes()).decode("ascii")}
            except OSError:
                data = None   # not read: the "not returned as a file" line below says so
        text = None
        if isinstance(data, dict) and data.get("encoding") == "base64" and isinstance(data.get("content"), str):
            try:
                text = base64.b64decode(data["content"]).decode("utf-8", errors="replace")
            except ValueError:
                text = None
        if text is None:
            registry.emit("FC-D02", "unknown", "notfile", {"rel": rel}, reason="not returned as a file")
            return
    else:
        why = "--caller-from-checkout" if from_checkout else "--no-network" if not network else "no --repo"
        where = f"in the checkout ({why})" if from_checkout else f"in the checkout, not the default branch ({why})"
        p = root / rel
        if not p.is_file():
            registry.emit("FC-D02", "unknown", "nocheckout", {"rel": rel, "why": why}, reason="no ci.yml in the checkout")
            return
        text = render.read(p)
    kind, value, inputs = caller_job(text)
    if kind == "unread":
        registry.emit("FC-D02", "unknown", "unread", {"where": where, "value": value}, reason="the ci job not read")
        return
    then = f"then set the ci job's uses: to {CALLER_WORKFLOW}@<that SHA>"
    latest = (f'gh api "repos/{core.PLINTH_REPO}/commits/$(gh api repos/{core.PLINTH_REPO}/releases/latest --jq .tag_name)" '
              f"--jq .sha   (plinth's latest release; {then})")
    if kind == "missing":
        registry.emit("FC-D02", "fail", "missing", {"rel": rel, "where": where, "value": value, "workflow": CALLER_WORKFLOW})
        registry.emit("FC-D02", "info", "hint", {"command": latest})
        return
    if kind == "skippable":
        registry.emit("FC-D02", "fail", "skippable", {"where": where, "value": value})
        registry.emit("FC-D02", "info", "remove", {"value": value})
        return
    if repo and repo.lower() == core.PLINTH_REPO and value == PLINTH_OWN_CALLER:
        registry.emit("FC-D02", "pass", "own", {"where": where, "value": value, "repo": core.PLINTH_REPO})
        check_inputs(inputs, where)
        check_web_input(inputs, where, archetype)
        return
    m = re.fullmatch(r"([^/@]+/[^/@]+)(/[^@]*)@(.*)", value)
    if m and m.group(1).lower() == core.PLINTH_REPO and m.group(2) == CALLER_WORKFLOW[len(core.PLINTH_REPO):]:
        if re.fullmatch(r"[0-9a-fA-F]{40}", m.group(3)):
            registry.emit("FC-D02", "pass", "good", {"where": where, "value": value})
        else:
            registry.emit("FC-D02", "fail", "ref", {"where": where, "value": value})
            # Quoted: the line is pasted into a shell, and a ref may hold `$(...)` or `;`.
            registry.emit("FC-D02", "info", "hint",
                 {"command": f"gh api {shlex.quote(f'repos/{core.PLINTH_REPO}/commits/{m.group(3)}')} --jq .sha   ({then})"})
        check_inputs(inputs, where)
        check_web_input(inputs, where, archetype)
    else:
        registry.emit("FC-D02", "fail", "other", {"where": where, "value": value, "workflow": CALLER_WORKFLOW})
        registry.emit("FC-D02", "info", "hint", {"command": latest})


def plinth_pins(root: Path) -> dict:
    """The coolbress/plinth `uses:` of the checkout's workflow files (#447),
    read once for the pin-agreement item and the update's stop (#793).
    `by_file` maps each file to its (owner/repository, ref) pairs as written,
    in order, once each; `unread` names each `uses:` it cannot read; `names`
    puts the ci job's file first; `target` is the SHA the ci job calls, or
    None when that job does not call plinth's caller workflow at a full SHA;
    `fix` is the sed line for each plinth reference not at `target`. A plinth
    `uses:` not on a full SHA is not counted here."""
    by_file: dict[str, list[tuple[str, str]]] = {}
    unread: list[str] = []
    for p in workflow_files(root):
        for n, value, readable in iter_uses(render.read(p)):
            if not readable:
                unread.append(f"{p.name} line {n}")
                continue
            m = re.fullmatch(r"([^/@]+/[^/@]+)/[^@]*@([0-9a-fA-F]{40})", value)
            if m and m.group(1).lower() == core.PLINTH_REPO and m.groups() not in by_file.setdefault(p.name, []):
                by_file[p.name].append((m.group(1), m.group(2)))
    by_file = {f: pins for f, pins in by_file.items() if pins}
    names = sorted(by_file, key=lambda f: (f != "ci.yml", f))
    target = None
    ci = root / ".github" / "workflows" / "ci.yml"
    if ci.is_file():
        kind, value, _ = caller_job(render.read(ci))
        m = re.fullmatch(r"([^/@]+/[^/@]+)(/[^@]*)@([0-9a-fA-F]{40})", value) if kind == "uses" else None
        if m and m.group(1).lower() == core.PLINTH_REPO and m.group(2) == CALLER_WORKFLOW[len(core.PLINTH_REPO):]:
            target = m.group(3)
    fix = []
    for f in names if target is not None else []:
        for repo, old in by_file[f]:
            if target is not None and old.lower() != target.lower():
                path = shlex.quote(f".github/workflows/{f}")
                # Only `<owner/repository>/<path>@<old>`: the same SHA elsewhere in the file is left alone.
                repo_re = repo.replace(".", r"\.")
                fix.append(f"sed -i.bak 's|{repo_re}/\\([^@]*\\)@{old}|{repo}/\\1@{target}|g' {path} && rm {path}.bak")
    shas = {ref.lower() for pins in by_file.values() for _, ref in pins}
    parts = [f"{f} at {' and '.join(dict.fromkeys(ref.lower() for _, ref in by_file[f]))}" for f in names]
    warn = (f"workflow pins disagree: {names[0]} calls plinth{parts[0][len(names[0]):]}"
            + "".join(f", {x}" for x in parts[1:])) if len(shas) > 1 else None
    return {"by_file": by_file, "unread": unread, "names": names, "target": target, "fix": fix, "warn": warn}


def check_plinth_pins_agree(root: Path) -> None:
    """Every `uses:` of coolbress/plinth across the checkout's workflow files
    names the same full commit SHA (#447). ci.yml and label.yml are rendered
    at one commit; a hand edit that moves one leaves them apart, and the
    template-drift reason says so only while the template is behind. One SHA,
    or none, prints nothing. A WARN, never a FAIL: label / label is not a
    required check. A plinth `uses:` not on a full SHA is the action-pins
    item's WARN and is not counted here; a `uses:` it cannot read is a SKIP
    unless the readable ones already disagree, since it could be a plinth pin
    at another commit. The owner/repository and the SHA compare in lower case,
    as GitHub reads them; the fix line names each as written, since sed
    matches case, and rewrites only plinth references."""
    pins = plinth_pins(root)
    if pins["warn"] is None:
        if pins["unread"]:
            registry.emit("FC-F06", "unknown", "unread", {"where": ", ".join(pins["unread"])},
                 reason="a uses: line not read")
        return
    # The ci job's file first: the fix moves the others to the SHA it calls.
    registry.emit("FC-F06", "warn", "bad", {"line": pins["warn"]})
    if pins["target"] is None:
        registry.emit("FC-F06", "info", "one", {"repo": core.PLINTH_REPO})
        return
    for line in pins["fix"]:
        registry.emit("FC-F06", "info", "fix", {"line": line})


def pins_disagree_stop(root: Path, network: bool) -> list[str]:
    """What the update's "workflow pins disagree" stop adds (#793): each
    file with the plinth commit it calls, which of two is the newer when
    GitHub's compare says one is behind the other, and the fix lines the
    pin-agreement item prints. The update cannot pick one of two pins; the
    person makes them one, merges that, and runs the update again."""
    pins = plinth_pins(root)
    if pins["warn"] is None:
        return []
    out = [f"  {f}: {core.PLINTH_REPO} at {' and '.join(dict.fromkeys(ref.lower() for _, ref in pins['by_file'][f]))}"
           for f in pins["names"]]
    target = pins["target"]
    if target is None:
        out.append(f"set every {core.PLINTH_REPO} uses: line (ci.yml and label.yml) to the one commit the ci job "
                   "should call, merge that, and run the update again")
        return out
    target = target.lower()
    for other in dict.fromkeys(ref.lower() for f in pins["names"] for _, ref in pins["by_file"][f]):
        if other == target:
            continue
        cmp = web.api(f"repos/{core.PLINTH_REPO}/compare/{target}...{other}", network)
        status = cmp.get("status") if isinstance(cmp, dict) else None
        if status == "behind":
            out.append(f"newer: {target}, the ci job's; {other} is behind it")
        elif status == "ahead":
            out.append(f"newer: {other}; the ci job's {target} is behind it, so the line below moves {other} "
                       f"back: to keep the newer one, raise the ci job's uses: to {other} instead")
        else:
            why = ("the two have diverged" if status == "diverged"
                   else "offline or API error" if cmp in (web.ABSENT, web.ERROR) else "an unexpected compare response")
            out.append(f"newer: not known for {target} and {other} ({why})")
    out.append("to make them one, move every plinth uses: to the ci job's commit (the line floor-check's "
               "\"Plinth pins agree\" item prints), merge that, and run the update again:")
    out += [f"  {line}" for line in pins["fix"]]
    return out


def pins_forward(root: Path, network: bool) -> list[tuple[str, str, str]]:
    """When the workflows call plinth at two or more commits and every one
    but the ci job's is an ancestor of the ci job's (#793): (file, from, to)
    for each file the update moves forward, `to` being the ci job's commit,
    which the update then carries. Empty otherwise: the ci job not calling
    plinth's caller workflow at a full SHA, another file newer than the ci
    job's, two commits neither of which is behind the other, or a compare not
    read. It never moves the ci job's own pin: that is a person's choice."""
    pins = plinth_pins(root)
    target = pins["target"].lower() if pins["target"] else None
    if pins["warn"] is None or target is None:
        return []
    moves: list[tuple[str, str, str]] = []
    verdict: dict[str, bool] = {}
    for f in pins["names"]:
        for _, ref in pins["by_file"][f]:
            ref = ref.lower()
            if ref == target:
                continue
            if ref not in verdict:
                cmp = web.api(f"repos/{core.PLINTH_REPO}/compare/{target}...{ref}", network)
                verdict[ref] = isinstance(cmp, dict) and cmp.get("status") == "behind"
            if not verdict[ref]:
                return []
            moves.append((f, ref, target))
    return moves


def print_diff_size(root: Path) -> int:
    """--print-diff-size (#795): what ci / diff-size counts against in this
    checkout, read from the ci job's `with:` as check_caller reads it, each
    input it does not pass taking plinth's default. Three lines on stdout,
    `max=<n>`, `exclude=<patterns>` and `root=<working-directory>`, exit 0;
    otherwise why it is not read on stderr, exit 1: no ci job calling plinth
    at a full SHA, or one of the three passed as an expression or in a form
    this reader does not take. template-update.sh measures its own diff with
    it before opening the pull request."""
    ci = root / ".github" / "workflows" / "ci.yml"
    if not ci.is_file():
        print("no .github/workflows/ci.yml", file=sys.stderr)
        return 1
    kind, value, inputs = caller_job(render.read(ci))
    if kind != "uses" or not value.lower().startswith(f"{core.PLINTH_REPO}/"):
        print(f"the ci job does not call plinth's workflow ({kind}: {value})", file=sys.stderr)
        return 1
    if UNREAD_LINE in inputs:
        print(f"the ci job has a with: line this checker does not read: {inputs[UNREAD_LINE]}", file=sys.stderr)
        return 1
    got = {"max-diff-lines": str(DEFAULT_MAX_DIFF_LINES), "diff-size-exclude": DEFAULT_DIFF_SIZE_EXCLUDE,
           "working-directory": "."}
    for name in got:
        if name not in inputs:
            continue
        v = inputs[name]
        if v is None or "${{" in v:
            print(f"the ci job passes {name} in a form not read (an expression, or one this checker does not read)",
                  file=sys.stderr)
            return 1
        got[name] = v
    if not re.fullmatch(r"-?\d+", got["max-diff-lines"]):
        print(f"the ci job passes max-diff-lines: {got['max-diff-lines']}: not read as a whole number", file=sys.stderr)
        return 1
    print(f"max={got['max-diff-lines']}")
    print(f"exclude={got['diff-size-exclude']}")
    print(f"root={got['working-directory']}")
    return 0


# The heading coolbress/plinth-template#359 gives each release section of the
# template's CHANGELOG: the rendered files the release changes and the copier
# questions it adds. The update plan quotes it (#1184); a section without it
# is printed by its own heading alone.
TEMPLATE_CHANGES_HEADING = "### Files and questions"


def semver(tag: str) -> tuple[int, int, int] | None:
    m = re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)", tag)
    return (int(m.group(1)), int(m.group(2)), int(m.group(3))) if m else None


def print_template_changes(root: Path, network: bool) -> int:
    """--print-template-changes (#1184): what the template changed between
    the tag .copier-answers.yml records and the one this plinth targets, from
    the target tag's own CHANGELOG.md (read at the commit new-project.sh
    pins): the heading of each release section after the recorded tag, up to
    and including the target, newest first, each followed by its
    TEMPLATE_CHANGES_HEADING block, indented, where it has one. Exit 0.
    Otherwise the compare link alone on stdout, why on stderr, exit 1: the
    CHANGELOG not read, a tag that is not a version, or no section between."""
    pin = new_project_pin()
    recorded = (copier_answers(root) or {}).get("_commit", "")
    if not pin or not recorded:
        print("no template tag recorded in .copier-answers.yml, or no pin beside this script", file=sys.stderr)
        return 1
    template_repo, target, target_sha = pin[0], pin[1], pin[2]
    link = f"https://github.com/{template_repo}/compare/{recorded}...{target}"
    after, upto = semver(recorded), semver(target)
    if not after or not upto:
        print(link)
        print(f"{recorded} or {target} is not a version tag", file=sys.stderr)
        return 1
    data = web.api(f"repos/{template_repo}/contents/CHANGELOG.md?ref={target_sha}", network)
    text = None
    if isinstance(data, dict):
        try:
            text = base64.b64decode(data["content"]).decode()
        except (TypeError, KeyError, ValueError):
            text = None
    if text is None:
        print(link)
        print(f"{template_repo} CHANGELOG.md at {target}: {'not found' if data is web.ABSENT else 'offline or API error'}",
              file=sys.stderr)
        return 1
    sections: list[tuple[str, list[str]]] = []
    for line in text.splitlines():
        if line.startswith("## "):
            sections.append((line.rstrip(), []))
        elif sections:
            sections[-1][1].append(line.rstrip())
    out: list[str] = []
    for heading, body in sections:
        m = re.match(r"## \[(\d+\.\d+\.\d+)\]", heading)
        v = semver(m.group(1)) if m else None
        if not v or not after < v <= upto:
            continue
        out.append(heading)
        if TEMPLATE_CHANGES_HEADING in body:
            block: list[str] = []
            for line in body[body.index(TEMPLATE_CHANGES_HEADING):]:
                if block and line.startswith("### "):
                    break
                block.append(line)
            while block and not block[-1]:
                block.pop()
            out += [f"  {line}" if line else "" for line in block]
    if not out:
        print(link)
        print(f"{template_repo} CHANGELOG.md at {target} has no release section after {recorded}", file=sys.stderr)
        return 1
    print("\n".join(out))
    return 0


def print_plinth_pins(root: Path) -> int:
    """--print-plinth-pins (#793): every coolbress/plinth `uses:` of the
    workflow files, read as the pin items read them (iter_uses: comments and
    the interior of a `run: |` block skipped), one `<file> <ref>` line each,
    the ref as written; a `uses:` it cannot read is `<file> unread line <n>`,
    since it could be one. template-update.sh checks with it, after copier,
    that every plinth pin names the one its command carried."""
    for p in workflow_files(root):
        for n, value, readable in iter_uses(render.read(p)):
            if not readable:
                print(f"{p.name} unread line {n}")
            elif value.lower().startswith(f"{core.PLINTH_REPO}/"):
                print(f"{p.name} {value.rpartition('@')[2]}")
    return 0


def print_plinth_comments(root: Path) -> int:
    """--print-plinth-comments (#1045): each coolbress/plinth `uses:` of the
    workflow files that carries a trailing comment (`@<sha> # v2.41.0`, as
    Dependabot writes it), one `<file> <ref>` line each, read as
    --print-plinth-pins reads them. The template renders the line with no
    comment, so copier's three-way merge sees this repository's line changed;
    template-update.sh says, before --apply, where that conflicts."""
    for p in workflow_files(root):
        for _, _, line in yaml_lines(render.read(p)):
            m = USES_LINE.match(line)
            if m and m.group(2).lower().startswith(f"{core.PLINTH_REPO}/") and "#" in line[m.end(2):]:
                print(f"{p.name} {m.group(2).rpartition('@')[2]}")
    return 0


def moves_lines(d: dict) -> list[str]:
    """One line per file the update moves forward to the ci job's commit (#793)."""
    return [f"moves: {f} from {old} to {new}, the commit the ci job calls ({old} is an ancestor of it)"
            for f, old, new in d.get("moves", [])]


def question_help(text: str, key: str) -> list[str] | None:
    """The `help:` of the top-level question <key> in a copier.yml, as lines:
    a plain or quoted scalar, or a `|` or `>` block (dedented; `>` folded into
    one line). None when the question or its help is not there. Not a YAML
    parser: the `help:` line one level inside the top-level `<key>:` block."""
    m = re.search(rf"^{re.escape(key)}:[ \t]*\n((?:[ \t]+.*\n|[ \t]*\n)*)", text + "\n", re.MULTILINE)
    if not m:
        return None
    lines = m.group(1).splitlines()
    inner = min((len(x) - len(x.lstrip()) for x in lines if x.strip()), default=0)
    for i, line in enumerate(lines):
        if len(line) - len(line.lstrip()) != inner or not line.lstrip().startswith("help:"):
            continue
        v = line.lstrip()[len("help:"):].strip()
        if v[:1] in ("|", ">"):
            block: list[str] = []
            for x in lines[i + 1:]:
                if x.strip() and len(x) - len(x.lstrip()) <= inner:
                    break
                block.append(x)
            while block and not block[-1].strip():
                block.pop()
            deeper = min((len(x) - len(x.lstrip()) for x in block if x.strip()), default=0)
            block = [x[deeper:] for x in block]
            return [" ".join(x.strip() for x in block if x.strip())] if v[0] == ">" else block
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "'\"":
            v = v[1:-1]
        return [v] if v else None
    return None


def print_question_help(names: list[str], network: bool) -> int:
    """--print-question-help (#1185): for each named question, its name on a
    line, then its help from the copier.yml of the tag this plinth targets
    (read at the commit new-project.sh pins), each line indented by two; a
    question with no help there is followed by `  (no help in copier.yml)`;
    a blank line of help is printed as two spaces, so only a name starts a line.
    Exit 0; exit 1 with the reason on stderr when copier.yml is not read."""
    pin = new_project_pin()
    if not pin:
        print("no template pin beside this script", file=sys.stderr)
        return 1
    template_repo, target, target_sha = pin[0], pin[1], pin[2]
    data = web.api(f"repos/{template_repo}/contents/copier.yml?ref={target_sha}", network)
    text = None
    if isinstance(data, dict):
        try:
            text = base64.b64decode(data["content"]).decode()
        except (TypeError, KeyError, ValueError):
            text = None
    if text is None:
        print(f"{template_repo} copier.yml at {target}: {'not found' if data is web.ABSENT else 'offline or API error'}",
              file=sys.stderr)
        return 1
    for name in names:
        print(name)
        # A blank line of the help stays indented: only a name starts a line.
        for line in question_help(text, name) or ["(no help in copier.yml)"]:
            print(f"  {line}".rstrip() or "  ")
    return 0


def new_project_pin() -> tuple[str, str, str, str | None] | None:
    """(template_repo, template_ref, template_sha, copier_version) as
    scripts/new-project.sh pins them -- read from that file and nowhere else
    (#219), so a template release only has to move the pin once -- and copier's
    version from tools/copier/pyproject.toml, its one source (#1220). Found as
    in this repository: new-project.sh beside this file, tools/ one level up;
    CI's floor-check job downloads them from the same plinth commit into the
    same places. A layout without tools/ (the template's monthly reminder
    fetches only the checker, new-project.sh and lib/shared-github.sh) gives
    no copier version here: copier_version_at reads it at the plinth commit
    the project calls (review on #1252)."""
    here = Path(__file__).resolve().parent.parent
    p, pins = here / "new-project.sh", here.parent / "tools" / "copier" / "pyproject.toml"
    if not p.is_file():
        return None
    text = render.read(p)
    fields = {}
    for name in ("template_repo", "template_ref", "template_sha"):
        m = re.search(rf'^{name}="([^"]+)"$', text, re.MULTILINE)
        if not m:
            return None
        fields[name] = m.group(1)
    if not re.fullmatch(r"[0-9a-f]{40}", fields["template_sha"]):
        return None
    if not pins.is_file():
        return (fields["template_repo"], fields["template_ref"], fields["template_sha"], None)
    copier = re.search(r'^ *"copier==([^"]+)",?$', render.read(pins), re.MULTILINE)
    if not copier:
        return None
    return (fields["template_repo"], fields["template_ref"], fields["template_sha"], copier.group(1))


def copier_version_at(sha: str, network: bool) -> tuple[str | None, str | None]:
    """(copier's version, why not) from tools/copier/pyproject.toml at plinth
    commit <sha>, through the API: for a checker downloaded without tools/
    beside it, the commit is the one the project's workflows call, the same
    one it was downloaded from."""
    data = web.api(f"repos/{core.PLINTH_REPO}/contents/tools/copier/pyproject.toml?ref={sha}", network)
    text = None
    if isinstance(data, dict):
        try:
            text = base64.b64decode(data["content"]).decode()
        except (TypeError, KeyError, ValueError):
            text = None
    m = re.search(r'^ *"copier==([^"]+)",?$', text or "", re.MULTILINE)
    if m:
        return m.group(1), None
    where = f"tools/copier/pyproject.toml at plinth {sha[:12]}"
    return None, (f"copier's version not read: {where} names none" if text is not None
                  else f"copier's version not read: {where} " + ("not found" if data is web.ABSENT else "offline or API error"))


def copier_answers(root: Path) -> dict[str, str] | None:
    """.copier-answers.yml as a flat mapping. Not a YAML parser (standard
    library only): one `key: value` per line, quotes stripped. The file the
    door writes has no nesting."""
    p = root / ".copier-answers.yml"
    if not p.is_file():
        return None
    out: dict[str, str] = {}
    for line in render.read(p).splitlines():
        m = re.match(r"^([A-Za-z_]\w*):\s*(.*)$", line)
        if m:
            out[m.group(1)] = m.group(2).strip().strip("'\"")
    return out


# The areas this one calls that read it at import time load after it (#1521).
from . import adoption_record
