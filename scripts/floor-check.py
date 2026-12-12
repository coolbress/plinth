#!/usr/bin/env python3
"""Floor check: does a repository still have what the door gave it, and does
its wall still stand? Read-only. Exit 1 on any FAIL.

Run by `ci / floor-check` in python-ci.yml and by the floor-check skill, from
this same file; token, network and inputs can still make their results differ.
An item the run could not read (offline, no --repo, an API error, a token that
does not see it) is a SKIP, counted in the summary and never a PASS: exit 0
says no FAIL in what was checked, and `N not verified` says what was not (#119).
A SKIP no change on this machine or repository clears (SSH keys, the sandbox's
unrecorded state, a GitHub status the plan does not expose) ends
`[cannot be read here]` and is counted apart inside that number (#1002).
Standard library only. Set FLOOR_CHECK_API_DIR to a directory of JSON files
laid out like api.github.com paths to run the network checks against fixtures.

    floor-check.py --root . --project . --repo owner/name --ruleset ruleset.json
                   [--expect-checks "ci / a, ci / b"] [--archetype backend] [--no-network]

Repository-level items are read from --root (the checkout), project-level
items from --project (the working directory of python-ci). Items a repository
may inherit from the owner's `.github` repository (issue forms, SECURITY.md)
are accepted from there. The wall is read from the live rules API and
compared with what the ruleset the door applies expects; a wall that got
weaker (a required check dropped, a bypass actor added, a merge method
widened, a CodeQL alert threshold lowered) is a FAIL, not a warning.

Three checks are static and WARN-only (#95): tracked dotenv files (names in
the index, not contents or history), action pins (`uses:` lines of
.github/workflows, not composite actions), JSON logs (a known setup in a
service archetype's src/, never what the process prints). What each reads and
does not read is in its docstring and in skills/floor-check/reference.md.

The caller is a FAIL item (#325): the `ci` job in .github/workflows/ci.yml
calls plinth's python-ci.yml at a full commit SHA, read with --repo from the
default branch through the API. `ci / floor-check` passes
--caller-from-checkout and reads the pull request's own ci.yml instead: a
pull request that keeps the call but weakens it fails before the merge, and
one that repairs a broken default branch can merge. A pull request that
removes the call removes `ci / floor-check` with it, so only a run from
outside the pull request's own workflows sees that, after the merge.

Push protection is WARN-only too (#303): on, off with the call that turns it
on, or a SKIP when the token does not get the repository's security settings.
`ci / floor-check` passes --actions-token, which makes that one SKIP an INFO:
the Actions token never gets them, and the skill, run by a person, does.
The summary line counts such INFOs on their own, `K left to
/plinth:floor-check`, printed only when K is above 0 (#436).

render.yaml is read whenever it is there (#811), WARN-only: each web
service's healthCheckPath and autoDeployTrigger: checksPass, a database plan
other than free, and no literal value for a secret-named envVars key. A form
the small block-YAML reader does not read is one SKIP for the file. Without
the file nothing is said, except on a Render web instance, which needs it.

Two more WARN-only items read settings the same way (#747): the Actions
allowlist against the `uses:` lines of the local workflows (an action it
refuses ends its run in startup_failure), and private vulnerability
reporting, which SECURITY.md names (an INFO on a private repository, which
GitHub does not offer it), and whether SECURITY.md's route fits the
repository's visibility.

With --merge-ruleset, one line says whether the merge is guidance or a
boundary for the login the run reads with (#569): its admin role on the
repository decides, with the merge ruleset. Under --actions-token it is not
decided (an INFO left to the skill): the Actions token is not the agent's login.

A private repository's wall is read against its licences (#351): the
code_scanning rule is expected only where GitHub Code Security is enabled on
it, push protection only where GitHub Secret Protection is. Off is an INFO
naming the gap and what stands in its place; a licence state the API does not
answer is a SKIP, or with --actions-token an INFO naming the run that judges
it. Every other item is expected as on a public repository.

One more is WARN-only and reads no network beyond one GitHub compare call and the reads named below
(#219): whether the template tag this repository was rendered from
(.copier-answers.yml's _commit) is behind the tag plinth is tested with
today (scripts/new-project.sh's template_ref, read from that file alone).
Behind prints the template's own changed files and a `copier update` line;
it never runs one. --print-update-command prints that line alone, for the
template-update skill (#232), which runs it. The line carries the plinth pin
the workflows call today (#219), and is printed only when that pin is not
older than the one the target tag was tested with, after up to three more
reads: the tag's copier.yml, plinth's tags and a compare of the two plinth
commits (#511). Older, or not compared, there is no line: the pin is raised
first, in a pull request of its own, and --print-update-command with --repo
names an open one that changes the plinth uses: lines, one read for the open
pull requests and one for each one's files (#1183). The line is
printed only while the target tag still names new-project.sh's template_sha,
the commit plinth was tested with, read with one more call: a moved tag is a
WARN with no line, and an unread one prints the line here but not from
--print-update-command, the line that runs (#519). On GitHub the line also
carries the owner's two answers, read as /plinth:new-project reads them
(the owner's .github: its visibility, three pull-request template paths,
the shared issue-template folder and each form in it, #726), true only
while the repository has none of its own; without --repo, or with a read
that fails, there is no line, here or from --print-update-command. With
--move-archetype <a>, --print-update-command prints the same-tag line with
`--data archetype=<a>` instead, only at the target tag and never to or from
`web`, and names on stderr the required check the move drops or adds (#1004).

Beside that item, outside `ci / floor-check` (--actions-token): two or three
more reads compare the tag this plinth targets with the latest release's and
the tag the CI pin was tested with (#843). Older is a WARN with the commands
to type; a release not read is an INFO. --print-plugin-skew is the same
comparison for the template-update skill, which stops on it.
--print-behind is for /plinth:guide (#904): the drift item's template
comparison and the CI's plinth pin against plinth's latest release (two reads:
the release, and GitHub's compare), one line each, `not read` when not read.
The report prints the same pin line as an INFO, from the same function (#1341).

A GitLab checkout (--host gitlab, or `host: gitlab` in .copier-answers.yml)
is read as one (#543): glab's token and config reads in the agent settings,
.gitlab/ issue and merge request templates, and in place of the ci caller the
top-level include of .gitlab-ci.yml, judged by the rule of the GitLab
pipeline's own floor-check job, run from gitlab/python-ci.yml beside this
script so the two cannot drift. That rule needs PyYAML: without it here, the
job's own pin is installed by hash into a temporary venv (pypi.org), and with
--no-network the item is a SKIP. GitHub-only items (Dependabot, the workflows) are not read there.

--credentials also names a production database URL within the agent's reach
(#648): a PostgreSQL URL to a host that is not local, in this environment,
the repository's .env* files or the env of .claude/settings*.json. A WARN
names the place, never the value; nothing found is an INFO with its limit.
`ci / floor-check` does not pass --credentials, so its own service URLs are
never read.

A repository with package.json and no pyproject.toml where the project is
read (#681), on GitHub, is read as a JavaScript or TypeScript one: an INFO
line under the header says so, and each item that depends on Python
(pyproject.toml, uv.lock, the archetype's items, the ci job's call to
python-ci.yml, the required checks only that workflow runs) is an N/A line
saying why, counted on the summary line as `K do not apply`. Every other item
keeps its verdict. With a Python project one level down, the --project hint
stands instead. Bun's lockfile alone is an INFO: GitHub's dependency review
does not read it.
"""
from __future__ import annotations

