#!/usr/bin/env bash
# #1109, two things the other records cases leave open. Offline.
# 1. The window, on answers GitHub itself gave (tests/fixtures/records-window/recorded.json, made
#    by record.py beside it): the issues `filterBy: {since}` returned and the pull requests read in
#    update order are exactly the records a read of all of them holds for that window, the read
#    ends at the page that reaches past it, and a run asks for both lists as the recording did.
#    And no records script calls the search API, in the forms listed below.
# 2. The judgement checks FC-R02, FC-R03, FC-R07 and FC-R13 are a `review` whose reader is the
#    person, and have no failing state.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "records-window-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
PYTHONDONTWRITEBYTECODE=1 python3 - "$root" "$work" <<'PY'
import json, os, re, subprocess, sys
from pathlib import Path
root, work = Path(sys.argv[1]), Path(sys.argv[2])
passed = failed = 0


def check(what, ok, got=""):
    global passed, failed
    passed, failed = passed + bool(ok), failed + (not ok)
    print(f"  {'PASS' if ok else 'FAIL'}  {what}" + ("" if ok else f"\n        | {str(got)[:1500]}"))


print("-- the window, on GitHub's recorded answers")
rec = json.loads((root / "tests/fixtures/records-window/recorded.json").read_text())
since, edge = rec["since"], {}
for field, name in (("issues", "issues"), ("pullRequests", "pulls")):
    nodes = [n for p in rec[field] for n in p["nodes"]]
    inside = sorted(n["number"] for n in nodes if n["updatedAt"] >= since)
    check(f"{name}: the pages hold every record updated in the window, {len(inside)} of {rec['total'][field]}", inside == rec["in_window"][field] and inside, inside)
    edge[field] = [n["updatedAt"] for n in nodes]
check("issues: GitHub's filter returned none from before the window, and the one updated at its first second", min(edge["issues"]) == since, min(edge["issues"]))
check("pull requests: newest first over both pages", edge["pullRequests"] == sorted(edge["pullRequests"], reverse=True) and len(rec["pullRequests"]) == 2, edge["pullRequests"])
check("... the first page ends inside the window, the last one past it, with more pages left unread",
      rec["pullRequests"][0]["nodes"][-1]["updatedAt"] >= since > edge["pullRequests"][-1] and rec["pullRequests"][-1]["pageInfo"]["hasNextPage"])
api, tree = work / "api", work / "tree"
(api / "graphql").mkdir(parents=True); tree.mkdir()


def put(name, doc):
    (api / f"{name}.json").parent.mkdir(parents=True, exist_ok=True); (api / f"{name}.json").write_text(json.dumps(doc))


def page(field, nodes, info=None):
    return {"data": {"repository": {field: {"pageInfo": info or {"hasNextPage": False, "endCursor": None}, "nodes": nodes}}}}


for field, name in (("issues", "issues"), ("pullRequests", "pulls")):
    for k, p in enumerate(rec[field], 1):
        put(f"graphql/{name}-{k}", page(field, p["nodes"], p["pageInfo"]))
put("graphql/open-1", page("issues", []))


