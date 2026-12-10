"""floor-check: The wall: the rulesets, the settings beside them and the template drift.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import datetime
import fnmatch
import importlib
import json
import os
import re
import shlex
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from . import (
    adoption_record,
    core,
    experimental,
    leftovers,
    provenance,
    registry,
    render,
    web,
)

# ── the wall ──────────────────────────────────────────────────────────────


def labels_file() -> Path | None:
    """`labels.txt`, the list the door creates from. Beside this file in CI,
    where python-ci.yml downloads both from the same plinth commit; one level up
    in a checkout, where it sits at the repository root."""
    here = Path(__file__).resolve().parent.parent
    for c in (here / "labels.txt", here.parent / "labels.txt"):
        if c.is_file():
            return c
    return None


def check_labels(repo: str, network: bool) -> None:
    """Which labels the door creates does this repository not have?

    Names only: a colour or description that drifted is not worth a line, and
    the door's `--force` fixes it on the next run anyway. Never a FAIL --
    `ci / floor-check` passes `--repo` in every consumer's CI, so a FAIL here
    would block merges over a label, and a label is a convenience, not a wall
    stone (#78)."""
    f = labels_file()
    if f is None:
        registry.emit("FC-E05", "unknown", "nofile", reason="labels.txt not found")
        return
    want = [ln.split("|")[0] for ln in render.read(f).splitlines()
            if ln.strip() and not ln.lstrip().startswith("#")]
    colour = {ln.split("|")[0]: ln.split("|")[1] for ln in render.read(f).splitlines()
              if ln.strip() and not ln.lstrip().startswith("#")}
    data = web.api(f"repos/{repo}/labels?per_page=100", network, paginate=True)
    if data is web.ERROR or not isinstance(data, list):
        # Unreadable is not empty. Reporting every label missing because the API
        # failed is the fail-open case in reverse, and just as useless.
        registry.emit("FC-E05", "unknown", "unread", reason="labels not read")
        return
    have = {e.get("name") for e in data if isinstance(e, dict)}
    missing = [n for n in want if n not in have]
    if not missing:
        registry.emit("FC-E05", "pass", "good", {"count": len(want)})
        return
    registry.suggest("FC-E05", "bad", {"missing": ", ".join(missing)})
    for n in missing:
        registry.emit("FC-E05", "info", "gh", {"name": n, "repo": repo, "colour": colour[n]})


# The values GitHub documents for a code_scanning rule's thresholds, weakest
# first: `none` blocks nothing, `all` blocks on every alert. A live value at
# or above the expected one holds the wall.
THRESHOLDS = {
    "alerts_threshold": ["none", "errors", "errors_and_warnings", "all"],
    "security_alerts_threshold": ["none", "critical", "high_or_higher", "medium_or_higher", "all"],
}


def codeql_policy(data: dict) -> dict[str, str] | None:
    """The thresholds ruleset.json gives CodeQL, or None when it has no such rule."""
    for r in data["rules"]:
        for t in r.get("parameters", {}).get("code_scanning_tools", []) if r["type"] == "code_scanning" else []:
            if t.get("tool") == "CodeQL":
                return {k: t[k] for k in THRESHOLDS if k in t}
    return None


def check_codeql_policy(repo: str, branch: str, tools: list[dict], policy: dict[str, str] | None) -> None:
    """The live CodeQL rules' thresholds against the policy (#96). `none` on
    both is a rule that blocks nothing, and it read as "enforced (rule)".
    GitHub applies every rule that targets the branch, so with several the
    strictest live value is what governs; weaker is a FAIL, a value that
    cannot be read (or is not one GitHub documents) is not verified."""
    if policy is None:
        registry.emit("FC-E22", "unknown", "nopolicy", {"branch": branch}, reason="no --ruleset")
        return
    weak, unread, live = [], [], {}
    for field, order in THRESHOLDS.items():
        ranks = [order.index(t[field]) for t in tools if t.get(field) in order]
        want = policy.get(field)
        if not ranks or want not in order:
            unread.append(field)
            continue
        live[field] = order[max(ranks)]
        if max(ranks) < order.index(want):
            weak.append(f"{field}={live[field]} (expected {want})")
    if weak:
        registry.emit("FC-E22", "fail", "bad", {"branch": branch, "weak": ", ".join(weak)})
        for rid in sorted({t["ruleset_id"] for t in tools if t.get("ruleset_id")}):
            registry.emit("FC-E22", "info", "edit", {"repo": repo, "rid": rid})
    if unread:
        registry.emit("FC-E22", "unknown", "unread", {"branch": branch, "fields": ", ".join(unread)},
             reason="a threshold not read")
    if not weak and not unread:
        registry.emit("FC-E22", "pass", "good", {"branch": branch, "alerts": live["alerts_threshold"],
                                        "security": live["security_alerts_threshold"],
                                        "want_alerts": policy["alerts_threshold"],
                                        "want_security": policy["security_alerts_threshold"]})


# A private repository's wall is read against what its licences allow (#351,
# decided in #320): the code_scanning rule needs GitHub Code Security and push
# protection needs GitHub Secret Protection, both paid products that Team and
# Enterprise can buy and GitHub Pro cannot. Only `"private": true` in the
# repository's own answer counts: anything else is read as a public
# repository, where both are free and both are expected.
TURN_ON = ("On Team or Enterprise it can be turned on in the repository's Settings > Advanced Security, "
           "and may be billed")


def is_private(meta: dict) -> bool:
    return meta.get("private") is True


def hidden_security(repo: str, meta: dict, network: bool, actions_token: bool) -> str | None:
    """Why a private repository answers no security settings to a login that
    administers it, as far as this run can tell (#1002); None when that is not
    the case. GitHub gives the same empty answer for a plan without its paid
    products (measured on a personal account's private repository, #811) and
    for a token without the Administration permission, which is how plinth has
    the agent work after the first merge; `meta` carries the login's role,
    never the token's permissions. So "plan" (cannot be read here) only when
    the token is shown to read an admin-only setting, the Actions permissions;
    otherwise "token", plain not verified, with the fix line naming a token
    with Administration. Not read under --actions-token, whose answers on
    these items are INFOs left to the skill."""
    perms = meta.get("permissions")
    if actions_token or not (meta.get("security_and_analysis") is None and is_private(meta)
                             and isinstance(perms, dict) and perms.get("admin") is True):
        return None
    actions = web.api(f"repos/{repo}/actions/permissions", network)
    readable = isinstance(actions, dict) and actions.get("allowed_actions") in ("all", "local_only", "selected")
    return "plan" if readable else "token"


ADMIN_TOKEN_FIX = ("  run /plinth:floor-check again with a token that has the Administration permission (read): "
                   "GitHub answers a token without it as it answers a plan without the paid security products")


def product_status(meta: dict, *keys: str) -> str | None:
    """`enabled` or `disabled` as `security_and_analysis` answers for the
    product under any of `keys`, enabled first; None when it answers neither.
    None is not `disabled`: a token without repository administration gets no
    block at all, and a public repository's block has no code_security entry,
    so a missing answer says nothing about the product. What a private
    repository answers on each plan is not measured yet (#352)."""
    security = meta.get("security_and_analysis")
    entries = [security.get(k) for k in keys] if isinstance(security, dict) else []
    statuses = [e.get("status") for e in entries if isinstance(e, dict)]
    return next((s for s in ("enabled", "disabled") if s in statuses), None)


def check_push_protection(repo: str, meta: dict, actions_token: bool = False, hidden: str | None = None) -> None:
    """Is push protection on (#303)? `ci / secrets` reports a secret after the
    push, when it is already on GitHub; push protection refuses the push, for
    the secret formats GitHub knows. The door turns it on.

    Read from `security_and_analysis` in the repository itself, which a token
    without repository administration does not get: that is a SKIP, and so is
    an object with no readable status for it. Off is a WARN, never a FAIL:
    `ci / floor-check` is a required check in every consumer's CI, and a
    repository that passed before this item existed still passes.

    `ci / floor-check` runs on the Actions token, which never administers the
    repository, so there the unread settings would be a SKIP no consumer can
    clear, in every run. With --actions-token that one answer is an INFO
    naming who does read it; what the token does read is judged as ever.

    On a private repository it is expected only where GitHub Secret Protection
    is enabled (#351), read from the secret scanning status. Disabled there
    is an INFO naming the gap and `ci / secrets` in its place, with no call:
    turning it on is a purchase. Off with no secret scanning status is not
    verified."""
    security = meta.get("security_and_analysis")
    if security is None and actions_token:
        registry.emit("FC-E09", "review", "review", reader=registry.ADMIN_READER)
        return
    if hidden == "plan":
        # Measured on a personal account's private repository (#811): GitHub
        # leaves the settings out even for its administrator when no
        # security product is on offer there. Still not read, so a SKIP.
        registry.emit("FC-E09", "unknown", "plan", reason=registry.HERE)
        return
    if hidden == "token":
        registry.emit("FC-E09", "unknown", "token", reason="the security settings not answered")
        registry.emit("FC-E09", "info", "admin", {"line": ADMIN_TOKEN_FIX})
        return
    if security is None:
        registry.emit("FC-E09", "unknown", "unread", reason="the security settings not read")
        return
    entry = security.get("secret_scanning_push_protection") if isinstance(security, dict) else None
    status = entry.get("status") if isinstance(entry, dict) else None
    protection = product_status(meta, "secret_scanning") if is_private(meta) else "enabled"
    if status == "enabled":
        registry.emit("FC-E09", "pass", "good")
    elif protection == "disabled":
        registry.emit("FC-E09", "info", "gap", {"turn_on": TURN_ON})
    elif status == "disabled" and protection is None:
        registry.emit("FC-E09", "unknown", "nostatus", reason="no secret scanning status")
    elif status == "disabled":
        registry.emit("FC-E09", "warn", "bad")
        # The body the door sends, both fields: push protection is a part of
        # secret scanning. As JSON on stdin, the form set-security-setting.sh
        # writes and reads back, so it does not depend on how a gh version
        # reads `-f a[b][c]=v`.
        body = json.dumps({"security_and_analysis": {k: {"status": "enabled"}
                                                     for k in ("secret_scanning", "secret_scanning_push_protection")}})
        registry.emit("FC-E09", "info", "hint", {"repo": repo, "body": body})
        registry.emit("FC-E09", "info", "bypass")
    else:
        registry.emit("FC-E09", "unknown", "none", reason="no push protection status")


# The two routes plinth-template's SECURITY.md names (#747), by the line
# that opens each: the form on a public repository, an issue on a private one.
ROUTE_FORM = "Use the repository's private reporting form"
ROUTE_ISSUE = "Open an issue in this repository. It is private"


def check_security_route(root: Path, private: bool) -> None:
    """Does SECURITY.md send a reporter where this repository can take a
    report (#747)? A private repository is not offered the form, and a
    public repository's issues are public. An instance rendered before the
    template asked `visibility` and updated with `--defaults` gets `public`,
    the form, whatever the repository is (measured on a v1.32.0 instance,
    copier 9.18.2). A file naming neither route is someone's own: not judged."""
    f = root / "SECURITY.md"
    text = render.read(f) if f.is_file() else ""
    if private and ROUTE_FORM in text:
        registry.emit("FC-E10", "warn", "form")
        registry.emit("FC-E10", "info", "form_fix")
    elif not private and ROUTE_ISSUE in text:
        registry.emit("FC-E10", "warn", "issue")
        registry.emit("FC-E10", "info", "issue_fix")


def check_private_reporting(repo: str, meta: dict, network: bool, actions_token: bool = False,
                            root: Path | None = None) -> None:
    """Is private vulnerability reporting on (#747)? SECURITY.md sends a
    reporter to Security → Report a vulnerability, and the form is off until
    someone turns it on. The door does, on a public repository.

    A private repository is not offered it: on a private repository of a
    personal account on GitHub Free, GET and PUT of the setting both answered
    404 on 2026-10-31, where a public repository of the same account answered
    `{"enabled": true}` with the same token (GitHub Docs: "Owners and
    administrators of public repositories"). Other plans are not measured.
    There SECURITY.md names the route that works, so it is an INFO.
    Off is a WARN with the call; an answer that is not read is a SKIP, or
    with --actions-token an INFO left to the skill (the Actions token is not
    known to read it, which is not measured either)."""
    if root is not None and meta.get("private") in (True, False):
        check_security_route(root, is_private(meta))
    if is_private(meta):
        registry.emit("FC-E11", "info", "private")
        return
    got = web.api(f"repos/{repo}/private-vulnerability-reporting", network)
    enabled = got.get("enabled") if isinstance(got, dict) else None
    if enabled is True:
        registry.emit("FC-E11", "pass", "good")
    elif enabled is False:
        registry.emit("FC-E11", "warn", "bad")
        registry.emit("FC-E11", "info", "hint", {"repo": repo})
    elif actions_token:
        registry.emit("FC-E11", "review", "review", reader=registry.ADMIN_READER)
    else:
        registry.emit("FC-E11", "unknown", "unread", reason="no answer read")


# Owners whose actions `github_owned_allowed` lets run (GitHub Docs, "Managing
# GitHub Actions settings for a repository": actions/* and github/*).
GITHUB_OWNED = {"actions", "github"}


def allowlist_allows(value: str, patterns: list[str]) -> bool:
    """Whether one of `patterns_allowed` matches `owner/repo[/path]@ref`.
    GitHub documents `*` as the wildcard (`monalisa/octocat@*`,
    `monalisa/*`); matched here as a shell pattern, case-insensitively, the
    way owner and repository names are. `coolbress/plinth/*` (the door's, for
    a reusable workflow at a path) and `<owner>/<repo>@*` (the door's release
    actions) are the two shapes measured to start a run."""
    v = value.lower()
    return any(isinstance(p, str) and not p.startswith("!") and fnmatch.fnmatchcase(v, p.lower()) for p in patterns)


def read_allowlist(repo: str, network: bool):
    """(permissions, allowed_actions, selected-actions) as GitHub answers
    them; (None, None, None) when not read. selected-actions is read only
    when the policy is `selected`."""
    perms = web.api(f"repos/{repo}/actions/permissions", network)
    allowed = perms.get("allowed_actions") if isinstance(perms, dict) else None
    selected = web.api(f"repos/{repo}/actions/permissions/selected-actions", network) if allowed == "selected" else None
    if allowed not in ("all", "local_only", "selected") or (allowed == "selected" and not isinstance(selected, dict)):
        return None, None, None
    return perms, allowed, selected


def refused_by(uses: list[tuple[str, int, str]], allowed: str, selected) -> tuple[list[tuple[str, int, str]], list[str]]:
    """The uses (file, line, value; no docker:// image, no local ./ path)
    the policy refuses, and its patterns_allowed."""
    if allowed == "all":
        return [], []
    if allowed == "local_only":
        return list(uses), []
    assert isinstance(selected, dict)
    listed = selected.get("patterns_allowed")
    patterns = [p for p in listed if isinstance(p, str)] if isinstance(listed, list) else []
    owned = selected.get("github_owned_allowed") is True
    return [(f, n, v) for f, n, v in uses
            if not (owned and v.split("/", 1)[0].lower() in GITHUB_OWNED) and not allowlist_allows(v, patterns)], patterns


def print_refused_actions(root: Path, repo: str | None, network: bool = True) -> int:
    """--print-refused-actions (#1018): for template-update.sh's archetype
    move, run on the rehearsal of the move. The door allows only the actions
    of the archetype it renders (new-project.sh), and a move changes files,
    not the setting. One line per finding on stdout: `refused: <file> line
    <n> <action>` for each use the allowlist refuses, then `allow: <command>`,
    the gh call that allows them (patterns_allowed is replaced as a whole, so
    it carries the patterns already there, in the -f form new-project.sh
    uses, which reads nothing from stdin: with-admin-token.sh reads the token
    from stdin when there is no terminal); `allowed: <n>` when every use
    starts; `skip: <why>` for what is not judged (an image, a uses: this
    checker cannot read, a blocking pattern). Exit 1 with the reason on
    stderr when the allowlist is not read."""
    if not repo:
        print("no --repo: the Actions allowlist is a repository's setting", file=sys.stderr)
        return 1
    uses: list[tuple[str, int, str]] = []
    skips: list[str] = []
    for p in leftovers.workflow_files(root):
        rel = p.relative_to(root).as_posix()
        for n, v, readable in leftovers.iter_uses(render.read(p)):
            if not readable:
                skips.append(f"{rel} line {n}: a uses: in a form this checker does not read")
            elif v.startswith("docker://"):
                skips.append(f"{rel} line {n} {v}: whether the allowlist lets an image run is not judged")
            elif not v.startswith("./"):
                uses.append((rel, n, v))
    perms, allowed, selected = read_allowlist(repo, network)
    if perms is None:
        print("GitHub gave no answer this checker reads; a login with repository administration reads it", file=sys.stderr)
        return 1
    if perms.get("enabled") is False:
        print("skip: GitHub Actions is turned off on this repository: no workflow runs")
        return 0
    refused, patterns = refused_by(uses, allowed, selected)
    blocking = [p for p in patterns if p.startswith("!")]
    if blocking and uses:
        skips.append("it carries the blocking pattern" + ("s " if len(blocking) > 1 else " ") + ", ".join(blocking)
                     + ", and GitHub documents no order between blocking and allowing patterns")
    for s in skips:
        print(f"skip: {s}")
    for f, n, v in refused:
        print(f"refused: {f} line {n} {v.split('@', 1)[0]}")
    if not refused:
        if not skips:
            print(f"allowed: {len(uses)}")
        return 0
    if allowed != "selected":
        print(f"allow: gh api -X PUT repos/{repo}/actions/permissions -F enabled=true -f allowed_actions=selected")
        return 0
    assert isinstance(selected, dict)
    add = sorted({v.split("@", 1)[0] + "@*" for _, _, v in refused})
    words = ["gh", "api", "-X", "PUT", f"repos/{repo}/actions/permissions/selected-actions",
             "-F", f"github_owned_allowed={'true' if selected.get('github_owned_allowed') is True else 'false'}",
             "-F", f"verified_allowed={'true' if selected.get('verified_allowed') is True else 'false'}"]
    for pat in [*patterns, *add]:
        words += ["-f", f"patterns_allowed[]={pat}"]
    print("allow: " + " ".join(shlex.quote(w) for w in words))
    return 0


def check_actions_allowlist(root: Path, repo: str, network: bool, actions_token: bool = False) -> None:
    """Would every action the workflows use start (#747)? The door lets only
    GitHub-owned actions and the patterns it names run. A `uses:` outside
    them ends its run in startup_failure: no job, no check name, and no
    message saying why (the door's first release on a tag did, before #747).
    `copier update` changes files, not this setting, so a repository made
    before a template began to use an action learns of it here.

    Read: actions/permissions and its selected-actions, which need repository
    administration; a token without it is a SKIP, or with --actions-token an
    INFO left to the skill. The workflows are the local checkout's, as for
    the pins. A local `./` action is the repository's own and allowed; a
    `docker://` image is not judged (SKIP), since what the policy does with
    one is not measured. A `uses` the line pattern cannot read (iter_uses)
    is a SKIP that names its line, and the all-actions PASS is not printed
    beside it, as check_action_pins does: it could name a refused action.
    A `!` pattern blocks what it matches (#756). GitHub's page shows it
    beside allowing patterns (`space-org/*, !space-org/action@*`) but gives
    no order between them or against github_owned_allowed, so a policy that
    carries one is a SKIP naming it, and never the all-actions PASS. An
    action no allowing pattern matches is still refused: `!` only blocks.
    WARN, never FAIL, as push protection."""
    if not network and not os.environ.get("FLOOR_CHECK_API_DIR"):
        return  # the wall's own SKIP says offline
    uses: list[tuple[str, int, str]] = []
    unread: list[tuple[str, int]] = []
    for p in leftovers.workflow_files(root):
        rel = p.relative_to(root).as_posix()
        for n, v, readable in leftovers.iter_uses(render.read(p)):
            if not readable:
                unread.append((rel, n))
            elif not v.startswith("./"):
                uses.append((rel, n, v))
    if not uses and not unread:
        return
    perms, allowed, selected = read_allowlist(repo, network)
    if perms is None:
        if actions_token:
            registry.emit("FC-E27", "review", "review", reader=registry.ADMIN_READER)
        else:
            registry.emit("FC-E27", "unknown", "unread", reason="the Actions permissions not read")
        return
    if perms.get("enabled") is False:
        registry.emit("FC-E27", "warn", "off")
        return
    docker = [(f, n, v) for f, n, v in uses if v.startswith("docker://")]
    uses = [(f, n, v) for f, n, v in uses if not v.startswith("docker://")]
    refused, patterns = refused_by(uses, allowed, selected)
    for f, n, v in docker:
        registry.emit("FC-E27", "unknown", "docker", {"file": f, "line": n, "value": v}, reason="an image not judged")
    for f in sorted({f for f, _ in unread}):
        lines = ", ".join(str(n) for g, n in unread if g == f)
        registry.emit("FC-E27", "unknown", "form", {"file": f, "lines": lines}, reason="uses in a form not read")
    blocking = [p for p in patterns if p.startswith("!")]
    if blocking and uses:
        registry.emit("FC-E27", "unknown", "blocking", {"s": "s" if len(blocking) > 1 else "", "patterns": ", ".join(blocking)},
             reason="a blocking pattern")
    if not refused:
        if uses and not unread and not blocking:
            registry.emit("FC-E27", "pass", "good", {"count": len(uses)})
        return
    registry.emit("FC-E27", "warn", "bad", {"refused": ", ".join(f"{f} line {n} {v.split('@', 1)[0]}" for f, n, v in refused)})
    if allowed != "selected":
        registry.emit("FC-E27", "info", "select", {"repo": repo})
        return
    assert isinstance(selected, dict)
    add = sorted({v.split("@", 1)[0] + "@*" for _, _, v in refused})
    body = json.dumps({"github_owned_allowed": selected.get("github_owned_allowed") is True,
                       "verified_allowed": selected.get("verified_allowed") is True,
                       "patterns_allowed": [*patterns, *add]})
    registry.emit("FC-E27", "info", "allow", {"repo": repo, "body": shlex.quote(body)})


# The archetypes that release from a `v*` tag, and get the door's tag
# ruleset (ruleset-tags.json, #772): every one but `web`, which deploys on
# green, and `dashboard`, which runs where it is started or deploys on green
# (#1069). The exception is named, not the list: the template owns the
# archetypes (tests/archetype-single-source.sh). `*-v*` is a uv workspace
# member's own tag, `<prefix>-v<version>` (#931), whatever its prefix.
TAG_NOT_RELEASING = ("web", "dashboard")
TAG_RULESET = {"name": "tags: v* and *-v* not moved or deleted", "target": "tag", "enforcement": "active",
               "bypass_actors": [],
               "conditions": {"ref_name": {"include": ["refs/tags/v*", "refs/tags/*-v*"], "exclude": []}},
               "rules": [{"type": "deletion"}, {"type": "update"}]}


def check_actions_token(repo: str, network: bool, actions_token: bool = False) -> None:
    """The token a workflow gets without naming permissions reads only, and
    no workflow approves a pull request: what the door sets (#772) instead of
    GitHub's default, which an owner's settings change. Read with repository
    administration; a token without it is a SKIP, or an INFO left to the
    skill under --actions-token. WARN, never FAIL: a repository made before
    #772 relied on the default, and `ci / floor-check` runs in each one."""
    if not network and not os.environ.get("FLOOR_CHECK_API_DIR"):
        return
    w = web.api(f"repos/{repo}/actions/permissions/workflow", network)
    if not isinstance(w, dict) or "default_workflow_permissions" not in w:
        if actions_token:
            registry.emit("FC-E28", "review", "review", reader=registry.ADMIN_READER)
        else:
            registry.emit("FC-E28", "unknown", "unread", reason="the Actions settings not read")
        return
    off = []
    if w.get("default_workflow_permissions") != "read":
        off.append(f"a workflow that names no permissions gets a token that can write "
                   f"(default_workflow_permissions: {w.get('default_workflow_permissions')})")
    if w.get("can_approve_pull_request_reviews") is not False:
        off.append("a workflow can approve a pull request (can_approve_pull_request_reviews: "
                   f"{json.dumps(w.get('can_approve_pull_request_reviews'))})")
    if not off:
        registry.emit("FC-E28", "pass", "good")
        return
    registry.emit("FC-E28", "warn", "bad", {"off": "; ".join(off)})
    registry.emit("FC-E28", "info", "hint", {"repo": repo})


# What a token needs to read each of the items below, as GitHub's table of
# fine-grained token permissions gives it (read 2026-11-28): the alerts'
# on/off and security updates under "Administration", the open Dependabot
# alerts under "Dependabot alerts", the open secret scanning alerts under
# "Secret scanning alerts", repository secrets' names under "Secrets" and an
# environment's under "Environments". A classic token or gh's own login
# needs `repo`. No endpoint here returns a secret's value; the secret
# scanning alert does carry it, and it is never kept or printed.
SEVERITIES = ("critical", "high", "medium", "low")
# A release workflow that publishes through OIDC (it asks for the identity
# token, and a step publishes with it), and the secret names a token for that
# same registry goes by. Only the registry the workflow publishes to through
# OIDC is matched: a token for another registry (an image's, an npm publish
# without provenance) may still be in use.
OIDC_REGISTRIES = (
    (re.compile(r"pypa/gh-action-pypi-publish|\buv publish\b"), re.compile(r"PYPI|TWINE|UV_PUBLISH", re.IGNORECASE)),
    (re.compile(r"\bnpm publish\b.*--provenance"), re.compile(r"NPM|NODE_AUTH", re.IGNORECASE)),
)


def unread(cid: str, actions_token: bool, values: dict, reason: str) -> None:
    """An answer not read: left to the skill under --actions-token, otherwise a SKIP."""
    if actions_token:
        registry.emit(cid, "review", "review", reader=registry.ADMIN_READER)
    else:
        registry.emit(cid, "unknown", "unread", values, reason=reason)


def check_dependabot_alerts(repo: str, meta: dict, network: bool, actions_token: bool) -> None:
    """Dependabot alerts on, and how many are open, by severity (#1118). The
    on/off is a 204 or a 404 on repos/{r}/vulnerability-alerts, and GitHub
    answers 404 as well to a login that does not administer the repository:
    a 404 is "off" only when the repository's answer says this login does.
    Count, the highest severity and the oldest one's age, never one by one;
    GitHub only (FC-A19 is GitLab's line, and says the alerts are not read
    there)."""
    on = web.api(f"repos/{repo}/vulnerability-alerts", network)
    admin = isinstance(meta.get("permissions"), dict) and meta["permissions"].get("admin") is True
    if on is web.ABSENT and admin and not actions_token:
        registry.emit("FC-E31", "warn", "off")
        registry.emit("FC-E31", "info", "hint", {"repo": repo})
        return
    if not isinstance(on, dict):
        unread("FC-E31", actions_token, {"what": "whether they are on was not answered", "permission": "Administration"},
               "Dependabot alerts not read")
        return
    alerts = web.api(f"repos/{repo}/dependabot/alerts?state=open&per_page=100", network, paginate=True)
    if not isinstance(alerts, list):
        unread("FC-E31", actions_token, {"what": "they are on; the open alerts were not read",
                                         "permission": "Dependabot alerts"}, "the open Dependabot alerts not read")
        return
    opened = [a for a in alerts if isinstance(a, dict) and a.get("state", "open") == "open"]
    sev = [((a.get("security_advisory") or {}).get("severity") or (a.get("security_vulnerability") or {}).get("severity"))
           for a in opened]
    if not sev:
        registry.emit("FC-E31", "pass", "good")
        return
    counts = [f"{sev.count(s)} {s}" for s in SEVERITIES if s in sev]
    other = sum(s not in SEVERITIES for s in sev)
    days, now = [], adoption_record.today()
    for a in opened:
        try:   # a date after today (a clock behind) is today
            days.append(max(0, (now - datetime.date.fromisoformat(str(a.get("created_at"))[:10])).days))
        except ValueError:
            pass
    oldest = "the oldest one's date not read"
    if days:
        oldest = (f"the oldest{' dated' if len(days) < len(opened) else ''} opened {max(days)} "
                  f"day{'' if max(days) == 1 else 's'} ago")
    registry.emit("FC-E31", "warn", "open", {"count": len(sev), "highest": next((s for s in SEVERITIES if s in sev), "of no severity"),
                                    "oldest": oldest,
                                    "severities": ", ".join(counts + ([f"{other} of no severity"] if other else []))})
    registry.emit("FC-E31", "info", "list", {"repo": repo})


def check_security_updates(repo: str, network: bool, actions_token: bool) -> None:
    """Dependabot security updates on (#1118): repos/{r}/automated-security-fixes
    answers `enabled` and `paused`. Anything else is not read."""
    got = web.api(f"repos/{repo}/automated-security-fixes", network)
    enabled = got.get("enabled") if isinstance(got, dict) else None
    if enabled is True and got.get("paused") is not True:
        registry.emit("FC-E32", "pass", "good")
    elif enabled is True:
        registry.emit("FC-E32", "warn", "paused")
        registry.emit("FC-E32", "info", "hint", {"repo": repo})
    elif enabled is False:
        registry.emit("FC-E32", "warn", "off")
        registry.emit("FC-E32", "info", "hint", {"repo": repo})
    elif actions_token:
        registry.emit("FC-E32", "review", "review", reader=registry.ADMIN_READER)
    else:
        registry.emit("FC-E32", "unknown", "unread", reason="Dependabot security updates not read")


def alert_place(repo: str, number, network: bool) -> str:
    """Where an open secret scanning alert's secret is: the first location's
    path, or its kind (an issue comment, an Actions log); never the value."""
    locs = web.api(f"repos/{repo}/secret-scanning/alerts/{number}/locations", network)
    first = locs[0] if isinstance(locs, list) and locs and isinstance(locs[0], dict) else None
    if first is None:
        return "where not read"
    details = first.get("details")
    path = details.get("path") if isinstance(details, dict) else None
    if isinstance(path, str) and path:
        return f"in {path}"
    kind = str(first.get("type") or "place").replace("_", " ")
    return f"in {'an' if kind[:1] in 'aeiou' else 'a'} {kind}"


def check_secret_scanning(repo: str, meta: dict, network: bool, actions_token: bool, hidden: str | None) -> None:
    """Secret scanning on, and its open alerts named by type and where, never
    by value (#1118). The status is in `security_and_analysis`, as push
    protection's is (FC-E09), which reports an unanswered block once for
    both; a private repository without GitHub Secret
    Protection has it off by plan, an INFO naming the plan. With alerts open
    the row is the alerts, not "on"."""
    security = meta.get("security_and_analysis")
    if not isinstance(security, dict) or hidden is not None:
        # The settings were not answered: push protection's line (FC-E09)
        # reports that one read, a SKIP, its plan or an INFO left to the
        # skill, and a second line here would count the same answer twice.
        return
    entry = security.get("secret_scanning")
    status = entry.get("status") if isinstance(entry, dict) else None
    if status == "disabled" and is_private(meta):
        registry.emit("FC-E33", "info", "gap", {"turn_on": TURN_ON})
        return
    if status == "disabled":
        registry.emit("FC-E33", "warn", "off")
        body = json.dumps({"security_and_analysis": {"secret_scanning": {"status": "enabled"}}})
        registry.emit("FC-E33", "info", "hint", {"repo": repo, "body": body})
        return
    if status != "enabled":
        unread("FC-E33", actions_token, {"what": "its status was not answered", "permission": "Administration"},
               "secret scanning not read")
        return
    alerts = web.api(f"repos/{repo}/secret-scanning/alerts?state=open&per_page=100&hide_secret=true", network,
                 paginate=True)
    if not isinstance(alerts, list):
        unread("FC-E33", actions_token, {"what": "it is on; the open alerts were not read",
                                         "permission": "Secret scanning alerts"}, "the open secret scanning alerts not read")
        return
    open_ = [a for a in alerts if isinstance(a, dict) and a.get("state", "open") == "open"]
    if not open_:
        registry.emit("FC-E33", "pass", "good")
        return
    # Only the type and the place are taken from each alert. The request asks
    # GitHub to leave the value out (hide_secret), and its `secret` field,
    # should one come back, is never read into a message.
    named = [f"{a.get('secret_type_display_name') or a.get('secret_type') or 'a secret'} "
             f"{alert_place(repo, a.get('number'), network)}" for a in open_[:10]]
    more = f"; {len(open_) - 10} more" if len(open_) > 10 else ""
    registry.emit("FC-E33", "warn", "open", {"count": len(open_), "where": "; ".join(named) + more})
    registry.emit("FC-E33", "info", "list", {"repo": repo})


def check_registry_secrets(root: Path, repo: str, network: bool, actions_token: bool) -> None:
    """Secrets named like a registry token while release.yml publishes through
    OIDC (#1118): names only, from the repository and each environment; a
    value is never read (GitHub returns none). Experimental, a WARN at most:
    the names are a guess at what a secret holds."""
    rel = root / core.RELEASE_WORKFLOW
    text = render.read(rel) if rel.is_file() else ""
    names = [n for publish, n in OIDC_REGISTRIES if publish.search(text)]
    if not (re.search(r"id-token:\s*write", text) and names):
        return

    def listed(got) -> bool:
        """A whole list of secrets: more than one page is not read, so not listed."""
        return (isinstance(got, dict) and isinstance(got.get("secrets"), list)
                and not (isinstance(got.get("total_count"), int) and got["total_count"] > len(got["secrets"])))

    repo_secrets = web.api(f"repos/{repo}/actions/secrets?per_page=100", network)
    if not listed(repo_secrets):
        unread("FC-E34", actions_token, {"what": "the repository's secrets were not listed", "permission": "Secrets"},
               "the secret names not read")
        return
    found = [(s.get("name"), None) for s in repo_secrets["secrets"] if isinstance(s, dict)]
    envs = web.api(f"repos/{repo}/environments?per_page=100", network)
    if envs is web.ABSENT:
        envs = {"environments": []}
    if not isinstance(envs, dict) or not isinstance(envs.get("environments"), list) or (
            isinstance(envs.get("total_count"), int) and envs["total_count"] > len(envs["environments"])):
        unread("FC-E34", actions_token, {"what": "the environments were not listed", "permission": "Actions"},
               "the environments not read")
        return
    for env in envs["environments"]:
        name = env.get("name") if isinstance(env, dict) else None
        # An environment's name may hold a space or a `/`: one path segment, encoded (#1263).
        got = web.api(f"repos/{repo}/environments/{urllib.parse.quote(name, safe='')}/secrets?per_page=100",
                  network) if isinstance(name, str) and name else None
        if not listed(got) or not isinstance(got, dict):
            unread("FC-E34", actions_token, {"what": f"environment {name}'s secrets were not listed",
                                             "permission": "Environments"}, "an environment's secret names not read")
            return
        found += [(s.get("name"), name) for s in got["secrets"] if isinstance(s, dict)]
    tokens = [(n, e) for n, e in found if isinstance(n, str) and any(r.search(n) for r in names)]
    if not tokens:
        registry.emit("FC-E34", "pass", "good")
        return
    registry.emit("FC-E34", "warn", "bad", {"names": ", ".join(f"{n} ({'environment ' + e if e else 'repository'})"
                                                      for n, e in tokens)})
    for n, e in tokens:
        registry.emit("FC-E34", "info", "hint", {"line": f"gh secret delete {n} --repo {repo}" + (f" --env {shlex.quote(e)}" if e else "")})


def check_security_reads(root: Path, repo: str, network: bool, actions_token: bool) -> None:
    """The admin reads of #1118, after the wall: alerts, security updates,
    secret scanning and the registry token names."""
    if not network and not os.environ.get("FLOOR_CHECK_API_DIR"):
        return
    meta = web.api(f"repos/{repo}", network)
    if not isinstance(meta, dict):
        return   # FC-E06 has said the repository was not read
    hidden = hidden_security(repo, meta, network, actions_token)
    check_dependabot_alerts(repo, meta, network, actions_token)
    check_security_updates(repo, network, actions_token)
    check_secret_scanning(repo, meta, network, actions_token, hidden)
    check_registry_secrets(root, repo, network, actions_token)


# The patterns that cover every `v*` tag: the door's, and the two wider ones.
TAG_NAMESPACE = ("refs/tags/v*", "refs/tags/*", "~ALL")


def excludes_a_v_tag(pattern: str) -> bool:
    """Could this exclude pattern match some `v*` tag? Only a pattern that
    names a tag starting with a literal other than `v` is known not to."""
    if not pattern.startswith("refs/tags/"):
        return pattern == "~ALL" or any(c in pattern for c in "*?[")
    first = pattern[len("refs/tags/"):][:1]
    return first in ("", "v", "*", "?", "[", "\\")


def own_tag_prefixes(project: Path) -> dict[str, str] | None:
    """The members of a uv workspace released on their own tags (#931):
    `own-tags` under [tool.plinth.release] in pyproject.toml, each member's
    name and its prefix, read as the release workflow reads it, whatever the
    TOML spelling. Nothing when there is no such list; None when there may
    be one that cannot be read here (a Python without tomllib and a file
    that says `own-tags`, a file that is not TOML, a list that is not a
    table of strings)."""
    f = project / "pyproject.toml"
    if not f.is_file():
        return {}
    text = render.read(f)
    try:  # tomllib is Python 3.11's; these scripts also run on older ones
        data = importlib.import_module("tomllib").loads(text)
    except (ImportError, ValueError):
        return None if "own-tags" in text else {}
    node: object = data
    for k in ("tool", "plinth", "release"):
        node = node.get(k, {}) if isinstance(node, dict) else None
    if not isinstance(node, dict):
        return None
    listed = node.get("own-tags", {})
    if not isinstance(listed, dict) or not all(isinstance(v, str) for v in listed.values()):
        return None
    return {str(k): v for k, v in listed.items()}


def covers_prefix(pattern: str, prefix: str) -> bool:
    """Does this include pattern match every `<prefix>v*` tag? A pattern
    with `?` or `[` is never taken to: it names some of them at most."""
    if pattern == "~ALL":
        return True
    if not pattern.startswith("refs/tags/") or any(c in pattern for c in "?["):
        return False
    return fnmatch.fnmatchcase(f"refs/tags/{prefix}v*", pattern)


def excludes_prefix(pattern: str, prefix: str) -> bool:
    """Could this exclude pattern match some `<prefix>v*` tag? Its literal
    start and `<prefix>v` must agree as far as both go."""
    if not pattern.startswith("refs/tags/"):
        return pattern == "~ALL" or any(c in pattern for c in "*?[")
    rest, lit = pattern[len("refs/tags/"):], f"{prefix}v"
    head = re.split(r"[*?\[\\]", rest, maxsplit=1)[0]
    if head == rest:
        return rest.startswith(lit)
    return lit.startswith(head) or head.startswith(lit)


def tag_ruleset_covers(rs: dict, prefix: str | None = None) -> tuple[list[str], bool]:
    """What a tag ruleset leaves open of what TAG_RULESET closes, and whether
    its bypass actors were read. No gaps when it is active, includes the
    whole `v*` namespace (TAG_NAMESPACE, not a sample tag: `refs/tags/v1.0.0`
    alone matches one release), excludes nothing a `v*` tag could match,
    blocks deletion and update, and lets no actor bypass it. `non_fast_forward`
    is not `update`: it lets a tag move to a later commit. Bypass actors are
    returned only to a token that administers the repository; without the
    key they are unread, never taken as none. With a `prefix`, the namespace
    is a listed member's own tags, `<prefix>v*` (#931), in place of `v*`."""
    gaps = []
    if rs.get("enforcement") != "active":
        gaps.append(f"enforcement is {rs.get('enforcement')}")
    cond = (rs.get("conditions") or {}).get("ref_name") or {}
    inc = [p for p in cond.get("include") or [] if isinstance(p, str)]
    exc = [p for p in cond.get("exclude") or [] if isinstance(p, str)]
    if prefix is None:
        if not any(p in TAG_NAMESPACE for p in inc):
            gaps.append(f"it includes {inc or 'nothing'}, not every v* tag (refs/tags/v*)")
        open_exc = [p for p in exc if excludes_a_v_tag(p)]
        if open_exc:
            gaps.append(f"it excludes {open_exc}, which can match a v* tag")
    else:
        if not any(covers_prefix(p, prefix) for p in inc):
            gaps.append(f"it includes {inc or 'nothing'}, not every {prefix}v* tag (refs/tags/{prefix}v*)")
        open_exc = [p for p in exc if excludes_prefix(p, prefix)]
        if open_exc:
            gaps.append(f"it excludes {open_exc}, which can match a {prefix}v* tag")
    types = {r.get("type") for r in rs.get("rules") or [] if isinstance(r, dict)}
    gaps += [f"no {t} rule" for t in ("deletion", "update") if t not in types]
    actors = rs.get("bypass_actors")
    if isinstance(actors, list) and actors:
        gaps.append("bypass actors present: " + ", ".join(
            f"{a.get('actor_type')} {a.get('actor_id')} ({a.get('bypass_mode')})" for a in actors if isinstance(a, dict)))
    return gaps, isinstance(actors, list)


def judge_tag_rulesets(repo: str, archetype: str, rulesets: list[tuple[object, dict]], unread: bool,
                       actions_token: bool, member: tuple[str, str] | None = None) -> None:
    """One item: whether one of the tag rulesets read keeps the `v*` tags,
    or with `member` (its name and prefix) that member's own tags, from
    being moved or deleted."""
    best: list[str] | None = None
    actors_unread: object = None
    tags = f"{member[1]}v*" if member else "v*"
    for rid, rs in rulesets:
        gaps, actors_read = tag_ruleset_covers(rs, member[1] if member else None)
        if not gaps and actors_read:
            registry.emit("FC-E29", "pass", "good", {"tags": tags, "rid": rid})
            return
        if not gaps:
            actors_unread = rid
            continue
        best = gaps if best is None or len(gaps) < len(best) else best
    if actors_unread is not None:
        if actions_token:
            registry.emit("FC-E29", "review", "review", {"rid": actors_unread, "tags": tags}, reader=registry.ADMIN_READER)
        else:
            registry.emit("FC-E29", "unknown", "actors", {"rid": actors_unread, "tags": tags}, reason="bypass actors not read")
        return
    if unread and best is None:
        registry.emit("FC-E29", "unknown", "unread", reason="a tag ruleset not read")
        return
    why = f"the tag rulesets here leave {tags} tags open: {'; '.join(best)}" if best else "no tag ruleset"
    if member:
        registry.emit("FC-E29", "warn", "member", {"why": why, "name": member[0], "tags": tags})
        body = {**TAG_RULESET, "name": f"tags: {tags} not moved or deleted",
                "conditions": {"ref_name": {"include": [f"refs/tags/{tags}"], "exclude": []}}}
    else:
        registry.emit("FC-E29", "warn", "bad", {"why": why, "archetype": archetype})
        body = TAG_RULESET
    registry.emit("FC-E29", "info", "create", {"repo": repo, "body": shlex.quote(json.dumps(body))})


def check_tag_ruleset(repo: str, archetype: str | None, network: bool, actions_token: bool = False,
                      project: Path | None = None) -> None:
    """A releasing archetype's `v*` tags can be neither moved nor deleted
    (#772): a moved tag changes what a release names, a deleted one makes it
    vanish. Rulesets are listed with read access; their bypass actors need
    administration, so a ruleset that covers everything else and whose
    actors are unread is a SKIP (an INFO left to the skill under
    --actions-token), never a PASS. WARN, never FAIL, as the merge ruleset:
    every repository made before #772 lacks it, and `ci / floor-check` runs
    in each one. A member that pyproject.toml lists under
    [tool.plinth.release] own-tags (#931) is one more item, for its own
    `<prefix>v*` tags: a repository made before them protects `v*` only."""
    if archetype is None or archetype in TAG_NOT_RELEASING or (not network and not os.environ.get("FLOOR_CHECK_API_DIR")):
        return
    listed = web.api(f"repos/{repo}/rulesets?per_page=100", network, paginate=True)
    if listed is web.ERROR or (listed is not web.ABSENT and not isinstance(listed, list)):
        registry.emit("FC-E29", "unknown", "unlisted", reason="the rulesets not listed")
        return
    rulesets: list[tuple[object, dict]] = []
    unread = False
    for item in listed if isinstance(listed, list) else []:
        if not isinstance(item, dict) or item.get("target") != "tag" or item.get("source_type", "Repository") != "Repository":
            continue
        rs = web.api(f"repos/{repo}/rulesets/{item.get('id')}", network)
        if isinstance(rs, dict):
            rulesets.append((item.get("id"), rs))
        else:
            unread = True
    judge_tag_rulesets(repo, archetype, rulesets, unread, actions_token)
    members = own_tag_prefixes(project) if project is not None else {}
    if members is None:
        registry.emit("FC-E29", "unknown", "members", reason="own-tags not read")
        return
    for name, prefix in sorted(members.items()):
        judge_tag_rulesets(repo, archetype, rulesets, unread, actions_token, (name, prefix))


def check_description(repo: str, network: bool) -> None:
    """The line under the repository's name, which GitHub's community profile
    counts. Asked at creation and skippable (#772), and not recorded in the
    answers, so an empty one is said, never a miss."""
    if not network and not os.environ.get("FLOOR_CHECK_API_DIR"):
        return
    meta = web.api(f"repos/{repo}", network)
    if not isinstance(meta, dict) or "description" not in meta:
        return
    if (meta.get("description") or "").strip():
        registry.emit("FC-E30", "pass", "good")
    else:
        registry.emit("FC-E30", "info", "none", {"repo": repo})


def answered_true(answers: dict[str, str], key: str) -> bool:
    return answers.get(key, "").lower() == "true"


def check_answers(root: Path, owner: str | None, network: bool, host: str = "github") -> None:
    """The project against the answers it was made with (#772): each answer
    in .copier-answers.yml that turns something on, and the file it renders
    or relies on. An answer that turns something off is not a miss, and an
    answer not recorded is not read. WARN, never FAIL: the fix is the
    person's, and an older instance records fewer answers."""
    answers = leftovers.copier_answers(root)
    if not answers:
        return
    if answered_true(answers, "third_party_review") and host == "github":
        caller = root / ".github" / "workflows" / "third-party.yml"
        if not registry.verdict("FC-F03", caller.is_file(), bad="warn"):
            registry.emit("FC-F03", "info", "hint")
    want_own = answered_true(answers, "code_of_conduct") and not (
        host == "github" and answered_true(answers, "owner_has_code_of_conduct"))
    if want_own and not registry.verdict("FC-F04", (root / "CODE_OF_CONDUCT.md").is_file(), bad="warn"):
        registry.emit("FC-F04", "info", "hint")
    if host == "github":
        # The owner's copy, answered at creation and relied on since: still
        # published, or this repository has none in effect. Issue forms are
        # judged in the document set above, local or inherited.
        for cid, key, name in registry.OWNER_COPIES:
            if answered_true(answers, key):
                check_owner_copy(cid, root, owner, network, key, name)


def check_owner_copy(cid: str, root: Path, owner: str | None, network: bool, key: str, name: str) -> None:
    """`<key>: true` and the owner's `.github` still publishing `name` at one
    of the three places GitHub reads it from, unless the repository has its
    own, which applies in its place."""
    places = (name, f".github/{name}", f"docs/{name}")
    values = {"key": key, "name": name, "owner": owner}
    if any((root / p).is_file() for p in places):
        registry.emit(cid, "pass", "own", values)
        return
    if owner is None:
        registry.emit(cid, "unknown", "norepo", values, reason="no --repo")
        return
    vis = provenance.owner_dotgithub_public(owner, network)
    if vis.startswith("unknown"):
        registry.emit(cid, "unknown", "visibility", {**values, "why": vis.removeprefix("unknown: ")},
             reason="visibility of the owner's .github not read")
        return
    if vis != "yes":
        registry.emit(cid, "warn", "private", values)
        registry.emit(cid, "info", "again")
        return
    found, failed = False, False
    for path in places:
        got = web.inherited_file(owner, path, network)
        if isinstance(got, str):
            found = True
            break
        failed = failed or got is web.ERROR
    if found:
        registry.emit(cid, "pass", "good", values)
    elif failed:
        registry.emit(cid, "unknown", "unread", values, reason="offline or API error")
    else:
        registry.emit(cid, "warn", "gone", values)
        registry.emit(cid, "info", "again")


def check_wall(repo: str, expected: list[str], merge_methods: set[str], policy: dict[str, str] | None, network: bool,
               sources: dict[str, int | None] | None = None, actions_token: bool = False,
               merge: dict | None = None, not_applying: list[str] | None = None, root: Path | None = None,
               archetype: str | None = None, answers: str = ".copier-answers.yml", own_ci: str | None = None) -> None:
    """own_ci: coolbress/plinth's own caller, when its `ci` job calls it and no
    --expect-checks names the checks: the required names are then the
    repository's own, so the live ruleset's names are the ones expected (#1107),
    each still from the app every check of the ruleset file shares.

    archetype: the one this checkout records (None when --archetype
    overrode it), compared with the one the default branch records at
    <answers> for a check an archetype move gains (#1017).

    not_applying: on a JavaScript or TypeScript repository (#681), the
    expected checks only python-ci.yml runs, already left out of `expected`.
    When nothing is left, the required-checks rule is not asked for either,
    and CodeQL's default setup is asked to analyse that language, not Python."""
    if not network and not os.environ.get("FLOOR_CHECK_API_DIR"):
        registry.emit("FC-E06", "unknown", "offline", reason="offline")
        return
    meta = web.api(f"repos/{repo}", network)
    if meta in (web.ABSENT, web.ERROR) or not isinstance(meta, dict):
        if meta is web.ABSENT:
            registry.emit("FC-E06", "fail", "absent", {"repo": repo})
        else:
            registry.emit("FC-E06", "unknown", "error", {"repo": repo}, reason="an API error")
        return
    branch = meta.get("default_branch")
    # The ruleset the door applies targets ~DEFAULT_BRANCH, so every rule below
    # governs whatever this says -- and the rules of a branch nobody works on
    # protect nobody. A repository the door damaged before #105 has the probe
    # branch here, a complete wall on it, and no rules on main at all, and
    # reading only the default branch reported that as a wall standing (#106).
    #
    # Said once and plainly, not only as the prefix on each rule line: a check
    # that passes should not depend on someone noticing a prefix.
    if branch is None:
        registry.emit("FC-E07", "unknown", "nobranch", reason="no default branch reported")
        branch = "main"
    else:
        registry.emit("FC-E07", "info", "where", {"branch": branch})
    # WARN, never FAIL. `ci / floor-check` runs with --repo in every consumer's
    # CI, so a FAIL here blocks their merges -- and a repository whose default
    # is deliberately `master` or `trunk` is not broken, it just is not what the
    # door builds. Naming it is the whole job; deciding for them is not (#106,
    # the same reasoning that keeps a missing label a WARN in #84).
    # Only when a main branch exists (#1117): a `master` or `trunk` repository
    # with no main has its work on the default branch, and the fix would rename
    # it. A failed read keeps the WARN: no answer is not "no main".
    if branch is not None and branch != "main" and web.api(f"repos/{repo}/branches/main", network) is not web.ABSENT:
        registry.emit("FC-E07", "warn", "notmain", {"branch": branch})
        registry.emit("FC-E07", "info", "hint", {"repo": repo})
    # The squash commit is the pull request (title and description), not a
    # list of the branch's commits. The door sets it; a button merge in the
    # web UI uses it. The fields are visible to a token with push access.
    title, msg = meta.get("squash_merge_commit_title"), meta.get("squash_merge_commit_message")
    # The Actions token in `ci / floor-check` never sees them (#440): an INFO
    # left to the skill there, as push protection below, not a SKIP no
    # consumer can clear.
    if title is None and msg is None and actions_token:
        registry.emit("FC-E08", "review", "review", reader=registry.ADMIN_READER)
    elif title is None and msg is None:
        registry.emit("FC-E08", "unknown", "unread", reason="squash commit settings not read")
    else:
        if title == "PR_TITLE" and msg == "PR_BODY":
            registry.emit("FC-E08", "pass", "good", {"title": title, "msg": msg})
        else:
            registry.suggest("FC-E08", "bad", {"title": title, "msg": msg}, "fail")
    # FC-E36 (#1232): from the same response, no new request. Not in CI's
    # run (the Actions token), so ci / floor-check's output does not change.
    if not actions_token:
        values = {"repo": repo, "field": "delete_branch_on_merge",
                  "command": f"gh api -X PATCH repos/{repo} -F delete_branch_on_merge=true", "who": "an admin"}
        door_made = root is not None and (root / answers).is_file()
        on = meta.get("delete_branch_on_merge")
        if not isinstance(on, bool):
            registry.emit("FC-E36", "unknown", "unread", values, reason="not returned to this token")
        elif on:
            registry.emit("FC-E36", "pass", "good", values)
        else:
            registry.emit("FC-E36", "warn" if door_made else "info", "bad" if door_made else "notdoor", values)
            registry.emit("FC-E36", "info", "hint", values)
    hidden = hidden_security(repo, meta, network, actions_token)
    check_push_protection(repo, meta, actions_token, hidden)
    check_private_reporting(repo, meta, network, actions_token, root)
    rules_path = f"repos/{repo}/rules/branches/{branch}"
    rules = web.api(rules_path, network)
    # The merge line is printed on these two paths as well (#583): the skill's
    # summary relays it, and the role alone decides much of it.
    said = web.REFUSALS.get(rules_path, "")
    if rules in (web.ERROR, web.ABSENT) and meta.get("private") is True and web.PLAN_REFUSAL in said.lower():
        # A private repository on a plan that does not enforce rulesets
        # (#1222's measurement, #1343): GitHub's words are quoted, the plan
        # is not named from here. GitHub refused the read with those words;
        # a plain request after it may answer 404, which is no ruleset read.
        # The wall is down, a FAIL as "no rules" is, except in ci / floor-check
        # (the Actions token), where a FAIL would stop every merge: a WARN.
        due = adoption_record.wall_later()
        state = "info" if due else ("warn" if actions_token else "fail")
        registry.emit("FC-E12", state, "notenforced", {"branch": branch, "said": said.replace('"', "'")[:200].rstrip(".")})
        if merge is not None:
            check_merge_setup(branch, meta, "unread", actions_token)
        return
    if rules is web.ERROR:
        registry.emit("FC-E12", "unknown", "unread", {"branch": branch}, reason="an API error")
        if merge is not None:
            check_merge_setup(branch, meta, "unread", actions_token)
        return
    if rules is web.ABSENT or not rules:
        due = adoption_record.wall_later()
        # Old-style protection is read only where the record already holds the wall off: an
        # adopted repository before its wall_due (#1104). There it is a review in place of
        # `later`, which CI did not count either. Anywhere else (no record, step done, past
        # wall_due), a door-made repository whose ruleset was swapped for a weaker classic
        # protection included, no rules stays the FAIL it was: CI cannot turn green on it.
        old = web.api(f"repos/{repo}/branches/{branch}", network) if due else None
        if due and isinstance(old, dict) and old.get("protected") is True:
            registry.emit("FC-E12", "review", "oldstyle", {"branch": branch, "due": due, "repo": repo},
                 reader="a person with a login that administers the repository, reading the protection")
        elif due:
            registry.emit("FC-E12", "info", "later", {"branch": branch, "due": due})
        else:
            registry.emit("FC-E12", "fail", "none", {"branch": branch})
        if merge is not None:
            check_merge_setup(branch, meta, "no rules", actions_token)
        return
    by_type = {r["type"]: r for r in rules}
    checks = not not_applying or bool(expected)
    for cid, t in registry.WALL_RULES:
        if t != "required_status_checks" or checks:
            registry.verdict(cid, t in by_type, {"branch": branch})

    pr = by_type.get("pull_request", {}).get("parameters", {})
    methods = set(pr.get("allowed_merge_methods", []))
    registry.verdict("FC-E17", bool(methods) and methods <= merge_methods,
            {"branch": branch, "allowed": sorted(merge_methods), "methods": sorted(methods) or "unknown"})

    # Strict when any active required-checks rule is strict: GitHub enforces
    # each rule, so one strict rule already requires a current branch.
    strict = any(r.get("parameters", {}).get("strict_required_status_checks_policy") is True
                 for r in rules if r.get("type") == "required_status_checks")
    if not_applying:
        registry.emit("FC-E19", "not_applicable", "nolang" if registry.NO_LANGUAGE else "na",
             {"branch": branch, "checks": ", ".join(not_applying)})
    if checks:
        registry.verdict("FC-E18", strict, {"branch": branch})
    # Every active required-checks rule counts: GitHub enforces each of them,
    # so a check is required when any rule requires it, and pinned when any
    # rule pins it. Keeping only the last rule of the type gave a false
    # "dropped" or "any source" when a second ruleset carried part of it.
    live: dict[str, set[int | None]] = {}
    for r in rules:
        if r.get("type") == "required_status_checks":
            for c in r.get("parameters", {}).get("required_status_checks", []):
                live.setdefault(c["context"], set()).add(c.get("integration_id"))
    if own_ci is not None:
        # plinth's own ci job reports its own names; each still from the ruleset file's shared app.
        shared = {v for v in (sources or {}).values() if v is not None}
        expected = sorted(live)
        if sources is not None:
            sources = {c: min(shared) if len(shared) == 1 else None for c in expected}
        registry.emit("FC-E19", "info", "own", {"branch": branch, "count": len(expected), "uses": own_ci})
    have = set(live)
    missing = [c for c in expected if c not in live]
    # A check the archetype gains in this checkout and not on the default
    # branch (#1017): the move's own pull request, where it cannot be
    # required yet. Said with the command, never passed; once the default
    # branch records the archetype too, it is a missing check as any other.
    gained, old = provenance.archetype_gained(repo, branch, archetype, answers, network) if checks and missing else (set(), None)
    held = [c for c in missing if c in gained]
    missing = [c for c in missing if c not in gained]
    for c in held:
        registry.emit("FC-E19", "unknown", "held", {"branch": branch, "check": c, "archetype": archetype, "old": old, "repo": repo},
             reason="an archetype move")
    if not checks or (held and not missing) or own_ci is not None:
        pass
    elif not registry.verdict("FC-E19", not missing, {"branch": branch, "count": len(expected), "missing": missing}) \
            and sources is not None and all(sources.get(c) is not None for c in missing):
        # The script only adds checks, and asks for repository administration.
        registry.emit("FC-E19", "info", "hint", {"repo": repo, "pairs": " ".join(shlex.quote(f"{c}:{sources[c]}") for c in missing)})
    # Which app may report each check is part of the wall. Without the pin, a
    # commit status of the same name, which anyone with write access can post,
    # satisfies the requirement.
    # Each check is compared with its own expected app, so a ruleset that pins
    # checks to different apps is still compared check by check.
    if not checks:
        pass
    elif sources is None:
        registry.emit("FC-E20", "info", "nocompare", {"branch": branch})
    else:
        bad = unknown = 0
        for c in expected:
            if c not in live:
                unknown += 1   # reported above as dropped; the PASS cannot speak for it
                continue
            want = sources.get(c)
            if want is None:
                registry.emit("FC-E20", "unknown", "unknown", {"branch": branch, "check": c}, reason="no expected app")
                unknown += 1
                continue
            if want in live[c]:
                continue
            bad += 1
            if None in live[c]:
                registry.emit("FC-E20", "fail", "any", {"branch": branch, "check": c, "want": want})
            else:
                got = ", ".join(str(i) for i in sorted(i for i in live[c] if i is not None))
                registry.emit("FC-E20", "fail", "other", {"branch": branch, "check": c, "got": got, "want": want})
        apps = sorted({v for v in sources.values() if v is not None})
        # A PASS speaks for every expected check; with one uncompared it would not.
        if not bad and not unknown and apps:
            label = "app" if len(apps) == 1 else "apps"
            registry.emit("FC-E20", "pass", "good", {"branch": branch, "label": label, "apps": ", ".join(map(str, apps))})

    # CodeQL is part of the floor whatever the ruleset names: the door requires
    # it through a code_scanning rule (blocks with a reason, and on the alerts
    # themselves); repositories created before #41 require the
    # `CodeQL` check name instead. Either holds the wall; neither does not.
    # Every rule of the branch is read, not one per type: a second ruleset
    # can carry a second CodeQL rule.
    tools = [dict(t, ruleset_id=r.get("ruleset_id")) for r in rules if r.get("type") == "code_scanning"
             for t in r.get("parameters", {}).get("code_scanning_tools", []) if t.get("tool") == "CodeQL"]
    by_name = "CodeQL" in have
    # On a private repository the rule is expected only where GitHub Code
    # Security is enabled (#351); the earlier Advanced Security licence
    # includes code scanning and counts beside it. A rule that is there is
    # read as ever. One that is missing is a FAIL with the licence, a named
    # gap without it, and not verified where GitHub did not answer. The
    # Actions token in `ci / floor-check` never gets that answer, so with
    # --actions-token the unread settings are an INFO naming the run that
    # judges it, as for push protection: a SKIP there is one no consumer can
    # clear, and with or without the licence that run cannot fail the item.
    scanning = product_status(meta, "code_security", "advanced_security") if is_private(meta) else "enabled"
    if tools or by_name or scanning == "enabled":
        registry.verdict("FC-E21", bool(tools) or by_name, {"branch": branch, "how": "rule" if tools else "check name"})
    elif scanning == "disabled":
        registry.emit("FC-E21", "info", "gap", {"branch": branch, "turn_on": TURN_ON})
    elif meta.get("security_and_analysis") is None and actions_token:
        registry.emit("FC-E21", "review", "review", {"branch": branch}, reader=registry.ADMIN_READER)
    elif hidden == "plan":
        registry.emit("FC-E21", "unknown", "plan", {"branch": branch}, reason=registry.HERE)
    elif hidden == "token":
        registry.emit("FC-E21", "unknown", "token", {"branch": branch}, reason="the security settings not answered")
        registry.emit("FC-E21", "info", "admin", {"line": ADMIN_TOKEN_FIX})
    else:
        why = ("this token does not read the repository's security settings; one with repository administration does"
               if meta.get("security_and_analysis") is None else
               "GitHub reports no Code Security status for this repository")
        registry.emit("FC-E21", "unknown", "unread", {"branch": branch, "why": why}, reason="no Code Security status read")
    if tools:
        check_codeql_policy(repo, branch, tools, policy)
    elif by_name:
        # A check name only asks the analysis to finish: the alerts it finds
        # block nothing. Said as not verified, not as the rule's policy.
        registry.emit("FC-E22", "unknown", "name", {"branch": branch, "repo": repo}, reason="a check name sets no threshold")
    # The rule is only as wide as the languages default setup analyses. Enabled
    # before GitHub's language detection had run, it analysed `actions` alone
    # and the Python under src/ was never scanned while this line said
    # "enforced" (#120 finding I). Readable by an admin-read token; the Actions
    # token in `ci / floor-check` cannot, and says so rather than pass.
    # Without Code Security and without a rule there is no default setup to
    # read: the gap is already named above, and a SKIP here would count it twice.
    if tools or by_name or scanning != "disabled":
        setup = web.api(f"repos/{repo}/code-scanning/default-setup", network)
        langs = setup.get("languages") if isinstance(setup, dict) else None
        if not isinstance(langs, list) and actions_token:
            registry.emit("FC-E23", "review", "review", reader=registry.ADMIN_READER)
        # A CodeQL rule or check name means Code Security is there, so on
        # that repository a failed read is one a re-run can clear (#1002).
        elif not isinstance(langs, list) and hidden == "plan" and not (tools or by_name):
            registry.emit("FC-E23", "unknown", "plan", reason=registry.HERE)
        elif not isinstance(langs, list):
            registry.emit("FC-E23", "unknown", "unread", reason="default setup not read")
        else:
            # CodeQL's name for the language; `javascript` and `typescript`
            # are the older spellings GitHub still accepts (#681 review).
            if not_applying is None:
                lang, accepted, code = "python", {"python"}, "the Python under src/"
            else:
                lang, code = "javascript-typescript", "the JavaScript or TypeScript code"
                accepted = {lang, "javascript", "typescript"}
            if registry.NO_LANGUAGE:
                registry.emit("FC-E23", "info", "nolang", {"langs": langs})
            elif any(a in langs for a in accepted):
                registry.emit("FC-E23", "pass", "good", {"langs": langs})
            else:
                registry.emit("FC-E23", "warn", "bad", {"langs": langs, "code": code})
                registry.emit("FC-E23", "info", "hint", {"repo": repo, "lang": lang})

    # The merge ruleset is the one ruleset allowed a bypass actor, judged by
    # its own shape; every other ruleset keeps none.
    judged, reserved = check_merge_ruleset(repo, branch, rules, merge, network, actions_token)
    if merge is not None:
        check_merge_setup(branch, meta, reserved, actions_token)
    ids = {r.get("ruleset_id") for r in rules if r.get("ruleset_source_type") == "Repository"} - judged
    for rid in sorted(i for i in ids if i):
        rs = web.api(f"repos/{repo}/rulesets/{rid}", network)
        actors = rs.get("bypass_actors") if isinstance(rs, dict) else None
        if actors is None:
            # Only visible with repository-administration read, which the
            # Actions token never has. The skill, run by the owner, sees it.
            if actions_token:
                registry.emit("FC-E24", "review", "review", {"rid": rid}, reader=registry.ADMIN_READER)
                continue
            registry.emit("FC-E24", "unknown", "unread", {"rid": rid}, reason="bypass actors not read")
        else:
            registry.verdict("FC-E24", actors == [], {"rid": rid, "actors": actors})
    if "pull_request" in by_type:
        check_approvals(repo, branch, pr, reserved, network, actions_token, root)


CODEOWNERS_FILES = (".github/CODEOWNERS", "CODEOWNERS", "docs/CODEOWNERS")


def codeowners_pattern(pattern: str) -> re.Pattern | None:
    """A CODEOWNERS pattern as a regular expression over a path relative to
    the root, as GitHub reads it (gitignore's rules, without `!` and `[ ]`),
    or None for a form not followed here: a negation, a character class or
    an escape."""
    if pattern.startswith("!") or any(c in pattern for c in "[]\\"):
        return None
    directory = pattern.endswith("/")
    body = pattern.strip("/")
    if pattern in ("*", "**", "/**"):
        return re.compile(".*")   # every file; `/*` is the root's own files only
    anchored = pattern.startswith("/") or "/" in body
    parts = re.split(r"(/\*\*/|\*\*/|/\*\*|\*\*|\*|\?)", body)
    rx = "".join({"/**/": "/(?:.*/)?", "**/": "(?:.*/)?", "/**": "/.*", "**": ".*", "*": "[^/]*",
                  "?": "[^/]"}.get(x, re.escape(x)) for x in parts)
    head = "" if anchored else "(?:.*/)?"
    # A directory's files at any depth; a last part with a wildcard names files
    # at that level only (`docs/*` is not `docs/sub/x.md`, GitHub's docs).
    last = body.rsplit("/", 1)[-1]
    tail = "/.*" if directory else ("" if any(c in last for c in "*?") else "(?:/.*)?")
    return re.compile(f"{head}{rx}{tail}" if body else ".*")


def codeowners_rules(root: Path | None):
    """(file, rules, unread) for the CODEOWNERS file GitHub reads (.github/,
    the root, docs/, the first found), or None when there is none. Each rule
    is (line, pattern, users, teams, regex), logins lowercased, emails left
    out; `unread` holds the (line, pattern) of each form not followed here."""
    for rel in CODEOWNERS_FILES:
        f = (root or Path(".")) / rel
        if not f.is_file():
            continue
        rules, unread = [], []
        for n, line in enumerate(render.read(f).splitlines(), 1):
            toks = line.split("#", 1)[0].split()
            if not toks:
                continue
            users = {t[1:].lower() for t in toks[1:] if t.startswith("@") and "/" not in t}
            # A team, or an email (an account not read here): its people are not counted.
            teams = {t[1:].lower() if t.startswith("@") else t.lower() for t in toks[1:]
                     if (t.startswith("@") and "/" in t) or (not t.startswith("@") and "@" in t)}
            rx = codeowners_pattern(toks[0])
            if rx is None:
                unread.append((n, toks[0]))
            else:
                rules.append((n, toks[0], users, teams, rx))
        return rel, rules, unread
    return None


def owning_rules(root: Path | None, rules: list) -> list | None:
    """The rules that are the last match for at least one tracked file: the
    ones GitHub applies (#1275). The files are git's index, so a committed
    `dist/` counts and an ignored build output does not; None when git
    cannot list them. A pattern no tracked file matches today is not judged."""
    try:
        r = experimental.git(root or Path("."), "ls-files", "-z", capture_output=True, timeout=30,
                encoding="utf-8", errors="replace")
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return None
    live: dict[int, tuple] = {}
    for path in filter(None, r.stdout.split("\0")):
        last = next((x for x in reversed(rules) if x[4].fullmatch(path)), None)
        if last is not None:
            live[last[0]] = last
    return [live[k] for k in sorted(live)]


def check_approvals(repo: str, branch: str, pr: dict, reserved: str | None, network: bool,
                    actions_token: bool, root: Path | None = None) -> None:
    """The approvals the pull-request rule requires against the people
    (#1150), a WARN either way it does not fit. Two or more people can merge
    and no approval is required, so neither has to look at the other's
    change: who can merge is the admins where the merge ruleset stands (an
    agent's own account is a collaborator with write, never the admin), and
    everyone with write where it does not. Or an approval is required and
    one person at most can give one that counts, so their own pull requests
    cannot merge: GitHub counts an approval from anyone with write, and with
    code owners' review on, only from a code owner, so there it is those
    with write whom this checkout's CODEOWNERS names. Bots are not people."""
    required = pr.get("required_approving_review_count")
    if not isinstance(required, int):
        return
    got = web.api(f"repos/{repo}/collaborators?per_page=100", network, paginate=True)
    if not isinstance(got, list) and actions_token:
        registry.emit("FC-E35", "review", "review", reader=registry.ADMIN_READER)
        return
    if not isinstance(got, list):
        registry.emit("FC-E35", "info", "unread", {"branch": branch})
        return
    role = "admin" if reserved in ("stands", "never") else "push"
    who = sorted(c.get("login", "?") for c in got if isinstance(c, dict) and c.get("type") != "Bot"
                 and (c.get("permissions") or {}).get(role) is True)
    writers = sorted(c.get("login", "?") for c in got if isinstance(c, dict) and c.get("type") != "Bot"
                     and (c.get("permissions") or {}).get("push") is True)
    # GitHub counts the approvals required from anyone with write, and with
    # code owners' review on requires, besides, one from a code owner (#1235
    # review): the two are counted apart. An author cannot approve their own
    # pull request, so one of theirs needs `required` from the other writers,
    # and a code owner's needs another code owner. GitHub applies the last
    # pattern that matches each file, and a file no pattern names needs no
    # code owner (#1275): so each pattern that is some file's last match is
    # counted on its own. A team in CODEOWNERS may hold code owners that are
    # not read, and a glob this does not follow is not matched: then that
    # pattern's count is not made.
    co = pr.get("require_code_owner_review") is True and required >= 1
    read_owners = codeowners_rules(root) if co else None
    rel, rules, unread = read_owners if read_owners is not None else ("", [], [])
    alone: list[tuple[str, list[str]]] = []
    teams: set[str] = set()
    live = owning_rules(root, rules) if read_owners is not None else []
    unlisted = live is None   # the tracked files could not be listed: no line is known to apply
    for _, pattern, users, tms, _ in live or []:
        owners_w = [w for w in writers if w.lower() in users]
        if not (users or tms) or len(owners_w) >= 2:
            continue   # unowned there, or two code owners can approve each other
        if tms:
            teams |= tms
        else:
            alone.append((pattern, owners_w))
    count_short = required >= 1 and len(writers) <= required
    values = {"branch": branch, "who": ", ".join(who) or "nobody", "how": "", "rel": rel,
              "approvers": ", ".join(writers) or "nobody",
              "people": f"{len(who)} {'person' if len(who) == 1 else 'people'}",
              "required": f"{required} approval{'' if required == 1 else 's'}", "repo": repo}
    if count_short:
        registry.emit("FC-E35", "warn", "alone", values)
        registry.emit("FC-E35", "info", "hint", dict(values, preset="one-person" if len(writers) <= 1 else "two-people"))
    elif unlisted:
        registry.emit("FC-E35", "info", "files", values)
    elif unread or alone or teams:
        for n, pattern in unread:
            registry.emit("FC-E35", "info", "pattern", dict(values, line=n, pattern=pattern))
        for pattern, owners_w in alone:
            owners = f"one code owner with write ({owners_w[0]})" if owners_w else "no code owner with write"
            registry.emit("FC-E35", "warn", "owned", dict(values, pattern=pattern, owners=owners))
        if alone:
            registry.emit("FC-E35", "info", "owners", dict(values, patterns=", ".join(p for p, _ in alone)))
        if teams:
            registry.emit("FC-E35", "info", "teams", dict(values, teams=", ".join(t if "@" in t else f"@{t}" for t in sorted(teams))))
    elif not who:
        registry.emit("FC-E35", "info", "nobody", dict(values, role="admin" if role == "admin" else "write"))
    elif len(who) >= 2 and required == 0:
        registry.emit("FC-E35", "warn", "none", values)
        registry.emit("FC-E35", "info", "hint", dict(values, preset="two-people"))
    else:
        registry.emit("FC-E35", "pass", "good", values)


def bypass_key(actor: dict) -> tuple[str, str, str]:
    return (str(actor.get("actor_id")), str(actor.get("actor_type")), str(actor.get("bypass_mode")))


def check_merge_ruleset(repo: str, branch: str, rules: list, merge: dict | None, network: bool,
                        actions_token: bool) -> tuple[set, str | None]:
    """The second ruleset the door applies (ruleset-merge.json, #568): the
    `update` rule alone, with the repository's admin role exempt from it, so
    an account with write access cannot merge and the admin still can, by
    every path it had. Recognised by its `update` rule; returns the ids judged here, which
    the no-bypass check then leaves alone, and what was found: "stands" (a
    PASS), "never" (its actors unread, but GitHub says this login can never
    bypass it), "missing" (the WARN) or None (anything else). A ruleset that carries `update`
    beside other rules is not one: its bypass would reach those rules, so it
    stays under the no-bypass check as well."""
    carriers = {r.get("ruleset_id") for r in rules if r.get("type") == "update"
                and r.get("ruleset_source_type") == "Repository" and r.get("ruleset_id")}
    if merge is None:
        if carriers:
            registry.emit("FC-E25", "info", "nocompare", {"branch": branch})
        return set(), None
    if not carriers:
        if any(r.get("type") == "update" for r in rules):
            registry.emit("FC-E25", "unknown", "outside", {"branch": branch}, reason="a ruleset outside this repository")
            return set(), None
        # Not in effect is not absent: a merge ruleset switched to evaluate or
        # disabled, or scoped off the default branch, is missing from the
        # branch's rules but still there, and then the merge is open while
        # it looks reserved. This repository's other rulesets are read for
        # one that carries `update`.
        listed = web.api(f"repos/{repo}/rulesets?per_page=100", network, paginate=True)
        if listed is web.ERROR or (listed is not web.ABSENT and not isinstance(listed, list)):
            registry.emit("FC-E25", "unknown", "unlisted", {"branch": branch}, reason="the rulesets not listed")
            return set(), None
        in_effect = {r.get("ruleset_id") for r in rules}
        idle = []
        for item in listed if isinstance(listed, list) else []:
            rid = item.get("id") if isinstance(item, dict) else None
            if not rid or rid in in_effect or item.get("source_type", "Repository") != "Repository":
                continue
            rs = web.api(f"repos/{repo}/rulesets/{rid}", network)
            # A tag ruleset (ruleset-tags.json, #772) carries `update` too and
            # never governs a branch.
            if isinstance(rs, dict) and rs.get("target", "branch") == "branch" \
                    and any(r.get("type") == "update" for r in rs.get("rules", [])):
                idle.append(f"ruleset {rid} ({rs.get('enforcement')}, {rs.get('target')}, {rs.get('conditions')})")
        if idle:
            registry.emit("FC-E25", "fail", "idle", {"branch": branch, "idle": "; ".join(idle),
                                            "enforcement": merge["enforcement"], "conditions": merge["conditions"]})
            return set(), None
        # A WARN, not a FAIL: every repository made before #568 lacks it, and
        # `ci / floor-check` runs in each of them; while the agent works under
        # the person's own account it changes nothing.
        registry.emit("FC-E25", "warn", "missing", {"branch": branch})
        registry.emit("FC-E25", "info", "create", {"repo": repo})
        return set(), "missing"
    want_types = sorted(r["type"] for r in merge["rules"])
    want_actors = sorted(bypass_key(a) for a in merge["bypass_actors"])
    judged = set()
    passed = []
    cannot_bypass: list[bool] = []
    for rid in sorted(carriers):
        types = sorted({r.get("type") for r in rules if r.get("ruleset_id") == rid})
        if types != want_types:
            registry.emit("FC-E25", "fail", "types", {"branch": branch, "rid": rid, "types": types, "want": want_types})
            continue
        judged.add(rid)
        rs = web.api(f"repos/{repo}/rulesets/{rid}", network)
        # Its scope as well as its actor: widened to every branch, it still
        # lists `update` on the default branch, and stops everyone but the
        # admin from pushing a branch at all.
        scope_keys = ("target", "enforcement", "conditions")
        scope = {k: rs[k] for k in scope_keys} if isinstance(rs, dict) and all(k in rs for k in scope_keys) else None
        want_scope = {k: merge[k] for k in scope_keys}
        if scope is not None and scope != want_scope:
            registry.emit("FC-E25", "fail", "scope", {"rid": rid, "scope": scope, "want": want_scope})
            continue
        actors = rs.get("bypass_actors") if isinstance(rs, dict) else None
        # GitHub's own answer for this login, readable without the actors.
        cannot_bypass.append(isinstance(rs, dict) and rs.get("current_user_can_bypass") == "never")
        if actors is None and actions_token:
            registry.emit("FC-E25", "review", "review", {"rid": rid}, reader=registry.ADMIN_READER)
        elif actors is None:
            registry.emit("FC-E25", "unknown", "unread", {"rid": rid}, reason="bypass actors not read")
        elif sorted(bypass_key(a) for a in actors) != want_actors:
            registry.emit("FC-E25", "fail", "actors", {"rid": rid, "actors": actors, "want": merge["bypass_actors"]})
        elif scope is None:
            registry.emit("FC-E25", "unknown", "noscope", {"rid": rid}, reason="the scope not read")
        else:
            registry.emit("FC-E25", "pass", "good", {"rid": rid})
            passed.append(rid)
    if passed and len(passed) == len(carriers):
        return judged, "stands"
    # A login without the admin role cannot read the bypass actors (#569's
    # run): the line above is a SKIP, but GitHub still says whether this login
    # can bypass the ruleset, and "never" on every carrier in its scope means
    # its merge is refused.
    if cannot_bypass and len(cannot_bypass) == len(carriers) and all(cannot_bypass):
        return judged, "never"
    return judged, None


def check_merge_setup(branch: str, meta: dict, reserved: str | None, actions_token: bool) -> None:
    """Whether "merge on your word" is guidance or a boundary for the login
    this run reads with (#569): the login the agent inherits, when the skill
    runs in its session. GitHub lets the admin role past the merge ruleset
    whatever the token's own permissions (#517 measured the bypass following
    the account's role), so `permissions.admin` on the repository, the
    account's role, decides. The Actions token is not the agent's login, so
    `ci / floor-check` does not decide it; an unread role is not verified.
    `reserved` is check_merge_ruleset's answer, or "no rules" and "unread"
    when the branch's rules were empty or could not be read."""
    if actions_token:
        registry.emit("FC-E26", "review", "review", reader=registry.ADMIN_READER)
        return
    perms = meta.get("permissions")
    admin = perms.get("admin") if isinstance(perms, dict) else None
    push = perms.get("push") if isinstance(perms, dict) else None
    if not isinstance(admin, bool):
        registry.emit("FC-E26", "unknown", "role", reason="the role not read")
    elif not admin and push is False:
        registry.emit("FC-E26", "pass", "readonly")
    elif not admin and push is not True:
        registry.emit("FC-E26", "unknown", "write", reason="write access not read")
    elif admin:
        registry.emit("FC-E26", "info", "admin")
    elif reserved == "stands":
        registry.emit("FC-E26", "pass", "stands", {"branch": branch})
    elif reserved == "never":
        # Only this login's answer: whether the admin is still exempt, so
        # the person's merge goes through, is in the actors it cannot read.
        registry.emit("FC-E26", "pass", "never", {"branch": branch})
    elif reserved == "missing":
        registry.emit("FC-E26", "info", "missing")
    elif reserved == "no rules":
        registry.emit("FC-E26", "info", "norules", {"branch": branch})
    elif reserved == "unread":
        registry.emit("FC-E26", "unknown", "unread", {"branch": branch}, reason="the rules not read")
    else:
        registry.emit("FC-E26", "unknown", "shape", reason="the merge ruleset not in its shape")
