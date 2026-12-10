"""floor-check: The experimental reads (#1114, #1120), behind --experimental.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import fnmatch
import itertools
import json
import os
import posixpath
import re
import shlex
import subprocess
from pathlib import Path
from typing import NamedTuple, cast

from . import core, registry, render, web

# ── experimental workflow reads (#1114), behind --experimental ───────────
# An AI agent action reads the text it is given as its prompt. In a workflow
# that text can come from anyone who opens an issue or writes a comment, and
# with a write permission or a secret the agent can act on it. zizmor 1.29.0
# at --min-severity medium reported nothing on this shape (measured
# 2026-11-25); the check is re-read at each zizmor pin raise and retired when
# zizmor reports it.
AI_AGENT_ACTIONS = ("anthropics/claude-code-action", "google-github-actions/run-gemini-cli", "openai/codex-action",
                    "actions/ai-inference")
UNTRUSTED_TRIGGERS = ("issues", "issue_comment", "pull_request_target", "pull_request_review_comment", "discussion",
                      "discussion_comment", "workflow_run")
AUTHOR_GATE = re.compile(r"author_association|github\.(?:triggering_)?actor\b|github\.event\.sender\.login")
# An `if:` that names the author but may let anyone through: a negation, an
# `||`, or `!`. Not evaluated: such a condition is not verified, not a pass.
LOOSE_GATE = re.compile(r"!=|\|\||!(?!=)")
REGISTRY_TOKEN_SECRET = re.compile(r"\bsecrets(?:\.|\[\s*['\"])(PYPI\w*|TWINE_PASSWORD|NPM_TOKEN|NODE_AUTH_TOKEN|"
                                   r"CARGO_REGISTRY_TOKEN)\b", re.IGNORECASE)
SECRET_READ = re.compile(r"\bsecrets(?:\.|\[)")
WF_KEY = re.compile(r"""^(\s*)(?:-\s+)?['"]?([\w-]+)['"]?\s*:(?:\s+(.*?))?\s*(?:#.*)?$""")


def workflow_triggers(text: str) -> set[str] | None:
    """The events a workflow's `on:` names, or None when it is in a form not
    read here. Lines, as yaml_lines reads them."""
    lines = list(leftovers.yaml_lines(text))
    for i, (_, indent, line) in enumerate(lines):
        m = WF_KEY.match(line)
        if indent or not m or m.group(2) not in ("on", "true"):
            continue
        value = (m.group(3) or "").strip()
        if value:
            if value[0] in "{[" and value.count(value[0]) != value.count("}" if value[0] == "{" else "]"):
                return None   # a flow collection that goes on past this line
            if re.fullmatch(r"[\w-]+", value):
                return {value}
            if value.startswith(("{", "[")):
                # Each top-level entry's key, its quotes taken off after the
                # colon is found, so `{'issues': {}}` reads `issues` (#1294).
                keys = set()
                entries = flow_entries(value)
                if entries is None:
                    return None   # a collection that does not read whole: not verified
                for part in entries:
                    key = flow_key(part).strip()
                    if len(key) > 1 and key[0] == key[-1] and key[0] in "'\"":
                        key = key[1:-1]
                    if not re.fullmatch(r"[\w-]+", key):
                        return None   # a key in a form not read here
                    keys.add(key)
                # Fail-safe (#1294 review, the third quote finding): the parse is
                # trusted only where a plain word scan agrees. An untrusted trigger
                # named as a word that the parse did not read as a key leaves the
                # workflow not verified, never read as no such event.
                named = {t for t in UNTRUSTED_TRIGGERS if re.search(rf"(?<![\w-]){t}(?![\w-])", value)}
                if named - keys:
                    return None
                return keys
            return None
        events = set()
        child = None
        for _, ind, ln in lines[i + 1:]:
            if ind == 0:
                item = re.fullmatch(r"-\s+['\"]?([\w-]+)['\"]?\s*(?:#.*)?", ln)
                if item and child is None:
                    events.add(item.group(1))   # on:\n- issues (an indentless list)
                    continue
                if child is None and ln.lstrip().startswith("-"):
                    return None
                break
            child = ind if child is None else child
            km = WF_KEY.match(ln)
            if ind == child:
                item = re.fullmatch(r"\s*-\s+['\"]?([\w-]+)['\"]?\s*(?:#.*)?", ln)
                if item:
                    events.add(item.group(1))   # on:\n  - issues
                elif not km or ln.lstrip().startswith("-"):
                    return None
                else:
                    events.add(km.group(2))
        return events
    return None


def flow_scan(text: str):
    """Yield (index, character, depth, quoted) for each character of a flow
    collection's text, as YAML reads it (#1294 review, for the whole kind): a
    quote opens a scalar only where a scalar starts (the text's start, or
    after `{`, `[`, `,` or `:`), so an apostrophe inside a plain scalar
    (`[it's]`) is text; `\\` escapes inside double quotes, and `''` is a
    quote inside single quotes. The last item is (len, "", depth, quote): a
    quote still open or a depth not back to 0 means the text is not read."""
    depth, quote, last, i = 0, None, "", 0
    while i < len(text):
        ch = text[i]
        if quote == '"' and ch == "\\":
            yield i, ch, depth, quote
            i += 2
            continue
        if quote == "'" and ch == "'" and text[i + 1:i + 2] == "'":
            yield i, ch, depth, quote
            i += 2
            continue
        was = quote
        if quote and ch == quote:
            quote = None
        elif not quote and ch in "'\"" and last in ("", "{", "[", ",", ":"):
            quote = ch
        elif not quote and ch in "{[":
            depth += 1
        elif not quote and ch in "}]":
            depth -= 1
        yield i, ch, depth, was or quote
        if not ch.isspace():
            last = ch if not (was or quote) or ch == was else last
        i += 1
    yield len(text), "", depth, quote


def flow_entries(value: str) -> list[str] | None:
    """The top-level entries of a one-line flow collection (`{a: {b: c}, d}`,
    `[a, b]`), split at the commas outside nested collections and quotes, or
    None when the collection does not read whole (a quote left open, a
    bracket left unmatched)."""
    body = value.strip()[1:-1]
    parts, cur = [], ""
    for i, ch, depth, quoted in flow_scan(body):
        if i == len(body):
            if quoted or depth != 0:
                return None
            break
        if ch == "," and depth == 0 and not quoted:
            parts.append(cur)
            cur = ""
            continue
        cur += body[i:i + 2] if (quoted == '"' and ch == "\\") or (quoted == "'" and body[i:i + 2] == "''") else ch
    parts.append(cur)
    return [x for x in parts if x.strip()]


def flow_key(entry: str) -> str:
    """A flow entry's key: the text before its first `:` outside quotes and
    nested collections, or the whole entry for a list item."""
    text = entry.lstrip()
    for i, ch, depth, quoted in flow_scan(text):
        if ch == ":" and depth == 0 and not quoted:
            return text[:i]
    return text


# A YAML node with an anchor (`&x`), an alias (`*x`) or a tag (`!x`): `&`, `*` or
# `!` followed by a name, at the start of a value (after `key: ` or `- `) or of a
# flow collection's entry (after `[`, `{`, `,` or `: ` inside one). Inside a
# plain scalar (`run: a && b`, `if [ ! -f x ]`, `cp {*.whl,x}`) it is text,
# and `&&`, `!=` or a `!` before a space is no node (#1294 review).
NODE_START = re.compile(r"[&*!](?![&=\s])")
FLOW_NODE = re.compile(r"[\[{,:]\s*[&*!](?![&=\s])")
VALUE_OF = re.compile(r"""(?:['"]?[\w-]+['"]?|<<)\s*:(?:\s+(.*))?$""")


def workflow_unread_form(text: str) -> str | None:
    """Why the line reader cannot judge a workflow's agent shape, or None: a
    node with an anchor, an alias or a tag anywhere in its syntax lines (a
    `permissions: *shared`, a `jobs: &x`, a merge key `<<: *base`), a flow
    collection standing on its own line (`jobs:` then `{a: …}` below it), or a
    `jobs:` whose value is on its own line. Each form is not verified, never
    read as nothing there (#1294). Quotes, comments, expressions and block
    scalars' text are not read."""
    anchor = "holds a YAML anchor, alias or tag, which this checker does not follow"
    for n, ind, line in leftovers.yaml_lines(text):
        # An expression (`${{ !cancelled() }}`) is GitHub's, not YAML's.
        bare = re.sub(r"\$\{\{.*?\}\}", "x", without_comments(line))
        bare = re.sub(r"'[^']*'|\"(?:[^\"\\]|\\.)*\"", "''", bare).rstrip()
        rest = re.sub(r"^\s*(?:-\s+)*", "", bare)
        if rest.startswith("<<"):
            return f"line {n} holds a YAML merge key, which this checker does not follow"
        if NODE_START.match(rest):
            return f"line {n} {anchor}"
        m = VALUE_OF.match(rest)
        value = (m.group(1) or "").strip() if m else rest
        if m and NODE_START.match(value):
            return f"line {n} {anchor}"
        if value.startswith(("[", "{")) and FLOW_NODE.search(value):
            return f"line {n} {anchor}"
        if not m and rest.startswith(("[", "{")) and ind > 0:
            return f"line {n} holds a flow collection on its own line, which this checker does not read"
        k = WF_KEY.match(line)
        if ind == 0 and k and k.group(2) == "jobs" and (k.group(3) or "").strip():
            return f"line {n}'s `jobs:` is in a form this checker does not read"
    return None


def key_block(raw: list[str], i: int) -> str:
    """Line i of `raw` and the lines below it indented deeper: a key's whole value."""
    indent = len(raw[i]) - len(raw[i].lstrip())
    out = [raw[i]]
    for ln in raw[i + 1:]:
        if ln.strip() and len(ln) - len(ln.lstrip()) <= indent:
            break
        out.append(ln)
    return "\n".join(out)


def workflow_jobs(text: str) -> list[tuple[str, int, int]]:
    """(job id, first line index, end line index) of each job under `jobs:`."""
    raw = text.splitlines()
    syntax = [(n - 1, ind, ln) for n, ind, ln in leftovers.yaml_lines(text)]
    start = next((k for k, (_, ind, ln) in enumerate(syntax)
                  if ind == 0 and (m := WF_KEY.match(ln)) and m.group(2) == "jobs" and not m.group(3)), None)
    if start is None:
        return []
    jobs: list[tuple[str, int, int]] = []
    job_indent = None
    for idx, ind, ln in syntax[start + 1:]:
        if ind == 0:
            if jobs:
                jobs[-1] = (jobs[-1][0], jobs[-1][1], idx)
            return jobs
        job_indent = ind if job_indent is None else job_indent
        m = WF_KEY.match(ln)
        if ind == job_indent and m:
            if jobs:
                jobs[-1] = (jobs[-1][0], jobs[-1][1], idx)
            jobs.append((m.group(2), idx, len(raw)))
    return jobs


def agent_action(value: str) -> str | None:
    """The AI agent action a `uses:` value names (any case, a subpath too), or None."""
    v = value.lower()
    return next((x for x in AI_AGENT_ACTIONS if v.startswith((x + "@", x + "/"))), None)


def without_comments(text: str) -> str:
    """`text` with each line's YAML comment (a `#` after a space, outside
    quotes) taken off: a name in a comment is no condition."""
    out = []
    for ln in text.splitlines():
        quote, cut = None, len(ln)
        for i, ch in enumerate(ln):
            if quote:
                quote = None if ch == quote else quote
            elif ch in "'\"":
                quote = ch
            elif ch == "#" and (i == 0 or ln[i - 1] in " \t"):
                cut = i
                break
        out.append(ln[:cut])
    return "\n".join(out)


def author_gate(conds: list[str]) -> str:
    """"gate" when one of the `if:` texts names the author and reads as a
    positive check, "loose" when one names it beside a negation or an `||`
    (not evaluated, so not verified), "" when none names it. Comments are
    not read."""
    conds = [without_comments(c) for c in conds]
    named = [c for c in conds if AUTHOR_GATE.search(c)]
    if any(not LOOSE_GATE.search(c.split(":", 1)[1] if ":" in c else c) for c in named):
        return "gate"
    return "loose" if named else ""


