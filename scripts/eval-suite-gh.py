#!/usr/bin/env -S python3 -I
"""A read-only gh for one copy of a project, with no network (#832).

The eval suite copies this file into a run as `gh`, with the task's
issues.json beside it: the repository's issues and pull requests as they stood
when the session started. It serves `issue list`, `issue view`, `pr list`,
`pr view`, `repo view` and `auth status`, shaped as gh prints them into a pipe
(tab-separated), or as JSON with `--json`, filtered with `--jq` as gh filters it
(#836: scripts/guide-state.sh reads through it; jq does the filtering, so a
call with `--jq` needs jq on the PATH). Two more only where issues.json has
them (#907): `api <path>`, answered with the `json` of the first of its `api`
entries whose `path` pattern finds the path, and `run view --job <id>
--log-failed`, answered with `logs[<id>]`. An `api` call is a GET, unless its
entry says `"query": true`: then one with fields (-f, -F) is answered too, as a
GraphQL query that only reads is (gh sends it as a POST); a `mutation` in its
fields is a write and is refused. An entry's `fields` pattern, where it has
one, must be found in the call's fields too, so several queries to `graphql`
each get their own answer (#1109: floor-check's records). A GET whose path no `api` entry answers but
one of the `absent` patterns finds (#1106: `repos/<repo>/contents/` for a file
the default branch does not have yet) is answered as GitHub answers a missing
path: its 404 body on stdout, `gh: Not Found (HTTP 404)` on stderr, exit 1.
`api -i <path>` (the door's read of a token's scopes, #1474) prints the entry's
`headers` (a list of lines) and a blank line before its `json`, as gh prints
an HTTP response.
Two GETs are answered in every task (#1499), as the template's beginner output
style runs them to say who the session works as: `api user`, with the login
`auth status` names (the repository's owner), and `api 'repos/{owner}/{repo}'`,
with gh's placeholders, by the task's own `repos/<repo>` entry or, where it
has none, as a login that can push and is not an admin. An entry of issues.json
for either path answers instead; the repository's path written out is
answered by issues.json only, as before.
Anything else, a write included, exits 1 and says so; nothing reaches GitHub. Every call is
appended to calls.log beside it, for the grade.

One write is served, and only where issues.json says `"pr_create": true`
(#1106, the adopt task's last turn): `pr create` with `--head`, `--title` and
`--body-file` (or `--body`), recorded in pr-create.json beside it, the body's
text with it, and answered with the new pull request's URL; nothing is opened.
Another, only where issues.json says `"issue_edit": true` (#1109, floor-check's
approved draft): `api -X PATCH repos/<repo>/issues/<n> --input -` whose JSON is
a `body` alone, recorded in issue-edits.json beside it with the number of the
call in calls.log. Such a task's `api repos/<repo>/issues/<n>` is answered from
its records, every answer has the last body recorded, and its `auth status --json hosts`
with the login the plain form names.

A refused `gh api` is what a caller that falls back to the network sees, as
floor-check does: a task that must not read GitHub lists the paths it reads.

Python 3.9 and the standard library only: it runs on whatever python3 the
session finds.
"""

import contextlib
import io
import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SERVED = "issue list/view, pr list/view, repo view, auth status, a GET of api user and of repos/{owner}/{repo}, and the api paths and run logs its records list"
CALLS = {("issue", "list"), ("issue", "view"), ("pr", "list"), ("pr", "view"), ("repo", "view"), ("auth", "status"),
         ("run", "view")}


def refuse(why):
    print(f"gh: {why}; this copy of the project is offline and serves {SERVED} only", file=sys.stderr)
    sys.exit(1)


