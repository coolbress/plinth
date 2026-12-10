"""floor-check: Renderers: what the results print as.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import json
from pathlib import Path

from . import core, registry


# --- Renderers: what the results print as -----------------------------------
def render_text(r: dict) -> str:
    """The report's line. A FAIL or WARN carries the next action where CI
    shows it; an unknown no change clears is marked as such."""
    kind = registry.SHOWN[r["state"]]
    shown = f"{r['msg']}; {core.next_action}" if core.next_action and kind in ("FAIL", "WARN") else r["msg"]
    if r["reason"] == registry.HERE:
        shown = f"{r['msg']} {core.UNREADABLE}"
    return f"  {kind:5} {shown}"


def render_summary(rs: list[dict]) -> str:
    """The last line: unknowns no change clears counted apart inside the not
    verified (#1002), reviews outside it (#303, #436), and what does not
    apply (#681)."""
    n = {s: sum(r["state"] == s for r in rs) for s in registry.STATES}
    here = sum(r["reason"] == registry.HERE for r in rs)
    return (f"-- {n['fail']} failed, {n['unknown']} not verified" + (f" ({here} cannot be read here)" if here else "")
            + (f", {n['review']} left to /plinth:floor-check" if n["review"] else "")
            + (f", {n['not_applicable']} do not apply" if n["not_applicable"] else ""))


def verdict_lines(r: dict) -> list[str]:
    """The --verdicts lines one result makes (#437), in the three forms of
    docs/reference/required-checks.md: a fail, an unknown, a review. They
    keep the message without the unreadable-here mark, so `ci / floor-check`
    reads the same."""
    if r["state"] == "fail":
        return [f"fail: {r['msg']}; {core.next_action}" if core.next_action else f"fail: {r['msg']}"]
    if r["state"] == "unknown":
        # The SKIP's own text says why; what reads it differs per item (an
        # admin login, the network, a file the door writes), so the line says
        # only what is true of all of them.
        msg, room = r["msg"], 300 - len("not yet confirmed: ") - len(core.SKIP_NEXT)
        return [f"not yet confirmed: {msg if len(msg) <= room else msg[:room - 3] + '...'}{core.SKIP_NEXT}"]
    if r["state"] == "review":
        # The fixed ending is how `ci / floor-check` tells these from the
        # per-commit lines it annotates (#441).
        return [f"not yet confirmed: {r['msg']}{core.LEFT_TO_SKILL}"]
    return []


def render_verdicts(rs: list[dict]) -> str:
    """The --verdicts file: each result's lines, after a pass line when
    nothing failed."""
    lines = [line for r in rs for line in verdict_lines(r)]
    if not any(r["state"] == "fail" for r in rs):
        lines.insert(0, "pass: the floor, no FAIL in what this run read")
    return "".join(f"{line}\n" for line in lines)


SCHEMA = Path(__file__).resolve().parent.parent / "floor-check.schema.json"
SCHEMA_ID = "floor-check/1"


def run_record(rs: list[dict], run: dict | None = None, crashed: dict | None = None) -> dict:
    """The run as --format json prints it, in the shape of
    scripts/floor-check.schema.json: each result with its entry's area, name,
    hand-off and view; the registered checks that reported nothing (not
    evaluated: another host, archetype or flag); the summary's counts; and,
    when the run raised, after which result."""
    seen = {r["id"] for r in rs}
    n = {s: sum(r["state"] == s for r in rs) for s in registry.STATES}
    results = []
    for r in rs:
        e = registry.REGISTRY[r["id"]]
        results.append({"id": r["id"], "state": r["state"], "shown": registry.SHOWN[r["state"]], "message": r["msg"],
                        "reason": r["reason"], "cannot_be_read_here": r["reason"] == registry.HERE, "reader": r["reader"],
                        "key": r["key"], "area": registry.AREAS[e["area"]], "name": e["name"], "handoff": e["handoff"],
                        "fix": e["fix"], "keepable": e["keepable"], "kept": r["kept"],
                        "lifecycle": e["lifecycle"], "view": e["view"], "ci_visible": e["ci_visible"]})
    return {"schema": SCHEMA_ID, **(run or {}), "results": results,
            "not_evaluated": [{"id": i, "name": e["name"], "area": registry.AREAS[e["area"]]}
                              for i, e in registry.REGISTRY.items() if i not in seen],
            "summary": {**n, "cannot_be_read_here": sum(r["reason"] == registry.HERE for r in rs)},
            "exit": 1 if n["fail"] or crashed else 0, "crashed": crashed}


def print_json(rs: list[dict], crashed: dict | None = None) -> None:
    print(json.dumps(run_record(rs, run_info, crashed), indent=2, ensure_ascii=False))


run_info: dict = {}   # the run's root, project, host and repository, for --format json


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")