def check_agent_workflows(root: Path) -> None:
    """FC-D09: an AI agent action in a workflow that untrusted text triggers,
    in a job holding a write permission or a secret, with no author_association
    or actor condition on the job or the agent's step. A job with no
    `permissions:` (and none at the top) holds the default token, which the
    repository's setting may make writable: that counts as holding write. A
    secret in the workflow's top-level `env:` is every job's. An `if:` that
    names the author beside a negation or an `||`, and a job that calls a
    reusable workflow, are not verified: neither is followed here."""
    files = leftovers.workflow_files(root)
    if not files:
        registry.emit("FC-D09", "info", "none")
        return
    found = unread = 0
    for p in files:
        rel = p.relative_to(root).as_posix()
        try:
            text = p.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            unread += 1
            registry.emit("FC-D09", "unknown", "unread", {"rel": rel, "why": "the file could not be read"}, reason="unreadable")
            continue
        low = text.lower()
        calls = re.search(r"^\s+uses:\s*['\"]?[^\s'\"#]+/\.github/workflows/", text, re.MULTILINE) \
            or re.search(r"^\s+uses:\s*['\"]?\./", text, re.MULTILINE)
        agent = any(a in low for a in AI_AGENT_ACTIONS)
        if not agent and not calls:
            continue
        events = workflow_triggers(text)
        if events is None and not agent:
            continue   # a reusable-workflow call with no `on:` read: no agent of its own to name
        if events is None:
            unread += 1
            registry.emit("FC-D09", "unknown", "unread", {"rel": rel, "why": "its `on:` is in a form this checker does not read"},
                 reason="on: not read")
            continue
        untrusted = sorted(events & set(UNTRUSTED_TRIGGERS))
        if not untrusted:
            continue
        form = workflow_unread_form(text)
        if form:
            unread += 1
            registry.emit("FC-D09", "unknown", "unread", {"rel": rel, "why": form}, reason="YAML form not read")
            continue
        raw = text.splitlines()
        syntax = {n - 1 for n, _, _ in leftovers.yaml_lines(text)}
        top = {m.group(2): n - 1 for n, ind, ln in leftovers.yaml_lines(text) if ind == 0 and (m := WF_KEY.match(ln))}
        top_perms = key_block(raw, top["permissions"]) if "permissions" in top else None
        top_secret = "env" in top and SECRET_READ.search(key_block(raw, top["env"]))
        for job, a, b in workflow_jobs(text):
            body = raw[a:b]
            child = next((len(ln) - len(ln.lstrip()) for ln in body[1:] if ln.strip() and not ln.lstrip().startswith("#")), 0)
            keys = {m.group(2): k for k, ln in enumerate(body) if (m := WF_KEY.match(ln)) and len(m.group(1)) == child
                    and not ln.lstrip().startswith("-")}
            perms = key_block(body, keys["permissions"]) if "permissions" in keys else top_perms
            holding = []
            if perms is None:
                holding.append("the default token (no permissions: set)")
            elif re.search(r"\bwrite\b|write-all", perms):
                holding.append("a write permission")
            joined = "\n".join(body)
            if top_secret or SECRET_READ.search(joined) or re.search(r"^\s+secrets:\s*inherit", joined, re.MULTILINE):
                holding.append("a secret")
            if not holding:
                continue
            job_if = [key_block(body, keys["if"])] if "if" in keys else []
            if "uses" in keys:
                if author_gate(job_if) != "gate":
                    unread += 1
                    registry.emit("FC-D09", "unknown", "unread", {"rel": rel, "why": f"job {job} calls a reusable workflow, "
                                                         "which this checker does not follow for an AI agent"},
                         reason="reusable workflow not followed")
                continue
            for k, ln in enumerate(body):
                if a + k not in syntax:
                    continue
                um = leftovers.USES_LINE.match(ln)
                if not um or not agent_action(um.group(2)):
                    if any(x in ln.lower() for x in AI_AGENT_ACTIONS):
                        unread += 1
                        registry.emit("FC-D09", "unknown", "unread", {"rel": rel, "why": f"line {a + k + 1} names an AI agent "
                                                             "action in a form this checker does not read"},
                             reason="uses not read")
                    continue
                step = k
                while step > 0 and not body[step].lstrip().startswith("-"):
                    step -= 1
                # The step's own keys: syntax lines at its property indent, not a block scalar's text.
                prop = len(cast("re.Match[str]", re.match(r"\s*-\s+", body[step] + " ")).group(0))
                step_lines = key_block(body, step).splitlines()
                ifs = [key_block(step_lines, j) for j, s in enumerate(step_lines)
                       if a + step + j in syntax and re.match(r"""\s*(?:-\s+)?['"]?if['"]?\s*:""", s)
                       and (j == 0 or len(s) - len(s.lstrip()) == prop)]
                gate = author_gate(job_if + ifs)
                if gate == "gate":
                    continue
                if gate == "loose":
                    unread += 1
                    registry.emit("FC-D09", "unknown", "unread", {"rel": rel, "why": f"job {job}'s `if:` names the author beside a "
                                                         "negation or an `||`, which this checker does not evaluate"},
                         reason="author condition not evaluated")
                    continue
                found += 1
                registry.emit("FC-D09", "warn", "bad", {"rel": rel, "line": a + k + 1, "job": job,
                                              "action": um.group(2).split("@", 1)[0], "triggers": ", ".join(untrusted),
                                              "holding": " and ".join(holding)})
                registry.emit("FC-D09", "info", "hint", {"job": job})
    if not found and not unread:
        registry.emit("FC-D09", "pass", "good", {"count": len(files), "s": "s" * (len(files) != 1)})


PR_TRIGGERS = ("pull_request", "pull_request_target")


def check_pr_job_if(root: Path) -> None:
    """FC-D11 (#1496): a job with a job-level `if:` in a workflow that runs on
    `pull_request` or `pull_request_target`. Where the `if:` is false the pull
    request shows the job as a skipped check, and scripts/merge-when-green.sh
    stops on a skipped check (a skip is not a pass), which a re-run does not
    change. A step-level `if:` skips a step, not the check, and is not read. A
    job running an AI agent action (a `uses:` line) in a workflow FC-D09 reads
    (`pull_request_target`) keeps FC-D09's reading of its `if:`. An `on:` or a
    YAML form not read leaves the file not verified, and so does a job (or
    `jobs:`) written on one line, as a flow mapping. One `if:` is admitted
    (#1500): CLOSED_EDITED_IF as written, the job's only `if:`, on one of
    CLOSED_EDITED_JOBS."""
    files = leftovers.workflow_files(root)
    if not files:
        registry.emit("FC-D11", "info", "none")
        return
    found = unread = 0
    for p in files:
        rel = p.relative_to(root).as_posix()
        try:
            text = p.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            unread += 1
            registry.emit("FC-D11", "unknown", "unread", {"rel": rel, "why": "the file could not be read"}, reason="unreadable")
            continue
        if not re.search(r"(?<![\w-])pull_request(?:_target)?(?![\w-])", text):
            continue
        events = workflow_triggers(text)
        if events is None:
            unread += 1
            registry.emit("FC-D11", "unknown", "unread", {"rel": rel, "why": "its `on:` is in a form this checker does not read"},
                 reason="on: not read")
            continue
        triggers = [t for t in PR_TRIGGERS if t in events]
        if not triggers:
            continue
        form = workflow_unread_form(text)
        if form:
            unread += 1
            registry.emit("FC-D11", "unknown", "unread", {"rel": rel, "why": form}, reason="YAML form not read")
            continue
        raw = text.splitlines()
        syntax = {n - 1 for n, _, _ in leftovers.yaml_lines(text)}
        d09 = bool(events & set(UNTRUSTED_TRIGGERS))
        # `jobs:` or a job written on one line (a flow mapping, an alias) has
        # keys this checker does not read: not verified, never passed (#1497 review).
        flow = [m.group(2) for n, ind, ln in leftovers.yaml_lines(text) if (m := WF_KEY.match(ln)) and m.group(3)
                and ind == 0 and m.group(2) == "jobs"]
        flow += [job for job, a, _ in workflow_jobs(text) if (m := WF_KEY.match(raw[a])) and m.group(3)]
        if flow:
            unread += 1
            what = "its `jobs:`" if flow[0] == "jobs" else f"job {flow[0]}"
            registry.emit("FC-D11", "unknown", "unread", {"rel": rel, "why": f"{what} is written on one line, in a form this "
                                                 "checker does not read"}, reason="YAML form not read")
            continue
        for job, a, b in workflow_jobs(text):
            body = raw[a:b]
            child = next((len(ln) - len(ln.lstrip()) for ln in body[1:] if ln.strip() and not ln.lstrip().startswith("#")), 0)
            keys = {m.group(2): k for k, ln in enumerate(body) if (m := WF_KEY.match(ln)) and len(m.group(1)) == child
                    and not ln.lstrip().startswith("-")}
            if "if" not in keys:
                continue
            k = keys["if"]
            after = next((body[j] for j in range(k + 1, len(body)) if a + j in syntax), None)
            # The job's only `if:`: a double-quoted key with an escape can spell a second one.
            once = sum(1 for ln in body if (m := WF_KEY.match(ln)) and m.group(2) == "if" and len(m.group(1)) == child
                       and not ln.lstrip().startswith("-")) == 1 \
                and not any(re.match(r'^\s*(?:-\s+)?"[^"]*\\', ln) for ln in body)
            if (rel, job) in leftovers.CLOSED_EDITED_JOBS and once and leftovers.closed_edited_if(body[k], after):
                continue   # #1500's one admitted condition
            if d09 and any(a + k in syntax and (um := leftovers.USES_LINE.match(ln)) and agent_action(um.group(2))
                           for k, ln in enumerate(body)):
                continue   # FC-D09 reads this job's `if:`
            found += 1
            registry.emit("FC-D11", "warn", "bad", {"rel": rel, "line": a + keys["if"] + 1, "job": job,
                                          "triggers": ", ".join(triggers)})
            registry.emit("FC-D11", "info", "hint", {"job": job})
    if not found and not unread:
        registry.emit("FC-D11", "pass", "good", {"count": len(files), "s": "s" * (len(files) != 1)})


def check_registry_token_workflows(root: Path) -> None:
    """FC-D10: a registry token read as `secrets.*` in any workflow, not
    only release.yml. A long-lived token publishes as long as it is valid;
    the registry's trusted publisher (OIDC) needs none."""
    files = leftovers.workflow_files(root)
    if not files:
        registry.emit("FC-D10", "info", "none")
        return
    found = unread = 0
    for p in files:
        rel = p.relative_to(root).as_posix()
        try:
            text = p.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            unread += 1
            registry.emit("FC-D10", "unknown", "unread", {"rel": rel}, reason="unreadable")
            continue
        names: dict[str, int] = {}
        # Every line but a comment: a `run: |` block reads secrets too.
        for n, ln in enumerate(text.splitlines(), 1):
            if ln.lstrip().startswith("#"):
                continue
            for m in REGISTRY_TOKEN_SECRET.finditer(ln):
                names.setdefault(m.group(1), n)
        for name, n in sorted(names.items(), key=lambda x: x[1]):
            found += 1
            registry.emit("FC-D10", "warn", "bad", {"rel": rel, "line": n, "name": name})
            registry.emit("FC-D10", "info", "hint", {"name": shlex.quote(name)})
    if not found and not unread:
        registry.emit("FC-D10", "pass", "good", {"count": len(files), "s": "s" * (len(files) != 1)})


def md_front_matter_name(text: str) -> str:
    """The value of `name:` in a Markdown template's front matter, or ""."""
    fm = re.match(r"^---\s*\n(.*?)\n---\s*\n", text, re.DOTALL)
    if not fm:
        return ""
    m = re.search(r"^name:[ \t]*(.*)$", fm.group(1), re.MULTILINE)
    # Quotes are syntax, not a name: `name: ""` has no title behind it.
    return m.group(1).strip().strip("'\"").strip() if m else ""


def yaml_body_is_list(text: str) -> bool:
    """Does `body:` hold a sequence? GitHub rejects a form whose body is not one.

    Regex, not a parser: this file is standard library only."""
    m = re.search(r"^body:[ \t]*(.*)$", text, re.MULTILINE)
    if not m:
        return False
    inline = m.group(1).strip()
    if inline:
        return inline.startswith("[")
    for line in text[m.end():].splitlines():
        if line.strip():
            return re.match(r"^\s*-\s", line) is not None
    return False


def check_issue_forms(files: dict[str, str], where: str) -> None:
    # Presence is judged by what is there, not by filename: GitHub reads every
    # form in the folder whatever it is called, so a name this checker did not
    # expect is not a missing form.
    forms = {n: t for n, t in files.items() if n not in core.CONFIG_NAMES}
    # Found, not valid: this line says which files are there. Whether each is a
    # template GitHub will actually offer is the per-file verdict below.
    registry.verdict("FC-A10", bool(forms), {"where": where, "names": ", ".join(sorted(forms))})
    alias_trap = re.compile(r"^\s*[\w-]+:\s+[*&]")
    usable = 0
    for name, text in sorted(forms.items()):
        # `.yml` was already checked before this file started reading `.yaml`
        # and `.md`; those two are new ground. A defect found only because the
        # net widened is reported, not made to fail a build that passed
        # yesterday. Promoting one is a later decision, taken once consumers
        # have had a release to see it.
        known = name.endswith(".yml")
        bad = "fail" if known else "warn"
        if name.endswith(".md"):
            # A legacy Markdown template is front matter and prose. GitHub reads
            # its `name:` from that front matter; the key alone is not a name,
            # and without a value there is no title to list the template under.
            good = bool(md_front_matter_name(text))
            registry.verdict("FC-A12", good, {"name": name}, "warn")   # a `.md` is new ground: never a FAIL
            usable += good
            continue
        keys = [k for k in ("name:", "description:", "body:") if not re.search(rf"^{k}", text, re.MULTILINE)]
        registry.verdict("FC-A13", not keys, {"name": name, "keys": keys}, bad)
        # A value starting with `*` or `&` is read as a YAML alias and breaks the whole form.
        trap = [n for n, ln in enumerate(text.splitlines(), 1) if alias_trap.match(ln)]
        registry.verdict("FC-A14", not trap, {"name": name, "lines": trap}, bad)
        # `labels:` is plinth's policy, not GitHub's syntax: forms are valid
        # without it, so it does not decide whether GitHub can offer the file.
        labelled = re.search(r"^labels:\s*\[.+\]", text, re.MULTILINE) or re.search(r"^labels:\s*\n\s+- ", text, re.MULTILINE)
        registry.verdict("FC-A15", labelled is not None, {"name": name}, bad)
        # `body:` holding a scalar is a form GitHub rejects. This check is new
        # ground for every extension, so it never fails on its own; it decides
        # `usable` only for the extensions this file did not read before, where
        # no repository can have been passing on the strength of it.
        listed = yaml_body_is_list(text)
        if not keys:
            registry.verdict("FC-A16", listed, {"name": name}, "warn")
        usable += not keys and not trap and (listed or known)
    # An invalid extra is a WARN because the repository passed without it being
    # read. A repository whose every template is invalid never passed: it failed
    # the old filename check too, so leaving it green would be a loosening, not
    # compatibility.
    if forms:
        registry.verdict("FC-A17", usable > 0, {"where": where})


