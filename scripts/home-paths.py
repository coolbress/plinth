#!/usr/bin/env python3
"""Does a pull request's title, description or commit message carry a home path? (#1396)

`ci / pr-title` in python-ci.yml fetches this at its own commit and runs it on
a public repository's pull request. GitLab's pr-title does not read for one
(docs/reference/gitlab-ci.md says why).

    home-paths.py <GET /pulls/N's answer> <GET /pulls/N/commits's answer, every page>

It prints verdict lines and exits 0 when nothing was found, 1 when a home path
was (MESSAGE_FILE, when set, gets "<what><TAB><next step>" for the check's one
annotation) and 2 when an answer could not be read. It names the place, never
the path: the log of a public repository is public too.
"""
import json
import os
import re
import sys

# A home folder with the account's name and a path below it. `~/` names no
# account and is what CONTRIBUTING.md says to write instead, so it passes.
# A Windows account name can hold a space, and JSON doubles its backslashes.
HOME_PATH = re.compile(r"(?<![\w.\-])(?:/(?:Users|home)/([^\s/\\`'\"<>()\[\]]+)/"
                       r"|[A-Za-z]:[\\/]{1,2}(?i:Users)[\\/]{1,2}([^\s/\\:*?`'\"<>|()\[\]](?:[^/\\:*?`'\"<>|\r\n]*[^\s/\\:*?`'\"<>|])?)[\\/])")
# Names in an example or on a CI machine, as FC-R01 in /plinth:floor-check
# records reads them (tests/pr-title-description-cases.sh compares the two).
NOT_A_PERSON = {"runner", "ubuntu", "linuxbrew", "public", "default", "user", "username", "you", "your-name", "name", "me", "shared", "$user", "${user}",
                "...", "…", "<you>", "<user>", "<name>"}
# At the plinth commit the workflow fetched this from (job.workflow_sha); main run by hand.
HOW = f"https://github.com/coolbress/plinth/blob/{(os.environ.get('PLINTH_SHA') or 'main')[:12]}/docs/reference/required-checks.md#ci--pr-title"


def home_path_lines(text):
    """The numbers of the lines that carry a home path."""
    out = []
    for i, line in enumerate((text or "").replace("\r\n", "\n").replace("\r", "\n").split("\n"), 1):
        for m in HOME_PATH.finditer(line):
            # A Windows name's first word: prose after an example name can run on to a later slash.
            name = m.group(1) or re.split(r"[\s,;]", m.group(2))[0]
            if name.casefold() not in NOT_A_PERSON and not name.startswith(("<", "$", "{", "%", "*", "…", "...")):
                out.append(i)
                break
    return out


def home_path_verdict(title, body, commits):
    """(the places, what failed, the next step); `commits` is (sha, message) pairs."""
    edit = ["the PR title"] if home_path_lines(title) else []
    places = list(edit)
    described = home_path_lines(body)
    if described:
        edit.append("the description")
        places += [f"the description, line {i}" for i in described]
    committed = [f"the message of commit {sha[:12]}, line {i}" for sha, message in commits for i in home_path_lines(message)]
    places += committed
    if not places:
        return [], "", ""
    more = f", and {len(places) - 1} more" if len(places) > 1 else ""
    failed = f"a home path with an account name is in {places[0]}{more}"
    if committed:
        step = ("a new commit does not remove it: put the change on a new branch with a reworded message,"
                " open a new pull request and close this one")
    else:
        step = f"edit {' and '.join(edit)}: write ~/... in place of the home folder"
    return places, failed, step


def documents(path):
    """Every JSON document in the file: `gh api --paginate` can print one array for each page."""
    with open(path, encoding="utf-8") as f:
        text = f.read().strip()
    out, at = [], 0
    while at < len(text):
        doc, end = json.JSONDecoder().raw_decode(text, at)
        out.append(doc)
        at = end + len(text[end:]) - len(text[end:].lstrip())
    return out


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: home-paths.py <GET /pulls/N's answer> <GET /pulls/N/commits's answer>")
    try:
        [pull] = documents(sys.argv[1])
        title, body, total = pull["title"], pull["body"], int(pull["commits"])
        commits = [(c["sha"], c["commit"]["message"]) for page in documents(sys.argv[2]) for c in page]
    except (OSError, ValueError, KeyError, TypeError) as e:
        print(f"GitHub's answer could not be read ({type(e).__name__})")
        sys.exit(2)
    places, failed, step = home_path_verdict(title, body, commits)
    if places:
        print(f"fail: PR home paths, {failed}")
        for place in places:
            print(f"a home path is in {place}")
        if os.environ.get("MESSAGE_FILE"):
            with open(os.environ["MESSAGE_FILE"], "w", encoding="utf-8") as f:
                f.write(f"{failed}\t{step}\n")
    elif len(commits) >= total:
        print(f"pass: PR home paths, none with an account name in the title, the description or {len(commits)} commit message(s)")
    # GitHub lists at most 250 of a pull request's commits.
    if len(commits) < total:
        print(f"not yet confirmed: no home path in every commit message. Why: GitHub listed {len(commits)} of {total} commits."
              f" What confirms it: reading the others with `git log` ({HOW}).")
    sys.exit(1 if places else 0)
