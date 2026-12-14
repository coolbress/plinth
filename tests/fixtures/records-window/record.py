#!/usr/bin/env python3
"""Record GitHub's own answers for tests/records-window-cases.sh (#1109). Run by hand, with a gh
login; CI reads only the file it writes. Two reads of coolbress/plinth, a public repository: the
two window queries of scripts/records-check.py, page by page as it pages them, and every record
through its queries with no window, the list the window is held to. Of a record, only its number,
address, state and update time are kept, never a body or a title.

  python3 tests/fixtures/records-window/record.py
"""
import importlib.util
import json
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("rc", here.parents[2] / "scripts" / "records-check.py")
if spec is None or spec.loader is None:
    sys.exit("records-check.py not found")
rc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rc)
OWNER, NAME, rc.audited = "coolbress", "plinth", "coolbress/plinth"
KEEP = ("number", "url", "state", "updatedAt")


def everything(field: str, query: str) -> dict[int, str]:
    nodes, unread = rc.read_all(field, field, query, OWNER, NAME)
    if unread:
        sys.exit(f"not recorded: {unread}")
    return {n["number"]: n["updatedAt"] for n in nodes}


issues = everything("issues", rc.ISSUES_Q)
times = sorted(everything("pullRequests", rc.PULLS_Q).values(), reverse=True)
# The window starts at one issue's own update time, so the edge is in the answer, and holds more than a page of pull requests.
since = max(t for t in issues.values() if sum(p >= t for p in times) > rc.PAGE + 2)
pages: dict[str, list] = {}
asked: dict[str, dict] = {}


def kept(name: str, query: str, variables: dict) -> dict:
    """graphql() for the window's reads: GitHub's answer, kept without its text."""
    got = rc.graphql_answer(name, query, variables)
    field, conn = next(iter(got["data"]["repository"].items()))
    # How the list was asked for, without the fields of each record: the test holds a run's own question to it.
    asked[field] = {"query": query.split("nodes{")[0], "since": variables.get("since")}
    pages.setdefault(field, []).append({"pageInfo": conn["pageInfo"], "nodes": [{k: n[k] for k in KEEP} for n in conn["nodes"]]})
    return got


rc.graphql = kept
rc.read_all("issues", "issues", rc.ISSUES_SINCE_Q, OWNER, NAME, since=since)
rc.read_all("pulls", "pullRequests", rc.PULLS_UPDATED_Q, OWNER, NAME, stop_before=since)
pulls = {n["number"]: n["updatedAt"] for p in pages["pullRequests"] for n in p["nodes"]}
rc.graphql = rc.graphql_answer
whole = {"issues": everything("issues", rc.ISSUES_Q), "pullRequests": everything("pullRequests", rc.PULLS_Q)}
if whole["issues"] != issues or any(whole["pullRequests"][n] != t for n, t in pulls.items()):
    sys.exit("a record changed while this read: run it again")
out = {"repo": f"{OWNER}/{NAME}", "since": since, "total": {k: len(v) for k, v in whole.items()},
       "in_window": {k: sorted(n for n, t in v.items() if t >= since) for k, v in whole.items()}, "asked": asked}
lines = [f' "{k}": {json.dumps(v)}' for k, v in out.items()]
for field, got in pages.items():   # a record to a line, so a new recording reads as a diff
    lines.append(f' "{field}": [' + ", ".join(f'{{"pageInfo": {json.dumps(p["pageInfo"])}, "nodes": [\n  ' + ",\n  ".join(map(json.dumps, p["nodes"])) + "\n ]}" for p in got) + "]")
(here / "recorded.json").write_text("{\n" + ",\n".join(lines) + "\n}\n")
print(f"since {since}: {({k: len(v) for k, v in out['in_window'].items()})} of {out['total']}, pages {({k: len(v) for k, v in pages.items()})}")