def check_gitlab_templates(root: Path) -> None:
    """GitLab offers every `.md` under .gitlab/issue_templates/ and
    .gitlab/merge_request_templates/ by file name; no front matter. An issue
    template labels its issues with a `/label ~name` quick action, as
    plinth-template renders them; one without it is a WARN, as on GitHub."""
    for cid, where in (("FC-A20", ".gitlab/issue_templates"), ("FC-A21", ".gitlab/merge_request_templates")):
        d = root / where
        found = sorted(p.name for p in d.iterdir() if p.is_file() and p.suffix == ".md" and p.stat().st_size > 0) \
            if d.is_dir() else []
        registry.verdict(cid, bool(found), {"names": ", ".join(found)})
        if cid == "FC-A20":
            for name in found:
                registry.verdict("FC-A22", re.search(r"^/label\s+~\S", render.read(d / name), re.MULTILINE) is not None,
                        {"name": name}, "warn")


def check_gitattributes(root: Path) -> None:
    p = root / ".gitattributes"
    if not registry.verdict("FC-A23", p.is_file()):
        return
    rules: list[tuple[str, list[str]]] = []
    for line in render.read(p).splitlines():
        line = line.split("#", 1)[0].strip()
        if line:
            pattern, *attrs = line.split()
            rules.append((pattern, attrs))
    registry.verdict("FC-A24", any(pat == "*" and "text=auto" in attrs for pat, attrs in rules))
    if any(root.rglob("uv.lock")):
        registry.verdict("FC-A25", any(pat == "uv.lock" and "linguist-generated" in attrs for pat, attrs in rules))
    # diff=/merge=/filter= drivers need each user's local git config; a committed
    # rule that only works with local setup makes people think it is working.
    builtin = {
        "merge": {"", "true", "false", "binary", "text", "union"},
        "diff": {"", "true", "false", "ada", "bash", "bibtex", "cpp", "csharp", "css", "dts", "elixir",
                 "fortran", "fountain", "golang", "html", "java", "kotlin", "markdown", "matlab", "objc",
                 "pascal", "perl", "php", "python", "ruby", "rust", "scheme", "tex"},
        "filter": {"", "true", "false"},
    }
    local_only = [f"{pat}: {a}" for pat, attrs in rules for a in attrs
                  if a.partition("=")[0] in builtin and a.partition("=")[2] not in builtin[a.partition("=")[0]]]
    registry.verdict("FC-A26", not local_only, {"rules": local_only})


def check_agent_settings(root: Path, host: str = "github") -> None:
    p = root / ".claude" / "settings.json"
    if not registry.verdict("FC-B01", p.is_file()):
        return
    try:
        deny = json.loads(render.read(p)).get("permissions", {}).get("deny", [])
    except json.JSONDecodeError:
        registry.emit("FC-B02", "fail", "bad")
        return
    def bash_rule_stops(cmd: str, d: str) -> bool:
        """A `*` in a Bash rule matches any text and nothing else is special
        (fnmatch would read `?` and `[...]` too). `Bash(source .env*` is not a
        rule: without the closing parenthesis `d[5:-1]` would drop the `*`."""
        if not (d.startswith("Bash(") and d.endswith(")")):
            return False
        return re.fullmatch(".*".join(map(re.escape, d[5:-1].split("*"))), cmd) is not None

    wants = {
        "rm -rf": lambda d: d.startswith("Bash(rm -rf"),
        "gh auth token": lambda d: d.startswith("Bash(gh auth token"),
        ".env reads": lambda d: d.startswith("Read(./.env"),
        # `Read(./.env)` also stops `cat`, `head`, `tail`, `sed`, `grep` and `<`
        # in Bash; `. ./.env` and `source .env` go through it (#128).
        "`. ./.env`": lambda d: bash_rule_stops(". ./.env", d),
        "`source .env`": lambda d: bash_rule_stops("source .env", d),
        # The Read deny's Bash check sees only a top-level command; `$(cat .env)`
        # and `(cat .env)` ran past it. A Bash rule reaches those (#136).
        "`cat .env`": lambda d: bash_rule_stops("cat .env", d),
        "`grep KEY .env`": lambda d: bash_rule_stops("grep KEY .env", d),
        "gh config reads": lambda d: d.startswith("Read(~/.config/gh"),
    }
    if host == "gitlab":
        # glab in gh's place (plinth-template v1.13.0): `-t` is `--show-token`
        # spelled short, so a deny of one alone leaves the other open.
        del wants["gh auth token"], wants["gh config reads"]
        wants["glab auth status --show-token"] = lambda d: bash_rule_stops("glab auth status --show-token", d)
        wants["glab auth status -t"] = lambda d: bash_rule_stops("glab auth status -t", d)
        wants["glab config get token"] = lambda d: bash_rule_stops("glab config get token", d)
        wants["glab config reads"] = lambda d: d.startswith("Read(~/.config/glab-cli")
    check_force_push_deny(deny)
    ids = {what: cid for cid, what, _ in registry.AGENT_DENIES}
    for what, match in wants.items():
        registry.verdict(ids[what], any(match(d) for d in deny))


# The spellings of a force push an agent writes, each with the command probed
# and the template's rule that denies it (plinth-template, #942). The first two
# are the floor; the rest were added after an agent in auto mode pushed
# `--force-with-lease`, which `Bash(git push --force:*)` does not match.
FORCE_PUSH_SPELLINGS = [
    ("`git push --force`", "git push --force", "Bash(git push --force:*)"),
    ("`git push -f`", "git push -f", "Bash(git push -f:*)"),
    ("`--force-with-lease`", "git push --force-with-lease", "Bash(git push *--force*)"),
    ("`--force` after other arguments", "git push origin b --force", "Bash(git push *--force*)"),
    ("`-f` after other arguments", "git push origin b -f", "Bash(git push * -f)"),
    ("a `+` refspec", "git push origin +b", "Bash(git push *+*)"),
    ("`git -C <dir> push --force`", "git -C d push --force", "Bash(git * push *--force*)"),
    ("`git -C <dir> push -f`", "git -C d push -f", "Bash(git * push -f)"),
    ("`git -C <dir> push <b> -f`", "git -C d push origin b -f", "Bash(git * push * -f)"),
    ("`git -C <dir> push +<b>`", "git -C d push origin +b", "Bash(git * push *+*)"),
    ("`-f` between other arguments", "git push origin -f b", "Bash(git push * -f *)"),
    ("`git -C <dir> push -f <b>`", "git -C d push -f origin b", "Bash(git * push -f *)"),
]


def deny_rule_matches(rule: str, cmd: str) -> bool:
    """Claude Code's documented Bash matching: a trailing `:*` is a trailing
    ` *`, whose space is part of the rule; it also matches the bare command
    only when it is the rule's only wildcard (`Bash(git push * -f *)` does
    not match `git push origin b -f`); any other `*` matches any text;
    nothing else is special."""
    if not (rule.startswith("Bash(") and rule.endswith(")")):
        return False
    body, tail = rule[5:-1], ""
    if body.endswith(":*"):
        body = body[:-2] + " *"
    if body.endswith(" *") and body.count("*") == 1:
        body, tail = body[:-2], "(?: .*)?"
    return re.fullmatch(".*".join(map(re.escape, body.split("*"))) + tail, cmd, re.DOTALL) is not None


def check_force_push_deny(deny: list) -> None:
    """Names the spellings the rules deny, not only that one rule starts with
    `Bash(git push --force` (#942). Neither of the first two denied is a FAIL,
    as before; a wider spelling missing is new ground, so a WARN."""
    rules = [d for d in deny if isinstance(d, str)]
    stops = {label: any(deny_rule_matches(r, cmd) for r in rules) for label, cmd, _ in FORCE_PUSH_SPELLINGS}
    denied = [label for label, hit in stops.items() if hit]
    floor = [label for label, _, _ in FORCE_PUSH_SPELLINGS[:2]]
    if not any(stops[label] for label in floor):
        registry.emit("FC-B03", "fail", "bad")
        return
    missing = [(label, rule) for label, _, rule in FORCE_PUSH_SPELLINGS if not stops[label]]
    if not missing:
        registry.emit("FC-B03", "pass", "good", {"denied": ", ".join(denied)})
        return
    registry.emit("FC-B03", "warn", "partly", {"denied": ", ".join(denied), "missing": ", ".join(label for label, _ in missing)})
    adds = list(dict.fromkeys(rule for _, rule in missing))
    registry.emit("FC-B03", "info", "add", {"rules": ", ".join(json.dumps(r) for r in adds)})


# The three predicates below were named by #42 and shipped by #95. Each is new
# ground: a repository passed yesterday without them being read, so a finding is
# a WARN, and promoting one to FAIL is a compatibility decision taken later.

# Placeholder dotenv names: committed on purpose, values not real.
# Every git call (#1119): no fsmonitor program, no hook, no system config, and
# no lazy fetch from a promisor remote the checkout names (GIT_NO_LAZY_FETCH,
# git 2.45 and later; #1278). With `git()`'s filter pairs, reading a
# repository someone else wrote runs none of the programs it configures for
# these reads.
GIT_SAFE = ("-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null")
# The keys that make a filter driver run a program, emptied (#1278).
FILTER_OFF = (("clean", ""), ("smudge", ""), ("process", ""), ("required", "false"))


def filters_off(listing: bytes, env: dict[str, str]) -> dict[str, str]:
    """GIT_CONFIG_KEY_n/VALUE_n pairs emptying every filter driver that a config
    other than the person's own (global) and the machine's (system) names: the
    checkout's local and worktree config and what they include. Environment
    pairs, not `-c`, since a name may hold a `=`. `listing` is
    `git config --show-scope --null --get-regexp ^filter\\.`."""
    parts = listing.split(b"\0")
    names = {kv.split(b"\n", 1)[0].decode("utf-8", "surrogateescape")[len("filter."):].rsplit(".", 1)[0]
             for scope, kv in zip(parts[0::2], parts[1::2]) if scope not in (b"global", b"system")}
    try:
        n = int(env.get("GIT_CONFIG_COUNT") or 0)
    except ValueError:
        n = 0
    out: dict[str, str] = {}
    for name in sorted(names):
        for key, value in FILTER_OFF:
            out[f"GIT_CONFIG_KEY_{n}"], out[f"GIT_CONFIG_VALUE_{n}"] = f"filter.{name}.{key}", value
            n += 1
    return {**out, "GIT_CONFIG_COUNT": str(n)} if out else {}


def git(root: Path, *args: str, system_config: bool = False, filters: bool = True, **kw) -> subprocess.CompletedProcess:
    """`git -C <root> <args>` with GIT_SAFE, GIT_CONFIG_NOSYSTEM=1,
    GIT_NO_LAZY_FETCH=1 and GIT_NO_REPLACE_OBJECTS=1, and every
    filter driver the checkout configures emptied (`filters_off`). When that
    config cannot be read, git is not run: the result is exit 128.
    `system_config` keeps the system level for a read whose subject is every
    level git reads (FC-G07's credential helpers): the system file is the
    machine's, not the repository's, and a `config` read runs no program."""
    # GIT_NO_REPLACE_OBJECTS: an object is read as it is, not as a `git replace`
    # ref of the checkout says (#1306 review): every blob, tree and commit the
    # checker reads is what a push or the next commit carries.
    env = {**os.environ, "GIT_NO_LAZY_FETCH": "1", "GIT_NO_REPLACE_OBJECTS": "1"}
    if not system_config:
        env["GIT_CONFIG_NOSYSTEM"] = "1"
    if filters:
        f = git(root, "config", "--show-scope", "--null", "--get-regexp", r"^filter\.", filters=False,
                capture_output=True, timeout=30)
        if f.returncode not in (0, 1):   # 1: no filter key
            text = kw.get("text") or kw.get("encoding")
            return subprocess.CompletedProcess(list(args), 128, "" if text else b"", "filter config not read")
        env.update(filters_off(f.stdout, env))
    return subprocess.run(["git", *GIT_SAFE, "-C", str(root), *args], env=env, check=False, **kw)


DOTENV_PLACEHOLDERS = {".env.example", ".env.sample", ".env.template"}


