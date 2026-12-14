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

import argparse
import json
import sys
from pathlib import Path

from . import (
    adoption_record,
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

# ── main ──────────────────────────────────────────────────────────────────


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", default=".", help="repository checkout")
    ap.add_argument("--project", default=None, help="project root, relative to --root and inside it (the repository itself, or a directory under it); default the repository itself")
    ap.add_argument("--repo", help="owner/name on GitHub, or group/name on GitLab.com; enables inheritance and wall checks")
    ap.add_argument("--host", choices=("github", "gitlab"),
                    help="where the repository lives; default: `host:` in .copier-answers.yml, else github")
    ap.add_argument("--ruleset", help="ruleset.json the door applies; its contexts are the expected checks and its CodeQL thresholds the expected policy")
    ap.add_argument("--expect-checks", help="required check names, comma separated; overrides --ruleset")
    ap.add_argument("--merge-ruleset", help="ruleset-merge.json the door applies beside --ruleset: the `update` rule "
                    "bypassed by the repository admin only; compared with the live ruleset that carries `update`")
    ap.add_argument("--archetype", help="override the archetype in .copier-answers.yml")
    ap.add_argument("--no-network", action="store_true", help="skip everything that needs api.github.com")
    ap.add_argument("--caller-from-checkout", action="store_true",
                    help="read the ci job from the checkout, not the default branch: what `ci / floor-check` passes, "
                         "so a pull request that repairs the caller can merge")
    ap.add_argument("--actions-token", action="store_true",
                    help="the run's token is the Actions token, which does not get a repository's security settings, "
                         "bypass actors, CodeQL default setup or squash commit settings: each one it cannot read is an "
                         "INFO naming who reads it, not a SKIP, and so is a private repository's missing CodeQL rule, "
                         "which only the licence state can judge. What "
                         "`ci / floor-check` passes; the skill and the e2e runner do not")
    ap.add_argument("--verdicts", metavar="FILE",
                    help="also write one verdict line per FAIL, SKIP and read left to /plinth:floor-check, "
                         "or a pass line, to FILE (ci / floor-check's job summary)")
    ap.add_argument("--format", choices=("text", "json"), default="text",
                    help="json: print the run once, as one JSON document in the shape of "
                         "scripts/floor-check.schema.json, instead of the report's lines")
    ap.add_argument("--sandbox", action="store_true", help="also report what this machine's Claude Code settings say about the sandbox")
    ap.add_argument("--plugins", action="store_true",
                    help="also compare each plugin installed from the plinth marketplace with the commit its entry pins")
    ap.add_argument("--credentials", action="store_true",
                    help="also report what else on this machine can push to github.com (gitlab.com with --host gitlab): "
                         "gh accounts, git helpers, ~/.netrc; and a production database URL in the environment, "
                         ".env* files or the env of .claude/settings*.json")
    ap.add_argument("--records", action="store_true",
                    help="also read the repository's issue and pull-request records through scripts/records-check.py "
                         "(floor-check records, #1108); it takes minutes, and CI never passes it")
    ap.add_argument("--since", metavar="DATE|SHA", help="with --records: judge only the records updated since")
    ap.add_argument("--all", action="store_true",
                    help="with --records: every record, and the trailer and criteria lines too")
    ap.add_argument("--story", choices=("short", "all"), default="short",
                    help="with --records: the project story, 10 lines, or the whole story (all), up to 40")
    ap.add_argument("--experimental", action="store_true",
                    help="also run the experimental reads (#1114): workflows, tracked secret files, notebooks and the "
                         "licence, which ci / floor-check does not run until they are shown not to be noise")
    ap.add_argument("--standards", action="store_true",
                    help="also run the reads only the standards view prints (#1114): executable or compiled code "
                         "tracked, SECURITY.md's response time and release.yml's signing step; experimental, and "
                         "never in the default report or ci / floor-check")
    ap.add_argument("--print-conditional-archetypes", action="store_true", help=argparse.SUPPRESS)
    ap.add_argument("--guess-archetype", action="store_true",
                    help="print where the repository came from (plinth, another template, none) and the archetype "
                         "its files point to, each with its evidence, and exit 0 (#1106); --format json too")
    ap.add_argument("--print-adoption", action="store_true",
                    help="print .plinth-adoption.yml as JSON, in the shape of scripts/plinth-adoption.schema.json, and "
                         "exit 0 (1, with the reason, when it is not read) (#1112)")
    ap.add_argument("--print-diff-size", action="store_true",
                    help="print what ci / diff-size counts against here, from the ci job's with: or plinth's defaults, "
                         "as max=, exclude= and root= lines, and exit 0 (1, with the reason, when not read) (#795)")
    ap.add_argument("--print-plinth-pins", action="store_true",
                    help="print each coolbress/plinth uses: of the workflow files as `<file> <ref>`, or `<file> unread "
                         "line <n>` for a uses: this checker cannot read, and exit 0 (#793)")
    ap.add_argument("--print-plinth-comments", action="store_true",
                    help="print each coolbress/plinth uses: of the workflow files that carries a trailing comment as "
                         "`<file> <ref>`, and exit 0 (#1045)")
    ap.add_argument("--print-template-changes", action="store_true",
                    help="print the template CHANGELOG's section headings from the recorded tag to the one this plinth "
                         "targets, with each section's files-and-questions block; exit 0, or the compare link and "
                         "exit 1 when not read (#1184)")
    ap.add_argument("--print-question-help", nargs="+", metavar="NAME",
                    help="print each named question of the copier.yml this plinth targets with its help, indented; "
                         "exit 1, with the reason, when copier.yml is not read (#1185)")
    ap.add_argument("--print-plugin-skew", action="store_true",
                    help="compare the template tag this plinth targets with the latest release's and the CI pin's: exit 3 "
                         "with what to type when it is older, else exit 0, a failed read said on stderr (#843)")
    ap.add_argument("--print-behind", action="store_true",
                    help="print whether the template tag is behind the one this plinth targets and whether the plinth "
                         "pin is behind plinth's latest release, one line each, `not read` when not read; exit 0 (#904)")
    ap.add_argument("--print-update-command", action="store_true",
                    help="print the template drift item's `copier update` line alone and exit (1, with the reason, when there is none)")
    ap.add_argument("--move-archetype", metavar="ARCHETYPE",
                    help="with --print-update-command: the line that re-renders this repository under ARCHETYPE at the "
                         "tag it records, with check-drop:/check-add:/check-add-floor:/diff-size-move: lines on stderr (#1004, #1017, #1044)")
    ap.add_argument("--print-refused-actions", action="store_true",
                    help="print each uses: of the workflow files that --repo's Actions allowlist refuses as `refused:` "
                         "lines, then the `allow:` call, or `allowed: <n>`; exit 1, with the reason, when not read (#1018)")
    ap.add_argument("--print-ruleset", action="store_true",
                    help="print --ruleset as the door applies it for --archetype (the image check added for a service archetype), and exit")
    ap.add_argument("--without-code-scanning", action="store_true",
                    help="with --print-ruleset: leave the code_scanning rule out, as the door does for a private "
                         "repository without GitHub Code Security")
    a = ap.parse_args()
    web.audited = a.repo
    if a.format == "json" and any(v for k, v in vars(a).items() if k.startswith("print_")):
        ap.error("--format json reports a run; a --print-* flag prints something else")
    core.out_format = a.format
    # Known before anything is read, so a run that raises still says what it read.
    render.run_info.update(root=str(Path(a.root).resolve()), project=a.project or ".", host=a.host or "github", repo=a.repo)
    if a.verdicts:
        core.next_action = core.NEXT_ACTION

    if a.print_conditional_archetypes:
        print(" ".join(core.CONDITIONAL_ARCHETYPES))
        return 0
    if a.without_code_scanning and not a.print_ruleset:
        ap.error("--without-code-scanning needs --print-ruleset")
    if a.print_ruleset:
        if not a.ruleset:
            ap.error("--print-ruleset needs --ruleset")
        print(json.dumps(repofloor.ruleset_for(json.loads(render.read(Path(a.ruleset))), a.archetype, code_scanning=not a.without_code_scanning), indent=2))
        return 0

    root = Path(a.root).resolve()
    if a.move_archetype is not None and not a.print_update_command:
        ap.error("--move-archetype needs --print-update-command")
    if a.print_adoption:
        return adoption_record.print_adoption(root)
    if a.guess_archetype:
        return provenance.print_guess(root, a.format)
    if a.print_plinth_pins:
        return leftovers.print_plinth_pins(root)
    if a.print_plinth_comments:
        return leftovers.print_plinth_comments(root)
    if a.print_refused_actions:
        return wall.print_refused_actions(root, a.repo, not a.no_network)
    if a.print_diff_size:
        return leftovers.print_diff_size(root)
    if a.print_template_changes:
        return leftovers.print_template_changes(root, not a.no_network)
    if a.print_question_help:
        return leftovers.print_question_help(a.print_question_help, not a.no_network)
    if a.print_plugin_skew:
        return provenance.print_plugin_skew(root, not a.no_network, a.host)
    if a.print_behind:
        return provenance.print_behind(root, not a.no_network, a.host)
    if a.print_update_command and a.move_archetype is not None:
        return provenance.print_move_command(root, a.move_archetype, not a.no_network, a.host,
                                  a.repo.split("/")[0] if a.repo else None)
    if a.print_update_command:
        return provenance.print_update_command(root, not a.no_network, a.host, a.repo)
    project = (root / (a.project or ".")).resolve()
    if project != root and root not in project.parents:
        # Every item reads one repository: .github/, AGENTS.md, the ruleset at
        # --root and the project under it. A project elsewhere on disk used to
        # end in a traceback from relative_to (#464); it is a usage error.
        ap.error(f"--project must be inside --root: {project} is not under {root}; "
                 "pass the repository as --root and the project's path under it as --project")
    network = not a.no_network
    owner = a.repo.split("/")[0] if a.repo else None

    host = a.host or (leftovers.copier_answers(root) or {}).get("host") or "github"
    if host not in ("github", "gitlab"):
        registry.emit("FC-F07", "unknown", "other", {"host": host}, reason="an unknown host")
        host = "github"
    render.run_info.update(root=str(root), project=str(project.relative_to(root)) if project != root else ".",
                    host=host, repo=a.repo)
    if core.out_format == "text":
        print(f"floor check: root={root} project={project.relative_to(root) if project != root else '.'}"
              + (" host=gitlab" if host == "gitlab" else ""))
    adoption_record.check_adoption(root)
    registry.DOOR_MADE = (project / ".copier-answers.yml").is_file()   # the rule FC-E36 reads by
    registry.NO_LANGUAGE = False
    javascript = host == "github" and repofloor.javascript_project(project, root)
    if javascript:
        registry.emit("FC-C04", "info", "info")
    repofloor.check_files(root, owner, network, host)
    if not a.actions_token:
        provenance.check_plugin_skew(root, network, host)
        provenance.check_pin_behind(root, network, host)
    wall.check_answers(root, owner, network, host)
    archetype = repofloor.archetype_of(project, a.archetype)
    if javascript:
        repofloor.check_javascript_project(project)
        archetype = None
    elif a.project is None and repofloor.unpackaged_project(project, root, archetype):
        repofloor.check_unpackaged_project(project, root)
        registry.NO_LANGUAGE = (host == "github" and not (project / "package.json").exists()
                       and not any(f.endswith((".py", ".pyi", ".ipynb")) or f.rsplit("/", 1)[-1] == "package.json"
                                   for f in experimental.tracked_files(root) or ("x.py",))
                       and not repofloor.lint_configuration(project, root))
    else:
        repofloor.check_project(project, root, archetype, host, a.project is not None)
    if archetype in core.CONDITIONAL_ARCHETYPES:
        (repofloor.check_gitlab_image_job if host == "gitlab" else repofloor.check_image_job)(root)

    if host == "gitlab":
        if a.repo and network:
            repofloor.check_gitlab_wall(root, a.repo, network)
        else:
            repofloor.check_gitlab_include(root, network)
            registry.emit("FC-E01", "unknown", "norepo" if not a.repo else "offline",
                 reason="no --repo" if not a.repo else "--no-network")
    else:
        if javascript or registry.NO_LANGUAGE:
            registry.emit("FC-D02", "not_applicable", "nolang" if registry.NO_LANGUAGE else "js", {"workflow": leftovers.CALLER_WORKFLOW})
        else:
            leftovers.check_caller(root, a.repo, network, a.caller_from_checkout, archetype)
        leftovers.check_plinth_pins_agree(root)

    if host == "gitlab":
        pass
    elif a.repo:
        expected: list[str] = []
        merge_methods = {"squash"}
        policy = None
        sources: dict[str, int | None] | None = None
        pinned: dict[str, int] = {}
        common: int | None = None
        if a.ruleset:
            data = repofloor.ruleset_for(json.loads(render.read(Path(a.ruleset))), archetype)
            policy = wall.codeql_policy(data)
            expected = [c["context"] for r in data["rules"] if r["type"] == "required_status_checks"
                        for c in r["parameters"]["required_status_checks"]]
            # Each check's expected app is the one the ruleset pins it to. A name
            # only --expect-checks gives takes the app every ruleset check shares,
            # and is left uncompared (SKIP) when they do not share one.
            pinned = {c["context"]: c["integration_id"] for r in data["rules"]
                      if r["type"] == "required_status_checks"
                      for c in r["parameters"]["required_status_checks"] if c.get("integration_id") is not None}
            all_ids = {c.get("integration_id") for r in data["rules"] if r["type"] == "required_status_checks"
                       for c in r["parameters"]["required_status_checks"]}
            common = next(iter(all_ids)) if len(all_ids) == 1 and None not in all_ids else None
            merge_methods = {m for r in data["rules"] if r["type"] == "pull_request"
                             for m in r["parameters"].get("allowed_merge_methods", [])} or merge_methods
        if a.expect_checks:
            expected = [c.strip() for c in a.expect_checks.split(",") if c.strip()]
        # A `ci / <job>` name is reported by the ci job's call to python-ci.yml,
        # which a JavaScript or TypeScript repository does not make (#681).
        not_applying = [c for c in expected if c.startswith("ci / ")] if javascript or registry.NO_LANGUAGE else None
        if not_applying:
            expected = [c for c in expected if c not in not_applying]
        if a.ruleset:
            sources = {c: pinned.get(c, common) for c in expected}
        registry.emit("FC-E06", "info", "expect", {"expected": expected, "methods": sorted(merge_methods)})
        merge = json.loads(render.read(Path(a.merge_ruleset))) if a.merge_ruleset else None
        # plinth's own caller (#1107), as check_caller accepts it, with no --expect-checks (the canary's).
        own_ci = None
        ci_yml = root / ".github" / "workflows" / "ci.yml"
        if a.repo.lower() == core.PLINTH_REPO and not a.expect_checks and ci_yml.is_file():
            try:
                kind, uses, _ = leftovers.caller_job(ci_yml.read_text(encoding="utf-8"))
            except (OSError, UnicodeDecodeError):
                kind, uses = "unread", ""
            own_ci = uses if kind == "uses" and uses == leftovers.PLINTH_OWN_CALLER else None
        wall.check_wall(a.repo, expected, merge_methods, policy, network, sources, a.actions_token, merge, not_applying, root,
                   None if a.archetype else archetype, (project / ".copier-answers.yml").relative_to(root).as_posix(),
                   own_ci)
        wall.check_actions_allowlist(root, a.repo, network, a.actions_token)
        wall.check_actions_token(a.repo, network, a.actions_token)
        wall.check_security_reads(root, a.repo, network, a.actions_token)
        wall.check_tag_ruleset(a.repo, archetype, network, a.actions_token, project)
        wall.check_description(a.repo, network)
        wall.check_labels(a.repo, network)
    else:
        registry.emit("FC-E06", "unknown", "norepo", reason="no --repo")

    if a.sandbox:
        local_machine.check_sandbox()
        # #1107: Claude Code's own settings, experimental, with --sandbox, which ci / floor-check does not pass.
        local_machine.check_bypass_lock()
        # #1107: a secret in plain text in ~/.claude.json, an INFO with its limit.
        local_machine.check_home_mcp()
        # #1107: npx or uvx servers with no exact version, one INFO count.
        local_machine.check_home_mcp_pins()
    if a.plugins:
        local_machine.check_plugins()
    if a.records:
        records.check_records(root, a.repo, host, a.since, a.all, network, a.story, given=a.root)
    if a.credentials:
        local_machine.check_credentials(root, host, a.repo, network)
        local_machine.check_database_urls(root)
        leftovers.check_remote_refs(root, a.repo, host, network)
        leftovers.check_merged_branches(root, a.repo, host, network)
    if a.experimental:
        experimental.check_claude_settings(root)
        local_machine.check_tracked_mcp(root)
        experimental.check_vscode_tasks(root)
        experimental.check_hidden_characters(root)
        experimental.check_git_config_programs(root)
        experimental.check_secret_files(root)
        experimental.check_notebook_outputs(root)
    if a.experimental and host != "gitlab":
        experimental.check_agent_workflows(root)
        experimental.check_registry_token_workflows(root)
        experimental.check_pr_job_if(root)
        if a.repo:
            experimental.check_osi_licence(a.repo, network)

    if a.standards:
        # Baseline QA-01 asks a public repository: the view reads the answer (#1116).
        render.run_info["private"] = experimental.repository_private(a.repo, network) if host != "gitlab" else None
        experimental.check_committed_executables(root)
        experimental.check_security_response_time(root)
        if host != "gitlab":
            experimental.check_release_provenance(root, archetype, a.repo, network)

    if core.out_format == "json":
        # The verdicts file first: when it cannot be written, the one
        # document printed is the crashed one, not a whole run and then it.
        if a.verdicts:
            Path(a.verdicts).write_text(render.render_verdicts(registry.results), encoding="utf-8")
        render.print_json(registry.results)
    else:
        print(render.render_summary(registry.results))
        if a.verdicts:
            Path(a.verdicts).write_text(render.render_verdicts(registry.results), encoding="utf-8")
    return 1 if any(r["state"] == "fail" for r in registry.results) else 0


def run() -> None:
    try:
        sys.exit(main())
    except web.ForeignRepository as exc:
        if core.out_format == "json":
            render.print_json(registry.results, {"after": registry.results[-1]["id"] if registry.results else None, "error": type(exc).__name__})
        print(f"floor-check: stopped: {exc}. Nothing after it was read.", file=sys.stderr)
        sys.exit(2)
    except Exception as exc:
        if core.out_format == "json":
            # The skill reads a document either way: one that says where the run stopped.
            render.print_json(registry.results, {"after": registry.results[-1]["id"] if registry.results else None, "error": type(exc).__name__})
        if registry.TRACE:
            with open(registry.TRACE, "a", encoding="utf-8") as t:
                t.write(f"crashed {registry.results[-1]['id'] if registry.results else '-'}\n")
        raise
