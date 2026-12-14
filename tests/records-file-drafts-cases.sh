#!/usr/bin/env bash
# #1109: the corrected line of a file that a `floor-check records` question is about, for two
# questions: a decisions-page line citing a reversed record (FC-R05), and a bare number under
# CHANGELOG.md's Unreleased (FC-R06). Shown on screen only: each run here is in a git checkout whose
# files, branches and commits are compared before and after. Offline.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "records-file-drafts-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
PYTHONDONTWRITEBYTECODE=1 python3 - "$root" "$work" <<'PY'
import json, os, shutil, subprocess, sys, time, unicodedata
from pathlib import Path
root, work = Path(sys.argv[1]), Path(sys.argv[2])
passed = failed = 0


def check(what, ok, got=""):
    global passed, failed
    passed, failed = passed + bool(ok), failed + (not ok)
    print(f"  {'PASS' if ok else 'FAIL'}  {what}" + ("" if ok else "\n        | " + str(got)[-1800:].replace("\n", "\n        | ")))


U, PAGE = "https://github.com/o/r", "docs/reference/decisions-in-force.md"
api = work / "api"
ENV = {**{k: v for k, v in os.environ.items() if not k.startswith("GIT_")}, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
       "RECORDS_CHECK_API_DIR": str(api), "FLOOR_CHECK_TODAY": "2026-12-01", "LOGNAME": "octo-user"}


def put(name, doc):
    (api / f"{name}.json").parent.mkdir(parents=True, exist_ok=True); (api / f"{name}.json").write_text(json.dumps(doc))


def page(field, nodes):
    return {"data": {"repository": {field: {"pageInfo": {"hasNextPage": False, "endCursor": None}, "nodes": nodes}}}}


def issue(n, body):
    return {"number": n, "url": f"{U}/issues/{n}", "state": "OPEN", "stateReason": None, "createdAt": "2026-09-01T00:00:00Z", "updatedAt": "2026-11-20T00:00:00Z",
            "closedAt": None, "title": f"t{n}", "authorAssociation": "OWNER", "body": body, "labels": {"totalCount": 0, "nodes": []}, "subIssues": {"totalCount": 0, "nodes": []}}


git = lambda tree, *a: subprocess.run(["git", "-C", tree, "-c", "user.name=t", "-c", "user.email=t@t.invalid", *a], env=ENV, capture_output=True, text=True, check=True).stdout
put("graphql/issues-1", page("issues", [issue(10, "## Decisions\n\n- 2026-09-01: A.\n- 2026-11-02: reversed by #11.\n"), issue(11, "B holds."),
                                       issue(12, "## Decisions\n\n- 2026-09-02: C.\n- 2026-11-03: reversed by #13.\n"), issue(13, "D holds."),
                                       issue(14, "## Decisions\n\n- 2026-09-03: E.\n- 2026-11-04: reversed by #15.\n"), issue(15, "F holds.")]))
put("graphql/pulls-1", page("pullRequests", [])); put("graphql/open-1", page("issues", [])); put("repos/o/r", {"private": False})
put("gh-auth-status", {"hosts": {"github.com": [{"login": "octo-dev", "active": True}]}})
runs = 0


def run(changelog="", decisions="", folder="w", *args, scripts=root / "scripts"):
    """The run's output in a checkout holding the two files, and whether the checkout, its refs and its commit stayed as they were."""
    global runs
    runs += 1
    tree = work / f"zq{runs}" / folder; (tree / PAGE).parent.mkdir(parents=True)
    (tree / "CHANGELOG.md").write_text(changelog or "# Changelog\n"); (tree / PAGE).write_text(f"# Decisions in force\n\n{decisions}")
    git(tree, "init", "-q", "-b", "main"); git(tree, "add", "."); git(tree, "commit", "-qm", "x"); git(tree, "tag", "v1.0.0")
    held = lambda: ({str(p.relative_to(tree)): p.read_bytes() for p in tree.rglob("*") if p.is_file() and ".git" not in p.parts},
                    git(tree, "status", "--porcelain", "--ignored"), git(tree, "for-each-ref"), git(tree, "worktree", "list"), git(tree, "rev-parse", "HEAD"))
    was = held(); cache = work / f"zq{runs}" / "cache"
    r = subprocess.run([sys.executable, scripts / "floor-check.py", "--root", tree, "--no-network", "--repo", "o/r", "--records", *args],
                       env={**ENV, "XDG_CACHE_HOME": str(cache)}, capture_output=True, text=True)
    now = held()
    changed = sum(was[0].get(k) != now[0].get(k) for k in {*was[0], *now[0]})
    branches = abs(len(now[2].splitlines()) - len(was[2].splitlines()))
    states = [p.read_text() for p in cache.rglob("*.json")]
    return r.stdout + r.stderr, (changed, branches, was == now), states


