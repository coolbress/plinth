#!/usr/bin/env python3
"""Does a pull request's description say what the person checked and which review ran? (#810)

`ci / pr-title` in python-ci.yml fetches this at its own commit and runs it on
the description closing-references.sh read; gitlab/python-ci.yml's pr-title
carries the same definitions (tests/gitlab-ci-cases.sh compares the text).
It prints one verdict line per field: `pass:` when the field is filled, and
`not yet confirmed:` when it is missing, empty or says only "done", which the
job turns into a warning. It never fails: whether either field becomes
required waits on the non-author trial (#163).

    description-fields.py PR <GitHub GraphQL answer, as closing-references.sh read it> [<the highest numbers' answer>]

With AUTHOR_TYPE=Bot in the environment (GitHub's `user.type` of the
pull request's author) the two fields give one `pass:` line instead (#1141).

With the third argument, GitHub's answer for the newest issue and pull request,
it also prints a `not yet confirmed:` line for each bare `#N` above the highest
of them (#826): a reference to another repository written without its name.

It also prints a `not yet confirmed:` line for each phrase in VOICE the
description holds outside code (#1498): a record says what was done and
decided, not which session, worker or coordinator did it.
"""
import json
import os
import re
import sys

COMMENT = re.compile(r"<!--.*?(?:-->|\Z)", re.DOTALL)
FENCE = re.compile(r"^\s{0,3}(```|~~~)")
HEADING = re.compile(r"^\s{0,3}#{1,6}\s")
CHECKED = re.compile(r"^\s{0,3}#{1,6}\s+what i checked myself\s*:?\s*#*\s*$", re.IGNORECASE)
REVIEW = re.compile(r"^\s*(?:[-*]\s+)?\**review\**\s*:\**\s*(.*?)\s*$", re.IGNORECASE)
# Lines that end a description rather than fill a section: the closing or
# link line and the attribution's trailers.
ENDING = re.compile(
    r"^\s*(?:(?:closes|fixes|resolves|part of|related to)\s+\S*#\d+"
    r"|(?:assisted-by|co-authored-by|signed-off-by):\s)",
    re.IGNORECASE,
)
# fresh-context or same-session alone; third-party and none with what goes in
# their brackets, a placeholder such as `<name>` not counting.
KINDS = re.compile(r"^(?:(?:fresh-context|same-session)\b|(?:third-party|none)\s*\(\s*[^\s<)][^)]*\))", re.IGNORECASE)
REVIEW_FORM = "Review: fresh-context | third-party (<name>) | same-session (not independent) | none (<reason>)"
# At the plinth commit the workflow fetched this from (job.workflow_sha); main run by hand.
AT = (os.environ.get("PLINTH_SHA") or "main")[:12]
HOW = f"https://github.com/coolbress/plinth/blob/{AT}/CONTRIBUTING.md#land-a-change"
# What a field says, quoted: the characters a commit adds to the link over
# `main` come out of the quote, so a line stays within 300 characters.
QUOTE = 20 - (len(AT) - len("main"))
# A bare `#N`, or GitLab's `!N` (#826): what stands outside code spans and
# links, with no path, name, `#`, `!` or `&` (an HTML entity) right before it.
CODE_SPAN = re.compile(r"(`+).*?\1")
LINKS = re.compile(r"!?\[[^\]]*\]\([^)]*\)|!?\[[^\]]*\]\[[^\]]*\]|^\s{0,3}\[[^\]]+\]:\s.*|<[a-z][a-z0-9+.-]*:[^>\s]*>|https?://\S+", re.IGNORECASE)
BARE = re.compile(r"(?<![\w/#!&.-])([#!])(\d+)\b")
# Who did the work, narrated (#1498): multi-word phrases only, each with what
# to write instead. A single word (session, worker, agent, owner) matched mostly
# a Claude Code session in a rule, a process worker or a review line.
# FC-R19 in /plinth:floor-check records reads the same list
# (the records check's cases compare them).
VOICE = (
    ("implementing session", 'the fact ("run before the pull request")'),
    ("coordinating session", '"Decided <date>: …"'),
    ("merging session", 'the fact ("at the merge")'),
    ("for the owner, who", '"Decided <date>: …"'),
    ("delegated the choice", '"Decided <date>: …"'),
)
VOICE_HOW = f"https://github.com/coolbress/plinth/blob/{AT}/docs/agents/issue-tracker.md#what-a-record-has-to-carry"


def unfenced(body):
    """The description's lines without its HTML comments, each with whether it sits in a code fence."""
    out, fenced = [], False
    for line in COMMENT.sub("", body).replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if FENCE.match(line):
            fenced = not fenced
            out.append((line, True))
            continue
        out.append((line, fenced))
    return out


def bare(text):
    """Empty, or only a word that says nothing was recorded."""
    words = re.sub(r"\[[ xX]?\]|[\s`*_.!:()<>-]+", " ", text).strip().lower()
    return words in ("", "done", "skipped", "none", "reason", "skipped reason", "none reason")


def checked_text(lines):
    """The text under a `What I checked myself` heading, or None without one."""
    text, inside, found = [], False, False
    for line, fenced in lines:
        if not fenced and HEADING.match(line):
            inside = bool(CHECKED.match(line))
            found = found or inside
            continue
        if inside and (fenced or not (REVIEW.match(line) or ENDING.match(line))):
            text.append(line)
    return "\n".join(text).strip() if found else None


