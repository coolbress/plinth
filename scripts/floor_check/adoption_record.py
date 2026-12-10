"""floor-check: The adoption record (#1112).

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import datetime
import json
import os
import re
import sys
from pathlib import Path

from . import registry

# --- The adoption record (#1112) ----------------------------------------------
ADOPTION_FILE = ".plinth-adoption.yml"
ADOPTION_STEPS = ("files", "ci", "wall", "done")
KEEP_REASONS = ("not-applicable", "deliberately-different", "later")
ADOPTION_TOP = ("schema", "plinth", "origin", "archetype", "started", "step", "wall_due", "kept")
ADOPTION_REQUIRED = ("schema", "plinth", "origin", "archetype", "started", "step")
KEPT_KEYS = ("id", "path", "reason", "why", "until")
KEPT_REQUIRED = ("id", "path", "reason", "why")
WALL_DUE_DAYS = 30   # a starting value, chosen without evidence (#1112's Decisions)
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
adoption: dict | None = None   # the record as read, when it is valid
kept: dict[str, dict] = {}     # id -> its kept entry, the ones applied


def today() -> datetime.date:
    """The date the record's dates are compared with: UTC, or FLOOR_CHECK_TODAY (the tests)."""
    given = os.environ.get("FLOOR_CHECK_TODAY")
    return datetime.date.fromisoformat(given) if given else datetime.datetime.now(datetime.timezone.utc).date()


# A quoted value, then nothing or a ` #` comment: the comment is taken off
# outside the quotes, so a `#` inside them stays in the value.
SINGLE_QUOTED = re.compile(r"'((?:[^']|'')*)'(?:\s+#.*)?")
DOUBLE_QUOTED = re.compile(r'("(?:[^"\\]|\\.)*")(?:\s+#.*)?')


def yaml_scalar(text: str, n: int) -> str:
    """One value of the record's form, on line `n`: quoted ('…' or "…"), with
    or without a ` #` comment after the closing quote, or plain up to a ` #`
    comment. A quote that does not close, or anything but a comment after
    it, is a ValueError naming the line, never a value with its quotes."""
    t = text.strip()
    if t[:1] == "'":
        m = SINGLE_QUOTED.fullmatch(t)
        if m:
            return m.group(1).replace("''", "'")
    elif t[:1] == '"':
        m = DOUBLE_QUOTED.fullmatch(t)
        if m:
            return json.loads(m.group(1))
    else:
        # A comment is a `#` at the start or after a space: `key: # note` is empty.
        return re.sub(r"(?:^|\s+)#.*$", "", t)
    raise ValueError(f"line {n}: a quoted value with more than a comment after it, or not closed: {t}")


def read_adoption(text: str) -> dict:
    """.plinth-adoption.yml in the form the adopt pull request writes: top-level
    `key: value` lines, and `kept:` as a list of `- key: value` mappings (or
    `kept: []`). Not a YAML parser (standard library only): any other line is
    a ValueError naming it, never a guess."""
    out: dict = {}
    item: dict | None = None
    in_kept = False
    for n, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        top = re.match(r"^([a-z_]+):(?:\s+(.*))?$", line)
        if top:
            key, value = top.group(1), (top.group(2) or "").strip()
            if key in out:
                raise ValueError(f"line {n}: {key} given twice")
            # The list's header is read with its comment off: `kept: # why`
            # opens the list, `kept: [] # none` is the empty one.
            head = yaml_scalar(value, n) if key == "kept" and not value.startswith(("'", '"')) else value
            in_kept = key == "kept" and head in ("", "[]")
            out[key] = [] if in_kept else yaml_scalar(value, n)
            if in_kept and head == "[]":
                in_kept = False
            item = None
            continue
        entry = re.match(r"^  (- |  )([a-z_]+):(?:\s+(.*))?$", line)
        if in_kept and entry and (entry.group(1) == "- " or item is not None):
            if entry.group(1) == "- ":
                item = {}
                out["kept"].append(item)
            assert item is not None
            if entry.group(2) in item:
                raise ValueError(f"line {n}: {entry.group(2)} given twice in one kept entry")
            item[entry.group(2)] = yaml_scalar(entry.group(3) or "", n)
            continue
        raise ValueError(f"line {n} is not in the form this checker reads")
    return out


