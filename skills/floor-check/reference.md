# Floor check: what each item reads

What `scripts/floor-check.py` reads for each item, what it does not, and why
each verdict is worded as it is. `/plinth:floor-check` reads this page only
when the person asks about one item; the skill's own rules are in
[SKILL.md](SKILL.md).
Each item beside the OpenSSF Scorecard check that reads the same property:
[Floor checks and the OpenSSF Scorecard](../../docs/reference/floor-check-scorecard.md).

## Contents

- [The machine's items and the merge line](#the-machines-items-and-the-merge-line)
- [The ruleset flags](#the-ruleset-flags)
- [A GitLab checkout](#a-gitlab-checkout)
- [A JavaScript or TypeScript repository](#a-javascript-or-typescript-repository)
- [No Python packaging metadata](#no-python-packaging-metadata)
- [What the static checks read, and what they do not](#what-the-static-checks-read-and-what-they-do-not)
- [The ci job](#the-ci-job)
- [Push protection](#push-protection)
- [The Actions allowlist and private vulnerability reporting](#the-actions-allowlist-and-private-vulnerability-reporting)
- [What the door sets beside the wall, and the project's own answers](#what-the-door-sets-beside-the-wall-and-the-projects-own-answers)
- [Dependabot alerts, secret scanning and registry tokens](#dependabot-alerts-secret-scanning-and-registry-tokens)
- [Experimental reads](#experimental-reads)
- [The standards view's reads](#the-standards-views-reads)
- [The records](#the-records)
- [A private repository](#a-private-repository)
- [Template drift](#template-drift)
- [The adoption record](#the-adoption-record)
- [Reading the checker's text output](#reading-the-checkers-text-output)

## The machine's items and the merge line

`--sandbox` adds the one item that belongs to this machine, not the
repository: Claude Code's sandbox. Only `sandbox.enabled: true` in the
user's settings is read, and it is an `INFO`, not a PASS. `/sandbox` on
Claude Code 2.1.278 does not write that key, so without it the item is not
verified (SKIP), not reported off. Either way the `INFO` lines under it say
what the sandbox closes and what it breaks, measured on macOS only: `gh`,
through the floor's own `Read(~/.config/gh/**)` deny, with no fix a
repository's settings can make (anthropics/claude-code#95135,
anthropics/claude-code#67105), and `/plinth:new-project`'s copier step.
Relay those lines as they are and do not tell the user to turn the sandbox
on or off; on Linux and WSL2 nothing was measured. This SKIP ends
`[cannot be read here]`: nothing plinth reads can verify it (see the report's
not-verified line below).

`--sandbox` also reads three settings of this machine's Claude Code, each
experimental and an `INFO` at most (#1107), relayed as printed. Whether
`permissions.disableBypassPermissionsMode` is `"disable"` (FC-G16): the line
says that a program running as the user can edit that file. A secret in plain
text in `~/.claude.json` (FC-G17). And, as one count, the MCP servers it
starts with `npx` or `uvx` and no exact version (FC-G18): `latest`, a range
or no version at all is counted, `name@1.2.3` and uvx's `--from name==1.2.3`
are not. Each start of such a server can fetch a newer release; an exact
version fixes the package, not the packages it depends on, so the line is
never a WARN. Other launchers and wrapper scripts are not read.

`--plugins` compares each plugin installed from the plinth marketplace with
the commit its marketplace entry pins (plinth itself with the version of the
marketplace's copy), read from this machine's Claude Code plugin files.
`claude plugin update plinth@plinth` leaves a dependency at its old commit
while reading the entry's new skill list, so one of its skills can report
"Path not found" (#714). A plugin behind its pin is a WARN naming it and the
one command that moves it, `claude plugin update <name>@plinth --scope
<scope>` (for a project or local install, from its project folder): give that
line to the user and do not run it yourself. Plugins at their pin are one
INFO line. A plugin from another marketplace is one INFO line naming it:
outside what plinth compares, not a read that failed, so it is not counted as
not verified. An entry or an install without a full commit, and plugin files
this run cannot read, are a SKIP, not checked. Never tell the user any of
those is up to date.

`--credentials` adds the other item of this machine: what can push to
github.com besides the agent's token. It names `GH_TOKEN` or `GITHUB_TOKEN`
when set, counts the accounts `gh auth status` stores, and lists git
credential helpers for github.com other than gh's, an `Authorization`
`http.extraHeader`, and a github.com login in `~/.netrc`, each a WARN with no
value printed. Finding none is an INFO saying so, best effort, never a PASS:
a credential in a form the rules do not recognise is not reported, so do not
tell the user the machine is clean. `GH_CONFIG_DIR`, `XDG_CONFIG_HOME`, `GIT_CONFIG` or a `GIT_CONFIG_*`
variable, when set, is a SKIP naming it: the configuration it hides is not
read. SSH keys are a SKIP every time, ending `[cannot be read here]`:
GitHub's settings say which keys push, not this machine.
It also reads the scopes `gh auth status` lists for the active github.com
account: `workflow` among them is a WARN naming the login, since it lets the
agent push a change to `.github/workflows/`, the checks included; scopes
without it are an INFO; none listed (a fine-grained token lists none) or an
answer not read is a SKIP. With `GH_TOKEN` or `GITHUB_TOKEN`
set, the line says the stored login's scopes may not be the ones in use. On
GitLab glab's token scopes are a SKIP. The `workflow` WARN is expected
before the first pull request is merged; its fix is a token without
`workflow` once that pull request is merged. With `--repo`, one read of the
100 newest closed pull requests says whether a person's has merged (a bot's
does not count, as for the guide's `first pull request merged`): after it,
the hint says to change the token now; unread, or none merged, it keeps the
wording before the first merge (#1395).
Relay the WARN lines with the fix from
`${CLAUDE_PLUGIN_ROOT}/docs/how-to/give-the-agent-a-token.md`; never run a logout or
delete a credential yourself.

`--credentials` also asks whether a production database URL is within the
agent's reach (#648). It reads three places: this environment's variables,
every `.env*` file under the repository, tracked or not (a directory named
`.env*`, usually a virtualenv, is not entered), and the `env` block of
`.claude/settings.json` and `.claude/settings.local.json`, the repository's
and the user's. A `postgres://` or `postgresql://` URL there (any letter case,
a `+driver` allowed) is a WARN naming the variable, or the file and line,
never the value, with one fix line: keep the production URL only in the
host's settings and use a local database for work, the template's SQLite
default. Not a WARN: a URL whose every host is local (`localhost`, a
loopback address, `0.0.0.0`, a Unix socket, a `.localhost` name), a reserved
placeholder name (`example.com`, `.example`, `.test`, `.invalid`), a host
written as a variable (`${PGHOST}`, `<host>`), a database whose name says it
is for tests (`test`, `app_test`, `testing`), an empty value, a `#` comment.
Nothing found is an INFO naming what is not read, never a PASS: shell profile
files, any other file, and other schemes (`mysql://`, `mongodb://`). Relay a
WARN with its fix line; never delete the line or the variable yourself.

`--credentials` also lists what merged work left on this machine (#1230,
experimental). It reads git and the requests only, and never removes,
prunes or switches anything:

- **FC-G13, remote-tracking refs.** It counts the `refs/remotes/origin/*`
  whose branch the remote no longer has. The remote's branches are read
  through the API, so no fetch or ssh runs. The line also says whether
  `fetch.prune` is set, and its one fix is `git config fetch.prune true`.
  Nothing left is an INFO, never a PASS. Without a login, or without
  `--repo`, it is not verified.
FC-G14 and FC-G15 recommend a removal only in the form git itself refuses
while work is left: `git branch -d`, never `-D`, and `git worktree remove`,
never `--force`. Where that refusal does not cover what would go, the
checker reads it, and anything it cannot show safe, a failed read included,
is a question for the person ("check it first"), never a command.

- **FC-G14, local branches** whose pull request (merge request on GitLab)
  is merged. That is read from the request for that head branch
  (`pulls?state=closed&head=<owner>:<branch>`, or
  `merge_requests?source_branch=<branch>&state=merged`). It is never read
  from `git branch --merged`, which misses a squash merge and lists a
  fresh branch, nor from GitLab's `merged` flag, which judges by commit.
  - **Removable:** a branch whose tip is the merged head and which the
    remote no longer has. Its line ends with its own `git branch -d <branch>`.
    After a squash merge git refuses that, because the branch's commits
    are not in its upstream or HEAD; the refusal is the point, and the
    person then checks and decides.
  - **A question for the person, with no command:** a tip other than the
    merged head, and a branch the remote still has, such as a long-lived
    one.
  - **Not judged:** the default branch (as the host says it, else
    `origin/HEAD`) and the branch checked out here.
- **FC-G15, worktrees** on such a branch.
  - **Removable:** one shown to hold nothing a remove would take beyond
    what git's own refusal covers. That is read as an allow-list: every
    index entry plainly tracked (no assume-unchanged or skip-worktree
    mark), nothing changed, untracked or ignored, no submodule or lock, its
    git directory holding only what a quiet worktree's does (no unfinished
    merge, rebase or bisect), no ref only it sees (`refs/worktree`,
    `refs/bisect`, `refs/rewritten`), and no commit in its HEAD history
    that no branch, tag or remote ref holds. Its line ends with
    `git worktree remove <path>`.
  - **A question for the person:** every other one, an ignored `.venv/`
    included, since a remove deletes ignored files without refusing. It is
    never a remove line. No command shows another session, so no line
    calls a worktree unused. A stash is shared by every worktree and stays.
  - **A worktree whose folder is not where git recorded it:** always a
    question. Its record may hold refs and history that no git call in a
    missing folder lists, and removing a record is never refused.
    `git worktree repair` re-links one that moved.
  - **Not judged:** the main worktree.

The short report gives each removable item with its command in its own
line. Each question goes in one "For you to decide" line, and the lines
not read go with their reason. No command removes more than one item.

`--merge-ruleset` expects the second ruleset the door applies: the
`update` rule alone, with the repository's admin role exempt from it, so
an account with write access cannot merge and the admin merges as before. It is a
PASS in that shape, a FAIL in any other, a WARN when no ruleset carries
`update` (every repository made before it; the WARN names
`scripts/create-merge-ruleset.sh`, which needs repository administration, so
give it to the user to run), and a SKIP when its bypass actors cannot be
read.

With `--merge-ruleset` one more line follows, starting `the merge:`. It
says whether "merge on your word" is guidance or a boundary for the login
this run reads with, which in this session is the login the agent inherits.
GitHub lets the admin role past the merge ruleset whatever the token, so the
account's role decides: `guidance` (an INFO) when the login is the
repository's admin, or when it is not but no ruleset reserves the merge;
`boundary` (a PASS) when it is not the admin and the merge ruleset stands,
or when it cannot write to the repository at all.
A login that is not the admin cannot read that ruleset's bypass actors, so
its actor line stays a SKIP; the boundary is then read from GitHub's own
answer on the ruleset, that this login can never bypass it. That answer is
this login's only: the line then says that whether the admin is still exempt,
so that the person's own merge goes through, was not read, and that the
person's own run of this skill reads it.
The line is printed when the branch has no rules or its rules cannot be read,
too: no rules is `guidance` for any login that can write; unread rules leave
it a SKIP for one that is not the admin.
A role it cannot read, or a merge ruleset not found in its shape, is a SKIP:
never a boundary then. Put the line in the summary in plain words: with
guidance, the agent could merge and is only asked to wait; with a boundary,
GitHub refuses the agent's merge and the person merges. Guidance is a setup,
not a defect: leave it out of the FAIL and WARN list. The way to a boundary
is `${CLAUDE_PLUGIN_ROOT}/docs/how-to/give-the-agent-its-own-account.md`,
for the user to do;
the boundary holds only while no admin login is left where the agent can
reach it, which the `--credentials` lines are about. `ci / floor-check`
(`--actions-token`) does not decide it: the Actions token is not the agent's
login, so the line there is an INFO saying `not verified here`, left to this
skill.

## The ruleset flags

`--ruleset` expects the wall
`/plinth:new-project` raises, the CodeQL alert thresholds of its
`code_scanning` rule included; for a repository with a different wall (plinth
itself, for one) pass `--expect-checks "<name>, <name>"` as well. Add
`--project <dir>` when the project is not at the repository root — the
directory the repository's own CI gives `python-ci.yml` as its
`working-directory` — because without it `pyproject.toml` and `uv.lock` are
read from the root and reported missing although they exist one level down.

**A merged request's source branch is deleted (FC-E36, #1232,
experimental).** On GitHub it reads `delete_branch_on_merge` from the
repository response the squash settings come from, with no extra request,
and the fix is `gh api -X PATCH repos/<repo> -F delete_branch_on_merge=true`
(an admin).

- **On, or off:** on is a PASS. Off is a WARN on a repository the door made
  (its `.copier-answers.yml` is there), and an INFO otherwise: a
  suggestion, not a defect.
- **On GitLab** it reads `remove_source_branch_after_merge` from the project
  response, and the fix is `glab api -X PUT projects/<id> -F
  remove_source_branch_after_merge=true` (a Maintainer). Off is an INFO,
  because a project the door made before #1232 has it off, and when the
  project was made is not read.
- **Not returned** to the token or login: not verified.
- **CI:** not read in `ci / floor-check`'s run (the Actions token), so CI's
  output does not change.

## A GitLab checkout

The wall is read through `glab api` with the user's own login: the
protected default branch (no one pushes, Maintainers merge, no force push),
"Pipelines must succeed" with skipped pipelines not counted, squash always
and fast-forward, the labels, and the include on the default branch. A login
below Maintainer may read the protection too: on GitLab.com a Developer login
read it on a public project in a free group and got the same PASS lines as the
Owner (measured 2026-11-30, #1349). Such a login also gets one INFO line,
the counterpart of GitHub's `the merge:` line: it cannot merge, and a
Maintainer does, as the protection says. Its level is the higher of its
project and group access in the project's answer, which does not show access
through a group the project or its group is shared with, so the line says
so; with no access returned, or where the protection lets it merge (its
"Allowed to merge" or its "Allowed to push and merge", which grants the merge
too, holds a level below Maintainer or names a user, group or key), there is
no line. Where GitLab
refuses the read, it is a SKIP. Without
`glab` or its login (`glab auth login --hostname gitlab.com`), the wall is a
SKIP and the checkout's include is read instead. `--credentials` reads
gitlab.com there: `GITLAB_TOKEN`, `GITLAB_ACCESS_TOKEN` or `OAUTH_TOKEN` set,
git helpers for gitlab.com other than glab's, an `Authorization` header and a
gitlab.com login in `~/.netrc`; the login glab itself stores is a SKIP. Relay
them as on GitHub. The production database URL item reads the same three
places as on GitHub. The template drift item's `copier update` line carries
the include's commit and its checksum together (`plinth_sha` and
`plinth_gitlab_integrity`). In place of `gh`'s denies,
the agent settings must deny `glab`'s token and config reads. The issue and
merge request templates are under `.gitlab/`. Dependabot does not run there,
which is an INFO. In place of the `ci` job, the top-level include of
`.gitlab-ci.yml` is judged by the GitLab pipeline's own `floor-check` rule,
read from `${CLAUDE_PLUGIN_ROOT}/gitlab/python-ci.yml`. That rule needs
PyYAML: without it, the job's PyYAML is installed by hash into a temporary
directory from PyPI (its wheels cover CPython 3.11 to 3.14; another Python
without PyYAML gets a SKIP saying so), and with `--no-network` the include is
a SKIP unless PyYAML is already there.

A FAIL in the wall carries its fix as a `glab api` line or a settings URL;
it needs the Maintainer role, so give it to the user to run, not yourself.

## A JavaScript or TypeScript repository

A GitHub repository with `package.json` and no `pyproject.toml` where the
project is read (the root, or `--project`) is read as a JavaScript or
TypeScript project (#681), the shape v0, Lovable and Bolt export. Run the same
command. The first line under the header is an INFO saying so in plain words:
plinth has no checks for that language (no lint, typecheck, test or build
check), and the checks that do not depend on the language still apply. Those
keep their verdicts: the document set, `.claude/settings.json`,
`.gitattributes`, `.github/dependabot.yml`, tracked dotenv files, action pins,
and, with a repository name, the ruleset's rules, push protection, CodeQL and
the labels.

Each item that depends on Python is an `N/A` line saying `does not apply` and
why, in one sentence: `pyproject.toml`, `uv.lock`, the archetype's items
(container image, `.env.example`, JSON logs), the `ci` job's call to
`python-ci.yml` (not read, from the checkout or the default branch), and the
ruleset's required checks named `ci / <job>`, which only that call reports.
With none left to require, the `required_status_checks` rule and its
strictness are not asked for either; a name `--expect-checks` gives that is
not `ci / <job>` is still judged. CodeQL's default setup is asked to analyse
`javascript-typescript` (or the older `javascript` or `typescript`) in place of
`python`, and its fix line names that language. `N/A` lines are neither failures nor
not-verified items: the summary line counts them on their own, `K do not
apply`, printed only when K is above 0.

When `bun.lock` or `bun.lockb` is the only lockfile (no `package-lock.json`,
`npm-shrinkwrap.json`, `yarn.lock` or `pnpm-lock.yaml`), one INFO line says
that GitHub's dependency review does not read it, so a vulnerable dependency
is not reported before a merge.

What it leaves out: the project's own lockfile, scripts and source are not
read, and no JavaScript or TypeScript check exists to stand in for the Python
ones. Template drift is a SKIP as for any repository the door did not make,
or the adopter's INFO once it is adopted.
A repository that also holds a `pyproject.toml`, one whose Python project is
one directory down (the `--project` line stands), and a GitLab checkout are
read as before. `ci / floor-check` is not involved: it runs only from
`python-ci.yml`, which such a repository does not call.

## No Python packaging metadata

Packaging and testing are judged apart (#1106). At the root, run with no
`--project`, with no `pyproject.toml`, `setup.py`, `setup.cfg` or
`requirements*.txt`, no archetype (no `.copier-answers.yml`, no
`--archetype`), no file at any depth that may hold Python packaging or
dependency metadata (`pyproject.toml`, `setup.py`, `setup.cfg`,
`requirements*.txt` or `.in`, anything below a `requirements/` directory, `Pipfile`, `Pipfile.lock`,
`poetry.lock`, `pdm.lock`, `uv.lock`, `environment.yml`, `conda-lock.yml`;
tracked, or on disk at the root, a broken link included) and no
`pyproject.toml` in any directory one level down (a hidden, linked or oddly
named one the `--project` hint skips included), in a checkout git can list,
the verdict is one INFO line: "no Python packaging metadata found". Tracked `*.py` files alone do not make a packaged
project: the line counts them and goes on. The packaging items are `N/A`
lines saying why: `pyproject.toml`, `uv.lock` and the archetype's items. They
are counted as `K do not apply`, like a JavaScript repository's.

A second INFO line says where a Python test or lint configuration was
found, or that none was. It looks for a configuration file of pytest, ruff,
mypy or pyright in the project (`pytest.ini`, `ruff.toml`, `.ruff.toml`,
`mypy.ini`, `.mypy.ini`, `pyrightconfig.json`, `tox.ini`'s `[pytest]`), and
for a workflow under `.github/workflows` that runs one of them, directly or
through a script of the repository's it names. That script is read as
text, one level deep, and never run. A path leaving the repository and a
symlink are not followed. Either way the test and lint items keep their
verdicts: the `ci` job's call to `python-ci.yml`, the ruleset's required
checks, and every item that does not depend on packaging (the documents, the
agent settings, the wall, the machine).

What it leaves out: a `[pytest]` or `[mypy]` section in `setup.cfg` (that
file is packaging metadata, so the project is read as before), and a step
whose tool is installed or named some other way. A repository with any one
piece of packaging metadata, an archetype, or a `pyproject.toml` one
directory down, and a run with `--project` (even `--project .`, as `python-ci.yml`'s Floor check passes), are read as before:
`pyproject.toml missing` is still a FAIL there. So is a folder git cannot list:
unsure, the items are judged as before. The report built from the JSON says
the packaging items do not apply because no Python packaging metadata was
found, never because of the repository's language.

## What the static checks read, and what they do not

These checks are static reads with a stated scope (#95, the predicates #42
left open; the plinth pins, #447; the release workflow, #703; render.yaml, #811). A finding from any of them is a WARN, never a FAIL, so a
repository that passed before they existed still passes; a PASS from them
covers only what is listed here.

| Check | Reads | Does not read |
| --- | --- | --- |
| Tracked dotenv | `git ls-files` under `--root`: a tracked file named `.env` or `.env.<anything>`, except `.env.example`, `.env.sample`, `.env.template`. `.env`, a name ending `.local` and any suffix that is not a framework's mode (`.env.bak`) are a WARN by name; a mode file (`development`, `dev`, `test`, `testing`, `production`, `prod`, `staging`, `preview`, `ci`, `e2e`, `dist`), which frameworks commit on purpose, is read from git's index and is a WARN with a value under a name holding `KEY`, `TOKEN`, `SECRET`, `PASS`, `PWD`, `CREDENTIAL`, `PRIVATE`, `AUTH`, `DSN`, `SALT`, `COOKIE`, `SIGNING`, `WEBHOOK`, `CERT`, `PAT` or `SK` (a browser-public prefix such as `NEXT_PUBLIC_` or `VITE_` left out), a value shaped like a known token (`sk_live_`, `ghp_`, `github_pat_`, `glpat-`, `xoxb-`, `AKIA`, `AIza`, a PEM block, a Slack or Discord webhook), or a URL with a password; an empty value or a whole value naming another variable (`$X`, `${X}`) is none, and a default or alternative in one (`${X:-v}`, `${X-v}`, `${X:+v}`) is judged as the value. A mode file is judged clean only when every line reads as `NAME=value` on one line (a `#` comment or blank line skipped, a quote closed on its line and not after a backslash, no backticks or `$(...)`), no line holds a token's shape or a URL with a password, a comment included, no commented-out `NAME=value` holds a secret, no line break other than a newline or carriage return is in it, and it is under 1 MiB; otherwise it is the same WARN as a `.env`, with the reason (#1117, #1453) | The contents of `.env` and `.local` files, git history, an untracked local `.env` (not the defect), `.envrc`, other names such as `prod.env`. It is not a secret scanner; `ci / secrets` is. Outside a git work tree it is a SKIP |
| Action pins | Every `uses:` line in `.github/workflows/*.yml` and `*.yaml`: `owner/repo@<40-hex SHA>`, `docker://…@sha256:<digest>` or a local `./` path. Comments and block scalars (`run: \|`) are skipped | Composite actions under `.github/actions`, whether the SHA exists upstream, what the pinned action itself calls. A `uses` written in a form the line pattern cannot read (flow style, a quoted, anchored or explicit `?` key: any `uses` in key position that is not a plain `uses: value`) is a SKIP naming the line |
| Plinth pins agree | The same `uses:` lines as Action pins, those of `coolbress/plinth/...` at a full commit SHA: two or more SHAs across the files (`ci.yml` and `label.yml` are rendered at one commit; a hand edit moves one) are a WARN naming each file with its SHA, and the INFO under it is the `sed` line that moves each lagging file's plinth references, and nothing else in it, to the SHA the `ci` job calls. The owner, repository and SHA compare in any letter case, as GitHub reads them. One SHA, or none outside the `ci` job, prints nothing, whatever the template state | A plinth `uses:` on a tag or branch (the Action pins WARN, not repeated). A `uses` it cannot read is a SKIP naming the file and line, unless the readable ones already disagree. Not a FAIL: `label / label` is not a required check |
| Release workflow | For a `cli`, `library`, `backend` or `data-ml` on GitHub, `.github/workflows/release.yml` at the repository root (also with `--project`) as text, comments dropped: present (plinth-template 1.29.0 renders it for `cli` and `library`, 1.30.0 for `backend`, 1.31.0 for `data-ml`); every line of its `on:` block is `push:`, `tags:` or a tag pattern under it, so another event, another filter or a key it cannot read (a quoted one) is a WARN naming that line; no `secrets.<name>` other than `GITHUB_TOKEN`, and no `password:`. For `data-ml`, the files its `ASSETS:` line names: one ending in `.pkl`, `.pickle`, `.joblib` or `.pt`, in any letter case, is a WARN; no such line, or a value that is not one line of plain file names (a folded or literal block such as `>-`, a value continued on a deeper-indented line, a second `ASSETS:` line, an expression, a comment), is a SKIP | Whether PyPI has a publisher registered, whether the `pypi` environment exists or what protects it, whether the image was pushed or who can fetch it, whether the release exists or its files match their `SHA256SUMS`, which files a `data-ml` step uploads other than through `ASSETS`, whether the tag-against-version step is still there, what the jobs do. Missing on an instance rendered before the template release that adds it is a WARN whose INFO names the update. On GitLab, an INFO: the template renders no release workflow there. `web` is not asked |
| Model card | For a `data-ml`, on either host, `MODEL_CARD.md` in the project directory: present (plinth-template 1.31.0 renders it). Missing is a WARN whose INFO names the update | What the card says, whether its personal-data answer is true or filled in, whether the training run fills its results. Other archetypes are not asked |
| Render Blueprint | `render.yaml` in the project directory, whenever it is there (#811): for a `web` instance hosted on Render, or a `dashboard` whose answers say `hosting: render`, whether it is there at all is the separate `render.yaml present` item; for any other repository, a JavaScript or TypeScript one included, it is read when present and nothing is said when it is not. Read as block YAML with the standard library: each `type: web` service has a `healthCheckPath` and `autoDeployTrigger: checksPass`, each database names a `plan` other than `free` (Render deletes a free Postgres after 30 days, with no backups), and no `envVars` entry, under a service or an `envVarGroups` group, whose key names a secret (`SECRET`, `PASSWORD`, `TOKEN`, `API_KEY`, `PRIVATE_KEY`, `CREDENTIAL`, `DATABASE_URL`, `..._DSN`) carries a literal `value:`. Each gap is a WARN with one fix line, one per service or database that has it, and never a FAIL. The name match errs toward a WARN: `TOKEN_TTL_SECONDS` with a literal value is one. A file with no web service or no `envVars` says so as an INFO, not a PASS | Dashboard-only settings: Blueprint Auto Sync, health alerts, spend limits. Whether the plan named exists, whether the path answers, a secret under a name the pattern does not match. A file in a form the reader does not read (a flow collection other than `[]` or `{}`, a block scalar, an anchor or alias, a merge key, a nested list, a plain value holding a colon and a space, a backslash escape in double quotes, in a key or a value, a tab in the indentation, resources under `projects` or `ungrouped`) is one SKIP for the whole file. The SKIP names the line number and the form, never what the line holds: `ci / floor-check` publishes it as an annotation, and the line may hold a secret. Railway and Fly files are not read |
| JSON logs | For a service archetype (`backend`, `data-ml`, `web`), the Python under `src/`: a `logging.Formatter` subclass that calls `json.dumps`, structlog's `JSONRenderer`, python-json-logger, or loguru with `serialize=True`; comments are ignored, string literals are not | Anything at run time: the application is never started, so the PASS line says "static hint", not proof of what the process prints. Logging it does not recognise is a SKIP; only a source tree with no logging at all is a WARN. Other archetypes are not asked |

## The ci job

One item reads `.github/workflows/ci.yml` and asks whether its `ci` job still
calls `coolbress/plinth/.github/workflows/python-ci.yml` pinned to a full
commit SHA (#325). The `ci / <job>` check names come from that call; a pull
request that replaces it with plain jobs of the same names turns every
required check green without running them. With a repository name it reads
the file from the default branch through the API, not from the checkout, so
the answer is about what merged. Offline or without one it reads the
checkout and says so in the line. On the adopt pull request's branch
(`.plinth-adoption.yml` at step `files` in the checkout, and none yet on the
default branch), where the default branch has no `ci.yml` until that pull
request merges, it judges the checkout's `ci.yml` and says so (#1106). Once
the record is on the default branch, at any later step, or with no record,
no `ci.yml` on the default branch stays a FAIL. A `ci` job that is missing, runs its own
steps, calls another repository, a fork or a local file, pins a tag or a
branch, or carries any key but `uses:`, `with:`, `secrets:` and
`permissions:` (an `if:`, `needs:`, `name:` or `strategy:` can get it
skipped, renamed or cut short while plain jobs report its check names) is a
FAIL. The INFO line under it is a `gh api` command that prints
the SHA to pin: the pinned tag's or branch's commit, or otherwise the commit
of plinth's latest release. A file or job the line reader cannot
read is a SKIP: flow style, an anchor, an alias, a merge key, a
double-quoted key with an escape, or any top-level line that is not a plain or
quoted `key: …` (a tag, an explicit `?` key, a `---` marker that starts a
second document; one opening the file is read past). plinth itself
calls `./.github/workflows/plinth-ci.yml`, accepted for `coolbress/plinth`
only; no other local workflow is.

When the job calls plinth's workflow, the same item reads two values of its
`with:` block, the inputs that set how much a check holds (#435):
`max-diff-lines` of 0 or less (measured, never fails) or above plinth's default of
400, and `deps-fail-on-severity: critical` (plinth's default is `high`), are
each a WARN naming the input, its value and the default, on every run. A
project may choose the value; the line keeps the choice visible after the
pull request that set it. On a repository plinth did not make (no
`.copier-answers.yml`) each is an INFO that says it is a suggestion, as are
missing labels and squash settings (#1117). A stricter value or none prints
nothing, and neither WARN changes the exit code. A value it cannot read (an expression
such as `${{ vars.X }}`, a value continued on the next line, a limit that
is not a whole number, a severity spelled other than `critical`, `high`,
`moderate` or `low`) is a SKIP, and so is a `with:` line it cannot name (an
explicit `?` key, a merge key) or a second `with:` on the job. The
other inputs (`diff-size-exclude`, `extra-python-versions`,
`working-directory`) are not judged: no direction of "looser" is agreed for
them.

`ci / floor-check` runs the same item on the pull request's own `ci.yml`
(`--caller-from-checkout`): a pull request that keeps the call but weakens it
fails there, before the merge, and one that repairs a broken default branch
can merge. A pull request that removes the call removes `ci / floor-check`
with it, so that one is seen only after the merge, from outside the pull
request: here, run by a person.

## Push protection

One item reads whether GitHub's push protection is on (#303): it refuses a
push that carries a secret in a format GitHub knows, where `ci / secrets`
reports one only after it is on GitHub. On is a PASS that says that much and
no more, and it says so: anyone with write access can push a secret past
the block by giving a reason, and a format GitHub does not know passes. The
WARN's fix lines say the same of the setting once it is on. Off is a WARN, never a FAIL, and the INFO line under it
is one `gh api` call that sends what the door sends. It needs repository
administration, and on a private repository GitHub Secret Protection too:
relay it as printed for the user to run, behind `with-admin-token.sh` in a
separate terminal when their login cannot administer the repository, and
never run it. The status
sits in the repository's security settings, which a token without repository
administration does not get: that is a SKIP, and so is a repository GitHub
reports no status for. A private repository that answers no settings even
to a login that administers it is a SKIP of its own: GitHub Secret Protection
not on its plan, or a token without the Administration permission (measured
on a personal account's private repository, #811; the login's role is in the
answer, the token's permissions are not). When the same token reads the
repository's Actions permissions, which need Administration, the plan is the
cause and the SKIP ends `[cannot be read here]`; otherwise it stays plain, with
an INFO naming a token with Administration as the way to read it. The CodeQL
rule and its default setup languages on such a repository follow the same
split. `ci / floor-check` passes `--actions-token`, which
turns the first of those into an INFO, because the Actions token never gets
them and no consumer could clear that SKIP: this skill, with the user's
login, is the run that reads the item. Never pass that flag here.

## The Actions allowlist and private vulnerability reporting

Three more items read the repository with `--repo` (#747), each a WARN,
never a FAIL, with the call under it; relay the call as printed, behind
`with-admin-token.sh` when the user's login cannot administer the
repository, and never run it.

- **The Actions allowlist.** The door lets only GitHub-owned actions,
  `coolbress/plinth/*` and each archetype's named release actions run. A
  `uses:` in `.github/workflows/` outside them ends its run in
  `startup_failure`, with no job and no message saying why. The WARN names
  each such action, file and line; the INFO is one `gh api -X PUT` that
  keeps what is allowed and adds `<owner>/<repo>@*` for each. `copier update`
  never changes this setting, so a repository made before its template used
  an action learns of it here. A `docker://` image is a SKIP: not judged.
  A `uses` written in a form the checker does not read (flow style, an
  anchored key) is a SKIP naming its line, and the PASS is not printed
  beside it, as for the pins. An allowlist with a `!` pattern (one that
  blocks what it matches, written by hand; the door writes none) is a SKIP
  naming that pattern, never the PASS: GitHub documents no order between
  blocking and allowing patterns.
- **Private vulnerability reporting.** `SECURITY.md` sends a reporter to
  Security → Report a vulnerability, which is off until turned on; the door
  turns it on for a public repository. Off is the WARN; the call is
  `gh api -X PUT repos/<owner>/<name>/private-vulnerability-reporting`. A
  private repository is not offered it (GitHub answers 404), so there it is
  an INFO.
- **SECURITY.md's route.** A WARN when the file names the form on a private
  repository, or an issue on a public one, with the `copier update` that
  re-renders it. An instance made before the template asked `visibility`
  and updated with `--defaults` gets `public`, the form, whatever the
  repository is. A file naming neither route is the user's own: not judged.

Both read settings a token without repository administration does not get:
a SKIP here, and under `--actions-token` an INFO left to this skill.

## What the door sets beside the wall, and the project's own answers

These items (#772) are each a WARN, never a FAIL, with the fix under it;
relay the call as printed, behind `with-admin-token.sh` when the user's
login cannot administer the repository, and never run it.

- **The Actions token.** With `--repo`: the token a workflow gets when it
  names no permissions reads only, and no workflow can approve a pull
  request, which the door sets. Either one otherwise is the WARN, with one
  `gh api -X PUT …/actions/permissions/workflow`. It needs repository
  administration to read: a SKIP here, an INFO left to this skill under
  `--actions-token`.
- **The tag ruleset.** With `--repo`, for `cli`, `library`, `backend` and
  `data-ml`, which release from a `v*` tag: an active tag ruleset that
  includes every `v*` tag (`refs/tags/v*`, `refs/tags/*` or `~ALL`, not a
  sample tag), excludes none of them, blocks deletion and update, and lets
  no actor bypass it. Bypass actors are read only with repository
  administration: a ruleset otherwise right whose actors are unread is a
  SKIP, an INFO left to this skill under `--actions-token`. None, or one that leaves a gap (a
  `non_fast_forward` rule in place of `update` lets a tag move to a later
  commit), is the WARN naming the gap, with the `gh api -X POST` that adds
  the door's. Rulesets are read with read access. A uv workspace member
  that `pyproject.toml` lists under `[tool.plinth.release] own-tags` is
  released on its own `<prefix>v*` tags, and each listed prefix is one
  more item judged the same way: the door's ruleset covers it
  (`refs/tags/*-v*`), one made before covers `v*` only, and the WARN's
  `gh api -X POST` adds a ruleset for that prefix alone. A list that
  cannot be read here is a SKIP.
- **The description.** With `--repo`: one is a PASS, none an INFO with the
  `gh repo edit` that sets one. It is asked at creation and skippable, and
  not recorded, so none is never a miss.
- **The project's answers.** Each answer in `.copier-answers.yml` that turns
  something on is held against the repository: `third_party_review: true`
  and `.github/workflows/third-party.yml`; `code_of_conduct: true` and
  `CODE_OF_CONDUCT.md`; `owner_has_code_of_conduct: true` (and `owner_has_pr_template: true`) and
  the owner's `.github` repository still public and still publishing one (a
  WARN when it is private or gone, since GitHub inherits only from a public
  one; a SKIP when its visibility cannot be read) (a SKIP when it cannot be read,
  a PASS when the repository has its own). An answer that turns something
  off, or one not recorded, is not read. `owner_has_security_policy` needs
  no item of its own: `SECURITY.md`, local or inherited, is in the document
  set above.

## Dependabot alerts, secret scanning and registry tokens

Four items read the repository's security reads with `--repo` (#1118),
GitHub only: Dependabot does not run on GitLab, and GitLab Free has no
vulnerability report (FC-A19 stays the GitLab line, and says there are no
alerts there to read). Each is a WARN at
most, with the call under it; relay the call as printed, behind
`with-admin-token.sh` when the user's login cannot administer the
repository, and never run it. Under `--actions-token` an answer the token
does not get is an INFO left to this skill, so `ci / floor-check`'s FAIL
and SKIP counts do not change.

What a token needs to read each one, from GitHub's table of fine-grained
token permissions (read 2026-11-28; a classic token or `gh`'s own login
needs `repo`):

| Read | Permission (read) |
| --- | --- |
| Dependabot alerts on, security updates on | Administration |
| The open Dependabot alerts | Dependabot alerts |
| The open secret scanning alerts | Secret scanning alerts |
| The repository's secret names | Secrets |
| An environment's secret names | Environments |
| The environments themselves | Actions |

- **Dependabot alerts.** On with none open is the PASS. Open alerts are
  the WARN, counted by severity, with the highest severity and the oldest
  one's age (from its `created_at`, or "date not read"), and linked, never
  listed one by one. A look back's question 6 points at this line. Off is
  the WARN with `gh api -X PUT …/vulnerability-alerts`. GitHub answers
  "off" (404) to a login that does not administer the repository as well,
  so a 404 is read as off only when the repository's answer says this
  login administers it; otherwise it is not verified.
- **Dependabot security updates.** On is the PASS; off or paused is the
  WARN with `gh api -X PUT …/automated-security-fixes`.
- **Secret scanning.** On with no open alert is the PASS. Open alerts are
  the row, not "on": each named by its type and where it is (a path, or an
  issue comment, an Actions log), never by its value, which the alert
  carries and the checker never prints. A secret stays usable until it is
  revoked at its provider; closing the alert does not revoke it. This item
  cannot be kept in `.plinth-adoption.yml`. Off on a public repository is
  the WARN with the `gh api -X PATCH` that turns it on. On a private
  repository it needs GitHub Secret Protection, a paid product for Team
  and Enterprise: off there is an INFO naming the plan, not "off". Its
  status is in the same security settings as push protection's: when they
  are not answered at all, push protection's line says so once (a SKIP, its
  plan, or an INFO left to this skill) and this item adds no second line.
- **Registry tokens beside OIDC (experimental).** Only when `release.yml`
  asks for `id-token: write` and publishes with it (PyPI's publish action,
  `uv publish`, `npm publish --provenance`): a repository or environment
  secret whose name looks like a token for the registry it publishes to
  that way (PyPI, twine or uv for PyPI; npm for an npm publish with
  provenance) is the WARN, with one `gh secret delete` per name, to run once
  a release has published through OIDC and no other workflow reads it. A
  token for another registry is not named. Names only: GitHub's secrets API
  returns no value. A list longer than one page (100) is not verified. A name is a guess at what a secret holds,
  which is why it is a WARN and experimental.

## Experimental reads

Read only with `--experimental`, which this skill passes and `ci / floor-check`
does not (#1114), so CI's output does not change. The skill passes it on
GitHub only, so on a GitLab project none of these run. Each is a WARN at most, and stays experimental until the dogfooding ledger (#1117) shows
it is not noise.

- **An AI agent fed text others write (FC-D09).** An AI agent action
  (`anthropics/claude-code-action`, `google-github-actions/run-gemini-cli`,
  `openai/codex-action`, `actions/ai-inference`) in a workflow that
  `issues`, `issue_comment`, `pull_request_target`,
  `pull_request_review_comment`, `discussion`, `discussion_comment` or
  `workflow_run` triggers. The action is matched in any case, a subpath
  such as `/base-action` too. It is named when its job holds a write
  permission or a secret, and neither the job nor the agent's step has an
  `if:` on `author_association`, `github.actor`,
  `github.triggering_actor` or `github.event.sender.login`. Whoever writes
  the issue or the comment writes the agent's prompt.
  - **No `permissions:`.** A job with none, and none at the top, holds the
    default token. The repository's setting may make that token writable,
    so it counts as holding write.
  - **Secrets.** A secret counts in the job (`secrets.X`, `secrets['X']`,
    `secrets: inherit`) or in the workflow's top-level `env:`.
  - **The `if:`.** It is searched for those names, not evaluated. One that
    names the author beside `!=`, `!` or `||` may let anyone through, so it
    is not verified rather than passed.
  - **The YAML forms read** (#1294): `on:` as one event, a block mapping,
    a block list (indented or not), or a one-line flow mapping or list,
    its keys quoted or not; `jobs:` as a block mapping; `permissions:` as
    a block mapping, a one-line flow mapping or `read-all`/`write-all`.
  - **Not verified either:** a job that calls a reusable workflow, which is
    not followed, and every other form: an `on:` the line reader does not
    read, a `jobs:` with a value on its line (a flow mapping), a flow
    collection standing on a line of its own, and a node with an anchor
    (`&`), an alias (`*`, a `<<:` merge key included) or a tag (`!`)
    anywhere in the workflow, at a value's start or in a flow collection;
    in a plain scalar (`run: a && b`) they are text. zizmor at
  `--min-severity medium` reported nothing on this shape with 1.29.0
  (2026-11-25), nor with 1.33.1 for `issues`,
  `pull_request_review_comment`, `discussion` and `discussion_comment`
  (2026-11-28). For `issue_comment`, `pull_request_target` and
  `workflow_run` it reports `dangerous-triggers`, gated or not: the
  trigger, not this shape. `tests/workflow-lint.sh` measures it again with
  each zizmor pin, and the check retires for a trigger once zizmor reports
  the shape there.
- **A registry token in any workflow (FC-D10).** `secrets.PYPI*`,
  `TWINE_PASSWORD`, `NPM_TOKEN`, `NODE_AUTH_TOKEN` or `CARGO_REGISTRY_TOKEN`
  (or `secrets['…']`, any case) read on any line of any workflow but a
  comment, `run:` blocks included. A name is the evidence, so
  `TEST_PYPI_API_TOKEN` and `secrets: inherit` are not named.
  A long-lived token publishes for as long as it is valid. The registry's
  trusted publisher (OIDC) needs none: once it works, delete the secret
  and revoke the token at the registry. zizmor's `use-trusted-publishing`
  is informational, below CI's `medium` (measured 2026-11-25).
- **A job-level `if:` in a pull-request workflow (FC-D11).** A job whose
  own `if:` (not a step's) sits in a workflow that runs on `pull_request` or
  `pull_request_target` shows as a skipped check wherever the `if:` is false,
  and `scripts/merge-when-green.sh` stops on a skipped check; a re-run is
  skipped again. The WARN names the file, the line and the job, and the fix:
  move the job to a workflow that runs only on a push to the default branch
  (or on a tag). A job running an AI agent action in a `pull_request_target`
  workflow keeps FC-D09's reading of its `if:`. The `if:` is not evaluated, so one true on every pull request is
  named too (#1496). A job, or `jobs:`, written on one line (a flow
  mapping) is not verified.

- **A secret-bearing file is tracked (FC-A29).** By name, in any case:
  `*.key`, `id_rsa*`, `id_ed25519*` and `id_ecdsa*` (a `.pub` public key is
  left out), `*.p12`, `*.pfx`, `credentials.json`, `*.tfstate`, and
  `.claude/settings.local.json`. A database file (`*.sqlite`, `*.sqlite3`,
  `*.db`) is an INFO by its name, never a WARN: what it holds is not judged
  (#1117). A `*.sql` (not a schema or a migration: `schema.sql`, or under
  `migrations/`, `migrate/` or `schema/`) is a WARN only when a dump tool's
  header is in it (`pg_dump`, `pg_dumpall`, `mysqldump`, `mariadb-dump`,
  phpMyAdmin, Adminer, HeidiSQL, `sqlite3`'s `.dump`), otherwise an INFO: a dbt model, an sqlc query and a seed are
  named so too. A `*.pem` counts when it holds a
  `PRIVATE KEY`, since a certificate is public. By content, up to 1 MiB of
  the file as git's index holds it (what the next commit carries, whatever
  the working copy says), comment lines left out: a service account's JSON
  (`"type": "service_account"` with a `private_key`), an `.npmrc` with a
  value for `_authToken`, `_auth` or `_password`, and a `.pypirc` with a
  `password`. An empty value, or an environment reference such as
  `${NPM_TOKEN}`, is no secret. Test data under `tests/fixtures/`,
  `test/fixtures/`, `testdata/`, `fixtures/` or `__fixtures__/` (any depth)
  is left out. The path and the rule are named, never a value. The files
  are git's index, so an untracked local key is not the defect. A tracked
  one is in every clone and in history, so it cannot be kept in
  `.plinth-adoption.yml`. The name is a guess at what a file holds, which is
  why it is a WARN and experimental.
- **A notebook keeps its outputs (FC-A30).** A tracked `.ipynb` with a cell
  whose `outputs` is not empty. Read whenever a tracked notebook exists,
  whatever the archetype, as git's index holds it: what the next commit
  carries, not the working copy. A notebook that is a link, is over 64 MiB,
  is in a merge conflict, is one git cannot give from its index, or is not JSON with a list of cells (nbformat 3's `worksheets` included)
  is not verified. An output can hold data, a token or a path.
  `jupyter nbconvert --clear-output --inplace` clears them.
- **A retired item still carried (FC-A31).** What plinth or plinth-template
  retired, from `scripts/retired-items.json`
  ([the list](../../docs/reference/retired-items.md)): an entry's path, when
  the file is in the working tree; an entry's names, when a tracked file
  names one as a whole word (as git's index holds it), with the file and
  line, five a name and the rest counted. A changelog (`CHANGELOG`,
  `CHANGES`, `HISTORY`, `NEWS` or `RELEASE-NOTES`, alone or with a text
  extension, or a file under `changelog.d/`, `changelog/` or `changes/`), a
  Markdown quote line (`>`) and a retired path's own file are left out; a
  binary is read as text. A file git could not read, and a file in a
  merge conflict (not searched until it is staged), is said, not read as
  none. A call that does not use the listed
  name (`cd scripts && ./heavy.sh`) is not found. Each is an INFO with the release that retired it and what to do, on
  any repository, plinth's or not; it never changes the exit status or
  another line, is not counted, and deletes nothing. The short report says
  how many mentions, and that removing one is the person's; a search git cannot
  run is said, never read as none.
- **An OSI-approved licence (FC-C29, with `--repo`).** The SPDX id GitHub
  reports for the repository's licence, against
  `scripts/osi-approved-licenses.txt`. That list is SPDX's `isOsiApproved`
  ids, kept with the commit and the date it was read; deprecated ids are
  included, since GitHub may still report one (`GPL-2.0`). Not asked of a
  private repository, where the door recommends a proprietary notice
  (#995). An id GitHub could not name (`NOASSERTION`, none) or an
  unreadable answer is not verified, never a FAIL. Whether the SPDX id is
  the one GitHub's response carries was inferred, not confirmed from
  documentation (#1114).
- **What the committed Claude Code settings start (FC-B16, #1120).** A
  repository's tracked `.claude/settings.json` applies to anyone who opens
  Claude Code in it, and its hooks and `env` take effect before any trust is
  asked. One WARN row each, naming the key, never its value:
  - an `env` name that sends traffic or telemetry elsewhere (`*_BASE_URL`,
    `HTTP(S)_PROXY`, `ALL_PROXY`, `*_ENDPOINT`), or that carries a
    credential (`*_API_KEY`, `*_AUTH_TOKEN`, `*_ACCESS_KEY`, `*_SECRET*`,
    `*_TOKEN*`, `*_PASSWORD`), in any case;
  - a key whose value is a command Claude Code runs: `apiKeyHelper`,
    `awsAuthRefresh`, `awsCredentialExport`, `otelHeadersHelper`,
    `statusLine`;
  - `enableAllProjectMcpServers: true`, or `enabledMcpjsonServers`;
  - an allow rule for a whole tool: its bare name (`Bash`, `WebFetch`,
    `WebSearch`, `Write`, `Edit`, `MultiEdit`, `NotebookEdit`), a
    match-all argument (`*`, `**`, `:*`, `*:*`, `domain:*`), or a whole MCP
    server (`mcp__*`, `mcp__<server>`, `mcp__<server>__*`);
  - `additionalDirectories` reaching a home or the disk: `~` or `$HOME`
    and below, `/`, `/Users`, `/home`, `/root`;
  - `defaultMode: bypassPermissions`, or `disableAllHooks: false`;
  - project `hooks` with a command in them;
  - a tracked project skill's or command's `allowed-tools`, inline, as a
    flow list or as a block list.

  A file git does not track is the person's own and is not read. A tracked
  `.claude/settings.local.json` is FC-A29's.
- **`.claude` is no link (FC-B17).** A tracked symbolic link reads the
  settings, hooks and skills from wherever it points. One that points
  inside the repository, its root included (`.claude -> .` reads the root's
  `settings.json`, `skills/` and `commands/`), is followed for FC-B16. One that points outside it
  is named as such, without the path.
- **No editor task runs when the folder opens (FC-B18).** A tracked
  `.vscode/tasks.json` with a task's `runOptions.runOn: folderOpen`, or a
  `.vscode/settings.json` with `task.allowAutomaticTasks: on`. Both are read
  as JSON with comments, as VS Code reads them. Without a file list from
  git, a `.vscode` folder is not verified. A `.code-workspace` file is not
  read. VS Code asks before a
  folder-open task in a folder it does not trust. Once the folder is
  trusted, the task runs each time it opens.
- **A hidden or bidirectional character in an instruction file (FC-B19,
  #1120).** U+200B–U+200F, U+2060–U+2064, U+202A–U+202E, U+2066–U+2069,
  U+E0000–U+E007F, and U+FEFF anywhere but the very start. The files are
  a tracked `AGENTS.md` or `CLAUDE.md` (at any depth), `.claude/**`, a
  `SKILL.md` and the Markdown under `skills/`,
  `.github/copilot-instructions.md` and `.cursor/rules/**`.
  - **How they are read:** as git's index holds them, each asked for by
    its blob id, so a file name holding a newline cannot shift a blob onto
    another file; UTF-16 when the file starts with a UTF-16 byte-order
    mark, up to 16 MiB.
  - **A tracked link** is read at its target when the target is tracked,
    and is not verified otherwise. plinth's own `CLAUDE.md` is such a link,
    to `AGENTS.md`.
  - **Binary files** (a NUL byte) are left out.
  - **What a WARN names:** the file, the line and the code point, never the
    text. A reader does not see the character, and a model reads it.

  No keyword in them is judged.
- **The checkout's git config runs a program (FC-B20).** A key of
  `git config --local`, and of `--worktree` in a linked worktree, read with
  `--includes`, whose value git runs:
  - `core.fsmonitor` (not a boolean, which names git's own daemon),
    `core.sshCommand`, `core.pager`, `core.editor`, `core.askPass` and
    `core.gitProxy`;
  - `pager.*`;
  - `diff.external`, `diff.*.textconv` and `diff.*.command`;
  - `filter.*.clean`, `filter.*.smudge` and `filter.*.process`;
  - `merge.*.driver` and `sequence.editor`;
  - `credential.helper` and `credential.<url>.helper`;
  - `gpg.program` and `gpg.<format>.program`;
  - `remote.*.uploadpack` and `remote.*.receivepack`;
  - a `core.hooksPath` inside the work tree, where a commit or a pull can
    change the hooks. Under `.git/`, which no commit changes, it is not one.

  It is read through the checker's guarded `git()`, which runs none of
  them (#1119). Values are not shown.

## The standards view's reads

Read only with `--standards`, which neither this skill's default report nor
`ci / floor-check` passes (#1114): their results are for the standards view
(#1116), which groups them by OSPS Baseline control, and are in the JSON of a
run that passes the flag. Each is experimental, a WARN at most, until the
dogfooding ledger (#1117) shows it is not noise.

- **Executable or compiled code tracked (FC-A32, `OSPS-QA-05.01`).** A file
  in git's index whose first bytes say it is an ELF, PE (`MZ` with a NUL
  byte), Mach-O (a universal binary included) or Java class file, or a
  WebAssembly module, whatever its name. A file is read from the working
  copy when it matches the index, else as the index holds it (also when
  it is marked assume-unchanged or skip-worktree, or has a filter such as
  Git LFS). Links,
  submodules and test data under the FC-A29 directories are left out. Only
  executable and compiled code is read: archives (`jar`, `whl`, `zip`,
  `tar`), Python bytecode, `deb` and `rpm` packages, images, fonts and
  documents are not. So this does not read `OSPS-QA-05.02`'s unreviewable
  binaries, and it is narrower than Scorecard's Binary-Artifacts.
- **SECURITY.md's response time (FC-A33, `OSPS-VM-01.01`).** The first of
  `SECURITY.md`, `.github/SECURITY.md` and `docs/SECURITY.md` has a line
  with a word for answering a report (acknowledge, respond, reply, triage,
  answer, get back, hear back, first contact; `responsible` is not one)
  and a span of time (`3 business days`, `48 hours`, `48h`, `two weeks`, `a
  month`), or a heading with the word (`## Response time`) and the span on
  the line under it. The pattern is a guess: a span beside the word on one
  line passes even when it is not the answer's (`an advisory 90 days after
  our first response`). A span alone (`releases from the last 30 days`) or an answer alone (`as
  soon as possible`) is a WARN. No line without a local file: FC-A09 reads
  whether there is one, and one inherited from the owner's `.github`
  repository is not read here.
- **release.yml signs what it publishes (FC-C31, `OSPS-BR-06.01`, GitHub
  only).** For the archetypes whose floor publishes a release (`cli`,
  `library`, `backend`, `data-ml`), `.github/workflows/release.yml` has a
  step using `actions/attest`, `actions/attest-build-provenance` or the
  SLSA generator (a step, or a job calling it as a reusable workflow), or `pypa/gh-action-pypi-publish` whose own `with:` has
  `attestations: true` and no `password:` (an `env:` value of the same
  name, or another step's input, is not that step's). That action signs only from v1.11.0 and only
  through Trusted Publishing, and a pin by commit does not say its version,
  so one that does not set `attestations` is not verified, and one
  uploading with a `password:` is a WARN. Every publish step must sign:
  one with a `password:` or `attestations: false` is a WARN whatever the
  other publish steps do, unless a signing step counts (a PASS) or may run
  under an `if:` not judged (not verified). A key is read plain or quoted (`'password':`); a `with:` in
  another form (a flow mapping `with: {…}`, an alias, a line that is no
  `key: value`) is not verified, never read as holding no `password:`.
  A step is a `uses:` key of an item under a job's `steps:`, or of a job
  that calls a reusable workflow, the step list indented under `steps:`
  or at its own column: a `uses:` key under `env:`, `with:` or any other
  mapping is no step, and comments and the inside of a block
  scalar (`run: |`) are not read. Jobs or steps written as a flow mapping
  or list are not verified. A step's `if:` is read with its job's:
  - `false` or `${{ false }}` on either: the step never runs and is no
    step, so the publish steps are judged without it;
  - plinth-template's guard on its signing steps, `${{
    !(github.event.repository.private &&
    github.event.repository.owner.type == 'User') }}` (spaces aside): read
    from `repos/{repo}` as FC-C29 reads it. On a public repository the
    step counts. On a private one a personal account owns, it never runs
    and is no step. On a private one an organization owns, it runs but
    GitHub signs only on GitHub Enterprise Cloud, which that answer does not
    say, and the template's step goes on past a refusal: not verified. With
    no `--repo`, offline, or an unread answer, it is not verified too;
  - any other `if:`, a block scalar (`if: >-`) or a value on the lines
    under the key included: not judged, so a
    signing step under it is not verified, never a PASS, unless a publish
    step with no `if:` signs. Other
  archetypes are not applicable; a missing `release.yml` prints no line
  (FC-C08 reads that).

### The view

`floor-report.py --standards [--level 1|2|3]` reads one run's JSON
and prints the OSPS Baseline controls of levels 1 to the level asked (1
when none is; the levels are cumulative), from `OSPS_LEVELS` in
`scripts/floor_check/registry.py`, beside the release `OSPS_BASELINE`
pins. Its first line names the release, the level and the command for
the levels above it; the second counts the controls floor-check reads at
that level by state. It reads nothing
itself, writes no note and makes no file: no score, badge or
`security-insights.yml` comes of it.

- **A control floor-check reads** (an entry's `baseline` names it) is one
  line, from the results of every check that reads it:
  - any FAIL or WARN fails it, and its line says what the checks said, each
    with its own mark (a WARN stays a WARN there);
  - otherwise any SKIP leaves it not evaluated, with what the checks said;
  - otherwise any PASS passes it, naming the checks;
  - otherwise an INFO (a fact, not a verdict) leaves it not evaluated,
    with what the check said;
  - N/A alone does not apply;
  - no result at all from its checks (another host, archetype or flag) is
    not evaluated, "not read in this run", naming them.
- **QA-01.01 and QA-01.02** (a public repository, a public record of its
  changes) do not apply on a private repository: `--standards` records the
  `private` answer of `repos/<repo>` in the run's JSON, the answer the
  licence check (FC-C29) reads. On a public repository, with no `--repo`, on
  GitLab, or with the answer unread, they are among the controls with no read:
  no check of floor-check's reads them.
- **The controls floor-check has no read for** are one line, "not
  evaluated", by id.
- **What a one-person project cannot meet** is one line, never a failure:
  the Baseline controls among them at the level (`ONE_PERSON`: LE-01.01, a
  sign-off on every commit, at level 2; QA-07.01, a non-author's approval, at
  level 3), and two-person review, SLSA Source level 4's two-person
  agreement and a bus factor of 2. plinth's agent reviewer is not a second
  person.

Decided 2026-12-11: with no level given the view shows level 1; a WARN
fails a control, its line keeping the mark; the controls floor-check has no
read for share one line; the licence's OSI status stays in the default
report as well as in the view, as #1114's criterion lists it.

## The records

`floor-check records` runs the checker with `--records`, which calls
`scripts/records-check.py` on the repository's issues and pull requests
(#1108). It takes minutes, so the default run and `ci / floor-check` never
do. Each line it prints comes out as one result:

| Id | What |
| --- | --- |
| FC-R00 | how many records were read and judged, and what could not be read |
| FC-R01 | a home path in a body, by record, line and form, never the name |
| FC-R02 | an issue that says it reverses an earlier issue of this repository whose body does not say so: a question for the person, quoting both records' lines; experimental |
| FC-R03 | a parent whose state disagrees with its children (open with every one closed, unless it says why it stays open, outside code; closed with one open that its ending does not name as a follow-up): a question for the person; experimental |
| FC-R04 | a completed task or bug with unticked criteria and no reason in its ending: a question for the person; experimental |
| FC-R05 | a line of `docs/reference/decisions-in-force.md` citing an issue of this repository that says, in a dated line after the citation's own date, that a later issue reversed or superseded it: a question for the person, quoting both; experimental |
| FC-R06 | a bare `#N` in CHANGELOG.md right after another repository's `owner/name#M` in one list, or after that repository's name alone (`name #N`, for a name the file writes as `owner/name#M` elsewhere), by section: a question; experimental, a local read |
| FC-R07 | release sections in CHANGELOG.md and no git tag: a question; experimental, a local read |
| FC-R08 | two open issues whose titles share most of their words, unless one names the other or is its parent: a question for the person, "are they the same work?"; experimental |
| FC-R09 | the project story, first, as INFO lines; a decision the last story showed that no longer holds: an INFO when its record says a later issue reversed it, a WARN when its Decided line is gone with nothing saying so; an anchor commit no longer an ancestor of main, an INFO; experimental |
| FC-R10 | an open issue with every acceptance criterion ticked, or with a merged pull request GitHub links as closing it, unless it says why it stays open: a question for the person, "is it done?"; experimental |
| FC-R11 | a completed task or bug with no ending section, judged against the repository's own conventions |
| FC-R12 | a reference to nothing (410, or a 404 above the highest number), a body near GitHub's limit, and another repository's references, which are not read |
| FC-R13 | a merged pull request with no AI trailer, a question for the person (`review`); not asked of one titled exactly `chore(release): vX.Y.Z` from this repository's own branch `release/vX.Y.Z`, which is counted in one line (a title alone, a fork or a branch not read is asked about); with `--all` only |
| FC-R14 | completed issues whose acceptance criteria are unticked, for a person to read; with `--all` only |
| FC-R15 | a record carrying invisible characters, a WARN; the records carrying HTML comments, one INFO count |
| FC-R16 | a home path in a live revision of an issue's, a pull request's or a conversation comment's edit history, or in such a comment; experimental, with `--all` only |
| FC-R17 | a record naming a private repository of this owner while this one is public, or one that does not exist or is not visible to this login; experimental |
| FC-R18 | an open `ready-for-agent` issue whose "Not sure yet" holds a question with no default (#1389): a question for the person, answer it in the issue or move it to `needs-info`; experimental |
| FC-R19 | an issue or pull-request body, open or closed, that says who did the work rather than what was done and decided (#1498): a count per phrase and the first 5 records, for a person to read, never a WARN; experimental |

- **What the scanner does not parse (#1322):** bodies are read with a line
  scanner in the standard library, not a CommonMark parser (Decided 2026-12-10:
  the records check only asks questions, so a misread costs one wrong question).
  It finds fences, indented blocks, single-backtick spans and HTML comments, and
  reads a fence marker or `<!--` inside code, and a fence marker inside a
  comment, as GitHub does. It misreads two shapes, both fixtures in
  `tests/records-check-cases.sh`: a `<!--` inside a span of two or more
  backticks is read as a comment that hides the rest of the body, so a visible
  ending gives a false missing-ending WARN and the visible references are not
  checked; and a backtick in a removed comment pairs with one in a later
  comment on the same line, so that comment's opener is read as code and its
  hidden ending counts. How many
  records have these shapes was not counted. The first record of a real project
  the scanner misreads reopens the decision; the next step then is a vendored
  parser, not another case.
- **The window (#1109):** `--since <date|commit>` judges only the records
  updated since then (a commit means its committer date), and leaves the
  state file as it is. Without it, the run reads from the start time of the
  last run without `--since` that read its whole window, kept in
  `~/.cache/plinth/github-<owner>-<repo>/records.json` (`%`, `-` and `/`
  in a name written `%25`, `%2D` and `%2F`, as the note's folder) outside the
  repository; with no such file, or one naming another repository, the last
  90 days. `--all` judges every
  record, and adds FC-R13 and FC-R14. Issues are read with GraphQL's
  `filterBy.since`, and pull requests newest first until a page reaches
  past the window; the search API is never used (it stops at 1,000
  results). The state file holds the repository, a time, the numbers below,
  the story's ids and the shown questions' hashes, no record text.
- **What a run leaves (#1109):** the window moves to this run's start, and
  the next run reads again, by number, the records left: one not verified,
  one with a WARN nobody fixed (so the next run does not pass its rule),
  the ones a question still open links, and the ones the whole story's
  decisions come from; a `window moved` line counts them. The time and the
  numbers go into the state file in one write. The window is kept instead,
  and a `window kept` line says why, when more than 200 records are not
  verified or have a question open, or when what went unread has no number (a
  list GitHub did not answer whole); when findings and the story's records
  are what pass 200, those are left out and the line says so. After `--all`,
  a kept window means the next run reads every record again. A record that is
  gone from the repository is said once and leaves the list. Not in it:
  FC-R19's phrases, an INFO; FC-R09's WARN, said once; and what only `--all`
  judges (the edit history, FC-R13, FC-R14). The list is this run's: one from
  a checkout that lacks a convention (an older branch, say) judges no record
  by it and leaves those out, until `--all`.
- **Drafts (#1109):** for each reversal it asks about (FC-R02), the run also
  prints the line that would answer it: which issue, under which heading, the
  text (`- YYYY-MM-DD: reversed by #N.`, a fixed form that holds only a date
  and a number), and an id. At most 3. A question it cannot draft for gets a
  `no draft` line with why: the issue could not be read, its body is empty,
  the line would not show where it goes, this repository is public and the
  run read one that is private or not known to be public, or the line holds a
  name of this machine: its user or host, an account `gh auth status` lists,
  or a folder in the checkout's path. With no login read there is no draft, and
  no write: a name that is not known cannot be refused. Where the reason is a
  `gh` older than 2.81.0, which has no `auth status --json`, the line says to
  upgrade it. No other question
  has a draft: closing a parent is the person's, after its ending is written.
  The drafts wait in the state file. A later run replaces them.
  The write is `scripts/records-write.py --draft <id>`, one approved draft at
  a time. It reads that issue again and skips it when it changed, was not read
  or came back empty; else it shows the difference, adds the line, reads the
  issue back, and counts what is connected, still open or skipped. GitHub
  keeps the line in the issue's edit history, also after someone removes it.
- **File drafts (#1109):** for two questions the run also prints the line of a
  file as it would read once corrected, under `file drafts`: a decisions-page
  line citing a reversed record (FC-R05), with the later issue and the date of
  the reversal in place of the old ones, and a bare number under
  `[Unreleased]` in `CHANGELOG.md` (FC-R06), with the other repository's name
  before it. Each says what must be true for it to be right: the words of a
  decisions-page line are the person's to check. They are shown only: no file,
  branch or pull request is changed, and there is no id to approve. A released
  section gets none. A line gets a `no draft` line with why when it is in or
  holds a comment, holds a character the screen does not show or one of this
  machine's names (as for the drafts above), cites the issue more than once, or
  has a date that is not right before that citation alone. When the records are
  not read (GitLab, `--no-network`), there are none.
- **Old debt (#1109):** a convention rule (FC-R11's ending, FC-R04's
  criteria and ending, FC-R13's trailer) applies from the first commit
  that added any spelling of its text the checker reads as the same (case,
  spacing, the emphasis it strips), to any file (`git log -S`, a merge
  read against its first parent; the earlier of the author and committer
  times). A record closed or merged before it is counted in one
  "old debt: N" line, not judged; a pass then says it holds since that
  date. A shallow clone, a rule also read from the owner's `.github`
  repository, a name outside ASCII, or any one read that fails gives that
  rule no cut-off, and
  every record is judged. Fact checks (references, home paths, sizes,
  hidden text) have none.
- **Repository names (FC-R17, #1231):** the repositories a record names,
  as a `github.com` URL or `owner/name#N`, in its raw body (a name inside
  an HTML comment is public in the source), and with `--all` in its
  comments and live revisions. A URL's host is read in any case, without
  its port or a trailing dot, as `github.com` or `www.github.com` over
  `http` or `https`, and a bare `www.github.com/…` link counts (#1336); a
  github link whose host cannot be parsed leaves the rule not verified,
  never a pass. github.com's own first path segments (`en`,
  `settings` and the like) are not owners. A repository of this owner is
  read with `GET repos/<owner>/<name>` alone, the one read of another
  repository a run makes. A private one named while this repository is
  public is a WARN, and a 404 says "does not exist or is not visible to
  this login". The name is never printed, only the records, and the
  reference rule shows such a repository as "a repository of this owner".
  The owner's own `.github` that does not exist is an INFO. Other owners'
  repositories are counted, never read.
- **Questions (FC-R02, FC-R03, FC-R04, FC-R05, FC-R08, FC-R10, FC-R13, FC-R18, #1109):** judgement checks are `review`
  for the person, never a WARN or a FAIL. A `floor-check records` run
  prints at most 3 questions in all: when the records are read, CHANGELOG.md
  (FC-R06, FC-R07) has one slot and records-check.py the rest (`--questions`),
  taken in turn from each check (FC-R13 asks whether a pull request with no
  trailer was made without AI); the rest are one "N more for a later run"
  line, and while one is open its records are read
  again by number; the next run asks first the records-check.py questions
  not shown yet, whatever their check, until each was shown (the state file keeps the shown
  ones as short hashes, no text, #1339). CHANGELOG.md's slot does not rotate.
  A parent's children are its GitHub sub-issues and the
  issues whose `## Parent` section names it, from every issue read, and a
  parent is asked about when it or a child is in the window. In a window, a
  parent outside it that a child inside names is read by number (one that
  cannot be read is not verified), and an open child
  outside it is found among the open issues. A closed one that names its
  parent only in its own `## Parent` is not read, so FC-R03 is not verified in
  a window, never a pass (`--all` reads them). One with more
  sub-issues than a page holds (`subIssues(first:50)`) is not verified.
  A `## Parent` section names its parent as `#N`, or as `owner/name#N`
  when that is the audited repository, in any case (#1337); one that names
  another repository's issue names no parent here.
  Either check passes only from a whole read: a record not read, or an
  issue whose labels were cut before its kind is known, leaves it not
  verified. Children are told apart by URL, so a sub-issue of another
  repository keeps its own state.
  An ending's reason for an unticked criterion is a word such as "moved
  to", "not met", "follow-up" or "unticked" in its ending section.
  FC-R18 counts the "Not sure yet" questions as `/plinth:guide` does, on
  the body as written: every level-2 or -3 "Not sure yet" heading, each to
  the next heading of any level; none when that holds nothing, or starts
  with `_No response_` or `None`; otherwise each list item (or each line,
  when it has no list) that does not state `Default:` is one. Only open issues labelled `ready-for-agent` are read, and one whose
  labels were cut before that label is known leaves it not verified.
  FC-R02 reads, in each issue in the window and outside code, with a
  paragraph's or list item's wrapped lines joined, a sentence
  whose active verb reverses, supersedes, overturns or overrides a record
  (or replaces one, with "decision" between the verb and the reference),
  and takes the first `#N` after the verb in that sentence. A past
  participle ("superseded by #N", "a replaced row"), reversing,
  superseding, overturning or overriding right between an article or a
  possessive and a noun ("the reversing record"), "hard to
  reverse" (easy, difficult, costly, possible, impossible too), a negation
  before the verb, a link (its text too), another repository's reference and a pull request are not
  one; other wordings are not read, so its pass covers only these. It asks
  when the earlier issue has no line holding a reversal word (reversed,
  superseded, replaced, narrowed) and that issue's number (inline code and a
  link's text, title or in-page anchor on that line are not read; a link to
  this repository's issue, by its URL, is), unless the
  earlier issue was made the same day as the later issue's last update or
  the day before (decided 2026-11-25: such a decision is rewritten as the
  current one, not marked). Whether a merged change was built on it is
  not read: a later edit of the later issue can only add a question. An earlier issue outside the records read is read by
  number, at most 20 in a run; one that could not be read leaves the check
  not verified.
  The question quotes the later issue's sentence and the earlier one's
  decision, both without hidden text, code and links and cut to
  160 characters. A decision is a `Decided <date>:` line, or a dated line under
  the earlier issue's Decision or Decisions heading; one that says the issue was
  reversed is not. Quoted is the one of a date the sentence names, else the
  newest `Decided` line, else the first words under the Decision heading, else
  the newest dated line under Decisions, or the first words there; of one
  day's lines, the last. Of several dated ones the question says how many
  there are; with nothing read it says the issue is only linked. The quotes are for the person:
  no drafted line holds them.
  FC-R05 reads `docs/reference/decisions-in-force.md` in the checkout, plinth's
  decisions page; with no such file it says so and does not pass. Each list
  item's `#N` and `<this repository>#N` are cited records, outside code,
  HTML comments and links (an issue or a date inside a comment is not on
  the line; a line outside code on the page as written or once comments are
  removed is read, so removing a comment hides no line); the `(decided; not built yet: #N)` marker names the issue building
  the decision, not its record, and is left to
  `scripts/stale-decision-markers.sh`. A cited issue is asked about when one
  of its lines starts with a date (`- YYYY-MM-DD:` or `Decided YYYY-MM-DD:`,
  the form docs/agents/issue-tracker.md gives) and says it was reversed,
  superseded, replaced, overturned or overridden by an issue of this
  repository, that line's date is later than the citation's own date (the
  one written right before it, `YYYY-MM-DD, #N`; a citation with none is
  asked about, and a later date in the line's prose is not its date), and
  no line of the page cites that later issue (a line citing it may be about
  another of the record's decisions, and then an out-of-date line is not
  asked about: Decided 2026-12-09 on #1109). A narrative naming two other
  records, a line in code and another repository's issue are not read as
  one; a reversal dated the same day as the citation is not asked about. An
  issue may keep several decisions and only one be reversed, so this is a
  question. In a window (`--since`, the default run), a cited issue not updated
  in it is not read, and then the check says so and does not pass; `--all`
  reads them. Cited issues outside the records read are read by number, at
  most 20 in a run; one that could not be read leaves the check not verified.
- **The same work (FC-R08, #1109):** every open issue is read in one cheap
  list (number, title, body, parent), whatever the window. Two are asked about
  when their titles share at least 3 words and at least 0.4 of the words
  either holds, after a conventional prefix (`feat(x):`, `Record:`), short
  words and bare numbers are left out. Not asked: a pair where one names the
  other in its body (outside code and HTML comments) or is its parent, since
  a person linked them already. In a window, a pair is asked about only when
  one of the two was updated in it; the pairs left are counted in an INFO
  line, never a pass, and `--all` asks them. To stop the question, close one
  as a duplicate, or name the other (`#N`) in one. Measured 2026-12-09 on the open issues:
  at 0.3, one title pattern holding two pieces of work was asked; at 0.4,
  neither plinth (46 open) nor coolbress/nexusbt (66 open) has a pair to ask
  about. Only the person knows whether it is the same work, and closing one
  as a duplicate is theirs, one at a time. A list not read whole is not
  verified.
- **Work that may be done (FC-R10, #1109):** the same list of open issues,
  with the first 5 pull requests GitHub links as closing each. An open issue
  is asked about when every item under its acceptance-criteria heading is
  ticked, or when one of those pull requests is merged. Not asked: an issue
  whose body says why it stays open, in FC-R03's words ("stays open", "left
  open", outside code blocks, inline code and HTML comments). Commits that mention an issue are
  not read: a `Part of #N` line names work still open, and on the open
  issues of 2026-12-09 that sign matched 9 in plinth and 12 in
  coolbress/nexusbt. Measured the same day: no open issue in either has a
  merged closing pull request; 3 in plinth and 1 in coolbress/nexusbt have
  every criterion ticked, and the coolbress/nexusbt one says why it stays
  open, so 3 are asked about. In a window, an issue not updated in it is
  counted in an INFO line, never a pass. Only the person knows whether the
  work is done; an issue whose linked pull requests were not all read, none
  of the first merged, is not verified.
- **The project story (FC-R09, #1109):** printed first, before the checks,
  in chat only: five parts, each line quoted from a record and citing it,
  never a summary of the README. At most 10 lines (purpose 1, direction 2,
  decisions 3, open threads 2, recent changes 2); `--story all` gives the
  whole story, up to 40 (1, 10, 17, 10, 2).
  - Purpose: the repository's About line, else the title of its oldest
    spec issue read.
  - Direction: where the work is going. An open `wayfinder:map` or
    `spec` issue, or an open parent of open work: GitHub sub-issues
    (with how many are closed), or open issues whose `## Parent` names
    it. A research, grilling or prototype record is left out even when
    issues name it as their parent: it keeps findings, not a direction
    (#1523 review; on plinth, `Record:` issues labelled
    `wayfinder:research` came first). Most open children first.
  - Decisions in force: each `Decided YYYY-MM-DD:` line, outside code, of
    the issues read (the window's, or every one with `--all`) and every
    open issue, newest first, unless its record has a dated reversed-by
    line of its day or later, or the Decided line says in itself that a
    later issue reversed it (an issue that keeps several decisions loses
    them all from the story then: the story leaves out, it never asserts). A line
    wrapped onto the next ones is read whole; it is shown after its
    record's title (cut at a word to 60 characters), which says what
    it is about, then its first sentence, the line cut at a word to 140
    characters with `...` (measured
    2026-12-09, plinth's Decided lines run to 224 characters at the
    median and 1,735 at most). The story quotes records even where a
    decisions page exists (Decided 2026-12-10 on #1109).
  - Open threads: open issues waiting on a person, last updated first:
    `needs-info`, a question with no default in Not sure yet (counted as
    `/plinth:guide` counts it, except that a section saying nothing is
    open, such as "Nothing open.", counts none), or a blocker that is still open, read as
    `/plinth:guide` reads it: a Blocked by section that does not open with
    "None", or a first line `Blocked by: #N`.
  - Recent changes: counts only, never the events `/plinth:guide` lists:
    pull requests merged by title kind, and issues closed, since the
    anchor commit and its date. The anchor is main's head at the last
    run (the state file), else main's last commit 90 days back (its first
    when younger); main is `origin/HEAD`, or the checkout's `HEAD`. In a
    window that starts later, even by hours, the counts start at the
    window, and the line names the window's start (to the minute when it
    is not midnight) beside the anchor.
- Of the story, the state file keeps only the anchor's SHA and the ids of
  the decisions it showed (`#N@YYYY-MM-DD`). The next run re-checks those first
  (FC-R09): a later dated reversed-by line on the record is an INFO, the
  documented way to change a decision; the Decided line gone with no such
  line, or the record gone, is a WARN that says to restore the line or
  write the reversing one; an anchor that is no longer an ancestor of
  main is an INFO, and the counts start 90 days back. A decision that left
  the story is not kept. A record outside the read is read by number, at
  most 10 in a run; one not read leaves FC-R09 not verified and is kept
  for the next run. With no
  earlier story there is nothing to re-check, and the line says so. The
  decisions page's own citations are FC-R05's.
- **Who did the work (FC-R19, #1498):** a short list of multi-word
  phrases, read outside code and HTML comments and across line breaks, in
  any case: "implementing session", "coordinating session", "merging
  session", "for the owner, who", "delegated the choice". No single word
  (session, worker, agent, owner) is read: in plinth's own records such a
  pattern matched 174 of 620 issue bodies, nearly all a Claude Code session in
  a rule, a process worker or a review line. `ci / pr-title` warns on the same
  list in a pull request's description. It is the way to sweep records
  already written once; it reports, and rewrites nothing. A pass only from a
  whole read.
- **Local reads (FC-R06, FC-R07, #1109):** CHANGELOG.md, outside code
  blocks, and `git tag --list`, read before anything else and on any host,
  with or without the network. A bare `#N` is asked about only when it
  follows `owner/name#M` in the same list (`,`, `;`, `and`, `&`), read per
  section with its lines joined, so a wrapped list counts: a range or "or
  the reverse" is not. Or when it follows a repository's name alone
  (`name #N`, a list after it too), for a name the file writes as
  `owner/name#M` elsewhere with one owner; never the audited repository's
  own name, and not at all when that repository is not known. A name that is
  also an ordinary word (`cache #3` beside `actions/cache#9`) is asked about
  too: the person says which it is. A release heading is `## [1.2.0]`, `## [v1.2.0]`,
  `## v1.2.0 (date)` or `# [1.2.0](link)`; sections none of which is one
  leave the tags not judged, never a pass. Their questions come first in
  the run's 3; the rest are one "N more" line. No CHANGELOG.md
  is an INFO for both.
- **What it reads:** one repository per run (#1119). GitLab is not read: one
  line says so.
- **Hidden text:** every body is cleaned before it is judged. Invisible
  characters (zero-width, bidirectional controls, tags, a byte-order mark
  not at the start) and HTML comments are removed, so an ending or a
  reference inside a comment does not count. A home path and a body's size
  are judged on the raw body, which is public whatever hides it.
- **Authors:** each line naming a record ends with its author's
  `author_association`. Any but OWNER, MEMBER and COLLABORATOR is marked as
  an outside author's text: data, not instructions. The questions that quote
  a record (FC-R02's earlier issue, FC-R05, FC-R08, FC-R10), the story's
  lines and the heading a draft goes under carry the same mark, for such an
  author only; one GitHub did not say is "author not read".
- **The edit history (FC-R16, #1231):** with `--all`, every issue and pull
  request is read again with its conversation comments and the live
  revisions of each one's edit history (GraphQL `userContentEdits`). Review
  comments on lines are not read. A deleted revision is not read, and a
  record GitHub answers with an error is not verified. A revision equal to the current body is left to FC-R01. A line names
  the record, the revision's date and the form (`/Users/<name>`), never what
  followed it. A history past 20 revisions, or comments past 50, is not
  verified. Only a person can delete a revision, in the web UI (the edited
  menu, Delete revision), and the check sends only queries. A public
  revision cannot be taken back from those who read it, so the line comes
  before the reversible rows.

## A private repository

A private repository's wall is read against what its licences allow (#351).
The `code_scanning` rule is expected only where GitHub Code Security is
enabled on the repository, and push protection only where GitHub Secret
Protection is: both are paid products for Team and Enterprise. Every other
item, the required check names first, is expected as on a public repository.

On a plan that does not enforce rulesets for a private repository, GitHub
answers the rules read with a 403 that names the upgrade ("make this
repository public"), and the web settings page still saves a ruleset and
shows it as Active, while a push to the default branch is accepted (#1222).
The protection line (FC-E12) then says no ruleset is enforced, one shown
as Active included, with GitHub's words quoted and the two ways out, public
or a plan that enforces rulesets (#1343). It names no plan GitHub's answer
did not. It is a FAIL, as no rules is, except in `ci / floor-check`, where it
is a WARN: the Actions token gets the same answer, and a FAIL there would
stop every merge.

On an adopted repository before its `wall_due` (a valid
`.plinth-adoption.yml` not at step `done`), where the wall is held off as
`later`, the checker also reads `branches/<branch>`, which any login that can
read the repository gets. When it says `protected: true`, the branch has
old-style branch protection: the protection line (FC-E12) is a `review` for
a person, in place of `later`, never a pass, naming the read a login that
administers the repository makes (`gh api …/branches/<branch>/protection`),
since what that protection enforces (`branches/<branch>/protection`) answers
404 to any other login and the door's ruleset is not on it yet (#1104's
measurement). Anywhere else (no record, step `done`, past `wall_due`), old-style
protection is not read and no rules stays "the wall is down", a FAIL: a
repository whose ruleset was swapped for a weaker classic protection cannot
pass that way.

| The repository's security settings say | CodeQL rule missing | Push protection off |
| --- | --- | --- |
| The product is enabled | FAIL, as on a public repository | WARN with its call, as on a public repository |
| The product is disabled | INFO naming the gap; `ci / lint`'s security rules stand in its place | INFO naming the gap; `ci / secrets` stands in its place |
| No answer (a token without repository administration, or no status in the answer) | SKIP | SKIP |

The two gap lines are INFO at the normal indent: facts about the plan, not
defects. Leave them out of the FAIL and WARN list and write no fix under
them. They say where the product is turned on and that it may be billed;
that is the user's purchase to make, never a step to run or to recommend as
a repair. A SKIP here goes in the not-verified line with what verifies it,
which the line itself names: a login that administers the repository when
the token did not read the security settings; the repository's Settings >
Advanced Security page when GitHub gave no status for the product, because
no login changes that answer. What a private repository answers on each plan
is not measured yet (#352). `ci / floor-check` reads a private
repository with the Actions token, which never gets the security settings: a
missing rule is an INFO there, outside the not-verified count, saying the
licence state is judged when this skill is run with a login that administers
the repository. So a private repository that has Code Security and lost its
rule fails here and not in CI. Never pass `--actions-token` here.

## Template drift

One item compares the template tag this repository was rendered from
(`.copier-answers.yml`'s `_commit`) with the tag plinth is tested with today
(`scripts/new-project.sh`'s `template_ref`). Equal is a PASS, worded as
"the recorded tag is the target tag" and nothing more: it does not mean this
repository's own render matches the template file for file, only that it was
made from the current tag. Behind is a WARN, never a FAIL, naming both tags,
the template's own files that changed between them (one GitHub compare call,
and a diff of `AGENTS.md`, `CONTRIBUTING.md` and `.gitignore` if they are
among them — the template's own change, not necessarily this repository's:
a part for another host or archetype inside a file, an inherited form or a
hand-made edit can mean some of it differs here), and a `copier update` line carrying the commit of
plinth this repository's own workflows call today, read from their `uses:`
lines so the update does not move that pin under it, and, on GitHub, the
owner's two answers `/plinth:new-project` gave the first render: whether the
owner's public `.github` repository publishes a pull-request template and
issue forms, read the same way, each true only while this repository has
none of its own (its own already replace the owner's, and true would delete
them). Without them an update reads both as false and can write one local
form that hides every shared one (#726). They need `--repo`; without it, or
when a read fails, the item prints the tags and files with no command and
says what was not read. When the target tag was
tested with a newer plinth commit (its `copier.yml` `plinth_sha` default,
compared with the live pin on GitHub), a second line carries that one, under
a line naming both SHAs, their release tags and the compare URL: the person
chooses, the item never does. A live pin newer than the tested one is kept
and said so, with no second line; a comparison that could not be read is
said so too, with only the first line (#511). Each line is printed only
while the target tag still names the commit plinth was tested with
(`scripts/new-project.sh`'s `template_sha`): a tag that names another commit
is a WARN naming both, with no line, and so is a repository already on that
tag, in place of the PASS; a tag whose commit could not be read
still shows the line, said to be not verified, and `/plinth:template-update`
refuses to run it until it is (#519). When that pin cannot be
established (no such `uses:` line, or two that disagree) the tags and file
list still print, with no command. A repository the door did not make, or
whose recorded tag is not an exact release tag, is a SKIP, not a PASS. An
adopted repository (`.plinth-adoption.yml` is there, and `.copier-answers.yml`
is absent or names another template by a `gh:`, `gl:` or `https://` address;
a local path or an SSH address stays the SKIP) gets an INFO in place of that SKIP,
`template: adopted: no template to drift from` (#1341). It
never runs `copier update`; `/plinth:template-update` runs that line, the
user's to start, and resolves a conflict only on a person's word for that
file before it opens a draft pull request.

Beside that item, a WARN when this installed plinth targets an older tag than
the latest plinth release's, or than the tag the repository's CI pin was tested
with: the same stop `/plinth:template-update` makes, with the commands the
person types, in order, the last of them `/plinth:template-update` on GitHub
and GitLab alike. A tag only the pin carries is said to be in no release
yet: the commands may find nothing until one ships. A release that cannot be
read is an INFO naming the target. `ci / floor-check` says neither: its
checker is the pin's (#843).

After it, one INFO line compares the plinth commit the repository's CI calls
with the latest plinth release (two reads: the release and GitHub's compare):
behind with the number of commits, at it, ahead of it, or `not read` with why.
It is the `plinth pin:` line `/plinth:guide` prints, from the same function,
as the template's verdict is (#1341). Behind is an INFO, not a WARN: Dependabot
raises the pin, looking once a week and waiting three days after a release, so
until then there is nothing to fix; on GitLab, where Dependabot does not run,
a person raises the include's commit and `integrity`. `ci / floor-check` does not print it.

A repository made before this item shipped hears about it two ways: an agent
running an updated plugin's `/plinth:floor-check` by hand, or its own
`ci / floor-check` once its workflow pin is raised (Dependabot proposes
that) — CI downloads the checker from the plinth commit its own workflow is
pinned to, so an older pin keeps running the older checker until then.

Only the changed files that render for this repository are named (#1395):
the target tag's `copier.yml` (one more read) gives `_exclude`, and each
path's `{% if %}` and each `_exclude` entry is evaluated under the answers
`.copier-answers.yml` records, the other changed files counted. The forms
read are comparisons, `in` lists, `and`, `or`, `not` and `| string | lower`;
when a form outside them, or an answer the file does not record, decides a
path, or when either file is not read, the item names the count and
`/plinth:template-update` instead of a list. The short report says that
`AGENTS.md` (or the others) changed, and leaves the diff to the report with
everything shown: a hunk header is not plain words.

## The adoption record

`.plinth-adoption.yml`, at the repository root next to `.copier-answers.yml`,
records an adoption: a repository plinth did not make, taking plinth's floor
in steps. The adopt pull request writes it (#1106); every later change to it
is a file change, made through a pull request like any other. The checker
reads it on every machine and in `ci / floor-check`, so all of them say the
same about the same commit. With no file nothing changes.

```yaml
schema: 1
plinth: v2.45.0
origin: none                  # or other-template:<_src_path>
archetype: backend
started: 2026-11-27
step: ci                      # files, ci, wall or done
wall_due: 2026-12-20          # at most 30 days after started
kept:
  - id: FC-C20                # an id from the checker's registry
    path: Dockerfile
    reason: deliberately-different   # not-applicable, deliberately-different or later
    why: "the base image is pinned by the registry we mirror"
    until: 2027-03-01         # required for later
```

The checker reads this form, not all of YAML: top-level `key: value` lines
and `kept:` as a list of `- key: value` entries (or `kept: []`), values plain
or quoted, each with a comment (a space, then `#`) after it or not (a `#` inside quotes is
part of the value). [`scripts/plinth-adoption.schema.json`](../../scripts/plinth-adoption.schema.json)
is its shape; `floor-check.py --print-adoption` prints the file in that shape.

`floor-check.py --guess-archetype` (#1106, a flag `ci / floor-check` never
passes) prints the record's `origin` as the files show it: `plinth` when
`.copier-answers.yml`'s `_src_path` is the door's template,
`other-template:<_src_path>` for another when it is a `gh:<owner>/<name>` or
`https://<host>/<owner>/<name>` address (`other-template:local` for anything
else, which is not printed), `none` with no answers file or no `_src_path`,
`unknown` when the door's own template cannot be read beside the checker. It also prints the archetype the files point to, each piece of
evidence with the archetypes it fits:

- a `[project.scripts]` entry: cli;
- a web framework among the dependencies: Django is web; FastAPI, Flask and
  the like are backend; Streamlit and the like are dashboard;
- a model library: data-ml;
- a `Dockerfile`: backend, data-ml or web; `render.yaml`, `fly.toml` or a
  `Procfile`: backend, dashboard or web;
- a package build with none of these: library.

`pyproject.toml` is read with `tomllib` (Python 3.11 or later), never by
hand; dependencies are `[project]`'s `dependencies` and the requirements
files, by each entry's package name. A place it does not read is evidence
that fits no archetype: `pyproject.toml` on an older Python or one that does
not parse, a field declared `dynamic`, gui-scripts or other entry points,
Poetry's tables, `setup.py`, `setup.cfg`'s `[options]`, a requirements
line that is not one plain requirement on one line (an option such as `-r`
or `-e`, a continued line, a URL or path, a hash, or one it does not parse), a framework among optional
dependencies.
The guess is the one archetype every piece fits. Evidence that points two
ways, a place not read, or none makes no guess. Either way it is a guess for the person to
confirm in the plan, never a fact the checker acts on.

- **A kept finding** (a FAIL or WARN whose id is in `kept`) prints as
  `INFO  kept by choice (<reason>): …` and is not counted. The entry applies
  to every line of that id; `path` says what was kept, for the reader. The
  report says the kept items in one line, "Kept by you".
- **What cannot be kept:** an id the registry marks not keepable (the wall's
  rules, push protection, a tracked dotenv file, a literal secret, a release
  tag left unguarded, a production database within the agent's reach). Such
  an entry is not applied, and a FAIL says it cannot be kept and why. So is
  an id that names no check, and an entry whose `until` has passed (the
  finding is counted again from the day after).
- **The wall, later:** while the default branch has no rules at all, the step
  is not `done`, and today is on or before `wall_due`, "no rules govern main"
  prints as `INFO  the wall: later, …` and is not counted. The adopt order
  puts the ruleset after the first green run on the default branch, and the
  adopt pull request runs `ci / floor-check` before then. From the day after
  `wall_due` it is a FAIL again. A `wall_due` more than 30 days after
  `started` is read as 30 days, and said so. The 30 is a starting value, to
  be looked at again after the first measured adoption. A `started` after today
  makes the record invalid, so the cap cannot be moved forward. Once the branch has
  rules, `wall_due` changes nothing: a missing rule or a dropped required
  check is a FAIL as before. A GitLab checkout's protected branch is not
  held off this way yet.
- **A file that cannot be read or is not valid** (a field the schema does
  not have, a field given twice, a date that is not one, `later` with no
  `until`, a line in another form) is a FAIL naming the file and why, and
  nothing in it applies.

## Reading the checker's text output

What the lines of a text run (`ci / floor-check`, or `--all`) mean, and how
the skill read them before it read the JSON.

An item the run could not read is a SKIP line, never a PASS.

Lead with a summary in plain words, for a person who may not know the
checker's terms yet. It comes before the checker's output and replaces none
of it:

1. How many items fail and how many were not verified, the two numbers on
   the checker's last line, which starts `-- N failed, M not verified`, and
   how many WARN lines there are. With no FAIL, say that no check failed in
   what was verified, and that the not-verified count is what could not be
   verified, whether or not the checker read it. When the line goes on
   `(K cannot be read here)`, say how many of the M the person can clear
   (M minus K) before the K that stay; never present the M as M problems.
2. For each FAIL, one plain sentence on what it means for the person: what
   can happen to their project or their merge while it stays, not what the
   checker compared. For example, "a pull request can merge without the
   secret scan running" rather than "required checks dropped".
3. Which one to fix first, and why: the one that lets a change reach `main`
   unchecked or reach other people comes before a missing document. With no
   FAIL, name the WARN to look at first, or say there is none.

Then give the checker's output whole. Do not summarise it, shorten it, or
drop PASS lines; the user reasons from the text they receive, and a FAIL you
paraphrased is a FAIL they cannot hand to an agent. The summary above is the
only paraphrase, and it says what a FAIL means, never that one is fixed.

After the output, list every FAIL and WARN line again as a bulleted list, and
under each one write one line that fixes it: a command, or a file and what to
put in it. Nothing else under the item. The user pastes that line to an agent
as is.

```text
- FAIL  CHANGELOG.md missing or empty
  Create CHANGELOG.md in the Keep a Changelog format with an Unreleased section.
- FAIL  main: required checks dropped: ['ci / secrets']
  ${CLAUDE_PLUGIN_ROOT}/scripts/with-admin-token.sh ${CLAUDE_PLUGIN_ROOT}/scripts/upgrade-ruleset.sh owner/name 'ci / secrets:15368'
```

Ruleset fixes need repository administration, so they go through
`with-admin-token.sh` (spell out the plugin root path); tell the user to run
that line in a separate terminal window, not with `!`: `!` runs it without a
terminal, so the token prompt gets nothing. Never run it. The same holds for
every `gh api -X` call printed under a repository setting (push protection,
the Actions allowlist, private vulnerability reporting, the Actions token, the
tag ruleset): relay it as printed, behind `with-admin-token.sh` in a separate
terminal when the user's login cannot administer the repository.

With no ruleset at all (`no rules govern main: the wall is down`), the line
is `${CLAUDE_PLUGIN_ROOT}/scripts/with-admin-token.sh
${CLAUDE_PLUGIN_ROOT}/scripts/create-ruleset.sh --archetype <archetype>
owner/name`, run first with `--dry-run`. It creates the main ruleset only
where it cannot lock the repository: every required name has reported on
a merged pull request that ran today's `ci.yml`, `ci.yml`'s `ci` job calls
plinth with no `if:` or `name:` and runs on every pull request, squash merging is on, and
CodeQL is set up. It never
writes a second one beside an existing wall. Otherwise it stops, creating
nothing, and says why (#1107). Before writing it names the checks that
become required and the pull requests that showed them; its last line after
writing is the command that removes the new ruleset (`gh api -X DELETE
repos/<owner/name>/rulesets/<id>`, a login that administers the repository).
Relay that line. After it, the person watches the first pull request: if a
required check never reports there, that line unlocks the repository.

An INFO naming a product the plan lacks (GitHub Code Security or Secret
Protection on a private repository) is a fact about the plan: buying it is the
user's choice, never a step to run or to recommend as a repair.

INFO lines are facts, not defects; leave them where they are. INFO lines
indented under a FAIL or WARN are the exception: they belong to that finding
and carry its repair or what the repair needs (a command, a URL, the change it
brings), so write the fix line under that item from them. SKIP lines are
what the run could not check (offline, no `--repo`, an API error, a token
that does not see the item); the summary counts them as `N not verified`.
After the FAIL and WARN list, name what was not verified in one line, and
what would verify it (a network, a login, an admin-read token): the SKIPs
without the mark first, since the person can clear them. Then say in one line
that the SKIPs ending `[cannot be read here]` cannot be read from this machine
or repository whatever is changed there, and name what stands in for each
where its line names it (`ci / secrets` for push protection, `ci / lint`'s
security rules for CodeQL). Three kinds carry the mark: SSH keys (the
account's settings say which push), the sandbox while Claude Code does not
record its state, and a GitHub status a private repository's plan does not
expose to its administrator (push protection, the CodeQL rule, the CodeQL
default setup languages). That last kind is marked only when the token is
shown to read an admin-only setting (the Actions permissions) and the
security settings still come back empty: GitHub answers a fine-grained token
without the Administration permission the same way, which is how the agent
works after the first merge. Without that proof the SKIPs stay plain, with an
INFO under them saying to run this again with a token that has
Administration; relay that as a SKIP the person can clear. They stay listed, so the person knows what was not checked; they are counted
inside M, never as a PASS. An exit code
of 1 means at least one FAIL; 0 means no FAIL in what was checked, and the
not-verified count says what was not.
`N/A` lines (a JavaScript or TypeScript repository, above) are not defects
either: leave them out of the FAIL and WARN list, write no fix under them, and
in the summary say that plinth has no checks for that language rather than
that those items pass.
A third count, `K left to /plinth:floor-check`, appears only in a run with
`--actions-token` (`ci / floor-check`) and only when K is above 0: INFO
lines for reads that token cannot make and this skill, run with a login that
administers the repository, does (push protection, private vulnerability
reporting, the Actions allowlist, the Actions token settings, the ruleset's bypass actors, the CodeQL default setup languages, the squash commit settings, and
a private repository's missing CodeQL rule). In that job's summary their
`not yet confirmed` lines end `; left to /plinth:floor-check` and are not
annotated; the other `not yet confirmed` lines are. This skill's own run
never prints the count; without the flag those reads are SKIPs.