def review_values(lines):
    return [m.group(1) for line, fenced in lines if not fenced for m in [REVIEW.match(line)] if m]


def review_filled(value):
    v = value.strip()
    return not bare(v) and "|" not in v and bool(KINDS.match(v))


def field_lines(body, what):
    """One verdict line for each field; `what` is PR or MR."""
    lines = unfenced(body or "")
    out = []
    checked = checked_text(lines)
    if checked is not None and not bare(checked):
        out.append(f"pass: {what} description, says what the person checked themselves")
    else:
        why = ("there is no `What I checked myself` section" if checked is None
               else "its `What I checked myself` section is empty" if not checked.strip()
               else f'its `What I checked myself` section says only "{" ".join(checked.split())[:QUOTE]}"')
        out.append(f"not yet confirmed: {what} description says what was checked. Why: {why}."
                   f" What confirms it: an edit saying what you ran or read and saw, or `Skipped: <reason>` ({HOW}).")
    values = review_values(lines)
    if any(review_filled(v) for v in values):
        out.append(f"pass: {what} description, says which review ran")
    else:
        why = ("there is no `Review:` line" if not values
               else "its `Review:` line is empty" if not values[-1].strip()
               else f'its `Review:` line says "{" ".join(values[-1].split())[:QUOTE]}"')
        out.append(f"not yet confirmed: {what} description names its review. Why: {why}."
                   f" What confirms it: `{REVIEW_FORM}` ({HOW}).")
    return out


def unknown_numbers(body, highest, what):
    """One line for each bare reference above the highest number of its kind (#826).

    `highest` maps `#` (and on GitLab `!`) to that number, what it numbers, and
    how another repository's is written; a kind that could not be read is left out."""
    seen, out = set(), []
    for line, fenced in unfenced(body or ""):
        if fenced:
            continue
        for m in BARE.finditer(LINKS.sub(" ", CODE_SPAN.sub(" ", line))):
            sigil, number = m.group(1), int(m.group(2))
            if sigil not in highest or number <= highest[sigil][0] or (sigil, number) in seen:
                continue
            seen.add((sigil, number))
            top, kind, form = highest[sigil]
            out.append(f"not yet confirmed: {what} description's {sigil}{number} links to something. Why: it is above the highest {kind} number here"
                       f" ({sigil}{top}). What confirms it: `{form}` if it is another repository's ({HOW}).")
    return out


def voice_lines(body, what):
    """One line for each phrase that says who did the work (#1498), read
    outside code and HTML comments and across line breaks."""
    text = "\n".join(CODE_SPAN.sub(" ", line) for line, fenced in unfenced(body or "") if not fenced)
    return [f'not yet confirmed: {what} description says who did the work ("{phrase}"). Why: a record says what was'
            f" done, not who did it. Write instead {instead}"
            f" ({VOICE_HOW})."
            for phrase, instead in VOICE
            if re.search(r"\b" + r"\s+".join(map(re.escape, phrase.split())) + r"\b", text, re.IGNORECASE)]


def github_highest(path):
    """The highest number GitHub's answer gives: issues and pull requests share one count."""
    with open(path, encoding="utf-8") as f:
        repo = json.load(f)["data"]["repository"]
    return max([n["number"] for k in ("issues", "pullRequests") for n in repo[k]["nodes"]] + [0])


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        sys.exit("usage: description-fields.py PR|MR <GitHub GraphQL answer> [<the highest numbers' answer>]")
    try:
        with open(sys.argv[2], encoding="utf-8") as f:
            body = json.load(f)["data"]["repository"]["pullRequest"]["body"]
    except (OSError, ValueError, KeyError, TypeError) as e:
        print(f"not yet confirmed: {sys.argv[1]} description's fields. Why: they could not be read ({type(e).__name__})."
              f" What confirms it: a re-run of this job ({HOW}).")
        sys.exit(0)
    # A pull request a bot wrote (`user.type` Bot, Dependabot's included):
    # its description cannot carry the person-only fields, so they get one
    # pass line, not two that never clear (#1141). The bare numbers below,
    # and closing-references.sh's comparison, still run.
    if os.environ.get("AUTHOR_TYPE") == "Bot":
        lines = [(f"pass: {sys.argv[1]} description, the person-only fields (`Review:`, `What I checked myself`) "
                  "do not apply: a bot wrote this pull request")]
    else:
        lines = field_lines(body, sys.argv[1])
    # Who did the work, narrated (#1498): a warning, never a red; a bot's description too.
    lines += voice_lines(body, sys.argv[1])
    # The bare numbers: never the fields' verdict, never a red. Unread, the
    # log says why and nothing is warned.
    if len(sys.argv) == 4:
        try:
            lines += unknown_numbers(body, {"#": (github_highest(sys.argv[3]), "issue or pull request", "owner/repo#N")}, sys.argv[1])
        except (OSError, ValueError, KeyError, TypeError) as e:
            print(f"bare #N not checked: the highest issue or pull request number could not be read ({type(e).__name__})", file=sys.stderr)
    print("\n".join(lines))