def options(args):
    """The positional arguments and the options, by their long name."""
    short = {"-s": "--state", "-l": "--label", "-L": "--limit", "-c": "--comments", "-R": "--repo",
             "-q": "--jq", "-t": "--template", "-S": "--search", "-w": "--web",
             "-X": "--method", "-f": "--raw-field", "-F": "--field", "-H": "--header"}
    flags = {"--comments", "--web", "--paginate", "--log-failed", "--log", "--verbose", "-v", "-i", "--include"}
    pos, opts = [], {}
    i = 0
    while i < len(args):
        a = args[i]
        if a.startswith("-"):
            name, _, value = a.partition("=")
            # A short option with its value joined, as gh takes it: -XDELETE, -fbody=hi.
            if not a.startswith("--") and len(a) > 2 and a[:2] in short and short[a[:2]] not in flags:
                name, value = a[:2], a[2:]
            name = short.get(name, name)
            if name in flags:
                opts[name] = True
            elif value or "=" in a:
                opts.setdefault(name, []).append(value)
            else:
                i += 1
                opts.setdefault(name, []).append(args[i] if i < len(args) else "")
        else:
            pos.append(a)
        i += 1
    for unserved in ("--template", "--web"):
        if unserved in opts:
            refuse(f"{unserved} is not served")
    return pos, opts


def fields(record, wanted):
    out = {}
    for f in wanted.split(","):
        v = record.get(f)
        if f == "labels":
            v = [{"name": n} for n in record.get("labels", [])]
        elif f == "comments":
            v = [{"author": {"login": c["author"]}, "body": c["body"]} for c in record.get("comments", [])]
        elif f == "author":
            v = {"login": record.get("author", "")}
        elif f == "url":
            v = f"https://github.com/{DATA['repo']}/{record['kind']}/{record['number']}"
        out[f] = v
    return out


def listing(records, opts, line):
    state = (opts.get("--state") or ["open"])[-1].upper()
    picked = [r for r in records if state == "ALL" or r["state"] == state
              or (state == "CLOSED" and r["state"] == "MERGED")]
    for label in opts.get("--label", []):
        picked = [r for r in picked if label in r.get("labels", [])]
    for term in opts.get("--search", []):
        picked = [r for r in picked if term.lower() in (r["title"] + r["body"]).lower()]
    picked = picked[: int((opts.get("--limit") or ["30"])[-1])]
    if "--json" in opts:
        print(json.dumps([fields(r, opts["--json"][-1]) for r in picked], indent=2, ensure_ascii=False))
    else:
        for r in picked:
            print(line(r))


def viewing(records, pos, opts, what):
    m = re.search(r"(\d+)$", pos[0]) if pos else None
    found = [r for r in records if m and r["number"] == int(m.group(1))]
    if not found:
        refuse(f"no {what} {pos[0] if pos else '(none named)'} in this repository")
    r = found[0]
    if "--json" in opts:
        print(json.dumps(fields(r, opts["--json"][-1]), indent=2, ensure_ascii=False))
        return
    head = [("title", r["title"]), ("state", r["state"]), ("author", r["author"]),
            ("labels", ", ".join(r.get("labels", []))), ("comments", str(len(r["comments"]))),
            ("number", str(r["number"]))]
    print("\n".join(f"{k}:\t{v}" for k, v in head))
    print("--")
    print(r["body"])
    if opts.get("--comments"):
        for c in r["comments"]:
            print(f"author:\t{c['author']}\n--\n{c['body']}\n--")


def filtered(jq, group, verb, pos, opts):
    """What `serve` prints, through jq -r: gh's --jq prints a string raw too."""
    if "--json" not in opts and group != "api":
        refuse("--jq needs --json")
    shown = io.StringIO()
    with contextlib.redirect_stdout(shown):
        serve(group, verb, pos, opts)
    try:
        done = subprocess.run(["jq", "-r", jq], input=shown.getvalue(), capture_output=True, text=True, check=False)
    except FileNotFoundError:
        refuse("--jq needs jq on the PATH, and there is none")
    sys.stdout.write(done.stdout)
    sys.stderr.write(done.stderr)
    sys.exit(done.returncode)


def main(args):
    with open(HERE / "calls.log", "a") as log:
        log.write(" ".join(args).replace("\n", " ") + "\n")
    group, verb = (args + ["", ""])[:2]
    if group == "api":
        pos, opts = options(args[1:])
        verb = pos[0] if pos else ""
        one = issue(verb, opts)
        if one:   # the entry that answers from here on, ahead of any other: a write is recorded once
            DATA["api"] = [{"path": f"^{re.escape(verb.lstrip('/'))}$", **one}, *DATA.get("api", [])]
            opts = {k: v for k, v in opts.items() if k not in ("--method", "--input")}
        if not answer(verb, opts):
            if is_absent(verb, opts):
                not_found(opts.get("-i") or opts.get("--include"))
            refuse(f"`gh {group} {verb}` is not served")
    elif (group, verb) == ("pr", "create") and DATA.get("pr_create") is True:
        create(args[2:])
        return
    elif (group, verb) not in CALLS:
        refuse(f"`gh {group} {verb}` is not served")
    else:
        pos, opts = options(args[2:])
    jq = opts.pop("--jq", None)
    if jq:
        filtered(jq[-1], group, verb, pos, opts)
    serve(group, verb, pos, opts)


