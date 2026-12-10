"""floor-check: The repository-level and the project-level floor.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import copy
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import textwrap
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import cast

from . import core, registry, render, web

# ── repository-level floor ────────────────────────────────────────────────


# A build or test command in CONTRIBUTING.md, for the two languages the checker
# recognises a repository by: Python (uv, pytest, tox, nox, hatch, unittest) and
# JavaScript or TypeScript (npm, yarn, pnpm, bun, node's runner, jest, vitest,
# mocha); `make test` and a test script's path for either (#1117).
TEST_COMMANDS = re.compile(
    r"uv run pytest|uv sync|pytest|\btox\b|\bnox\b|hatch test|python3? -m unittest"
    r"|\b(?:npm|yarn|pnpm|bun)(?: run)? test\b|node --test|\b(?:npx |pnpm exec |yarn )?(?:jest|vitest|mocha)\b"
    r"|make test|tests?/\S+\.(sh|py)", re.IGNORECASE)
# Where Renovate reads its configuration, in its documentation's order
# (docs.renovatebot.com/configuration-options), package.json's `renovate` key aside.
RENOVATE_FILES = ("renovate.json", "renovate.jsonc", "renovate.json5", ".github/renovate.json",
                  ".github/renovate.jsonc", ".github/renovate.json5", ".gitlab/renovate.json",
                  ".gitlab/renovate.jsonc", ".gitlab/renovate.json5", ".renovaterc", ".renovaterc.json",
                  ".renovaterc.jsonc", ".renovaterc.json5")


def check_files(root: Path, owner: str | None, network: bool, host: str = "github") -> None:
    for cid, name in (("FC-A01", "LICENSE"), ("FC-A02", "README.md"), ("FC-A03", "CHANGELOG.md"), ("FC-A04", "AGENTS.md")):
        p = root / name
        registry.verdict(cid, p.is_file() and p.stat().st_size > 0)

    # CONTRIBUTING: present is not adequate. A third of the ones in the wild
    # are stubs with no build/test command and no way to land a change.
    c = root / "CONTRIBUTING.md"
    if registry.verdict("FC-A05", c.is_file()):
        text = render.read(c)
        registry.verdict("FC-A06", TEST_COMMANDS.search(text) is not None)
        registry.verdict("FC-A07", re.search(r"pull request|\bPR\b|fork|merge", text, re.IGNORECASE) is not None)
        body = [ln for ln in text.splitlines() if ln.strip()]
        registry.verdict("FC-A08", len(body) >= 10, {"lines": len(body)})

    if (root / "SECURITY.md").is_file():
        registry.emit("FC-A09", "pass", "local")
    elif host == "gitlab":
        # GitLab has no owner-level `.github` repository to inherit from (#547 review, round 3).
        registry.emit("FC-A09", "fail", "gitlab")
    else:
        got = web.inherited_file(owner, "SECURITY.md", network)
        if got is web.ERROR:
            registry.emit("FC-A09", "unknown", "unread", reason="offline or API error")
        else:
            registry.emit("FC-A09", *(("pass", "inherited") if got is not web.ABSENT else ("fail", "absent")))

    if host == "gitlab":
        experimental.check_gitlab_templates(root)
        registry.emit("FC-A19", "info", "info")
        experimental.check_gitattributes(root)
        experimental.check_agent_settings(root, host)
        provenance.check_doc_links(root)
        experimental.check_tracked_dotenv(root)
        experimental.check_retired(root)
        provenance.check_template_drift(root, network, host, owner)
        return

    forms = root / ".github" / "ISSUE_TEMPLATE"
    local = {p.name: render.read(p) for p in sorted(forms.iterdir())
             if p.is_file() and p.suffix in core.FORM_SUFFIXES} if forms.is_dir() else {}
    # A directory is not a template. `.gitkeep` alone leaves the owner's shared
    # set in force, so the question is whether a template or a config is there,
    # not whether the folder exists.
    if local:
        experimental.check_issue_forms(local, "local")
        # GitHub does not merge the two sets: any local template or config
        # replaces the owner's shared set entirely, per folder, not per file.
        registry.emit("FC-A11", "info", "info")
    else:
        listing = web.api(f"repos/{owner}/.github/contents/.github/ISSUE_TEMPLATE", network) if owner else web.ERROR
        if listing is web.ERROR or (listing is not web.ABSENT and not isinstance(listing, list)):
            registry.emit("FC-A10", "unknown", "unread", reason="offline or API error")
        elif listing is web.ABSENT:
            registry.emit("FC-A10", "fail", "absent")
        else:
            files, unread = {}, []
            for entry in cast("list[dict]", listing):  # a list: the two branches above took every other value
                name = entry.get("name", "")
                # Configuration is not a candidate template. Fetching it would
                # let a failed read of `config.yml` alone hide a listing that
                # already proves no form is there.
                if name in core.CONFIG_NAMES:
                    continue
                if Path(name).suffix in core.FORM_SUFFIXES:
                    text = web.inherited_file(owner, f".github/ISSUE_TEMPLATE/{name}", network)
                    # A listing entry is not a template. Counting a file whose
                    # content never arrived would turn an API failure into a pass.
                    if isinstance(text, str):
                        files[name] = text
                    else:
                        unread.append(name)
            if unread:
                registry.emit("FC-A10", "unknown", "content", {"names": ", ".join(sorted(unread))}, reason="content unreadable")
            # Absence is concluded only when every candidate was actually read.
            if files or not unread:
                experimental.check_issue_forms(files, "inherited")

    renovate = next((n for n in RENOVATE_FILES if (root / n).is_file()), None)
    if renovate is None and (root / "package.json").is_file():
        try:
            renovate = "package.json" if "renovate" in json.loads(render.read(root / "package.json")) else None
        except (ValueError, TypeError):
            renovate = None
    # plinth and what it makes use Dependabot, not Renovate (#861, #1220,
    # plinth-template#192 and #266, #1086): plinth says its own choice and is
    # silent on others'. A repository it did not make that keeps Renovate gets
    # the facts, no verdict (#1117); one the door made keeps the FAIL.
    if not (root / ".github" / "dependabot.yml").is_file() and renovate and not registry.DOOR_MADE:
        registry.emit("FC-A18", "info", "renovate", {"file": renovate})
    else:
        registry.verdict("FC-A18", (root / ".github" / "dependabot.yml").is_file())

    experimental.check_gitattributes(root)
    experimental.check_agent_settings(root)
    provenance.check_doc_links(root)
    experimental.check_tracked_dotenv(root)
    experimental.check_retired(root)
    leftovers.check_action_pins(root)
    provenance.check_template_drift(root, network, host, owner)


# ── project-level floor ───────────────────────────────────────────────────


def archetype_of(project: Path, given: str | None) -> str | None:
    if given:
        return given
    answers = project / ".copier-answers.yml"
    if answers.is_file():
        m = re.search(r"^archetype:\s*(\S+)", render.read(answers), re.MULTILINE)
        if m:
            return m.group(1).strip("'\"")
    return None


def package_name(project: Path) -> str | None:
    if not (project / "pyproject.toml").is_file():
        return None
    m = re.search(r'^name\s*=\s*"([^"]+)"', render.read(project / "pyproject.toml"), re.MULTILINE)
    return m.group(1).replace("-", "_") if m else None


def projects_below(root: Path) -> list[str]:
    """Directory names one level under --root that hold a pyproject.toml
    (#221). One level and no further, and never a dot directory, one of
    SKIP_DIRS or a symlink: the point is to name the project the reader
    meant, not to search the tree. `--project` is relative to --root, so a name here is
    already what that flag takes."""
    try:
        entries = sorted(root.iterdir())
    except OSError:
        return []
    # is_dir() follows symlinks, so a link at the root pointing outside the
    # checkout would be offered as this repository's project and the reader
    # would be sent to read a tree that is not in it. A symlinked project
    # directory therefore gets no hint, which is what today already does.
    # isprintable() for the same reason one step further: this name is printed
    # into a result line the skill hands on whole, so a newline in it splits
    # that line and the rest reads as further results -- a directory named
    # "app\n  PASS  forged" put a PASS in the report (#238 review). Such a
    # name gets no hint either.
    return [d.name for d in entries
            if not d.name.startswith(".") and d.name not in core.SKIP_DIRS and d.name.isprintable()
            and not d.is_symlink() and d.is_dir() and (d / "pyproject.toml").is_file()]


# The lockfiles GitHub's dependency graph reads for npm packages; Bun's is not
# one of them, so dependency review sees nothing in a repository locked by Bun
# alone (#611 Findings).
NODE_LOCKFILES = ("package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml")
BUN_LOCKFILES = ("bun.lock", "bun.lockb")


def javascript_project(project: Path, root: Path) -> bool:
    """package.json and no pyproject.toml where the project is read (#681).
    A Python project one level down keeps today's --project hint (#221): that
    repository is a Python one checked from the wrong directory."""
    if not (project / "package.json").is_file() or (project / "pyproject.toml").is_file():
        return False
    return project != root or not projects_below(root)


def check_javascript_project(project: Path) -> None:
    """In place of check_project on a JavaScript or TypeScript repository:
    each Python item does not apply, said with its reason (#681)."""
    for key in ("pyproject", "uvlock", "service"):
        registry.emit("FC-C05", "not_applicable", key)
    bun = [n for n in BUN_LOCKFILES if (project / n).is_file()]
    if bun and not any((project / n).is_file() for n in NODE_LOCKFILES):
        registry.emit("FC-C06", "info", "info", {"name": bun[0]})
    # What Render deploys does not depend on the language (#811 review).
    if (project / "render.yaml").is_file():
        check_render_blueprint(project / "render.yaml")


# Packaging and testing are judged apart (#1106): with none of these, the
# packaging items do not apply, and the test and lint items keep their verdicts.
# Anything that may say the repository is a Python package, at any depth, tracked or on disk at
# the root: unsure, the items are judged as before (#1106 review).
MAYBE_PACKAGED = re.compile(r"(?:^|/)(?:pyproject\.toml|setup\.py|setup\.cfg|requirements[^/]*\.(?:txt|in)"
                            r"|requirements/.+|Pipfile(?:\.lock)?|poetry\.lock|pdm\.lock|uv\.lock"
                            r"|environment\.ya?ml|conda-lock\.ya?ml)$")
LINT_CONFIG_FILES = ("pytest.ini", "ruff.toml", ".ruff.toml", "mypy.ini", ".mypy.ini", "pyrightconfig.json")
LINT_TOOLS = re.compile(r"(?<![\w.-])(?:pytest|ruff|mypy|pyright)(?![\w-])")
SCRIPT_PATH = re.compile(r"(?<![\w./-])(?:\./)?([\w.-]+(?:/[\w.-]+)*\.(?:sh|py|bash))(?![\w./-])")


def _text_or_none(path: Path) -> str | None:
    """A regular file's text, or None: a symlink or what cannot be read is not followed."""
    if path.is_symlink() or not path.is_file():
        return None
    try:
        return render.read(path)
    except OSError:
        return None


def unpackaged_project(project: Path, root: Path, archetype: str | None) -> bool:
    """No Python packaging metadata, and nothing that may say it is a Python
    package: run at the root with no --project (the caller checks that none
    was given: a --project naming the root, as python-ci.yml's Floor check
    passes, is still meant as a project, #1399 review round 2), no archetype from the answers or --archetype (a
    repository the door made keeps its FAILs), no file at any depth that may
    hold Python packaging or dependency metadata (MAYBE_PACKAGED; tracked, or
    on disk at the root, a broken link included), no pyproject.toml in any
    directory one level down (a hidden, linked or oddly named one included),
    in a checkout git can list. Unsure, the items are judged as before (#221)."""
    if project != root or archetype is not None or not root.is_dir() or root.is_symlink():
        return False
    try:
        for d in root.iterdir():
            if MAYBE_PACKAGED.search(d.name) or (d.name == "requirements" and (d.is_dir() or d.is_symlink())):
                return False
            sub = d / "pyproject.toml"
            if sub.exists() or sub.is_symlink():
                return False
    except OSError:
        return False
    # A folder git cannot list is not judged a repository with no package: nothing says what it holds.
    tracked = experimental.tracked_files(root)
    return tracked is not None and not any(MAYBE_PACKAGED.search(f) for f in tracked)


def lint_configuration(project: Path, root: Path) -> list[str]:
    """Where a Python test or lint configuration is: a configuration file of
    pytest, ruff, mypy or pyright in the project, tox.ini's [pytest], or a
    workflow under .github/workflows that runs one of them, directly or through
    a script of the repository's it names (read as text, one level, nothing run)."""
    found = [n for n in LINT_CONFIG_FILES if (project / n).is_file()]
    tox = _text_or_none(project / "tox.ini")
    if tox and re.search(r"^\[(?:tool:)?pytest\]", tox, re.MULTILINE):
        found.append("tox.ini [pytest]")
    wf_dir = root / ".github" / "workflows"
    workflows = sorted(wf_dir.glob("*.y*ml")) if wf_dir.is_dir() and not wf_dir.is_symlink() else []
    for wf in workflows:
        text = _text_or_none(wf)
        if not text:
            continue
        rel = wf.relative_to(root).as_posix()
        if LINT_TOOLS.search(text):
            found.append(rel)
            continue
        for m in SCRIPT_PATH.finditer(text):
            if ".." in m.group(1).split("/"):
                continue
            body = _text_or_none(root / m.group(1))
            if body and LINT_TOOLS.search(body):
                found.append(f"{m.group(1)}, run by {rel}")
                break
    return found


def check_unpackaged_project(project: Path, root: Path) -> None:
    """In place of check_project where no Python packaging metadata is (#1106)."""
    tracked = experimental.tracked_files(root)
    prefix = "" if project == root else project.relative_to(root).as_posix() + "/"
    py = sum(1 for f in tracked or () if f.startswith(prefix) and f.endswith(".py"))
    registry.emit("FC-C30", "info", "none",
         {"py": f"; {py} tracked .py files alone do not make a packaged project" if py else ""})
    found = lint_configuration(project, root)
    if found:
        registry.emit("FC-C30", "info", "lint", {"found": ", ".join(found), "workflow": leftovers.CALLER_WORKFLOW})
    else:
        registry.emit("FC-C30", "info", "nolint")
    for key in ("pyproject", "uvlock", "archetype"):
        registry.emit("FC-C30", "not_applicable", key)
    # What Render deploys does not depend on packaging (#811 review).
    if (project / "render.yaml").is_file():
        check_render_blueprint(project / "render.yaml")


def check_project(project: Path, root: Path, archetype: str | None, host: str = "github", named: bool = False) -> None:
    # Run at the root of a repository whose project is one directory down (a
    # monorepo, a backend/ folder, plinth's own canary/), this reported two
    # files missing that do exist, and nothing said that --project is the
    # answer (#221). With exactly one candidate below --root both lines name
    # it and the flag; with several both are not read, with the list.
    # Which project is meant is the reader's to say: nothing is guessed and
    # nothing is re-run.
    present = (project / "pyproject.toml").is_file()
    # Only when this run is checking the root itself. A caller that named a
    # --project chose it; telling them to go and check a different one sends
    # them away from the project they meant to repair (#238 review). The
    # report #221 came from is a run at the root, which is this case.
    below = [] if present or project != root else projects_below(root)
    one = below[0] if len(below) == 1 else None
    # Written `--project=<value>`, and the value quoted: the line is pasted
    # into a shell, the directory name is the repository's to choose, and a
    # name that opens with `-` is one argparse reads as the next flag rather
    # than as this one's value.
    flag = f"--project={shlex.quote(one)}" if one else ""
    # Several: which one is meant is the reader's to say, and no file of any
    # of them is missing until it is named, so neither item is a FAIL (#1117).
    dirs = ", ".join(f"{d}/" for d in below)
    if one:
        registry.emit("FC-C01", "fail", "found", {"one": one, "flag": flag})
    elif below and not named:
        registry.emit("FC-C01", "unknown", "below", {"dirs": dirs}, reason="several projects below the root, none named")
    else:
        registry.verdict("FC-C01", present)
    # Once a project has been found below the root, both items speak about it.
    # The root holds no pyproject.toml, so a uv.lock sitting there is not that
    # project's lockfile: reporting it as one passed an item for a file that
    # belongs to nothing this run checks, while sending the reader to a project
    # where `--project=` reports it missing straight away (#238 review).
    if one:
        if (root / one / "uv.lock").is_file():
            registry.emit("FC-C02", "fail", "found", {"one": one, "flag": flag})
        else:
            registry.emit("FC-C02", "fail", "below", {"one": one})
    elif below and not named:
        registry.emit("FC-C02", "unknown", "several", {"dirs": dirs}, reason="several projects below the root, none named")
    else:
        registry.verdict("FC-C02", (project / "uv.lock").is_file())

    answers = leftovers.copier_answers(project) or {}
    # A dashboard is on Render only when its answers say so: its default is
    # its own computer (plinth-template's `hosting: local`, #1069).
    on_render = (archetype == "web" and answers.get("hosting") != "elsewhere") or (
        archetype == "dashboard" and answers.get("hosting") == "render")
    # A render.yaml outside a Render web instance (another archetype, no
    # template, a hand-written one) is still what Render deploys from (#811):
    # read it when it is there, and say nothing when it is not.
    if not on_render and (project / "render.yaml").is_file():
        check_render_blueprint(project / "render.yaml")
    if archetype is None:
        registry.emit("FC-C03", "unknown", "none", reason="no archetype")
        return
    # A project that calls Claude (plinth-template's `calls_claude`, #1071)
    # names its key in .env.example, whatever its archetype.
    claude_keys = ("ANTHROPIC_API_KEY",) if wall.answered_true(answers, "calls_claude") else ()
    if archetype not in core.CONDITIONAL_ARCHETYPES:
        registry.emit("FC-C03", "info", "claude" if claude_keys else "plain", {"archetype": archetype})
        if claude_keys:
            check_env_example(project, claude_keys)
        if on_render:
            check_render_yaml(project, archetype)
        if archetype in core.PACKAGE_ARCHETYPES:
            # A repository-level file: GitHub reads workflows at the root, not
            # under --project, and the host is the one the run resolved,
            # --host before the answers (#720 review).
            check_release_workflow(root, host, archetype)
        return
    registry.emit("FC-C03", "info", "service", {"archetype": archetype, "render": ", and render.yaml" if on_render else ""})
    check_dockerfile(project)
    check_env_example(project, claude_keys)
    check_json_logs(project)
    if on_render:
        check_render_yaml(project, archetype)
    elif archetype == "web":
        check_hosted_elsewhere(answers.get("hosting_elsewhere"))
    if archetype in core.RELEASES:
        check_release_workflow(root, host, archetype)
    if archetype == "data-ml":
        check_model_card(project)


def check_model_card(project: Path) -> None:
    """The card a data-ml release publishes beside the model, with its
    personal-data question (plinth-template 1.31.0, #716). A WARN, never a
    FAIL: an instance rendered before the card existed passes as it did."""
    if (project / "MODEL_CARD.md").is_file():
        registry.emit("FC-C07", "pass", "good")
    else:
        registry.emit("FC-C07", "warn", "bad")
        registry.emit("FC-C07", "info", "update", {"since": core.RELEASES["data-ml"][1]})


def check_release_workflow(root: Path, host: str, archetype: str) -> None:
    """A `cli` or `library` publishes to PyPI on a version tag through the
    template's release.yml (plinth-template 1.29.0, #703), a `backend`
    its image to GHCR (#706), and a `data-ml` its model to a GitHub Release
    (#716). Read as text, standard library only: present, started by a tag
    and nothing else, and reading no stored secret; for `data-ml`, also no
    pickle among the files its `ASSETS` line uploads. Each
    finding is a WARN, never a FAIL: publishing is the person's choice, and
    an instance rendered before the file existed passes as it did."""
    what, since, instead = core.RELEASES[archetype]
    if host == "gitlab":
        registry.emit("FC-C08", "info", "gitlab", {"workflow": core.RELEASE_WORKFLOW})
        return
    p = root / core.RELEASE_WORKFLOW
    if not p.is_file():
        registry.emit("FC-C08", "warn", "bad", {"workflow": core.RELEASE_WORKFLOW, "what": what})
        registry.emit("FC-C08", "info", "update", {"since": since})
        return
    registry.emit("FC-C08", "pass", "good", {"workflow": core.RELEASE_WORKFLOW})
    # Comments dropped first: the file explains itself at length, and a
    # word in a comment is not a trigger or a secret.
    text = "\n".join(line.split(" #", 1)[0] for line in render.read(p).splitlines() if not line.lstrip().startswith("#"))
    m = re.search(r"^on:[ \t]*\n(.*?)(?=^\S|\Z)", text, re.MULTILINE | re.DOTALL)
    on = m.group(1) if m else ""
    # Every line of the block is read, or none is counted: `push:`, its
    # `tags:` and the tag patterns, nothing else. A quoted key, another event
    # or a filter beside `tags:` is not certified as tag-only (#720 review).
    lines = [line.rstrip() for line in on.splitlines() if line.strip()]
    tag_only = (len(lines) >= 2 and lines[0] == "  push:" and lines[1].startswith("    tags:")
                and all(line.startswith("      - ") for line in lines[2:]))
    if tag_only:
        registry.emit("FC-C09", "pass", "good", {"workflow": core.RELEASE_WORKFLOW})
    else:
        unread = next((line.strip() for line in lines if not re.fullmatch(r"  push:|    tags:.*|      - .*", line)),
                      None) if lines else "no on: block this checker reads"
        seen = unread or "push: without tags:"
        registry.emit("FC-C09", "warn", "bad", {"workflow": core.RELEASE_WORKFLOW, "seen": seen})
    # secrets.GITHUB_TOKEN is the run's own token, made for the run and not stored.
    stored = [x for x in re.findall(r"secrets\.\w+|^\s*password:", text, re.MULTILINE) if x != "secrets.GITHUB_TOKEN"]
    if stored:
        registry.emit("FC-C10", "warn", "bad", {"workflow": core.RELEASE_WORKFLOW, "instead": instead,
                                       "secrets": ", ".join(sorted({s.strip() for s in stored}))})
    else:
        registry.emit("FC-C10", "pass", "good", {"workflow": core.RELEASE_WORKFLOW})
    if archetype == "data-ml":
        # The template names what a release uploads once, in `env: ASSETS:`.
        found = list(re.finditer(r"^([ \t]*)ASSETS:[ \t]*(.*)$", text, re.MULTILINE))
        if not found:
            registry.emit("FC-C11", "unknown", "none", {"workflow": core.RELEASE_WORKFLOW}, reason="no ASSETS line")
            return
        m = found[0]
        names = m.group(2).strip("'\" ").split()
        # Only one ASSETS line holding a list of plain file names is read. A
        # second ASSETS (one can override the other), a line indented deeper
        # under it (YAML continues the value there), `>-`, `|`, an expression
        # or a comment would hide names from this check.
        following = next((line for line in text[m.end():].splitlines() if line.strip()), "")
        continued = len(following) - len(following.lstrip()) > len(m.group(1))
        if (len(found) > 1 or continued or not names
                or not all(re.fullmatch(r"[\w./-]+", f) for f in names)):
            registry.emit("FC-C11", "unknown", "form", {"workflow": core.RELEASE_WORKFLOW, "assets": m.group(2).strip()},
                 reason="ASSETS in a form not read")
            return
        pickles = [f for f in names if f.lower().endswith(core.PICKLE_SUFFIXES)]
        if pickles:
            registry.emit("FC-C11", "warn", "bad", {"workflow": core.RELEASE_WORKFLOW, "pickles": ", ".join(pickles)})
        else:
            registry.emit("FC-C11", "pass", "good", {"workflow": core.RELEASE_WORKFLOW, "assets": m.group(2).strip()})


def check_render_yaml(project: Path, archetype: str = "web") -> None:
    """The web archetype's Render Blueprint (plinth-template v1.20.0): the
    deploy that waits for the checks (#615). Asked of a `hosting: render`
    instance and of one with no hosting answer, rendered before the question
    existed (plinth-template#128); and of a dashboard whose answers say
    `hosting: render` (#1069)."""
    present = (project / "render.yaml").is_file()
    if archetype == "dashboard" and not present:
        registry.emit("FC-C12", "fail", "dashboard")
        registry.emit("FC-C12", "info", "restore")
        return
    if not registry.verdict("FC-C12", present):
        registry.emit("FC-C12", "info", "restore")
        return
    check_render_blueprint(project / "render.yaml")


class Unreadable(Exception):
    """A YAML form the block reader below does not read."""


def drop_comment(line: str) -> str:
    """The line without a trailing comment: a `#` after whitespace, outside a
    quoted value. A value is quoted only when its quote opens it, after `: `
    or `- ` (an apostrophe inside a word, `don't`, opens nothing), and `''`
    inside single quotes is an escaped quote."""
    quote, i = None, 0
    while i < len(line):
        c = line[i]
        if quote:
            if c == quote and quote == "'" and line[i + 1:i + 2] == "'":
                i += 1
            elif c == quote:
                quote = None
            elif c == "\\" and quote == '"':
                i += 1
        elif c in "'\"" and re.fullmatch(r"\s*(- )*([^\s].*:\s+)?", line[:i]):
            quote = c
        elif c == "#" and (i == 0 or line[i - 1] in " \t"):
            return line[:i].rstrip()
        i += 1
    return line


def read_block_yaml(text: str):
    """The block-style YAML a Render Blueprint is written in: mappings, lists
    and plain or quoted scalars, standard library only. Anything else (a flow
    collection other than `[]` or `{}`, a block scalar, an anchor, an alias,
    a tag, a merge key, a nested list, a tab, a second document, a backslash
    escape in double quotes, key or value) raises Unreadable rather than being
    read as something it is not.

    Unreadable names the line number and the form, never what the line holds:
    the message becomes a SKIP line, which `ci / floor-check` publishes as an
    annotation and in the job summary, and the line may hold a secret."""
    lines: list[tuple[int, str, int]] = []
    for n, raw in enumerate(text.splitlines(), 1):
        if "\t" in raw[:len(raw) - len(raw.lstrip())]:
            raise Unreadable(f"line {n}: a tab in the indentation")
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped in ("---", "..."):
            if lines:
                raise Unreadable(f"line {n}: a second document")
            continue
        body = drop_comment(raw.rstrip())
        # Double quotes take escapes (`\u0065` is `e`), in a key as in a
        # value, which this reader does not decode.
        if '"' in body and "\\" in body:
            raise Unreadable(f"line {n}: a backslash escape in double quotes")
        lines.append((len(body) - len(body.lstrip()), body.strip(), n))

    def scalar(v: str, n: int):
        if v in ("[]", "{}"):
            return [] if v == "[]" else {}
        if v[0] in "[{|>&*!%@`":
            raise Unreadable(f"line {n}: a flow collection, block scalar, anchor, alias or tag")
        if v.startswith("- "):
            raise Unreadable(f"line {n}: a nested list")
        if v[0] not in "'\"" and ": " in v:
            raise Unreadable(f"line {n}: a plain value holding a colon and a space")
        if len(v) >= 2 and v[0] == v[-1] == '"':
            return v[1:-1]
        # Inside single quotes `''` is one quote.
        if len(v) >= 2 and v[0] == v[-1] == "'":
            return v[1:-1].replace("''", "'")
        if v[0] in "'\"":
            raise Unreadable(f"line {n}: a quote left open")
        return v

    def block(i: int, indent: int):
        if lines[i][1].startswith("- ") or lines[i][1] == "-":
            items = []
            while i < len(lines) and lines[i][0] == indent and (lines[i][1].startswith("- ") or lines[i][1] == "-"):
                n = lines[i][2]
                rest = lines[i][1][1:].lstrip()
                if not rest:
                    if i + 1 < len(lines) and lines[i + 1][0] > indent:
                        node, i = block(i + 1, lines[i + 1][0])
                    else:
                        node, i = None, i + 1
                elif re.match(r"""^([\w.-]+|"[^"]*"|'[^']*'):(\s|$)""", rest):
                    # `- key: v` opens a mapping whose keys sit where `key` does.
                    lines[i] = (indent + len(lines[i][1]) - len(rest), rest, n)
                    node, i = block(i, lines[i][0])
                else:
                    node, i = scalar(rest, n), i + 1
                items.append(node)
            return items, i
        mapping = {}
        while i < len(lines) and lines[i][0] == indent and not lines[i][1].startswith("- "):
            n = lines[i][2]
            m = re.fullmatch(r"""([\w.-]+|"[^"]*"|'[^']*'):(?:\s+(.*))?""", lines[i][1])
            if not m:
                raise Unreadable(f"line {n}: a line that is not `key: value` or `- item`")
            key = m.group(1).strip("'\"")
            if key in mapping:
                raise Unreadable(f"line {n}: a key given twice")
            i += 1
            if m.group(2):
                mapping[key] = scalar(m.group(2), n)
            elif i < len(lines) and (lines[i][0] > indent
                                     or (lines[i][0] == indent and lines[i][1].startswith("-"))):
                mapping[key], i = block(i, lines[i][0])
            else:
                mapping[key] = None
        return mapping, i

    if not lines:
        return {}
    if lines[0][0] != 0:
        raise Unreadable(f"line {lines[0][2]}: an indented first line")
    doc, end = block(0, 0)
    if end != len(lines):
        raise Unreadable(f"line {lines[end][2]}: indentation this reader does not follow")
    return doc


# An envVars key whose name says it holds a secret (#811). A literal `value:`
# for one sits in the repository, and in every clone of it.
SECRET_NAME = re.compile(r"SECRET|PASSWORD|PASSWD|TOKEN|API_?KEY|PRIVATE_?KEY|CREDENTIAL|DATABASE_URL|_DSN$",
                         re.IGNORECASE)


def check_render_blueprint(path: Path) -> None:
    """What a Render Blueprint says about the deploy (#811): every web service
    has a health check and deploys only after the checks pass, every database
    is on a paid plan (Render deletes a free Postgres after 30 days, and it
    has no backups), and no secret-named variable carries a literal value.
    plinth-template's render.yaml sets all four; this catches a file edited
    away from them, or one not made from the template. Each gap is a WARN with
    one fix line, never a FAIL; a file this reader does not read is a SKIP.
    Dashboard-only settings (Blueprint Auto Sync, monitors, spend) are not in
    the file and not read."""
    try:
        doc = read_block_yaml(render.read(path))
    except Unreadable as e:
        registry.emit("FC-C13", "unknown", "form", {"why": e}, reason="a form not read")
        return
    if not isinstance(doc, dict):
        registry.emit("FC-C13", "unknown", "mapping", reason="not a mapping")
        return
    # Resources can also sit under projects[].environments[] and ungrouped
    # (Render's root-level fields), which this reads no further: a file
    # using either is not read at all, rather than passed for what it left
    # out (#817 review).
    nested = [k for k in ("projects", "ungrouped") if k in doc]
    if nested:
        registry.emit("FC-C13", "unknown", "layout", {"keys": " and ".join(nested)}, reason="a layout not read")
        return

    def entries(key: str) -> list:
        value = doc.get(key)
        return [e for e in value if isinstance(e, dict)] if isinstance(value, list) else []

    def name(entry: dict, i: int) -> str:
        given = entry.get("name")
        return given if isinstance(given, str) else f"#{i + 1}"

    webs = [(name(s, i), s) for i, s in enumerate(entries("services")) if s.get("type") == "web"]
    if not webs:
        registry.emit("FC-C14", "info", "none")
    for svc, s in webs:
        path_ = s.get("healthCheckPath")
        if isinstance(path_, str) and path_.startswith("/"):
            registry.emit("FC-C14", "pass", "good", {"svc": svc, "path": path_})
        else:
            registry.emit("FC-C14", "warn", "bad", {"svc": svc})
            registry.emit("FC-C14", "info", "add")
        trigger = s.get("autoDeployTrigger")
        if trigger == "checksPass":
            registry.emit("FC-C15", "pass", "good", {"svc": svc})
        else:
            said = f"autoDeployTrigger: {trigger}" if isinstance(trigger, str) else "no autoDeployTrigger"
            registry.emit("FC-C15", "warn", "bad", {"svc": svc, "said": said})
            registry.emit("FC-C15", "info", "add")
    for i, d in enumerate(entries("databases")):
        db, plan = name(d, i), d.get("plan")
        if isinstance(plan, str) and plan and plan.lower() != "free":
            registry.emit("FC-C16", "pass", "good", {"db": db, "plan": plan})
        else:
            said = f"is on plan {plan}" if isinstance(plan, str) and plan else "names no plan, so it is not read as a paid one"
            registry.emit("FC-C16", "warn", "bad", {"db": db, "said": said})
            registry.emit("FC-C16", "info", "add")
    # Under a service, or under a group several services share.
    env = [v for h in entries("services") + entries("envVarGroups")
           for v in (h.get("envVars") if isinstance(h.get("envVars"), list) else [])
           if isinstance(v, dict) and isinstance(v.get("key"), str)]
    literal = sorted({v["key"] for v in env if SECRET_NAME.search(v["key"]) and "value" in v})
    if not env:
        registry.emit("FC-C17", "info", "none")
    elif literal:
        registry.emit("FC-C17", "warn", "bad", {"keys": ", ".join(literal)})
        registry.emit("FC-C17", "info", "add")
    else:
        registry.emit("FC-C17", "pass", "good")


# The places whose README section tells a person to set up HTTPS, backups and
# closed ports themselves (plinth-template#128); no item here reads them.
SELF_RUN_PLACES = ("vps", "home")


def check_hosted_elsewhere(place: str | None) -> None:
    """`hosting: elsewhere` (#678): the template renders no render.yaml, and
    no item reads the chosen place's own setup."""
    registry.emit("FC-C18", "info", "info", {"place": place or "no hosting_elsewhere answer"})
    if place in SELF_RUN_PLACES:
        registry.emit("FC-C18", "info", "self", {"place": place})


def check_dockerfile(project: Path) -> None:
    d = project / "Dockerfile"
    if not registry.verdict("FC-C19", d.is_file()):
        return
    text = render.read(d)
    froms = [re.sub(r"^--\S+\s+", "", f).split() for f in re.findall(r"^FROM\s+(.+)$", text, re.MULTILINE)]
    aliases = {parts[2] for parts in froms if len(parts) >= 3 and parts[1].upper() == "AS"}
    bases = [parts[0] for parts in froms if parts and parts[0] not in aliases and parts[0] != "scratch"]
    unpinned = [b for b in bases if "@sha256:" not in b]
    registry.verdict("FC-C20", bool(froms) and not unpinned, {"unpinned": unpinned or "no FROM at all"})
    users = re.findall(r"^USER\s+(\S+)", text, re.MULTILINE)
    registry.verdict("FC-C21", bool(users) and users[-1].split(":")[0] not in {"root", "0"})
    registry.verdict("FC-C22", "uv sync --locked" in text)
    pkg = package_name(project)
    cmd = re.search(r"^CMD\s+\[(.+)\]", text, re.MULTILINE)
    parts = [p.strip().strip('"') for p in cmd.group(1).split(",")] if cmd else []
    entry = project / "src" / (pkg or "") / "__main__.py"
    registry.verdict("FC-C23", parts[:2] == ["python", "-m"] and len(parts) > 2 and parts[2] == pkg and entry.is_file(),
            {"pkg": pkg, "parts": parts or "missing"})
    di = project / ".dockerignore"
    if registry.verdict("FC-C24", di.is_file()):
        missing = [m for m in (".git", ".env", ".venv") if m not in render.read(di)]
        registry.verdict("FC-C25", not missing, {"missing": missing})


# What a JSON log setup looks like in source: every pattern of one entry in one file.
JSON_LOG_HINTS = (
    ("a logging.Formatter subclass that calls json.dumps", (r"class\s+\w+\([\w.]*Formatter\)", r"json\.dumps")),
    ("structlog's JSONRenderer", (r"structlog", r"JSONRenderer")),
    ("python-json-logger", (r"pythonjsonlogger",)),
    ("loguru with serialize=True", (r"loguru", r"serialize\s*=\s*True")),
)


def check_json_logs(project: Path) -> None:
    """Does a service's source carry a known JSON log setup? Static and nothing
    more: the application is never run, so a PASS is a hint in a file, not proof
    of what the process prints. Logging the patterns do not know is a SKIP; only
    a source tree with no logging at all is a finding."""
    files = sorted((project / "src").rglob("*.py")) if (project / "src").is_dir() else []
    if not files:
        registry.emit("FC-C26", "unknown", "nosrc", reason="no Python file under src/")
        return
    # Comments are dropped: `# TODO: add pythonjsonlogger` is not a setup. A string
    # is kept, because logging.config.dictConfig names its formatter in one.
    texts = {f.relative_to(project).as_posix(): re.sub(r"#.*", "", render.read(f)) for f in files}
    for rel, text in texts.items():
        for label, patterns in JSON_LOG_HINTS:
            if all(re.search(p, text) for p in patterns):
                registry.emit("FC-C26", "pass", "good", {"rel": rel, "label": label})
                return
    logging_in = [rel for rel, text in texts.items()
                  if re.search(r"^\s*(?:import|from)\s+[^#\n]*\b(?:logging|structlog|loguru)\b", text, re.MULTILINE)]
    if logging_in:
        registry.emit("FC-C26", "unknown", "unknown", {"files": ", ".join(logging_in)}, reason="logging not recognised")
        return
    entry = f"src/{package_name(project) or '<package>'}/__main__.py"
    registry.emit("FC-C26", "warn", "bad", {"entry": entry})
    registry.emit("FC-C26", "info", "add", {"entry": entry})


def check_image_job(root: Path) -> None:
    """The check the ruleset requires of a service archetype exists in the caller (#127)."""
    ci = root / ".github" / "workflows" / "ci.yml"
    text = render.read(ci) if ci.is_file() else ""
    m = re.search(r"^  image:\s*$", text, re.MULTILINE)
    # The job's own lines: up to the next two-space key. `buildx build` is a build too.
    block = re.split(r"^  \S", text[m.end():], maxsplit=1, flags=re.MULTILINE)[0] if m else ""
    registry.verdict("FC-D06", m is not None and re.search(r"docker (buildx )?build", block) is not None and "docker run" in block)


def check_gitlab_image_job(root: Path) -> None:
    """A service archetype's .gitlab-ci.yml carries `docker-image`, the
    template's job that builds and runs the container (#127, #543)."""
    p = root / ".gitlab-ci.yml"
    text = render.read(p) if p.is_file() else ""
    m = re.search(rf"^{core.GITLAB_IMAGE_JOB}:\s*$", text, re.MULTILINE)
    block = re.split(r"^\S", text[m.end():], maxsplit=1, flags=re.MULTILINE)[0] if m else ""
    registry.verdict("FC-D07", m is not None and re.search(r"docker (buildx )?build", block) is not None and "docker run" in block,
            {"job": core.GITLAB_IMAGE_JOB})


def gitlab_job_block(tag: str) -> str | None:
    """The one `<<'<tag>'` heredoc of gitlab/python-ci.yml's floor-check job,
    dedented: PY is its include rule, REQ its PyYAML pinned by hash. None
    when the file or the block is not there."""
    try:
        text = core.GITLAB_PIPELINE.read_text(encoding="utf-8")
    except OSError:
        return None
    job = re.search(r"^floor-check:\n(.*?)(?=^\S|\Z)", text, re.MULTILINE | re.DOTALL)
    blocks = re.findall(rf"<<'{tag}'[^\n]*\n(.*?)\n[ \t]*{tag}\n", job.group(1), re.DOTALL) if job else []
    return textwrap.dedent(blocks[0]) if len(blocks) == 1 else None


def gitlab_rule_python(tmp: Path, network: bool) -> tuple[str | None, str]:
    """A Python that imports PyYAML: this one if it does, else a venv under
    tmp with the job's own PyYAML pinned by hash, binary wheels only, as the
    GitLab job installs it (#528). (None, why) when neither. Run from tmp,
    so the checkout is not on the module path."""
    probe = subprocess.run([sys.executable, "-c", "import yaml"], cwd=tmp, capture_output=True, check=False)
    if probe.returncode == 0:
        return sys.executable, ""
    if not network:
        return None, f"{sys.executable} has no PyYAML and --no-network leaves it uninstalled"
    if not (3, 11) <= sys.version_info[:2] <= (3, 14):
        return None, (f"{sys.executable} ({sys.version.split()[0]}) has no PyYAML, and the job's PyYAML is pinned "
                      "for CPython 3.11 to 3.14 only; run this checker with one of those")
    req = gitlab_job_block("REQ")
    if req is None:
        return None, f"{sys.executable} has no PyYAML and the job's pinned PyYAML could not be read"
    (tmp / "req.txt").write_text(req, encoding="utf-8")
    venv = tmp / "yaml"
    try:
        made = subprocess.run([sys.executable, "-m", "venv", str(venv)], capture_output=True, text=True, timeout=120, check=False)
        py = venv / "bin" / "python"
        got = made.returncode == 0 and subprocess.run(
            [str(py), "-m", "pip", "install", "--quiet", "--disable-pip-version-check", "--require-hashes",
             "--only-binary", ":all:", "--no-deps", "-r", str(tmp / "req.txt")],
            capture_output=True, text=True, timeout=300, check=False).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        got = False
    if not got:
        return None, f"{sys.executable} has no PyYAML and the job's pinned PyYAML did not install"
    return str(py), ""


def check_gitlab_include(root: Path, network: bool, text: str | None = None, shown: str = ".gitlab-ci.yml") -> None:
    """.gitlab-ci.yml includes plinth's GitLab pipeline at a full commit SHA,
    with a checksum: the GitLab pipeline's floor-check rule, run here on the
    checkout (#543), or on `text`, the definition read from the default
    branch (#544), shown as `shown`. Its `pass:` is a PASS, `fail:` a FAIL,
    `not yet confirmed:` a SKIP. The rule runs from a temporary directory and
    reads the file by its absolute path, so a module in the checkout is never
    imported in place of PyYAML; the path is shown as `shown`."""
    what = f"{shown} includes plinth's GitLab pipeline at a full commit SHA"
    rule = gitlab_job_block("PY")
    if rule is None:
        registry.emit("FC-D08", "unknown", "norule", {"what": what, "pipeline": core.GITLAB_PIPELINE.name}, reason="the rule not read")
        return
    with tempfile.TemporaryDirectory() as tmp:
        py, why = gitlab_rule_python(Path(tmp), network)
        if py is None:
            registry.emit("FC-D08", "unknown", "nopython", {"what": what, "why": why}, reason="no python for the rule")
            return
        config = str(root / ".gitlab-ci.yml")
        if text is not None:
            config = str(Path(tmp) / "definition.yml")
            Path(config).write_text(text, encoding="utf-8")
        try:
            run = subprocess.run([py, "-c", rule], cwd=tmp, capture_output=True, text=True,
                                 env={**os.environ, "CONFIG": config}, timeout=60, check=False)
        except (OSError, subprocess.TimeoutExpired) as e:
            registry.emit("FC-D08", "unknown", "norun", {"what": what, "error": e.__class__.__name__}, reason="the rule did not run")
            return
    lines = [ln.replace(config, shown) for ln in run.stdout.splitlines() if ln.strip()]
    states = {"pass": "pass", "fail": "fail", "not yet confirmed": "unknown"}
    for ln in lines:
        kind, _, msg = ln.partition(": ")
        if kind in states:
            registry.emit("FC-D08", states[kind], "rule", {"msg": msg},
                 reason="the rule did not confirm it" if states[kind] == "unknown" else None)
        else:
            registry.emit("FC-D08", "unknown", "printed", {"what": what, "line": repr(ln[:200])}, reason="the rule printed no verdict")
    if not lines:
        why = " ".join(run.stderr.split())[-200:] or f"exit {run.returncode}"
        registry.emit("FC-D08", "unknown", "silent", {"what": what, "why": why}, reason="the rule printed no verdict")


GITLAB_HOST = "gitlab.com"


def gl_api(path: str, network: bool, raw: bool = False, paginate: bool = False):
    """GET gitlab.com/api/v4/<path> through `glab api` with the user's own
    login (#544). JSON, or the text with raw; ABSENT on a 404; ERROR when
    offline, not logged in, or on any other failure. FLOOR_CHECK_GITLAB_API_DIR
    serves fixtures: <path>.json, or <path> as is with raw; a missing file is
    a 404 and `<path>.error` an error. A project the run does not audit
    stops it first."""
    web.guard_repository(path, "projects/")
    fixture_dir = os.environ.get("FLOOR_CHECK_GITLAB_API_DIR")
    if fixture_dir:
        f = Path(fixture_dir) / (path if raw else path + ".json")
        if (Path(fixture_dir) / (path + ".error")).is_file():
            return web.ERROR
        if not f.is_file():
            return web.ABSENT
        return render.read(f) if raw else json.loads(render.read(f))
    if not network or not shutil.which("glab"):
        return web.ERROR
    cmd = ["glab", "api", "--hostname", GITLAB_HOST, path] + (["--paginate"] if paginate else [])
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=30, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return web.ERROR
    if r.returncode != 0:
        # glab prints GitLab's error body on stdout: {"message":"404 Not found"} (measured, #533).
        return web.ABSENT if re.search(r'"message"\s*:\s*"404\b', r.stdout) or "HTTP 404" in r.stderr else web.ERROR
    if raw:
        return r.stdout
    try:
        return json.loads(r.stdout)
    except ValueError:
        return web.ERROR


def check_gitlab_wall(root: Path, repo: str, network: bool) -> None:
    """The wall /plinth:new-project --host gitlab raises (#533), read live
    through glab (#544): the default branch protected (no one pushes,
    Maintainers merge, no force push), "Pipelines must succeed" with skipped
    pipelines not counted, squash always and fast-forward, the labels, and
    the include read from the default branch -- the read from outside a merge
    request that the GitLab pipeline's own floor-check job cannot make.
    A setting that differs is a FAIL, the labels a WARN as on GitHub; a read
    that fails is a SKIP, never a PASS."""
    enc = urllib.parse.quote(repo, safe="")
    edit = f"https://{GITLAB_HOST}/{repo}/-/settings/repository"
    login = f"glab auth login --hostname {GITLAB_HOST}"
    project = gl_api(f"projects/{enc}", network)
    if not isinstance(project, dict):
        why = ("it was not found, or this login cannot see it" if project is web.ABSENT
               else f"offline, glab missing or not logged in ({login}), or an API error")
        registry.emit("FC-E01", "unknown", "unread", {"repo": repo, "why": why}, reason="the project not read")
        check_gitlab_include(root, network)
        return
    branch = project.get("default_branch")
    if not isinstance(branch, str) or not branch:
        registry.emit("FC-E01", "unknown", "nobranch", {"repo": repo}, reason="no default branch named")
        return

    # Every rule whose name or wildcard pattern matches the branch applies, and
    # GitLab takes the most permissive of them (#548 review): a `*` rule that
    # lets Developers push opens `main` whatever its own rule says. On Premium
    # the list carries the parent group's rules too (`inherited: true`), and
    # they count the same way.
    rules = gl_api(f"projects/{enc}/protected_branches?per_page=100", network, paginate=True)
    if not isinstance(rules, list):
        registry.emit("FC-E01", "unknown", "rules", {"branch": branch}, reason="protected branches not read")
    else:
        def matches(pattern: object) -> bool:
            return isinstance(pattern, str) and re.fullmatch(".*".join(map(re.escape, pattern.split("*"))), branch) is not None
        applying = [r for r in rules if isinstance(r, dict) and matches(r.get("name"))]

        def levels(key: str) -> list:
            return [a for r in applying if isinstance(r.get(key), list) for a in r[key] if isinstance(a, dict)]

        def named(xs: list) -> list:
            return [a for a in xs if a.get("user_id") or a.get("group_id") or a.get("deploy_key_id")]

        def described(xs: list) -> list:
            return [a.get("access_level_description") or a.get("access_level") for a in xs]
        push, merge = levels("push_access_levels"), levels("merge_access_levels")
        names = ", ".join(str(r.get("name")) for r in applying)
        bad = []
        values = {"branch": branch, "repo": repo, "host": GITLAB_HOST, "enc": enc, "edit": edit, "names": names}
        if not applying:
            registry.emit("FC-E01", "fail", "none", values)
            registry.emit("FC-E01", "info", "create", values)
        else:
            if not push or any(a.get("access_level") != 0 for a in push) or named(push):
                bad.append(f"push allowed ({described(push)}), want No one")
            if not merge or any(not isinstance(a.get("access_level"), int) or a.get("access_level") < 40 for a in merge) or named(merge):
                bad.append(f"merge allowed to {described(merge)}, want Maintainers")
            force = [r.get("allow_force_push") for r in applying if r.get("allow_force_push") is not False]
            if force:
                bad.append(f"force push {force[0]!r}, want false")
            if bad:
                registry.emit("FC-E01", "fail", "weak", {**values, "bad": "; ".join(bad)})
                registry.emit("FC-E01", "info", "edit", values)
            else:
                registry.emit("FC-E01", "pass", "good", values)
            # The counterpart of GitHub's `the merge:` line (#1349, decided
            # 2026-12-02): a login below Maintainer cannot merge where only
            # Maintainers may. Its level is the higher of its project and group
            # access in the project's answer; one not returned says nothing.
            perms = project.get("permissions")
            access = [perms.get(k) for k in ("project_access", "group_access")] if isinstance(perms, dict) else []
            got: list[int] = [x for x in (a.get("access_level") for a in access if isinstance(a, dict))
                              if isinstance(x, int) and not isinstance(x, bool)]
            # "Allowed to push and merge" lets a role merge merge requests
            # without "Allowed to merge" (GitLab's protected-branch docs, push
            # and merge permissions; #1421 review): both lists must hold only
            # No one (0) or Maintainers and above, and name no one, whose
            # grant could be this login's.
            def maintainers_only(xs: list, zero: bool) -> bool:
                return not named(xs) and all(isinstance(lv, int) and (lv >= 40 or (zero and lv == 0))
                                             for lv in (a.get("access_level") for a in xs))
            only_maintainers = bool(merge) and maintainers_only(merge, False) and maintainers_only(push, True)
            if got and max(got) < 40 and only_maintainers:
                top = max(got)
                role = {10: "a Guest", 15: "a Planner", 20: "a Reporter", 30: "a Developer"}.get(
                    top, f"access level {top}")
                registry.emit("FC-E01", "info", "nomerge", {**values, "role": role})

    # Each group is judged on the fields GitLab returned (#548 review, round 2):
    # a readable mismatch is a FAIL even when another field is missing, and
    # only the missing fields are a SKIP.
    merge_url = f"https://{GITLAB_HOST}/{repo}/-/settings/merge_requests"
    groups = (
        ("FC-E02", {"only_allow_merge_if_pipeline_succeeds": True, "allow_merge_on_skipped_pipeline": False}),
        ("FC-E03", {"squash_option": "always", "merge_method": "ff"}),
    )
    for cid, want in groups:
        off = {k: project[k] for k, v in want.items() if k in project and project[k] != v}
        absent = [k for k in want if k not in project]
        values = {"repo": repo, "host": GITLAB_HOST, "enc": enc, "url": merge_url}
        if off:
            registry.emit(cid, "fail", "bad", {**values, "off": ", ".join(f"{k}={v!r}" for k, v in off.items())})
            registry.emit(cid, "info", "hint", values)
        if absent:
            registry.emit(cid, "unknown", "absent", {**values, "fields": ", ".join(absent),
                                            "them": "it" if len(absent) == 1 else "them"},
                 reason="not returned to this login")
        if not off and not absent:
            registry.emit(cid, "pass", "good", values)
    # FC-E36 (#1232): from the same response. A project the door made before
    # #1232 has it off, and when it was made is not read: an INFO, never more.
    rm = project.get("remove_source_branch_after_merge")
    rm_values = {"repo": repo, "field": "remove_source_branch_after_merge", "who": "a Maintainer",
                 "command": f"glab api --hostname {GITLAB_HOST} -X PUT projects/{enc} -F "
                            "remove_source_branch_after_merge=true"}
    if not isinstance(rm, bool):
        registry.emit("FC-E36", "unknown", "unread", rm_values, reason="not returned to this login")
    elif rm:
        registry.emit("FC-E36", "pass", "good", rm_values)
    else:
        registry.emit("FC-E36", "info", "gitlab", rm_values)
        registry.emit("FC-E36", "info", "hint", rm_values)

    # The definition GitLab runs: ci_config_path, .gitlab-ci.yml when empty.
    # One in another project or at a URL (`path@group/project`, http) is not read.
    cfg = project.get("ci_config_path") or ".gitlab-ci.yml"
    shown = f"{cfg} on {branch}"
    if "@" in cfg or "://" in cfg:
        registry.emit("FC-E04", "unknown", "outside", {"branch": branch, "cfg": cfg}, reason="outside this project")
    else:
        text = gl_api(f"projects/{enc}/repository/files/{urllib.parse.quote(cfg, safe='')}/raw?ref="
                      f"{urllib.parse.quote(branch, safe='')}", network, raw=True)
        if text is web.ABSENT:
            registry.emit("FC-E04", "fail", "absent", {"cfg": cfg, "branch": branch, "repo": repo})
        elif not isinstance(text, str):
            registry.emit("FC-E04", "unknown", "error", {"branch": branch, "cfg": cfg}, reason="an API error")
        else:
            check_gitlab_include(root, network, text, shown)

    labels = gl_api(f"projects/{enc}/labels?per_page=100", network, paginate=True)
    f = wall.labels_file()
    if f is None:
        registry.emit("FC-E05", "unknown", "nofile", reason="labels.txt not found")
    elif not isinstance(labels, list):
        registry.emit("FC-E05", "unknown", "unread", reason="labels not read")
    else:
        rows = [ln.split("|") for ln in render.read(f).splitlines() if ln.strip() and not ln.lstrip().startswith("#")]
        have = {e.get("name") for e in labels if isinstance(e, dict)}
        missing = [r for r in rows if r[0] not in have]
        if not missing:
            registry.emit("FC-E05", "pass", "good", {"count": len(rows)})
        else:
            registry.suggest("FC-E05", "bad", {"missing": ", ".join(r[0] for r in missing)})
            for r in missing:
                registry.emit("FC-E05", "info", "glab", {"name": shlex.quote(r[0]), "colour": r[1], "repo": repo})


def ruleset_for(data: dict, archetype: str | None, code_scanning: bool = True) -> dict:
    """ruleset.json as the door applies it: with the image check for a service
    archetype, the two web checks for the web archetype (#614), and without the
    code_scanning rule for a private repository
    that has no GitHub Code Security (#350); every check name stays."""
    data = copy.deepcopy(data)
    if not code_scanning:
        data["rules"] = [r for r in data["rules"] if r["type"] != "code_scanning"]
    if archetype in core.CONDITIONAL_ARCHETYPES:
        for r in data["rules"]:
            if r["type"] == "required_status_checks":
                checks = r["parameters"]["required_status_checks"]
                checks.append({"context": core.IMAGE_CHECK, "integration_id": checks[0]["integration_id"]})
    if archetype == "web":
        for r in data["rules"]:
            if r["type"] == "required_status_checks":
                checks = r["parameters"]["required_status_checks"]
                checks += [{"context": c, "integration_id": checks[0]["integration_id"]} for c in core.WEB_CHECKS]
    return data


def check_env_example(project: Path, required: tuple[str, ...] = ()) -> None:
    """`required`: names .env.example must list even where no line under src/ reads them."""
    e = project / ".env.example"
    if not registry.verdict("FC-C27", e.is_file()):
        return
    pattern = re.compile(r"""os\.(?:environ\s*\[\s*|environ\.get\s*\(\s*|getenv\s*\(\s*)['"]([A-Z_][A-Z0-9_]*)['"]""")
    used = {m for f in (project / "src").rglob("*.py") for m in pattern.findall(render.read(f))} if (project / "src").is_dir() else set()
    documented = set(re.findall(r"^\s*#?\s*([A-Z_][A-Z0-9_]*)\s*=", render.read(e), re.MULTILINE))
    missing = sorted((used | set(required)) - documented)
    registry.verdict("FC-C28", not missing, {"missing": missing})


# The areas this one calls that read it at import time load after it (#1521).
from . import experimental, leftovers, provenance, wall