FIX = "## [Unreleased]\n\n- forms land (o/forms#106, #108)\n"
MADE = 'CHANGELOG.md line 5, if #108 is o/forms\'s: "- forms land (o/forms#106, o/forms#108)"'
out, left, states = run(f"# Changelog\n\n{FIX}", "- Keep A. 2026-10-01, #10\n")
check("both corrected lines are shown, each with its file, its line and the condition it holds under",
      "file drafts: 2 corrected lines, shown only: no file, branch or pull request is changed" in out and MADE in out
      and f'{PAGE} line 3, if its words still hold under #11: "- Keep A. 2026-11-02, #11"' in out, out)
check("files changed 0, branches created 0, and the checkout, its refs and its commit as they were", left == (0, 0, True), left)
check("no corrected line is in the state file, and none has an id to approve", states and not any("Keep A" in s or "forms" in s or '"drafts"' in s for s in states) and "line ready to add" not in out, states)

print("-- CHANGELOG.md")
for what, text, want in (
    ("a list wrapped over lines: the line that holds the number, its indent kept", "## [Unreleased]\n\n- forms (o/forms#106,\n  #108) land\n", 'line 6, if #108 is o/forms\'s: "  o/forms#108) land"'),
    ("a heading without brackets", "## Unreleased\n\n- forms land (o/forms#106, #108)\n", MADE),
):
    out, left, _ = run(f"# Changelog\n\n{text}"); check(what, want in out and left == (0, 0, True), out)
out, left, _ = run("# Changelog\n\n## [1.0.0] - 2026-01-01\n\n- forms land (o/forms#106, #108)\n")
check("a released section: asked about, never drafted", "changelog: [1.0.0] names #108" in out and "file drafts" not in out and left == (0, 0, True), out)
for what, head in (("a third-level heading", "### [1.0.1](https://x.example) (2026-01-01)"), ("an indented heading", " ## [1.0.1]"),
                   ("an underlined heading", "1.0.1\n-----"), ("a heading with words before the version", "### Release v1.0.1")):
    out, left, _ = run(f"# Changelog\n\n## [Unreleased]\n\n- x\n\n{head}\n\n- forms land (o/forms#106, #108)\n")
    check(f"a release under {what}: asked about, never drafted", "names #108" in out and "file drafts" not in out and left == (0, 0, True), out)
# A repository's name with no owner before a number (plinth's own 0.5.13, counted by hand 2026-11-25).
KNOWN = "\n## [1.0.0] - 2026-01-01\n\n- x (o/forms#1)\n"
out, left, _ = run(f"# Changelog\n\n## [Unreleased]\n\n- accepts it (forms #16 and #17, merged)\n{KNOWN}", "", "--all")
check("a name written with its owner elsewhere: its bare number is asked about", "changelog: [Unreleased] names #16 right after forms: is it o/forms#16?" in out, out)
check("... and the corrected line writes the whole reference once", 'if #16 is o/forms\'s' in out and '"- accepts it (o/forms#16 and' in out and "forms o/forms" not in out and left == (0, 0, True), out)
out, _, _ = run(f"# Changelog\n\n## [Unreleased]\n\n- x (forms\n  #16)\n{KNOWN}"); check("... wrapped over two lines: only the number's line is corrected", '"  o/forms#16)"' in out, out)
for what, text in (("a name the file never writes with its owner", "- x (other #16), see issue #17\n"), ("a longer name that ends in it", "- x (my-forms #16, x/forms.py #17)\n"),
                   ("the name with words before the number", "- x (forms, then #16)\n"),
                   ("the name and the number in two paragraphs", "- x forms\n\n#16 is another\n"), ("the name at a heading's end", "### Updated forms\n#16 is another\n"), ("inside a code fence", "```\nforms #16\n```\n")):
    out, _, _ = run(f"# Changelog\n\n## [Unreleased]\n\n{text}{KNOWN}"); check(f"{what}: not asked about", "right after" not in out and "no bare #N" in out, out)