def records(*args):
    r = subprocess.run([sys.executable, root / "scripts/records-check.py", "--root", tree, "--repo", rec["repo"], *args],
                       env={**os.environ, "RECORDS_CHECK_API_DIR": str(api)}, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


rc, out = records("--since", since)   # a page 3 asked for is not there, and would end the run
n, m = len(rec["in_window"]["issues"]), len(rec["in_window"]["pullRequests"])
check(f"records-check.py judges exactly those, {n} issues and {m} pull requests, and asks for no third page",
      rc == 0 and f"judged: {n} issues and {m} pull requests updated since {since[:10]}" in out, (rc, out))
# The answers are served by name, so what a run asks is read from a `gh` of its own.
fake = work / "bin"; fake.mkdir(); (fake / "gh").write_text(f"""#!{sys.executable}
import json, sys
a = sys.argv[1:]
v = dict(x.split("=", 1) for x in a if "=" in x and not x.startswith("-"))
open({str(work / "asked")!r}, "a").write(json.dumps(v) + "\\n")
field = "pullRequests" if "pullRequests(" in v.get("query", "") else "issues"
k = 2 if v.get("cursor") else 1
print(open({str(api / "graphql")!r} + f"/{{'pulls' if field == 'pullRequests' else 'issues'}}-{{k}}.json").read() if a[:2] == ["api", "graphql"] else "")
""")
(fake / "gh").chmod(0o755)
subprocess.run([sys.executable, root / "scripts/records-check.py", "--root", tree, "--repo", rec["repo"], "--since", since], capture_output=True,
               env={**{k: v for k, v in os.environ.items() if k != "RECORDS_CHECK_API_DIR"}, "PATH": f"{fake}:{os.environ['PATH']}"})
sent = [json.loads(x) for x in (work / "asked").read_text().splitlines()] if (work / "asked").exists() else []
for field in ("issues", "pullRequests"):
    mine = [{"query": v["query"].split("nodes{")[0], "since": v.get("since")} for v in sent if f"{field}(first:20,after" in v.get("query", "")]
    count = len(rec[field])
    check(f"a run's first {field} list is asked for as the recorded one was, {count} time(s)", mine[:count] == [rec["asked"][field]] * count, mine[:3])
rc, out = records("--since", "2026-01-01")
check("... while a window past the recorded pages does ask for it, and says it could not be read", rc != 0 and "could not be read (page 3" in out, (rc, out))
SEARCH = re.compile(r"search/(?:issues|repositories|code|commits)|\bsearch\s*\(\s*\w+\s*:|\[\"(?:gh\", \")?search\"|\"--search\b")
scripts = [*sorted((root / "scripts").glob("records-*.py")), root / "scripts/floor-check.py", *sorted((root / "scripts/floor_check").glob("*.py"))]
check("no records script calls the search API, the one that writes drafts included", len(scripts) > 5 and any(s.name == "records-write.py" for s in scripts)
      and not [s.name for s in scripts if SEARCH.search(s.read_text())], [s.name for s in scripts if SEARCH.search(s.read_text())])
check("... the forms looked for: REST, GraphQL, `gh search` and a list's --search", all(map(SEARCH.search, ("search/issues?q=x", "{ search( last:5,query:$q", '["search", "issues"]', '["gh", "search"', '"list", "--search", "x"'))))

print("-- the judgement checks are questions for the person")
sys.path.insert(0, str(root / "scripts"))
from floor_check import registry   # noqa: E402
U = "https://github.com/o/r"
base = {"state": "OPEN", "stateReason": None, "createdAt": "2026-09-01T00:00:00Z", "updatedAt": "2026-11-01T00:00:00Z", "closedAt": None, "title": "t",
        "authorAssociation": "OWNER", "labels": {"totalCount": 0, "nodes": []}, "subIssues": {"totalCount": 0, "nodes": []}}
issue = lambda n, body, **kw: {**base, "number": n, "url": f"{U}/issues/{n}", "body": body, **kw}
kid = {"number": 2, "url": f"{U}/issues/2", "state": "CLOSED"}
(tree / "CONTRIBUTING.md").write_text("# Contributing\n\nA commit made with AI carries `Assisted-by: <agent>:<model>`.\n")
CASES = {
    "FC-R02": ("a reversal the earlier issue does not say", [issue(1, "x"), issue(2, "This reverses #1.")], [], None),
    "FC-R03": ("an open parent whose only child is closed", [issue(1, "x", subIssues={"totalCount": 1, "nodes": [kid]}), issue(2, "y", state="CLOSED", stateReason="NOT_PLANNED")], [], None),
    "FC-R07": ("a changelog with a release and no tag", [], [], "# Changelog\n\n## [1.0.0] - 2026-01-01\n\n- x\n"),
    "FC-R13": ("a merged pull request with no trailer", [], [{**base, "number": 3, "url": f"{U}/pull/3", "state": "MERGED", "merged": True,
               "mergedAt": "2026-11-01T00:00:00Z", "body": "x", "mergeCommit": {"message": "x (#3)"}}], None),
}
subprocess.run(["git", "init", "-q", tree], check=True)
put("repos/o/r", {"private": False})
for cid, (what, issues, pulls, changelog) in CASES.items():
    put("graphql/issues-1", page("issues", issues)); put("graphql/pulls-1", page("pullRequests", pulls))
    for k in ("issues", "pulls"):
        put(f"graphql/history-{k}-1", page("issues" if k == "issues" else "pullRequests", []))
    (tree / "CHANGELOG.md").write_text(changelog or "# Changelog\n")
    r = subprocess.run([sys.executable, root / "scripts/floor-check.py", "--root", tree, "--no-network", "--repo", "o/r", "--records", "--all", "--format", "json"],
                       env={**os.environ, "RECORDS_CHECK_API_DIR": str(api), "XDG_CACHE_HOME": str(work / "cache"), "FLOOR_CHECK_TODAY": "2026-12-01"}, capture_output=True, text=True)
    try:
        got = [(x["state"], x.get("reader")) for x in json.loads(r.stdout)["results"] if x["id"] == cid]
    except ValueError:
        got = []
    check(f"{cid}: {what} is a review, read by the person", [s for s, _ in got] == ["review"] and str(got[0][1]).startswith("the person, who knows"), got or r.stdout + r.stderr)
    check(f"{cid}: it has no failing state", not {"fail", "warn"} & set(registry.REGISTRY[cid]["states"]), registry.REGISTRY[cid]["states"])
print(f"-- {passed} passed, {failed} failed")
sys.exit(failed > 0)
PY