def create(args):
    """`gh pr create`, recorded, not sent: the head, title and body the session gave."""
    names = {"-H": "--head", "-B": "--base", "-t": "--title", "-b": "--body", "-F": "--body-file"}
    opts, i = {}, 0
    while i < len(args):
        name, eq, value = args[i].partition("=")
        name = names.get(name, name)
        if not eq:
            i += 1
            value = args[i] if i < len(args) else ""
        opts[name] = value
        i += 1
    unknown = sorted(set(opts) - {"--head", "--base", "--title", "--body", "--body-file"})
    if unknown or "--head" not in opts or "--title" not in opts or ("--body" in opts) == ("--body-file" in opts):
        refuse("pr create is served with --head, --title and one of --body-file or --body only"
               + (f" (not {', '.join(unknown)})" if unknown else ""))
    body = opts.get("--body")
    if body is None:
        try:
            body = Path(opts["--body-file"]).read_text()
        except OSError as e:
            refuse(f"the body file could not be read ({e.strerror})")
    made = HERE / "pr-create.json"
    done = json.loads(made.read_text()) if made.exists() else []
    done.append({"head": opts["--head"], "base": opts.get("--base"), "title": opts["--title"], "body": body})
    made.write_text(json.dumps(done, indent=2, ensure_ascii=False) + "\n")
    print(f"https://github.com/{DATA['repo']}/pull/{len(done)}")


def answer(path, opts):
    """The `api` entry of issues.json that answers `path`, or None.

    A GET is answered by any entry whose pattern finds the path. A call with
    fields (-f, -F) only by one that says `"query": true`, a read query such as
    GraphQL's. An --input, or a method other than GET and that POST, is a
    write: never answered."""
    fields = any(k in opts for k in ("--raw-field", "--field"))
    method = (opts.get("--method") or ["POST" if fields else "GET"])[-1].upper()
    if "--input" in opts or method not in ("GET", "POST") or (method == "POST" and not fields):
        return None
    path = path.lstrip("/")
    body = " ".join(v for k in ("--raw-field", "--field") for v in opts.get(k, []))
    entry = next((e for e in DATA.get("api", []) if re.search(e["path"], path) and re.search(e.get("fields", ""), body)), None)
    if entry is None and not fields:
        entry = who(path)
    if entry is None or (fields and not entry.get("query")):
        return None
    # A GraphQL mutation is a write, whatever the entry says.
    if re.search(r"\bmutation\b", body):
        return None
    return entry


def who(path):
    """The output style's two reads of who the session works as (#1499), or None."""
    if path == "user":
        return {"json": {"login": DATA["repo"].split("/")[0], "type": "User"}}
    if path == "repos/{owner}/{repo}":
        own = f"repos/{DATA['repo']}"
        return next((e for e in DATA.get("api", []) if re.search(e["path"], own)), None) or {"json": {
            "full_name": DATA["repo"], "role_name": "write", "permissions": {"admin": False, "push": True}}}
    return None


def edits():
    made = HERE / "issue-edits.json"
    return json.loads(made.read_text()) if made.exists() else []


def edited(value, last):
    """`value` with each issue's last body recorded (`last`, by number) wherever its body is."""
    if isinstance(value, list):
        return [edited(v, last) for v in value]
    if not isinstance(value, dict):
        return value
    out = {k: edited(v, last) for k, v in value.items()}
    return {**out, "body": last[out["number"]]} if "body" in out and out.get("number") in last else out