for what, known in (("the audited repository's own name", "- x (o/r#1)\n"), ("a name two owners have", "- x (o/r#1, o/forms#1; x/forms#2)\n")):
    out, _, _ = run(f"# Changelog\n\n## [Unreleased]\n\n- x (r #16, then) and (forms #17)\n\n## [1.0.0] - 2026-01-01\n\n{known}")
    check(f"{what}: not asked about", "right after" not in out, out)
out, _, _ = run("# Changelog\n\n## [Unreleased]\n\n- x (r #16)\n\n## [1.0.0] - 2026-01-01\n\n- x (up/r#1)\n"); check("a fork's own name, written with the original's owner: not asked about", "right after" not in out, out)
sys.path.insert(0, str(root / "scripts"))
from floor_check import records   # noqa: E402
check("the audited repository not known: no name alone is read", records.bare_names("forms #16, o/forms#1", None) == ({}, None))
many = " ".join(f"o/n{i}#1" for i in range(2000)); start = time.monotonic(); names, _ = records.bare_names(many * 5, "o/r")
check("two thousand repositories' names are read in one pass", len(names) == 2000 and time.monotonic() - start < 2, time.monotonic() - start)
HIDDEN = "it holds a comment or a character the screen does not show"
out, _, _ = run("# Changelog\n\n## [Unreleased]\n\n<!--\n- forms land (o/forms#106, #108)\n-->\n")
check("a line inside a comment that starts above it: no draft, with why", f"no draft for CHANGELOG.md line 6: {HIDDEN}" in out, out)
out, _, _ = run("# Changelog\n\n## [Unreleased]\n\n- a\f b (o/forms#106,\f #108)\n")
check("a form feed, which ends a line for some programs only: no draft, with why", "no draft for CHANGELOG.md line" in out and "the line's number is not known" in out, out)
records.registry.emit = lambda *a, **k: None
tree = work / "both"; tree.mkdir(); (tree / "CHANGELOG.md").write_text("# Changelog\n\n## [Unreleased]\n\n- x (o/forms#1 and #2, #3) and #4\n\n## [1.0.0]\n\n- y (o/and#1)\n")
asked, _, got = records.check_changelog_records(tree, 9, "o/r")
check("a repository named by a word that joins a list: each number is asked about once, as the list's", (asked, [x["text"] for x in got]) == (3, ["- x (o/forms#1 and o/forms#2, o/forms#3) o/and#4"]), (asked, got))
tree = work / "unit"; tree.mkdir(); (tree / "CHANGELOG.md").write_text("# Changelog\n\n## [Unreleased]\n\n- x (o/f#1, #2, #3; o/g#4 and #2)\n\n## [1.0.0]\n\n- y (o/f#1, #9)\n")
got = records.check_changelog_records(tree)[2]
check("several numbers on one line are one corrected line, each with its own repository", [(x["text"], x["when"]) for x in got]
      == [("- x (o/f#1, o/f#2, o/f#3; o/g#4 and o/g#2)", "if #2 is o/f's, and #3 is o/f's, and #2 is o/g's")], got)
got = records.check_changelog_records(tree, 1)[2]
check("a number not asked about in this run is left as it is", [x["text"] for x in got] == ["- x (o/f#1, o/f#2, #3; o/g#4 and #2)"], got)