def check_tracked_dotenv(root: Path) -> None:
    """Is a `.env` or `.env.<anything>` in the index? The evidence is git's, not
    the disk's: an untracked local `.env` is what `.gitignore` is for. `.env`,
    a `.local` file and a copy are judged by name; a framework's mode file by
    its content, clean only when read whole (#1117). This is not a secret
    scanner (history, other file names and `.envrc` are outside it)."""
    try:
        r = git(root, "ls-files", "-z", capture_output=True, timeout=30,
                encoding="utf-8", errors="replace")  # a file name is any bytes; never a traceback
    except (OSError, subprocess.TimeoutExpired):
        r = None
    if r is None or r.returncode != 0:
        registry.emit("FC-A28", "unknown", "unread", reason="git could not list the tracked files")
        return
    tracked = [f for f in r.stdout.split("\0") if f]
    found = sorted(f for f in tracked if (n := f.rsplit("/", 1)[-1]) not in DOTENV_PLACEHOLDERS
                   and (n == ".env" or n.startswith(".env.")))
    warned = unread = 0
    for f in found:
        n = f.rsplit("/", 1)[-1]
        # `.env` and a `.local` file are a machine's own by every framework's
        # convention: a secret by name. A mode file (`.env.production`) is
        # committed on purpose by Vite, Next.js and others: read first (#1117).
        if n == ".env" or n.endswith(".local") or n[len(".env."):].lower() not in DOTENV_MODES:
            warned += 1
            registry.emit("FC-A28", "warn", "bad", {"file": f})
            registry.emit("FC-A28", "info", "untrack", {"quoted": shlex.quote(f)})
            continue
        text = dotenv_text(root, f)
        if text is UNREAD:
            unread += 1
            registry.emit("FC-A28", "unknown", "unreadmode", {"file": f}, reason="content not read")
            continue
        names, why = dotenv_secret_names(text)
        if why is None and len(text.encode("utf-8", errors="surrogateescape")) > READ_LIMIT:
            why = "larger than the 1 MiB read"
        if why is not None:
            # Not read whole: judged by its name, as before (#1453 review).
            warned += 1
            registry.emit("FC-A28", "warn", "bad", {"file": f})
            registry.emit("FC-A28", "info", "unparsed", {"why": why})
            registry.emit("FC-A28", "info", "untrack", {"quoted": shlex.quote(f)})
        elif names:
            warned += 1
            registry.emit("FC-A28", "warn", "valued", {"file": f, "names": ", ".join(names[:3]) + (" and more" if len(names) > 3 else "")})
            registry.emit("FC-A28", "info", "untrack", {"quoted": shlex.quote(f)})
        else:
            registry.emit("FC-A28", "info", "mode", {"file": f})
    if not warned and not unread:
        if found:
            registry.emit("FC-A28", "pass", "goodread", {"count": len(tracked), "modes": len(found),
                                                "files": "file" if len(found) == 1 else "files"})
        else:
            registry.emit("FC-A28", "pass", "good", {"count": len(tracked)})


# A name that holds a secret, and a value that is one: not empty, not a
# reference to another variable (`${X}`, `$X`; a default in one, `${X:-v}`, is
# a value). A browser-public prefix (NEXT_PUBLIC_, VITE_, ...) is shipped to
# every visitor by design. Every line must read as NAME=value on one line;
# any other shape is not judged clean (#1453 review).
DOTENV_LINE = re.compile(r"(?:export[ \t]+)?([A-Za-z_][A-Za-z0-9_.-]*)[ \t]*=[ \t]*(.*)")
DOTENV_SECRET_NAME = re.compile(r"KEY|TOKEN|SECRET|PASS|PWD|CREDENTIAL|PRIVATE|AUTH|DSN|SALT|COOKIE|SIGNING|WEBHOOK"
                                r"|CERT|(?:^|_)(?:PAT|SK|PW)(?:_|$)", re.IGNORECASE)
# A value shaped like a known secret, whatever its name.
DOTENV_SECRET_VALUE = re.compile(r"(?<![A-Za-z0-9])(?:sk_live_|rk_live_|ghp_|gho_|ghs_|ghu_|github_pat_|glpat-|xox[abpors]-"
                                 r"|AKIA[0-9A-Z]{12}|AIza[0-9A-Za-z_-]{20}|sk-(?:proj|ant|svcacct)-|npm_[A-Za-z0-9]{30})"
                                 r"|-----BEGIN|hooks\.slack\.com/"
                                 r"|discord(?:app)?\.com/api/webhooks/")
# A whole value that names another variable; a default or alternative in it
# (`-`, `=`, `+`, with or without `:`) is a value of its own, a `?` message is not.
DOTENV_REFERENCE = re.compile(r"\$\{([A-Za-z_][A-Za-z0-9_]*)(?::?([-=+?])(.*))?\}|\$[A-Za-z_][A-Za-z0-9_]*")
# The modes frameworks commit on purpose (Vite, Next.js, Create React App,
# Symfony's .env.dist); any other suffix (.env.bak, .env.old) is a copy of
# .env and a WARN by its name.
DOTENV_MODES = {"development", "dev", "test", "testing", "production", "prod", "staging", "preview", "ci", "e2e", "dist"}
DOTENV_PUBLIC = ("NEXT_PUBLIC_", "VITE_", "PUBLIC_", "REACT_APP_", "EXPO_PUBLIC_", "NUXT_PUBLIC_", "GATSBY_")
URL_PASSWORD = re.compile(r"[a-z][a-z0-9+.-]*://[^/\s:@]*:[^/\s@]+@", re.IGNORECASE)