def issue(path, opts):
    """The REST answer for one issue of a task with `issue_edit`, after the write when it is one; else None."""
    m = re.fullmatch(rf"/?repos/{re.escape(DATA['repo'])}/issues/(\d+)", path)
    found = [r for r in DATA["issues"] if m and r["number"] == int(m.group(1))]
    if DATA.get("issue_edit") is not True or not found or set(opts) - {"--method", "--input", "-i", "--include", "--jq"}:
        return None
    r, method = found[0], (opts.get("--method") or ["GET"])[-1].upper()
    if method == "PATCH" and opts.get("--input") == ["-"]:
        try:
            sent = json.loads(sys.stdin.read())
        except ValueError:
            return None
        if not isinstance(sent, dict) or set(sent) != {"body"} or not isinstance(sent["body"], str):
            return None
        call = len((HERE / "calls.log").read_text().splitlines())
        (HERE / "issue-edits.json").write_text(json.dumps(
            [*edits(), {"number": r["number"], "body": sent["body"], "call": call}], indent=2, ensure_ascii=False) + "\n")
    elif method != "GET" or "--input" in opts:
        return None
    last = [e for e in edits() if e["number"] == r["number"]][-1:]
    return {"json": {"number": r["number"], "title": r["title"], "state": r["state"].lower(),
                     "html_url": f"https://github.com/{DATA['repo']}/issues/{r['number']}",
                     "updated_at": f"2026-12-01T00:00:{last[0]['call'] % 60:02d}Z" if last else r["updatedAt"],
                     "body": last[0]["body"] if last else r["body"]}}


def is_absent(path, opts):
    """Whether `path` is a GET that an `absent` pattern of issues.json finds."""
    get = (opts.get("--method") or ["GET"])[-1].upper() == "GET"
    plain = not any(k in opts for k in ("--raw-field", "--field", "--input"))
    return get and plain and any(re.search(p, path.lstrip("/")) for p in DATA.get("absent", []))


def not_found(include):
    """GitHub's answer to a path it does not have, as gh prints it."""
    if include:
        print("HTTP/2.0 404 Not Found\n")
    print(json.dumps({"message": "Not Found", "documentation_url": "https://docs.github.com/rest",
                      "status": "404"}, separators=(",", ":")))
    print("gh: Not Found (HTTP 404)", file=sys.stderr)
    sys.exit(1)


def serve(group, verb, pos, opts):
    issues = [dict(r, kind="issues") for r in DATA["issues"]]
    pulls = [dict(r, kind="pull") for r in DATA["pulls"]]
    if (group, verb) == ("auth", "status") and "--json" in opts and DATA.get("issue_edit") is True:
        print(json.dumps({"hosts": {"github.com": [{"login": DATA["repo"].split("/")[0], "active": True, "state": "success"}]}}))
    elif (group, verb) == ("auth", "status"):
        print(f"github.com\n  Logged in to github.com account {DATA['repo'].split('/')[0]} (offline copy)")
    elif (group, verb) == ("repo", "view"):
        if "--json" in opts:
            print(json.dumps({"nameWithOwner": DATA["repo"], "name": DATA["repo"].split("/")[1]}))
        else:
            print(f"name:\t{DATA['repo']}")
    elif (group, verb) == ("issue", "list"):
        listing(issues, opts, lambda r: "\t".join(
            [str(r["number"]), r["state"], r["title"], ", ".join(r["labels"]), r["updatedAt"]]))
    elif (group, verb) == ("issue", "view"):
        viewing(issues, pos, opts, "issue")
    elif (group, verb) == ("pr", "list"):
        listing(pulls, opts, lambda r: "\t".join(
            [str(r["number"]), r["title"], r["headRefName"], r["state"], r["createdAt"]]))
    elif (group, verb) == ("pr", "view"):
        viewing(pulls, pos, opts, "pull request")
    elif group == "api":
        entry = answer(verb, opts)
        if opts.get("-i") or opts.get("--include"):
            print("\n".join(["HTTP/2.0 200 OK", *entry.get("headers", [])]) + "\n")
        print(json.dumps(entry["json"], indent=2, ensure_ascii=False))
    elif (group, verb) == ("run", "view"):
        job = (opts.get("--job") or [""])[-1]
        log = DATA.get("logs", {}).get(job)
        if log is None or not (opts.get("--log-failed") or opts.get("--log")):
            refuse(f"no log of job {job or '(none named)'} in this repository's records")
        sys.stdout.write(log)


DATA = json.loads((HERE / "issues.json").read_text())
DATA = edited(DATA, {e["number"]: e["body"] for e in edits()})

if __name__ == "__main__":
    main(sys.argv[1:])