import gc
import sys
import types
from pathlib import Path

# The checker's code is in floor_check/ beside this file, one module per area
# (#1521): every caller still names this file, and a copy of it needs that
# folder beside it, from the same plinth commit. Without it, one line says so.
_here = Path(__file__).resolve().parent
if not (_here / "floor_check" / "__init__.py").is_file():
    sys.exit(f"floor-check: {_here / 'floor_check'} is missing: this file runs the areas in floor_check/ "
             "beside it. Fetch every file of scripts/floor_check/ from the same plinth commit as this file, "
             "as python-ci.yml's floor-check job does.")
# The areas, in the order they load:
sys.path.insert(0, str(_here))
from floor_check import (
    adoption_record,
    cmdline,
    core,
    experimental,
    leftovers,
    local_machine,
    provenance,
    records,
    registry,
    render,
    repofloor,
    wall,
    web,
)

_PARTS: tuple[types.ModuleType, ...] = (core, registry, records, render, web, repofloor, experimental, leftovers, adoption_record, provenance, wall, local_machine, cmdline)


# This file is still the one namespace it was before the split: a name read
# here is read where it lives now, and one set here (a test sets fc.audited, or
# puts its own fc.api in) is set there, so every area sees it.
def __getattr__(name: str) -> object:
    for area in _PARTS:
        if name in vars(area):
            return vars(area)[name]
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")


class _Entry(types.ModuleType):
    def __setattr__(self, name: str, value: object) -> None:
        held = [area for area in _PARTS if name in vars(area)]
        for area in held:
            setattr(area, name, value)
        if not held:
            super().__setattr__(name, value)


# This module's object: sys.modules has it when run or imported; a test that
# loads this file by path (importlib's spec_from_file_location) does not put it
# there, and then the object that holds this namespace is the one.
_me = sys.modules.get(__name__)
if _me is None or vars(_me) is not globals():
    _me = next(o for o in gc.get_referrers(globals()) if isinstance(o, types.ModuleType) and vars(o) is globals())
_me.__class__ = _Entry


# A move's plan reads this line in the floor-check.py of the plinth commit a
# project calls, to tell whether it has the rule (provenance.GAINED_RULE, #1017).
def archetype_gained(repo: str, branch: str, archetype: str | None, answers: str, network: bool) -> tuple[set[str], str | None]:
    return provenance.archetype_gained(repo, branch, archetype, answers, network)


if __name__ == "__main__":
    cmdline.run()
