"""floor-check: Where a repository came from, and its archetype's guess (#1106).

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import ast
import base64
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

from . import adoption_record, core, leftovers, registry, render, web

# --- Where a repository came from, and its archetype's guess (#1106) -----------------
# Each piece of evidence names the archetypes it fits; the guess is the one archetype
# every piece fits, else none (the person confirms the archetype in the plan anyway).
FRAMEWORKS = (("django", ("web",), "Django"), ("fastapi", ("backend",), "FastAPI"),
              ("flask", ("backend",), "Flask"), ("starlette", ("backend",), "Starlette"),
              ("litestar", ("backend",), "Litestar"), ("aiohttp", ("backend",), "aiohttp"),
              ("streamlit", ("dashboard",), "Streamlit"), ("dash", ("dashboard",), "Dash"),
              ("gradio", ("dashboard",), "Gradio"), ("torch", ("data-ml",), "PyTorch"),
              ("tensorflow", ("data-ml",), "TensorFlow"), ("scikit-learn", ("data-ml",), "scikit-learn"))
# Which archetypes each service file fits: a Dockerfile is the container the service
# archetypes carry; render.yaml is a Render service, which web, dashboard and a backend's
# worker use; fly.toml and a Procfile run a web process.
SERVICE_FILES: tuple[tuple[str, tuple[str, ...]], ...] = (("Dockerfile", core.CONDITIONAL_ARCHETYPES), ("render.yaml", ("backend", "dashboard", "web")),
                 ("fly.toml", ("backend", "dashboard", "web")), ("Procfile", ("backend", "dashboard", "web")))


def repository_origin(root: Path) -> tuple[str, str]:
    """(verdict, evidence): `plinth` when .copier-answers.yml names the door's
    template, `other-template:<_src_path>` (the adoption record's form) when it
    names another, `none` with no answers file or no `_src_path` in it, and
    `unknown` when the door's own template cannot be read here (#1106 review:
    never `other-template` for what may be the door's). Only a `gh:` or
    `https://` repository address is printed (#1390); any other source is
    `other-template:local`, not printed: it may name the owner's machine."""
    answers = leftovers.copier_answers(root)
    if answers is None:
        return "none", "no .copier-answers.yml"
    src = answers.get("_src_path", "")
    if not src:
        return "none", ".copier-answers.yml names no _src_path"
    pin = leftovers.new_project_pin()
    if pin is None:
        return "unknown", "the door's template could not be read beside the checker: check needed"
    if src == f"gh:{pin[0]}":
        return "plinth", f".copier-answers.yml _src_path {src}"
    # Only a source it can show is printed (#1390): a gh: or https:// repository address.
    # Anything else (a Windows or relative path, an SSH address) may name the owner's machine.
    seg = r"[A-Za-z0-9][A-Za-z0-9_.-]*"
    if not (re.fullmatch(rf"gh:{seg}/{seg}", src) or re.fullmatch(rf"https://{seg}/{seg}/{seg}", src)):
        return "other-template:local", ".copier-answers.yml _src_path is not a gh: or https:// repository address (not printed)"
    return f"other-template:{src}", f".copier-answers.yml _src_path {src}"


def _dist_name(entry: object) -> str | None:
    """A requirement's distribution name (PEP 508's leading name), normalised
    as PEP 503 does, or None for anything else (an option line, a URL, a path)."""
    m = re.match(r"\s*([A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?)\s*(?:[\[<>=!~;@(]|$)", str(entry))
    return re.sub(r"[-_.]+", "-", m.group(1)).lower() if m else None


_REQ_NAME = r"[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?"
_REQ_VERSIONS = r"(?:===|~=|==|!=|<=|>=|<|>)\s*[A-Za-z0-9.*+!_-]+(?:\s*,\s*(?:===|~=|==|!=|<=|>=|<|>)\s*[A-Za-z0-9.*+!_-]+)*"
# One plain requirement (#1390): a name, extras, a version specifier, markers. The checker reads
# with the standard library only, so any other line is not read for certain.
_REQ_PLAIN = re.compile(rf"{_REQ_NAME}\s*(?:\[\s*(?:{_REQ_NAME}(?:\s*,\s*{_REQ_NAME})*)?\s*\])?"
                        rf"\s*(?:\(\s*{_REQ_VERSIONS}\s*\)|{_REQ_VERSIONS})?\s*(?:;\s*\S.*)?")


def _requirements_line(raw: str) -> tuple[str | None, str | None]:
    """(the distribution name, None) for a line read for certain, (None, what
    it is) for any other non-empty line, and (None, None) for a blank or
    comment line. pip joins a line ending in a backslash with the next unless
    it is a whole comment, and drops a comment from a `#` at the start or after
    a space; a plain line is one requirement as `_REQ_PLAIN` reads it."""
    if raw.endswith("\\") and not raw.lstrip().startswith("#"):
        return None, "a continued line"
    ln = re.sub(r"(^|\s)#.*$", "", raw).strip()
    if not ln:
        return None, None
    if ln.startswith("-"):
        return None, f"an option line ({ln.split()[0]})"
    if re.search(r"\s--?hash\b", ln):
        return None, "a hash"
    if "@" in ln or "://" in ln or "/" in ln or "\\" in ln or ln.startswith((".", "~")) \
            or re.search(r"\.(?:whl|zip|tar|tgz|tbz|txz|tlz|tar\.(?:gz|bz2|xz|lz|lzma))$", ln.split(";")[0].strip(), re.IGNORECASE):
        # pip reads a name ending in an archive's extension as a file beside it (#1390 review)
        return None, "a URL or path"
    if "${" in ln or not _REQ_PLAIN.fullmatch(ln):   # pip expands ${VAR}: a value not read here
        return None, "a line this guess does not parse"
    return _dist_name(ln), None


def guess_archetype(root: Path) -> tuple[str | None, list[tuple[str, tuple[str, ...]]]]:
    """The archetype the files point to, and the evidence: (what was seen, the
    archetypes it fits). A wrong confident guess is worse than none (#1106
    review): pyproject.toml is read with tomllib (Python 3.11's), never by hand,
    and where it cannot be (an older Python, a file that does not parse) that is
    evidence that fits no archetype, so no guess. Dependencies are [project]'s
    `dependencies` and the requirements files' names; a place this does not read
    (setup.py, Poetry's tables, a framework among optional dependencies) fits no
    archetype either."""
    ev: list[tuple[str, tuple[str, ...]]] = []
    data: dict = {}
    py = root / "pyproject.toml"
    if py.is_file():
        try:
            loaded = importlib.import_module("tomllib").loads(render.read(py))
            data = loaded if isinstance(loaded, dict) else {}
        except ImportError:
            ev.append(("pyproject.toml, which this Python cannot read (no tomllib before 3.11)", ()))
        except ValueError:
            ev.append(("pyproject.toml, which does not parse as TOML", ()))
    got = data.get("project")
    project: dict = got if isinstance(got, dict) else {}
    got = data.get("tool")
    tool: dict = got if isinstance(got, dict) else {}
    if project.get("scripts"):
        ev.append(("pyproject.toml has a [project.scripts] entry", ("cli",)))
    # Metadata declared elsewhere is not read (#1378 review): a dynamic field, other entry
    # points, or setup.cfg's [options] (its dependencies sit beside its console_scripts).
    dynamic = project.get("dynamic")
    unread = [d for d in (dynamic if isinstance(dynamic, list) else [])
              if d in ("scripts", "gui-scripts", "entry-points", "dependencies", "optional-dependencies")]
    if unread:
        ev.append((f"pyproject.toml declares {', '.join(map(str, unread))} dynamic, which this guess does not read", ()))
    if project.get("gui-scripts") or project.get("entry-points"):
        ev.append(("pyproject.toml has gui-scripts or entry-points, which this guess does not read", ()))
    cfg = root / "setup.cfg"
    if cfg.is_file() and re.search(r"^\[options(\.[a-z_]+)?\]", render.read(cfg), re.MULTILINE):
        ev.append(("setup.cfg's [options], which this guess does not read", ()))
    if "poetry" in tool:
        ev.append(("pyproject.toml has Poetry tables, which this guess does not read", ()))
    if (root / "setup.py").is_file():
        ev.append(("setup.py, which this guess does not read", ()))
    deps_list = project.get("dependencies")
    deps = {n for n in map(_dist_name, deps_list if isinstance(deps_list, list) else []) if n}
    extras: set[str] = set()
    for table in (project.get("optional-dependencies"), data.get("dependency-groups")):
        for group in (table.values() if isinstance(table, dict) else []):
            extras |= {n for n in map(_dist_name, group if isinstance(group, list) else []) if n}
    for rf in sorted([*root.glob("requirements*.txt"), *root.glob("requirements/*.txt")]):
        if rf.is_file():
            told: set[str] = set()
            joined = False   # this line ends one a backslash continued: told once, as that line
            for raw in render.read(rf).removeprefix("\ufeff").splitlines():   # pip drops a byte-order mark
                n, what = _requirements_line(raw)
                if joined:
                    joined = what == "a continued line"
                    continue
                joined = what == "a continued line"
                if n:
                    deps.add(n)
                elif what and what not in told:   # not read for certain: no guess (#1378 review, #1390)
                    told.add(what)
                    # -r, -c, -e and the rest: a source not followed (#1378 review)
                    verb = "follow" if what.startswith("an option line") else "read"
                    ev.append((f"{rf.relative_to(root).as_posix()} has {what}, which this guess does not {verb}", ()))
    for name, fits, shown in FRAMEWORKS:
        if name in deps:
            ev.append((f"a {shown} dependency", fits))
        elif name in extras:
            ev.append((f"{shown} among optional dependencies, which may or may not run", ()))
    for f, serves in SERVICE_FILES:
        if (root / f).is_file():
            ev.append((f"{f} (a service)", serves))
    if not ev and "dependencies" in project and "build-system" in data:
        ev.append(("pyproject.toml builds a package, with no entry point, framework or service", ("library",)))
    if not ev:
        return None, ev
    fit = set(ev[0][1]).intersection(*(set(f) for _, f in ev[1:]))
    return (fit.pop() if len(fit) == 1 else None), ev


def print_guess(root: Path, fmt: str) -> int:
    """--guess-archetype: where the repository came from, and the archetype its
    files point to, each with its evidence. A flag ci / floor-check never passes."""
    origin, why = repository_origin(root)
    guess, ev = guess_archetype(root)
    if fmt == "json":
        print(json.dumps({"origin": origin, "origin_evidence": why, "archetype": guess,
                          "evidence": [{"seen": s, "fits": list(f)} for s, f in ev]}, indent=2))
        return 0
    print(f"origin: {origin} ({why})")
    if guess:
        print(f"archetype: {guess} (a guess for the person to confirm)")
    else:
        why = (" (a place this guess does not read)" if any(not f for _, f in ev)
               else " (the evidence points to more than one)" if ev else " (no evidence found)")
        print("archetype: no guess" + why)
    for seen, fits in ev:
        print(f"  evidence: {seen}; fits {', '.join(fits) or 'no archetype'}")
    return 0


def resolve_plinth_pin(root: Path) -> tuple[str | None, str | None]:
    """The commit of coolbress/plinth this repository's CI calls today
    (#219): read from its own workflow `uses:` lines, the live truth
    Dependabot moves and `.copier-answers.yml` never does (a `plinth_sha` an
    update would otherwise take from a stale recorded answer or the
    template's own default, neither of which is what Dependabot last set).
    Returns (sha, None) once established, or (None, reason) when it is not.
    A plinth `uses:` not pinned to a full commit SHA is unknown too, not
    silently dropped: today's pin is not established while any of them could
    be tracking a moving ref (#233 review). So is any `uses:` this checker
    cannot parse at all (flow style, an anchored or explicit key): its value
    is unread, so it cannot be ruled out as a second, disagreeing plinth pin
    either (#233 review, round 2)."""
    shas: set[str] = set()
    loose = unread = False
    for p in leftovers.workflow_files(root):
        for _, value, readable in leftovers.iter_uses(render.read(p)):
            if not readable:
                unread = True
            elif value.startswith(f"{core.PLINTH_REPO}/"):
                ref = value.rpartition("@")[2]
                if re.fullmatch(r"[0-9a-fA-F]{40}", ref):
                    shas.add(ref)
                else:
                    loose = True
    if unread:
        return None, "a workflow uses: line could not be read; it may or may not pin coolbress/plinth"
    if loose:
        return None, f"a {core.PLINTH_REPO} workflow uses: line is not pinned to a full commit SHA"
    if len(shas) == 1:
        return next(iter(shas)), None
    if not shas:
        return None, f"no {core.PLINTH_REPO} workflow uses: line found"
    return None, f"workflow pins disagree: {', '.join(sorted(shas))}"


def resolve_gitlab_pin(root: Path) -> tuple[str | None, str | None, str | None]:
    """On GitLab (#547 review): the commit and checksum of the include of
    plinth's GitLab pipeline in .gitlab-ci.yml, the pin the pipeline runs
    today, as resolve_plinth_pin reads the workflows on GitHub. Not a YAML
    parser: the `remote:` line of the URL, and the `integrity:` line right
    after it, as the template renders them. Returns (sha, integrity, None),
    or (None, None, reason) unless there is exactly one such include, at a
    full commit SHA, with a checksum, and no other line naming plinth."""
    p = root / ".gitlab-ci.yml"
    if not p.is_file():
        return None, None, "no .gitlab-ci.yml"
    text = render.read(p)
    url = r"https://raw\.githubusercontent\.com/coolbress/plinth/([^/\s'\"]+)/gitlab/python-ci\.yml"
    found = re.findall(rf"^[ \t]*-?[ \t]*remote:[ \t]*['\"]?{url}['\"]?[ \t]*\n[ \t]*integrity:[ \t]*['\"]?sha256-([A-Za-z0-9+/]{{43}}=)['\"]?[ \t]*$",
                       text, re.MULTILINE)
    # The template's own comment names coolbress/plinth; only the definition counts.
    mentions = sum(1 for ln in text.splitlines() if not ln.lstrip().startswith("#") and "coolbress/plinth" in ln.lower())
    if len(found) != 1 or mentions != 1:
        return None, None, ("the include of plinth's GitLab pipeline is not one `remote:` line followed by its "
                            "`integrity:` line, as the template renders it")
    sha, integrity = found[0]
    if not re.fullmatch(r"[0-9a-fA-F]{40}", sha):
        return None, None, f"the include of plinth's GitLab pipeline is at {sha}, not a full commit SHA"
    return sha, integrity, None


# What both the report and --print-behind say of an adopted repository (#1341).
ADOPTED = "adopted: no template to drift from"


def template_drift(root: Path, host: str | None = None, network: bool = False, move: bool = False) -> dict:
    """Where this repository stands against the template tag plinth is
    tested with, and the one `copier update` command that moves it there
    (#219). Offline but for the one compare named at the end. The drift item below prints it; --print-update-command
    prints the command alone for the template-update skill (#232), so the
    command that runs is the one this item prints, never a second
    construction of it. `state` is skip, adopted, ahead, current or behind;
    adopted is a repository with .plinth-adoption.yml that plinth's template
    did not make (#1341); `reason` says why a skip was not verified, or why
    there is no template to compare; `cmd` is set only when behind and the
    plinth pin is established, and `why_not` says why it is not. At the
    target tag on GitHub with an owner answer recorded true, `state` is
    current and `cmd` a same-tag line, which owner_shared keeps only when
    that answer turns false (#770); the drift item does not print it. `host` is
    the host the run resolved (--host first, then the answers); without it,
    the answers' `host:` (#547 review). When the workflows call plinth at two
    commits and every other one is an ancestor of the ci job's, `cmd` carries
    the ci job's and `moves` names each file the update moves forward (#793);
    that needs GitHub's compare, so `network` (or fixtures) decides it."""
    pin = leftovers.new_project_pin()
    if pin is None:
        return {"state": "skip", "reason": "scripts/new-project.sh not found beside the checker, or unreadable"}
    template_repo, target, target_sha, copier_version = pin
    out: dict = {"template_repo": template_repo, "target": target, "target_sha": target_sha}

    adopted = "adopted" if (root / adoption_record.ADOPTION_FILE).is_file() else "skip"
    answers = leftovers.copier_answers(root)
    if answers is None:
        return {**out, "state": adopted, "reason": "no .copier-answers.yml: not made by the door"}
    src_path = answers.get("_src_path", "")
    # Exactly what the door writes, not a substring: a foreign source such as
    # a local checkout at .../coolbress/plinth-template would otherwise pass
    # too, and copier update would then pull from it, not the real template
    # (#233 review).
    if src_path != f"gh:{template_repo}":
        # Adopted only when the source names another repository: plinth's under
        # another spelling, a local path or an SSH address may be behind.
        m = re.fullmatch(r"(?:gh:|gl:|https://[^/]+/)([^/]+/.+)", src_path)
        other = m and m.group(1).rstrip("/").removesuffix(".git").lower() != template_repo.lower()
        return {**out, "state": adopted if other else "skip",
                "reason": f"_src_path {src_path!r} is not gh:{template_repo}, the door's own form"}
    if "_commit" not in answers:
        return {**out, "state": "skip", "reason": ".copier-answers.yml has no _commit"}
    recorded = answers["_commit"]
    if not re.fullmatch(r"v\d+\.\d+\.\d+", recorded):
        return {**out, "state": "skip", "reason": f"recorded tag {recorded!r} is not an exact release tag"}
    out["recorded"] = recorded

    def key(tag: str) -> tuple[int, ...]:
        return tuple(int(x) for x in tag[1:].split("."))

    if key(recorded) > key(target):
        return {**out, "state": "ahead"}
    state = "behind"
    if recorded == target:
        # At the target tag there is nothing to update, unless an owner
        # answer recorded true may no longer hold (#770): the owner's shared
        # templates were removed after this repository was made. copier
        # update at the same tag renders what the answer changed (measured,
        # copier 9.18.2); owner_shared decides whether it changed.
        # An archetype move (#1004) is a same-tag line too.
        if not move and ((host or answers.get("host")) == "gitlab"
                         or not any(answers.get(k) == "true" for k in OWNER_KEYS)):
            return {**out, "state": "current"}
        state = "current"
    out["move"] = move

    integrity = None
    if (host or answers.get("host")) == "gitlab":
        sha, integrity, why_not = resolve_gitlab_pin(root)
    else:
        sha, why_not = resolve_plinth_pin(root)
        if sha is None and str(why_not).startswith("workflow pins disagree"):
            moves = leftovers.pins_forward(root, network)
            if moves:
                sha, why_not, out["moves"] = moves[0][2], None, moves
    # --defaults: without a terminal copier update stops at "Interactive
    # session required" (measured, copier 9.18.2), and the skill that runs
    # this line has none. It answers each question with the recorded answer.
    if sha and copier_version is None:
        copier_version, why_copier = leftovers.copier_version_at(sha, network)
        if copier_version is None:
            sha, why_not = None, why_copier
    out.update(copier_version=copier_version)
    out["integrity"] = integrity
    out["host"] = host or answers.get("host")
    return {**out, "state": state, "cmd": update_line(out, sha, integrity) if sha else None, "why_not": why_not, "live": sha}


def update_line(d: dict, pin: str, integrity: str | None = None) -> str:
    """The `copier update` line to the target tag, carrying plinth pin `pin`,
    and on GitLab the include's checksum at that pin: a pin moved without its
    checksum fails every pipeline before a job runs. It fetches the tag's
    pinned commit, not the tag (#519): copier still records the tag as
    `_commit` (measured, copier 9.18.2). copier's dependencies are pinned by
    tools/copier/uv.lock, which template-update.sh passes as UV_CONSTRAINT when
    it runs this line (#1220): the line itself names no path on this machine."""
    return (f"uvx --from copier=={d['copier_version']} "
            f"copier update --defaults --vcs-ref {d['target_sha']} --data plinth_sha={pin}"
            + (f" --data plinth_gitlab_integrity={shlex.quote(integrity)}" if integrity else "")
            + d.get("owner_data", ""))


SHARED_GITHUB = Path(__file__).resolve().parent.parent / "lib" / "shared-github.sh"
# GitHub reads a pull-request template in either case: the same six paths as
# scripts/records-check.py, new-project.sh and template-update.sh (#1484).
PR_TEMPLATE_PATHS = ("PULL_REQUEST_TEMPLATE.md", "pull_request_template.md",
                     ".github/PULL_REQUEST_TEMPLATE.md", ".github/pull_request_template.md",
                     "docs/PULL_REQUEST_TEMPLATE.md", "docs/pull_request_template.md")
OWNER_KEYS = ("owner_has_pr_template", "owner_has_issue_forms")


def shared_fetched(data, text) -> str:
    """An `api` answer as new-project.sh's gh_read writes it, for the
    functions in scripts/lib/shared-github.sh."""
    if data is web.ABSENT:
        return "err:HTTP 404 Not Found"
    if data is web.ERROR:
        return "err:offline or API error"
    got = text(data)
    return "err:an unexpected response" if got is None else "ok:" + got


def shared_decide(fn: str, *answers: str) -> str:
    """One decision of scripts/lib/shared-github.sh, run with bash, so the
    checker and the door decide alike; `unknown: <why>` when it cannot run."""
    try:
        r = subprocess.run(["bash", "-c", '. "$0" && "$@"', str(SHARED_GITHUB), fn, *answers],
                           capture_output=True, text=True, check=False)
    except OSError as e:
        return f"unknown: {fn} did not run ({e})"
    out = r.stdout.strip()
    return out if r.returncode == 0 and out else f"unknown: {fn} gave no answer ({r.stderr.strip()})"


def owner_dotgithub_public(owner: str, network: bool) -> str:
    """`shared_repo_public` on `<owner>/.github`: yes, no (private or none),
    or `unknown: <why>`. GitHub inherits from a public one only."""
    if not SHARED_GITHUB.is_file():
        return f"unknown: {SHARED_GITHUB} not found beside the checker"
    return shared_decide("shared_repo_public", shared_fetched(
        web.api(f"repos/{owner}/.github", network),
        lambda j: j.get("visibility") if isinstance(j, dict) and isinstance(j.get("visibility"), str) else None))


def owner_shared(d: dict, owner: str | None, network: bool, root: Path) -> None:
    """On GitHub, give the update line the owner's answers, as
    /plinth:new-project gives `copier copy` (#726): whether `<owner>/.github`
    publishes a pull-request template and issue forms. Without them the
    update reads both as false, and a form the target tag added lands as one
    local file, which hides every form the owner shares. The same reads as
    new-project.sh, decided by the same functions (scripts/lib/shared-github.sh);
    fetched here, through `api`, so fixtures serve them. A read that fails is
    not an answer: `cmd` is withdrawn and `why_not` says why.

    An answer is true only while this repository has none of its own. Its
    own already replace the owner's (the forms per folder, the pull-request
    template per file), so a new one beside them hides nothing; and true
    would have copier delete them, a form edited by hand included, without
    a conflict (measured, copier 9.18.2). `owner_notes` say when either
    happens, and when the owner's folder holds a config and no form."""
    if not d.get("cmd") or (d.get("host") or "github") == "gitlab":
        return
    forms_dir = root / ".github" / "ISSUE_TEMPLATE"
    own_forms = forms_dir.is_dir() and any(p.is_file() and p.suffix in core.FORM_SUFFIXES for p in forms_dir.iterdir())
    own_pr = any((root / p).is_file() for p in PR_TEMPLATE_PATHS)
    notes: list[str] = []
    d["owner_notes"] = notes

    def withdraw(why: str) -> None:
        d["cmd"], d["why_not"] = None, why

    if own_forms and own_pr:
        d["owner_data"] = " --data owner_has_pr_template=false --data owner_has_issue_forms=false"
        d["cmd"] = update_line(d, d["live"], d.get("integrity"))
        if d["state"] == "current" and not d.get("move"):  # its own files: a recorded true changes nothing here
            d["cmd"] = None
        return
    if not owner:
        withdraw("no --repo, so whether the owner's .github publishes a pull-request template or issue forms was "
                 "not read; without that answer the update reads both as false and can write a form that hides "
                 "the owner's shared ones")
        return
    if not SHARED_GITHUB.is_file():
        withdraw(f"{SHARED_GITHUB} not found beside the checker, so the owner's .github could not be judged")
        return

    fetched, decide = shared_fetched, shared_decide

    def why(answer: str) -> str:
        return answer.removeprefix("unknown: ")

    shared = f"repos/{owner}/.github"
    vis = owner_dotgithub_public(owner, network)
    if vis.startswith("unknown"):
        withdraw(f"cannot read whether {owner}/.github is public ({why(vis)}); a failed lookup is not an answer: "
                 f"only a public .github repository is inherited from")
        return
    has_pr = has_forms = "no"
    if vis == "yes":
        pr_answers: list[str] = []
        for path in PR_TEMPLATE_PATHS:
            pr_answers += [path, fetched(web.api(f"{shared}/contents/{path}", network), lambda _: "")]
        has_pr = decide("shared_of", *pr_answers)
        listing = web.api(f"{shared}/contents/.github/ISSUE_TEMPLATE", network)
        names: list[str] | None = ([e["name"] for e in listing if isinstance(e, dict) and isinstance(e.get("name"), str)]
                                   if isinstance(listing, list) else None)
        form_answers = [fetched(listing, lambda _: None if names is None else "\n".join(names))]
        for name in names or []:
            form_answers += [name, fetched(web.api(f"{shared}/contents/.github/ISSUE_TEMPLATE/{name}", network),
                                           lambda j: j.get("content") if isinstance(j, dict)
                                           and isinstance(j.get("content"), str) else None)]
        has_forms = decide("shared_forms", *form_answers)
        bad = has_pr if has_pr.startswith("unknown") else has_forms
        if bad.startswith("unknown"):
            withdraw(f"cannot read whether {owner}/.github publishes shared templates ({why(bad)}); a failed lookup "
                     f"is not an answer: writing ours could replace yours, and skipping ours could leave none")
            return
        if has_forms == "config-only" and not own_forms:
            notes.append(f"{owner}/.github publishes an issue-template config but no form; the update writes "
                         f"the template's forms and config, and that config does not apply here")
    if has_forms == "yes" and own_forms:
        notes.append(f"{owner}/.github shares issue forms, but this repository's own .github/ISSUE_TEMPLATE "
                     f"replaces them; the update keeps those and adds the template's new ones beside them")
    if has_pr == "yes" and own_pr:
        notes.append(f"{owner}/.github shares a pull-request template, but this repository has its own; the "
                     f"update keeps it")
    pr = has_pr == "yes" and not own_pr
    forms = has_forms == "yes" and not own_forms
    # A recorded true whose files the owner no longer publishes, in a
    # repository with none of its own: the update renders the template's
    # copies and records false (#770). The plan names it before it runs.
    recorded = leftovers.copier_answers(root) or {}
    gone = [f"recorded {key}: true, but {owner}/.github no longer publishes {what} and this repository has none; "
            f"the update renders the template's {path} and records false"
            for key, has, own, what, path in (
                ("owner_has_pr_template", has_pr, own_pr, "a pull-request template", ".github/PULL_REQUEST_TEMPLATE.md"),
                ("owner_has_issue_forms", has_forms, own_forms, "issue forms", ".github/ISSUE_TEMPLATE"))
            if recorded.get(key) == "true" and has != "yes" and not own]
    notes.extend(gone)
    d["owner_data"] = (f" --data owner_has_pr_template={'true' if pr else 'false'}"
                       f" --data owner_has_issue_forms={'true' if forms else 'false'}")
    d["cmd"] = update_line(d, d["live"], d.get("integrity"))
    if d["state"] == "current" and not gone and not d.get("move"):
        d["cmd"] = None


def tested_plinth_pin(template_repo: str, target: str, network: bool,
                      key: str = "plinth_sha", value: str = r"[0-9a-fA-F]{40}",
                      at: str | None = None) -> tuple[str | None, str | None]:
    """The plinth commit the target template tag was tested with: the
    `plinth_sha` default in that tag's copier.yml (#511), or with key and
    value another default there (plinth_gitlab_integrity, #547), read at
    commit `at`, the one the tag is pinned to (#519). Returns
    (value, None), or (None, reason) when it is not read. Not a YAML parser:
    the `default:` line inside the top-level `<key>:` block."""
    data = web.api(f"repos/{template_repo}/contents/copier.yml?ref={at or target}", network)
    if data in (web.ABSENT, web.ERROR):
        return None, f"{template_repo} copier.yml at {target}: offline or API error"
    try:
        text = base64.b64decode(data["content"]).decode()
    except (TypeError, KeyError, ValueError):
        return None, f"{template_repo} copier.yml at {target}: an unexpected contents response"
    m = re.search(rf"^{key}:[ \t]*\n((?:[ \t]+.*\n|[ \t]*\n)*)", text + "\n", re.MULTILINE)
    d = re.search(rf"^[ \t]+default:[ \t]*[\"']?({value})[\"']?[ \t]*$", m.group(1), re.MULTILINE) if m else None
    if not d:
        what = "a full commit SHA" if key == "plinth_sha" else "a checksum"
        return None, f"{template_repo} copier.yml at {target} has no {key} default that is {what}"
    return (d.group(1).lower() if key == "plinth_sha" else d.group(1)), None


def target_tag(d: dict, network: bool) -> tuple[str, str]:
    """Does the target tag still name the commit plinth was tested with,
    new-project.sh's template_sha beside its template_ref (#519)? The doors
    stop before rendering when it does not; the update command is the same
    render, so it is offered only on the same pair. Returns ("pinned", ""),
    ("moved", <the commit it names now>) or ("unread", <why>)."""
    data = web.api(f"repos/{d['template_repo']}/commits/{d['target']}", network)
    if data in (web.ABSENT, web.ERROR):
        return "unread", ("the tag was not found" if data is web.ABSENT else "offline or API error")
    now = data.get("sha") if isinstance(data, dict) else None
    if not isinstance(now, str) or not re.fullmatch(r"[0-9a-fA-F]{40}", now):
        return "unread", "an unexpected commit response"
    return ("pinned", "") if now.lower() == d["target_sha"] else ("moved", now.lower())


def moved_note(d: dict, now: str) -> str:
    return (f"template: {d['target']} now names commit {now}, not {d['target_sha']}, the commit plinth was "
            f"tested with; no update command until a plinth release names the tag's commit again")


def plinth_pin_choice(d: dict, network: bool) -> dict:
    """When the update is behind and the live pin is known: the live pin
    against the one the target tag was tested with (#511). The update
    always carries the live pin, so it never overwrites what Dependabot set
    (#219); a live pin older than the tested one is raised first, in a pull
    request of its own, and the update waits for it (#1183). `state` is
    behind (the tested pin is newer: the update waits), equal, live-ahead or
    unread (not compared: the update waits too, never proceeding as if the
    pin were current); `note` is the one line that says so, naming both SHAs
    when read. When behind, `tested` is the pin to raise to, `integrity` its
    GitLab checksum (or None, said in `note`), and `url` the compare."""
    live = d["live"].lower()
    calls = "the include is at" if d.get("integrity") else "the workflows call"
    target = d["target"]
    tested, why = tested_plinth_pin(d["template_repo"], target, network, at=d["target_sha"])
    if tested is None:
        return {"state": "unread", "note": f"plinth pin: the one {target} was tested with was not read ({why}), "
                                           f"so whether {live} is older was not read"}
    if tested == live:
        return {"state": "equal", "tested": tested,
                "note": f"plinth pin: {calls} {live}, the one {target} was tested with"}
    url = f"https://github.com/{core.PLINTH_REPO}/compare/{live}...{tested}"
    tags: dict[str, list[str]] = {}
    listing = web.api(f"repos/{core.PLINTH_REPO}/tags?per_page=100", network, paginate=True)
    for t in listing if isinstance(listing, list) else []:
        sha = t.get("commit", {}).get("sha", "") if isinstance(t, dict) else ""
        if isinstance(sha, str) and isinstance(t.get("name"), str):
            tags.setdefault(sha.lower(), []).append(t["name"])
    # A failed tag read is said, not shown as an untagged commit (#512 review).
    tag_gap = "" if isinstance(listing, list) else " (release tags not read)"

    def name(sha: str) -> str:
        return f"{sha} ({', '.join(sorted(tags[sha]))})" if sha in tags else sha

    cmp = web.api(f"repos/{core.PLINTH_REPO}/compare/{live}...{tested}", network)
    status = cmp.get("status") if isinstance(cmp, dict) else None
    if status == "ahead":
        n = cmp.get("ahead_by")
        by = f", {n} commit(s) newer" if isinstance(n, int) else ", newer"
        integrity, gap = None, ""
        if d.get("integrity"):
            # On GitLab the pin moves with the checksum the same tag was tested with.
            integrity, why = tested_plinth_pin(d["template_repo"], target, network,
                                               "plinth_gitlab_integrity", r"[A-Za-z0-9+/]{43}=", d["target_sha"])
            gap = "" if integrity else f" (its checksum was not read: {why})"
        return {"state": "behind", "tested": tested, "integrity": integrity, "url": url, "name": name(tested),
                "gitlab": bool(d.get("integrity")),
                "note": f"plinth pin: {calls} {name(live)}; {target} was tested with "
                        f"{name(tested)}{by}{tag_gap}{gap}: {url}"}
    if status == "behind":
        return {"state": "live-ahead", "tested": tested,
                "note": f"plinth pin: {calls} {name(live)}, newer than {name(tested)} that {target} "
                        f"was tested with; the update keeps it{tag_gap}: {url}"}
    why = ("the two commits have diverged" if status == "diverged"
           else "offline or API error" if cmp in (web.ABSENT, web.ERROR) else "an unexpected compare response")
    return {"state": "unread", "tested": tested,
            "note": f"plinth pin: {calls} {live}; {target} was tested with {tested}, but the two "
                    f"were not compared ({why})"}


def pin_pulls(repo: str, network: bool) -> tuple[list[tuple[int, str]] | None, str | None]:
    """The open pull requests of `repo` that change a coolbress/plinth
    `uses:` line in a workflow file (#1183): Dependabot's, or one a person
    opened. Read from each open pull request's files, the added lines of a
    `.github/workflows/` patch. Returns ([(number, title)], None), or
    (None, why) when a read failed: never an empty list for an unread one."""
    pulls = web.api(f"repos/{repo}/pulls?state=open&per_page=100", network, paginate=True)
    if not isinstance(pulls, list):
        return None, ("offline or API error" if pulls in (web.ABSENT, web.ERROR) else "an unexpected pulls response")
    found: list[tuple[int, str]] = []
    added = re.compile(r"^\+[ \t]*(-[ \t]*)?uses:[ \t]*[\"']?" + re.escape(core.PLINTH_REPO) + "/", re.MULTILINE | re.IGNORECASE)
    for p in pulls:
        n = p.get("number") if isinstance(p, dict) else None
        if not isinstance(n, int):
            return None, "an unexpected pulls response"
        files = web.api(f"repos/{repo}/pulls/{n}/files?per_page=100", network, paginate=True)
        if not isinstance(files, list):
            return None, f"the files of #{n}: " + ("offline or API error" if files in (web.ABSENT, web.ERROR) else "an unexpected response")
        if any(isinstance(f, dict) and str(f.get("filename", "")).startswith(".github/workflows/")
               and added.search(str(f.get("patch") or "")) for f in files):
            found.append((n, str(p.get("title") or "")))
    return found, None


def raise_first(root: Path, choice: dict, repo: str | None, network: bool) -> list[str]:
    """What to merge before the update, when the live pin is older than the
    tested one (#1183): the open pull request that changes the plinth
    `uses:` lines, by number, when `repo` is given and one is open; else the
    change to make in one pull request, every file that calls plinth moved
    to the same SHA (#793), or on GitLab the include's ref and checksum.
    Nothing here opens or changes anything."""
    tested = choice["tested"]
    out: list[str] = []
    if repo and not choice.get("gitlab"):
        found, why = pin_pulls(repo, network)
        if found:
            for n, title in found:
                out.append(f"merge first: #{n} {title}".rstrip() + f" (https://github.com/{repo}/pull/{n}), which changes "
                           f"the {core.PLINTH_REPO} uses: lines; if it raises them to an older commit than {tested}, raise them further")
            out.append("then plan the update again")
            return out
        out.append("no open pull request changes the plinth uses: lines" if why is None
                   else f"the open pull requests were not read ({why})")
    if choice.get("gitlab"):
        # The include takes `integrity: sha256-<base64>` (docs/reference/gitlab-ci.md);
        # the tag's default holds the Base64 alone (#1202).
        checksum = (f"sha256-{choice['integrity']}" if choice.get("integrity")
                    else "(the checksum the tag was tested with, not read)")
        out.append(f"raise it first in one merge request of its own: .gitlab-ci.yml's {core.PLINTH_REPO} include to ref "
                   f"{tested} and integrity {checksum}; merge it, then plan the update again")
        return out
    files = leftovers.plinth_pins(root)["names"] or ["ci.yml", "label.yml"]
    where = ", ".join(f".github/workflows/{f}" for f in files)
    out.append(f"raise it first in one pull request of its own: every {core.PLINTH_REPO} uses: line in {where} "
               f"to {choice['name']}, all at that one SHA; merge it, then plan the update again")
    return out


# The Jinja the template's path names and `_exclude` use (#1395): `{% if E %}X{% endif %}`
# and `{{ name }}`; E is comparisons, `in` lists, and/or/not and `| string | lower`.
JINJA_IF = re.compile(r"\{%-?\s*if\s+(.+?)\s*-?%\}(.*?)\{%-?\s*endif\s*-?%\}", re.DOTALL)
JINJA_VAR = re.compile(r"\{\{-?\s*([A-Za-z_][\w.]*|\"[^\"{}]*\"|'[^'{}]*')\s*-?\}\}")
STRING_LOWER = re.compile(r"\b([A-Za-z_]\w*)\s*\|\s*string\s*\|\s*lower\b")


def jinja_test(expr: str, answers: dict[str, str]) -> bool | None:
    """The truth of one `{% if %}` test under the recorded answers, or None
    when it cannot be told: a form not listed above, or a name the answers do
    not record whose value decides it. `and`, `or` and `not` short-circuit as
    Jinja's do, so `archetype == 'backend' and render_worker …` is False on a
    `cli` project that never recorded render_worker."""
    try:
        tree = ast.parse(STRING_LOWER.sub(r"_lower(\1)", expr.strip()), mode="eval").body
    except SyntaxError:
        return None
    unknown = object()

    def value(n):
        if isinstance(n, ast.Constant) and isinstance(n.value, str):
            return n.value
        if isinstance(n, ast.Name):
            return answers.get(n.id, unknown)
        if isinstance(n, ast.List) and all(isinstance(e, ast.Constant) and isinstance(e.value, str) for e in n.elts):
            return [e.value for e in n.elts]
        if (isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id == "_lower"
                and len(n.args) == 1 and not n.keywords):
            v = value(n.args[0])
            return v if v is unknown else str(v).lower()
        raise ValueError

    def truth(n):
        if isinstance(n, ast.BoolOp):
            seen_unknown = False
            for e in n.values:
                t = truth(e)
                if t is None:
                    seen_unknown = True
                elif t is isinstance(n.op, ast.Or):
                    return t
            return None if seen_unknown else not isinstance(n.op, ast.Or)
        if isinstance(n, ast.UnaryOp) and isinstance(n.op, ast.Not):
            t = truth(n.operand)
            return None if t is None else not t
        if isinstance(n, ast.Compare) and len(n.ops) == 1:
            a, b = value(n.left), value(n.comparators[0])
            if a is unknown or b is unknown:
                return None
            op = n.ops[0]
            if isinstance(op, (ast.Eq, ast.NotEq)) and isinstance(a, str) and isinstance(b, str):
                return (a == b) is isinstance(op, ast.Eq)
            if isinstance(op, (ast.In, ast.NotIn)) and isinstance(a, str) and isinstance(b, list):
                return (a in b) is isinstance(op, ast.In)
            raise ValueError
        if isinstance(n, ast.Name):   # a bare answer: Jinja's truth of the recorded value
            v = answers.get(n.id, unknown)
            return None if v is unknown else str(v).lower() not in ("", "false", "null", "none", "0")
        raise ValueError
    try:
        return truth(tree)
    except ValueError:
        return None


def jinja_render(text: str, answers: dict[str, str]) -> str | None:
    """A path name or an `_exclude` pattern rendered under the answers, or None
    when any part of it cannot be told."""
    out, at = [], 0
    for m in JINJA_IF.finditer(text):
        t = jinja_test(m.group(1), answers)
        if t is None:
            return None
        out += [text[at:m.start()], m.group(2) if t else ""]
        at = m.end()
    out.append(text[at:])
    rendered = "".join(out)
    def var(m: re.Match) -> str:
        v = m.group(1)
        if v[:1] in "\"'":
            return v[1:-1]   # a string literal, as `{{ "" }}.env.example.jinja`
        # The answers file is the one this checker read (`.copier-answers.yml`).
        return ".copier-answers.yml" if v == "_copier_conf.answers_file" else answers.get(v, "\0")
    rendered = JINJA_VAR.sub(var, rendered)
    return None if "\0" in rendered or "{%" in rendered or "{{" in rendered else rendered


def copier_excludes(text: str) -> list[str] | None:
    """The `_exclude` list of a copier.yml, one item a line (`  - "…"` or
    `  - plain`), or None when it is not in that form. Not a YAML parser."""
    m = re.search(r"^_exclude:[ \t]*\n((?:[ \t]+.*\n|[ \t]*\n)*)", text + "\n", re.MULTILINE)
    if not m:
        return None
    items = []
    for line in m.group(1).splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if not s.startswith("- "):
            return None
        item = s[2:].strip()
        if item.startswith('"'):
            try:
                item = json.loads(item)
            except ValueError:
                return None
        elif item.startswith("'"):
            if not (len(item) > 1 and item.endswith("'")):
                return None
            item = item[1:-1].replace("''", "'")
        items.append(item)
    return items


def wildmatch(pattern: str, path: str) -> bool:
    """`.gitignore` matching as copier's `_exclude` uses it: a pattern with no
    slash, or only a trailing one, matches a name at any depth; any other is
    anchored at the root. A pattern that matches a folder matches all in it."""
    p = pattern.rstrip("/")
    anchored = "/" in p
    p = p.lstrip("/")
    rx = ""
    i = 0
    while i < len(p):
        if p.startswith("**/", i):
            rx, i = rx + "(?:.*/)?", i + 3
        elif p.startswith("/**", i) and i + 3 == len(p):
            rx, i = rx + "(?:/.*)?", i + 3
        elif p.startswith("**", i):
            rx, i = rx + ".*", i + 2
        elif p[i] == "*":
            rx, i = rx + "[^/]*", i + 1
        elif p[i] == "?":
            rx, i = rx + "[^/]", i + 1
        else:
            rx, i = rx + re.escape(p[i]), i + 1
    parts = path.split("/")
    if anchored:
        return any(re.fullmatch(rx, "/".join(parts[:k])) for k in range(1, len(parts) + 1))
    return any(re.fullmatch(rx, part) for part in parts)


def rendered_here(names: list[str], copier_yml: str | None,
                  answers: dict[str, str] | None) -> tuple[list[str] | None, str | int]:
    """Of the template paths changed between two tags (each under template/,
    the prefix taken off), those that render under this repository's recorded
    answers: (the rendered paths, how many changed sources do not render) or
    (None, why it cannot be told); two sources of one path count once. A
    path name whose condition is false, and a path the target's `_exclude`
    leaves out, do not render (#1395)."""
    if answers is None:
        return None, "no .copier-answers.yml read"
    if copier_yml is None:
        return None, "the template's copier.yml at the target tag not read"
    excludes = copier_excludes(copier_yml)
    if excludes is None:
        return None, "the template's _exclude list is not in the form read here"
    a = dict(answers)
    if "package_name" not in a and a.get("project_name"):
        a["package_name"] = re.sub(r"[-. ]", "_", a["project_name"]).lower()
    pats = []
    for e in excludes:
        r = jinja_render(e, a)
        if r is None:
            return None, "the recorded answers do not tell what the template's _exclude list leaves out"
        if r.strip():
            pats.append(r.strip())
    out, dropped = [], 0
    for name in names:
        segs = []
        for seg in name.split("/"):
            r = jinja_render(seg, a)
            if r is None:
                return None, "the recorded answers do not tell whether every changed file renders"
            segs.append(r)
        if segs and segs[-1].endswith(".jinja"):
            segs[-1] = segs[-1][:-len(".jinja")]
        path = "/".join(segs)
        if any(s == "" for s in segs) or any(wildmatch(p, path) for p in pats):
            dropped += 1
        else:
            out.append(path)
    return sorted(set(out)), dropped


def template_copier_yml(d: dict, network: bool) -> str | None:
    """The template's copier.yml at the commit the target tag was tested with, or None when not read."""
    data = web.api(f"repos/{d['template_repo']}/contents/copier.yml?ref={d.get('target_sha') or d['target']}", network)
    try:
        return base64.b64decode(data["content"]).decode() if isinstance(data, dict) else None
    except (TypeError, KeyError, ValueError):
        return None


def check_template_drift(root: Path, network: bool, host: str | None = None, owner: str | None = None) -> None:
    """#219 stage 1: has the template plinth is tested with today moved past
    the tag this repository was rendered from? Reports the drift and an
    update command; runs nothing that writes. A PASS means only that the
    recorded tag is the target tag -- not that this repository's own render
    matches it file for file: another archetype, inherited forms or a
    hand-made edit can mean a changed template file was never rendered here."""
    d = template_drift(root, host, network)
    if d["state"] == "adopted":
        registry.emit("FC-F01", "info", "adopted", {"line": ADOPTED})
        return
    if d["state"] == "skip":
        registry.emit("FC-F01", "unknown", "unread", {"reason": d["reason"]}, reason="template drift not read")
        return
    template_repo, target = d["template_repo"], d["target"]
    recorded = d["recorded"]
    if d["state"] == "ahead":
        registry.emit("FC-F01", "info", "ahead", {"recorded": recorded, "target": target})
        return
    if d["state"] == "current":
        # A tag moved since this repository was rendered from it (#519).
        tag, now = target_tag(d, network)
        if tag == "moved":
            registry.emit("FC-F01", "warn", "moved", {"target": target, "now": now, "sha": d["target_sha"]})
            return
        # The PASS claims the tags only; whether the tag still names its
        # commit is said beside it when unread, not counted: every offline
        # run would otherwise count it as not verified.
        registry.emit("FC-F01", "pass", "good", {"target": target})
        if tag == "unread":
            registry.emit("FC-F01", "info", "tag", {"target": target, "sha": d["target_sha"], "why": now})
        return

    cmp = web.api(f"repos/{template_repo}/compare/{recorded}...{target}", network)
    if cmp in (web.ABSENT, web.ERROR):
        changed, unread_reason = None, "offline or API error"
    elif isinstance(cmp, dict) and isinstance(cmp.get("files"), list):
        changed = [f for f in cmp["files"] if isinstance(f, dict) and f.get("filename", "").startswith("template/")]
        unread_reason = None
    else:
        # A well-formed reply that still carries no `files` list (GitHub omits
        # it for a very large diff): read, but not into what was expected.
        changed, unread_reason = None, "an unexpected compare response"

    if changed is None:
        registry.emit("FC-F01", "warn", "behindunread", {"recorded": recorded, "target": target, "why": unread_reason})
    else:
        names = sorted(f["filename"][len("template/"):] for f in changed)
        # Only what renders under this repository's answers is named (#1395):
        # another archetype's files are not this repository's to read about.
        # When that cannot be told, the count and the command, not the list.
        here, why = rendered_here(names, template_copier_yml(d, network), leftovers.copier_answers(root)) if names else ([], 0)
        if not names:
            registry.emit("FC-F01", "warn", "behind", {"recorded": recorded, "target": target,
                                              "names": "(nothing under template/)", "rest": ""})
        elif here is None:
            registry.emit("FC-F01", "warn", "behindcount", {"recorded": recorded, "target": target, "count": len(names),
                                                   "why": why})
        else:
            rest = why
            registry.emit("FC-F01", "warn", "behind" if here else "behindnone",
                 {"recorded": recorded, "target": target, "names": ", ".join(here), "count": len(names),
                  "rest": f"; {rest} other changed file(s) do not render for this repository's answers" if rest else ""})
        registry.emit("FC-F01", "info", "own" if here is None else "ownhere")
        by_name = {f["filename"][len("template/"):]: f for f in changed}
        shown = []
        for name in core.TEMPLATE_DRIFT_DIFF_FILES:
            # Its source as named or with .jinja; a rename git did not pair
            # reads as the old one removed and the new one added: the added.
            found = [by_name[n] for n in (name, f"{name}.jinja") if isinstance(by_name.get(n), dict)]
            entry = next((e for e in found if e.get("status") != "removed"), found[0] if found else None)
            patch = entry.get("patch") if isinstance(entry, dict) else None
            if patch:
                shown.append((name, patch))
        if shown:
            # The short report keeps this line and leaves the diff below to --all (#1395).
            registry.emit("FC-F01", "info", "rules", {"names": " and ".join(n for n, _ in shown)})
        for name, patch in shown:
            registry.emit("FC-F01", "info", "file", {"name": name})
            for pline in patch.splitlines():
                registry.emit("FC-F01", "info", "patch", {"line": pline})

    owner_shared(d, owner, network, root)
    if not d["cmd"]:
        registry.emit("FC-F01", "info", "nocmd", {"why": d["why_not"]})
        if str(d["why_not"]).startswith("workflow pins disagree"):
            registry.emit("FC-F01", "info", "pins")
        return
    for note in d.get("owner_notes", []):
        registry.emit("FC-F01", "info", "line", {"line": note})
    tag, why = target_tag(d, network)
    if tag == "moved":
        registry.emit("FC-F01", "warn", "movedcmd", {"line": moved_note(d, why)})
        return
    if tag == "unread":
        registry.emit("FC-F01", "info", "cmdtag", {"target": target, "sha": d["target_sha"], "why": why})
    # A live pin older than the tested one is raised first, in a pull
    # request of its own (#1183): no line until then.
    choice = plinth_pin_choice(d, network)
    if choice["state"] == "behind":
        registry.emit("FC-F01", "info", "line", {"line": choice["note"]})
        registry.emit("FC-F01", "info", "raise")
        for line in raise_first(root, choice, None, network):
            registry.emit("FC-F01", "info", "line", {"line": line})
        return
    registry.emit("FC-F01", "info", "line", {"line": d["cmd"]})
    for line in leftovers.moves_lines(d):
        registry.emit("FC-F01", "info", "line", {"line": line})
    if choice["state"] == "equal":
        return
    registry.emit("FC-F01", "info", "line", {"line": choice["note"]})
    if choice["state"] == "unread":
        registry.emit("FC-F01", "info", "uncompared")


PLUGIN_UPDATE_STEPS = ("claude plugin marketplace update plinth", "claude plugin update plinth@plinth",
                       "/reload-plugins (or start a new session)", "/plinth:template-update")


def template_ref_at(ref: str, network: bool) -> tuple[str | None, str | None]:
    """The `template_ref` of scripts/new-project.sh at a plinth tag or commit,
    read as tested_plinth_pin reads a file at a ref: (tag, None), or (None,
    reason) when it is not read (#843)."""
    where = f"scripts/new-project.sh at {ref}"
    data = web.api(f"repos/{core.PLINTH_REPO}/contents/scripts/new-project.sh?ref={ref}", network)
    if data is web.ABSENT:
        return None, f"{where}: not found"
    if data is web.ERROR:
        return None, f"{where}: offline or API error"
    try:
        text = base64.b64decode(data["content"]).decode()
    except (TypeError, KeyError, ValueError):
        return None, f"{where}: an unexpected contents response"
    m = re.search(r'^template_ref="(v\d+\.\d+\.\d+)"$', text, re.MULTILINE)
    return (m.group(1), None) if m else (None, f"{where} has no template_ref that is a release tag")


def plugin_skew(root: Path, network: bool, host: str | None = None) -> dict:
    """The installed plinth against the newest template tag this project could
    move to (#843): the latest release's template_ref, or the tag its CI's
    plinth pin was tested with, whichever is newer. A project behind the first
    hears "nothing to do" from an older plugin. `state` is skip (not a door-made
    project), older (`newest`, `where`; `unreleased` when only the pin carries
    that tag, which updating the plugin cannot bring), same-or-newer or unread
    (`why`: the release was not read and the pin named nothing newer); `note`
    says the pin was not compared beside a release that was."""
    d = template_drift(root, host, network)
    if d["state"] in ("skip", "adopted"):
        return {"state": "skip"}
    gitlab = (host or (leftovers.copier_answers(root) or {}).get("host")) == "gitlab"
    out: dict = {"target": d["target"]}

    def key(tag: str) -> tuple[int, ...]:
        return tuple(int(x) for x in tag[1:].split("."))

    found: list[tuple[str, str]] = []
    released = None
    release = web.api(f"repos/{core.PLINTH_REPO}/releases/latest", network)
    tag = release.get("tag_name") if isinstance(release, dict) else None
    why = None
    if release is web.ABSENT:
        why = "not found"
    elif release is web.ERROR:
        why = "offline or API error"
    elif not isinstance(tag, str) or not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        why = "an unexpected release response"
    else:
        ref, why = template_ref_at(tag, network)
        if ref:
            found.append((ref, f"the latest plinth release, {tag}"))
            released = (tag, ref)

    if gitlab:
        pin, _, pin_unread = resolve_gitlab_pin(root)
    else:
        pin, pin_unread = resolve_plinth_pin(root)
    if not pin and not why:
        out["note"] = f"the CI pin was not compared ({pin_unread}); compared with the latest release alone"
    if pin:
        ref, pin_why = template_ref_at(pin, network)
        if ref:
            found.append((ref, f"the tag this repository's plinth pin {pin} was tested with"))
        elif not why:
            out["note"] = f"the tag the plinth pin {pin} was tested with was not read ({pin_why}); compared with the latest release alone"

    newest = max(found, key=lambda f: key(f[0]), default=None)
    if newest and key(newest[0]) > key(d["target"]):
        if released and key(newest[0]) > key(released[1]):
            out["unreleased"] = (f"{newest[0]} is in no release yet (the latest, {released[0]}, targets {released[1]}): "
                                 "if these find no new version, run /plinth:template-update again after the next release")
        return {**out, "state": "older", "newest": newest[0], "where": newest[1]}
    if why:
        return {**out, "state": "unread", "why": why}
    return {**out, "state": "same-or-newer"}


def plugin_skew_head(s: dict) -> str:
    return (f"this plinth targets template {s['target']}, but {s['newest']} is out ({s['where']}): "
            f"update the plugin first. Type these yourself, in order:")


def plugin_skew_unread(s: dict) -> str:
    return f"the latest plinth release was not read ({s['why']}); going on with the template tag this plinth targets, {s['target']}"


def check_plugin_skew(root: Path, network: bool, host: str | None = None) -> None:
    """Beside the template drift item: the same stop the template-update skill
    makes (#843). Not in `ci / floor-check`, whose checker is the pin's, not a
    plugin anyone installed."""
    s = plugin_skew(root, network, host)
    if s["state"] == "older":
        registry.emit("FC-F02", "warn", "bad", {"head": plugin_skew_head(s)})
        # template-update.sh serves GitLab too (#1012), so the last step is the same on both hosts.
        for step in PLUGIN_UPDATE_STEPS:
            registry.emit("FC-F02", "info", "step", {"step": step})
        if s.get("unreleased"):
            registry.emit("FC-F02", "info", "unreleased", {"line": s["unreleased"]})
    elif s["state"] == "unread":
        registry.emit("FC-F02", "info", "unread", {"line": plugin_skew_unread(s)})
    if s.get("note"):
        registry.emit("FC-F02", "info", "note", {"note": s["note"]})


def print_plugin_skew(root: Path, network: bool = True, host: str | None = None) -> int:
    """--print-plugin-skew: for the template-update skill (#843). Exit 3 with
    the stop on stdout when the installed plinth targets an older tag; exit 0
    otherwise, a read that failed said on stderr."""
    s = plugin_skew(root, network, host)
    if s["state"] == "older":
        print(plugin_skew_head(s))
        for step in PLUGIN_UPDATE_STEPS:
            print(f"  {step}")
        if s.get("unreleased"):
            print(s["unreleased"])
        return 3
    if s["state"] == "unread":
        print(plugin_skew_unread(s), file=sys.stderr)
    if s.get("note"):
        print(s["note"], file=sys.stderr)
    return 0


def pin_behind(root: Path, network: bool, host: str | None = None) -> str:
    """The plinth commit the CI calls (resolve_plinth_pin, or the GitLab
    include) against plinth's latest release, by GitHub's compare: the one
    `plinth pin:` line that the report (FC-F10) and --print-behind both print
    (#1341). A read that fails, or a run without the network, is `not read
    (<why>)`, never a guess."""
    if (host or (leftovers.copier_answers(root) or {}).get("host")) == "gitlab":
        pin, _, why = resolve_gitlab_pin(root)
    else:
        pin, why = resolve_plinth_pin(root)
    if pin is None:
        return f"plinth pin: not read ({why})"
    pin = pin.lower()
    if not network:
        return f"plinth pin: {pin}, not read against the latest release (no network read)"
    release = web.api(f"repos/{core.PLINTH_REPO}/releases/latest", network)
    tag = release.get("tag_name") if isinstance(release, dict) else None
    if not isinstance(tag, str) or not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        why = ("not found" if release is web.ABSENT else "offline or API error" if release is web.ERROR
               else "an unexpected release response")
        return f"plinth pin: {pin}, not read against the latest release (the release: {why})"
    # Page 2 of one commit: the status and counts without the file list,
    # which page 1 carries (half a megabyte across a few releases, measured).
    cmp = web.api(f"repos/{core.PLINTH_REPO}/compare/{pin}...{tag}?per_page=1&page=2", network)
    status = cmp.get("status") if isinstance(cmp, dict) else None
    if status == "ahead":
        n = cmp.get("ahead_by")
        by = f", {n} commit(s) behind" if isinstance(n, int) else ""
        return f"plinth pin: {pin}, behind {tag}, the latest plinth release{by}"
    if status == "identical":
        return f"plinth pin: {pin}, at {tag}, the latest plinth release"
    if status == "behind":
        return f"plinth pin: {pin}, ahead of {tag}, the latest plinth release"
    why = ("the two have diverged" if status == "diverged" else "the compare was not found" if cmp is web.ABSENT
           else "offline or API error" if cmp is web.ERROR else "an unexpected compare response")
    return f"plinth pin: {pin}, not read against {tag}, the latest plinth release ({why})"


def check_pin_behind(root: Path, network: bool, host: str | None = None) -> None:
    """Beside the template drift item, the line guide prints (#1341). An INFO
    whatever it says: Dependabot raises the pin, weekly and three days after
    a release, so a pin behind is usually nothing for a person to fix (on
    GitLab, where Dependabot does not run, a person raises it). Not in
    `ci / floor-check`, as check_plugin_skew is not."""
    registry.emit("FC-F10", "info", "line", {"line": pin_behind(root, network, host)})


def print_behind(root: Path, network: bool = True, host: str | None = None) -> int:
    """--print-behind: for /plinth:guide (#904), two lines, exit 0. The
    template line is the drift item's comparison (template_drift): the
    recorded tag against the tag this plinth targets, read from files. The
    pin line is pin_behind's, as the report prints it."""
    d = template_drift(root, host, network)
    target = d.get("target")
    if d["state"] == "adopted":
        print(f"template: {ADOPTED}")
    elif d["state"] == "skip":
        print(f"template: not read ({d['reason']})")
    elif d["state"] == "behind":
        print(f"template: {d['recorded']}, behind {target}, the tag this plinth targets")
    elif d["state"] == "ahead":
        print(f"template: {d['recorded']}, ahead of {target}, the tag this plinth targets")
    else:
        print(f"template: {d['recorded']}, the tag this plinth targets")
    print(pin_behind(root, network, host))
    return 0


def newer_template_lines(d: dict, network: bool) -> list[str]:
    """Under "nothing to update" (#1445): whether the template has a release
    newer than the tag this plinth pins, read with one call. At the pinned
    tag the project is current for this plinth, not for the template: a
    newer release is named with how it reaches the project, a read that
    fails says newer releases were not checked, and the pinned tag being the
    newest adds nothing. A draft, a pre-release or a tag that is not
    vX.Y.Z is never named. It writes nothing and changes no exit status."""
    repo, target = d.get("template_repo"), d.get("target")
    if not repo or not isinstance(target, str) or not re.fullmatch(r"v\d+\.\d+\.\d+", target):
        return []
    release = web.api(f"repos/{repo}/releases/latest", network)

    def unchecked(why: str) -> list[str]:
        return [(f"newer template: whether {repo} has a release newer than {target} was not checked ({why}); "
                 f"nothing to update means the project is at the tag this plinth pins, not that it has the newest template")]

    if not isinstance(release, dict):
        if not network and not os.environ.get("FLOOR_CHECK_API_DIR"):
            return unchecked("no network read")
        return unchecked("not found" if release is web.ABSENT else "offline or API error")
    tag = release.get("tag_name")
    # GitHub's latest release is never a draft or a pre-release; one flagged
    # so is passed over, and an answer without the flags or a vX.Y.Z tag is
    # not read as "nothing newer".
    if release.get("draft") is True or release.get("prerelease") is True:
        return []
    if (release.get("draft") is not False or release.get("prerelease") is not False
            or not isinstance(tag, str) or not re.fullmatch(r"v\d+\.\d+\.\d+", tag)):
        return unchecked("an unexpected release response")

    def key(t: str) -> tuple[int, ...]:
        return tuple(int(x) for x in t[1:].split("."))

    if key(tag) <= key(target):
        return []
    return [(f"newer template: {repo} has released {tag}, newer than {target}, the tag this plinth was tested with; "
             f"this plinth does not move a project past {target}. {tag} reaches this project with a plinth release "
             "that pins it: once one is out, run claude plugin marketplace update plinth, then "
             "claude plugin update plinth@plinth, then /reload-plugins, then /plinth:template-update")]


def print_update_command(root: Path, network: bool = True, host: str | None = None,
                         repo: str | None = None) -> int:
    """--print-update-command: the drift item's command line alone on
    stdout, exit 0; otherwise why there is none on stderr, exit 1. The line
    carries the live pin, and is printed only when that pin is not older
    than the one the target tag was tested with, read and compared (#1183):
    behind, stderr names the open pull request that raises it (with --repo)
    or the change to make; unread, it says what was not read. The
    comparison is a `plinth pin:` line on stderr whenever it was made. Each
    file the line moves forward to the ci job's commit is a `moves:` line on
    stderr (#793)."""
    owner = repo.split("/")[0] if repo else None
    d = template_drift(root, host, network)
    owner_shared(d, owner, network, root)
    for note in d.get("owner_notes", []):
        print(note, file=sys.stderr)
    if d.get("cmd"):
        # Fail closed: this is the line that runs.
        tag, why = target_tag(d, network)
        if tag != "pinned":
            print("no update command: " + (moved_note(d, why) if tag == "moved" else
                  f"not verified that {d['target']} still names {d['target_sha']}, the commit plinth was tested with ({why})"),
                  file=sys.stderr)
            return 1
    if d.get("cmd"):
        # Fail closed as well: a template tag never lands on a plinth older
        # than the one it was tested with (#511), by order (#1183).
        choice = plinth_pin_choice(d, network)
        if choice["state"] == "behind":
            print(f"no update command: the plinth pin is behind; {choice['note'][len('plinth pin: '):]}", file=sys.stderr)
            for line in raise_first(root, choice, repo, network):
                print(line, file=sys.stderr)
            return 1
        if choice["state"] == "unread":
            print(f"no update command: whether the plinth pin is older than the one {d['target']} was tested with "
                  f"was not read; {choice['note'][len('plinth pin: '):]}", file=sys.stderr)
            # A failed read may pass; a pin GitHub cannot order against the
            # tested one (diverged, or not a plinth commit) never will.
            to = f" to {choice['tested']} or a later plinth release" if choice.get("tested") else ""
            print(f"run it again if a read failed; otherwise raise the plinth pin{to} in a pull request of its own, "
                  "merge it, then plan the update again", file=sys.stderr)
            return 1
        print(choice["note"], file=sys.stderr)
        for line in leftovers.moves_lines(d):
            print(line, file=sys.stderr)
        print(d["cmd"])
        return 0
    why = {
        "skip": lambda: f"template drift not verified ({d['reason']})",
        "adopted": lambda: f"template drift not verified ({d['reason']})",
        "ahead": lambda: f"the recorded tag {d['recorded']} is ahead of {d['target']}, the tag plinth is tested with",
        "current": lambda: f"the recorded tag is the target tag ({d['target']})" + (
            f"; a recorded owner answer is true, and no line re-renders for it: {d['why_not']}" if d.get("why_not")
            else ": nothing to update"),
        "behind": lambda: f"{d['recorded']} is behind {d['target']}, but there is no update command: {d['why_not']}",
    }[d["state"]]()
    print(f"no update command: {why}", file=sys.stderr)
    if d["state"] == "current" and not d.get("why_not"):
        for line in newer_template_lines(d, network):
            print(line, file=sys.stderr)
    if d["state"] == "behind" and str(d.get("why_not", "")).startswith("workflow pins disagree"):
        for line in leftovers.pins_disagree_stop(root, network):
            print(line, file=sys.stderr)
    return 1


def required_extra(archetype: str) -> set[str]:
    """The required checks an archetype adds to ruleset.json's, as
    ruleset_for adds them (web aside, which a move refuses)."""
    return {core.IMAGE_CHECK} if archetype in core.CONDITIONAL_ARCHETYPES else set()


def archetype_gained(repo: str, branch: str, archetype: str | None, answers: str, network: bool) -> tuple[set[str], str | None]:
    """The required checks the archetype this checkout records runs and the
    one <branch> records does not, with <branch>'s archetype (#1017): an
    archetype move under way, whose new check cannot be required before it
    has run on <branch> (require-check.sh refuses a name that never reported
    there). Empty when the two are the same or <branch>'s answers cannot be
    read: a missing check then stays a FAIL."""
    if not archetype:
        return set(), None
    data = web.api(f"repos/{repo}/contents/{answers}?ref={urllib.parse.quote(branch, safe='')}", network)
    if not (isinstance(data, dict) and data.get("encoding") == "base64" and isinstance(data.get("content"), str)):
        return set(), None
    try:
        text = base64.b64decode(data["content"]).decode("utf-8", errors="replace")
    except ValueError:
        return set(), None
    m = re.search(r"^archetype:\s*(\S+)", text, re.MULTILINE)
    old = m.group(1).strip("'\"") if m else None
    if not old or old == archetype:
        return set(), old
    return required_extra(archetype) - required_extra(old), old


# How a move's plan tells whether the plinth a project calls has the rule
# above: its floor-check.py at that commit carries this line (#1017).
GAINED_RULE = re.compile(r"^def archetype_gained\(", re.MULTILINE)


def gained_rule_at(cmd: str, network: bool) -> str:
    """Whether the move's own `ci / floor-check` passes a check the move adds
    (#1017): it runs the floor-check.py of the plinth commit the workflows
    call, which the line carries as plinth_sha. `held <sha>` when that file
    has the rule, `fails <sha>` when it does not, `unread <sha or ?> <why>`."""
    m = re.search(r"--data plinth_sha=([0-9a-fA-F]{40})\b", cmd)
    if not m:
        return "unread ? the line carries no plinth_sha"
    pin = m.group(1).lower()
    data = web.api(f"repos/{core.PLINTH_REPO}/contents/scripts/floor-check.py?ref={pin}", network)
    text = None
    if isinstance(data, dict) and data.get("encoding") == "base64" and isinstance(data.get("content"), str):
        try:
            text = base64.b64decode(data["content"]).decode("utf-8", errors="replace")
        except ValueError:
            text = None
    if text is None:
        return f"unread {pin} scripts/floor-check.py at that commit could not be read"
    return f"{'held' if GAINED_RULE.search(text) else 'fails'} {pin}"


# How a move's plan tells whether the python-ci.yml a project calls leaves
# release.yml out of ci / diff-size's count of an archetype move (#1044): the
# comment opening that rule in its Measure step.
SIZE_RULE = re.compile(r"^\s*# An archetype move \(#1044\)", re.MULTILINE)


def size_rule_at(cmd: str, network: bool) -> str:
    """Whether the move's own `ci / diff-size` leaves release.yml out of the
    count (#1044): it runs the python-ci.yml of the plinth commit the
    workflows call, which the line carries as plinth_sha. `held <sha>`,
    `fails <sha>` or `unread <sha or ?> <why>`, as gained_rule_at says."""
    m = re.search(r"--data plinth_sha=([0-9a-fA-F]{40})\b", cmd)
    if not m:
        return "unread ? the line carries no plinth_sha"
    pin = m.group(1).lower()
    data = web.api(f"repos/{core.PLINTH_REPO}/contents/.github/workflows/python-ci.yml?ref={pin}", network)
    text = None
    if isinstance(data, dict) and data.get("encoding") == "base64" and isinstance(data.get("content"), str):
        try:
            text = base64.b64decode(data["content"]).decode("utf-8", errors="replace")
        except ValueError:
            text = None
    if text is None:
        return f"unread {pin} .github/workflows/python-ci.yml at that commit could not be read"
    return f"{'held' if SIZE_RULE.search(text) else 'fails'} {pin}"


def print_move_command(root: Path, new: str, network: bool = True, host: str | None = None,
                       owner: str | None = None) -> int:
    """--print-update-command --move-archetype <new> (#1004): the line that
    re-renders this repository under another archetype at the tag it
    records, which must be the target tag: the drift item's same-tag line,
    the live plinth pin and the owner's answers as an update carries them,
    then `--data archetype=<new>`. copier update deletes the old archetype's
    files, changed by the project or not, with no conflict for a changed one
    (#1016), and keeps the project's own (measured, copier 9.18.2 and 9.19.1,
    data-ml to cli); template-update.sh stops on a changed one until the
    person says which to keep. On stderr, a `check-drop:`
    line for each required check the move stops and a `check-add:` line for
    each it starts, then one `check-add-floor:` line saying whether the
    plinth the workflows call passes the move's own floor check (#1017), and
    a `diff-size-move:` line saying whether its ci / diff-size leaves
    release.yml out of the move's count (#1044). Exit 1 with the reason when there is no line."""
    def no(why: str) -> int:
        print(f"no move command: {why}", file=sys.stderr)
        return 1

    answers = leftovers.copier_answers(root)
    if not answers:
        return no("no .copier-answers.yml: not made by the door, so there is no recorded archetype to move from")
    old = answers.get("archetype")
    if not old:
        return no(".copier-answers.yml records no archetype to move from")
    # Which values are archetypes is the template's to say (its copier.yml),
    # so the line carries the value as given and copier judges it. Here only
    # the shape is held, so the value stays one word in the line.
    if not re.fullmatch(r"[a-z][a-z0-9-]*", new):
        return no(f"{new!r} is not an archetype's name (lower-case letters, digits and hyphens)")
    # `web` is left out both ways: a move to or from it also changes the
    # hosting answers, its two checks and the tag ruleset, none of it measured.
    # A move into `web` will also need --data custom_user_model=true, as
    # /plinth:new-project passes for a new web project (#1092): lifting this
    # refusal without it would start the moved project on Django's auth.User.
    if "web" in (old, new):
        return no("web is not moved to or from here: its hosting answers, its two checks and its tag ruleset "
                  "change with it, and that move was not measured; a move into web will also need custom_user_model=true (#1092)")
    # `dashboard` likewise (#1069): its `hosting` answer (local or render)
    # and the tag ruleset change with it, and that move was not measured.
    if "dashboard" in (old, new):
        return no("dashboard is not moved to or from here: its hosting answer (local or render) and the tag ruleset "
                  "change with it, and that move was not measured")
    if old == new:
        return no(f"the recorded archetype is already {new}")
    d = template_drift(root, host, network, move=True)
    if d["state"] in ("skip", "adopted"):
        return no(f"template drift not verified ({d['reason']})")
    if d["state"] == "ahead":
        return no(f"the recorded tag {d['recorded']} is newer than {d['target']}, the tag plinth targets; "
                  f"move with the plinth that targets {d['recorded']}")
    if d["state"] != "current":
        return no(f"the recorded tag {d['recorded']} is not {d['target']}, the tag plinth targets; update the "
                  f"template first (/plinth:template-update), then move")
    owner_shared(d, owner, network, root)
    for note in d.get("owner_notes", []):
        print(note, file=sys.stderr)
    if not d.get("cmd"):
        return no(str(d.get("why_not") or "no line"))
    tag, why = target_tag(d, network)
    if tag != "pinned":
        return no(moved_note(d, why) if tag == "moved" else
                  f"not verified that {d['target']} still names {d['target_sha']}, the commit plinth was tested with ({why})")
    for line in leftovers.moves_lines(d):
        print(line, file=sys.stderr)
    if (d.get("host") or "github") != "gitlab":
        for c in sorted(required_extra(old) - required_extra(new)):
            print(f"check-drop: {c}", file=sys.stderr)
        added = sorted(required_extra(new) - required_extra(old))
        for c in added:
            print(f"check-add: {c}", file=sys.stderr)
        if added:
            print(f"check-add-floor: {gained_rule_at(d['cmd'], network)}", file=sys.stderr)
        print(f"diff-size-move: {size_rule_at(d['cmd'], network)}", file=sys.stderr)
    print(f"{d['cmd']} --data archetype={new}")
    return 0


def check_doc_links(root: Path) -> None:
    link = re.compile(r"\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
    fenced = re.compile(r"```.*?```", re.DOTALL)
    inline = re.compile(r"`[^`\n]*`")
    docs = [p for p in root.rglob("*.md") if not (set(p.relative_to(root).parts) & core.SKIP_DIRS)]
    if not docs:
        registry.emit("FC-A27", "fail", "none")
        return
    broken: dict[str, list[str]] = {}
    # A symbolic link whose target is missing has nothing to read: named, not
    # read, so the checker reports it instead of stopping (#525).
    dangling = [d for d in docs if d.is_symlink() and not d.exists()]
    for doc in docs:
        if doc in dangling:
            continue
        text = inline.sub("", fenced.sub("", render.read(doc)))
        for target in link.findall(text):
            if target.startswith(("http://", "https://", "mailto:", "#")):
                continue
            path = (doc.parent / target.split("#", 1)[0]).resolve()
            if root.resolve() not in path.parents and path != root.resolve():
                continue  # outside the repository: a GitHub-interpreted URL, not a file
            if not path.exists():
                broken.setdefault(doc.relative_to(root).as_posix(), []).append(target)
    why = []
    if broken:
        why.append(f"links to files that do not exist: {broken}")
    if dangling:
        why.append("symbolic links to files that do not exist: " + ", ".join(
            f"{d.relative_to(root).as_posix()} -> {os.readlink(d)}" for d in dangling))
    registry.verdict("FC-A27", not broken and not dangling, {"count": len(docs), "why": "; ".join(why)})