print("-- the decisions page")
for what, text, want in (
    ("the repository's own name stays, and another date in the line", "- Look again on 2027-05-25. 2026-10-01, o/r#10\n", '"- Look again on 2027-05-25. 2026-11-02, o/r#11"'),
    ("a citation with no date gets none", "- Keep A (#10).\n", '"- Keep A (#11)."'),
    ("a number in code, in a link or of another repository is left", "- Keep `#10` [#10](https://x.example/10) x/y#10. 2026-10-01, #10\n", '"- Keep `#10` [#10](https://x.example/10) x/y#10. 2026-11-02, #11"'),
    ("another citation's date before it is left", "- A. 2026-10-05, #11x; 2026-10-06, x/y#7; 2026-10-01, #10\n", '"- A. 2026-10-05, #11x; 2026-10-06, x/y#7; 2026-11-02, #11"'),
    ("the not-built marker is left", "- Keep A. 2026-10-01, #10 (decided; not built yet: #10)\n", '"- Keep A. 2026-11-02, #11 (decided; not built yet: #10)"'),
    ("two reversed records on one line are one corrected line", "- A. 2026-10-01, #10; C. 2026-10-02, #12\n", 'line 3, if its words still hold under #11 and #13: "- A. 2026-11-02, #11; C. 2026-11-03, #13"'),
    ("two records that share a date: no draft, with why", "- A. 2026-10-01, #10, #12\n", "which date goes with #10 alone is not told by the line"),
    ("a date that is not right before the citation: no draft, with why", "- A. 2026-10-01 (#10)\n", "which date goes with #10 alone is not told by the line"),
    ("the end of a comment that starts above: no draft, with why", "<!-- secret\nhidden words --> - Keep A. 2026-10-01, #10\n", f"no draft for {PAGE} line 4: {HIDDEN}"),
    ("a record named twice: no draft, with why", "- Keep A (#10). 2026-10-01, #10\n", f"no draft for {PAGE} line 3: it names #10 more than once"),
    ("a comment the screen does not show: no draft, with why", "- Keep A. <!-- x --> 2026-10-01, #10\n", f"no draft for {PAGE} line 3: it holds a comment or a character the screen does not show"),
    ("a hidden character: no draft, with why", "- Keep​ A. 2026-10-01, #10\n", f"no draft for {PAGE} line 3: it holds a comment or a character the screen does not show"),
):
    out, left, _ = run(decisions=text); check(what, want in out and left == (0, 0, True), out)
out, _, _ = run(decisions="- Keep A. 2026-11-02, #10\n"); check("a line the check does not ask about has no draft", "file drafts" not in out, out)

out, _, _ = run(f"# Changelog\n\n{FIX}- 2 (o/forms#1, #2)\n", "- A. 2026-10-01, #10\n- C. 2026-10-02, #12\n- E. 2026-10-03, #14\n")
check("only the questions this run shows have a corrected line", out.count("if its words still hold") == out.count("does the line still hold") == 2 and out.count("is o/forms's") == 1, out)

print("-- this machine's names")
NAMED = "it holds this machine's user, host, account or folder name"
for what, line, folder in (("an account gh holds", "octo-dev", "w"), ("this machine's user", "octo-user", "w"), ("the checkout's folder", "attic-box", "attic-box"),
                           ("the folder's name in Unicode's other spelling", unicodedata.normalize("NFC", "기록함"), unicodedata.normalize("NFD", "기록함"))):
    out, left, _ = run(f"# Changelog\n\n{FIX.replace('forms land', line)}", f"- {line} keeps A. 2026-10-01, #10\n", folder)
    check(f"a line holding {what}: no draft for either file, with why", "file drafts: no corrected lines" in out and out.count(NAMED) == 2 and left == (0, 0, True), out)
put("gh-auth-status", {"hosts": {}})
out, _, _ = run(f"# Changelog\n\n{FIX}"); check("gh's login not read: no draft, with why", "no draft for CHANGELOG.md line 5: the login gh uses" in out, out)
broken = work / "broken"; shutil.copytree(root / "scripts", broken); (broken / "records-write.py").write_text("raise SystemExit(3)\n")
out, _, _ = run(f"# Changelog\n\n{FIX}", scripts=broken); check("records-write.py gives no answer: said, and the question stays", "drafts: not made" in out and "names #108" in out and "-- " in out, out)
out, left, _ = run(f"# Changelog\n\n{FIX}", "", "w", "--host", "gitlab"); check("GitLab, where the records are not read: the question alone", "names #108" in out and "file drafts" not in out and left == (0, 0, True), out)
print(f"-- {passed} passed, {failed} failed")
sys.exit(failed > 0)
PY