def adoption_errors(d: dict) -> list[str]:
    """What makes the record invalid, in the shape of scripts/plinth-adoption.schema.json."""
    errs = [f"unknown field {k}" for k in d if k not in ADOPTION_TOP]
    errs += [f"no {k}" for k in ADOPTION_REQUIRED if k not in d]
    if "schema" in d and d["schema"] != "1":
        errs.append(f"schema {d['schema']} is not 1")
    if "plinth" in d and not re.fullmatch(r"v\d+\.\d+\.\d+", str(d["plinth"])):
        errs.append(f"plinth {d['plinth']} is not a release tag")
    if "origin" in d and not (d["origin"] == "none" or re.fullmatch(r"other-template:\S+", str(d["origin"]))):
        errs.append(f"origin {d['origin']} is neither none nor other-template:<source>")
    if "archetype" in d and not re.fullmatch(r"[a-z][a-z-]*", str(d["archetype"])):
        errs.append(f"archetype {d['archetype']} is not an archetype name")
    if "step" in d and d["step"] not in ADOPTION_STEPS:
        errs.append(f"step {d['step']} is not one of {', '.join(ADOPTION_STEPS)}")
    for k in ("started", "wall_due"):
        if k in d and not valid_date(d[k]):
            errs.append(f"{k} {d[k] or '(empty)'} is not a date (YYYY-MM-DD)")
    if not isinstance(d.get("kept", []), list):
        errs.append("kept is not a list")
        return errs
    for i, e in enumerate(d.get("kept", []), 1):
        errs += [f"kept entry {i}: unknown field {k}" for k in e if k not in KEPT_KEYS]
        errs += [f"kept entry {i}: no {k}" for k in KEPT_REQUIRED if not e.get(k)]
        if e.get("id") and not re.fullmatch(r"FC-[A-Z]\d\d", e["id"]):
            errs.append(f"kept entry {i}: id {e['id']} is not a check id")
        if e.get("reason") and e["reason"] not in KEEP_REASONS:
            errs.append(f"kept entry {i}: reason {e['reason']} is not one of {', '.join(KEEP_REASONS)}")
        if e.get("reason") == "later" and "until" not in e:
            errs.append(f"kept entry {i}: reason later with no until")
        if "until" in e and not valid_date(e["until"]):
            errs.append(f"kept entry {i}: until {e['until'] or '(empty)'} is not a date (YYYY-MM-DD)")
    return errs


def valid_date(v: object) -> bool:
    if not isinstance(v, str) or not DATE.match(v):
        return False
    try:
        datetime.date.fromisoformat(v)
    except ValueError:
        return False
    return True


def adoption_json(d: dict) -> dict:
    """The record as the schema types it: schema an integer, the rest strings."""
    return {**d, "schema": 1} if d.get("schema") == "1" else d


def wall_due(d: dict) -> datetime.date | None:
    """The record's wall_due, at most WALL_DUE_DAYS after started; None without one."""
    if "wall_due" not in d:
        return None
    due, started = datetime.date.fromisoformat(d["wall_due"]), datetime.date.fromisoformat(d["started"])
    return min(due, started + datetime.timedelta(days=WALL_DUE_DAYS))


def wall_later() -> str | None:
    """The date the wall is due by, when the record holds it off today (#1112):
    a valid record not at step done, on or before its (capped) wall_due.
    check_wall asks only when the default branch has no rules: wall_due has
    no effect on a repository that has a ruleset."""
    if adoption is None or adoption["step"] == "done":
        return None
    due = wall_due(adoption)
    return due.isoformat() if due is not None and today() <= due else None


def check_adoption(root: Path) -> None:
    """Reads .plinth-adoption.yml at the repository root (#1112). With no file
    nothing is printed and nothing changes. A file that cannot be read or is
    not valid is a FAIL naming it, and nothing in it applies. Each kept entry
    applies unless it names no check, its check cannot be kept, or its
    `until` has passed: then a FAIL says so and the finding stands. A `later`
    entry with no `until` makes the file invalid, as the schema says."""
    global adoption
    p = root / ADOPTION_FILE
    if not p.exists() and not p.is_symlink():
        return
    f = ADOPTION_FILE
    try:
        d = read_adoption(p.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError) as exc:
        registry.emit("FC-F09", "fail", "unreadable", {"file": f, "why": type(exc).__name__})
        return
    except (ValueError, json.JSONDecodeError) as exc:
        registry.emit("FC-F09", "fail", "invalid", {"file": f, "why": str(exc)})
        return
    errs = adoption_errors(d)
    # The 30 days count from started: a started after today would move the
    # cap as far as it is written, so it makes the record invalid.
    if not errs and datetime.date.fromisoformat(d["started"]) > today():
        errs.append(f"started {d['started']} is after today ({today().isoformat()})")
    if errs:
        registry.emit("FC-F09", "fail", "invalid", {"file": f, "why": "; ".join(errs)})
        return
    adoption = d
    aliases = {a: i for i, e in registry.REGISTRY.items() for a in e["aliases"]}
    now = today()
    for e in d.get("kept", []):
        cid = aliases.get(e["id"], e["id"])
        if cid not in registry.REGISTRY:
            registry.emit("FC-F09", "fail", "unknown_id", {"file": f, "id": e["id"]})
        elif not registry.REGISTRY[cid]["keepable"]:
            registry.emit("FC-F09", "fail", "not_keepable", {"file": f, "id": cid, "why": registry.REGISTRY[cid]["not_keepable"]})
        elif "until" in e and datetime.date.fromisoformat(e["until"]) < now:
            registry.emit("FC-F09", "fail", "expired", {"file": f, "id": cid, "until": e["until"]})
        else:
            kept[cid] = e
    due = wall_due(d)
    if due is not None and due.isoformat() != d["wall_due"]:
        registry.emit("FC-F09", "info", "capped", {"file": f, "due": d["wall_due"], "days": WALL_DUE_DAYS,
                                          "started": d["started"], "cap": due.isoformat()})
    registry.emit("FC-F09", "info", "read", {"file": f, "step": d["step"], "kept": len(kept),
                                    "due": f"; the wall due by {due.isoformat()}" if due and d["step"] != "done" else ""})


def print_adoption(root: Path) -> int:
    """--print-adoption: the record as the schema reads it, or why it is not read."""
    try:
        d = read_adoption((root / ADOPTION_FILE).read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, ValueError) as exc:
        print(f"{ADOPTION_FILE} not read: {exc}", file=sys.stderr)
        return 1
    print(json.dumps(adoption_json(d), indent=2, ensure_ascii=False))
    return 0
