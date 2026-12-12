"""floor-check: Checks, ids and states (#1103): REGISTRY, emit() and the verdict helpers.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import os
import re

from . import core

# --- Checks, ids and states (#1103) -----------------------------------------
# Every check has an entry in REGISTRY: an opaque id (`FC-<area><nn>`, never
# reused; a retired id stays as an alias of the one that replaced it), what it
# needs to run, who acts on what it finds, and the states it can return. A
# check reports through emit(id, state, msg_key, values); the text and
# verdicts renderers turn the results into the lines this file printed before
# ids existed, byte for byte (tests/floor-check-golden.sh holds them).
# Every line the checker prints comes from a registered check: there is no
# way left to print a verdict without an id (tests/floor-check-golden.sh).
#
# The states, one to one with the verdicts printed:
#   pass PASS, fail FAIL, warn WARN, unknown SKIP (with a reason),
#   review INFO left to someone who can read it (with who), not_applicable N/A,
#   info INFO.
# Areas, one name per letter (#1103). The letter groups the checks; it does
# not define them: a check that moves area keeps its id, and its entry's
# `area` names where it is now.
#   A files    B agent    C project    D ci    E wall    F plinth    G machine    R records
AREAS = {"A": "files", "B": "agent", "C": "project", "D": "ci", "E": "wall", "F": "plinth", "G": "machine",
         "R": "records"}
STATES = ("pass", "fail", "warn", "unknown", "review", "not_applicable", "info")
SHOWN = {"pass": "PASS", "fail": "FAIL", "warn": "WARN", "unknown": "SKIP", "review": "INFO",
         "not_applicable": "N/A", "info": "INFO"}
HOSTS = ("github", "gitlab")
NEEDS = ("files", "git", "network", "gh", "admin", "machine")
HANDOFFS = ("agent", "person", "admin", "ci")
LIFECYCLES = ("experimental", "stable")
# Where a check's result is shown (#1103): in the report, only in the JSON
# (#1105), or only when the skill is asked for that view.
VIEWS = ("report", "json", "opt-in:machine", "opt-in:standards", "opt-in:all")
# The OSPS Baseline release an entry's `baseline` ids come from;
# tests/floor-check-registry.sh holds every id to that release's list.
OSPS_BASELINE = "v2026.08.28"
# Its assessment requirements by maturity level, in the checklist's order
# (https://baseline.openssf.org/versions/2026-08-28-checklist.md): the levels
# the standards view picks from (#1116). Level N's controls are those of
# levels 1 to N.
OSPS_LEVELS: dict[int, tuple[str, ...]] = {
    1: ("OSPS-AC-01.01", "OSPS-AC-02.01", "OSPS-AC-03.01", "OSPS-AC-03.02", "OSPS-BR-01.01", "OSPS-BR-01.03",
        "OSPS-BR-03.01", "OSPS-BR-03.02", "OSPS-BR-07.01", "OSPS-DO-01.01", "OSPS-DO-02.01", "OSPS-GV-02.01",
        "OSPS-GV-03.01", "OSPS-LE-02.01", "OSPS-LE-02.02", "OSPS-LE-03.01", "OSPS-LE-03.02", "OSPS-QA-01.01",
        "OSPS-QA-01.02", "OSPS-QA-02.01", "OSPS-QA-04.01", "OSPS-QA-05.01", "OSPS-QA-05.02", "OSPS-VM-02.01"),
    2: ("OSPS-AC-04.01", "OSPS-BR-02.01", "OSPS-BR-04.01", "OSPS-BR-05.01", "OSPS-BR-06.01", "OSPS-DO-06.01",
        "OSPS-DO-07.01", "OSPS-GV-01.01", "OSPS-GV-01.02", "OSPS-GV-03.02", "OSPS-LE-01.01", "OSPS-QA-03.01",
        "OSPS-QA-06.01", "OSPS-SA-01.01", "OSPS-SA-02.01", "OSPS-SA-03.01", "OSPS-VM-01.01", "OSPS-VM-03.01",
        "OSPS-VM-04.01"),
    3: ("OSPS-AC-04.02", "OSPS-BR-01.04", "OSPS-BR-02.02", "OSPS-BR-07.02", "OSPS-DO-03.01", "OSPS-DO-03.02",
        "OSPS-DO-04.01", "OSPS-DO-05.01", "OSPS-GV-04.01", "OSPS-QA-02.02", "OSPS-QA-04.02", "OSPS-QA-06.02",
        "OSPS-QA-06.03", "OSPS-QA-07.01", "OSPS-SA-03.02", "OSPS-VM-04.02", "OSPS-VM-05.01", "OSPS-VM-05.02",
        "OSPS-VM-05.03", "OSPS-VM-06.01", "OSPS-VM-06.02"),
}
# The controls a one-person project cannot meet by definition (#1116): the
# standards view prints them on one line, never as failures. plinth's agent
# reviewer is not a second person.
ONE_PERSON = {"OSPS-LE-01.01": "every commit's sign-off that its author may contribute it",
              "OSPS-QA-07.01": "a non-author's approval before a merge"}
DOCS = "skills/floor-check/reference.md"


# Classic scopes FC-G03 names beside `workflow` (#1107): what each lets the agent do (GitHub's scope table),
# and what /plinth:new-project uses it for. The messages are whole text, one per set held, so no value of
# this machine is spliced into them.
EXTRA_SCOPES = {"delete_repo": ("it can delete a repository it administers", "its rollback"),
                "admin:org": ("it can manage an organization, its teams and its members",
                              "reading an organization's plan")}
SCOPE_SETS = {"delete": ("delete_repo",), "org": ("admin:org",), "both": ("delete_repo", "admin:org")}


def _scope_messages() -> dict[str, str]:
    out = {}
    for k, held in SCOPE_SETS.items():
        what = "; ".join(f"`{s}`: {EXTRA_SCOPES[s][0]}" for s in held)
        names, csv = " and ".join(f"`{s}`" for s in held), ",".join(held)
        uses = " and ".join(f"`{s}` for {EXTRA_SCOPES[s][1]}" for s in held)
        them = "them" if len(held) > 1 else "it"
        out[f"bad_{k}"] = ("the agent's gh login ({login}) holds `workflow`: it can push a change to "
                           f"`.github/workflows/`, the checks included; it also holds {what}{{aside}}")
        out[f"held_{k}"] = f"the agent's gh login ({{login}}) holds {what}{{aside}}"
        out[f"drop_{k}"] = (f"  /plinth:new-project uses {uses}; the work after it does not use {names}: "
                            f"`gh auth refresh --remove-scopes {csv}` takes {them} off the login, "
                            f"`gh auth refresh --scopes {csv}` adds {them} back")
    return out


SCOPE_MESSAGES = _scope_messages()

def check(cid: str, name: str, *, states: tuple[str, ...], handoff: str, fix: str, docs: str,
          messages: dict[str, str], hosts: tuple[str, ...] = HOSTS, archetypes: tuple[str, ...] | None = None,
          needs: tuple[str, ...] = ("files",), lifecycle: str = "stable", aliases: tuple[str, ...] = (),
          unreached: dict[str, str] | None = None, area: str | None = None, not_keepable: str | None = None,
          baseline: tuple[str, ...] = (), view: str = "report", ci_visible: bool = True,
          view_why: str | None = None) -> dict:
    """One REGISTRY entry. `archetypes` None is every archetype; `unreached`
    names, for a declared state no fixture of tests/floor-check-cases.sh
    reaches, why not. `area` is the id's letter unless the check moved.
    `not_keepable` says why .plinth-adoption.yml may not keep this finding
    (#1112); every other entry is keepable. `baseline` names the OSPS
    Baseline controls (OSPS_BASELINE) the check reads. `view` other than
    `report` says why in `view_why`; `ci_visible` is whether `ci /
    floor-check` prints it."""
    area = area or cid[3]
    assert re.fullmatch(r"FC-[A-Z]\d\d", cid) and cid[3] in AREAS and area in AREAS, cid
    assert states and set(states) <= set(STATES), (cid, states)
    assert handoff in HANDOFFS and lifecycle in LIFECYCLES and set(hosts) <= set(HOSTS) and set(needs) <= set(NEEDS), cid
    # An experimental check has not earned a FAIL: it may only warn.
    assert lifecycle == "stable" or "fail" not in states, cid
    assert set(unreached or {}) <= set(states), cid
    assert view in VIEWS and (view == "report") == (view_why is None), cid
    return {"id": cid, "name": name, "area": area, "hosts": hosts, "archetypes": archetypes, "needs": needs,
            "lifecycle": lifecycle, "states": states, "handoff": handoff, "fix": fix, "docs": docs,
            "messages": messages, "aliases": aliases, "unreached": unreached or {},
            "keepable": not_keepable is None, "not_keepable": not_keepable, "baseline": baseline,
            "view": view, "ci_visible": ci_visible, "view_why": view_why}


def _registry(*entries: dict) -> dict[str, dict]:
    reg: dict[str, dict] = {}
    for e in entries:
        assert e["id"] not in reg, e["id"]
        reg[e["id"]] = e
    aliases = [a for e in entries for a in e["aliases"]]
    assert len(aliases) == len(set(aliases)) and not set(aliases) & set(reg), "an alias names one retired id"
    return reg


STATIC = f"{DOCS}#what-the-static-checks-read-and-what-they-do-not"
GITLAB_DOCS = f"{DOCS}#a-gitlab-checkout"
TWO_WAY = ("pass", "fail")


def _documents() -> tuple[dict, ...]:
    """Area A: the documents and issue templates a repository carries."""
    top = tuple(check(cid, f"{doc} present", states=TWO_WAY, handoff="agent", docs=STATIC,
                      fix=f"add a {doc} that says what it is for; /plinth:new-project renders one",
                      messages={"good": f"{doc} present", "bad": f"{doc} missing or empty"},
                      baseline=("OSPS-LE-03.01",) if doc == "LICENSE" else ())
                for cid, doc in (("FC-A01", "LICENSE"), ("FC-A02", "README.md"), ("FC-A03", "CHANGELOG.md"),
                                 ("FC-A04", "AGENTS.md")))
    return top + (
        check("FC-A05", "CONTRIBUTING.md present", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="add a CONTRIBUTING.md with the build and test commands and how a change lands",
              baseline=("OSPS-GV-03.01",),
              messages={"good": "CONTRIBUTING.md present", "bad": "CONTRIBUTING.md missing"}),
        check("FC-A06", "CONTRIBUTING.md says how to build and test", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="write the commands that build and test the project in CONTRIBUTING.md", baseline=("OSPS-DO-07.01",),
              messages={"good": "CONTRIBUTING.md says how to build and test",
                        "bad": "CONTRIBUTING.md has no build or test command"}),
        check("FC-A07", "CONTRIBUTING.md says how to land a change", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="say in CONTRIBUTING.md how a change lands: a pull request, its review and its merge",
              messages={"good": "CONTRIBUTING.md says how to land a change",
                        "bad": "CONTRIBUTING.md has no pull request flow"}),
        check("FC-A08", "CONTRIBUTING.md is not a stub", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="write CONTRIBUTING.md out: at least ten lines a contributor can follow",
              messages={"good": "CONTRIBUTING.md is not a stub ({lines} lines)",
                        "bad": "CONTRIBUTING.md looks like a stub ({lines} lines)"}),
        check("FC-A09", "SECURITY.md present or inherited", states=("pass", "fail", "unknown"), handoff="agent",
              docs=STATIC, needs=("files", "network"), baseline=("OSPS-VM-02.01",),
              fix="add a SECURITY.md that says how to report a vulnerability, or one in the owner's .github repository",
              messages={"local": "SECURITY.md present",
                        "inherited": "SECURITY.md inherited from the owner's .github repository",
                        "gitlab": "SECURITY.md missing: on GitLab nothing is inherited from an owner's .github repository",
                        "absent": "SECURITY.md neither local nor in the owner's .github repository",
                        "unread": "SECURITY.md not local; inheritance not verified (offline or API error)"}),
        check("FC-A10", "issue templates present or inherited", states=("pass", "fail", "unknown"), handoff="agent",
              docs=STATIC, hosts=("github",), needs=("files", "network"),
              fix="add issue forms under .github/ISSUE_TEMPLATE/ (bug, feature, task), or in the owner's .github repository",
              messages={"good": "issue templates found ({where}): {names}",
                        "bad": "no issue template ({where}): every issue arrives in whatever shape its writer chose",
                        "absent": "issue forms neither local nor in the owner's .github repository",
                        "unread": "issue forms not local; inheritance not verified (offline or API error)",
                        "content": "inherited forms not verified (content unreadable): {names}"}),
        check("FC-A11", "a local ISSUE_TEMPLATE replaces the owner's set", states=("info",), handoff="person",
              docs=STATIC, hosts=("github",), fix="",
              messages={"info": "a local ISSUE_TEMPLATE replaces the owner's shared set; GitHub does not merge them"}),
        check("FC-A12", "a Markdown issue template has a name", states=("pass", "warn"), handoff="agent",
              docs=STATIC, hosts=("github",), needs=("files", "network"),
              fix="give the template front matter with a `name:` value",
              messages={"good": "{name} has Markdown front matter with a name",
                        "bad": "{name} has no front matter `name:` with a value: GitHub does not offer it as a template"}),
        check("FC-A13", "an issue form has name, description and body", states=("pass", "fail", "warn"),
              handoff="agent", docs=STATIC, hosts=("github",), needs=("files", "network"),
              fix="add the missing top-level keys to the form",
              messages={"good": "{name} has name, description, body", "bad": "{name} lacks {keys}"}),
        check("FC-A14", "an issue form has no unquoted YAML alias", states=("pass", "fail", "warn"), handoff="agent",
              docs=STATIC, hosts=("github",), needs=("files", "network"),
              fix="quote the value that starts with * or &",
              messages={"good": "{name} has no unquoted YAML alias",
                        "bad": "{name} line {lines}: value starts with * or &"}),
        check("FC-A15", "an issue form labels its issues", states=("pass", "fail", "warn"), handoff="agent",
              docs=STATIC, hosts=("github",), needs=("files", "network"),
              fix="add `labels:` with the label the issue sorts under",
              messages={"good": "{name} labels its issues",
                        "bad": "{name} has no labels: those issues never sort in a list"}),
        check("FC-A16", "an issue form's body is a list", states=("pass", "warn"), handoff="agent", docs=STATIC,
              hosts=("github",), needs=("files", "network"),
              fix="make `body:` a list of form elements",
              messages={"good": "{name} body is a list",
                        "bad": "{name} body is not a list: GitHub rejects a form whose body is not a sequence"}),
        check("FC-A17", "at least one issue template GitHub can offer", states=TWO_WAY, handoff="agent", docs=STATIC,
              hosts=("github",), needs=("files", "network"),
              fix="fix one template so GitHub offers it: the per-file lines above say what each lacks",
              messages={"good": "at least one template GitHub can offer ({where})",
                        "bad": "no usable issue template ({where}): every file found is missing what GitHub needs to offer it"}),
        check("FC-A18", "Dependabot configured", states=("pass", "fail", "info"), handoff="agent", docs=STATIC,
              hosts=("github",),
              fix="add .github/dependabot.yml for the project's ecosystems and its GitHub Actions",
              messages={"good": ".github/dependabot.yml present", "bad": ".github/dependabot.yml missing: pins age silently",
                        "renovate": "no .github/dependabot.yml; a Renovate configuration is here ({file})"}),
        check("FC-A19", "Dependabot does not run on GitLab", states=("info",), handoff="person", docs=GITLAB_DOCS,
              hosts=("gitlab",), fix="",
              messages={"info": "Dependabot does not run on GitLab, so it has no alerts there to read: nothing "
                                "raises the plinth include or uv.lock's pins for you; `deps` scans uv.lock on each "
                                "merge request"}),
        check("FC-A20", "GitLab issue templates present", states=TWO_WAY, handoff="agent", docs=GITLAB_DOCS,
              hosts=("gitlab",), fix="add issue templates under .gitlab/issue_templates/",
              messages={"good": "issue templates found (.gitlab/issue_templates): {names}",
                        "bad": "no issue template under .gitlab/issue_templates/: every issue arrives in whatever "
                               "shape its writer chose"}),
        check("FC-A21", "GitLab merge request templates present", states=TWO_WAY, handoff="agent", docs=GITLAB_DOCS,
              hosts=("gitlab",), fix="add a merge request template under .gitlab/merge_request_templates/",
              messages={"good": "merge request templates found (.gitlab/merge_request_templates): {names}",
                        "bad": "no merge request template under .gitlab/merge_request_templates/: the squash commit "
                               "is made from whatever description the merge request has"}),
        check("FC-A22", "a GitLab issue template labels its issues", states=("pass", "warn"), handoff="agent",
              docs=GITLAB_DOCS, hosts=("gitlab",), fix="add a `/label ~name` line to the template",
              messages={"good": "{name} labels its issues",
                        "bad": "{name} has no `/label ~name` line: those issues never sort in a list"}),
        check("FC-A23", ".gitattributes present", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="add a .gitattributes; plinth-template's normalises line endings and folds lockfiles",
              messages={"good": ".gitattributes present", "bad": ".gitattributes missing"}),
        check("FC-A24", ".gitattributes normalises line endings", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="add `* text=auto` to .gitattributes",
              messages={"good": ".gitattributes normalises line endings (* text=auto)",
                        "bad": ".gitattributes does not normalise line endings"}),
        check("FC-A25", ".gitattributes folds uv.lock in diffs", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="add `uv.lock linguist-generated` to .gitattributes",
              messages={"good": ".gitattributes folds uv.lock in diffs (linguist-generated)",
                        "bad": "uv.lock is not marked linguist-generated: review reads machine-written lines"}),
        check("FC-A26", ".gitattributes needs no local git config", states=TWO_WAY, handoff="agent", docs=STATIC,
              fix="remove the diff=, merge= or filter= driver that only works with each user's local git config",
              messages={"good": ".gitattributes has no rule that needs local git config",
                        "bad": ".gitattributes rules need local git config: {rules}"}),
        check("FC-A27", "relative links in the Markdown documents resolve", states=TWO_WAY, handoff="agent",
              docs=STATIC, fix="point each broken link at a file that exists, or remove it",
              messages={"good": "relative links in {count} markdown files resolve", "bad": "{why}",
                        "none": "no markdown document found at all"}),
        check("FC-A28", "no dotenv file is tracked", states=("pass", "warn", "unknown", "info"), handoff="agent",
              docs=STATIC, needs=("files", "git"), baseline=("OSPS-BR-07.01",),
              not_keepable="a tracked secret reaches everyone who can read the repository, and stays in its history",
              fix="untrack the file and ignore it in .gitignore; rotate a value that was ever real",
              messages={"good": "no dotenv file is tracked ({count} tracked files read; names only, not contents or history)",
                        "goodread": "no tracked dotenv file holds a secret by these rules ({count} tracked files read; "
                                    "{modes} committed mode {files} read by content; not history)",
                        "bad": "tracked dotenv file: {file}",
                        "valued": "tracked dotenv file: {file}, with a value under {names}; the value is not shown",
                        "mode": "tracked {file}: read, and no value under a name that holds a secret (a key, token, "
                                "secret, password or credential, or a URL with a password in it)",
                        "unreadmode": "tracked {file} not verified: git could not give its content",
                        "unparsed": "  read, and not judged clean: {why}",
                        "untrack": "  git rm --cached -- {quoted}   (ignore it in .gitignore; a value that was ever "
                                   "real is rotated, not only untracked)",
                        "unread": "tracked dotenv files not verified (git could not list the tracked files of --root)"}),
        # Experimental reads (#1114): --experimental only, which ci / floor-check does not pass.
        check("FC-A29", "no secret-bearing file is tracked", states=("pass", "warn", "unknown", "info"), handoff="agent",
              docs=EXPERIMENTAL_DOCS, needs=("files", "git"), lifecycle="experimental", ci_visible=False,
              baseline=("OSPS-BR-07.01",),
              not_keepable="a tracked secret reaches everyone who can read the repository, and stays in its history",
              fix="untrack the file and ignore it in .gitignore; rotate a value that was ever real",
              messages={"good": "no secret-bearing file is tracked ({count} tracked files read by name; .npmrc and "
                                ".pypirc by content; test data under {dirs} left out)",
                        "bad": "tracked {file}: {rule}; the value is not shown",
                        "named": "tracked {file}: {rule} by its name; what it holds is not judged, so it is not "
                                 "called a secret",
                        "untrack": "  git rm --cached -- {quoted}   (ignore it in .gitignore; a value that was ever "
                                   "real is rotated, not only untracked)",
                        "unread": "secret-bearing files not verified: {why}"}),
        check("FC-A30", "no tracked notebook keeps its outputs", states=("pass", "warn", "unknown", "info"), handoff="agent",
              docs=EXPERIMENTAL_DOCS, needs=("files", "git"), lifecycle="experimental", ci_visible=False,
              fix="clear the outputs before committing (jupyter nbconvert --clear-output --inplace, or nbstripout)",
              messages={"good": "no tracked notebook keeps its outputs ({count} read)",
                        "bad": "{file}: {cells} {keep} their outputs, which can hold data, tokens or paths",
                        "clear": "  jupyter nbconvert --clear-output --inplace {quoted}",
                        "unread": "{file}: notebook outputs not verified ({why})"}),
        # What plinth and the template retired (#1450): an INFO per item still
        # carried, never counted; nothing is deleted. No line when none is.
        check("FC-A31", "no item plinth or the template retired is still carried", states=("info",),
              handoff="person", docs=STATIC, needs=("files", "git"),
              fix="do what the line says; the check deletes nothing",
              messages={"path": "{item} is still here: retired in {release} ({issue}); {action}",
                        "named": "{file}:{line} names {name}: retired in {release} ({issue}); {action}",
                        "more": "  and {count} more {lines} naming {name}",
                        "unread": "retired items not looked for: {why}"}),
        # The standards view's reads (#1114): run with --standards only.
        standards("FC-A32", "no executable or compiled code is tracked", states=("pass", "warn", "unknown"),
              handoff="agent", needs=("files", "git"), baseline=("OSPS-QA-05.01",),
              fix="remove the file from git and build it from source in CI or the release",
              messages={"good": "no tracked file is executable or compiled code ({count} read by their first bytes: "
                                "ELF, PE, Mach-O, Java class, WebAssembly; archives such as jar and whl not read; "
                                "test data under {dirs} left out)",
                        "bad": "tracked {file}: {kind}, which a review cannot read",
                        "unread": "executables among the tracked files not verified: {why}"}),
        standards("FC-A33", "SECURITY.md says how soon a report is answered", states=("pass", "warn", "unknown"),
              handoff="person", baseline=("OSPS-VM-01.01",),
              fix="say in SECURITY.md how soon a report is acknowledged, such as \"within 3 business days\"",
              messages={"good": "{file} says how soon a report is answered: {line}",
                        "bad": "{file} does not say how soon a report is answered (no line with a response and a "
                               "span of time, such as \"acknowledged within 3 business days\")",
                        "unread": "{file}: response time not verified (not UTF-8 text)"}),
    )


AGENT_DOCS = f"{DOCS}#what-the-static-checks-read-and-what-they-do-not"
# What .claude/settings.json's permissions.deny is read for, one check each:
# (id, what, hosts). The rules that match each are check_agent_settings'.
AGENT_DENIES = (
    ("FC-B04", "rm -rf", HOSTS), ("FC-B05", "gh auth token", ("github",)), ("FC-B06", ".env reads", HOSTS),
    ("FC-B07", "`. ./.env`", HOSTS), ("FC-B08", "`source .env`", HOSTS), ("FC-B09", "`cat .env`", HOSTS),
    ("FC-B10", "`grep KEY .env`", HOSTS), ("FC-B11", "gh config reads", ("github",)),
    ("FC-B12", "glab auth status --show-token", ("gitlab",)), ("FC-B13", "glab auth status -t", ("gitlab",)),
    ("FC-B14", "glab config get token", ("gitlab",)), ("FC-B15", "glab config reads", ("gitlab",)),
)


def _agent() -> tuple[dict, ...]:
    """Area B: what the repository's agent settings stop an agent doing."""
    return (
        check("FC-B01", ".claude/settings.json present", states=TWO_WAY, handoff="agent", docs=AGENT_DOCS,
              fix="add .claude/settings.json with plinth-template's permissions.deny",
              messages={"good": ".claude/settings.json present", "bad": ".claude/settings.json missing"}),
        check("FC-B02", ".claude/settings.json is valid JSON", states=("fail",), handoff="agent", docs=AGENT_DOCS,
              fix="make .claude/settings.json valid JSON",
              messages={"bad": ".claude/settings.json is not valid JSON"}),
        check("FC-B03", ".claude/settings.json denies force push", states=("pass", "fail", "warn", "info"),
              handoff="agent", docs=AGENT_DOCS,
              fix="add plinth-template's force-push rules to permissions.deny; /plinth:template-update brings them",
              messages={"good": ".claude/settings.json denies force push: {denied}",
                        "bad": ".claude/settings.json does not deny force push",
                        "partly": ".claude/settings.json denies force push only as {denied}; not {missing}",
                        "add": "  add to permissions.deny: {rules}   (plinth-template's rules; an existing project "
                               "gets them from /plinth:template-update)"}),
        *(check(cid, f".claude/settings.json denies {what}", states=TWO_WAY, handoff="agent", docs=AGENT_DOCS,
                hosts=hosts, fix=f"add a permissions.deny rule that stops {what}",
                messages={"good": f".claude/settings.json denies {what}",
                          "bad": f".claude/settings.json does not deny {what}"})
          for cid, what, hosts in AGENT_DENIES),
        # Experimental reads (#1120): --experimental only, which ci / floor-check does not pass.
        check("FC-B16", "the committed Claude Code settings start, send or allow nothing unasked",
              states=("pass", "warn", "unknown"), handoff="agent", docs=EXPERIMENTAL_DOCS, needs=("files", "git"),
              lifecycle="experimental", ci_visible=False,
              fix="take the key out of the committed .claude/settings.json (or the skill's allowed-tools); a person "
                  "who wants it sets it in their own settings",
              messages={"good": "the committed Claude Code settings start, send or allow nothing unasked ({read})",
                        "bad": ".claude {what}: {why}",
                        "unread": "the committed Claude Code settings not verified: {why}"}),
        check("FC-B17", ".claude is a directory, not a link", states=("pass", "warn"), handoff="agent",
              docs=EXPERIMENTAL_DOCS, lifecycle="experimental", ci_visible=False,
              fix="replace the .claude link with a directory in the repository",
              messages={"good": ".claude is a directory, not a link",
                        "bad": ".claude is a symbolic link to {to}: Claude Code reads its settings, hooks and skills "
                               "from wherever it points"}),
        check("FC-B18", "no committed editor task runs when the folder opens", states=("pass", "warn", "unknown"),
              handoff="agent", docs=EXPERIMENTAL_DOCS, needs=("files", "git"), lifecycle="experimental",
              ci_visible=False,
              fix="take runOn: folderOpen out of the task, and task.allowAutomaticTasks out of the settings",
              messages={"good": "no committed editor task runs when the folder opens ({files} read)",
                        "bad": "{file}: {what}: VS Code runs it each time the folder opens, once the folder is trusted",
                        "unread": "{file}: not read (not JSON with comments, or git could not list the tracked files)"}),
        check("FC-B19", "no instruction file holds a hidden or bidirectional character",
              states=("pass", "warn", "unknown"), handoff="agent", docs=EXPERIMENTAL_DOCS, needs=("files", "git"),
              lifecycle="experimental", ci_visible=False,
              fix="remove the character; read the line in an editor that shows invisible characters first",
              messages={"good": "no instruction file holds a hidden or bidirectional character ({count} read)",
                        "bad": "{file} line {line}: {chars}, which a reader does not see and a model reads",
                        "unread": "hidden characters in the instruction files not verified: {why}"}),
        check("FC-B20", "the checkout's git config runs no program of its own", states=("pass", "warn", "unknown"),
              handoff="person", docs=EXPERIMENTAL_DOCS, needs=("files", "git"), lifecycle="experimental", ci_visible=False,
              fix="remove the key with git config --local --unset <key>, unless you set it yourself",
              messages={"good": "the checkout's git config (--local) runs no program of its own",
                        "bad": "the checkout's git config {key}: {why}; its value is not shown",
                        "unread": "the checkout's git config not verified: {why}"}),
        # #1107: a tracked .mcp.json reaches everyone who can read the repository; moving the value to
        # ${VAR}, with the old value revoked, removes the risk. Experimental, --experimental only.
        check("FC-B21", "the tracked .mcp.json holds no secret in plain text", states=("warn", "unknown", "info"),
              handoff="person", docs=EXPERIMENTAL_DOCS, needs=("files", "git"), lifecycle="experimental",
              ci_visible=False, fix="revoke the value at its issuer, then write ${VAR} in its place",
              not_keepable="a tracked secret reaches everyone who can read the repository, and stays in its history",
              messages={"bad": ".mcp.json: MCP server {server}, {where} {key} holds a value in plain text, not a "
                               "${{VAR}} reference, and everyone who can read the repository reads it; the value is "
                               "not shown",
                        "hint": "  revoke the value at its issuer first (it stays in the history), then write ${{VAR}} "
                                "in its place and set the variable outside the repository",
                        "none": "the tracked .mcp.json holds no secret in plain text; best effort: a key whose name does "
                                "not say token, secret, key, password or auth, arguments and URLs are not read",
                        "unread": ".mcp.json not verified: it could not be read as JSON"}),
    )


PROJECT_DOCS = f"{DOCS}#what-the-static-checks-read-and-what-they-do-not"
# The archetypes come from the constants the run reads, never a list written
# here: the template owns the vocabulary (tests/archetype-single-source.sh).
SERVICES = core.CONDITIONAL_ARCHETYPES
RELEASING = tuple(core.RELEASES)
RENDER_FIX = "the fix line under this item says what to set"


def _project() -> tuple[dict, ...]:
    """Area C: the project --project points at, by its archetype."""
    two = ("pass", "fail")
    return (
        check("FC-C01", "pyproject.toml present", states=("pass", "fail", "unknown"), handoff="agent", docs=PROJECT_DOCS,
              fix="add a pyproject.toml, or run again with --project=<the directory that has one>",
              baseline=("OSPS-QA-02.01",),
              messages={"good": "pyproject.toml present", "bad": "pyproject.toml missing",
                        "found": "pyproject.toml missing here; found {one}/pyproject.toml: run again with {flag}",
                        "below": "pyproject.toml not read here: several projects below the root, in {dirs}; run "
                                 "again with --project=<one of them>"}),
        check("FC-C02", "uv.lock committed", states=("pass", "fail", "unknown"), handoff="agent", docs=PROJECT_DOCS,
              fix="run `uv lock` and commit uv.lock",
              messages={"good": "uv.lock committed", "bad": "uv.lock missing: CI runs `uv sync --locked`",
                        "found": "uv.lock missing here; found {one}/uv.lock: run again with {flag}",
                        "below": "{one}/uv.lock missing: CI runs `uv sync --locked`",
                        "several": "uv.lock not read here: several projects below the root, in {dirs}; run again "
                                   "with --project=<one of them>"}),
        check("FC-C03", "the archetype is known", states=("unknown", "info"), handoff="person", docs=PROJECT_DOCS,
              fix="pass --archetype, or keep .copier-answers.yml",
              messages={"none": "no archetype (no .copier-answers.yml, no --archetype); conditional items skipped",
                        "plain": "archetype {archetype}: no container image, .env.example or JSON logs required",
                        "claude": "archetype {archetype}: no container image or JSON logs required; .env.example "
                                  "required, naming ANTHROPIC_API_KEY (calls_claude: true)",
                        "service": "archetype {archetype}: container image, .env.example and JSON logs required{render}"}),
        check("FC-C04", "read as a JavaScript or TypeScript project", states=("info",), handoff="person",
              docs=PROJECT_DOCS, hosts=("github",), fix="",
              messages={"info": "read as a JavaScript or TypeScript project (package.json here, no pyproject.toml): "
                                "plinth has no checks for its language, so no lint, typecheck, test or build check; "
                                "the checks that do not depend on the language still apply: the documents, "
                                ".claude/settings.json, .gitattributes, Dependabot, tracked .env files, action pins "
                                "and, with a repository name, the ruleset, push protection and CodeQL"}),
        check("FC-C05", "the Python items do not apply to a JavaScript project", states=("not_applicable",),
              handoff="person", docs=PROJECT_DOCS, hosts=("github",), fix="",
              messages={"pyproject": "pyproject.toml does not apply: it describes a Python project, and this one is "
                                     "described by package.json",
                        "uvlock": "uv.lock does not apply: it is the lockfile of uv, Python's package manager; "
                                  "this project's own lockfile is not checked",
                        "service": "the container image, .env.example and JSON logs items: does not apply: they "
                                   "belong to plinth's Python archetypes, which check a Python image and Python source"}),
        check("FC-C06", "a Bun lockfile is not the only lockfile", states=("info",), handoff="agent",
              docs=PROJECT_DOCS, hosts=("github",), fix="commit an npm, yarn or pnpm lockfile beside it",
              messages={"info": "{name} is the only lockfile here: GitHub's dependency review does not read it, "
                                "so a vulnerable dependency is not reported before a merge"}),
        check("FC-C30", "the packaging items do not apply without Python packaging metadata",
              states=("info", "not_applicable"), handoff="person", docs=PROJECT_DOCS, fix="",
              messages={"none": "no Python packaging metadata found (no pyproject.toml, setup.py, setup.cfg or "
                                "requirements*.txt here){py}: the packaging items do not apply; the documents, the "
                                "agent settings, the ci job, the wall and the machine are read as for any repository",
                        "lint": "  Python test or lint configuration found ({found}): the test and lint items "
                                "still apply, and the ci job's call to {workflow}, which runs them, is judged as "
                                "before",
                        "nolint": "  no Python test or lint configuration found (a pytest, ruff, mypy or pyright "
                                  "configuration, or a CI step that runs one); the ci job is judged as before",
                        "pyproject": "pyproject.toml does not apply: no Python packaging metadata is here, so there "
                                     "is no package for it to describe",
                        "uvlock": "uv.lock does not apply: it locks a package's dependencies, and no Python "
                                  "packaging metadata is here",
                        "archetype": "the archetype's items (container image, .env.example, JSON logs, release "
                                     "workflow) do not apply: they belong to plinth's Python archetypes, each of "
                                     "which builds a package"}),
        check("FC-C07", "MODEL_CARD.md present", states=("pass", "warn", "info"), handoff="agent", docs=PROJECT_DOCS,
              archetypes=("data-ml",), fix="copier update, which adds MODEL_CARD.md with the training run",
              messages={"good": "MODEL_CARD.md present",
                        "bad": "MODEL_CARD.md missing: a release publishes the model without saying what it was trained on",
                        "update": "  plinth-template {since} adds it with the training run: copier update"}),
        check("FC-C08", "the release workflow present", states=("pass", "warn", "info"), handoff="agent",
              docs=PROJECT_DOCS, archetypes=RELEASING,
              fix="copier update, then follow docs/how-to/publish-a-release.md",
              messages={"good": "{workflow} present",
                        "bad": "{workflow} missing: a version tag does not publish {what}",
                        "update": "  plinth-template {since} adds it, with its steps in docs/how-to/publish-a-release.md: "
                                  "copier update, then follow that page",
                        "gitlab": "{workflow} not required: on GitLab the template renders no release workflow"}),
        check("FC-C09", "the release workflow runs on a pushed tag only", states=("pass", "warn"), handoff="agent",
              docs=PROJECT_DOCS, hosts=("github",), archetypes=RELEASING,
              fix="make `on:` a push of tags and nothing else",
              messages={"good": "{workflow} runs on a pushed tag only",
                        "bad": "{workflow} is not read as tag-only (first line not read: {seen}): "
                               "a branch push or a pull request could publish"}),
        check("FC-C10", "the release workflow reads no stored secret", states=("pass", "warn"), handoff="agent",
              docs=PROJECT_DOCS, hosts=("github",), archetypes=RELEASING,
              fix="publish with the run's own token or Trusted Publishing, and delete the stored secret",
              messages={"good": "{workflow} reads no stored secret",
                        "bad": "{workflow} reads a stored secret ({secrets}): {instead}, and a stored token can be "
                               "copied and used from anywhere"}),
        check("FC-C11", "the release uploads no pickle", states=("pass", "warn", "unknown"), handoff="agent",
              docs=PROJECT_DOCS, hosts=("github",), archetypes=("data-ml",),
              fix="save the model with skops, safetensors or ONNX",
              messages={"good": "{workflow} uploads no pickle (ASSETS: {assets})",
                        "bad": "{workflow} uploads a pickle ({pickles}): loading one runs whatever code it holds; "
                               "save the model with skops, safetensors or ONNX",
                        "none": "{workflow}: no ASSETS line this checker reads; uploaded files not verified",
                        "form": "{workflow}: ASSETS is not a one-line list of file names this checker reads "
                                "(ASSETS: {assets}); uploaded files not verified"}),
        check("FC-C12", "render.yaml present", states=("pass", "fail", "info"), handoff="agent", docs=PROJECT_DOCS,
              archetypes=("web", "dashboard"), fix="git restore --source=origin/main -- render.yaml",
              messages={"good": "render.yaml present",
                        "bad": "render.yaml missing: the web archetype deploys from it, after the checks pass",
                        "dashboard": "render.yaml missing: a dashboard with hosting: render deploys from it, "
                                     "after the checks pass",
                        "restore": "  restore it from the default branch: git restore --source=origin/main -- render.yaml"}),
        check("FC-C13", "render.yaml is read", states=("unknown",), handoff="person", docs=PROJECT_DOCS,
              fix="write render.yaml in the block form plinth-template's is in",
              messages={"form": "render.yaml not read ({why}, a form this checker does not read): "
                                "health check, deploy trigger, database plan and secret values not verified",
                        "mapping": "render.yaml not read (it is not a mapping): "
                                   "health check, deploy trigger, database plan and secret values not verified",
                        "layout": "render.yaml not read (its {keys} layout is not one this checker reads): "
                                  "health check, deploy trigger, database plan and secret values not verified"}),
        check("FC-C14", "a Render web service has a health check", states=("pass", "warn", "info"), handoff="agent",
              docs=PROJECT_DOCS, fix=RENDER_FIX,
              messages={"good": "render.yaml: web service {svc} has a health check (healthCheckPath: {path})",
                        "bad": "render.yaml: web service {svc} has no healthCheckPath: Render sends traffic to a "
                               "new deploy without asking it whether it started",
                        "add": "  add healthCheckPath: /healthz to the service (the template's route that answers "
                               "without touching the database)",
                        "none": "render.yaml declares no web service: health check and deploy trigger not read"}),
        check("FC-C15", "a Render web service deploys after the checks pass", states=("pass", "warn", "info"),
              handoff="agent", docs=PROJECT_DOCS, fix=RENDER_FIX,
              messages={"good": "render.yaml: web service {svc} deploys only after the checks pass "
                                "(autoDeployTrigger: checksPass)",
                        "bad": "render.yaml: web service {svc} deploys without waiting for the checks ({said})",
                        "add": "  set autoDeployTrigger: checksPass on the service"}),
        check("FC-C16", "a Render database is on a paid plan", states=("pass", "warn", "info"), handoff="person",
              docs=PROJECT_DOCS, fix=RENDER_FIX,
              messages={"good": "render.yaml: database {db} is on a paid plan ({plan})",
                        "bad": "render.yaml: database {db} {said}: Render deletes a free Postgres after 30 days, "
                               "and it has no backups",
                        "add": "  set plan: to a paid one, as the template's plan: 0.1c-256mb (about US $6 a month)"}),
        check("FC-C17", "no secret-named Render variable carries a literal value", states=("pass", "warn", "info"),
              handoff="agent", docs=PROJECT_DOCS, fix=RENDER_FIX, baseline=("OSPS-BR-07.01",),
              not_keepable="a literal secret reaches everyone who can read the repository, and stays in its history",
              messages={"good": "render.yaml: no secret-named envVars entry carries a literal value",
                        "bad": "render.yaml: secret-named envVars set with a literal value ({keys}): "
                               "the value sits in the repository and in every clone of it",
                        "add": "  set each with sync: false (typed in Render's dashboard), generateValue: true or "
                               "fromDatabase instead, then change the exposed value where it is used",
                        "none": "render.yaml declares no envVars entries: secret values not read"}),
        check("FC-C18", "a web app hosted elsewhere", states=("info",), handoff="person", docs=PROJECT_DOCS,
              archetypes=("web",), fix="",
              messages={"info": "render.yaml not required: hosting is elsewhere ({place}), and only Render reads that file",
                        "self": "not checked by plinth: on {place}, HTTPS, backups and keeping the app's and the "
                                "database's ports closed are a person's to set up"}),
        check("FC-C19", "Dockerfile present", states=two, handoff="agent", docs=PROJECT_DOCS, archetypes=SERVICES,
              fix="add a Dockerfile; plinth-template's builds from uv.lock as a non-root user",
              messages={"good": "Dockerfile present", "bad": "Dockerfile missing"}),
        check("FC-C20", "every base image is pinned by digest", states=two, handoff="agent", docs=PROJECT_DOCS,
              archetypes=SERVICES, fix="pin each FROM image as name@sha256:<digest>",
              messages={"good": "every base image is pinned by digest",
                        "bad": "base images not pinned by digest: {unpinned}"}),
        check("FC-C21", "the image does not run as root", states=two, handoff="agent", docs=PROJECT_DOCS,
              archetypes=SERVICES, fix="end the Dockerfile with a USER that is not root",
              messages={"good": "the image does not run as root",
                        "bad": "the image runs as root (no USER, or the last USER is root)"}),
        check("FC-C22", "the image installs from the lockfile", states=two, handoff="agent", docs=PROJECT_DOCS,
              archetypes=SERVICES, fix="install with `uv sync --locked` in the Dockerfile",
              messages={"good": "the image installs from the lockfile (uv sync --locked)",
                        "bad": "the image does not use `uv sync --locked`: it can drift from the repository"}),
        check("FC-C23", "the image's CMD runs the package", states=two, handoff="agent", docs=PROJECT_DOCS,
              archetypes=SERVICES, fix="make CMD [\"python\", \"-m\", \"<package>\"] with src/<package>/__main__.py",
              messages={"good": "CMD runs python -m {pkg} and src/{pkg}/__main__.py exists",
                        "bad": "CMD {parts} does not run an existing module python -m {pkg}"}),
        check("FC-C24", ".dockerignore present", states=two, handoff="agent", docs=PROJECT_DOCS, archetypes=SERVICES,
              fix="add a .dockerignore that leaves out .git, .env and .venv",
              messages={"good": ".dockerignore present", "bad": ".dockerignore missing"}),
        check("FC-C25", ".dockerignore keeps .git, .env and .venv out", states=two, handoff="agent",
              docs=PROJECT_DOCS, archetypes=SERVICES, fix="add the missing names to .dockerignore",
              messages={"good": ".dockerignore keeps .git, .env, .venv out of the image",
                        "bad": ".dockerignore lacks {missing}: they ship inside the image"}),
        check("FC-C26", "the service logs JSON", states=("pass", "warn", "unknown", "info"), handoff="agent",
              docs=PROJECT_DOCS, archetypes=SERVICES,
              fix="give the root logger a handler whose formatter writes one JSON object per record",
              messages={"good": "JSON logs: static hint in {rel} ({label}); a hint in the source, not proof of what "
                                "the process prints",
                        "nosrc": "JSON logs not verified: no Python file under src/",
                        "unknown": "JSON logs not verified: {files} set up logging in a way this checker does not "
                                   "recognise (known: a logging.Formatter with json.dumps, structlog JSONRenderer, "
                                   "python-json-logger, loguru serialize=True)",
                        "bad": "JSON logs: no logging found under src/ (entry point {entry}): a container's "
                               "plain-text output is collected as unparsed lines",
                        "add": "  in {entry}, give the root logger a StreamHandler(sys.stdout) whose logging.Formatter "
                               "returns json.dumps(...) per record"}),
        check("FC-C27", ".env.example present", states=two, handoff="agent", docs=PROJECT_DOCS, archetypes=SERVICES,
              fix="add a .env.example naming each variable the code reads, with no real value",
              messages={"good": ".env.example present", "bad": ".env.example missing"}),
        check("FC-C28", ".env.example documents every variable the code reads", states=two, handoff="agent",
              docs=PROJECT_DOCS, archetypes=SERVICES, fix="add the missing names to .env.example",
              messages={"good": ".env.example documents every variable the code reads",
                        "bad": ".env.example is missing variables the code reads: {missing}"}),
        check("FC-C29", "the licence is one the Open Source Initiative approves",
              states=("pass", "warn", "unknown", "not_applicable"), handoff="person", docs=EXPERIMENTAL_DOCS,
              hosts=("github",), needs=("network",), lifecycle="experimental", ci_visible=False,
              baseline=("OSPS-LE-02.01", "OSPS-LE-02.02"),
              fix="license the project under an OSI-approved licence, such as MIT or Apache-2.0",
              messages={"good": "the licence GitHub reports, {spdx}, is OSI-approved (list read {listed})",
                        "bad": "the licence GitHub reports, {spdx}, is not on the OSI-approved list (read {listed}): "
                               "it is not an open-source licence in the OSI's sense",
                        "private": "a private repository: an OSI licence is not asked of it (the door recommends a "
                                   "proprietary notice there, #995)",
                        "unread": "the licence's SPDX id not verified: {why}"}),
        standards("FC-C31", "release.yml signs what it publishes", states=("pass", "warn", "unknown", "not_applicable"),
              handoff="agent", hosts=("github",), needs=("files", "network"), baseline=("OSPS-BR-06.01",),
              fix="add an attestation step (actions/attest) after the build, or set attestations: true on "
                  "pypa/gh-action-pypi-publish with Trusted Publishing",
              messages={"good": "{workflow} signs what it publishes: {step}",
                        "bad": "{workflow} has no step that signs what it publishes (actions/attest, "
                               "actions/attest-build-provenance, the SLSA generator, or pypa/gh-action-pypi-publish "
                               "with attestations: true and Trusted Publishing)",
                        "pypi": "{workflow}: pypa/gh-action-pypi-publish does not set attestations: true, and whether "
                                "it signs depends on its version (v1.11.0 or later) and on Trusted Publishing: "
                                "release provenance not verified",
                        "pypi_unread": "{workflow}: pypa/gh-action-pypi-publish's with: is in a form this checker does "
                                       "not read (a flow mapping, an alias, a line that is no key: value), so whether "
                                       "it signs is not read: release provenance not verified",
                        "conditional": "{workflow}: its signing step runs under an if: this checker does not "
                                       "judge, or under plinth-template's guard with the repository not read, so "
                                       "whether a release is signed is not read: release provenance not verified",
                        "guard_org": "{workflow}: its signing step runs on this private repository an "
                                     "organization owns, where GitHub signs only on GitHub Enterprise Cloud, which "
                                     "is not read here: release provenance not verified",
                        "form": "{workflow}: its jobs or steps are in a form this checker does not read (a flow "
                                "mapping or list): release provenance not verified",
                        "other": "the {archetype} archetype publishes no release: release provenance does not apply",
                        "unread": "{workflow}: release provenance not verified (not UTF-8 text)"}),
    )


CI_DOCS = f"{DOCS}#what-the-static-checks-read-and-what-they-do-not"
EXPERIMENTAL_DOCS = f"{DOCS}#experimental-reads"
STANDARDS_DOCS = f"{DOCS}#the-standards-views-reads"


def standards(cid: str, name: str, **kw) -> dict:
    """A read only the standards view prints (#1114): experimental, run with --standards alone."""
    return check(cid, name, docs=STANDARDS_DOCS, lifecycle="experimental", ci_visible=False, view="opt-in:standards",
                 view_why="--standards runs it, for the standards view (#1116); the default report and "
                          "ci / floor-check do not", **kw)


def _ci() -> tuple[dict, ...]:
    """Area D: the ci job, what it calls and passes, and the pins in the workflows."""
    gh = ("github",)
    caller_fix = "make the `ci` job call coolbress/plinth's python-ci.yml at a full commit SHA, as the template renders it"
    return (
        check("FC-D01", "every action is pinned to a commit", states=("pass", "warn", "unknown", "info"),
              handoff="agent", docs=CI_DOCS, hosts=gh,
              fix="pin each uses: to a full commit SHA, with the old ref as its comment",
              messages={"good": "every action in {count} workflow file{s} is pinned to a commit ({total} uses)",
                        "none": "no workflow file under .github/workflows: no action pin to check",
                        "bad": "{rel}: not pinned to a full commit SHA: {lines}",
                        "docker": "  {value}: pin the image by digest (docker://image@sha256:<digest>)",
                        "sha": "  gh api {path} --jq .sha   (then pin the uses: to that SHA, the old ref as its comment)",
                        "form": "  {value}: write it as owner/repo@<full commit SHA>",
                        "unread": "{rel}: action pins not verified: line {lines} mentions uses in a form this "
                                  "checker does not read"}),
        check("FC-D02", "the ci job calls plinth's python-ci.yml at a commit",
              states=("pass", "fail", "unknown", "info", "not_applicable"), handoff="agent", docs=CI_DOCS, hosts=gh,
              needs=("files", "network"), fix=caller_fix,
              messages={"repo": "the ci job on the default branch not verified: repos/{repo} could not be read",
                        "nofile": "no {rel} on the default branch of {repo}: no `ci` job calls {workflow}",
                        "notfile": "the ci job on the default branch not verified (the API did not return {rel} as a file)",
                        "nocheckout": "the ci job not verified: no {rel} in the checkout, and the default branch was "
                                      "not read ({why})",
                        "unread": "the ci job {where} not verified: {value}",
                        "missing": "{rel} {where}: {value}, so nothing calls {workflow} and plain jobs could report "
                                   "its check names",
                        "skippable": "the ci job {where} has {value}: only uses:, with:, secrets: and permissions: are "
                                     "allowed; another key can get it skipped, renamed or cut short while plain jobs "
                                     "report its check names",
                        "remove": "  remove {value} from the `ci` job",
                        "own": "the ci job {where} calls {value} ({repo} calls its own workflow by local path)",
                        "good": "the ci job {where} calls {value}",
                        "ref": "the ci job {where} calls {value}: not pinned to a full commit SHA, so what runs can "
                               "change without a pull request",
                        "other": "the ci job {where} calls {value}, not {workflow}",
                        "hint": "  {command}",
                        "nolang": "the ci job's call to {workflow} does not apply: its lint, typecheck, test and "
                                  "build jobs start with `uv sync --locked`, which fails without a pyproject.toml, and "
                                  "no Python or JavaScript was found in this repository (no packaging file, no tracked .py file, no Python test or lint configuration, no package.json)",
                        "js": "the ci job's call to {workflow} does not apply: that workflow runs Python's lint, "
                              "typecheck, test and build, which have nothing to run on here"}),
        check("FC-D03", "the ci job keeps max-diff-lines at or below plinth's default", states=("warn", "unknown", "info"),
              handoff="agent", docs=CI_DOCS, hosts=gh, fix="remove max-diff-lines from the ci job's with:, or lower it",
              messages={"line": "the ci job {where} has a with: line this checker does not read: {line}; "
                                "max-diff-lines and deps-fail-on-severity not verified",
                        "value": "the ci job {where} passes {name}: its value is not read (an expression, or a form "
                                 "this checker does not read)",
                        "number": "the ci job {where} passes max-diff-lines: {value}: not read as a whole number",
                        "off": "the ci job {where} passes max-diff-lines: {value}: ci / diff-size measures and never "
                               "fails (plinth's default is {default})",
                        "above": "the ci job {where} passes max-diff-lines: {value}, above plinth's default of "
                                 "{default}: a larger diff passes ci / diff-size",
                        "notdoor": "  plinth did not make this repository (no .copier-answers.yml), so this is a suggestion, "
                                   "not counted"}),
        check("FC-D04", "the ci job keeps deps-fail-on-severity at plinth's default or stricter",
              states=("warn", "unknown", "info"), handoff="agent", docs=CI_DOCS, hosts=gh,
              fix="remove deps-fail-on-severity from the ci job's with:, or set it to high or lower",
              messages={"value": "the ci job {where} passes {name}: its value is not read (an expression, or a form "
                                 "this checker does not read)",
                        "critical": "the ci job {where} passes deps-fail-on-severity: {value}: a high-severity "
                                    "advisory passes ci / deps (plinth's default is {default})",
                        "severity": "the ci job {where} passes deps-fail-on-severity: {value}: not read as a severity",
                        "notdoor": "  plinth did not make this repository (no .copier-answers.yml), so this is a suggestion, "
                                   "not counted"}),
        check("FC-D05", "a web project's ci job passes web: true", states=("pass", "fail", "info"), handoff="agent",
              docs=CI_DOCS, hosts=gh, archetypes=("web",), fix="add `web: true` under the ci job's with:",
              messages={"good": "the ci job {where} passes web: true, so ci / migrations and ci / deploy-check run",
                        "bad": "the ci job {where} has {seen}: on the web archetype ci / migrations and "
                               "ci / deploy-check then pass as \"does not apply\" while the ruleset requires them",
                        "add": "  add `web: true` under the ci job's with:, as plinth-template renders it"}),
        check("FC-D06", "ci.yml carries the image job", states=("pass", "fail"), handoff="agent", docs=CI_DOCS,
              hosts=gh, archetypes=core.CONDITIONAL_ARCHETYPES,
              fix="add the template's `image` job, which builds and runs the container, to ci.yml",
              messages={"good": "ci.yml carries the image job (docker build, docker run)",
                        "bad": "ci.yml has no `image` job that builds and runs the container; the ruleset requires "
                               "that check for this archetype"}),
        check("FC-D07", ".gitlab-ci.yml carries the docker-image job", states=("pass", "fail"), handoff="agent",
              docs=GITLAB_DOCS, hosts=("gitlab",), archetypes=core.CONDITIONAL_ARCHETYPES,
              fix="add the template's docker-image job, which builds and runs the container, to .gitlab-ci.yml",
              messages={"good": ".gitlab-ci.yml carries the {job} job (docker build, docker run)",
                        "bad": ".gitlab-ci.yml has no `{job}` job that builds and runs the container; this "
                               "archetype's floor has one"}),
        check("FC-D08", ".gitlab-ci.yml includes plinth's GitLab pipeline at a commit, with a checksum",
              states=("pass", "fail", "unknown"), handoff="agent", docs=GITLAB_DOCS, hosts=("gitlab",),
              needs=("files", "network"),
              fix="include plinth's gitlab/python-ci.yml at a full commit SHA with its integrity checksum, as the "
                  "template renders it",
              messages={"rule": "{msg}",
                        "norule": "{what} not verified: the rule in {pipeline}'s floor-check job could not be read",
                        "nopython": "{what} not verified: {why}",
                        "norun": "{what} not verified: the rule did not run ({error})",
                        "printed": "{what} not verified: the rule printed {line}",
                        "silent": "{what} not verified: the rule printed no verdict ({why})"}),
        # Experimental reads (#1114): --experimental only, which ci / floor-check does not pass.
        check("FC-D09", "no AI agent action runs on text others write with a write permission or a secret and no "
              "author check", states=("pass", "warn", "unknown", "info"), handoff="agent", docs=EXPERIMENTAL_DOCS,
              hosts=gh, lifecycle="experimental", ci_visible=False, baseline=("OSPS-BR-01.01",),
              fix="gate the job on the commenter's author_association, or take its write permission and secrets away",
              messages={"good": "no AI agent action in {count} workflow file{s} runs on text others write with a write "
                                "permission or a secret and no author check",
                        "none": "no workflow file under .github/workflows: no AI agent action to read",
                        "bad": "{rel} line {line}: job {job} runs {action} on {triggers}, holding {holding}, with no "
                               "author_association or actor condition on the job or the step: anyone who can write "
                               "an issue or a comment writes its prompt",
                        "hint": "  give job {job} an `if:` on the event's author_association (OWNER, MEMBER or "
                                "COLLABORATOR), or run it with read permissions and no secrets",
                        "unread": "{rel}: AI agent actions not verified: {why}"}),
        check("FC-D10", "no workflow reads a registry token from the secrets", states=("pass", "warn", "unknown", "info"),
              handoff="person", docs=EXPERIMENTAL_DOCS, hosts=gh, lifecycle="experimental", ci_visible=False,
              fix="publish through the registry's trusted publisher (OIDC), then delete the secret and revoke the token",
              messages={"good": "no workflow in {count} file{s} reads a registry token from the secrets",
                        "none": "no workflow file under .github/workflows: no registry token to read",
                        "bad": "{rel} line {line}: reads secrets.{name}, a long-lived registry token that publishes "
                               "for as long as it is valid",
                        "hint": "  once publishing works through the registry's trusted publisher: gh secret delete "
                                "{name}, and revoke the token at the registry",
                        "unread": "{rel}: registry tokens not verified: the file could not be read"}),
        check("FC-D11", "no job in a pull-request workflow carries a job-level if:",
              states=("pass", "warn", "unknown", "info"), handoff="agent", docs=EXPERIMENTAL_DOCS, hosts=gh,
              lifecycle="experimental", ci_visible=False,
              fix="move the job to a workflow that runs only on a push to the default branch (or on a tag)",
              messages={"good": "no job in {count} workflow file{s} that runs on pull requests carries a job-level `if:`",
                        "none": "no workflow file under .github/workflows: no pull-request job to read",
                        "bad": "{rel} line {line}: job {job} runs on {triggers} with a job-level `if:`: where it is "
                               "false the pull request shows a skipped check, scripts/merge-when-green.sh stops on "
                               "it, and a re-run is skipped again",
                        "hint": "  move job {job} to a workflow that runs only on a push to the default branch (or "
                                "on a tag), so a pull request has no check for it",
                        "unread": "{rel}: pull-request jobs with `if:` not verified: {why}"}),
    )


WALL_DOCS = f"{DOCS}#the-ruleset-flags"
PUSH_DOCS = f"{DOCS}#push-protection"
ALLOWLIST_DOCS = f"{DOCS}#the-actions-allowlist-and-private-vulnerability-reporting"
BESIDE_DOCS = f"{DOCS}#what-the-door-sets-beside-the-wall-and-the-projects-own-answers"
PRIVATE_DOCS = f"{DOCS}#a-private-repository"
ALERTS_DOCS = f"{DOCS}#dependabot-alerts-secret-scanning-and-registry-tokens"
# The rule types the door's ruleset carries on the default branch, each its own check (#1103).
WALL_RULES = (("FC-E13", "deletion"), ("FC-E14", "non_fast_forward"), ("FC-E15", "pull_request"),
              ("FC-E16", "required_status_checks"))
WALL_IS_THE_RULES = "an unprotected default branch lets a push or merge reach everyone, and a pushed commit stays"


def _wall() -> tuple[dict, ...]:
    """Area E: the wall, the repository settings read live with --repo."""
    gh, gl = ("github",), ("gitlab",)
    net, admin = ("network",), ("network", "admin")
    rule_baseline = {"deletion": ("OSPS-AC-03.02",), "pull_request": ("OSPS-AC-03.01",),
                     "required_status_checks": ("OSPS-QA-03.01",)}
    return (
        check("FC-E01", "the GitLab default branch is protected", states=("pass", "fail", "unknown", "info"),
              handoff="admin", docs=GITLAB_DOCS, hosts=gl, needs=net, baseline=("OSPS-AC-03.01",),
              not_keepable=WALL_IS_THE_RULES,
              fix="protect the default branch: no one pushes, Maintainers merge, no force push",
              messages={"unread": "the GitLab wall of {repo} not verified: {why}",
                        "nobranch": "{repo} has no default branch GitLab names; its protection, merge checks and "
                                    "include not verified",
                        "norepo": "no --repo: wall not checked",
                        "offline": "--no-network: the GitLab wall not checked",
                        "rules": "the protection of {branch} not verified: GitLab did not show the protected "
                                 "branches to this login, or an API error",
                        "none": "{branch} is not a protected branch on {repo}: anyone with Developer can push to it",
                        "create": "  glab api --hostname {host} -X POST projects/{enc}/protected_branches -f "
                                  "name={branch} -F push_access_level=0 -F merge_access_level=40 -F "
                                  "allow_force_push=false   (a Maintainer)",
                        "weak": "{branch}'s protection on {repo} is weaker than the door's (rules that apply: "
                                "{names}): {bad}",
                        "edit": "  {edit}#js-protected-branches-settings   (each rule that matches {branch}: Allowed "
                                "to push and merge: No one; Allowed to merge: Maintainers; Allowed to force push: off)",
                        "good": "{branch} is protected on {repo}: no one pushes, Maintainers merge, no force push "
                                "(rules that apply: {names})",
                        "nomerge": "the merge: this login is {role} on {repo} as the project's answer shows (access "
                                   "through a shared group is not read), below Maintainer, so it cannot merge into "
                                   "{branch}; a Maintainer merges, as the protection says"}),
        check("FC-E02", "a GitLab merge request merges only on a green pipeline",
              states=("pass", "fail", "unknown", "info"), handoff="admin", docs=GITLAB_DOCS, hosts=gl, needs=net,
              baseline=("OSPS-QA-03.01",), not_keepable=WALL_IS_THE_RULES,
              fix="turn on \"Pipelines must succeed\" and do not count skipped pipelines",
              messages={"bad": "the merge checks of {repo} let a merge request merge without a green pipeline: {off}",
                        "hint": "  glab api --hostname {host} -X PUT projects/{enc} -F "
                                "only_allow_merge_if_pipeline_succeeds=true -F allow_merge_on_skipped_pipeline=false"
                                "   (a Maintainer; or {url})",
                        "absent": "{fields} of {repo} not verified: GitLab did not return {them} to this login (a "
                                  "project member reads them)",
                        "good": "{repo} merges only on a green pipeline (\"Pipelines must succeed\" on, skipped "
                                "pipelines not counted)"}),
        check("FC-E03", "a GitLab merge request is squashed and fast-forwarded",
              states=("pass", "fail", "unknown", "info"), handoff="admin", docs=GITLAB_DOCS, hosts=gl, needs=net,
              not_keepable=WALL_IS_THE_RULES, fix="set squash to always and the merge method to fast-forward",
              messages={"bad": "{repo} merges other than squash and fast-forward: {off}; main gains commits that are "
                               "not one squash per merge request",
                        "hint": "  glab api --hostname {host} -X PUT projects/{enc} -f squash_option=always -f "
                                "merge_method=ff   (a Maintainer; or {url})",
                        "absent": "{fields} of {repo} not verified: GitLab did not return {them} to this login (a "
                                  "project member reads them)",
                        "good": "{repo} squashes every merge request and fast-forwards"}),
        check("FC-E04", "the default branch carries the GitLab pipeline definition", states=("fail", "unknown"),
              handoff="agent", docs=GITLAB_DOCS, hosts=gl, needs=net,
              fix="commit .gitlab-ci.yml, as the template renders it, to the default branch",
              messages={"outside": "the include on {branch} not verified: the pipeline definition is {cfg}, outside "
                                   "this project",
                        "absent": "no {cfg} on {branch} of {repo}: no pipeline runs, so \"Pipelines must succeed\" "
                                  "holds nothing back",
                        "error": "the include on {branch} not verified: {cfg} could not be read (an API error)"}),
        check("FC-E05", "every label the door creates is present", states=("pass", "warn", "unknown", "info"),
              handoff="agent", docs=WALL_DOCS, needs=net, fix="create each missing label, as the fix line says",
              messages={"nofile": "labels.txt not found next to the checker; labels not checked",
                        "unread": "labels not verified (offline, not logged in, or API error)",
                        "good": "every label the door creates is present ({count})",
                        "bad": "labels the door creates that are missing: {missing}",
                        "gh": "  gh label create {name} --repo {repo} --color {colour}",
                        "glab": "  glab label create --name {name} --color '#{colour}' --repo {repo}",
                        "notdoor": "  plinth did not make this repository (no .copier-answers.yml), so this is a suggestion, "
                                   "not counted"}),
        check("FC-E06", "the repository is read for the wall", states=("fail", "unknown", "info"), handoff="person",
              docs=WALL_DOCS, hosts=gh, needs=net, fix="pass --repo owner/name, online, with a login that can read it",
              messages={"norepo": "no --repo: wall not checked",
                        "offline": "wall not checked (offline)",
                        "absent": "repos/{repo} not found (404)",
                        "error": "could not read repos/{repo} (API error)",
                        "expect": "wall expectation: checks {expected}, merge methods {methods}"}),
        check("FC-E07", "the default branch is main", states=("warn", "unknown", "info"), handoff="admin",
              docs=WALL_DOCS, hosts=gh, needs=net, fix="make main the default branch",
              messages={"nobranch": "default branch not verified (the API did not report one); reading the wall on main",
                        "where": "the wall is checked on {branch}, the repository's default branch",
                        "notmain": "the default branch is {branch}, not main: the rules below govern {branch}. "
                                   "If main is where the work happens, main is unprotected",
                        "hint": "  gh api repos/{repo} -X PATCH -f default_branch=main   (then run this again)"}),
        check("FC-E08", "squash commits carry the pull request title and description",
              states=("pass", "fail", "unknown", "review", "info"), handoff="admin", docs=WALL_DOCS, hosts=gh, needs=net,
              fix="set the squash commit title to PR_TITLE and its message to PR_BODY",
              messages={"review": "squash commit settings not visible with this token; /plinth:floor-check reads them "
                                  "with a login that administers the repository",
                        "unread": "squash commit settings not visible with this token (a push-access token sees them)",
                        "good": "squash commits carry the pull request title and description",
                        "bad": "squash commit settings drifted: title={title}, message={msg} (expected PR_TITLE, "
                               "PR_BODY)",
                        "notdoor": "  plinth did not make this repository (no .copier-answers.yml), so this is a suggestion, "
                                   "not counted"}),
        # #1232: re-read the setting the door turns on, experimental.
        check("FC-E36", "a merged request's source branch is deleted", states=("pass", "warn", "unknown", "info"),
              handoff="admin", docs=WALL_DOCS, needs=net, lifecycle="experimental", ci_visible=False,
              fix="turn on deleting the head (source) branch after a merge",
              messages={"good": "{repo} deletes a merged request's source branch ({field} on)",
                        "bad": "{repo} keeps a merged pull request's head branch: delete_branch_on_merge is off, which "
                               "the door turned on",
                        "notdoor": "{repo} keeps a merged request's source branch ({field} off); plinth did not make "
                                   "this repository, so this is a suggestion",
                        "gitlab": "{repo} keeps a merged request's source branch (remove_source_branch_after_merge "
                                  "off); a project the door made before #1232 has it off",
                        "hint": "  {command}   ({who})",
                        "unread": "{repo}'s {field} not verified: not returned to this login"}),
        check("FC-E09", "push protection is on", states=("pass", "warn", "unknown", "review", "info"),
              handoff="admin", docs=PUSH_DOCS, hosts=gh, needs=admin, baseline=("OSPS-BR-07.01",),
              not_keepable="a pushed secret reaches everyone who can read the repository, and stays in its history",
              fix="turn on secret scanning and push protection",
              messages={"review": "push protection is not read here: the Actions token does not get the repository's "
                                  "security settings; /plinth:floor-check reads it with a person's login",
                        "plan": "push protection not verified (GitHub answers no security settings for this private "
                                "repository to a login that administers it, with a token that reads its Actions "
                                "permissions: GitHub Secret Protection (a paid product for Team and Enterprise) not "
                                "on its plan. In its place: `ci / secrets`, which finds a secret after the push)",
                        "token": "push protection not verified (GitHub answers no security settings for this private "
                                 "repository to a login that administers it, and this token was not shown to read an "
                                 "administration setting: a token without the Administration permission, or GitHub "
                                 "Secret Protection (a paid product for Team and Enterprise) not on its plan)",
                        "admin": "{line}",
                        "unread": "push protection not verified (this token does not read the repository's security "
                                  "settings; one with repository administration does)",
                        "good": "push protection is on: GitHub refuses a push that carries a secret in a format it "
                                "knows; anyone with write access can still push it past the block by giving a reason",
                        "gap": "push protection is not expected here: GitHub Secret Protection is not enabled on this "
                               "private repository (a paid product for Team and Enterprise), so a push that carries a "
                               "secret is not refused. In its place: `ci / secrets`, which finds a secret after the "
                               "push, when it has to be revoked. {turn_on}",
                        "nostatus": "push protection not verified (it is off, and GitHub reports no secret scanning "
                                    "status for this private repository: whether GitHub Secret Protection is enabled "
                                    "there was not read)",
                        "bad": "push protection is off: a push that carries a secret reaches GitHub, and "
                               "`ci / secrets` reports it only afterwards",
                        "hint": "  gh api -X PATCH repos/{repo} --input - <<<'{body}'   (needs repository "
                                "administration; on a private repository, GitHub Secret Protection too)",
                        "bypass": "  once on, anyone with write access can still push a secret past it by giving a "
                                  "reason, and GitHub records who and why",
                        "none": "push protection not verified (GitHub reports no push protection status for this "
                                "repository)"}),
        check("FC-E10", "SECURITY.md names a route this repository takes", states=("warn", "info"), handoff="agent",
              docs=ALLOWLIST_DOCS, hosts=gh, fix="re-render SECURITY.md with the repository's visibility",
              messages={"form": "SECURITY.md sends a reporter to Security → Report a vulnerability, which a private "
                                "repository is not offered: a report has nowhere to go",
                        "form_fix": "  re-render it with the issue route: copier update --defaults --data "
                                    "visibility=private (or /plinth:template-update with that answer), then commit "
                                    "SECURITY.md and .copier-answers.yml",
                        "issue": "SECURITY.md tells a reporter to open an issue, and this repository is public: the "
                                 "report is public too",
                        "issue_fix": "  re-render it with the form: copier update --defaults --data visibility=public, "
                                     "then turn private vulnerability reporting on"}),
        check("FC-E11", "private vulnerability reporting is on", states=("pass", "warn", "unknown", "review", "info"),
              handoff="admin", docs=ALLOWLIST_DOCS, hosts=gh, needs=admin, baseline=("OSPS-VM-03.01",),
              fix="turn private vulnerability reporting on",
              messages={"private": "private vulnerability reporting is not offered on a private repository",
                        "good": "private vulnerability reporting is on: SECURITY.md's Security → Report a "
                                "vulnerability works",
                        "bad": "private vulnerability reporting is off: SECURITY.md sends a reporter to Security → "
                               "Report a vulnerability, which this repository does not show",
                        "hint": "  gh api -X PUT repos/{repo}/private-vulnerability-reporting   (needs repository "
                                "administration)",
                        "review": "private vulnerability reporting is not read here: /plinth:floor-check reads it with "
                                  "a login that administers the repository",
                        "unread": "private vulnerability reporting not verified (GitHub gave no answer this checker "
                                  "reads; a login with repository administration reads it)"}),
        check("FC-E12", "rules govern the default branch", states=("fail", "warn", "unknown", "review", "info"),
              handoff="admin",
              docs=WALL_DOCS, hosts=gh, needs=net, baseline=("OSPS-AC-03.01",), not_keepable=WALL_IS_THE_RULES,
              fix="apply the door's ruleset to the default branch",
              messages={"unread": "could not read the rules of {branch} (API error)",
                        "none": "no rules govern {branch}: the wall is down",
                        # Old-style branch protection, no ruleset, on an adopted repository before its
                        # wall_due (#1104's measurement): branches/<b> says protected to any login
                        # that can read the repository; what it enforces (branches/<b>/protection)
                        # answers 404 to one that cannot administer it. Not the door's wall: a review.
                        "oldstyle": "{branch} has old-style branch protection and no ruleset: what it "
                                    "enforces is not read here (gh api repos/{repo}/branches/{branch}/protection "
                                    "reads it, with a login that administers the repository); the door's "
                                    "ruleset replaces it by {due} (.plinth-adoption.yml's wall_due)",
                        # A private repository whose plan does not enforce rulesets (#1343):
                        # the web saves one and shows it Active, and a push is still accepted.
                        "notenforced": "no ruleset is enforced on {branch}, including one the web settings page "
                                       "shows as Active: GitHub answered \"{said}\". Make the repository public, "
                                       "or move it to a plan that enforces rulesets",
                        # .plinth-adoption.yml's wall_due (#1112): the adopt order puts the
                        # ruleset after the first green run on the default branch.
                        "later": "the wall: later, after the first green run on {branch} (until {due}, "
                                 ".plinth-adoption.yml's wall_due)"}),
        *(check(cid, f"the default branch has a {t} rule", states=TWO_WAY, handoff="admin", docs=WALL_DOCS,
                hosts=gh, needs=net, baseline=rule_baseline.get(t, ()), not_keepable=WALL_IS_THE_RULES,
                fix=f"add the {t} rule of the door's ruleset to the default branch",
                messages={"good": "{branch}: " + t + " rule active", "bad": "{branch}: " + t + " rule missing"})
          for cid, t in WALL_RULES),
        check("FC-E17", "merge methods stay within the ruleset's", states=TWO_WAY, handoff="admin", docs=WALL_DOCS,
              hosts=gh, needs=net, not_keepable=WALL_IS_THE_RULES,
              fix="set the pull_request rule's allowed merge methods to the ruleset's",
              messages={"good": "{branch}: merge methods within {allowed}",
                        "bad": "{branch}: merge methods widened to {methods}"}),
        check("FC-E18", "required checks are strict", states=TWO_WAY, handoff="admin", docs=WALL_DOCS, hosts=gh,
              needs=net, not_keepable=WALL_IS_THE_RULES,
              fix="require branches to be up to date before merging in the required-checks rule",
              messages={"good": "{branch}: required checks are strict (branch must be current)",
                        "bad": "{branch}: required checks are not strict"}),
        check("FC-E19", "every expected check is required",
              states=("pass", "fail", "unknown", "info", "not_applicable"), handoff="admin", docs=WALL_DOCS,
              hosts=gh, needs=net, baseline=("OSPS-QA-03.01",), not_keepable=WALL_IS_THE_RULES,
              fix="require the dropped checks again, as the fix line says",
              messages={"na": "{branch}: requiring {checks} does not apply: python-ci.yml runs those checks, and a "
                              "JavaScript or TypeScript repository does not call it",
                        "nolang": "{branch}: requiring {checks} does not apply: python-ci.yml runs those checks, "
                                  "and no Python or JavaScript was found in this repository (no packaging file, no tracked .py file, no Python test or lint configuration, no package.json)",
                        "held": "{branch}: required check {check} not required yet: this checkout records the "
                                "{archetype} archetype, which runs it, and {branch} records {old}, which does not (an "
                                "archetype move). Once it is merged and {check} has run on {branch}, a person "
                                "requires it (repository administration): scripts/with-admin-token.sh "
                                "scripts/require-check.sh --repo {repo} '{check}'",
                        "good": "{branch}: all {count} expected checks are required",
                        "own": "{branch}: the {count} required checks are plinth's own, not compared with its "
                               "ruleset file: its ci job calls {uses}, a workflow in the repository",
                        "bad": "{branch}: required checks dropped: {missing}",
                        "hint": "  require them again (repository administration): scripts/with-admin-token.sh "
                                "scripts/upgrade-ruleset.sh {repo} {pairs}"}),
        check("FC-E20", "each required check comes from its expected app", states=("pass", "fail", "unknown", "info"),
              handoff="admin", docs=WALL_DOCS, hosts=gh, needs=net, not_keepable=WALL_IS_THE_RULES,
              fix="pin each required check to the app the door's ruleset names",
              messages={"nocompare": "{branch}: the source of each required check is not compared (no --ruleset)",
                        "unknown": "{branch}: the expected app for required check {check} is not known (not pinned in "
                                   "--ruleset); its source is not compared",
                        "any": "{branch}: required check {check} accepts a status from any source (expected app "
                               "{want}); anyone with write access can satisfy it",
                        "other": "{branch}: required check {check} comes from app {got}, not {want}",
                        "good": "{branch}: required checks come from the expected {label} ({apps})"}),
        check("FC-E21", "CodeQL is enforced on the default branch",
              states=("pass", "fail", "unknown", "review", "info"), handoff="admin", docs=PRIVATE_DOCS, hosts=gh,
              needs=admin, baseline=("OSPS-VM-06.02",), not_keepable=WALL_IS_THE_RULES,
              fix="add the door's code_scanning rule for CodeQL (scripts/add-ruleset-rule.sh <repo> code-scanning)",
              messages={"good": "{branch}: CodeQL enforced ({how})",
                        "bad": "{branch}: CodeQL not enforced: no code_scanning rule for CodeQL and no CodeQL check "
                               "name",
                        "gap": "{branch}: CodeQL is not expected here: GitHub Code Security is not enabled on this "
                               "private repository (a paid product for Team and Enterprise), so no code_scanning rule "
                               "for CodeQL and no scan. In its place: `ci / lint`'s security rules. {turn_on}",
                        "review": "{branch}: CodeQL is not judged here: no code_scanning rule for CodeQL and no CodeQL "
                                  "check name, which on a private repository is a defect only where GitHub Code "
                                  "Security is enabled, and the Actions token does not get the repository's security "
                                  "settings. The licence state is judged when /plinth:floor-check is run with a login "
                                  "that administers the repository",
                        "plan": "{branch}: CodeQL not verified: no code_scanning rule for CodeQL and no CodeQL check "
                                "name, which on a private repository is a defect only where GitHub Code Security is "
                                "enabled (GitHub answers no security settings for this private repository to a login "
                                "that administers it, with a token that reads its Actions permissions: GitHub Code "
                                "Security (a paid product for Team and Enterprise) not on its plan. In its place: "
                                "`ci / lint`'s security rules)",
                        "token": "{branch}: CodeQL not verified: no code_scanning rule for CodeQL and no CodeQL check "
                                 "name, which on a private repository is a defect only where GitHub Code Security is "
                                 "enabled (GitHub answers no security settings for this private repository to a login "
                                 "that administers it, and this token was not shown to read an administration "
                                 "setting: a token without the Administration permission, or GitHub Code Security not "
                                 "on its plan)",
                        "admin": "{line}",
                        "unread": "{branch}: CodeQL not verified: no code_scanning rule for CodeQL and no CodeQL check "
                                  "name, which on a private repository is a defect only where GitHub Code Security is "
                                  "enabled ({why})"}),
        check("FC-E22", "CodeQL's alert thresholds are the ruleset's", states=("pass", "fail", "unknown", "info"),
              handoff="admin", docs=WALL_DOCS, hosts=gh, needs=net, baseline=("OSPS-VM-06.02",),
              not_keepable=WALL_IS_THE_RULES, fix="set the CodeQL rule's alert thresholds back to the ruleset's",
              messages={"nopolicy": "{branch}: CodeQL alert thresholds not compared (no --ruleset)",
                        "bad": "{branch}: CodeQL alert thresholds weakened: {weak}",
                        "edit": "  the rule is edited in https://github.com/{repo}/settings/rules/{rid}",
                        "unread": "{branch}: CodeQL alert thresholds not verified: {fields} unreadable",
                        "good": "{branch}: CodeQL alert thresholds {alerts} / {security} (expected {want_alerts} / "
                                "{want_security})",
                        "name": "{branch}: CodeQL alert thresholds not verified: a check name does not set them; the "
                                "door's code_scanning rule does (scripts/add-ruleset-rule.sh {repo} code-scanning)"}),
        check("FC-E23", "CodeQL default setup analyses the project's language",
              states=("pass", "warn", "unknown", "review", "info"), handoff="admin", docs=WALL_DOCS, hosts=gh,
              needs=admin, fix="add the project's language to CodeQL default setup",
              messages={"review": "CodeQL default setup languages not read here: the Actions token cannot read "
                                  "code-scanning/default-setup; /plinth:floor-check reads them with a login that "
                                  "administers the repository",
                        "plan": "CodeQL default setup languages not verified (code-scanning/default-setup gave no "
                                "answer on a private repository whose plan answers no security settings to its "
                                "administrator)",
                        "unread": "CodeQL default setup languages not verified (the token cannot read "
                                  "code-scanning/default-setup)",
                        "good": "CodeQL default setup analyses {langs}",
                        "nolang": "CodeQL default setup analyses {langs}; not compared: no Python or JavaScript was found in this repository (no packaging file, no tracked .py file, no Python test or lint configuration, no package.json)",
                        "bad": "CodeQL default setup analyses {langs}, not {code}",
                        "hint": "  gh api -X PATCH repos/{repo}/code-scanning/default-setup -f 'languages[]=actions' "
                                "-f 'languages[]={lang}'"}),
        check("FC-E24", "no ruleset has a bypass actor", states=("pass", "fail", "unknown", "review"),
              handoff="admin", docs=WALL_DOCS, hosts=gh, needs=admin, not_keepable=WALL_IS_THE_RULES,
              fix="remove the bypass actors from the ruleset",
              messages={"review": "ruleset {rid}: bypass actors not visible with this token; /plinth:floor-check "
                                  "reads them with a login that administers the repository",
                        "unread": "ruleset {rid}: bypass actors not visible with this token (an admin-read token sees "
                                  "them)",
                        "good": "ruleset {rid}: no bypass actors",
                        "bad": "ruleset {rid}: bypass actors present: {actors}"}),
        check("FC-E25", "a ruleset reserves the merge to the repository admin",
              states=("pass", "fail", "warn", "unknown", "review", "info"), handoff="admin", docs=WALL_DOCS,
              hosts=gh, needs=admin, not_keepable=WALL_IS_THE_RULES,
              fix="apply the door's merge ruleset (scripts/create-merge-ruleset.sh)",
              messages={"nocompare": "{branch}: the ruleset that reserves the merge to an admin is not compared (no "
                                     "--merge-ruleset)",
                        "outside": "{branch}: the merge ruleset not verified: the update rule comes from a ruleset "
                                   "outside this repository, whose bypass actors are not read here",
                        "unlisted": "{branch}: the merge ruleset not verified: no ruleset in effect carries update, "
                                    "and this repository's rulesets could not be listed",
                        "idle": "{branch}: the merge ruleset is not in effect: {idle}. Any account with write access "
                                "can merge; expected enforcement {enforcement} on {conditions}",
                        "missing": "{branch}: no ruleset reserves the merge to an admin: any account with write "
                                   "access, an agent's own account included, can merge a pull request",
                        "create": "  scripts/with-admin-token.sh scripts/create-merge-ruleset.sh {repo}   (from a "
                                  "plinth checkout)",
                        "types": "{branch}: ruleset {rid} carries {types}, not {want} alone: a bypass actor on it "
                                 "would reach every one of those rules",
                        "scope": "ruleset {rid}: the merge ruleset applies to {scope}, expected {want}",
                        "review": "ruleset {rid}: the merge ruleset's bypass actors not visible with this token; "
                                  "/plinth:floor-check reads them with a login that administers the repository",
                        "unread": "ruleset {rid}: the merge ruleset's bypass actors not visible with this token (an "
                                  "admin-read token sees them)",
                        "actors": "ruleset {rid}: the merge ruleset's bypass actors are {actors}, expected {want}",
                        "noscope": "ruleset {rid}: the merge ruleset's scope (target, enforcement, conditions) not read",
                        "good": "ruleset {rid}: the merge is reserved to the repository admin (update, the admin role "
                                "exempt)"}),
        check("FC-E26", "the merge is a boundary for this login", states=("pass", "unknown", "review", "info"),
              handoff="person", docs=WALL_DOCS, hosts=gh, needs=net,
              fix="leave no admin login where the agent can reach it",
              messages={"review": "the merge: not verified here: the Actions token is not the agent's login; "
                                  "/plinth:floor-check decides guidance or boundary with the login the agent inherits",
                        "role": "the merge: not verified: whether this login is the repository's admin could not be "
                                "read",
                        "readonly": "the merge: boundary. This login cannot write to the repository, so it cannot "
                                    "merge; you merge. It holds while no login with write access is left where the "
                                    "agent can reach it",
                        "write": "the merge: not verified: whether this login can write to the repository could not "
                                 "be read",
                        "admin": "the merge: guidance. This login is the repository's admin, and GitHub lets the admin "
                                 "merge, so an agent working under it can merge too; it is asked to wait for your "
                                 "word, not stopped",
                        "stands": "the merge: boundary. This login is not the repository's admin and the merge ruleset "
                                  "stands on {branch}, so GitHub refuses its merge; you merge, with the button or your "
                                  "own login. It holds while no admin login is left where the agent can reach it",
                        "never": "the merge: boundary. This login is not the repository's admin, and GitHub says it "
                                 "can never bypass the merge ruleset on {branch}, so GitHub refuses its merge. It "
                                 "holds while no admin login is left where the agent can reach it. Whether the admin "
                                 "is still exempt, so that your own merge goes through, is not read with this login: "
                                 "run /plinth:floor-check with yours",
                        "missing": "the merge: guidance. This login is not the repository's admin, but no ruleset "
                                   "reserves the merge to the admin, so it can merge; the WARN above adds that ruleset",
                        "norules": "the merge: guidance. This login is not the repository's admin, but no rules "
                                   "govern {branch}, so nothing reserves the merge to the admin and it can merge; the "
                                   "FAIL above is the wall to restore",
                        "unread": "the merge: not verified: this login is not the repository's admin, and the rules of "
                                  "{branch} could not be read, so whether a ruleset reserves the merge is not known",
                        "shape": "the merge: not verified: this login is not the repository's admin, but the merge "
                                 "ruleset above was not found in its shape"}),
        check("FC-E27", "the Actions allowlist lets every action the workflows use start",
              states=("pass", "warn", "unknown", "review", "info"), handoff="admin", docs=ALLOWLIST_DOCS, hosts=gh,
              needs=("files", "network", "admin"), fix="allow each refused action, as the fix line says",
              messages={"review": "the Actions allowlist is not read here: /plinth:floor-check reads it with a login "
                                  "that administers the repository",
                        "unread": "the Actions allowlist not verified (this token does not read the repository's "
                                  "Actions permissions; one with repository administration does)",
                        "off": "GitHub Actions is turned off on this repository: no workflow runs",
                        "docker": "{file}: line {line} {value}: whether the Actions allowlist lets an image run is not "
                                  "judged here",
                        "form": "{file}: the Actions allowlist not verified for line {lines}: it mentions uses in a "
                                "form this checker does not read",
                        "blocking": "the Actions allowlist not verified: it carries the blocking pattern{s} "
                                    "{patterns}, and GitHub documents no order between blocking and allowing patterns",
                        "good": "the Actions allowlist lets every action the workflows use start ({count} uses)",
                        "bad": "the Actions allowlist refuses: {refused}. A run that uses one ends in startup_failure, "
                               "with no job and no message saying why",
                        "select": "  gh api -X PUT repos/{repo}/actions/permissions -F enabled=true -f "
                                  "allowed_actions=selected   (needs repository administration; then run this again "
                                  "for the allowlist)",
                        "allow": "  gh api -X PUT repos/{repo}/actions/permissions/selected-actions --input - "
                                 "<<<{body}   (needs repository administration)"}),
        check("FC-E28", "the Actions token reads only and cannot approve a pull request",
              states=("pass", "warn", "unknown", "review", "info"), handoff="admin", docs=BESIDE_DOCS, hosts=gh,
              needs=admin, baseline=("OSPS-AC-04.01",),
              fix="set default_workflow_permissions to read and can_approve_pull_request_reviews to false",
              messages={"review": "the Actions token's default permissions are not read here: /plinth:floor-check "
                                  "reads them with a login that administers the repository",
                        "unread": "the Actions token's default permissions not verified (this token does not read the "
                                  "repository's Actions settings; one with repository administration does)",
                        "good": "the Actions token reads only by default and cannot approve a pull request",
                        "bad": "the Actions settings: {off}",
                        "hint": "  gh api -X PUT repos/{repo}/actions/permissions/workflow -f "
                                "default_workflow_permissions=read -F can_approve_pull_request_reviews=false   (needs "
                                "repository administration)"}),
        check("FC-E29", "a tag ruleset keeps released tags from being moved or deleted",
              states=("pass", "warn", "unknown", "review", "info"), handoff="admin", docs=BESIDE_DOCS, hosts=gh,
              archetypes=RELEASING, needs=admin,
              not_keepable="a moved or deleted release tag changes what a release names for everyone who installs it",
              fix="add the door's tag ruleset, as the fix line says",
              messages={"good": "the tag ruleset keeps {tags} tags from being moved or deleted, with no bypass actor "
                                "(ruleset {rid})",
                        "review": "the tag ruleset (ruleset {rid}) covers {tags} tags, and its bypass actors are not "
                                  "read here: /plinth:floor-check reads them with a login that administers the "
                                  "repository",
                        "actors": "the tag ruleset (ruleset {rid}) covers {tags} tags, and its bypass actors are not "
                                  "read here: this token does not get them; one with repository administration does",
                        "unread": "the tag ruleset not verified: a tag ruleset is listed and could not be read",
                        "member": "{why}: [tool.plinth.release] own-tags in pyproject.toml releases {name} on {tags} "
                                  "tags, so anyone with write access can move or delete a released tag of it",
                        "bad": "{why}: for a {archetype}, which releases from a v* tag, anyone with write access can "
                               "move or delete a released tag",
                        "create": "  gh api -X POST repos/{repo}/rulesets --input - <<<{body}   (needs repository "
                                  "administration)",
                        "unlisted": "the tag ruleset not verified: this repository's rulesets could not be listed",
                        "members": "the tag ruleset for members released on their own tags not verified: "
                                   "[tool.plinth.release] own-tags in pyproject.toml could not be read here"}),
        check("FC-E35", "the approvals required match who can merge", states=("pass", "warn", "review", "info"),
              handoff="admin", docs=WALL_DOCS, hosts=gh, needs=net, lifecycle="experimental",
              fix="the two-person rules, or back to one: scripts/add-ruleset-rule.sh <repo> two-people or one-person",
              messages={"good": "{branch}: {required} required, and {people} can merge ({who})",
                        "none": "{branch}: {people} can merge ({who}) and no approval is required: nothing makes one "
                                "of them look at the other's change",
                        "alone": "{branch}: {required} required, and only {approvers} can give one that counts{how}: "
                                 "a pull request of theirs cannot merge, as an author cannot approve their own",
                        "teams": "{branch}: {required} required, with code owners' review on, and CODEOWNERS names "
                                 "{teams}, a team or an email whose people are not read here: who can give an "
                                 "approval that counts is not counted",
                        "owned": "{branch}: {required} required, with code owners' review on, and {pattern} in "
                                 "{rel} has {owners}: a change there by its owner cannot merge, as an author cannot "
                                 "approve their own",
                        "owners": "  in {rel}, name a second person with write on {patterns}, or remove the line so "
                                  "those paths need no code owner",
                        "files": "{branch}: code owners' review is on, and the tracked files could not be listed: "
                                 "which line of {rel} applies to which file is not read",
                        "pattern": "{branch}: code owners' review is on, and {rel} line {line} has a pattern this "
                                   "checker does not follow ({pattern}): who can give an approval that counts there is "
                                   "not counted",
                        "hint": "  scripts/with-admin-token.sh scripts/add-ruleset-rule.sh {repo} {preset}   (from a "
                                "plinth checkout; its docs/how-to/add-a-second-person.md says when)",
                        "review": "who can merge is not read here: /plinth:floor-check reads the collaborators with a "
                                  "login that administers the repository",
                        "unread": "{branch}: the approvals required are not compared with who can merge: the "
                                  "collaborators could not be read (that needs push access)",
                        "nobody": "{branch}: the approvals required are not compared with who can merge: no person "
                                  "with {role} access is among the collaborators read"}),
        check("FC-E30", "the repository has a description", states=("pass", "info"), handoff="admin",
              docs=BESIDE_DOCS, hosts=gh, needs=net, fix="set one with gh repo edit <repo> --description '<one line>'",
              messages={"good": "the repository has a description",
                        "none": "the repository has no description: GitHub's community profile counts one; set it "
                                "with gh repo edit {repo} --description '<one line>'"}),
        check("FC-E31", "Dependabot alerts are on, and none is open", states=("pass", "warn", "unknown", "review", "info"),
              handoff="admin", docs=ALERTS_DOCS, hosts=gh, needs=admin,
              fix="turn Dependabot alerts on, and fix or dismiss each open alert",
              messages={"good": "Dependabot alerts are on, and none is open",
                        "open": "{count} open Dependabot alert(s) ({severities}), the highest {highest}, {oldest}: a "
                                "dependency this repository uses has a published vulnerability",
                        "list": "  https://github.com/{repo}/security/dependabot lists them",
                        "off": "Dependabot alerts are off: GitHub does not say when a dependency this repository uses "
                               "has a published vulnerability",
                        "hint": "  gh api -X PUT repos/{repo}/vulnerability-alerts   (needs repository administration)",
                        "unread": "Dependabot alerts not verified ({what}: a token with the {permission} permission "
                                  "(read) reads it)",
                        "review": "Dependabot alerts are not read here: /plinth:floor-check reads them with a login "
                                  "that administers the repository"}),
        check("FC-E32", "Dependabot security updates are on", states=("pass", "warn", "unknown", "review", "info"),
              handoff="admin", docs=ALERTS_DOCS, hosts=gh, needs=admin,
              fix="turn Dependabot security updates on",
              messages={"good": "Dependabot security updates are on: Dependabot opens a pull request that moves a "
                                "vulnerable dependency to a fixed version",
                        "off": "Dependabot security updates are off: an open Dependabot alert gets no pull request "
                               "with the fix",
                        "paused": "Dependabot security updates are paused (GitHub pauses them after a run of pull "
                                  "requests nobody merges): an open alert gets no pull request with the fix",
                        "hint": "  gh api -X PUT repos/{repo}/automated-security-fixes   (needs repository "
                                "administration; it needs Dependabot alerts on)",
                        "unread": "Dependabot security updates not verified (no answer this checker reads: a token "
                                  "with the Administration permission (read) reads it)",
                        "review": "Dependabot security updates are not read here: /plinth:floor-check reads them with "
                                  "a login that administers the repository"}),
        check("FC-E33", "secret scanning is on, and no alert is open",
              states=("pass", "warn", "unknown", "review", "info"), handoff="admin", docs=ALERTS_DOCS, hosts=gh,
              needs=admin, baseline=("OSPS-BR-07.01",),
              not_keepable="an open alert is a secret on GitHub that everyone who can read the repository can use "
                           "until it is revoked",
              fix="turn secret scanning on; revoke each secret an open alert names, then close the alert",
              messages={"good": "secret scanning is on, and no alert is open",
                        "open": "{count} open secret scanning alert(s): {where}. Each is a secret on GitHub until "
                                "it is revoked at its provider; closing the alert does not revoke it",
                        "list": "  https://github.com/{repo}/security/secret-scanning lists them",
                        "off": "secret scanning is off: GitHub does not say when a secret in a format it knows is "
                               "in this repository",
                        "hint": "  gh api -X PATCH repos/{repo} --input - <<<'{body}'   (needs repository "
                                "administration)",
                        "gap": "secret scanning is not on this private repository: it needs GitHub Secret Protection, "
                               "a paid product for Team and Enterprise. In its place: `ci / secrets`. {turn_on}",
                        "unread": "secret scanning not verified ({what}: a token with the {permission} permission "
                                  "(read) reads it)",
                        "review": "secret scanning and its open alerts are not read here: /plinth:floor-check reads "
                                  "them with a login that administers the repository"}),
        check("FC-E34", "no registry token among the secrets while release.yml publishes through OIDC",
              states=("pass", "warn", "unknown", "review", "info"), handoff="person", docs=ALERTS_DOCS, hosts=gh,
              needs=admin, lifecycle="experimental",
              fix="delete the registry token secrets once the trusted publisher works",
              messages={"good": "release.yml publishes through OIDC, and no secret is named like a registry token",
                        "bad": "release.yml publishes through OIDC, and these secrets are named like a token for "
                               "that registry: {names}. A long-lived token is a second way to publish, and it never "
                               "expires on its own",
                        "hint": "  {line}   (once a release has published through OIDC and no other workflow "
                                "reads it)",
                        "unread": "the secret names not verified ({what}: a token with the {permission} permission "
                                  "(read) lists them; values are never read)",
                        "review": "the secret names are not read here: /plinth:floor-check lists them (names only) "
                                  "with a login that administers the repository"}),
    )


DRIFT_DOCS = f"{DOCS}#template-drift"
ADOPTION_DOCS = f"{DOCS}#the-adoption-record"


# The answers that rely on a file in the owner's .github repository, one
# check each: (id, answer, the file GitHub inherits).
OWNER_COPIES = (("FC-F05", "owner_has_code_of_conduct", "CODE_OF_CONDUCT.md"),
                ("FC-F08", "owner_has_pr_template", "PULL_REQUEST_TEMPLATE.md"))


def _plinth() -> tuple[dict, ...]:
    """Area F: plinth, the template this repository was made from, its recorded answers and its plinth pins."""
    gh = ("github",)
    net = ("files", "network")
    again = "  /plinth:template-update looks at the owner's .github again and passes what it finds"
    return (
        check("FC-F01", "the recorded template tag is the one plinth is tested with",
              states=("pass", "warn", "unknown", "info"), handoff="person", docs=DRIFT_DOCS, needs=net,
              fix="run /plinth:template-update to move the repository to the target tag",
              messages={"unread": "template drift not verified ({reason})",
                        "adopted": "template: {line}",
                        "ahead": "template: the recorded tag {recorded} is ahead of {target}, the tag plinth is "
                                 "tested with",
                        "moved": "template: the recorded tag is the target tag ({target}), but {target} now names "
                                 "commit {now}, not {sha}, the commit plinth was tested with",
                        "good": "template: the recorded tag is the target tag ({target})",
                        "tag": "  not verified that {target} still names {sha}, the commit plinth was tested with "
                               "({why})",
                        "behindunread": "template: {recorded} is behind {target}, the tag plinth is tested with; the "
                                        "changed files could not be read ({why})",
                        "behind": "template: {recorded} is behind {target}, the tag plinth is tested with; changed in "
                                  "the template, in files that render here: {names}{rest}",
                        "behindcount": "template: {recorded} is behind {target}, the tag plinth is tested with; "
                                       "{count} file(s) changed in the template, and which of them render here "
                                       "was not told ({why}): /plinth:template-update shows what an update changes",
                        "behindnone": "template: {recorded} is behind {target}, the tag plinth is tested with; none "
                                      "of the {count} file(s) changed in the template renders for this repository's "
                                      "answers",
                        "own": "  the template's own change between the two tags, not this repository's diff: another "
                               "archetype, inherited forms or a hand-made edit can mean some of it was never rendered "
                               "here",
                        "ownhere": "  the template's own change between the two tags, not this repository's diff: a "
                                   "part for another host or archetype inside a file, an inherited form or a hand-made "
                                   "edit can mean some of it differs here",
                        "rules": "  {names} changed in the template; the full change is in the report with "
                                 "everything shown",
                        "file": "  {name}:",
                        "patch": "    {line}",
                        "nocmd": "  no update command: {why}",
                        "pins": "  the \"workflow pins disagree\" WARN below names each file and the line that makes "
                                "them one",
                        "line": "  {line}",
                        "movedcmd": "{line}",
                        "cmdtag": "  not verified that {target} still names {sha}, the commit plinth was tested with "
                                  "({why}); the template-update skill checks it before it runs this line:",
                        "raise": "  no update command until the plinth pin is raised to the one the target tag was "
                                 "tested with:",
                        "uncompared": "  the template-update skill stops before it runs this line until the two are "
                                      "compared"}),
        check("FC-F02", "this installed plinth targets the newest template tag", states=("warn", "info"),
              handoff="person", docs=DRIFT_DOCS, needs=net, ci_visible=False,
              fix="update the plinth plugin, then run /plinth:template-update",
              messages={"bad": "template: {head}",
                        "step": "  {step}",
                        "unreleased": "  {line}",
                        "unread": "template: {line}",
                        "note": "template: {note}"}),
        check("FC-F10", "the plinth commit the CI calls against the latest plinth release", states=("info",),
              handoff="person", docs=DRIFT_DOCS, needs=net, ci_visible=False,
              fix="merge the Dependabot pull request that raises the plinth pin; on GitLab, raise the include's commit and "
                  "integrity by hand", messages={"line": "{line}"}),
        check("FC-F03", "third_party_review: true has its workflow", states=("pass", "warn", "info"),
              handoff="agent", docs=BESIDE_DOCS, hosts=gh,
              fix="bring back .github/workflows/third-party.yml, or record third_party_review: false",
              messages={"good": "third_party_review: true, and .github/workflows/third-party.yml is there",
                        "bad": "third_party_review: true, and .github/workflows/third-party.yml is missing: no pull "
                               "request gets the third-party / review check the project was made with",
                        "hint": "  bring it back from the commit that removed it (git log --diff-filter=D -- "
                                ".github/workflows/third-party.yml), or record third_party_review: false with "
                                "/plinth:template-update if the reviewer is no longer wanted"}),
        check("FC-F04", "code_of_conduct: true has its CODE_OF_CONDUCT.md", states=("pass", "warn", "info"),
              handoff="agent", docs=BESIDE_DOCS, fix="bring back CODE_OF_CONDUCT.md, or record code_of_conduct: false",
              messages={"good": "code_of_conduct: true, and CODE_OF_CONDUCT.md is there",
                        "bad": "code_of_conduct: true, and CODE_OF_CONDUCT.md is missing",
                        "hint": "  bring it back from the commit that removed it (git log --diff-filter=D -- "
                                "CODE_OF_CONDUCT.md), or record code_of_conduct: false with /plinth:template-update"}),
        *(check(cid, f"the owner's .github still publishes {name} (answered {key})",
              states=("pass", "warn", "unknown", "info"), handoff="person", docs=BESIDE_DOCS, hosts=gh, needs=net,
              fix="publish the file from a public <owner>/.github, or add the repository's own",
              messages={"own": "{name} is the repository's own, which applies in place of the owner's",
                        "norepo": "{key}: true; whether the owner's .github repository still publishes {name} not "
                                  "verified (no --repo)",
                        "visibility": "{key}: true; whether {owner}/.github is public not verified ({why}), and "
                                      "GitHub inherits only from a public one",
                        "private": "{key}: true, and {owner}/.github is private or gone: GitHub inherits {name} only "
                                   "from a public .github repository, so this repository has none in effect",
                        "again": again,
                        "good": "{key}: true, and the owner's .github repository publishes {name}",
                        "unread": "{key}: true; whether the owner's .github repository still publishes it not "
                                  "verified (offline or API error)",
                        "gone": "{key}: true, and the owner's .github repository no longer publishes {name}: this "
                                "repository has none in effect"})
          for cid, key, name in OWNER_COPIES),
        check("FC-F06", "every plinth workflow pin names one commit", states=("warn", "unknown", "info"),
              handoff="agent", docs=STATIC, hosts=gh,
              fix="move every plinth uses: to the SHA the ci job calls, as the fix line says",
              messages={"unread": "plinth workflow pins not compared: {where} mentions uses in a form this checker "
                                  "does not read, and could pin coolbress/plinth at another commit",
                        "bad": "{line}",
                        "one": "  set every {repo} uses: to the one commit the ci job should call",
                        "fix": "  {line}   (moves it to the SHA the ci job calls)"}),
        check("FC-F09", "the adoption record is read", states=("info", "fail"), handoff="person", docs=ADOPTION_DOCS,
              not_keepable="an adoption record that keeps itself could keep anything it names, unread",
              fix="write .plinth-adoption.yml in the form the reference describes, or take the entry out",
              messages={"read": "{file} read: step {step}, {kept} kept by choice{due}",
                        "capped": "{file}: wall_due {due} is more than {days} days after started {started}; read as "
                                  "{cap}",
                        "unreadable": "{file} cannot be read ({why}): nothing in it is applied",
                        "invalid": "{file} is not valid: {why}; nothing in it is applied",
                        "unknown_id": "{file} keeps {id}, which names no check: that entry is not applied",
                        "not_keepable": "{file} keeps {id}, which cannot be kept ({why}): it is reported as found",
                        "expired": "{file} kept {id} until {until}, which has passed: it is reported as found"}),
        check("FC-F07", "the recorded host is one this checker reads", states=("unknown",), handoff="person",
              docs=GITLAB_DOCS, fix="pass --host github or --host gitlab",
              messages={"other": ".copier-answers.yml says host: {host}, which this checker does not read; read as "
                                 "github (pass --host to choose)"}),
    )


MACHINE_DOCS = f"{DOCS}#the-machines-items-and-the-merge-line"
# What none_found() prints: finding nothing is not a pass.
NONE_FOUND = "{what}; no other credential found by these rules; best effort, see the guide's list"


def _machine() -> tuple[dict, ...]:
    """Area G: this machine, read only when the skill asks (--sandbox, --plugins, --credentials)."""
    m = ("machine",)
    creds = "--credentials runs it; it reads this machine's logins, variables and git configuration, not the repository"

    def machine(cid: str, name: str, **kw) -> dict:
        kw.setdefault("needs", m)
        kw.setdefault("view_why", creds)
        return check(cid, name, docs=MACHINE_DOCS, view="opt-in:machine", ci_visible=False, **kw)
    return (
        machine("FC-G01", "this machine's Claude Code sandbox setting", states=("unknown", "info"), handoff="person",
                view_why="--sandbox runs it; it reads this machine's Claude Code settings, not the repository",
                fix="read the measured lines before turning the sandbox on; nothing in the repository changes it",
                messages={"on": "sandbox.enabled is true in {path}",
                          "unset": "sandbox not verified: sandbox.enabled is not true in {conf}/settings.json or "
                                   "settings.local.json, and /sandbox (Claude Code 2.1.278) does not write it there, "
                                   "so this cannot tell on from off",
                          "off": "  off: a `bash -c`, a `$(head -1 .env)`, a `grep -r` that names no file, or a script "
                                 "that opens `.env` itself still reads it; the sandbox is what closes those",
                          "gh": "  on, macOS (measured on Claude Code 2.1.278): `gh` stops working, because the sandbox "
                                "enforces the floor's deny `Read(~/.config/gh/**)` against `gh` itself; its fix, mask "
                                "mode, is ignored in a repository's .claude/settings.json and on macOS blocks like deny "
                                "even from user settings, so no project setting fixes it: anthropics/claude-code#95135 "
                                "and anthropics/claude-code#67105 track it upstream",
                          "uvx": "  on, macOS: /plinth:new-project stops at `uvx --from copier copier`: ~/.cache/uv is "
                                 "not writable, and with UV_CACHE_DIR moved to a writable path uv panics reading the "
                                 "system proxy configuration",
                          "other": "  Linux, WSL2 and native Windows: not measured",
                          # #1107: read only when sandbox.enabled true was, and an INFO at most: FC-G01 cannot
                          # tell on from off otherwise. The keys' meaning is Claude Code 2.1.335's settings schema.
                          "escape": "  sandbox.allowUnsandboxedCommands is not false in the settings read here (Claude "
                                    "Code's default is true): a command can ask to run outside the sandbox (the "
                                    "dangerouslyDisableSandbox parameter); false makes Claude Code ignore that ask",
                          "sealed": "  sandbox.allowUnsandboxedCommands is false in {path}: a command's ask to run "
                                    "outside the sandbox is ignored",
                          "excluded": "  sandbox.excludedCommands in {path} names commands that run outside the sandbox "
                                      "whatever sandbox.allowUnsandboxedCommands says; the names are not shown",
                          "keys": "  inside the sandbox, the settings read here do not deny reading all of ~/.ssh, "
                                  "~/.aws, ~/.config/gcloud and ~/.azure (sandbox.filesystem.denyRead, or Read(...) deny "
                                  "rules), where SSH and cloud keys are kept",
                          "keys_ok": "  inside the sandbox, the settings read here deny reading ~/.ssh, ~/.aws, "
                                     "~/.config/gcloud and ~/.azure",
                          "keys_unsure": "  inside the sandbox, whether the settings read here deny reading ~/.ssh, "
                                         "~/.aws, ~/.config/gcloud and ~/.azure is not verified: a path in "
                                         "sandbox.filesystem.allowRead or denyRead, or in a Read(...) deny rule, that "
                                         "may cover one of them holds a wildcard or a $, resolves elsewhere through a "
                                         "symbolic link, or names it in other letter case",
                          # Keys that undo the rest (the settings reference, read with each line above).
                          "fs_off": "  sandbox.filesystem.disabled is true in {path}: sandboxed commands read and write "
                                    "the whole filesystem (macOS, Linux and WSL), so no denyRead or Read(...) deny is "
                                    "enforced inside the sandbox",
                          "fallback": "  sandbox.failIfUnavailable is not true in the settings read here (Claude Code's "
                                      "default is false): if the sandbox cannot start, commands run outside it after a "
                                      "warning",
                          "hard": "  sandbox.failIfUnavailable is true in {path}: Claude Code stops at start if the "
                                  "sandbox cannot start"}),
        machine("FC-G02", "each plugin from the plinth marketplace is at its pin", states=("warn", "unknown", "info"),
                handoff="person",
                view_why="--plugins runs it; it reads this machine's installed Claude Code plugins, not the repository",
                fix="run the claude plugin update line the WARN names",
                messages={"unread": "plugins not checked: {path} not read ({err})",
                          "shape": "plugins not checked: {path} is not in the shape read here (version 2 with a "
                                   "plugins map)",
                          "market": "plugins not checked: the plinth marketplace's copy and its marketplace.json not "
                                    "read through {path} ({err})",
                          "norecord": "{pid} not checked: no install record read",
                          "nopin": "{pid} ({where}) not checked: {how}",
                          "noinstall": "{pid} ({where}) not checked: its install records no full {how}",
                          "bad": "{pid} ({where}) is behind its pin: installed {how} {have}, the plinth marketplace "
                                 "pins {want}; its skills may report \"Path not found\". fix: {fix}",
                          "current": "at the plinth marketplace's pin: {names}",
                          "other": "plugins from another marketplace, outside what plinth compares: {names}"}),
        # #1107 (2026-12-03): `delete_repo` and `admin:org` are named in the same line, not an id each: one
        # fact, the login can do more than the work needs. `admin:repo_hook` is not: GitHub's scope table
        # says classic `repo` already grants repository hooks.
        machine("FC-G03", "the agent's login lists no scope that changes the workflows, deletes a repository or "
                "runs an organization",
                states=("warn", "unknown", "info"), handoff="person", needs=("machine", "gh"),
                fix="give the agent a token without the workflow scope: the setup needs it only until the first "
                    "pull request is merged",
                messages={"noactive": "the permissions of the agent's gh login not verified: `gh auth status --json "
                                      "hosts` could not be read or names no active github.com account",
                          "unread": "the permissions of the agent's gh login ({login}) not verified: the scopes `gh "
                                    "auth status` lists for it could not be read{aside}",
                          "none": "the permissions of the agent's gh login ({login}) not verified: `gh auth status` "
                                  "lists no scopes for it (a fine-grained token lists none){aside}",
                          "bad": "the agent's gh login ({login}) holds `workflow`: it can push a change to "
                                 "`.github/workflows/`, the checks included{aside}",
                          **SCOPE_MESSAGES,
                          "hint": "  once the first pull request is merged, give the agent a token without it: "
                                  "docs/how-to/give-the-agent-a-token.md",
                          "now": "  the first pull request is merged: give the agent a token without it now: "
                                 "docs/how-to/give-the-agent-a-token.md",
                          "good": "the agent's gh login ({login}) lists its scopes without `workflow`{aside}",
                          "glab": "the permissions of the agent's glab login not verified: glab's token scopes are "
                                  "not read here"}),
        machine("FC-G04", "no token variable is set in this environment", states=("warn", "info"), handoff="person",
                fix="remove the variable where it is set, then restart Claude Code",
                messages={"bad": "{var} is set in this environment: {cli}, and the git push it serves, use it before "
                                 "any stored login",
                          "hint": "  remove {var} where it is set (a shell startup file), then restart Claude Code"}),
        machine("FC-G05", "no variable moves the gh or git configuration read", states=("unknown",), handoff="agent",
                fix="unset the variable, then run the check again",
                messages={"set": "{var} is set: the gh or git configuration read without it was not read, and the "
                                 "agent can unset it"}),
        machine("FC-G06", "the CLI stores one login for the host", states=("warn", "unknown", "info"),
                handoff="person", needs=("machine", "gh"),
                fix="keep only the account that holds the agent's token; log out each of the others",
                messages={"glab": "the login glab stores for gitlab.com not verified: glab's configuration is not "
                                  "read here; `glab auth status --hostname gitlab.com` shows it",
                          "unread": "accounts stored in gh not verified: `gh auth status --json hosts` could not be "
                                    "read",
                          "many": "gh stores {n} accounts for github.com (active: {active}): each is one `gh auth "
                                  "switch` away",
                          "keep": "  keep only the account that holds the agent's token; log out each of the others:",
                          "logout": "  gh auth logout --hostname github.com --user {login}",
                          "beside": "gh stores 1 account for github.com ({login}) besides {vars}: unsetting the "
                                    "variable uses it",
                          "keepone": "  keep one: the agent's token stored in gh with the variable removed, or gh auth "
                                     "logout --hostname github.com --user {login}",
                          "none": NONE_FOUND}),
        machine("FC-G07", "git asks no credential helper but the CLI's for the host",
                states=("warn", "unknown", "info"), handoff="person", needs=("machine", "files"),
                fix="delete the other helper's entry for the host, then clear the list with an empty helper before "
                    "the CLI's",
                messages={"unread": "git credential helpers not verified: `git config` could not be read",
                          "url": "git config [{section} \"{shown}\"] not verified: its URL could not be parsed, so "
                                 "whether it applies to {name} is unknown",
                          "bad": "git has {n} credential helper{s} for {name} besides {cli}'s: {others} (`git config "
                                 "--show-origin --get-regexp 'credential.*helper'` shows where)",
                          "hint": "  one listed before {cli}'s, or any while {cli} has no login, answers the push; one "
                                  "listed after {cli}'s was seen storing the credential a push succeeded with. Delete "
                                  "its {name} entry, then clear the list with an empty `helper =` before {cli}'s under "
                                  "`[credential \"https://{name}\"]` in ~/.gitconfig",
                          "none": NONE_FOUND}),
        machine("FC-G08", "git config sends no Authorization header to the host", states=("warn",), handoff="person",
                needs=("machine", "files"), fix="remove the http.extraHeader entry that names the host",
                messages={"bad": "git config sends an Authorization header to {name} (http.extraHeader): `git config "
                                 "--show-origin --get-regexp extraheader` shows where"}),
        machine("FC-G09", "~/.netrc holds no login for the host", states=("warn", "unknown", "info"), handoff="person",
                fix="delete the host's entry (or the default one) from ~/.netrc",
                messages={"unread": "{netrc} not verified: it exists and could not be read",
                          "quote": "{netrc} not verified: a quoted token is not closed",
                          "shape": "{netrc} not verified: a token sequence this reader does not place (a stray word, "
                                   "a keyword without its value, or macdef)",
                          "bad": "{netrc} holds a login for {name} (or a default one): git over HTTPS uses it",
                          "none": NONE_FOUND}),
        machine("FC-G10", "the SSH keys that push", states=("unknown", "info"), handoff="person",
                fix="read the host's SSH key and deploy key settings; this machine cannot tell which keys push",
                messages={"github": "SSH keys not verified here: GitHub's Settings → SSH and GPG keys, and the "
                                    "repository's Deploy keys, say which keys push; see "
                                    "docs/how-to/give-the-agent-a-token.md",
                          "gitlab": "SSH keys not verified here: GitLab's Preferences → SSH Keys, and the project's "
                                    "Deploy keys, say which keys push",
                          "askpass": "  not read either: a program named by GIT_ASKPASS or core.askPass, a token saved "
                                     "in any other file"}),
        machine("FC-G11", "no production database URL is within the agent's reach",
                states=("warn", "unknown", "info"), handoff="person", needs=("machine", "files"),
                view_why="--credentials runs it; it reads this machine's environment and Claude Code settings beside "
                         "the repository's .env* files and .claude settings",
                not_keepable="a command run against a production database can change or delete its data, which "
                             "cannot be undone and reaches every user of it",
                fix="keep the production URL only in the host's settings and use a local database for work",
                messages={"bad": "a production database URL is within the agent's reach: {where}",
                          "hint": "  {fix}; {db}",
                          "unread": "{rel} not verified: it could not be read",
                          "json": "{shown} not verified: it could not be read as JSON",
                          "env": "{shown} not verified: its env is not an object",
                          "none": "no production database URL found in this environment, the repository's .env* "
                                  "files or the env of .claude/settings*.json (the repository's and the user's); best "
                                  "effort: shell profile files, other files and schemes other than postgres:// and "
                                  "postgresql:// are not read"}),
        machine("FC-G12", "no plugin from the plinth marketplace is one it no longer lists",
                states=("warn",), handoff="person",
                view_why="--plugins runs it; it reads this machine's installed Claude Code plugins, not the repository",
                fix="run the claude plugin uninstall line the WARN names",
                messages={"replaced": "{pid} ({where}) left the plinth marketplace in {left}, replaced by {replaced}; "
                                      "Claude Code reports it \"not found in marketplace\" until it is uninstalled. "
                                      "fix: {fix}",
                          "retired": "{pid} ({where}) left the plinth marketplace in {left}; Claude Code reports it "
                                     "\"not found in marketplace\" until it is uninstalled. fix: {fix}",
                          "gone": "{pid} ({where}) is not in the plinth marketplace; Claude Code reports it \"not "
                                  "found in marketplace\" until it is uninstalled. fix: {fix}"}),
        # What merged work leaves on this machine (#1230): read with --credentials, experimental.
        machine("FC-G13", "no remote-tracking ref is left for a branch the remote deleted",
                states=("warn", "unknown", "info"), handoff="person", needs=("machine", "git", "network"),
                lifecycle="experimental",
                fix="git config fetch.prune true once, or git fetch --prune",
                messages={"bad": "{count} remote-tracking ref{s} for branches origin no longer has (fetch.prune {prune})",
                          "fix": "  git config fetch.prune true   (once; or git fetch --prune now)",
                          "none": "no remote-tracking ref is left for a deleted branch (fetch.prune {prune})",
                          "unread": "remote-tracking refs not counted: {why}"}),
        machine("FC-G14", "no local branch is left whose pull request was merged",
                states=("warn", "unknown", "review", "info"), handoff="person", needs=("machine", "git", "network"),
                lifecycle="experimental", fix="delete the branch: its pull request merged it",
                messages={"bad": "local branch {branch}: its pull request is merged at this tip, and the remote no "
                                 "longer has it: git branch -d {quoted}   (git refuses it while the branch's commits "
                                 "are not in its upstream or HEAD, as after a squash merge: then check it first)",
                          "beyond": "local branch {branch}: its pull request is merged, and this tip is not the merged "
                                    "head",
                          "kept": "local branch {branch}: its pull request is merged at this tip, and the remote still "
                                  "has the branch",
                          "none": "no local branch is left whose pull request was merged",
                          "unread": "local branches not judged: {why}"}),
        machine("FC-G15", "no worktree is left on a branch whose pull request was merged",
                states=("warn", "unknown", "review", "info"), handoff="person", needs=("machine", "git", "network"),
                lifecycle="experimental", fix="remove the worktree: its branch's pull request merged it",
                messages={"bad": "worktree {path} ({branch}): its pull request is merged at this tip, the remote no "
                                 "longer has the branch, and nothing is left there: git worktree remove {quoted}",
                          "left": "worktree {path} ({branch}): its pull request is merged, and {what}: check it first",
                          "beyond": "worktree {path} ({branch}): its pull request is merged, and this tip is not the "
                                    "merged head",
                          "kept": "worktree {path} ({branch}): its pull request is merged at this tip, and the remote "
                                  "still has the branch",
                          "gone": "worktree {path}: its folder is not where git recorded it, and its record may hold "
                                  "refs or history: check it first (git worktree repair re-links a folder that moved)",
                          "none": "no worktree is left on a branch whose pull request was merged",
                          "unread": "worktrees not judged: {why}"}),
        # Claude Code's own settings on this machine (#1107): read with --sandbox, experimental.
        # An INFO, never a WARN (#1107, measured on Claude Code 2.1.335): the key in the user's
        # settings.json starts `claude --dangerously-skip-permissions` in the default mode, silently,
        # but any program run as the same user can edit that file. Managed settings sit where such a program
        # cannot write; whether the key stops the mode there was not measured, so no line says it is locked.
        machine("FC-G16", "Claude Code's settings turn the bypass-permissions mode off", states=("unknown", "info"),
                handoff="person", lifecycle="experimental",
                view_why="--sandbox runs it; it reads this machine's Claude Code settings, not the repository",
                fix="set permissions.disableBypassPermissionsMode to \"disable\" in ~/.claude/settings.json (it applies to every "
                    "project on this machine)",
                messages={"bad": "Claude Code's bypass-permissions mode is not turned off for every project on this machine: "
                                 "no settings file read sets "
                                 "permissions.disableBypassPermissionsMode to \"disable\" ({read}; a managed policy "
                                 "delivered another way is not read); the 2025 s1ngularity malware ran AI CLIs in that "
                                 "mode to hunt for secrets",
                          "hint": "  set permissions.disableBypassPermissionsMode to \"disable\" in {conf}/settings.json, "
                                  "inside its permissions object if it has one: it applies to every project on this "
                                  "machine; undo by taking the key out",
                          "limit": "  it stops a plain `claude -p --dangerously-skip-permissions` (the session starts "
                                   "in the default mode, without saying so; an interactive start was not measured); a program running as you can edit that file "
                                   "first; managed settings, which an administrator sets, are a place such a "
                                   "program cannot edit",
                          "good": "permissions.disableBypassPermissionsMode is \"disable\" in {where}",
                          "unread": "{shown} not verified: it could not be read as JSON"}),
        # #1107: in ~/.claude.json a value moved to ${VAR} moves to a shell profile the same user's programs
        # read as well, so the line is an INFO in the machine view that says so; a tracked .mcp.json is FC-B21.
        machine("FC-G17", "no MCP server in ~/.claude.json holds a secret in plain text", states=("unknown", "info"),
                handoff="person", lifecycle="experimental",
                view_why="--sandbox runs it; it reads this machine's ~/.claude.json, not the repository",
                fix="move the value into an environment variable and write ${VAR} in its place",
                messages={"bad": "{file}: MCP server {server}, {where} {key} holds a value in plain text, not a "
                                 "${{VAR}} reference; the value is not shown",
                          "limit": "  moving it to ${{VAR}} keeps it out of a file that is copied or shared; the "
                                   "variable is set in a shell profile that programs running as you read as well",
                          "none": "no MCP server in {file} holds a secret in plain text; best effort: a key whose name "
                                  "does not say token, secret, key, password or auth, arguments and URLs are not read",
                          "unread": "{file} not verified: it could not be read as JSON"}),
        # #1107: nearly every MCP server's install line is `npx -y <package>`, and a pin leaves the
        # package's own dependencies unpinned, so a WARN would fire with nothing worth doing: one INFO
        # count in the machine view, which says that limit.
        machine("FC-G18", "the MCP servers ~/.claude.json starts with npx or uvx name an exact version",
                states=("unknown", "info"), handoff="person", lifecycle="experimental",
                view_why="--sandbox runs it; it reads this machine's ~/.claude.json, not the repository",
                fix="write the package with an exact version: npx -y <package>@<version>, uvx <package>@<version>",
                messages={"bad": "{file}: {n} of {total} MCP servers started with npx or uvx name no exact version "
                                 "({servers}): each start may fetch a newer release; an exact version fixes the "
                                 "package, not the packages it depends on",
                          "none": "every MCP server in {file} started with npx or uvx names an exact version "
                                  "({total} read); best effort: other launchers and wrapper scripts are not read",
                          "unread": "{file}'s MCP server versions not verified: it could not be read as JSON"}),
    )


RECORDS_DOCS = f"{DOCS}#the-records"


def _records() -> tuple[dict, ...]:
    """Area R: the issue and pull-request records, read by scripts/records-check.py
    with --records only (#1108); the default run and CI never read them."""
    def rec(cid: str, name: str, handoff: str = "agent", hosts: tuple = ("github",), needs: tuple = ("network",),
            **kw) -> dict:
        # Read only with --records, which CI never passes: the records take minutes.
        return check(cid, name, docs=RECORDS_DOCS, hosts=hosts, needs=needs, ci_visible=False, handoff=handoff, **kw)
    msg = {"line": "{msg}"}
    return (
        rec("FC-R00", "the records were read", states=("info", "unknown"), fix="",
            messages={**msg, "notrun": "the records not read: {why}"}),
        rec("FC-R01", "no home path is in a record", states=("pass", "warn"),
            fix="edit the record so it names no home folder", messages=msg),
        rec("FC-R02", "every reversal an issue states in the words read is said on the issue it reverses",
            states=("pass", "review", "unknown"), handoff="person", lifecycle="experimental",
            fix="add a dated reversed-by line to the earlier issue's Decisions, or its ending when closed", messages=msg),
        rec("FC-R05", "no decisions-page line cites a record that says, after the line's date, a later issue reversed it",
            states=("pass", "review", "unknown", "info"), handoff="person", lifecycle="experimental",
            fix="cite the later record on the line, or rewrite it as what now holds", messages=msg),
        rec("FC-R08", "no two open issues share most of their title words, unless one names the other or is its parent",
            states=("pass", "review", "unknown", "info"), handoff="person", lifecycle="experimental",
            fix="close one as a duplicate of the other, or name the other (#N) in one and say how it differs", messages=msg),
        rec("FC-R10", "no open issue has every acceptance criterion ticked or a merged pull request that closes it, "
            "unless it says why it stays open", states=("pass", "review", "unknown", "info"), handoff="person",
            lifecycle="experimental", fix="close the issue with its ending, or write why it stays open", messages=msg),
        rec("FC-R09", "every decision the last project story showed still holds", states=("pass", "warn", "info", "unknown"),
            handoff="person", lifecycle="experimental",
            fix="restore the record's Decided line, or add a dated reversed-by line to it", messages=msg),
        rec("FC-R03", "every parent's state agrees with its sub-issues", states=("pass", "review", "unknown"),
            handoff="person", lifecycle="experimental", fix="close the parent with its ending, or write why it stays open",
            messages=msg),
        rec("FC-R04", "every completed issue's unticked criteria have a reason in its ending",
            states=("pass", "review", "unknown"), handoff="person", lifecycle="experimental",
            fix="add the reason to the issue's ending", messages=msg),
        rec("FC-R18", "no open issue ready for an agent holds a question with no default in Not sure yet",
            states=("pass", "review", "unknown"), handoff="person", lifecycle="experimental",
            fix="write each answer or default in the issue, or move it to needs-info", messages=msg),
        rec("FC-R19", "no record says who did the work rather than what was done and decided",
            states=("pass", "info", "unknown"), handoff="person", lifecycle="experimental",
            fix="write the fact or a dated decision in place of who did the work", messages=msg),
        rec("FC-R06", "no bare #N in CHANGELOG.md follows another repository's reference",
            states=("pass", "review", "info"), handoff="person", lifecycle="experimental", hosts=("github", "gitlab"),
            needs=("files",), fix="write the repository in front of the number (owner/name#N)", messages=msg),
        rec("FC-R07", "a CHANGELOG.md with releases has tags", states=("pass", "review", "info"), handoff="person",
            lifecycle="experimental", hosts=("github", "gitlab"), needs=("files", "git"),
            fix="tag each release, or write why not", messages=msg),
        rec("FC-R11", "every completed task or bug has its ending", states=("pass", "warn", "unknown"),
            fix="write the ending the repository's conventions name into the issue", messages=msg),
        rec("FC-R12", "every reference resolves, and every body is under GitHub's limit",
            states=("pass", "warn", "unknown"), fix="point the reference at a record that exists, or shorten the body",
            messages=msg),
        rec("FC-R13", "every merged pull request carries the AI trailer", states=("pass", "review", "unknown"),
            fix="", messages=msg),
        rec("FC-R14", "completed issues' unticked criteria, for a person to read", states=("info", "unknown"),
            fix="", messages=msg),
        rec("FC-R15", "no record hides text: invisible characters or HTML comments", states=("pass", "warn", "info"),
            fix="remove the invisible characters from the record", messages=msg),
        rec("FC-R16", "no home path in a live revision of the edit history, or in a comment",
            states=("pass", "warn", "unknown", "info"), handoff="person", lifecycle="experimental",
            fix="delete the revision in the web UI (the edited menu, Delete revision), or edit the comment",
            not_keepable="a revision in the edit history is public to everyone who can read the repository",
            messages=msg),
        rec("FC-R17", "no record names a private repository of this owner, or one not visible to this login",
            states=("pass", "warn", "unknown", "info"), handoff="person", lifecycle="experimental",
            fix="edit the record so it names no private repository (a person deletes its old revisions in the web UI)",
            not_keepable="a private repository's name in a public record is read by everyone who can read it",
            messages=msg),
    )


REGISTRY = _registry(
    *_documents(),
    *_agent(),
    *_project(),
    *_ci(),
    *_wall(),
    *_plinth(),
    *_machine(),
    *_records(),
)

# The run, as emit() records it: one result per line printed, in order, and
# the --verdicts lines they make (tests/check-messages.sh reads the last one).
results: list[dict] = []
verdicts: list[str] = []
TRACE = os.environ.get("FLOOR_CHECK_TRACE")   # the tests: one `<id> <state>\t<printed line>` line per result
HERE = "cannot be read here"                   # an unknown no change to this machine or repository clears (#1002)
ADMIN_READER = "/plinth:floor-check with a login that administers the repository"   # who reads a review


def emit(cid: str, state: str, msg_key: str, values: dict | None = None, *,
         reason: str | None = None, reader: str | None = None) -> None:
    """Report one result of check `cid`: `state` one it declares, the message
    its entry's `msg_key` with `values` filled in. An unknown says why (`reason`; HERE marks one
    no change clears), a review who reads it (`reader`)."""
    e = REGISTRY[cid]
    assert state in e["states"], (cid, state)
    assert (state == "unknown") == (reason is not None), (cid, state, reason)
    assert (state == "review") == (reader is not None), (cid, state, reader)
    msg = e["messages"][msg_key].format(**(values or {}))
    k = adoption_record.kept.get(cid) if state in ("fail", "warn") else None
    # A finding the adoption record keeps (#1112) is said, as an INFO, and not counted.
    if k is not None:
        msg = f"kept by choice ({k['reason']}): {msg}"
    r = {"id": cid, "state": "info" if k else state, "msg": msg, "reason": reason, "reader": reader, "key": msg_key,
         "kept": None if k is None else {"reason": k["reason"], "why": k["why"], "path": k["path"],
                                         "until": k.get("until"), "was": state}}
    results.append(r)
    verdicts.extend(render.verdict_lines(r))
    line = render.render_text(r)
    if core.out_format == "text":
        print(line)
    if TRACE:
        with open(TRACE, "a", encoding="utf-8") as t:
            t.write(f"{cid} {'kept' if k else state}\t{line.splitlines()[0]}\n")


# Whether plinth's door made the repository read (its .copier-answers.yml): set
# by main. Where it did not, plinth's own conventions are a suggestion (#1117).
DOOR_MADE = True
# Neither Python nor JavaScript in the repository read (#1117): set by main.
# python-ci.yml cannot run there, so the lines that send it there do not apply.
NO_LANGUAGE = False


def suggest(cid: str, key: str, values: dict, state: str = "warn") -> None:
    """A finding about one of plinth's own conventions: <state> on a
    repository the door made, an INFO saying it is a suggestion elsewhere."""
    emit(cid, state if DOOR_MADE else "info", key, values)
    if not DOOR_MADE:
        emit(cid, "info", "notdoor")


def verdict(cid: str, cond: bool, values: dict | None = None, bad: str = "fail") -> bool:
    """A two-way check: `good` when cond holds, else `bad` (fail, or warn)."""
    emit(cid, "pass" if cond else bad, "good" if cond else "bad", values)
    return cond


# The areas this one calls that read it at import time load after it (#1521).
from . import adoption_record, render