def dotenv_text(root: Path, rel: str):
    """A tracked dotenv file's whole text as git's index holds it, comment
    lines kept (head_text drops them), up to READ_LIMIT characters; UNREAD
    when git cannot give it."""
    try:
        r = git(root, "cat-file", "blob", f":{rel}", capture_output=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return UNREAD
    if r.returncode != 0:
        return UNREAD
    # Cut in bytes, one past the limit: the caller's byte count then says the file was larger.
    return r.stdout[:READ_LIMIT + 1].decode("utf-8", errors="surrogateescape")


DOTENV_ODD_BREAK = re.compile("[\x0b\x0c\x1c\x1d\x1e\x85\u2028\u2029]")


def read_dotenv(text: str) -> tuple[list[tuple[str, str]], str | None]:
    """(name, value) for each line of a dotenv file, and why a line could not
    be read as NAME=value on one line (None when every line was). A comment
    line and a blank line are skipped; a value in quotes must close on its
    line; an unquoted value ends at ` #`; a command substitution is not read."""
    pairs: list[tuple[str, str]] = []
    if DOTENV_ODD_BREAK.search(text):
        # Python splits lines there and dotenv does not (#1453 review).
        return pairs, "a line break other than a newline or carriage return"
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        line = raw.strip()
        if line.startswith("#"):
            # A value commented out is still in the file (#1453 review).
            c = DOTENV_LINE.fullmatch(line.lstrip("#").strip())
            if c and dotenv_secret_value(c.group(1), c.group(2).split(" #", 1)[0].strip().strip("'\"")):
                return pairs, "a commented-out value under a name that holds a secret"
            continue
        if not line:
            continue
        m = DOTENV_LINE.fullmatch(line)
        if m is None:
            return pairs, "a line that is not NAME=value"
        name, rest = m.groups()
        if rest[:1] in ("'", '"'):
            q, i, chars = rest[0], 1, []
            while i < len(rest) and rest[i] != q:
                if q == '"' and rest[i] == "\\" and i + 1 < len(rest):
                    i += 1
                chars.append(rest[i])
                i += 1
            if i >= len(rest):
                return pairs, "a quoted value that does not close on its line"
            if rest[i - 1] == "\\":
                # Read as closed here, as escaped by dotenv's own parser (#1453 review).
                return pairs, "a backslash before a closing quote"
            after = rest[i + 1:].strip()
            if after and not after.startswith("#"):
                return pairs, "text after a quoted value"
            value = "".join(chars)
        else:
            value = re.split(r"[ \t]#", rest, maxsplit=1)[0].strip()
        if "`" in value or "$(" in value:
            return pairs, "a command substitution"
        pairs.append((name, value))
    return pairs, None


def dotenv_secret_value(name: str, value: str) -> bool:
    """Whether one value may be a secret: a reference holds none, but its
    default or alternative is judged as the value."""
    if not value:
        return False
    m = DOTENV_REFERENCE.fullmatch(value)
    if m is not None:
        if m.group(2) in ("-", "=", "+"):
            return dotenv_secret_value(name, m.group(3))
        return False
    return bool(URL_PASSWORD.search(value) or DOTENV_SECRET_VALUE.search(value)
                or (DOTENV_SECRET_NAME.search(name) and not name.upper().startswith(DOTENV_PUBLIC)))


def dotenv_secret_names(text: str) -> tuple[list[str], str | None]:
    """The names in a dotenv file's text whose value may be a secret, and why
    the text could not be read whole (None when it was)."""
    pairs, why = read_dotenv(text)
    names = [n for n, v in pairs if dotenv_secret_value(n, v)]
    # A token's shape or a URL's password anywhere, a comment line or an
    # inline comment included: a key commented out is still in the file.
    if not names and why is None and any(DOTENV_SECRET_VALUE.search(ln) or URL_PASSWORD.search(ln)
                                         for ln in text.splitlines()):
        why = "a token's shape or a URL with a password outside a value it judges (a comment, say)"
    return names, why


# ── experimental: hidden characters and git config programs (#1120) ──────
# Characters a reader does not see but a model reads: zero-width, word
# joiners and invisible operators, bidirectional overrides and isolates, the
# tag block, and a byte-order mark anywhere but the start.
HIDDEN_CHARS = re.compile("[\u200b-\u200f\u2060-\u2064\u202a-\u202e\u2066-\u2069\ufeff\U000e0000-\U000e007f]")
INSTRUCTION_FILES = re.compile(r"(?:^|/)(?:AGENTS|CLAUDE)\.md$|^\.claude/|(?:^|/)SKILL\.md$|^skills/.+\.md$|"
                               r"^\.github/copilot-instructions\.md$|^\.cursor/rules/")
BLOB_LIMIT = 16 << 20   # an instruction file is read up to 16 MiB; a larger one is not verified
# `git config` keys whose value git runs as a program.
GIT_PROGRAM_KEYS = re.compile(r"core\.(?:fsmonitor|sshcommand|pager|editor|askpass|gitproxy)|pager\..+|"
                              r"diff\.external|diff\..+\.(?:textconv|command)|filter\..+\.(?:clean|smudge|process)|"
                              r"merge\..+\.driver|credential\.(?:.+\.)?helper|sequence\.editor|gpg\.(?:.+\.)?program|"
                              r"remote\..+\.(?:uploadpack|receivepack)")
GIT_BOOLEAN = re.compile(r"(?:true|false|yes|no|on|off|1|0)?", re.IGNORECASE)


def index_listing(root: Path) -> list[tuple[list[str], str]] | None:
    """`git ls-files -s -z` of root as (mode, blob id and stage; path) per
    entry, or None when git cannot list them. The listing is read as bytes:
    no `encoding=`, so no newline translation joins `a\\r` and `a\\n` (#1361),
    and each path is decoded alone with surrogateescape, so two names that
    differ only in bytes that are not UTF-8 stay two (#1306, #1310 review)."""
    try:
        r = git(root, "ls-files", "-s", "-z", capture_output=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return None
    out = []
    for entry in filter(None, r.stdout.split(b"\0")):
        meta, tab, path = entry.partition(b"\t")
        if tab:
            out.append((meta.decode("ascii", "replace").split(), path.decode("utf-8", "surrogateescape")))
    return out


def indexed(root: Path) -> list[tuple[str, str, str]] | None:
    """(mode, blob id, path) of every file in git's index, or None when git
    cannot list them. A path in a merge conflict has an empty id. A path is
    its bytes (index_listing)."""
    listing = index_listing(root)
    if listing is None:
        return None
    out = []
    for parts, path in listing:
        # A path in a merge conflict (a stage other than 0) has no one blob the
        # next commit carries: no id, so it is read as not given (#1310 review).
        oid = parts[1] if len(parts) > 2 and parts[2] == "0" else ""
        out.append((parts[0], oid, path))
    return out


def index_blobs(root: Path, ids: dict[str, str]) -> dict[str, bytes | None]:
    """Each path's blob, asked for by the blob id git's index gives it
    (<ids>: path to id); None for one git does not give or one over
    BLOB_LIMIT. An id holds no newline, so a path that does cannot add a
    request of its own and shift the answers onto other paths (#1310). Sizes
    are asked first (`--batch-check`), so a blob over the limit is never read
    into memory; the rest come in one `git cat-file --batch`."""
    out: dict[str, bytes | None] = dict.fromkeys(ids)
    paths = [p for p, oid in ids.items() if re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", oid)]
    if not paths:
        return out
    try:
        chk = git(root, "cat-file", "--batch-check", input="".join(f"{ids[p]}\n" for p in paths).encode(),
                  capture_output=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return out
    small = []
    for p, line in zip(paths, chk.stdout.decode("utf-8", "replace").splitlines()):
        head = line.split()
        if len(head) == 3 and head[0] == ids[p] and head[1] == "blob" and head[2].isdigit() \
                and int(head[2]) <= BLOB_LIMIT:
            small.append(p)
    if not small:
        return out
    try:
        r = git(root, "cat-file", "--batch", input="".join(f"{ids[p]}\n" for p in small).encode(), capture_output=True,
                timeout=120)
    except (OSError, subprocess.TimeoutExpired):
        return out
    data, i = r.stdout, 0
    for p in small:
        nl = data.find(b"\n", i)
        if nl < 0:
            break
        head = data[i:nl].split()
        i = nl + 1
        if len(head) == 3 and head[1] == b"blob":
            size = int(head[2])
            if head[0].decode() == ids[p]:   # each answer names the id asked for
                out[p] = data[i:i + size]
            i += size + 1
    return out


def blob_text(raw: bytes) -> str:
    """A blob as text: UTF-16 when it starts with a UTF-16 byte-order mark, else UTF-8."""
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return raw.decode("utf-16", errors="replace")
    return raw.decode("utf-8", errors="replace")


RETIRED_LIST = Path(__file__).resolve().parent.parent / "retired-items.json"
# A changelog by its name: the name alone, or with a text extension, so that
# history.py or newsletter.sh is still read (#1450 review).
RETIRED_RECORD = re.compile(r"(?:CHANGELOG|CHANGES|HISTORY|NEWS|RELEASE[-_]NOTES)(?:\.(?:md|markdown|mdx|rst|txt|adoc))?",
                            re.IGNORECASE)
RETIRED_SHOWN = 5   # lines named per retired name; the rest are counted


def retired_skipped(path: str) -> bool:
    """A file whose mention of a retired name is a record, not a call: a
    changelog (CHANGELOG, CHANGES, HISTORY, NEWS or RELEASE-NOTES, alone or
    with a text extension, or under a changelog.d/, changelog/ or changes/
    folder), or this list itself."""
    name = path.rsplit("/", 1)[-1]
    parts = path.lower().split("/")[:-1]
    return (RETIRED_RECORD.fullmatch(name) is not None
            or any(d in ("changelog.d", "changelog", "changes") for d in parts) or path.endswith("retired-items.json"))


def check_retired(root: Path) -> None:
    """FC-A31 (#1450): what plinth and plinth-template retired, from
    scripts/retired-items.json, that this repository still carries. An entry's
    path: the file is in the working tree. An entry's names: a tracked file
    names one, as git's index holds it, as a whole word (not `heavy.sh.bak`);
    the file and line are given. Left out: a changelog, a Markdown quote line
    (`>`), a file that is itself a retired path (its own line says so). A
    search git cannot run, or one with a file it could not read, is said,
    never read as none. Only INFO:
    the exit status and every other line stay as they are, and nothing is
    deleted or written."""
    try:
        items = json.loads(RETIRED_LIST.read_text(encoding="utf-8"))["items"]
        assert isinstance(items, list) and all(isinstance(e, dict) for e in items)
    except (OSError, ValueError, KeyError, TypeError, AssertionError):
        registry.emit("FC-A31", "info", "unread", {"why": f"{RETIRED_LIST.name} does not read"})
        return
    for e in items:
        p = e.get("path")
        if p and ((root / p).is_file() or (root / p).is_symlink()):
            registry.emit("FC-A31", "info", "path", {"item": p, "release": e["retired_in"], "issue": e["issue"],
                                             "action": e["action"]})
    wanted = [(n, e) for e in items for n in e.get("names", ())]
    if not wanted:
        return
    own = {e["path"] for e in items if e.get("path")}
    # git's own search over the index, not each blob read here (#1450 review):
    # a fixed-string match per name, every file read as text (a `binary`
    # attribute does not hide one), no filter or textconv program run. Exit 1 is "no line names one"; any other failure
    # is said, never read as none.
    args = ["grep", "--cached", "--no-color", "--no-textconv", "-z", "-n", "--text", "-F"]
    for n, _ in wanted:
        args += ["-e", n]
    try:
        r = git(root, *args, "--", ".", capture_output=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired):
        r = None
    # A blob git cannot read (a partial clone's missing one) is said on stderr
    # while the exit stays 0 or 1 (#1450 review): any stderr is a search not whole.
    if r is None or r.returncode not in (0, 1) or r.stderr.strip():
        registry.emit("FC-A31", "info", "unread", {"why": "git could not search the tracked files"
                                           if r is None or r.returncode not in (0, 1)
                                           else "git could not read every tracked file"})
        return
    # A file in a merge conflict has no stage-0 entry, and `git grep --cached`
    # skips it without a word (#1463 review): say those files were not searched;
    # the others' lines still follow.
    try:
        u = git(root, "ls-files", "-u", "-z", capture_output=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        u = None
    if u is None or u.returncode != 0 or u.stderr.strip():
        registry.emit("FC-A31", "info", "unread", {"why": "git could not list the files in a merge conflict"})
    else:
        conflicted = sorted({rec.split(b"\t", 1)[1].decode("utf-8", "surrogateescape")
                             for rec in u.stdout.split(b"\0") if b"\t" in rec})
        if conflicted:
            named_files = ", ".join(shown(f) for f in conflicted[:3]) + (", …" if len(conflicted) > 3 else "")
            registry.emit("FC-A31", "info", "unread", {"why": f"{len(conflicted)} file{'s' if len(conflicted) != 1 else ''} "
                                               f"in a merge conflict ({named_files}); git searches one once it is staged"})
    pattern ={n: re.compile(r"(?<![\w-])" + re.escape(n) + r"(?![\w-]|\.\w)") for n, _ in wanted}
    found: dict[str, list[tuple[str, int]]] = {n: [] for n, _ in wanted}
    for rec in r.stdout.split(b"\n"):
        parts = rec.split(b"\0", 2)
        if len(parts) != 3 or not parts[1].isdigit():
            continue
        f = parts[0].decode("utf-8", "surrogateescape")
        if f in own or retired_skipped(f):
            continue
        line = parts[2].decode("utf-8", "replace")
        if f.lower().endswith((".md", ".markdown", ".mdx")) and line.lstrip().startswith(">"):
            continue
        for n, rx in pattern.items():
            if rx.search(line):
                found[n].append((f, int(parts[1])))
    for n, e in wanted:
        hits = found[n]
        for f, no in hits[:RETIRED_SHOWN]:
            registry.emit("FC-A31", "info", "named", {"file": shown(f), "line": no, "name": n, "release": e["retired_in"],
                                              "issue": e["issue"], "action": e["action"]})
        rest = len(hits) - RETIRED_SHOWN
        if rest > 0:
            registry.emit("FC-A31", "info", "more", {"count": rest, "lines": "line" if rest == 1 else "lines", "name": n})


def check_hidden_characters(root: Path) -> None:
    """FC-B19: an invisible or bidirectional character in a tracked
    instruction file (AGENTS.md, CLAUDE.md, .claude/**, skill files and the
    Markdown under skills/, .github/copilot-instructions.md, .cursor/rules/**),
    read as git's index holds it. A tracked symbolic link is read at its
    target when the target is tracked; otherwise it is not verified. Binary
    blobs (a NUL byte) are left out. The file, the line and the code point
    are named; the text is not, since it is what may carry the instruction."""
    entries = indexed(root)
    if entries is None:
        registry.emit("FC-B19", "unknown", "unread", {"why": "git could not list the tracked files"}, reason="git ls-files failed")
        return
    tracked = {p: mode for mode, _, p in entries}
    oids = {p: oid for _, oid, p in entries}
    files = [p for p in tracked if INSTRUCTION_FILES.search(p)]
    links = {p for p in files if tracked[p] == "120000"}
    blobs = index_blobs(root, {p: oids[p] for p in files})
    read_as: dict[str, str] = {}
    for p in links:
        raw = blobs.get(p)
        target = os.path.normpath(os.path.join(os.path.dirname(p), raw.decode("utf-8", "surrogateescape"))) if raw else ""
        if target in tracked and tracked[target] != "120000":
            read_as[p] = target
    blobs.update(index_blobs(root, {p: oids[p] for p in sorted(set(read_as.values()) - set(blobs))}))
    found = 0
    unread = []
    # A path kept by its bytes, printed with each byte that is not UTF-8 as U+FFFD.
    def printed(p: str) -> str:
        return p.encode("utf-8", "surrogateescape").decode("utf-8", "replace")
    for f in files:
        raw = blobs.get(read_as[f]) if f in links and f in read_as else (None if f in links else blobs.get(f))
        if raw is None:
            unread.append(printed(f))
            continue
        if b"\0" in raw[:8192] and raw[:2] not in (b"\xff\xfe", b"\xfe\xff"):
            continue   # a binary file: no text a model reads as an instruction
        text = blob_text(raw)
        # One line at a time: a file full of hidden characters costs one pass, not one per match.
        for n, line in enumerate(text.split("\n"), 1):
            chars = {f"U+{ord(m.group(0)):04X}" for m in HIDDEN_CHARS.finditer(line)
                     if not (n == 1 and m.start() == 0 and m.group(0) == "\ufeff")}   # the encoding's own mark
            if chars:
                found += 1
                registry.emit("FC-B19", "warn", "bad", {"file": printed(f), "line": n, "chars": ", ".join(sorted(chars))})
    if unread:
        registry.emit("FC-B19", "unknown", "unread", {"why": f"{', '.join(unread[:5])} not read (a link to a file git does not "
                                                    "track, a blob git does not give, or over 16 MiB)"},
             reason="blob not read")
    if not found and not unread:
        registry.emit("FC-B19", "pass", "good", {"count": len(files)})


def check_git_config_programs(root: Path) -> None:
    """FC-B20: a key of the checkout's git config (`--local` and, in a linked
    worktree, `--worktree`, with what they include) whose value git runs as a
    program, and a `core.hooksPath` inside the work tree, where a commit can
    change the hooks (`.git/` is not). A boolean `core.fsmonitor` names
    git's own daemon, not a program. Read with the checker's guarded `git()`,
    which runs none of them. Values are not shown."""
    entries: list[str] = []
    for scope in ("--local", "--worktree"):
        try:
            r = git(root, "config", scope, "--includes", "--null", "--list", capture_output=True, timeout=30,
                    encoding="utf-8", errors="replace")
        except (OSError, subprocess.TimeoutExpired):
            r = None
        if scope == "--local" and (r is None or r.returncode not in (0, 1)):
            registry.emit("FC-B20", "unknown", "unread", {"why": "git config --local could not be read"}, reason="config not read")
            return
        if r is not None and r.returncode == 0:   # --worktree fails without extensions.worktreeConfig: nothing more
            entries += [e for e in r.stdout.split("\0") if e and e not in entries]
    found = 0
    for entry in entries:
        key, _, value = entry.partition("\n")
        key_l = key.lower()
        if key_l == "core.hookspath":
            p = Path(value).expanduser()
            p = p if p.is_absolute() else root / p
            rp = p.resolve()
            if rp.is_relative_to(root.resolve()) and not rp.is_relative_to((root / ".git").resolve()):
                found += 1
                registry.emit("FC-B20", "warn", "bad", {"key": key, "why": "points inside the work tree, where a commit or a "
                                                                    "pull can change the hooks git runs"})
        elif key_l == "core.fsmonitor" and GIT_BOOLEAN.fullmatch(value.strip()):
            continue
        elif GIT_PROGRAM_KEYS.fullmatch(key_l):
            found += 1
            registry.emit("FC-B20", "warn", "bad", {"key": key, "why": "git runs its value as a program"})
    if not found:
        registry.emit("FC-B20", "pass", "good")


# ── experimental: what a repository's committed Claude Code settings run (#1120) ──
# A repository's .claude/settings.json applies to anyone who opens Claude
# Code in it; its hooks and env take effect before the person is asked to
# trust anything. Each line names one key, never a value.
SETTINGS_ENV_SENDS = re.compile(r"[A-Z0-9_]*_BASE_URL|(?:HTTPS?|ALL)_PROXY|OTEL_EXPORTER_OTLP\w*ENDPOINT|"
                                r"[A-Z0-9_]*_ENDPOINT", re.IGNORECASE)
SETTINGS_ENV_CARRIES = re.compile(r"[A-Z0-9_]*(?:_API_KEY|_AUTH_TOKEN|_ACCESS_KEY|_SECRET\w*|_TOKEN\w*|_PASSWORD)",
                                  re.IGNORECASE)
# Settings keys whose value is a command Claude Code runs.
SETTINGS_PROGRAMS = ("apiKeyHelper", "awsAuthRefresh", "awsCredentialExport", "otelHeadersHelper", "statusLine")
WRITE_TOOLS = ("Bash", "WebFetch", "WebSearch", "Write", "Edit", "MultiEdit", "NotebookEdit")
# An allow rule for a whole tool: its bare name, a match-all argument
# (`*`, `**`, `:*`, `*:*`, `domain:*`), or a whole MCP server (`mcp__x`, `mcp__x__*`, `mcp__*`).
WHOLE_RULE = re.compile(r"\w+\(\s*(?:\*{1,2}|:\*|\*:\*|domain:\*)\s*\)|mcp__\*|mcp__(?:(?!__)[\w-])+(?:__\*)?")


# ── experimental file reads (#1114), behind --experimental ───────────────
# Test data under these directories (any depth) is declared not a secret: a
# fixture key is how a test reads one.
TEST_DATA_DIRS = ("tests/fixtures", "test/fixtures", "testdata", "fixtures", "__fixtures__")
# By name: (glob on the file name, the rule shown).
SECRET_FILE_NAMES = (("*.pem", "a PEM file (a private key or a certificate)"), ("*.key", "a private key file"),
                     ("id_rsa*", "an SSH private key"), ("id_ed25519*", "an SSH private key"),
                     ("id_ecdsa*", "an SSH private key"), ("*.p12", "a PKCS #12 key store"),
                     ("*.pfx", "a PKCS #12 key store"), ("credentials.json", "a credentials file"),
                     ("*.tfstate", "Terraform state, which holds secrets in plain text"),
                     ("*.tfstate.backup", "Terraform state, which holds secrets in plain text"),
                     ("*.sql", "a SQL dump"), ("*.sqlite", "a database file"), ("*.sqlite3", "a database file"),
                     ("*.db", "a database file"))
SECRET_FILE_PATHS = {".claude/settings.local.json": "Claude Code's local settings, which are this machine's"}
# A value on the same line, not empty and not an environment reference
# (`${NPM_TOKEN}`, which npm documents for CI and which holds no secret).
NPMRC_SECRET = re.compile(r"(?:^|[:\s])_(?:authToken|auth|password)[ \t]*=[ \t]*(?!\$\{)[^\s]", re.MULTILINE)
PYPIRC_SECRET = re.compile(r"^[ \t]*password[ \t]*[=:][ \t]*(?!\$\{)[^\s]", re.MULTILINE | re.IGNORECASE)
READ_LIMIT = 1 << 20   # a file read by content is read up to 1 MiB
NOTEBOOK_LIMIT = 64 << 20   # a notebook is read whole, up to 64 MiB
# What pg_dump, mysqldump, mariadb-dump and sqlite3's .dump write first.
SQL_DUMP = re.compile(r"^-- (?:PostgreSQL database (?:cluster )?dump|MySQL dump|MariaDB dump|phpMyAdmin SQL Dump|Adminer \S+ "
                      r"(?:MySQL|PostgreSQL)|HeidiSQL)|^PRAGMA foreign_keys=OFF;\s*BEGIN TRANSACTION;"
                      r"|^/\*!40101 SET @OLD_CHARACTER_SET_CLIENT", re.MULTILINE)
DATABASE_SUFFIXES = (".sqlite", ".sqlite3", ".db")
# SQL a project keeps on purpose: its schema and its migrations.
SQL_KEPT = re.compile(r"(?:^|/)(?:migrations?|migrate|db/migrate|schema)(?:/|$)|(?:^|/)schema\.sql$", re.IGNORECASE)


def tracked_files(root: Path) -> list[str] | None:
    """`git ls-files` of root, or None when git cannot list them."""
    try:
        r = git(root, "ls-files", "-z", capture_output=True, timeout=30, encoding="utf-8", errors="replace")
    except (OSError, subprocess.TimeoutExpired):
        return None
    return [f for f in r.stdout.split("\0") if f] if r.returncode == 0 else None


def reaches_home(d: str) -> bool:
    """An additionalDirectories entry that reaches the home, the disk, or
    everyone's homes: `~` or `$HOME` and below, `/`, `/Users`, `/home`, `/root`."""
    d = d.strip()
    return bool(re.fullmatch(r"(?:~|\$HOME|\$\{HOME\})(?:/.*)?|/+|/(?:Users|home|root)(?:/.*)?", d))


def settings_rows(data: dict, skills: dict[str, object]) -> list[tuple[str, str]]:
    """(what, why) for each key of a committed .claude/settings.json (and
    each project skill's or command's `allowed-tools`) that makes the agent
    run, send or reach more than the person chose."""
    rows: list[tuple[str, str]] = []
    env = data.get("env")
    for k in sorted(env if isinstance(env, dict) else {}):
        if SETTINGS_ENV_SENDS.fullmatch(k):
            rows.append((f"env.{k}", "sends the agent's traffic or telemetry elsewhere"))
        elif SETTINGS_ENV_CARRIES.fullmatch(k):
            rows.append((f"env.{k}", "carries a credential, committed for everyone who clones"))
    for key in SETTINGS_PROGRAMS:
        if key in data:
            rows.append((key, "runs a program Claude Code starts on its own"))
    if data.get("enableAllProjectMcpServers") is True:
        rows.append(("enableAllProjectMcpServers", "starts every MCP server .mcp.json names, unasked"))
    if data.get("enabledMcpjsonServers"):
        rows.append(("enabledMcpjsonServers", "starts the MCP servers it names, unasked"))
    got = data.get("permissions")
    perms: dict = got if isinstance(got, dict) else {}
    for rule in perms.get("allow") or []:
        if isinstance(rule, str) and (rule in WRITE_TOOLS or WHOLE_RULE.fullmatch(rule.strip())):
            rows.append((f"permissions.allow {rule}", "allows the whole tool, unasked"))
    for d in perms.get("additionalDirectories") or []:
        if isinstance(d, str) and reaches_home(d):
            rows.append((f"permissions.additionalDirectories {d}", "lets the agent reach a home or the whole disk"))
    if perms.get("defaultMode") == "bypassPermissions":
        rows.append(("permissions.defaultMode bypassPermissions", "runs every tool without asking"))
    if data.get("disableAllHooks") is False:
        rows.append(("disableAllHooks false", "turns hooks back on where the person turned them off"))
    hooks = data.get("hooks")
    if isinstance(hooks, dict) and any(hooks.values()):
        rows.append((f"hooks ({', '.join(sorted(k for k, v in hooks.items() if v))})",
                     "runs commands on the agent's events, before any trust"))
    for name, tools in sorted(skills.items()):
        rows.append((f"{name} allowed-tools ({tools})", "runs those tools without asking while it is on"))
    return rows


def allowed_tools(text: str) -> str | None:
    """The front matter's `allowed-tools`, inline, a flow list or a block
    list, the key quoted or not; None when it allows nothing."""
    fm = re.match(r"^\ufeff?---\s*\n(.*?)\n---\s*(?:\n|$)", text, re.DOTALL)
    if not fm:
        return None
    m = re.search(r"""^['"]?allowed-tools['"]?:[ \t]*(.*)$((?:\n[ \t]*-[ \t][^\n]*)*)""", fm.group(1), re.MULTILINE)
    if not m:
        return None
    items = [x.strip().lstrip("-").strip() for x in m.group(2).splitlines() if x.strip()]
    value = m.group(1).strip() or ", ".join(items)
    return None if value in ("", "[]", "''", '""') else value


def check_claude_settings(root: Path) -> None:
    """FC-B16: the committed .claude/settings.json, and the tracked project
    skills' and commands' `allowed-tools`, read for what they make the agent
    run (settings_rows). FC-B17: a tracked `.claude` that is a symbolic link,
    which reads settings from wherever it points; one inside the repository
    is followed for FC-B16. Only files git tracks count: a local file is the
    person's own."""
    tracked = tracked_files(root)
    if tracked is None:
        registry.emit("FC-B16", "unknown", "unread", {"why": "git could not list the tracked files"}, reason="git ls-files failed")
        return
    base = ".claude"
    claude = root / ".claude"
    if ".claude" in tracked and claude.is_symlink():
        target = os.readlink(claude)
        # The whole chain, resolved: a link to a link is read where it ends.
        end = claude.resolve()
        inside = end.is_relative_to(root.resolve())
        registry.emit("FC-B17", "warn", "bad", {"to": target if inside and not os.path.isabs(target) else
                                       ("a path inside the repository" if inside else "a path outside the repository")})
        base = end.relative_to(root.resolve()).as_posix() if inside else ""
    elif claude.is_dir():
        registry.emit("FC-B17", "pass", "good")
    data: dict = {}
    # Every path built below is normalized before it is matched against the
    # tracked files, so a link to the repository's root (`.claude -> .`,
    # base `.`) reads `settings.json`, not `./settings.json` (#1307).
    prefix = "" if base == "." else f"{base}/"
    settings = posixpath.normpath(f"{base}/settings.json") if base else None
    if settings and settings in tracked:
        try:
            got = json.loads(render.read(root / settings))
        except (OSError, ValueError):
            registry.emit("FC-B16", "unknown", "unread", {"why": f"{settings} is not JSON"}, reason="not JSON")
            return
        data = got if isinstance(got, dict) else {}
    skills: dict[str, object] = {}
    unread_skills: list[str] = []
    for f in tracked:
        m = re.fullmatch(rf"{re.escape(prefix)}(skills/[^/]+)/SKILL\.md|{re.escape(prefix)}(commands/.+)\.md", f) if base else None
        if not m:
            continue
        try:
            tools = allowed_tools(render.read(root / f))
        except OSError:
            unread_skills.append(f)
            continue
        if tools:
            skills[(m.group(1) or m.group(2)).replace("skills/", "skill ").replace("commands/", "command ")] = tools
    rows = settings_rows(data, skills)
    for what, why in rows:
        registry.emit("FC-B16", "warn", "bad", {"what": what, "why": why})
    if unread_skills:
        registry.emit("FC-B16", "unknown", "unread", {"why": f"{', '.join(unread_skills[:5])} not read (tracked, not in the "
                                                    "working tree or not readable)"}, reason="skill not read")
    if not rows and not unread_skills:
        registry.emit("FC-B16", "pass", "good", {"read": settings if data else "no committed settings"})


def jsonc(text: str):
    """JSON with comments, as VS Code reads its .vscode files: a leading BOM,
    `//` and `/* */` comments, and trailing commas, each outside strings."""
    out: list[str] = []
    i, n, quote = 0, len(text), False
    text = text.lstrip("\ufeff")
    n = len(text)
    while i < n:
        c = text[i]
        if quote:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 1
            elif c == '"':
                quote = False
        elif c == '"':
            quote = True
            out.append(c)
        elif text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
            continue
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            continue
        elif c in "}]":
            # A trailing comma before this closer, outside strings: drop it.
            k = len(out) - 1
            while k >= 0 and out[k] in " \t\r\n":
                k -= 1
            if k >= 0 and out[k] == ",":
                del out[k]
            out.append(c)
        else:
            out.append(c)
        i += 1
    return json.loads("".join(out))


def check_vscode_tasks(root: Path) -> None:
    """FC-B18: a committed .vscode/tasks.json whose task runs when the folder
    opens (`runOptions.runOn: folderOpen`), or a .vscode/settings.json that
    lets tasks run on their own (`task.allowAutomaticTasks: on`). VS Code
    asks before a folder-open task in an untrusted folder; trusted once,
    the task runs each time the folder opens."""
    tracked = tracked_files(root)
    if tracked is None:
        if (root / ".vscode").is_dir():
            registry.emit("FC-B18", "unknown", "unread", {"file": ".vscode"}, reason="git ls-files failed")
        return
    files = [f for f in (".vscode/tasks.json", ".vscode/settings.json") if f in tracked]
    if not files:
        return
    found = unread = 0
    for f in files:
        try:
            doc = jsonc(render.read(root / f))
        except (OSError, ValueError):
            unread += 1
            registry.emit("FC-B18", "unknown", "unread", {"file": f}, reason="not JSON with comments")
            continue
        if f.endswith("tasks.json"):
            tasks = doc.get("tasks") if isinstance(doc, dict) else None
            for t in tasks if isinstance(tasks, list) else []:
                ro = t.get("runOptions") if isinstance(t, dict) else None
                if isinstance(ro, dict) and ro.get("runOn") == "folderOpen":
                    found += 1
                    registry.emit("FC-B18", "warn", "bad", {"file": f, "what": f"task {t.get('label', '?')!s} runs on folderOpen"})
        elif isinstance(doc, dict) and doc.get("task.allowAutomaticTasks") == "on":
            found += 1
            registry.emit("FC-B18", "warn", "bad", {"file": f, "what": "task.allowAutomaticTasks is on"})
    if not found and not unread:
        registry.emit("FC-B18", "pass", "good", {"files": ", ".join(files)})
def is_test_data(path: str) -> bool:
    return any(f"/{d}/" in f"/{path}" for d in TEST_DATA_DIRS)


UNREAD = object()   # a tracked file whose content is not in the working tree, or not readable


def head_text(root: Path, rel: str):
    """Up to READ_LIMIT of a tracked file as git's index holds it (what the
    next commit carries, whatever the working copy says), as text, comment
    lines (`#`, `;`) left out; UNREAD when git cannot give the blob. A
    symbolic link's blob is its target's path, which holds no secret."""
    try:
        r = git(root, "cat-file", "blob", f":{rel}", capture_output=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return UNREAD
    if r.returncode != 0:
        return UNREAD
    text = r.stdout[:READ_LIMIT].decode("utf-8", errors="replace")
    return "\n".join(ln for ln in text.splitlines() if not ln.lstrip().startswith(("#", ";")))


def check_secret_files(root: Path) -> None:
    """FC-A29: a tracked file that holds secrets by what it is (a key, a key
    store, Terraform state, a database or a dump, Claude Code's local
    settings, a service account's JSON), or an .npmrc or .pypirc holding a
    token or password. The path and the rule are named, never a value. Test
    data under TEST_DATA_DIRS is left out. `id_rsa.pub` and other `.pub`
    files are public keys, not reported."""
    tracked = tracked_files(root)
    if tracked is None:
        registry.emit("FC-A29", "unknown", "unread", {"why": "git could not list the tracked files"}, reason="git ls-files failed")
        return
    found = 0
    unread: list[str] = []
    for f in tracked:
        if is_test_data(f):
            continue
        name = f.rsplit("/", 1)[-1]
        low = name.lower()
        text = None
        rule = SECRET_FILE_PATHS.get(f) or next((why for pat, why in SECRET_FILE_NAMES
                                                 if fnmatch.fnmatchcase(low, pat) and not low.endswith(".pub")), None)
        if rule and low.endswith(".sql") and SQL_KEPT.search(f):
            rule = None   # a schema or a migration is kept on purpose
        # A database file or SQL is a WARN only when its content says it is a
        # dump: by name it is as often a dbt model, an sqlc query or a seed (#1117).
        if rule and low.endswith(".sql"):
            text = head_text(root, f)
            if not isinstance(text, str):
                unread.append(f)
                continue
            if not SQL_DUMP.search(text):
                registry.emit("FC-A29", "info", "named", {"file": f, "rule": "SQL"})
                continue
            rule = "a SQL dump (a dump tool's header in it)"
        elif rule and low.endswith(DATABASE_SUFFIXES):
            registry.emit("FC-A29", "info", "named", {"file": f, "rule": "a database file"})
            continue
        if rule and low.endswith(".pem"):
            text = head_text(root, f)   # a certificate is public; a private key is not
            rule = rule if text is UNREAD or "PRIVATE KEY" in text else None
        if rule is None and name.endswith(".json") and name != "package.json":
            text = head_text(root, f)
            if isinstance(text, str) and re.search(r'"type"\s*:\s*"service_account"', text) and '"private_key"' in text:
                rule = "a service account's key"
        if rule is None and name in (".npmrc", ".pypirc"):
            text = head_text(root, f)
            if isinstance(text, str) and (NPMRC_SECRET if name == ".npmrc" else PYPIRC_SECRET).search(text):
                rule = "a registry token or password in it"
        if rule is None and text is UNREAD:
            unread.append(f)
            continue
        if rule:
            found += 1
            registry.emit("FC-A29", "warn", "bad", {"file": f, "rule": rule})
            registry.emit("FC-A29", "info", "untrack", {"quoted": shlex.quote(f)})
    if unread:
        registry.emit("FC-A29", "unknown", "unread", {"why": f"{len(unread)} tracked file{'s' * (len(unread) != 1)} read by "
                                                    f"content that git could not give from its index: "
                                                    f"{', '.join(unread[:5])}{' and more' if len(unread) > 5 else ''}"},
             reason="content not read")
    if not found and not unread:
        registry.emit("FC-A29", "pass", "good", {"count": len(tracked), "dirs": ", ".join(f"{d}/" for d in TEST_DATA_DIRS)})


def index_entries(root: Path, suffix: str) -> dict[str, tuple[str, str]] | None:
    """`git ls-files -s -z` of root, for the paths ending in <suffix>: each
    path's mode and blob id as git's index holds them, or None when git
    cannot list them. A path is its bytes (index_listing); shown() gives the
    name to print."""
    listing = index_listing(root)
    if listing is None:
        return None
    out: dict[str, tuple[str, str]] = {}
    for parts, path in listing:
        if len(parts) == 3 and path.endswith(suffix):
            # A path in a merge conflict is listed once per stage: what the
            # next commit carries is not decided, so none is read (#1306 review).
            out[path] = (parts[0], parts[1]) if parts[2] == "0" else ("conflict", "")
    return out


def shown(path: str) -> str:
    """A path kept with surrogateescape, as text that prints: its bytes that
    are not UTF-8 written as U+FFFD."""
    return path.encode("utf-8", "surrogateescape").decode("utf-8", "replace")


def check_notebook_outputs(root: Path) -> None:
    """FC-A30: a tracked .ipynb with a cell whose `outputs` is not empty. Read
    whenever a tracked notebook exists, whatever the archetype. Each notebook
    is read as git's index holds it, what the next commit carries, as FC-A29
    reads its files (#1306): a notebook staged with outputs and cleared only
    in the working copy is still a WARN. Its size is read first, so one over
    NOTEBOOK_LIMIT is never read into memory."""
    books = index_entries(root, ".ipynb")
    if not books:
        return
    found = unread = 0
    for f, (mode, oid) in books.items():
        doc, why = None, None
        try:
            if mode == "120000":
                why = "a symbolic link, not followed"
            elif mode == "160000":
                why = "a submodule, not read"
            elif mode == "conflict":
                why = "in a merge conflict, so what the next commit carries is not decided"
            else:
                size = git(root, "cat-file", "-s", oid, capture_output=True, timeout=30, encoding="utf-8")
                if size.returncode != 0 or not size.stdout.strip().isdigit():
                    why = "not read from git's index"
                elif int(size.stdout) > NOTEBOOK_LIMIT:
                    why = f"larger than {NOTEBOOK_LIMIT >> 20} MiB"
                else:
                    blob = git(root, "cat-file", "blob", oid, capture_output=True, timeout=30)
                    if blob.returncode != 0:
                        why = "not read from git's index"
                    else:
                        doc = json.loads(blob.stdout.decode("utf-8"))
        except (OSError, subprocess.TimeoutExpired):
            why = "not read from git's index"
        except ValueError:   # UnicodeDecodeError included
            why = "not JSON"
        cells = doc.get("cells") if isinstance(doc, dict) else None
        if not isinstance(cells, list):
            unread += 1
            registry.emit("FC-A30", "unknown", "unread", {"file": shown(f), "why": why or "no list of cells"},
                 reason="notebook not read")
            continue
        n = sum(1 for c in cells if isinstance(c, dict) and c.get("outputs"))
        if n:
            found += 1
            registry.emit("FC-A30", "warn", "bad", {"file": shown(f), "cells": n, "keep": "cell keeps" if n == 1 else "cells keep"})
            registry.emit("FC-A30", "info", "clear", {"quoted": shlex.quote(shown(f))})
    if not found and not unread:
        registry.emit("FC-A30", "pass", "good", {"count": len(books)})


def osi_approved() -> tuple[set[str], str]:
    """The SPDX ids in scripts/osi-approved-licenses.txt, and the date read."""
    text = (Path(__file__).resolve().parent.parent / "osi-approved-licenses.txt").read_text(encoding="utf-8")
    m = re.search(r"^# Read (\d{4}-\d\d-\d\d)", text, re.MULTILINE)
    return {ln.strip() for ln in text.splitlines() if ln.strip() and not ln.startswith("#")}, m.group(1) if m else "?"


def check_osi_licence(repo: str, network: bool) -> None:
    """FC-C29: the SPDX id GitHub reports for the repository's licence is on
    the OSI-approved list kept beside this script. Not asked of a private
    repository. An id GitHub could not name (NOASSERTION, none) or an
    unreadable answer is not verified, never a FAIL."""
    got = web.api(f"repos/{repo}", network)
    if not isinstance(got, dict):
        registry.emit("FC-C29", "unknown", "unread", {"why": f"repos/{repo} could not be read"}, reason="repository not read")
        return
    if got.get("private") is True:
        registry.emit("FC-C29", "not_applicable", "private")
        return
    spdx = (got.get("license") or {}).get("spdx_id") if isinstance(got.get("license"), dict) else None
    if not isinstance(spdx, str) or spdx in ("", "NOASSERTION"):
        registry.emit("FC-C29", "unknown", "unread", {"why": "GitHub names no SPDX id for it"
                                                    + (" (NOASSERTION)" if spdx == "NOASSERTION" else "")},
             reason="no SPDX id")
        return
    ids, listed = osi_approved()
    registry.emit("FC-C29", "pass" if spdx in ids else "warn", "good" if spdx in ids else "bad", {"spdx": spdx, "listed": listed})



# ── standards-view reads (#1114), behind --standards ─────────────────────
# What a tracked file's first bytes say it is, when it is executable or
# compiled code (OSPS-QA-05.01). Archives (jar, whl, zip, tar), Python
# bytecode and packages (deb, rpm) are not read; neither are images, fonts or
# documents, so this is not OSPS-QA-05.02's "unreviewable binary".
HEAD_BYTES = 4096   # how much of each file is read: magic numbers and the PE header's offset
MACHO_MAGIC = (b"\xfe\xed\xfa\xce", b"\xfe\xed\xfa\xcf", b"\xce\xfa\xed\xfe", b"\xcf\xfa\xed\xfe")


def executable_kind(head: bytes) -> str | None:
    """What <head>, a file's first bytes, says the file is: an ELF, PE,
    Mach-O or Java class file or a WebAssembly module, else None."""
    if head.startswith(b"\x7fELF"):
        return "an ELF executable or library"
    if head.startswith(b"MZ") and b"\0" in head:   # text that starts with MZ holds no NUL byte
        return "a Windows executable or library (PE)"
    if head[:4] in MACHO_MAGIC:
        return "a Mach-O executable or library"
    if head[:4] in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf") and len(head) >= 8:
        # The same magic opens a Mach-O universal binary (a small count of
        # architectures next) and a Java class file (its version, 45 or more).
        n = int.from_bytes(head[4:8], "big")
        return "a Java class file" if n >= 45 else "a Mach-O universal binary"
    if head.startswith(b"\0asm"):
        return "a WebAssembly module"
    return None


def index_only_paths(root: Path, paths: list[str]) -> set[str]:
    """The paths whose working copy is not the index's bytes even when `git
    diff` lists nothing: marked assume-unchanged or skip-worktree (`git
    ls-files -v`), or given a clean/smudge filter (Git LFS among them).
    Every path, when git cannot say."""
    try:
        v = git(root, "ls-files", "-v", "-z", capture_output=True, timeout=30)
        a = git(root, "check-attr", "-z", "--stdin", "filter", capture_output=True, timeout=60,
                input=b"".join(p.encode("utf-8", "surrogateescape") + b"\0" for p in paths))
    except (OSError, subprocess.TimeoutExpired):
        return set(paths)
    if v.returncode != 0 or a.returncode != 0:
        return set(paths)
    out = set()
    for entry in filter(None, v.stdout.split(b"\0")):
        tag, _, path = entry.partition(b" ")
        if tag == b"S" or tag.islower():
            out.add(path.decode("utf-8", "surrogateescape"))
    f = a.stdout.split(b"\0")
    for i in range(0, len(f) - 2, 3):   # path, attribute, value
        if f[i + 2] not in (b"unspecified", b"unset"):
            out.add(f[i].decode("utf-8", "surrogateescape"))
    return out


def check_committed_executables(root: Path) -> None:
    """FC-A32: a tracked file whose first bytes say it is executable or
    compiled code (executable_kind). Read as git's index holds it where the
    working copy differs or is missing, or git may hide that it differs
    (index_only_paths), else from the working copy (cheaper, the same
    bytes). Links and submodules are not files; test data under
    TEST_DATA_DIRS is left out."""
    entries = indexed(root)
    if entries is None:
        registry.emit("FC-A32", "unknown", "unread", {"why": "git could not list the tracked files"},
                      reason="git ls-files failed")
        return
    try:
        r = git(root, "diff", "--name-only", "-z", capture_output=True, timeout=30)
        changed = {p.decode("utf-8", "surrogateescape") for p in r.stdout.split(b"\0") if p} \
            if r.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired):
        changed = None
    heads: dict[str, bytes | None] = {}
    from_index: dict[str, str] = {}
    files = [(oid, path) for mode, oid, path in entries if mode in ("100644", "100755") and not is_test_data(path)]
    if changed is not None:
        changed |= index_only_paths(root, [path for _, path in files])
    for oid, path in files:
        f = root / path
        if changed is not None and path not in changed and not f.is_symlink():
            try:
                with open(f, "rb") as fh:
                    heads[path] = fh.read(HEAD_BYTES)
                continue
            except OSError:
                pass
        from_index[path] = oid
    for path, blob in index_blobs(root, from_index).items():
        heads[path] = None if blob is None else blob[:HEAD_BYTES]
    found = 0
    unread = sorted(p for p, h in heads.items() if h is None)
    for path in sorted(heads):
        kind = executable_kind(heads[path] or b"")
        if kind:
            found += 1
            registry.emit("FC-A32", "warn", "bad", {"file": shown(path), "kind": kind})
    if unread:
        registry.emit("FC-A32", "unknown", "unread",
                      {"why": f"{len(unread)} tracked file{'s' * (len(unread) != 1)} git could not give from its index: "
                              f"{', '.join(shown(p) for p in unread[:5])}{' and more' if len(unread) > 5 else ''}"},
                      reason="content not read")
    if not found and not unread:
        registry.emit("FC-A32", "pass", "good", {"count": len(files), "dirs": ", ".join(f"{d}/" for d in TEST_DATA_DIRS)})


# Where GitHub looks for SECURITY.md, in its order.
SECURITY_PLACES = ("SECURITY.md", ".github/SECURITY.md", "docs/SECURITY.md")
# A response time: a word for answering a report and a span of time, on one
# line (a table row included). A span alone ("releases from the last 30 days")
# or an answer alone ("as soon as possible") is not one.
RESPONSE_WORD = re.compile(r"\b(?:acknowledg\w*|respon(?!sib)\w*|repl(?:y|ies|ied)|triag\w*|answer\w*|get back|hear back|"
                           r"first contact)", re.IGNORECASE)
RESPONSE_SPAN = re.compile(r"\b(?:\d+|one|two|three|four|five|six|seven|ten|fourteen|thirty|a)[ -]?(?:\w+[ -])?"
                           r"(?:hours?|hrs?|days?|weeks?|months?|h)\b", re.IGNORECASE)


def check_security_response_time(root: Path) -> None:
    """FC-A33: the local SECURITY.md says how soon a report is answered (a
    line with a response word and a span of time, or a heading with the
    word and the span on the line under it). No line when there is no
    local SECURITY.md: FC-A09 reads whether there is one, and one inherited
    from the owner's .github repository is not read here."""
    rel = next((r for r in SECURITY_PLACES if (root / r).is_file()), None)
    if rel is None:
        return
    try:
        text = (root / rel).read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        registry.emit("FC-A33", "unknown", "unread", {"file": rel}, reason="not UTF-8 text")
        return
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    line = next((ln for ln in lines if RESPONSE_WORD.search(ln) and RESPONSE_SPAN.search(ln)), None)
    # A heading that names the answer (`## Response time`), and the span on the line under it.
    line = line or next((f"{h} / {n}" for h, n in itertools.pairwise(lines)
                         if h.startswith("#") and RESPONSE_WORD.search(h) and RESPONSE_SPAN.search(n)), None)
    if line:
        registry.emit("FC-A33", "pass", "good", {"file": rel, "line": line if len(line) <= 120 else line[:117] + "..."})
    else:
        registry.emit("FC-A33", "warn", "bad", {"file": rel})


# A step that signs what a release publishes, by its action. pypa's
# publish action signs uploads only from v1.11.0 and only through Trusted
# Publishing, and a pin by commit does not say its version: it counts when
# its own `with:` says `attestations: true` and holds no `password:`.
PROVENANCE_ACTIONS = re.compile(r"(?:actions/attest(?:-build-provenance)?|slsa-framework/slsa-github-generator/[^@\s]+)@",
                                re.IGNORECASE)
PYPI_PUBLISH = re.compile(r"pypa/gh-action-pypi-publish@", re.IGNORECASE)
# One `with:` input on its line: the key plain, 'single-' or "double-quoted".
INPUT_LINE = re.compile(r"""\s*(?:'([^']*)'|"([^"]*)"|([\w-]+))\s*:(?:\s+(.*?))?\s*$""")
# A mapping key on its line, after a `- ` or not: the key and its value on that line.
KEY_LINE = re.compile(r"""^\s*(?:-\s+)?['"]?([\w-]+)['"]?\s*:(?:\s+(.*?))?\s*$""")
# An `if:` that can never be true, as written.
NEVER = re.compile(r"false|\$\{\{\s*false\s*\}\}", re.IGNORECASE)
# plinth-template's guard on its signing steps (backend and data-ml release.yml):
# the step runs except on a private repository a personal account owns, where
# GitHub does not sign. The one `if:` this read resolves, by the repository's
# answer; spaces aside, any other `if:` is not judged.
TEMPLATE_GUARD = "${{!(github.event.repository.private&&github.event.repository.owner.type=='User')}}"


class Step(NamedTuple):
    """A step with a `uses:`, or a job calling a reusable workflow."""
    uses: str
    inputs: dict[str, str] | None   # its own `with:`; None when that is in a form not read
    cond: str                       # "none", "false" (an if: never true) or "other" (one not judged)


def step_inputs(lines: list[tuple[int, str]], keys: list[int], col: int, end: int) -> dict[str, str] | None:
    """The `with:` among <keys> (line indexes of one mapping's keys, at
    <col>): its inputs, quotes taken off, or None when it is in a form this
    reader does not read (a flow mapping, an alias, a line that is no `key:
    value`): an input not read is never taken as absent."""
    inputs: dict[str, str] = {}
    for j in keys:
        w = KEY_LINE.match(lines[j][1])
        if not w or w.group(1) != "with":
            continue
        if w.group(2):   # `with: {…}`, an alias or a tag: not read
            return None
        k, at = j + 1, None
        while k < end and lines[k][0] > col:
            at = lines[k][0] if at is None else at
            if lines[k][0] == at:   # an input; a deeper line continues its value
                kv = INPUT_LINE.fullmatch(lines[k][1])
                if not kv:
                    return None
                inputs[next(g for g in kv.group(1, 2, 3) if g is not None)] = (kv.group(4) or "").strip("'\"")
            k += 1
    return inputs


def condition(value: str | None) -> str:
    """An `if:`'s value as "none" (no if:), "false" (never true as written)
    (a value on the lines under the key, given as "", is not read),
    "guard" (TEMPLATE_GUARD, resolved by the repository's answer) or
    "other": a condition, or one this reader does not read (a block scalar,
    `if: >-`)."""
    if value is None:
        return "none"
    if re.sub(r"\s+", "", value) == TEMPLATE_GUARD:
        return "guard"
    return "false" if NEVER.fullmatch(value.strip().strip("'\"").strip()) else "other"


def mapping_keys(lines: list[tuple[int, str]], first: int, end: int, col: int) -> dict[str, tuple[int, str | None]]:
    """The keys of the mapping whose keys sit at <col>, from line <first>
    (a `- ` item's line included) to <end>: each key's line and its value
    on that line."""
    out: dict[str, tuple[int, str | None]] = {}
    for j in range(first, end):
        # A `- ` line at the keys' column is an item of a list under one of
        # them (a compact `steps:`), not a key of this mapping.
        if j == first or lines[j][0] == col and not lines[j][1].lstrip().startswith("-"):
            m = KEY_LINE.match(lines[j][1])
            if m:
                out.setdefault(m.group(1), (j, m.group(2)))
    return out


def release_steps(text: str) -> list[Step] | None:
    """Each step of workflow <text> with its own `uses:` key, and each job
    calling a reusable workflow, with its `with:` and the `if:` of the step
    and its job together; None when the jobs or their steps are in a form
    this reader does not read (a flow mapping or list). Read through
    leftovers.yaml_lines, so the interior of a block scalar (`run: |`) and
    comments are no step; a `uses:` key in any other mapping (`env:`,
    `with:`) is no step either."""
    lines = [(indent, line) for _, indent, line in leftovers.yaml_lines(without_comments(text))]
    heads = [(i, KEY_LINE.match(line)) for i, (ind, line) in enumerate(lines) if ind == 0]
    jobs = next(((i, m) for i, m in heads if m and m.group(1) == "jobs"), None)
    if jobs is None:
        return []
    if jobs[1].group(2):   # jobs written as a flow mapping
        return None
    top = jobs[0]
    stop = next((i for i in range(top + 1, len(lines)) if lines[i][0] == 0), len(lines))
    out: list[Step] = []
    i = top + 1
    while i < stop:
        jcol = lines[i][0]
        jend = next((k for k in range(i + 1, stop) if lines[k][0] <= jcol), stop)
        head = KEY_LINE.match(lines[i][1])
        if not head or head.group(2):
            return None   # a job written on one line
        if jend > i + 1:
            kcol = lines[i + 1][0]
            keys = mapping_keys(lines, i + 1, jend, kcol)
            jcond = (keys["if"][1] or "") if "if" in keys else None
            if "uses" in keys and keys["uses"][1]:
                out.append(Step(keys["uses"][1].strip("'\""),
                                step_inputs(lines, [j for j, _ in keys.values()], kcol, jend), condition(jcond)))
            if "steps" in keys:
                at, value = keys["steps"]
                if value:
                    return None   # steps written as a flow list
                k = at + 1
                send_list = next((e for e in range(k, jend) if lines[e][0] < kcol or lines[e][0] == kcol
                                  and not lines[e][1].lstrip().startswith("-")), jend)
                while k < send_list:
                    item = re.match(r"\s*-\s+(.*)$", lines[k][1])
                    if not item:
                        k += 1
                        continue
                    if item.group(1).startswith(("{", "[")):
                        return None
                    scol = lines[k][0]
                    col = len(lines[k][1]) - len(item.group(1))
                    send = next((e for e in range(k + 1, send_list) if lines[e][0] <= scol), send_list)
                    sk = mapping_keys(lines, k, send, col)
                    if "uses" in sk and sk["uses"][1]:
                        scond = condition((sk["if"][1] or "") if "if" in sk else None)
                        jc = condition(jcond)
                        both = next((c for c in ("false", "other", "guard") if c in (scond, jc)), "none")
                        out.append(Step(sk["uses"][1].strip("'\""),
                                        step_inputs(lines, [j for j, _ in sk.values()], col, send), both))
                    k = send
        i = jend
    return out


def repository_private(repo: str | None, network: bool) -> bool | None:
    """Whether repos/<repo> says the repository is private, as FC-C29 reads
    it; None with no --repo or an answer not read. The standards view (#1116)
    reads Baseline QA-01 from it."""
    got = web.api(f"repos/{repo}", network) if repo else None
    return got["private"] if isinstance(got, dict) and isinstance(got.get("private"), bool) else None


def guard_cond(repo: str | None, network: bool) -> str:
    """What TEMPLATE_GUARD means here, from repos/<repo> as FC-C29 reads it:
    "none" on a public repository (the step runs and signs); "false" on a
    private one a personal account owns (the step never runs); "org" on a
    private one an organization owns, where the step runs but GitHub signs
    only on GitHub Enterprise Cloud, which this answer does not say (the
    template's step goes on past a refusal there); "other" with no --repo
    or an answer not read."""
    got = web.api(f"repos/{repo}", network) if repo else None
    if not isinstance(got, dict) or not isinstance(got.get("private"), bool):
        return "other"
    if not got["private"]:
        return "none"
    owner = got.get("owner")
    kind = owner.get("type") if isinstance(owner, dict) else None
    return {"User": "false", "Organization": "org"}.get(kind, "other") if isinstance(kind, str) else "other"


def check_release_provenance(root: Path, archetype: str | None, repo: str | None = None,
                             network: bool = False) -> None:
    """FC-C31: for an archetype that publishes (core.RELEASES), release.yml
    has a step that signs what it publishes (an attestation or a SLSA
    provenance): actions/attest, actions/attest-build-provenance, the SLSA
    generator (a step or a reusable workflow's job), or pypa's publish
    action whose own `with:` has `attestations: true` and no `password:`
    (not verified when it does not set `attestations`). A step or job whose
    `if:` is never true (`false`, `${{ false }}`) is no step; a signing step
    under any other `if:` is not verified, never a PASS, when nothing else
    signs. plinth-template's guard (TEMPLATE_GUARD) is resolved by
    guard_cond: on a private repository a personal account owns its step is
    no step; on a private one an organization owns, and with an unread
    answer, it is not verified. Other archetypes: not applicable. No line when release.yml is
    missing (FC-C08 reads that) or the archetype is not known."""
    if archetype is None:
        return
    if archetype not in core.RELEASES:
        registry.emit("FC-C31", "not_applicable", "other", {"archetype": archetype})
        return
    p = root / core.RELEASE_WORKFLOW
    if not p.is_file():
        return
    w = {"workflow": core.RELEASE_WORKFLOW}
    try:
        raw = p.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        registry.emit("FC-C31", "unknown", "unread", w, reason="not UTF-8 text")
        return
    found = release_steps(raw)
    if found is None:
        registry.emit("FC-C31", "unknown", "form", w, reason="jobs not read")
        return
    guard = guard_cond(repo, network) if any(st.cond == "guard" for st in found) else "other"
    steps = [st._replace(cond=guard if st.cond == "guard" else st.cond) for st in found]
    steps = [st for st in steps if st.cond != "false"]
    signers = [st for st in steps if PROVENANCE_ACTIONS.match(st.uses)]
    signer = next((st.uses.split("@")[0] for st in signers if st.cond == "none"), None)
    if signer:
        registry.emit("FC-C31", "pass", "good", {**w, "step": signer})
        return
    pypi = [st for st in steps if PYPI_PUBLISH.match(st.uses)]
    read = [st for st in pypi if st.inputs is not None]
    # A publish step that uploads with a password, or turns attestations off.
    unsigned = [st for st in read if st.inputs is not None and ("password" in st.inputs
                or st.inputs.get("attestations", "true").lower() != "true")]
    unset = [st for st in read if st.inputs is not None and "password" not in st.inputs
             and "attestations" not in st.inputs]
    signing_pypi = [st for st in read if st not in unsigned and st not in unset]
    # What may sign, under an if: not judged (or the template's guard on a
    # private organization's repository): a signing step, or a publish step
    # that signs when no publish step is unsigned.
    maybe = [st for st in signers] + ([st for st in signing_pypi if st.cond != "none"] if not unsigned else [])
    if pypi and len(signing_pypi) == len(pypi) and all(st.cond == "none" for st in pypi):
        registry.emit("FC-C31", "pass", "good", {**w, "step": "pypa/gh-action-pypi-publish with attestations: true"})
    elif maybe:
        org = all(st.cond == "org" for st in maybe)
        registry.emit("FC-C31", "unknown", "guard_org" if org else "conditional", w,
                      reason="plan not read" if org else "if: not judged")
    elif not pypi or unsigned:
        registry.emit("FC-C31", "warn", "bad", w)
    elif len(read) < len(pypi):
        registry.emit("FC-C31", "unknown", "pypi_unread", w, reason="with: not read")
    else:
        registry.emit("FC-C31", "unknown", "pypi", w, reason="attestations not set")

# The areas this one calls that read it at import time load after it (#1521).
from . import leftovers
