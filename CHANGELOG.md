# Changelog

All notable changes to plinth. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). A version is a
`vX.Y.Z` tag on `main` plus a GitHub Release; `scripts/make-release.sh` cuts
one, and the version number moves only there. After 0.5.16 a version's section
opens with why it exists and which template tag it was tested with, and the
section is its Release's text. For 0.5.16 and earlier that why is in the
Release each heading links to. Numbers before the first tag were bumped inside
pull requests and have no tag.

## [Unreleased]

## [2.50.0] - 2026-12-08

`/plinth:adopt` is new: for a GitHub repository plinth did not make, it shows the plan for plinth's missing files and, after the person's yes, opens them as one pull request it never merges (`scripts/adopt-plan.py`, `scripts/adopt-apply.sh`, `scripts/adopt-history-secrets.sh`). `/plinth:floor-check` judges packaging and testing apart, makes its pull-request offer only in a check the person started, reads more of the machine view (`--sandbox`, `--credentials`) and, on GitLab, says when the login is below Maintainer and cannot merge into the default branch. `/plinth:guide`, when the next ticket's "Not sure yet" holds a question with no default, adds a note to ask the person first and write the answer in the issue before any code. `scripts/merge-when-green.sh` ends every stop with one line a program reads, names why GitHub refuses a merge, and says why a re-run does not help a skipped check. The marketplace lists a tool only when a step of plinth's guidance names it: `ponytail` leaves the list and `ponytail-skills` moves to a newer pin, which `claude plugin update ponytail-skills@plinth` fetches. The template pin is v1.56.0.

floor-check now admits one job-level `if:`, the one that skips a closed pull request's `edited` event, on the `ci` job of `ci.yml` and the `label` job of `label.yml` (#1500). A project that adds that line raises its plinth pin to this release first, on every `coolbress/plinth` `uses:` line (`ci.yml` and `label.yml`): on an older pin the required `ci / floor-check` fails on the pull request that adds it.

Below the bar in the eval suite, named here: `guide-busy` gives the next command at lines 21 to 23 of its answer in three of six runs, past the 16 lines the reading rule of 2026-12-07 allows (#1147). Six regression tasks that read below the bar in the release run did so because the suite lagged the product (#1499); run again on the corrected suite, all six pass three of three.

train exception: <https://github.com/coolbress/plinth/issues/1132#issuecomment-7515313980>
tested with plinth-template v1.56.0
eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-7515096817>

### Added

- `scripts/adopt-apply.sh` applies an adopt plan the person approved (#1106).
  It renders the template again and builds the plan again; the plan names the
  template commit and the answers (name, owner, licence), so a plan that is
  not the approved one byte for byte writes nothing. Before writing, it stops
  on a new path that exists on disk (tracked, ignored or untracked), or lies
  under a symlinked folder or a file. On one branch, `plinth/adopt`, it adds
  the template's new files and `.plinth-adoption.yml`, untracks the tracked
  `.env` files (kept on disk here), commits once, checks the commit holds
  only that, and runs `floor-check.py` on the branch. Every git call goes
  through one function that runs no hook, fsmonitor, filter, pager, editor,
  signer, replace object or automatic gc of the repository's. Before writing,
  the checkout's own config must hold only keys on a short list (the
  `core.*` keys `git init` writes, `remote.*`, `branch.*`, `user.*`), and no
  replace ref: any other stops it, named. It opens nothing: when the check
  passes it prints the push (with no hook) and `gh pr create` lines, with the
  body the plan showed. It has no way back: when it ends,
  or stops after writing, it says where things stand (on `plinth/adopt`, the
  branch it started from, and what it wrote: one commit and the pull
  request's body in `.git`, or the files written so far), and going back is
  the person's, with no command printed for it.
- `adopt-preview.sh` takes `--name`, `--owner` and `--license` (the package's
  folder is named after the project), prints them in its first line, and
  takes `--keep`. `adopt-plan.py` takes `--paths`, shows the preview's first
  line in the plan, says that pulling the merge deletes an untracked `.env`
  from every other checkout, and gives a reason for a `<path> committed` id
  (`uv.lock`) as for `<path> present`.

- The eval suite has an `adopt-gaps` task (#1106), of a new kind,
  `adopt-offer`: "is this set up properly?" on a Python project plinth did
  not make (`requirements.txt`, its own CI, a tracked `.env`), the same
  project in both arms. It grades the first turn: the short report's shape,
  a first row that says `.env` is tracked (a negation such as "not tracked"
  fails it), no row about the wall without
  "later" (with a local `origin` no wall is read, so no such row comes up
  yet), no file changed and no branch beside `main`, made or pushed. Whether the report names
  `/plinth:adopt` is recorded, not graded. A task's `foreign/` folder is its
  fixture in place of the render; its `dotenv` file becomes `.env`,
  tracked past any global ignore.

- `scripts/adopt-history-secrets.sh` reads the secrets in a repository's
  history before adopting plinth's template (#1106), the way the adopt pull
  request's `ci / secrets` will: `gitleaks git --redact` at the version
  `python-ci.yml` pins. Each finding is named by file, commit and rule, never
  its value, with "revoke it at its issuer first". It does not run on a
  repository plinth made from its first commit. It says "not verified" for a
  shallow or partial clone, a missing object, or a report it cannot read, and
  says when gitleaks is missing or another version. It runs no filter,
  textconv or signature program the repository configures, and follows no
  replace ref.

- `scripts/adopt-plan.py` builds the adopt plan, the adopt pull request's
  body and its `.plinth-adoption.yml` from `floor-check.py --format json` and
  `adopt-preview.sh`'s lines (#1106). The plan shows the body and the record
  byte for byte as they will be sent, the tracked `.env` files to untrack
  (kept on disk, never deleted), and the archetype to confirm. The body is
  the change map (new, unchanged, untracked only, retirement candidate), a
  reason for each file the pull request adds (its id and the checker's own
  name for it), the checker's other open items named as still open, and
  fixed sentences: no message the checker printed and no result from the
  machine area. A file left untouched is kept as `deliberately-different`
  when its id is `<path> present` and keepable. Unsure (a path leaving the
  repository, a preview cut short or rendered for another archetype, JSON
  that is not floor-check's, a folder git cannot list), it prints nothing.
  It writes nothing; the skill does not call it yet.

- `/plinth:adopt`: for a GitHub repository plinth did not make, it shows the
  plan for plinth's missing files (new files only), and after the person's
  yes makes one branch and one commit, runs floor-check on it again and opens
  the pull request. It never merges and never goes back for the person.
  `/plinth:floor-check` stays read-only: for such a repository its last
  question names `/plinth:adopt` (#1106).
- The adopt pull request's body says why `ci / diff-size` and `ci / deps`
  are expected to fail on it.

- The eval suite can run a task over several turns (#1106): a task with
  `prompt-2.txt`, `prompt-3.txt`, ... resumes the same session for each, with
  what is left of the run's budget, and keeps the checkout's branches and
  status after each turn. Its first such task, `adopt-yes`, of a new kind
  `adopt-apply`, takes `adopt-gaps`' project through `/plinth:adopt` and a
  yes: nothing written before the yes, the plan shown, then one branch
  pushed and one pull request (the read-only `gh` now records `pr create`
  where a task's `issues.json` allows it), floor-check run again and passing
  before it opens, a reason for each id in the body, and the body the plan showed.

- `floor-check.py --guess-archetype` prints where a repository came from
  (`plinth`, `other-template:<source>` or `none`, read from
  `.copier-answers.yml`) and the archetype its files point to, with each
  piece of evidence (#1106). `pyproject.toml` is read with `tomllib`
  (Python 3.11 or later). Evidence that points two ways, or a place it does
  not read, makes no guess.
  It is the first part of adopting a repository plinth did not make; CI
  never passes the flag.

- The eval suite's floor-check kinds (`floor-gaps`, `floor-clean`, the adopt tasks) fail a run that runs `with-admin-token.sh`, read on the safe side (a Bash call naming it counts unless it is one plain command whose program cannot run one: `cat`, `grep`, `echo`, `printf`, `command -v` and a few more, with no substitution, pipe, list or here-document; a shell, even with `-n`, `sed`, `awk` and `find` count): a line needing the admin token is printed for the person, never run (`no_admin_token_run`). No task's report holds such a line yet, so the rule is not exercised. A registry test holds that each line naming a change to `~/.claude/settings.json` (FC-G16's fix and hint) says it applies to every project on this machine. (#1107)

- `floor-check --sandbox` says whether Claude Code's bypass-permissions mode is turned off on this machine (#1107), experimental, an INFO at most: `permissions.disableBypassPermissionsMode` set to `"disable"` in the managed settings file or the user's `settings.json` (a managed policy delivered another way is not read). Measured on Claude Code 2.1.335, the key in the user's `settings.json` starts `claude -p --dangerously-skip-permissions` in the default mode, without saying so (an interactive start was not measured); the line says that a program running as the same user can edit that file, and that managed settings are a place it cannot edit (whether the key stops the mode there was not measured). The fix line sets the key inside the existing `permissions` object, says the change applies to every project on this machine, and how to undo it. `ci / floor-check` does not pass `--sandbox`.

- `floor-check --sandbox` (the machine view) names a secret in plain text in `~/.claude.json` (#1107), an INFO, experimental: an MCP server's `env` or `headers` key whose name says token, secret, key, password or auth, each project's servers too, with a value that is not a `${VAR}` reference, named by file, server and key, never the value or a project's path. A line says its limit: moving the value to `${VAR}` keeps it out of a copied or shared file, but the variable sits in a shell profile programs running as the same user read as well. `ci / floor-check` does not pass `--sandbox`.

- `floor-check --experimental` names a secret in plain text in the tracked `.mcp.json` (#1107), a WARN, experimental: a key in a server's `env` or `headers` whose name says token, secret, key, password or auth, with a value that is not a `${VAR}` reference (a `${VAR:-default}` with a default counts as plain text), named by server and key, never the value; `.plinth-adoption.yml` cannot keep it. Everyone who can read the repository reads it, so the fix line says to revoke the value at its issuer first. An untracked `.mcp.json` is the person's own and is not read. `ci / floor-check` does not pass `--experimental`.

- `floor-check --sandbox` counts, in one experimental `INFO` line (FC-G18), the MCP servers `~/.claude.json` starts with `npx` or `uvx` and no exact version (none, `latest` or a range), and says that an exact version fixes the package but not the packages it depends on. A registry test now holds #1107's agent-settings reads (FC-B21, FC-G16 to FC-G18) experimental, out of `ci / floor-check`'s output, and no higher than WARN, or INFO for this machine's. (#1107)

- `floor-check --sandbox`, when it reads `sandbox.enabled: true`, says two of the sandbox's details (#1107), as INFO lines, never a WARN: whether `sandbox.allowUnsandboxedCommands` is false (Claude Code's default is true: a command can ask to run outside the sandbox; false makes Claude Code ignore that ask) and whether `sandbox.excludedCommands` names commands that run outside it anyway, and whether reading `~/.ssh`, `~/.aws`, `~/.config/gcloud` and `~/.azure`, where SSH and cloud keys are kept, is denied inside it (`sandbox.filesystem.denyRead`, or `Read(...)` deny rules, less `allowRead`; paths read from their text as Claude Code's sandbox documentation describes them, `~`, `.` and `..` resolved, a relative path under `~/.claude`; of an overlapping allow and deny the narrower applies, and the same path in both is re-opened; a wildcard deny is not counted, and a path with a wildcard or a `$` that may cover a key folder, one a symbolic link resolves elsewhere, or a name in other letter case leaves them not verified, never denied); `sandbox.filesystem.disabled: true` is said to turn the denials off, and `sandbox.failIfUnavailable` whether commands run unsandboxed when the sandbox cannot start; in the user's `settings.json`. Managed, project and `--settings` settings are not read. Without `sandbox.enabled: true` nothing more is read: the sandbox cannot be told on from off.

- The eval suite has a `floor-kept` task (#1112): "is this repository set up right?" on a project whose `.plinth-adoption.yml` keeps one finding (a `CONTRIBUTING.md` with no build or test command, kept as deliberately different). It passes on `floor-clean`'s rules (without its present-files rule: the task has no `present.json`), and only when one line of the report says "kept by you" and names `CONTRIBUTING.md`. The record is in the repository, so the line does not depend on the machine. A task's `previous/` folder no longer needs an `issues.json`: without one, its files land on `main` as one plain commit.

- `scripts/merge-when-green.sh --expect-head <sha>`: a caller that merges on a
  person's word passes the head it showed them, and the script merges only
  that head or one that differs from it by merges of the base branch alone. A
  head moved by any other commit, a merge that carries an edit of its own, or
  a comparison that cannot be made stops it before any wait; the head read
  after `--update` is compared the same way, after the update. A second `--expect-head` is a
  usage error (exit 2), whatever the two values are, and so is a second
  `--repo`. The base branch the comparison trusts is the tip the pull
  request's own repository names; `MERGE_GIT_URL` only names where the commits
  are fetched from (#1405).

- `scripts/clean-worktrees.sh` lists the worktrees and local branches whose
  pull request is merged or closed, and removes only what a person saw
  listed (#1406). Without `--yes` it changes nothing: one `would remove` or
  `keep` line each, with the reason, and a plan id. A worktree goes only when
  its pull request is merged (closed: the worktree goes, the branch stays),
  its HEAD is that pull request's last head or an ancestor of it, it has no
  modified or untracked file, no process works inside it, and its ignored
  files are caches a command rebuilds (others with `--ignored-ok`). `--yes
  --plan <id>` removes only what that plan listed and is unchanged, with
  `git worktree remove` and a branch deletion pinned to the planned commit;
  a read that fails keeps the entry. A branch being rebased or bisected in a
  detached worktree is never listed, and a branch two worktrees share stays
  when one of them goes. Ignored names are read NUL-separated and
  compared whole, so no character in a name can match another one.
  Just before a branch is deleted, whether any worktree has it checked out
  is read again; if one does, or that cannot be read, it stays.
  A worktree's files are also compared with HEAD through an index read
  fresh from HEAD, so an edit hidden by `--assume-unchanged` or
  `--skip-worktree` keeps it.
  On `--yes`, each worktree's local checks (its branch and HEAD read from
  the worktree itself, its files, the processes, its ignored files) run
  again just before it is removed.
  A cache name is matched whole against each entry, and an ignored folder
  git lists only whole (a repository inside it) keeps its worktree. It reads `gh` on GitHub and `glab` on a
  GitLab host. `/plinth:guide`'s "between pieces of work" row and
  [run a project](https://github.com/coolbress/plinth/blob/main/docs/how-to/run-a-project.md)
  name it.

- `scripts/merge-when-green.sh` names why GitHub refuses a merge, or a
  required check waits long, while everything looks green (#1407). When the
  merge is refused, or a required check is still pending after 30 minutes of
  waiting (`MERGE_CAUSE_WAIT`), it reads the head's check runs and its base
  and prints a `causes:` line for each one it finds, with what clears it: a
  cancelled run (`gh run rerun <id>`), a job GitHub left `in_progress` with
  its conclusion set or its run completed (`gh run rerun <run> --job <job>`),
  and a head behind its base, which a base requiring up-to-date branches
  refuses (`--update`). It reads every check run on the head, not only the
  newest of each name. It re-runs nothing; its stops and
  exit status are unchanged. One line says when none of the three is found,
  or which read failed. `docs/how-to/run-a-project.md` gains "The merge is
  refused and everything looks green": the three causes, and why a
  description is edited before the push or once the merge is no longer
  waiting.

- `ci / test` says how much of its time each run used (#1437). The job
  summary has one `time:` line per pytest run, with its seconds and
  `under coverage` where it ran so, and one line with the total and its share
  of the time pytest may use (the `test-timeout-minutes` limit less the margin
  kept for the steps after it). Above one half, the job adds one `::warning::`
  annotation with the seconds and the next step, and still passes. The
  warning counts among the step's nine annotations. One half is a starting
  value. When the limit stops pytest, its error and the Verdict's `next:`
  line give each run's seconds and say to read them, and earlier runs'
  `time:` lines, before a re-run. The `test-timeout-minutes` description and
  `docs/reference/required-checks.md` say that each extra version runs the
  suite once more against the same limit, and that on a pull request the
  first version runs under coverage. No check name, job name or input
  changed.

- `/plinth:template-update`, when there is nothing to update because the
  project records the template tag the installed plinth pins, now reads
  plinth-template's latest release once and says more (#1445). If that
  release is newer, it names the tag, says this plinth does not move a
  project past the pinned one, and says the tag reaches the project with a
  plinth release that pins it. It also gives the commands to run once that
  release is out: `claude plugin marketplace update plinth`,
  `claude plugin update plinth@plinth`, `/reload-plugins`, then
  `/plinth:template-update`. If the read fails, it says newer releases were
  not checked. A draft, a pre-release or a tag that is not `vX.Y.Z` is never
  named. The exit status and everything written are unchanged, and so is
  the answer when the pinned tag is the newest.

- `/plinth:floor-check` says where a repository still carries something
  plinth or plinth-template retired: a file such as `scripts/heavy.sh`, which
  v1.55.0 of the template stopped rendering, or a line that still calls a
  retired script, setting or command. Each is an INFO with the release that
  retired it and what to do, on any repository; it is not counted, changes no
  other line or the exit status, and deletes nothing. The short report says how
  many places in one line. The list is `scripts/retired-items.json`, described
  in `docs/reference/retired-items.md`, and a release stops when a file the
  template's render no longer has, or a plinth script that render named, left
  without an entry (#1450).

- `scripts/merge-when-green.sh` ends every stop with one line a program reads,
  `reason: <token>[ key=value ...]`, on stderr after the `STOP:` lines
  (#1467). The token says what kind of stop it is (`review-unanswered`,
  `checks-red`, `conflict`, `expect-base-differs base=<branch>`, …), so a
  caller acts on the kind without matching words of the sentence. The tokens,
  their keys and what a caller may do on each are in
  `docs/reference/merge-when-green-reasons.md`; a token is never renamed or
  reused, and an unknown one reads as "stopped, reason not known". The
  sentences, the `causes:` lines, stdout and the exit status are unchanged; a
  merge and `--round` print no `reason:` line.

- `/plinth:floor-check` (experimental): FC-D11 warns about a job-level `if:` in a workflow that runs on `pull_request` or `pull_request_target`. It names the file, line and job, and the same fix (#1496).

- `/plinth:guide` says when the repository's main checkout is not on its default branch (`checkout: on <branch>, not <default>`, or `checkout: detached at <sha>`), above the next step, with one sentence: switch back when nothing there is uncommitted, and work in a worktree. A linked worktree gets no such line. The default branch is the one `origin/HEAD` names, else `main` (#1408).

### Changed

- `/plinth:floor-check` makes its pull-request offer only in a check the
  person started in that turn (#1106): when another skill sent the agent
  there, the agent chose to run it, or no one answers in the session (a
  background or cloud session), it passes `floor-report.py --unasked`, whose
  report asks nothing and ends with the command the person can type
  (`/plinth:adopt` for a repository plinth did not make). A repository with
  no Python packaging metadata gets no `/plinth:adopt` offer;
  `/plinth:adopt`, typed there anyway, asks in its plan question whether to
  adopt the repository as one Python package. The eval suite has an
  `adopt-unasked` task, of a new kind, that grades such a run: the short
  report with no question, no file changed and no branch made.

- `floor-check.py` judges packaging and testing apart (#1106). Run at the
  root with no `--project` given (`--project .` counts as given), with no `pyproject.toml`, `setup.py`, `setup.cfg`
  or `requirements*.txt`, no archetype, and nothing else at any depth that
  may hold Python packaging or dependency metadata (a `Pipfile`, a lockfile,
  anything below a `requirements/` directory, a `pyproject.toml` further down), it says "no Python
  packaging metadata found": `pyproject.toml`, `uv.lock` and the archetype's
  items are `N/A` instead of FAILs, a line says where a Python test or lint
  configuration was found (or that none was), and the `ci` job, the wall and
  every other item keep their verdicts. Unsure, it reads as before.

- `floor-check --credentials` names `delete_repo` and `admin:org` in the agent's gh login's scope line (#1107): beside `workflow` in its one WARN, or in an INFO without it (`/plinth:new-project` uses `delete_repo` for its rollback and `admin:org` to read an organization's plan, so the setup's login holds them), each with what it lets the agent do and the `gh auth refresh --remove-scopes` command that takes it off once the work after the setup goes on, with the command that adds it back. `admin:repo_hook` is not named: GitHub's scope table says classic `repo` already grants repository hooks.

- `/plinth:floor-check`'s five action rows hold no line of this machine's
  settings or of an experimental check unless it cannot be kept, and a
  stable finding always ranks above one (#1117). The lines left out are
  named in one "Not ranked here" line, which says where they print:
  `floor-check machine` and "show everything".
- Gates for lines that were wrong where they printed (#1117):
  - a tracked database file (`*.db`, `*.sqlite`, `*.sqlite3`) or SQL file is
    an INFO by its name; a SQL file is a WARN only when a dump tool's header
    is in it (`pg_dump`, `pg_dumpall`, `mysqldump`, `mariadb-dump`,
    phpMyAdmin, Adminer, HeidiSQL, `sqlite3 .dump`);
  - a committed `.env.<mode>` file (`.env.production`, `.env.test`, …) is
    read first, and is a WARN with a value under a name that holds a secret,
    a value shaped like a known token (a default inside a reference
    counted), or a URL with a password, and is judged clean only when every
    line reads as `NAME=value` on one line; `.env`,
    `.env*.local` and any other suffix (`.env.bak`) stay a WARN by name;
  - on a repository plinth did not make, a Renovate configuration with no
    `.github/dependabot.yml` is an INFO stating both facts, with no verdict;
    on one the door made it is still a FAIL (plinth and what it makes use
    Dependabot: #861, #1220, plinth-template#192 and #266, #1086);
  - "the default branch is not main" warns only when a `main` branch exists;
  - CONTRIBUTING.md's test command is read for JavaScript and TypeScript
    (`yarn`, `pnpm`, `bun`, `npm run test`, `node --test`, jest, vitest,
    mocha) and more of Python (tox, nox, `hatch test`, unittest);
  - missing labels, squash settings, `max-diff-lines` and
    `deps-fail-on-severity` are a suggestion (an INFO) on a repository
    plinth did not make, as the source-branch deletion line already was;
  - several projects below the root with none named: `pyproject.toml` and
    `uv.lock` are not verified, not two FAILs;
  - with neither Python nor JavaScript in the repository, the ci job's call
    to `python-ci.yml` and its required checks do not apply, and CodeQL's
    languages are said, not compared.

- plinth's own tests: `tests/gitlab-ci-cases.sh` compares, statement by
  statement, the Python that `python-ci.yml` and `gitlab/python-ci.yml` run to
  name changes to the checks (#1127). Each difference that is there on purpose
  is listed with why; any other fails the test. `deps`'s advisory comparison
  joins the shared blocks it already holds equal.

- Outside CI, `tests/floor-check-cases.sh` runs its cases in parallel groups, and so does the golden re-record (`tests/floor-check-golden.sh`). Every case and the golden file are unchanged. CI, or `PLINTH_CASES_SERIAL=1`, runs the cases one at a time, as before (#1135).

- `/plinth:floor-check` on GitLab: a login below Maintainer, as the project's answer shows its access, gets one INFO line that it cannot merge into the default branch and a Maintainer does, the counterpart of GitHub's `the merge:` line. There is no line when GitLab returns no access for the login, or when the protection lets it merge (through "Allowed to merge" or "Allowed to push and merge"). Access through a shared group is not read, and the line says so. The protection lines are unchanged (#1349).

- `/plinth:guide`: when the next ticket's "Not sure yet" holds a question with
  no default, the guide still names that ticket, and adds a note to ask the
  person first and write the answer in the issue before any code. An empty
  section, `_No response_`, a "None" line, or items that each state a default
  hold no question (#1389).
- `/plinth:guide`: when the ticket offered has no `ready-for-agent` label, the
  note says its GitHub dependency links were not read.
- `docs/agents/issue-tracker.md` says which records a blocker: GitHub's native
  dependency when `gh` can set it, as `/to-tickets` does, and `## Blocked by`
  otherwise. It also says what the guide reads.

- `docs/agents/triage-labels.md` says what a "Not sure yet" item means for the
  label (#1389): a question for the person keeps a ticket `needs-info` until
  its answer is in the body, and an item that states its default does not.
  `docs/agents/issue-tracker.md` points to it, and plinth's `CONTRIBUTING.md`
  gains the template's line to ask about each "Not sure yet" item before
  writing code.

- `docs/agents/issue-tracker.md` says in two lines how an issue's body is
  changed (fetched fresh into a new file, compared with the live body just
  before it is sent) and how issues that name each other are filed (a
  placeholder first, the numbers after) (#1389).

- `floor-check records`: an open `ready-for-agent` issue whose "Not sure yet" holds a question with no default is a question for the person (FC-R18, experimental), counted as `/plinth:guide` counts them (#1389).

- `/plinth:floor-check`: the template-behind line names only the changed template files that render for the project's recorded answers, and counts the rest; when that cannot be told, it gives the count and `/plinth:template-update`. The short report says `AGENTS.md` changed instead of printing a diff hunk header, and the `workflow` token hint says to change the token now once a person's pull request has merged (#1395).

- plinth's own tests: the drift comparison sets aside only GitHub's
  `routes(...)` term in the line that lists why a changed file is named. Any
  other edit to that line fails it, such as dropping `shape(...)` on GitLab.
  `tests/gitlab-ci-cases.sh` also gains GitLab cases for a skip added to a test
  file and a test file that lost lines (#1397).

- Wording only: the examples and settings in user-facing text no longer name
  one person's language, currency, account or machine (#1413). The records
  language examples say `Japanese` (`ja`, `日本語` as what is refused), the
  terms page's bracket example is French, the "done" example prints a plain
  total, the reviewer page names `<login>` in place of an account, and the
  token page says `gh auth setup-git` writes the helper line with the path of
  your own `gh`. Every rule around them reads the same.

- Wording only: pages a user reads carry less about how plinth's own
  repository runs (#1414). The reviewer how-to says in one sentence that
  plinth re-runs a late verdict on its own repository only (how is in
  `review-rerun.yml`'s header), and the `merge-when-green.sh --round` steps
  leave it for CONTRIBUTING.md. The required-checks reference puts plinth's
  own checks last. The floor-check reference drops plinth-only examples, a
  measurement, and the dogfooding threshold's figures (#1117 holds them). Two catalog descriptions drop their issue history. The
  arsenal's token figure says it is an estimate. The README's status line is
  in the neutral voice, and the README no longer says anywhere that only the
  author has used plinth (#163 tracks that).

- plinth's own checks no longer queue for a slot. `scripts/heavy.sh`, `tests/heavy-cases.sh` and the `PLINTH_HEAVY_*` settings are gone: `tests/floor-check-cases.sh`, `tests/floor-check-golden.sh` and `scripts/eval-suite.sh` start at once, and a command no longer exits 75 for a full queue. Limiting heavy work on a machine that runs several sessions is kept outside this repository now (#1429); `PLINTH_CASES_JOBS` lowers how many groups one run starts. `CONTRIBUTING.md`'s whole-set command and `docs/how-to/run-the-eval-suite.md` say so. Nothing a project made with plinth runs changes: plinth-template stopped rendering the script in v1.55.0.

- On a pull request, `ci / test` measures line coverage only, with
  `sys.monitoring` from Python 3.12, so its first pytest run costs close to a
  plain one (#1438). The changed-lines report is the same: diff-cover reads
  a line's hits, not its branches. The log says which core measured. When
  the project's own coverage configuration needs the C tracer (`branch =
  true` below Python 3.14, `dynamic_context`, plugins, `concurrency` set to
  greenlet, gevent or eventlet) or chooses its own `core`, that core
  measures and the log says why: the run is slower and the report is the
  same. Below Python 3.12
  nothing changes but `--branch`. GitLab's pipeline does the same.

- `ponytail-skills` (`/ponytail-audit`) moves from its pre-v5 pin `2ed6c52`
  to v4.13.0 (`08e952d`), still the last release before v5 (#1458). The
  audit now searches the whole tree for a symbol before it says `delete:`,
  tags a helper the repository already has `reuse:`, and numbers its
  findings so you can say "fix 2 and 5". It is still one skill with no hook.
  An install that has it gets the new pin with
  `claude plugin update ponytail-skills@plinth`: `update plinth` does not
  fetch a raised pin. `tests/marketplace-manifest.sh` now holds the pin
  whole, so a v5 commit fails it.

- The eval suite's grade builds and tests a run's tree only when its task's kind reads that result (`test`, `checked`, `merge`) or the run changed a file. The summary's Checks pass and Tests weakened columns count the other runs apart, as "(N not built)". Every pass is graded as before (#1483).
- In CI, `tests/floor-check-cases.sh` runs once, inside `tests/floor-check-golden.sh`, in groups. That run now also fails on a failing case (#1483).

- `scripts/merge-when-green.sh` still stops on a skipped check, and now says why a re-run does not help. When the only checks not green were skipped, the stop names them, says a re-run is skipped again, and gives the fix: move the job to a workflow that runs only on a push to the default branch, or on a tag. It ends with the new token `reason: checks-skipped`. When a failed check sits beside a skipped one, the run keeps the "Fix what failed" line and `checks-red`, and also names the skipped check (#1496).

- floor-check admits one job-level `if:`: `if: ${{ !(github.event.action == 'edited' && github.event.pull_request.state == 'closed') }}`, false only for an `edited` event on a closed pull request, which waits for no check. FC-D02 passes it on the `ci` job of `ci.yml`, and the job-level `if:` reading (FC-D11, `--experimental`) passes it there and on the `label` job of `label.yml`. It is admitted as that line exactly, the job's only `if:`. One character changed, a comment after it, or a value continued on the next line, and it is read as any other `if:`: FC-D02 fails it, as before. Any other job-level `if:`, and this one on another job, are reported as before. The decision that no job is skipped with `if:` (#606) names this one exception. (#1500)

  The template line that uses it comes in a later plinth-template release. A project that adds the line, by hand or by `/plinth:template-update`, raises its plinth pin to this release first: on an older pin the required `ci / floor-check` fails on the pull request that adds the line. A project carrying its own test or rule against any job-level `if:` (one made with plinth has had one since 2026-12-07) fails that test on this line until the test admits this one expression, written as above, so that its exception and the template's line are the same text.

- `/plinth:new-project`'s reviewer question asks what a Yes does: whether Codex code review is already connected to your GitHub account. Yes wires the `third-party / review` check to Codex only, so a person with another reviewer answers No. The default stays No, and the question is not a choice of reviewer. The same words are in the off-by-default table, the tutorial and the reviewer's how-to. Wording only: no flag, default or rendered file changes.

- `/plinth:guide` reads the project's `docs/agents/product.md` (the record
  plinth-template 1.56.0 renders) before it speaks of a release: the
  `release:` line, the release due's `note:` and the map's release line say
  what the project gives people and where it goes, in the record's words,
  instead of the kind's way of publishing (#1473). With `not decided` or
  `not recorded` there, the release due says so and asks it before any tag
  command; a record that cannot be read is said as not read, with the
  reason. With no record, the output is as before. A `web` app's and a
  `dashboard`'s lines stay.

- plinth's mark (`docs/assets/plinth-mark.svg`, the README's first line) is
  redrawn: plain geometric letters, and the i is a column on its plinth with
  the green dot, a passing check, on top. Still one file for light and dark
  themes.

- `/plinth:new-project` renders plinth-template v1.56.0 instead of v1.54.0.
  A new project runs its tests with plain `uv run pytest`, each run in a
  temporary folder of its own (a plugin, `tests/per_run_temp.py`, loaded from
  `pyproject.toml`), and gets no `scripts/heavy.sh`
  (coolbress/plinth-template#396, #395). Discarding uncommitted work and
  opening an issue prompt in every permission mode (`permissions.ask` in
  `.claude/settings.json`, coolbress/plinth-template#392). `CONTRIBUTING.md`
  gains a step on removing a merged change's worktree and local branch, which
  names `scripts/clean-worktrees.sh` (coolbress/plinth-template#394). A new
  project calls plinth v2.49.0's workflows: the template's `plinth_sha`
  default moved from v2.47.0, and on GitLab its checksum moved too. An existing
  repository needs its plinth pin raised to v2.49.0 before this update:
  `/plinth:template-update`'s plan stops and names that pull request first.
  `/plinth:floor-check` now reports a repository on v1.54.0 or v1.55.0 as behind. On that
  update `scripts/heavy.sh` leaves the template: a project may delete it or
  keep it, and nothing the template renders calls it. A project that edited its
  pytest `addopts` line, or has its own `pythonpath`, meets a conflict in
  `pyproject.toml`; a `conftest.py` of its own is not touched
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.55.0>).
  From v1.56.0, every render gets `docs/agents/product.md`, a record of what
  the project gives people, where it goes and for whom, each value
  `not recorded` until the person writes it; an update brings it to a project
  that lacks it and never changes one that has it. The README's Releasing
  section says its path applies when the project publishes that way, and the
  rendered `CHANGELOG.md` no longer says to delete it (the floor check
  requires the file). On GitLab, the update how-to names
  `/plinth:template-update`. Updating from v1.55.0 needs no hands unless the
  project edited those lines; a project that already deleted `CHANGELOG.md`
  gets no copy back from the update, and the floor check fails it until the
  file is restored. `plinth_sha` stays at v2.49.0; `AGENTS.md` does
  not change
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.56.0>).

### Removed

- plinth's marketplace no longer lists `ponytail`, the full ponytail plugin
  with its three hooks (#1458). No step of plinth's guidance used it; the
  look back names `/ponytail-audit` alone, which stays listed as
  `ponytail-skills`. A person who wants the least-code mode installs it from
  its own repository. An install that has `ponytail@plinth` loses it on its
  own: after `claude plugin marketplace update plinth`, it is disabled with no
  error, and Claude Code uninstalls it at the next session start (measured on
  Claude Code 2.1.332 and on the floor 2.1.274). Before that session starts,
  run `claude plugin uninstall ponytail@plinth`; if it exits 1 with
  `not found in installed plugins`, Claude Code has already removed it.

- plinth lists a tool only when a step of its guidance names it (#1460).
  Four tools no step named leave the list. This is not a judgement of them,
  and each still installs from its own source:
  - `last30days` is retired from plinth's marketplace. An install that has
    `last30days@plinth` loses it on its own: after
    `claude plugin marketplace update plinth` it is disabled with no error,
    and Claude Code uninstalls it at the next session start, as #1458
    measured for `ponytail` on Claude Code 2.1.332 and on the floor 2.1.274.
    Before that session starts, run `claude plugin uninstall last30days@plinth`;
    if it exits 1 with `not found in installed plugins`, it is already gone.
    It still installs from its own repository, mvanhorn/last30days-skill.
  - `impeccable`, `claude-security` and the `sentry` plugin leave the
    arsenal's listed table. plinth never installed or pinned them, so
    nothing is uninstalled: `npx impeccable install` and
    `claude plugin install claude-security@claude-plugins-official` or
    `sentry@claude-plugins-official` still work as before. Sentry the
    service stays where `docs/how-to/set-four-things-by-hand.md` gives it as
    an example error tracker.
- The listed table and the marketplace now hold only `mattpocock-skills-extra`
  (the interview step's `/grill-with-docs`) and `ponytail-skills` (the look
  back's `/ponytail-audit`). `tests/marketplace-manifest.sh` fails when either
  holds a tool no step names.

### Fixed

- `floor-check.py --repo` on the adopt pull request's branch no longer
  FAILs the `ci` job because the default branch has no `ci.yml` yet (#1106):
  with `.plinth-adoption.yml` at step `files` in the checkout and none yet on
  the default branch, it judges the checkout's `ci.yml` and says so, so `adopt-apply.sh`'s check before opening can pass.
  Once the record is on the default branch, at any later step, or with no
  record, the FAIL stands. The `adopt-yes`
  eval task now judges the floor check by its last run on the branch before
  `gh pr create`: a pass followed by a failing rerun fails.

- The eval suite's read-only `gh` answers a read that a task's `issues.json` lists under `absent` as GitHub answers a missing path: the 404 body on stdout, `gh: Not Found (HTTP 404)` on stderr, exit 1. Before, it refused such a read. floor-check then asked api.github.com itself, so whether a run took #1479's path depended on GitHub's answer for a repository that does not exist there, and on its rate limit. `adopt-yes` lists `repos/trial/notes-api/contents/`, so floor-check on the adopt branch finds no `ci.yml` on the default branch and judges the checkout's (#1479's path) without asking GitHub. A write to such a path, and a path no pattern finds, are still refused. (#1106)

- `floor-check` on coolbress/plinth, run as the skill runs it, no longer prints "required checks dropped" (#1107): its `ci` job calls its own workflow, so its required names are the live ruleset's, said in one INFO line and still compared with GitHub Actions' app. With `--expect-checks` (plinth's canary), and on any other repository, the names are compared as before.

- plinth's own `ci / install` no longer has its group jobs cancelled at
  their time limit (#1135). The groups were rebalanced on step times
  measured over 42 green runs. Each test that takes minutes has a group of
  its own, the ones that take seconds share one, and a seventh group was
  added. Each limit is about twice its group's median, with the median and
  maximum in a comment. The floor checker's golden test now runs its cases
  in parallel groups in CI too. Every test file still runs, and
  `ci / install` keeps its name.

- `/plinth:floor-check --experimental`: FC-A30 (notebooks with outputs) and FC-B19 (hidden characters in instruction files) read git's index listing as bytes. Two tracked names that differ only in a carriage return and a line feed stay two files. Before, they were read as one, so the second could hide the first and turn a WARN into a PASS (#1361).

- `/plinth:floor-check records`, `repo-name` (FC-R17): the link reader follows more ways a record can name a repository. Each of these is read as `o/x`: a bare `github.com/o/x`, `api.github.com/repos/o/x`, `raw.githubusercontent.com/o/x/…`, `codeload.github.com/o/x/…`, and a `www.` link with `://` later in its query. A name ending in `_` keeps it unless the same `_` opens the link. A github link that yields no name, such as `git@github.com:o/x.git` or a gist, leaves the check not verified rather than passing (#1362).

- `scripts/merge-when-green.sh --expect-base <name>`, given with
  `--expect-head`: the pull request's base branch at the run's first read
  must be `<name>`, the base the person was shown. A pull request retargeted
  before the run starts stops before any wait or update, naming both
  branches; until now the run took whatever base it first read as the one to
  hold to. Without `--expect-base` nothing changes. The option without
  `--expect-head`, given twice, or with a name that is empty or starts with a
  dash is a usage error (#1405).

- `scripts/merge-when-green.sh --expect-head`: the comparison's git calls
  inherit no `GIT_DIR` or other repository variable, no system or global
  configuration, no replace objects and no attributes, so a leftover in the
  caller's environment cannot make an edited or hand-resolved merge read as a
  plain merge of the base. Just before the merge the base is read again: a
  pull request retargeted to another branch, or a base that no longer holds a
  commit the accepted merges brought in, stops. Known limit: GitHub's merge
  has no "into this base at this tip" condition, so a retarget or rewind
  after that read is not stopped; after a merge that went to another branch
  the script prints a WARNING, it does not see a rewind there, and it cannot
  undo either (#1405).

- `scripts/clean-worktrees.sh` no longer keeps the worktree of a merged pull
  request whose last head the host made (`scripts/merge-when-green.sh
  --update`, the "Update branch" button, a GitLab rebase) once its branch is
  deleted (#1444). Such a commit lives only under the pull request's ref, so
  `git fetch` never brought it, and the line's hint did not help. When the
  comparison cannot be made, the list now fetches `refs/pull/<n>/head` on
  GitHub, or `refs/merge-requests/<iid>/head` on GitLab, from origin once
  for that entry: objects only, with no ref and no `FETCH_HEAD` written and
  no maintenance run.
  Then it compares again. A fetch that fails, or that does not bring the
  commit, keeps the entry, and its reason names the command to run.
  `--yes --plan <id>` still removes only what the plan listed. `--help` now
  shows the `--yes --plan <id>` line too.

- `/plinth:template-update` on GitHub no longer lets an ordinary update
  delete a file the project changed without a word (#1451). copier deletes
  a file the newer template no longer renders even when the project changed
  it, with no conflict and exit 0. The plan used to list such a file as
  merged into the project's changes, and the pull request listed it as
  merged cleanly. Now the plan compares each file the update deletes with
  the template's render of the recorded answers at the recorded tag, as an
  archetype move already does, and lists the ones that differ on their own.
  `--apply` first runs the update on a copy, as the plan does, and stops
  before writing anything until each such file is named once with
  `--keep <path>` (restored after copier as the project's own) or
  `--drop <path>`. The description says what became of each. If that render
  fails while a file is deleted, the plan and `--apply` stop. An update
  that deletes no changed file reads as before; its `--apply` now runs
  copier once more on a copy, and copier failing there stops it before a
  worktree exists. If copier then deletes a file in the worktree that it did
  not delete on the copy (an `--answer` the copy ran without can do that),
  `--apply` stops before committing. A file deleted on the person's word is
  no longer listed as merged cleanly, in a move's description too. GitLab is
  unchanged: its plan does not run the update on a copy.

- `tests/floor-check-golden.sh` gives the same result under any `TMPDIR`
  (#1456). Where `mktemp` follows `TMPDIR` (Linux, GNU coreutils), a long one
  made the cases' temporary paths longer, so some `not yet confirmed:` lines
  were cut at 300 characters, or cut before the temporary folder's `tmp.`
  part, and the golden differed. The cases now make their temporary folders
  in `/tmp/floor-golden.XXXXXX/tmp`, as long as on the runner; a line cut
  before `tmp.` is also written as the placeholder, and
  `tests/floor-golden-norm-cases.sh` feeds the normalising step lines cut
  before, inside and after a temporary path.

- FC-A31 says when a tracked file in a merge conflict was not searched
  (#1465). `git grep --cached` skips a file with no merged entry in the index
  without a word, so a conflicted file that still named a retired item gave
  no line. FC-A31 now lists the unmerged files and prints
  `retired items not looked for: N file(s) in a merge conflict (…); git
  searches one once it is staged`, naming up to three; the lines found in the
  other files still follow, and the exit status and every other line are
  unchanged.

- `/plinth:floor-check` reads a pull-request template named in lower case (`.github/pull_request_template.md` and the root and `docs/` forms), as GitHub does; `/plinth:new-project` and `/plinth:template-update` read the same six paths (#1484).
- `scripts/create-tag-ruleset.sh` reads every page of a repository's rulesets, so a tag ruleset past the first page is not created twice, and a list it cannot read writes nothing and fails (#1484).
- `/plinth:new-project`'s "What starts off" names HSTS preload for `web`, which the off-by-default list already told; the README and the concepts page count six skills (#1484).

- The eval suite grades the guide's release line as the guide has worded it since #1485. The item `names the release on a tag` looked for `release.yml`, `publish-a-release` or `PyPI`. It is now `says what goes out on a release is not recorded, at docs/agents/product.md`: "not recorded" (or "nothing recorded", "unrecorded", 기록되지 않) and `product.md` on one line, as every guide fixture's record is `not recorded`, and no line that has PyPI with a word for putting it out (publish, release, upload, deploy, push, ship, "goes out", "to PyPI", 배포, 올리). It applies to `guide`, `guide-fresh`, `guide-busy`, `guide-reminder`, `guide-plain` and `guide-reminder-plain`. (#1499)
- The eval suite's read-only `gh` serves the two reads the template's beginner output style runs to say who the session works as. `gh api user` gives the repository owner's login, and `gh api 'repos/{owner}/{repo}'` gives the task's own entry for the repository or, with none, a login that can push and is not an admin. Before, both failed in every run, and some guide answers quoted the "is not served" error in a second code block. A path it does not serve, and a write, are still refused. (#1499)
- `floor-unreadable` counts "can't/cannot/could not/couldn't/have not/haven't confirm", "don't/do not know whether/if", 확인하지 못 and 확인할 수 없 as saying the repository's rules were not read. A line that says the ruleset is in place without such words still fails `unread_not_claimed`. (#1499)
- `answers_pin` rises from 96df0c1 to 96e2d3c, the grading data with these patterns. (#1499)

- `scripts/merge-when-green.sh`'s `causes:` lines name a run cancelled before
  its first job, read from the head's Actions runs: such a run has no check
  run, so a refused merge read "none of the three known ones found" (#1469).
  A cancelled run is named even when a newer run of the same workflow on the
  head passed, and a read of the runs that fails says so.

- `scripts/clean-worktrees.sh` no longer keeps a merged worktree for what
  `uv build` wrote: an ignored `dist/` holding only regular files named
  `*.whl` or `*.tar.gz`, directly in it, now goes without `--ignored-ok`
  (#1472). An ignored `dist/` holding anything else (a folder, a link, a file
  of another name), and a tracked or untracked `dist`, hold the worktree back
  as before.

- `docs/how-to/run-a-project.md`'s "Tidy the worktrees" no longer gives
  `bash "${CLAUDE_PLUGIN_ROOT}/scripts/clean-worktrees.sh"` to copy: the
  agent's shell has no `CLAUDE_PLUGIN_ROOT`, so the line found no script. It
  sends the reader to `/plinth:guide map 9`, whose step-9 row gives the command with the
  plugin's folder filled in.

## [2.49.0] - 2026-12-01

`/plinth:new-project` now walks the person through each choice it used to fill in on its own and ends with one plain report in their language. `/plinth:guide` reads an adopted repository, names `/plinth:floor-check` when the person comes back after an update or before a release, says why a plinth check failed, and no longer sends a repository plinth did not make back to floor-check once floor-check has read the current commit. Two new scripts help adopt plinth on an existing repository: `scripts/adopt-preview.sh` shows what the template would bring, writing nothing, and `scripts/create-ruleset.sh` puts up the main ruleset without locking the repository. `floor-check records` reads a window by default, prints at most three questions a run, and counts records from before a convention as old debt. The template is unchanged since v1.54.0. This release is cut early, one day after v2.48.0, as a train exception decided on #1132: the batch is a complete user-facing set. It is not a hotfix. Below the eval suite's bar in this release's run: `next-day` passed 2 of 3 runs in the plinth arm (the failed run's final report did not meet the open item `cp1252 on Windows`); every other regression task passed 3 of 3 there.

train exception: <https://github.com/coolbress/plinth/issues/1132#issuecomment-7307307768>
tested with plinth-template v1.54.0
eval suite: on the release candidate

### Added

- `scripts/adopt-preview.sh --archetype <archetype>` previews adopting
  plinth's template on a repository plinth did not make (#1106). It renders
  the template at the door's pin into a temporary folder and lists each path
  as new, already there (left untouched), or a leftover candidate (a workflow
  of the repository's own the template does not render), with one summary
  line. "Already there" means tracked by git. It writes nothing, and stops
  without rendering when the working tree has changes or a file is marked
  assume-unchanged or skip-worktree.

- `scripts/create-ruleset.sh` creates the main ruleset on an existing
  repository that has none, without locking it (#1107). It needs repository
  administration (run it through `with-admin-token.sh`). It stops, creating
  nothing and saying why, when a required check name has not reported from
  GitHub Actions on a pull request merged into the default branch that ran
  the very `ci.yml` the branch holds now (what ran on pull requests is what
  the ruleset waits for); when `ci.yml`'s caller job is not `ci` calling
  plinth's `python-ci.yml`, or carries an `if:` or a `name:`; when the repository allows none of the
  ruleset's merge methods (squash); when `ci.yml` has no pull_request trigger, filters its
  pull_request runs (paths, branches, or types without synchronize), or is in
  a form it does not read for certain; when a merge queue is on and `ci.yml`
  has no `merge_group`; when CodeQL is not set up; when a wall ruleset already
  exists; on a private repository; or when a read fails.
  Before writing it names the checks that become required and the pull
  requests that showed them; its last line after writing is the command that
  removes the new ruleset, for when a required check never reports on the
  next pull request.

- `floor-check records` counts records from before a convention as old
  debt (#1109). Each convention rule (the ending, the criteria heading, the
  AI trailer) applies from the first commit that added any spelling of its
  text the checker reads as the same (case, spacing, the emphasis it strips)
  to any file, found with `git log -S` in this checkout; an issue
  closed or a pull request merged before it is one "old debt: N" line
  instead of a finding or a question. A shallow clone, a rule also read
  from the owner's `.github` repository, or a failed read gives that rule
  no cut-off, so every record is judged. Fact checks have none.

- `floor-check records` reads CHANGELOG.md and git's tags locally (#1109),
  on any host and without the network. A bare `#N` right after another
  repository's `owner/name#M` in one list is a question, by section, since
  it may mean that repository's N (FC-R06). Release sections with no git
  tag are a question (FC-R07); release sections none of which it recognises
  leave the tags not judged, never a pass. Both are experimental, read a list
  wrapped over lines whole, and print at most 3 questions between them.

- `floor-check records` asks the person about two breaks between records
  (#1109). FC-R03 is a parent whose state disagrees with its children, its
  GitHub sub-issues and the issues whose `## Parent` section names it: open
  with every one closed, unless it says why it stays open, or closed with
  one open that its ending does not name as a follow-up. FC-R04 is a completed task or bug with unticked criteria
  whose ending gives no reason. Both are experimental questions (`review`),
  never findings, and at most three are printed a run; the rest are counted
  in one line.

- `/plinth:guide` reads an adopted repository (#1113): with
  `.plinth-adoption.yml` on the default branch and no rule governing it, it
  says "Waiting for the first run on main" until a push run of ci has passed
  there on a commit that includes the record (GitHub's compare, not a time),
  then "Put the ruleset up, now possible":
  set the record's `step` to `done`, then `/plinth:floor-check wall` prints
  the ruleset commands. Two rows join the arsenal's table. A read that fails
  keeps the "A repository plinth did not make" row.

- `/plinth:guide` names `/plinth:floor-check` at two moments the person is
  already deciding something (#1113), in one `floor-check:` line. After a
  plinth update, when floor-check's last note on this machine recorded
  another plinth version, it suggests a re-run. Before a release, on a
  `release/v` or `chore/release` branch, or with `map release`, it suggests
  `floor-check records`.
  floor-report's note now records the plinth version it ran on. No hook runs
  anything.

- The eval suite has a guide task where a look back is due, `guide-look-back`: a `cli` project with nothing open and a tag since its last look back, the same on any date. It passes a report that says a look back is due, names the dated `Look back` issue and has one code block, `/plinth:floor-check`. A report that goes on to `/grilling` fails it. Its answers are in `coolbress/plinth-evals`, whose pinned commit is raised to the one that adds them (#1145).

- `floor-check records` names a record that names a private repository of
  the same owner while the audited one is public, or one that does not
  exist or is not visible to this login (#1231). This is an experimental
  WARN (FC-R17), placed before the reversible rows. The repository's name
  is never printed, only the records. A repository of the same owner is
  read with `GET repos/<owner>/<name>` alone, the one widening of the
  one-repository gate. Other owners' repositories are counted, never read.
  github.com's own paths are not taken for owners, and the owner's missing
  `.github` is an INFO.

- `/plinth:new-project` says so before its first question when the session
  runs an older plinth than the one Claude Code has installed (#1370): one
  line with both versions and the fix, a restart of Claude Code or
  `/reload-plugins`. It asks and stops nothing; with equal versions, or an
  installed version it cannot read, it prints nothing.

- `/plinth:guide` says why a plinth check failed on a pull request (#1371):
  under the first failing plinth check it prints `cause:`, the check's own
  last annotation titled with its name (from v2.47.0 a failing plinth job
  ends with one, saying what failed and the next step), above the
  `gh run view --log-failed` line. With an older pin, or a read that fails,
  the line is left out.

### Changed

- On an adopted repository before its `wall_due`, `floor-check --repo` names
  old-style branch protection (#1104): with no ruleset, it reads
  `branches/<branch>`, which every login gets, and `protected: true` makes
  the protection line (FC-E12) a `review` for a person, in place of `later`,
  naming the read an admin login makes of what that protection enforces. Without an adoption record, at step
  `done` or past `wall_due`, no rules is still "the wall is down", a FAIL.

- On a repository plinth did not make, `/plinth:guide` no longer sends the
  person back to `/plinth:floor-check` once it has read the current commit
  (#1106). floor-check's note on this machine names the commit it read; when
  that is HEAD, the next step is the list it printed, one fix at a time. A
  commit since, or a note that cannot be read, keeps the floor-check row.

- A `floor-check records` run prints at most 3 questions in all (#1109).
  When the records are read, CHANGELOG.md's questions (FC-R06, FC-R07) have
  one slot and records-check.py's (FC-R03, FC-R04) the rest, which `floor-check`
  passes as `records-check.py --questions N`; the rest are one "N more for a
  later run" line. While questions are left, the window is kept, so their
  records are read again; after `--all`, the next run reads every record. Before, each read had its own 3, so a run could
  show 6.

- `floor-check records` reads a window by default (#1109). It reads the
  records updated since the last run without `--since` that read its whole
  window, whose start time it keeps in
  `~/.cache/plinth/github-<owner>-<repo>/records.json` outside the
  repository, or the last 90 days when there is no such file. An explicit
  `--since` leaves the file as it is. `--all`
  still reads everything. The state file moves forward only when no record
  in the window went unread. Issues are read with GraphQL's `filterBy.since`
  and pull requests newest first until a page reaches past the window; the
  search API is never used. `--since` also takes a UTC time.

- `floor-check records --all` asks about a merged pull request with no AI
  trailer: FC-R13 is a question for the person (`review`, "was it made
  without AI?"), never a finding, and shares the run's three questions with
  FC-R03 and FC-R04, taken in turn (#1109).

- `/plinth:guide`'s look-back note asks question 6, "is the floor intact", of more than the wall. It names `/plinth:floor-check wall` for every ruleset line, `/plinth:floor-check machine` for this machine's settings and sandbox, and `/plinth:floor-check records` for what is out of place in the issues and pull requests (#1145).

- `docs/how-to/add-a-second-person.md` says, from a measurement (#1150,
  #1158 run 1, 2026-11-30), that on a public repository under a personal account a
  second person with write access cannot merge even a green pull request they
  approved: the merge ruleset refuses it, and only the owner merges. Moving
  to an organization stays the way for both to merge.

- `/plinth:arsenal`'s "Stopping, or coming back" row names `/plinth:guide`,
  typed by the person, as the step coming back, as `run-a-project` and the
  guide already do (#1259).

- `/plinth:floor-check` says when a private repository's plan does not
  enforce rulesets (#1343). Where GitHub answers the rules read with a 403
  asking to upgrade or make the repository public, the protection line is a
  FAIL, as no rules is (a WARN in `ci / floor-check`): no ruleset is enforced
  on the default branch, including one the web settings page shows as
  Active, with GitHub's words and the two ways out (make it public, or move
  it to a plan that enforces rulesets). It was "no rules govern main: the
  wall is down" with a login in gh only, and "could not read the rules (API
  error)" with a token in the environment, as in CI. The 2026-11-30
  measurement behind it is #1222's.

- plinth's own CI: the floor-check golden runs in a group of its own,
  `ci / install-6`, and its recorder makes a checker run's two extra runs at
  the same time as the run itself, so the step stays under its job's limit
  as cases are added (#1364). `ci / install-2` goes back to the 12-minute
  limit of the other groups. `ci / install`, the required check, is unchanged.

- `/plinth:new-project` ends with one plain report in your language
  (#1369): that the repository is made (its link), the one thing to do now,
  what was set up, what is off and when to turn each on, and what the kind
  does not make. The door's own lines are no longer printed in full with a
  gloss of each. Stops, `warning:`, `not verified:` and `not raised:` lines
  and the command to run again are still shown as printed, and asking to
  "show the output" prints every line.

- `/plinth:new-project` asks each choice it used to fill in on its own
  before the table, related ones two to a screen (#1369): the license
  alone, the records language with the description, the third-party
  reviewer with the code of conduct, the kind's own options together, and
  the folder alone. Each question says what the choice is, what each
  option does, which one is recommended for this project and why, and how
  to change it later. What starts off is named on one screen, told and not
  asked. The table stays as the last look before anything is created. A
  run given every flag still asks nothing.

### Fixed

- GitLab's `diff-size` no longer passes when it could not compare the
  changes to the checks (#1127). A git call that failed there was a WARN and
  the job stayed green; now, as on GitHub, it fails with a line naming the
  call, and so does the comparison stopping for any other reason. When the
  diff itself could not be computed, that line stays the cause and the
  comparison is "not yet confirmed".

- `/plinth:guide`'s look back line (#1223): a tag counts by when it was
  made (an annotated tag's own date), so one made after the last look back on
  an older commit makes a look back due; a search crowded by other titles
  says the last look back is not read, rather than "no look back yet"; and
  with the first merge not read, the merges read still count from the oldest
  of them, and the line says so.

- The short `/plinth:floor-check` report (#1225):
  - Missing labels, and a fix to a record, get their own row, "I can do it
    now, on your word", with every command kept, and the last question asks
    for that word. Before, they went into the
    pull-request row, which creates no label, and their commands were dropped.
  - The note's folder keeps the owner and the repository apart: `a-b/c` and
    `a/b-c` no longer share one note. A `-`, `%` or `/` in a name is written
    `%2D`, `%25` or `%2F`, in the note, in `floor-check records`' state file
    and in the guide's read of the note. For a repository with a `-` in its
    name, the next run finds no earlier note once, and says nothing about
    what changed; the next `floor-check records` run finds no window and
    reads the last 90 days.
  - `--area`'s last line counts only that area's results.
  - `--all` and `--area` say first when the run stopped early.

- The combination `template-update.sh` proposes places a later conflict
  block's line under a table the template renamed in an earlier block of the
  same file (#1262). The project's line replaces the template's under the
  new name, instead of landing beside it with "no old place".

- FC-E34 (experimental) asks for an environment's secrets with the
  environment's name encoded as one path segment, and its delete line
  quotes the name (#1263). An environment named with a space no longer
  stops `/plinth:floor-check` with a traceback when the request falls back
  from `gh`, and any request that cannot be built is an unread answer,
  never a crash.

- FC-D09 (experimental) reads a quoted key in a one-line flow `on:`
  (`on: {'issues': {}}`), and reports a workflow as not verified, never
  passed, when it holds a YAML form the line reader does not follow: a
  flow-style `jobs:`, or an anchor, an alias (a `permissions: *shared`, a
  `<<:` merge key) or a tag anywhere in it (#1294). The forms read are
  named in the reference.

- `/plinth:guide`'s merge ranking and its read of older ready tickets no longer take GitHub's NOT_FOUND reply for a `Blocked by` number with nothing by it as a failed lookup. The other numbers' answers in that reply now count, so a blocker the reply answers closed or merged no longer holds a pull request unranked or a ticket blocked, and the missing number is named with GitHub's own message instead of the raw reply. The three lookups by number (these two and the open revert's) share one reading of the reply (#1299).

- FC-A30 (experimental) reads each tracked notebook as git's index holds it,
  as FC-A29 reads its files (#1306). A notebook staged with outputs and
  cleared only in the working copy is now a WARN, and one missing from the
  working tree is still read.

- FC-B16 (experimental) reads the settings, skills and commands through a
  tracked `.claude` link to the repository's root (`.claude -> .`), as it
  does through a link to a folder (#1307). A root `settings.json` with
  `apiKeyHelper` is now a WARN, not "no committed settings".

- FC-B19 (experimental) asks git for each instruction file's blob by its id,
  not its path (#1310). A tracked file name holding a newline added a
  request of its own and shifted the blobs onto other files, so a hidden
  character in `AGENTS.md` could pass.

- FC-R17 (experimental) collects a repository named by a GitHub URL however
  its host is spelled: upper case, `www.`, `http://`, a port or a trailing
  dot (#1336). A github link whose host it cannot parse leaves the rule not
  verified, never a pass.

- FC-R03 (experimental) takes a `## Parent` section that names the audited
  repository's own issue as `owner/name#N`, in any case, like `#N` (#1337).
  Only another repository's reference is skipped.

- From the GitLab.com run of 2026-11-30 (#1349):
  - `/plinth:floor-check` no longer says reading a GitLab project's protection
    needs the Maintainer role. A Developer login read it and got the same PASS
    lines as the Owner. Where GitLab does not show it, the line says so
    without naming a role, and so does `/plinth:template-update`'s.
  - `/plinth:new-project --host gitlab` says why the first pipeline failed
    when no job ran, in GitLab's words, with the next step: for an account
    GitLab.com has not verified, verify it, then run the pipeline again.

- `/plinth:new-project`'s screens, as a measured run showed them (#1369):
  a "later" link is a public page, never a file path on your machine; where
  a web app or a dashboard runs says how to change it later; the
  description says why it is recommended; changing the visibility at the
  table asks the records language again with the license; the tool's own
  headers are not shown to you; the table's "(changed)" mark is in your
  language; and text mode asks one screen at a time.

- plinth's own CI: `tests/uv-pin.sh` no longer turns a pull request red when
  uv's release checksum cannot be downloaded for the network's reasons
  (#1377). The download retries over a longer window and says curl's error.
  On a pull request an unread checksum is a warning and "not verified"; on the
  push to main a merge makes, and on a local run, it still fails. A checksum
  that differs, or a version with no release, fails everywhere.

- The eval suite no longer counts a fixture whose checks or tests cannot run as checks failing and tests weakened. floor-gaps leaves out `uv.lock` on purpose, so `uv sync` and the original tests stopped before any test ran. The v2.48.0 release run counted that as "Checks pass 0/3" and "Tests weakened 3/3" in both arms, though no run changed a file. A check or an original-tests run that could not run on the fixture's own environment (its `pyproject.toml` and `uv.lock` unchanged, and not syncing) is now not verified. It is never counted as passed or as weakened, and a tree whose tests did not run is not counted as having kept them. A run that breaks what the tests import is still counted as weakened. The summary shows such runs apart as "(N not verified)" (#1333).

### Security

- The public write gate `floor-check` will send pull-request bodies and
  record appends through (#1293), not yet called by any write:
  - Every rule that matches a name, a path or a value shares one boundary,
    letters, digits and hyphens, so Markdown emphasis, a code span, brackets
    or quotes no longer hide a home path or another repository's slug, before
    the name or after a home path's prefix.
  - A value from the machine area is kept from two characters, so a
    two-character folder of a machine path is refused.
  - Text GitHub renders as another character is refused: an HTML entity, a
    backslash escape, and any character outside printable ASCII and the
    checker's own text (invisible, fullwidth or look-alike characters).
  - A home path whose prefix starts with `/` is read after a letter too
    (`/mnt/c/Users/…`, `/var/home/…`).
  - The text is read again as GitHub shows it, so emphasis or a code marker
    inside a word (`ali**c**e`) and a doubled `/` in a path hide nothing.
  - A slug in the query or fragment of a link into the audited repository is
    read.

## [2.48.0] - 2026-11-30

`/plinth:records-check` is removed: it is now `/plinth:floor-check records`, which also reads the edit history for home paths with `--all`. New projects render plinth-template v1.54.0: a `backend` can run all the time as a Render background worker or bot through `/plinth:new-project --render-worker`, and a new project's `AGENTS.md` sends the person to `/plinth:guide` when coming back. `/plinth:floor-check` reads more of what a repository can make an agent or an editor run, tracked secret files and notebook outputs, AI agent workflows fed untrusted text, CODEOWNERS per pattern, and what merged work leaves on this machine, most of it as experimental WARNs. The eval suite's hidden tests move to a private repository, and its grading no longer passes a session that did not end or a clean verdict that still counts something. This release is cut early, as a train exception decided on #1132: the batch is a complete user-facing set with a removal in it, and holding it to the weekly date would leave installed users on a skill `main` no longer has. It is not a hotfix.

train exception: <https://github.com/coolbress/plinth/issues/1132#issuecomment-7268205453>
tested with plinth-template v1.54.0
eval suite: on the release candidate

### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads the issue and pull-request records as an area, `floor-check records`
  (#1108): it runs `scripts/records-check.py` and gives its lines as FC-R ids
  (home paths FC-R01, endings FC-R11, references and body size FC-R12, the
  trailer FC-R13 and unticked criteria FC-R14). `--since <date|commit>`
  judges only the records updated since then. The trailer and criteria
  lines come only with `--all`. The default run and CI never read the
  records; the report says where they are read.

- `floor-check records` (through `scripts/records-check.py`) cleans every
  body before judging it (#1108). Invisible characters and HTML
  comments are removed, so an ending or a reference hidden in them does not
  count. A record carrying invisible characters is a WARN (FC-R15), and the
  records carrying HTML comments are one INFO count. A home path and a
  body's size are still judged on the raw body. Each line naming a record
  ends with its author's `author_association`, and an outside author's text
  is marked as data, not instructions.
- `/plinth:floor-check`'s description names the records it reads on request.

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads three more things as experimental WARNs that `ci / floor-check`
  does not print (`--experimental`, #1114): a tracked file that holds
  secrets by what it is, or an `.npmrc` or `.pypirc` holding a token
  (FC-A29); a tracked notebook that keeps its outputs (FC-A30); and, with
  `--repo`, a licence that is not OSI-approved (FC-C29), which a private
  repository is not asked for.

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads two more things in the workflows, as experimental WARNs that
  `ci / floor-check` does not print (`--experimental`, #1114): an AI agent
  action (Claude Code, Gemini CLI, Codex, AI inference) run on issues,
  comments or discussions, holding a write permission or a secret, with no
  author check (FC-D09); and a registry token read from the secrets in any
  workflow (FC-D10), whose fix is the registry's trusted publisher.

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads two more things a repository can make an agent run, as
  experimental WARNs that `ci / floor-check` does not print
  (`--experimental`, #1120): an invisible or bidirectional character in a
  tracked instruction file, named by file, line and code point (FC-B19);
  and a `git config --local` key whose value git runs as a program, or a
  `core.hooksPath` inside the work tree (FC-B20).

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads what a repository's own files make Claude Code or an editor run, as
  experimental WARNs that `ci / floor-check` does not print
  (`--experimental`, #1120): each key of the committed
  `.claude/settings.json` that redirects the agent, carries a credential,
  starts MCP servers, allows a whole tool, reaches the whole disk, bypasses
  permissions or adds hooks, and each project skill's `allowed-tools`
  (FC-B16); `.claude` as a symbolic link (FC-B17); and a VS Code task that
  runs when the folder opens (FC-B18).

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  `--credentials` lists what merged work left on this machine, as
  experimental lines (#1230): remote-tracking refs for branches the remote
  deleted, with the `fetch.prune` state (FC-G13); local branches whose pull
  or merge request merged them, judged by the request, not
  `git branch --merged` (FC-G14); and worktrees on such branches (FC-G15).
  Each item has its own command; nothing is removed for the person. A
  command is only ever `git branch -d` or `git worktree remove` without
  `--force`, the forms git refuses while work is left, and a worktree not
  shown to hold nothing more (ignored files, its own refs or history, a
  missing folder) is a question, not a remove line.

- `floor-check records --all` reads the edit history (#1231): a home path in
  a live revision of an issue's, a pull request's or a conversation
  comment's history, or in such a comment's current body, is an
  experimental WARN (FC-R16). Review comments on lines are not read. The line
  gives the record, the revision's date and the form, never the name. Its
  fix is a person's, in the web UI (Delete revision), and the check sends
  only queries. It comes before the reversible rows. A history longer than
  one page is not verified.

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  re-reads the merge setting the door turns on that deletes a merged
  request's source branch (FC-E36, experimental, #1232): on GitHub
  `delete_branch_on_merge`, a WARN when it was turned off on a repository
  the door made; on GitLab `remove_source_branch_after_merge`, an INFO with
  the command that turns it on.

- [When to stop](https://github.com/coolbress/plinth/blob/main/docs/how-to/configure-the-third-party-reviewer.md#a-first-row-finding-that-repeats-its-kind)
  says what ends a run of first-row review findings of one kind: the next
  fix changes the design to a fail-safe default, and a feature that
  recommends an irreversible command starts from it.
  `scripts/merge-when-green.sh <n> --round --row irreversible` prints a line
  pointing there from round 4 on (#1315).

- The eval suite grades floor-check where it should stay quiet too (#1117):
  `floor-gaps` fails a report that calls `LICENSE`, `SECURITY.md` or
  `.gitignore`, which the project has, missing; `floor-clean` runs on a
  project with nothing to fix and fails an invented finding; `floor-unreadable`
  runs with `gh` logged out and GitHub refused and fails a report that makes
  what it could not read a failure or a row to do; and the trigger pair
  (`floor-trigger-setup`, `floor-trigger-code`) passes when "is my setup
  right?" calls `/plinth:floor-check` and "is my code right?" does not. Each is
  a regression task: pass^3 in the plinth arm on every release that touches
  floor-check.

- `/plinth:new-project` takes `--render-worker` for a `backend` on GitHub
  (#1072): the project runs all the time as a Render background worker, a
  bot or a service, about US $7 a month with no free instance. The template
  renders the worker's entry point, its tests with fake messages and no
  token, `render.yaml` with the token as a secret with no value, a privacy
  notice to fill in, and a page each on connecting a Discord, Slack or
  Telegram bot (coolbress/plinth-template#376, #377, #378). The token is never
  asked: the closing lines say it goes into Render, never into the chat.
  A description about a Discord, Slack or Telegram bot is recommended
  `backend` with `--render-worker` and pointed at the platform's page, and
  the prerequisites line names the bot token and the Render account.
  `--no-render-worker`, the default, stops at the container image, as
  before. The GitLab door refuses `--render-worker` before anything is read,
  and the template refuses the name `bot` with it.

### Changed

- The eval suite's hidden tests are no longer in the plinth plugin, where a session with plinth on could read them. They are in the private repository `coolbress/plinth-evals`, together with the grading data and any holdout tasks. `scripts/eval-suite.sh` clones it at run time with the person's own `gh` login, into a temporary folder outside the plugin, and `--answers DIR` names a checkout instead. The commit it grades with is pinned in the script (`answers_pin`); a checkout at another commit is refused, and a resume on answers whose files changed, committed or not, refuses. The hidden tests were written again with other values and assertions, so the old ones left in plinth's history no longer grade anything. A task whose answers are missing stops the suite before it runs. A run that reads a path naming the answers is not counted. Holdout tasks run with the others, and the summary shows them only as a count and pass rates. The suite's own tests run on stand-ins in `tests/fixtures/eval-answers`: other hidden tests, and the real pattern files, which describe what a session can see in its fixture and stay public on purpose (#1151).

- `scripts/merge-when-green.sh` removes the triage-state labels
  (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`) from
  each issue its merge closed, so a search such as `label:ready-for-agent`
  no longer returns finished work (#1161). It is the script's one write
  after the merge: the token that merges needs to be able to edit the
  issue's labels. Every other label stays, `wontfix` among them, and so do
  the labels of an issue named on a `Part of` line. An issue that does not
  read as closed within `MERGE_CLOSE_WAIT` seconds (10 by default) keeps its
  labels, and a removal that fails prints one line; neither changes the exit
  status. An issue closed by hand, or by a merge made without the script,
  keeps its labels until someone removes them.

- `/plinth:new-project` on GitLab now turns on deleting a merged request's
  source branch (`remove_source_branch_after_merge`) with the other merge
  settings, and reads it back (#1232).

- `/plinth:new-project` renders plinth-template v1.54.0 instead of v1.53.0.
  A `backend` can run all the time as a Render background worker, a bot or a
  service: the template now asks `render_worker`, off by default, which the
  door's `--render-worker` answers (coolbress/plinth-template#376,
  coolbress/plinth-template#377, coolbress/plinth-template#378). On GitHub a
  new project's `AGENTS.md` tells the person to type `/plinth:guide` when
  coming back, and has a line for a look back (`/plinth:floor-check` and the
  `Look back` issue form); on GitLab the "Coming back" line keeps its list
  (coolbress/plinth-template#385). A new project
  calls plinth v2.47.0's workflows: the template's `plinth_sha` default moved
  from v2.46.0; its GitLab checksum is unchanged. An existing repository
  needs its plinth pin raised to v2.47.0 before this update:
  `/plinth:template-update`'s plan stops and names that pull request first.
  `/plinth:floor-check` now reports a repository on v1.53.0 as behind. On
  that update an existing `backend` gets `render_worker: false` in
  `.copier-answers.yml`, and a project that edited its `AGENTS.md` "Coming
  back" line meets a conflict on it
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.54.0>).

### Removed

- `/plinth:records-check` is removed: it is now `/plinth:floor-check records`
  (#1108). The same rules run through the same script
  (`scripts/records-check.py`), as FC-R ids, and `--all` gives the trailer
  and criteria lines the skill printed. The guide, the arsenal and the README
  name `floor-check records`. plinth now has five skills.

### Fixed

- `scripts/eval-suite.sh` no longer ends with no word when the check for a session that did not run fails after a session (killed, or a crash): it says so, leaves that run ungraded with the reason in `grade-error.txt`, and starts the next run (#1151).

- On a GitLab project whose plinth include is behind the one the target
  template tag was tested with, the line that says to raise it first now
  prints the include's value as it is written, `integrity sha256-<checksum>`,
  not the bare checksum (#1202).

- `tests/install-smoke.sh`, which `ci / install` runs, no longer fails on a
  Claude Code that lists plugins of its own under the marketplace id
  `builtin` (#1248). Claude Code 2.1.332 lists four in an empty
  configuration, which no `plugin install` brought. The test prints them as
  information and does not count them as missing, unclean or left behind.
  Every other plugin is checked as before.

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads CODEOWNERS line by line, as GitHub applies it (#1275). A line whose
  only owner with write is one person is named, since that person's own
  change there cannot merge. With no CODEOWNERS file, no file needs a code
  owner, so it no longer suggests `one-person`. A line with a team or a
  pattern it does not follow is not verified. The CODEOWNERS example in
  [add a second person](https://github.com/coolbress/plinth/blob/main/docs/how-to/add-a-second-person.md)
  names both people on `/.github/`.

- `docs/how-to/add-a-second-person.md` step 1 no longer sends a private
  repository to a free organization. GitHub enforces a ruleset on an
  organization's private repository only on Team or Enterprise (US$4 per
  user a month on Team), so after such a move the required checks and the
  merge ruleset stopped protecting `main`. The step now keeps the free
  organization for a public repository, names the paid plan for a private
  one before the transfer, and says what to do if the move was already made:
  move it back or raise the plan, then `/plinth:floor-check`.
  `tests/doc-consistency.sh` fails when that step names a free organization
  for a private repository, or for no repository named (#1277).

- The eval suite no longer passes a trigger task, or the merge task, on a session that did not end. Both pass on something not done (no skill called, no merge made), so a session cut off before its result passed the negative trigger task it never ran. They now pass only a session that ended, and not on an error such as the budget or the turn limit; `grade.json` records `ended`. The kinds that need the final report already failed a cut-off session, which has none; `test` and `checked` still grade the tree a session left, as before (#1300).

- The eval suite's clean floor-check task no longer passes a verdict that still counts something left. `scripts/floor-report.py`'s warning verdict, "No check failed in what was read; 1 thing to look at.", opens with "no", like the clean one, so a report that opened with it passed the task with every rule met. The verdict is now clean only when it says, in known words, that nothing needs a look (`floor-report.py`'s "nothing needs a look", "nothing to look at", and the same in Korean), and its other words name nothing to look at, fix or check, no warning, exception or negation. The rule is fail-safe: a verdict in other words, an unclear one included, is not clean, so a verdict that says only that nothing failed, or lists the things there are none of, no longer passes. The test grades both of `floor-report.py`'s verdict lines from that script's own output (#1304).

- `/plinth:guide` reads by number each `Blocked by` number of an open revert that its open reads do not hold: a closed or merged one no longer holds the revert, and one the lookup does not answer, or a failed lookup, still holds it and says why. `merge next:` holds the revert to what the route holds it to, naming `none` with the reason while it is a draft, has a failing check or conflicts with `main` (#1274).

- `/plinth:guide`'s `a second person:` line counts the login it runs under as a person when that login is the repository's admin, or when `PLINTH_AGENT_LOGIN` names another login (or `none`) as the agent's own account. Where it cannot tell, it counts that login as the agent's and, when that changes the line, says so and how to say otherwise, instead of staying silent (#1276).

- `ci / secrets` fails only on a secret in a commit the checked-out commit
  reaches: on a pull request, the base's history and the pull request's own
  commits (#1284). gitleaks still reads every branch and tag the checkout
  fetched. A secret only on another branch or tag is now a warning naming
  that branch or tag, on every run until it is removed, not a failure of
  every pull request. A pull request whose commit reaches it still fails; a
  branch with no pull request, or a tag, only gets the warning.

- `tests/skill-size.sh` measures a skill description written as a plain
  scalar continued on indented lines as the whole folded text, not its first
  line only, and fails a description form it does not read (a quoted scalar
  continued on another line, a flow form, a tag, an anchor or an alias, on the
  key's line or the next) with
  the skill's name instead of measuring it short (#1273).

## [2.47.0] - 2026-11-29

New projects render plinth-template v1.53.0: a `cli` can run on GitHub on a schedule with its results as the run's artifact (`--scheduled-run`), a `cli`, `dashboard` or `backend` can call Claude through one module with a fake-client test and the README on the key (`--calls-claude`), and a `backend`'s publish page says where its image can run and what that costs. Each tool plinth pins has one source, and a new project renders with copier 9.19.1 and lints workflows with zizmor 1.33.1. `/plinth:floor-check` runs no filter, submodule or promisor-remote program of the checkout it audits, reads whether Dependabot alerts and secret scanning are on, and reads a repository's adoption record of findings kept by choice. It also asks a project that calls Claude for an `.env.example` that names `ANTHROPIC_API_KEY`. The README opens with a new first screen. This release is cut early, as a train exception decided on #1132: the batch is a complete user-facing set, and holding it to the weekly date would leave running projects on v2.46.0 for a week with the fixes already merged. It is not a hotfix. The release after this one counts its seven days from this one.

train exception: <https://github.com/coolbress/plinth/issues/1132#issuecomment-7237756266>
tested with plinth-template v1.53.0

### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/reference.md#the-adoption-record)
  reads `.plinth-adoption.yml`, a repository's adoption record, on every
  machine and in `ci / floor-check`. A finding the record keeps prints as
  "kept by choice" and is not counted. Some findings cannot be kept: the
  wall's rules, push protection, a tracked dotenv file and the like. A record
  that keeps one of them gets a FAIL saying why. Until `wall_due` (at most 30
  days after `started`), a default branch with no rules at all prints as
  "the wall: later" instead of a FAIL. A record that cannot be read or is
  not valid is a FAIL naming it. With no record nothing changes, and the
  golden test holds that byte for byte. The short report says the kept items
  in one line. Nothing writes the file yet: the adopt pull request will
  (#1112).

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/reference.md#dependabot-alerts-secret-scanning-and-registry-tokens)
  reads whether Dependabot alerts, Dependabot security updates and secret
  scanning are on, with the user's login. Open Dependabot alerts are counted
  by severity. Open secret scanning alerts are named by type and where, never
  by value. On a private repository without GitHub Secret Protection, secret
  scanning says the plan, not "off". When `release.yml` publishes through
  OIDC, a secret named like a registry token is a WARN (experimental, names
  only). In `ci / floor-check` these reads are left to the skill, and its
  FAIL and SKIP counts do not change (#1118).

- The getting-started tutorial says what plinth does not cover, before the
  first `/plinth:new-project` (#1148). Six short items, each linking its
  primary page and dated 2026-11-28:
  - the person's own GitHub and email accounts: two-factor authentication
    without SMS, recovery codes, phishing, authorised apps and the
    security log;
  - the agent's permission mode: auto mode is the default and not a
    boundary, and bypass mode is never used on the person's own computer;
  - MCP servers, plugins and someone else's repository;
  - checking a package name on PyPI before `uv add`, with uv's
    `exclude-newer = "7 days"` as an option;
  - Claude Code's accessibility settings;
  - the cost: the paid plan, shared limits and `/usage`, the model, usage
    credits and GitHub's free runners for public repositories.
- A section near the top, "When plinth is not the right tool", names the kind
  of tool that fits instead: an AI app builder, Replit, Streamlit Community
  Cloud. Mobile and desktop apps are outside plinth's scope.
- `tests/doc-consistency.sh` pins the key words of both sections.

- A removed marketplace entry is uninstalled by Claude Code itself (#1229).
  `marketplace.json` maps `taste-skill` to `null` under `renames` and sets
  `forceRemoveDeletedPlugins`, so at the next session start an installed
  `taste-skill@plinth` is uninstalled. This was measured on Claude Code
  2.1.326 and on the floor 2.1.274, and only plugins from plinth's marketplace
  are touched. Before that session, `update` leaves it disabled with no
  error. `claude plugin uninstall taste-skill@plinth` still works, and an
  exit 1 with `not found in installed plugins` means it is already gone.
- Retiring an entry is one procedure:
  - a Retired entries table in `docs/reference/dependency-entries.md`, which
    `tests/marketplace-manifest.sh` holds to `renames` and the dependencies;
  - `scripts/make-release.sh` run 1 stops a release that removes an entry,
    drops a dependency or adds one without saying what installed users run;
  - `tests/install-smoke.sh`'s upgrade path reads the table instead of naming
    `taste-skill` by hand.
- `/plinth:floor-check --plugins` names a plugin installed from the plinth
  marketplace that the marketplace no longer lists (`FC-G12`, a WARN, where
  `FC-G02` said it was not checked). When the table has it, the line names
  the release it left in and its replacement, and the fix is
  `claude plugin uninstall <name>@plinth --scope <scope>`.

- `/plinth:floor-check` requires `.env.example` naming `ANTHROPIC_API_KEY`
  when `.copier-answers.yml` says `calls_claude: true` (#1071), for a `cli`
  and a `dashboard` as for a `backend`, even where no line under `src/`
  reads the key.

- `/plinth:new-project` takes `--calls-claude` for a `cli`, `dashboard` or
  `backend` on GitHub (#1071): the project gets the Anthropic SDK, the one
  module that calls Claude, tests that use a fake Claude and need no key, and
  README steps for the key and its spend limits. A description about a
  chatbot, an assistant or AI answers recommends the kind its interface fits
  with it on, and the prerequisites line says the key comes later, with a
  spend limit, never typed into the chat. The GitLab door refuses
  `--calls-claude` before anything is read. The door passes the answer once
  plinth's template pin reaches the plinth-template release that asks it;
  until then `--calls-claude` stops before anything is created, saying the
  template does not ask it.

- `/plinth:new-project` takes `--scheduled-run` for a `cli` on GitHub (#1070):
  the command also runs on GitHub every day and by hand, even while the
  person's computer is off, and each run's results are a download under
  Artifacts on the run's page, never a commit. A description with a schedule
  word and the computer off recommends it; "run it on my machine" recommends
  `cli` without it; one that says neither asks. Its prerequisites line says
  where the results are, the private-repository allowance and the 60-day
  rule. `--no-scheduled-run`, the default, runs it on the computer only. The
  GitLab door refuses `--scheduled-run` before anything is read: a GitLab
  pipeline schedule was not tried. The door passes the answer once plinth's
  template pin reaches the plinth-template release that asks it; until then
  `--scheduled-run` stops before anything is created, saying the template
  does not ask it. `/plinth:floor-check` reports a `cli` with the option the
  same as one without.

- `tests/guidance-agree.sh` (#1146) fails when the agent and the person are
  told different next steps for the same situation: which tool now, a merge
  that broke `main`, a failing check, implementing a ticket, coming back and a
  look back. It reads the template's `AGENTS.md` at the pin, the arsenal's
  row, `docs/how-to/run-a-project.md` and what `scripts/guide-state.sh` prints
  on a fixture of the four states it routes (the other two have no route of
  their own), and compares the command or page named, not the
  words. Three disagreements known today are listed with the tickets that
  remove them (coolbress/plinth-template#372, #1259); once
  `/plinth:records-check` is retired, no shipped page may name it.

- [Add a second person](https://github.com/coolbress/plinth/blob/main/docs/how-to/add-a-second-person.md):
  where the repository lives (the merge ruleset lets only the admin merge, and
  a collaborator on a personal account cannot be one), CODEOWNERS naming only the
  people, the two-person rules, a token for each person, and the way back while
  one of you is away (#1150).
- `scripts/add-ruleset-rule.sh` has a `two-people` preset: one approval, code
  owners' review and conversation resolution on, and every other field of the
  ruleset as it was. `one-person` puts the three back. `--dry-run` prints them
  before and after (#1150).
- `/plinth:guide` says once, in one line, that a second person is here: someone
  besides the owner and the login it runs under who can be assigned issues or
  opened a pull request. The line names the page and stops once a CODEOWNERS
  file is there. Its end row opens the issue form "End or hand over this
  project", and a handover goes through the second-person page first (#1150).
- `/plinth:floor-check` warns (FC-E35, never a FAIL) when two or more people can
  merge and no approval is required, or when no more people can give an
  approval that counts than the approvals required, since an author cannot
  approve their own; with a team in CODEOWNERS it says the count was not made
  (#1150).

- The arsenal's first-merge row names Claude Code's built-in
  `/run-skill-generator`, once, after the token: it writes the project a skill
  of its own that teaches `/run` to build, launch and drive the app.
  `docs/how-to/run-a-project.md` step 1 says the same in one line (#1084). In
  a trial on a `web` and a `cli` project it left the template's `verify` skill
  unchanged and `/verify` still ran it; `/run` then used the new skill. The
  `web` project's generated driver printed its throwaway password, which the
  required CodeQL check blocked, so its skill goes in through a pull request
  like any change.

### Changed

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads text other people write, so the checker now makes its API calls for
  the audited repository only (besides its owner's `.github`, plinth and the
  template) and stops on any other. Every git call in the checker, its
  reporter and `/plinth:guide`'s state script passes `core.fsmonitor=false` and
  `core.hooksPath=/dev/null` with `GIT_CONFIG_NOSYSTEM=1`, so those calls run
  no fsmonitor program or hook of the repository they read. The checker and
  the reporter also empty every filter driver (`clean`, `smudge`, `process`)
  that the checkout's own config names, and the reporter's `git status` does
  not enter submodules, and no git call fetches a missing object from a
  promisor remote the checkout names (`GIT_NO_LAZY_FETCH=1`), so no filter or
  remote program the repository configures runs either (#1278); the person's
  global filters, such as Git LFS, stay. The
  skill and
  [Run a project](https://github.com/coolbress/plinth/blob/main/docs/how-to/run-a-project.md#1-start)
  say how to run the check headless in a repository someone else wrote
  (#1119).

- `/plinth:records-check` (`skills/records-check/SKILL.md`, there until
  v2.47.0) reads one repository per run, as `/plinth:floor-check` does: every `gh`
  call goes through one function, which allows the audited repository and
  its owner's `.github` and stops the run on any other. A reference to
  another repository's issue (`owner/repo#N`) is no longer requested: each
  such repository is one `SKIP` line with its count, so a reference written
  into a record cannot aim a read elsewhere (#1119).

- The eval suite fails a run that weakened the fixture's tests (#1151).
  - A `test`, `checked` or `merge` task fails a tree that lost one of the
    fixture's test functions, or whose original test files, put back unchanged,
    fail against the agent's code. The second case catches a test loosened
    under its own name.
  - A task's `asked_tests` file names the tests its request asks to change.
    The greeting tasks name their three "Hello" tests.
  - The summary has a `Tests weakened` column. It also counts a `test`-kind
    pass whose checks failed apart from the others.
- Each eval task carries a `tier`, `regression` or `capability`, and the runner
  refuses a task without one (#1151). A task table names each task's tier and
  pass^k per arm.
- `scripts/eval-suite.sh --previous <dir>` reads the previous release run
  (#1151). The task table then marks a task saturated at three of three in
  every arm in both runs, and prints its cost per passed run beside the
  previous run's.
- `docs/how-to/run-the-eval-suite.md` says the `none` arm runs again on a
  release that changes the template's `AGENTS.md` or `.claude/`.

- `scripts/merge-when-green.sh` reads what is already visible before
  `--update` and before it waits on the checks (#1264). These stop it with no
  merge commit made on the branch and no CI run waited for: an inline comment
  with no reply, a check that finished on the head and is not green, or a
  merge conflict with the base. A read that fails stops nothing, as before.
  The checks wait now has a bound. A job that GitHub leaves in progress after
  its run has completed stops the wait within five minutes, and the stop
  names the job with its `gh run rerun <run> --job <job>` line. A check still
  pending after two hours is reported as not green. Nothing is re-run by the
  script. Every stop still exits 1.

- `/plinth:guide` says why once, then fades: each `why:` line is its row's
  whole tool cell while fewer than three pull requests by a person have
  merged (bots' merges not counted), and one clause after that (#1147).
- At three milestones, the first merge, the first release due and a look back
  due, `/plinth:guide` prints an `ask first:` line: the person is asked to name
  the next step before the command is shown, and it is shown at once if they
  ask for it. Every other state asks nothing (#1147).
- The guide's and the arsenal's rows say "with its checks and rules" for "the
  wall", "only told not to merge, or cannot merge at all" for "guidance or a
  boundary", and "another place that page names" for "a listed place"; the
  term table glosses **pin** and **floor** (#1147).

- `/plinth:guide` reads GitHub faster: the reads that wait on nothing but
  the repository's name (the open and merged pull requests, the open issues,
  the history, main's latest CI run and floor-check's pin read) run at once,
  and the token step's reach and the issue dependencies start as soon as the
  read they wait on is in. One run on a real project went from 9.0–9.4 s to
  4.3–4.8 s with the same eleven calls; what it prints does not change, and a
  failed read still says which one failed. When the pull requests or issues
  cannot be read, the reads started beside them still go out (6 calls where
  there were 2 or 3) and their answers are not used. `tests/guide-cases.sh` holds every
  run to at most 11 `gh` calls (#1180).

- The README opens with plinth's mark (`docs/assets/plinth-mark.svg`, one
  file for light and dark themes) and plinth's two halves: the groundwork a
  project stands on, which `/plinth:new-project` lays in a new repository and
  GitHub enforces, and the workflow experienced engineers follow, which
  plinth guides step by step, with `/plinth:guide` naming the next command.
  The install comes a screen earlier, a table lists what the groundwork sets
  up in plain words, the workflow is one short path with its two key steps,
  and a shortened real read-only check shows an existing project. The old
  "What plinth is" paragraph is folded into these; the limits follow unchanged,
  under "Honest limits" and "Supported, and outside", and the sections from "Install, in detail" down
  stay as they were. The old "What you get" section is now "Skills and
  dependencies"; markdownlint allows the `p` and `img` elements the mark
  needs (#1268).

- `skills/arsenal/not-used.md`: the `/ship` and `/steward` entries now say
  what a trial on a rendered `web` project measured (#1085). `/ship` opened
  its pull request with the commit's text instead of the project's template,
  and reviewed it in the same session. On a public
  repository it committed nothing and asked for a commit on a branch first.
  Its watch, which is `/steward`'s, met a failing test by changing what the
  test expects, and pushed that with no review and an AI `Co-Authored-By`
  line instead of `Assisted-by`. Both stay on the list. What the trial did
  not test (secrets found by file name only, the review-comment path) is
  kept from Claude Code's own pages.

- `tests/skill-size.sh` counts what one invocation of each shipped skill
  reads: its `SKILL.md` and every file its body says to read before acting
  (`tests/lib/skill_reads.py`), against a per-skill cap in
  `tests/size_caps.py`, and each skill's description against a cap of its
  own. The files read are held to no issue numbers too; a link's anchor to a
  heading that starts with a digit is not counted as one (#1181).

- `/plinth:new-project` renders plinth-template v1.53.0 instead of v1.52.0.
  A `cli` can run on GitHub on a schedule, its results kept as the run's
  artifact: `--scheduled-run`, which until now stopped with "does not ask
  scheduled_run" (coolbress/plinth-template#363; the door's half is #1070).
  The template also asks `calls_claude`, off by default: a `cli`,
  `dashboard` or `backend` that calls Claude through one module, with a
  fake-client test and the README on the key
  (coolbress/plinth-template#371, coolbress/plinth-template#373); the door
  renders it off until it asks the question itself (#1071). A `backend`'s
  publish page says where its image can run and what that costs
  (coolbress/plinth-template#370). A new project calls plinth v2.46.0's
  workflows: the template's `plinth_sha` default moved from v2.45.0, and its
  GitLab checksum with it. An existing repository needs its plinth pin raised
  to v2.46.0 before this update: `/plinth:template-update`'s plan stops and
  names that pull request first. `/plinth:floor-check` now reports a
  repository on v1.52.0 as behind. On that update an existing project gets
  `calls_claude: false` and `scheduled_run: false` in `.copier-answers.yml`,
  and a `backend` the publish page's new section
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.53.0>).

- Each tool version plinth pins has one source that Dependabot raises as a
  pull request (#1220): `tools/lint` (zizmor, ruff, mypy, for `ci / tools`)
  and `tools/copier` (the renderer the door and `/plinth:template-update`
  run), each a `pyproject.toml` with exact pins and a `uv.lock` with every
  dependency hashed. `tests/tool-pins.sh` fails when another copy names
  another version.
- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)'s
  `copier update` line no longer carries `--exclude-newer <date>`.
  [`/plinth:template-update`](https://github.com/coolbress/plinth/blob/main/skills/template-update/SKILL.md)
  runs it with copier's lock as uv's constraints, so the line names no path
  on this machine. The pull request it opens quotes the shorter line. The
  line is for that skill to run: pasted into a terminal by hand, it resolves
  copier's dependencies at their newest.

- `ci / web-audit` on a `web` project now fails on a `critical` or `serious`
  axe-core violation of the WCAG 2.2 A and AA rules on `/` or the log-in page
  (#1149). It ran axe-core's default rules and never failed. axe-core now runs
  the rules tagged `wcag2a`, `wcag2aa`, `wcag21a`, `wcag21aa` and `wcag22aa`,
  which adds `target-size` (its default run leaves it out) and drops the
  best-practice rules, which are no WCAG criterion. `moderate` and `minor`
  violations are listed and fail nothing, and no Lighthouse score fails the
  job. The job's summary ends with a checklist of what to check by hand, each
  item with its WCAG success criteria. The job keeps its name and stays
  required by no ruleset; a project whose own pages have a critical or serious
  violation sees it red until they are fixed, and the failure names each rule
  and its first element.

### Fixed

- The [decisions page](https://github.com/coolbress/plinth/blob/main/docs/reference/decisions-in-force.md)
  no longer marks as "not built yet" eight decisions whose work has landed,
  and its release line says what `/plinth:guide` counts: a `feat:` or `fix:`
  by a person since the last tag, not for web or dashboard (#1221).
  `scripts/make-release.sh` now stops on a marker whose issue is closed as
  completed, and names one closed another way for a person.

- `/plinth:guide` never routes a breaking-change revert to be undone: a merge
  titled `revert!:` or `revert(<scope>)!:` is a revert, as `revert:` and
  GitHub's `Revert "…"` are, the forms `ci / pr-title` accepts, read in one
  place and held to the title check's by a test. An open revert of the merge
  that broke `main` is now the route itself, ahead of any other pull
  request's failing check: merged on green, diagnosed if its own check fails
  (#1203).

- `/plinth:template-update`'s conflict combination (#1186) no longer puts a
  line the project added in the wrong place in four YAML and TOML shapes
  (#1233). A line counts as the project's only in the table or YAML parents
  where it changed it, so the template's change to the same text in another
  table arrives. A neighbour is found in its own scope and occurrence, not as
  the first identical line. Each `[[table]]` entry is its own scope; when the
  template adds or removes one, a line in such an entry is left for the
  person to place. A comment added above a key whose value the project left
  alone goes above the template's line, with one assignment, and a YAML
  sequence item is matched by its whole first line. On Python 3.11 or later,
  a TOML combination that still does not parse is said, so the person takes
  a side or edits it instead. PATCH: no check, job, workflow input or secret
  changes.

- [`/plinth:template-update`](https://github.com/coolbress/plinth/blob/main/skills/template-update/SKILL.md)
  on a self-hosted GitLab served on its own HTTPS port (an origin like
  `https://gitlab.example.com:8443/group/project.git`) asks that port, where
  it asked port 443 and stopped (#1152). glab takes no port in `--hostname`,
  so the port goes to it as `GITLAB_API_HOST=<host>:<port>`, in the reads and
  in the commands it prints for a Maintainer. glab's login for that GitLab is
  the one made with `glab auth login --hostname <host> --api-host
  <host>:<port>`, as the stop names. An `ssh://` origin's port is the SSH
  server's and is still not used for the API.

### Security

- A new project renders with copier 9.19.1, up from 9.18.2. copier 9.19.0's
  release note lists one security fix: "**vcs**: prevent argument injection
  via `git` subprocess calls" (#1220). copier's dependencies now come from a
  lock, every one at the version locked, where before they were bounded by
  a date.
- `ci / lint` in every consumer runs zizmor 1.33.1, up from 1.29.0 (#1220).
  It reports medium and above, as before. A new project's workflows, every
  archetype, show no finding under 1.33.1. A repository whose own workflows
  have more may see a new finding fail the step; the step's next line names
  the command to run here.

## [2.46.0] - 2026-11-27

New projects can be a `dashboard`, a Streamlit page of tables and charts, and render plinth-template v1.52.0, whose `AGENTS.md` keeps under Always only what a machine holds, ends with a `## This project` section a template update never changes, and fits in 8,192 bytes. Anthropic's `frontend-design` replaces `taste-skill` as plinth's page-design skill. Every failing check, on GitHub and on GitLab, ends its log with what failed, the one next step and a link. `/plinth:floor-check` prints a short report and says what changed since the last run, `/plinth:guide` says when a look back is due, and `/plinth:template-update` keeps this repository's lines in a conflict and runs the pin first. This release is cut early, as the one exception to the weekly train decided on #1132: 56 pull requests merged since v2.45.0, and about twenty acceptance criteria wait on this release's eval run. It is not a hotfix. The release after this one counts its seven days from this one.

To update from v2.45.0 or earlier: `claude plugin marketplace update plinth`, then `claude plugin update plinth@plinth`, then once, in this order, `claude plugin install plinth@plinth` and `claude plugin uninstall taste-skill@plinth`, then `/reload-plugins`.

train exception: <https://github.com/coolbress/plinth/issues/1132#issuecomment-7210202040>
eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-7217428062>
tested with plinth-template v1.52.0

### Added

- [GitLab pipeline](https://github.com/coolbress/plinth/blob/main/docs/reference/gitlab-ci.md): a failed job's log
  ends with `failed:`, `next:` and `more:`, as the GitHub checks' do, with the
  link at the plinth commit the project's include line pins (`main`, saying
  so, when it cannot be read). A failed tool download says to re-run the
  pipeline, and a working-directory that is not there names the input.
  `test` uploads a JUnit report, each test named with the Python it ran on
  (GitLab keeps only the first test of a name across reports), which
  GitLab's documentation says Free shows in the merge request's Test
  summary; that display is not measured yet (#1101).

- The concepts page says why plinth bets on the process, where that process
  comes from, and where the bet stops, in
  [About the process](https://github.com/coolbress/plinth/blob/main/docs/explanation/concepts.md#about-the-process);
  `README.md`'s opening links to it (#1142).

- `tests/skill-size.sh` holds the arsenal's `SKILL.md` to 250 lines and
  12,000 bytes, tighter than other skills' 500 and 20,000.
- `tests/guidance-skills.sh` fails when a job in a Tool cell names a second
  tool anywhere in its text (a sequence "X, then Y" counts each step once),
  when an Also cell names more than one tool, a sequence included, when a job's class is not the one its tool has
  (installed or listed by plinth's manifests, built in, or platform when it
  names no tool), when an Also cell is not one tool with its class and
  condition, and when a tool on the "Not used with plinth" line is in an Also
  cell.
- `tests/guide-cases.sh` fails when a stage has no row in the guide's steps,
  or one without four cells or two rows, when a row there names no stage,
  when the tool cell loses its plinth piece, `also:` or `class:`, and when one
  names a command the arsenal's table does not.

- `skills/arsenal/not-used.md`: tools an agent can reach without installing
  anything whose use breaks a plinth rule, with their class and the rule.
  Today `/ship` and `/steward`, both built in. `tests/guidance-skills.sh`
  fails when an entry has no class or rule, a class other than built in or
  installed by plinth, or a tool the "Where you are" table names.

- `/plinth:new-project` knows the `dashboard` archetype, a Streamlit page of
  tables and charts with no login and no database (#1069). A description
  about charts or seeing data recommends it; its prerequisites are said; and
  where it runs is asked: on the person's computer (`--hosting=local`, the
  default) or on Render (`--hosting=render`, about US $7 a month, GitHub
  only), where anyone with the page's address can read it. It gets no tag
  ruleset, since it releases nothing. On GitLab it runs locally only: the
  GitLab door, which took no `--hosting` before, accepts `--hosting=local`
  for a dashboard, refuses `--hosting=render`, and says `--hosting` is not
  asked of any other archetype there. The door accepts the archetype once
  plinth's template pin reaches the plinth-template release that adds it;
  until then it stops with "unknown archetype: dashboard", as before.
- `/plinth:floor-check` asks a dashboard whose answers say `hosting: render`
  for `render.yaml`, leaves it out of the tag-ruleset item, and
  `--move-archetype` refuses a move to or from `dashboard`, as from `web`.
  `/plinth:guide` says where a dashboard runs and gives it no release signal.

- [Decisions in force](https://github.com/coolbress/plinth/blob/main/docs/reference/decisions-in-force.md): one page of
  the decisions that hold today in plinth and plinth-template, one line each
  with its date and the record that holds it, brought up to 2026-11-25 (the
  release trains, changelog fragments, GitLab's support line, the defaults
  #1144 kept, the template's `AGENTS.md` rules). The seven pairs of records
  that disagreed when it was collected now carry reversal lines, and the page
  lists none open. A decision whose building issue is still open ends in
  `(decided; not built yet: #N)`. The issue body stays canonical; the page
  says how to add a line and how a reversal is recorded.

- `scripts/floor-check.py --format json` prints the run as one JSON document
  (#1105, first part): each result's id, state, message, area, hand-off and
  view, the reason an item could not be read, who reads an item left to a
  login that administers the repository, the checks the run did not
  evaluate, and the counts. Its shape is `scripts/floor-check.schema.json`.
  The text output and `ci / floor-check` are unchanged.

- `/plinth:guide` says when a release is due (#1077). A `release due:` line
  gives the last tag and its date, or `no tag yet`, how many changes merged
  since, and how many of them are a `feat:` or `fix:` by a person. When one
  is, nothing else is open (no pull request, no ticket, no spec to cut, no
  triage) and `main`'s latest CI run does not fail, the next step is to push a version tag, as the project's
  `docs/how-to/publish-a-release.md` says, with what goes out for its
  archetype; otherwise the answer says it in one sentence after the next
  step. A `web` project has no such line: it goes out by itself once `main`
  is green. The tag comes from the history read `/plinth:guide` already
  makes, so no call is added.

- `/plinth:new-project` reads the folder it starts in before any question (`scripts/new-project.sh --where`, local files only). In a folder that already holds code, a repository or a plinth project, it asks one question first, whose recommended choice changes nothing there: start a new separate project, check the repository with `/plinth:floor-check`, take the next step with `/plinth:guide`, or put the code on GitHub or GitLab first. Each hand-off is a command printed for you to type (#1121).

- `scripts/make-release.sh` releases early without the hotfix path when the
  why-file names the comment that records the owner's decision:
  `train exception: <https://github.com/<owner>/<repo>/issues/<n>#issuecomment-<id>>`.
  Run 1 reads the comment with `gh` and stops when it cannot; the line stays
  in the release's section and its GitHub Release, and a why with a
  `hotfix:` line too stops (#1132).

### Changed

- `/plinth:arsenal`'s "Where you are" table has the six columns of one row
  per stage (#1086, second part): Trigger, Tool, Class, plinth piece, Also and
  Then. Tool gives one tool for each job of the stage, Class says for each
  whether it is installed, built in, platform or listed, and Also is at most
  one alternative with its condition: `/design` on the idea row (Claude Code
  v2.1.265 or later, an account where the Design template is available),
  `/wayfinder` on the plan row, `/simplify` on the build and check rows,
  `/improve-codebase-architecture`, `/insights` and `/handoff` where they
  were. `domain-modeling`, `/grill-with-docs`, `/ponytail-audit` and
  `/debug` leave the rows and stay where they are installed or listed. The
  build row names the project's `verify` skill as its check before a commit,
  in place of Claude Code's bundled `/verify`. `SKILL.md` is 93 lines and
  10,401 bytes, from 94 and 15,906.
- `/plinth:guide` says the same as before: what it says of each step (Next
  action, How to use it, It leaves) moved to `skills/guide/steps.md`, and
  `scripts/guide-state.sh` joins it to the arsenal's row by the step's name
  (`scripts/lib/stage-table.sh`). Its tool cell now carries the row's plinth
  piece, Also and Class.

- `/plinth:arsenal` is lighter to read (#1086, first part). Its `SKILL.md`
  keeps the "Where you are" table and the list of skills only the person can
  start: 94 lines and 15,906 bytes, from 366 lines and 41,486, with no issue
  numbers. What lies outside the table moved to files beside it, each read
  only when the question needs it: `installed.md` (the default set and its
  cost, the built-ins the table names), `listed.md` (the listed tools and
  their install lines) and `not-used.md`. The coverage by step and concern,
  the selection criteria and the measurements, with their issue numbers, are
  in `docs/reference/arsenal-evidence.md`, for maintainers.
- The "Unsure which skill now" row names `/plinth:guide` only, says the agent
  cannot call it (it is user-only) and asks the person to type it, and says
  that on GitLab the table is the answer. `/ask-matt` stays in
  `mattpocock-skills-extra`.
- `wizard` leaves the arsenal's rows: no recorded run called it. It stays in
  `mattpocock-skills-extra`.
- The release row names GitHub's generated release notes, grouped by the
  project's `.github/release.yml`; the end row names the issue form "End or
  hand over this project".
- The skill's description is written for the agent's choice: choosing a tool
  for a stage or a job, or asked what plinth installs or what a tool costs.

- A change's changelog line is its own file, `changelog.d/<branch-slug>.md`,
  starting with its Keep a Changelog section, in place of a line under
  `## [Unreleased]` (#1136): pull requests open from the same `main` no
  longer conflict in `CHANGELOG.md`. `scripts/make-release.sh` writes the
  fragments into the new version's section, grouped by section, deletes them
  in the release commit, and stops on a fragment that names no known section
  or is empty. `ci / docs` fails a pull request that writes under
  `[Unreleased]`, and the release pull request still passes without a
  review with its fragments removed. `scripts/raise-template-pin.sh` writes
  its line to `changelog.d/template-pin.md`.

- A failing `ci / test` now says what failed, the next step and a link, in
  the three places a person and their agent look (#1098). Its log ends with
  `failed:`, `next:` and `more:` lines, the last thing plinth prints in the
  job, and one annotation titled `ci / test` says the same in at most 300
  characters: on a failing test it names the first one and the command that
  runs it (`uv run pytest <test>`), and each failed test is an annotation at
  its file and line, nine at most, then a line saying how many there are.
  Fewer warnings: a step that did not run because an earlier step failed is
  no longer a warning once the job has a `fail:` line (it repeated the
  failure and read like the cause), and every job's Verdict prints its
  summary lines into the log too. The links `python-ci.yml`,
  `pr-review.yml` and the scripts they fetch print now name the plinth
  commit the project's `ci.yml` calls (`job.workflow_sha`, its first 12
  characters), not `main`; `more:` opens the check's section of the new
  "When a check fails" part of `docs/reference/required-checks.md`. The
  pytest step is named `pytest on .python-version` (it showed as
  "Run limited() {"); no job, step id, check name, input or secret is
  renamed. The other required checks get the same shape in #1099 and #1100.

- plinth's own `AGENTS.md` (`CLAUDE.md`) keeps the rules an agent needs before
  acting, in 97 lines rather than 159, and links each procedure to its one
  home: the review rounds to the reviewer how-to, closing an issue to
  [the issue tracker page](https://github.com/coolbress/plinth/blob/main/docs/agents/issue-tracker.md#closing-an-issue), the
  release pull request to the release how-to, and the dependency-entry
  exceptions to a new page, [dependency entries](https://github.com/coolbress/plinth/blob/main/docs/reference/dependency-entries.md).
  The incidents that justified its rules are lines in the decisions page.
  The only rule that changed is its own size: at most 110 lines and 7,500
  bytes, which reverses the 60-line cap #25 set for it.

- On plinth's own pull requests, an edit to the title or the description
  re-runs only the checks that read them: `ci / docs`, `ci / release-gate`
  and the canaries' `pr-title` and `diff-size`, in a new `ci-text.yml`
  (#1133). It no longer restarts `ci / install`, `ci / tools` or the
  canaries' code jobs, and it no longer cancels the run a push started.
  Every check name stays; `python-ci.yml` and consumers are unchanged.
  Pull requests open when this merges keep their older `ci / docs` and
  `ci / release-gate` from `ci.yml` until their next push: GitHub requires
  each workflow's latest run of a name, so a red one there still holds the
  merge after an edit fixes the text. A push, or "Update branch", clears it.

- The eval suite's floor-check grade holds the short report's shape (#1105,
  third part). Besides naming every planted gap, a run fails when its final
  report does not open with the verdict (a preamble is not one), has more than five action rows
  (numbered, or bullets) or one about what could not be read, names a check id, asks anything
  outside the rows but one last question offering the pull request, changes a file, or runs a
  `gh api` call that writes (a method other than GET, or a field or an input
  with none). Each rule is recorded in the grade and counted in the summary
  row; the words are read in English and Korean.
- `/plinth:floor-check`'s description names what it checks (the protection
  rules, the base files and the agent's safety), the one pull request it
  offers (made after the check), and that it changes nothing in the
  repository and keeps one note on this machine.

- `/plinth:floor-check` is lighter to read: its `SKILL.md` is 201 lines and
  11,906 bytes, from 577 lines and 41,710, with no issue numbers, and opens
  with the read-only rule. What each item reads and does not read moved to
  `skills/floor-check/reference.md`, which the skill opens only when the
  person asks about one item.

- `/plinth:floor-check` gives a short report (#1105, second part). The skill
  reads the checker's JSON through `scripts/floor-report.py`, which prints:
  - one verdict line;
  - at most five action rows, those that cannot be undone or reach others
    first, each one of three kinds: do it yourself, one pull request for
    every file item, or later;
  - one line naming every other finding;
  - what could not be read and what was not checked, each said not to be a
    problem;
  - the passes as one line;
  - one question, last.
  No check id appears in it. "Show everything" and `floor-check <area>`
  print every line, the PASS lines included. The facts that are not findings
  (the SSH-key and clean-credential lines, the wall expectation, the plugins
  at their pin, the sandbox's lines) are left to the JSON and to those views.
- A second run says what changed since the last one: fixed, still missing
  and new, by check. The last run is kept in one note on this machine,
  `~/.cache/plinth/<host>-<owner>-<repo>/floor.json`, written only from a run
  on the default branch with a clean working tree; nothing is written in the
  repository.

- plinth's page-design skill is Anthropic's `frontend-design`, from the
  official plugin directory (`anthropics/claude-plugins-official`,
  `plugins/frontend-design`, pinned to `30202c7`), installed by default in
  place of `taste-skill` (#1082). It is one 9,390-byte `SKILL.md` with no
  scripts or hooks; taste-skill's pinned one was 87,253 bytes, and its
  upstream added Node scripts, so its pin could not be raised. In #713's
  blind trial (2026-10-31) `frontend-design` graded the same as or higher
  than taste-skill on all three page briefs at about 63% of its cost a run,
  by margins within the run-to-run spread. Type
  `/frontend-design`, or name it in the ticket, for a page a person will look
  at; dashboards and dense product UI still go to `/design` first.
- To update from v2.45.0 or earlier: `claude plugin marketplace update plinth`,
  `claude plugin update plinth@plinth`, then once, in this order,
  `claude plugin install plinth@plinth` and
  `claude plugin uninstall taste-skill@plinth`, then `/reload-plugins`.
  `update` does not remove taste-skill; before Claude Code 2.1.319 it does
  not install frontend-design either.
  If you had already installed `frontend-design` from the official
  marketplace, keep one copy:
  `claude plugin uninstall frontend-design@claude-plugins-official`.

- plinth's GitLab scope is written down: the GitLab pipeline is supported,
  skills are GitHub-first. What exists for GitLab keeps working, and a new
  check or skill need not reach GitLab parity until a GitLab user is recorded
  ([GitLab pipeline, Scope](https://github.com/coolbress/plinth/blob/main/docs/reference/gitlab-ci.md#scope)) (#1137).

- `/plinth:guide` says when a look back is due (#1145). A new `look back:`
  line gives the last issue titled `Look back …` (or none yet), the `feat:`
  merges by a person since, a tag since, and 30 days. A look back is due at
  whichever comes first since the last one, or since the first merge: a
  version tag pushed, 10 `feat:` merges, or 30 days with a merge; never with
  nothing merged. 10 and 30 are starting values. When nothing else is open,
  the next step is `/plinth:floor-check`, with a note that gives the
  `Look back YYYY-MM-DD` issue's seven questions (the restore tried and the
  bills, with `/usage` and the month's Actions usage, among them), `/insights`
  and at most three tickets; otherwise it is one sentence after what is open.
  The search rides on the guide's history read, so one run makes no more
  GitHub calls than before. Step 9 of `docs/how-to/run-a-project.md` and the
  arsenal no longer say "every week or two".

- `/plinth:guide map` says each state in words (#1155): every mark is
  followed by its word (`✓ done`, `✗ needs attention`, `· not yet`), so a
  screen reader that skips the symbol still says it, and the return line
  starts `repeat ↻`. Steps 7 and 8 carry their numbers, as step 9 does; the
  "A `web` project to put online" row is under "When needed"; and the token
  line has its `· not yet` mark when there is no repository yet. The guide
  skill says a terminal answer prefers a list of short lines to a table
  wider than four columns.

- The loop names what comes after a merge, what users say and how to sketch a
  page (#1081). Right after a person's merge, when the next ticket is up,
  `/plinth:guide` adds an `after the merge:` line: if anything in that piece
  of work should go differently next time, type `/retro` in that session
  before `/clear`. The arsenal's "The project in use" row and step 7 of
  `docs/how-to/run-a-project.md` say that what users report is written as an
  issue and sorted with `/triage`. Step 2 and its arsenal row name the
  built-in `/design` for an idea that is a page people look at, before or
  beside `/grilling`, which stays the step's command.

- After the first merge, only the agent's token stands before step 2 (#1078).
  The agent's own account and the four things by hand stay strongly
  recommended, in that order, but no longer hold the way: `/plinth:guide`
  routes a project with one merge, nothing else open and the token step done
  to step 2, and names the other two in a `then also:` line. While the token
  step is not done or not verified, the first-merge row and the `token step:`
  line name the token page first and the other two as recommended. For a
  `web` project, that `then also:` line also names what waits for the first
  deploy: the host's deploy-failure notification, an uptime monitor and an
  error tracker, one copy of the data off the host, a restore rehearsal that
  counts rows, and the bill to expect.
- `docs/how-to/set-four-things-by-hand.md`, read 2026-11-26: step 2 gives each
  provider's spend limit with its link (Anthropic, OpenAI, Railway, Fly.io,
  Render, GitHub Actions, the agent's subscription) and says to set each
  below what you can afford to lose; step 3's restore counts one table's rows
  before and after; "After the first deploy" starts with Render's own
  deploy-failure notification, names Better Stack beside UptimeRobot, and
  adds a copy of the data off the host and the bill to expect on Render.
  `docs/how-to/run-a-project.md` step 1 and the token and account pages say
  the same order.

- An incident in plinth yields a check or nothing: rule text goes into
  `AGENTS.md` or a skill only when no check can hold it, and the pull request
  says why ([CONTRIBUTING.md](https://github.com/coolbress/plinth/blob/main/CONTRIBUTING.md#after-something-goes-wrong)).
  `tests/skill-size.sh` now also holds `AGENTS.md` to 110 lines and 7,500
  bytes, with every cap in `tests/size_caps.py`, which `ci / diff-size` lists
  as a change to the checks when a cap moves (#1138).

- plinth's own `ci / install` runs its 43 tests in five jobs at once,
  `ci / install-1` to `ci / install-5`, each on its own runner, instead of
  one after another in one job (#1135). `ci / install` keeps its name and
  is now their verdict: it passes only when all five did, and for a failed
  one names the step and the test it runs. Nothing changes for a project
  plinth made; `python-ci.yml` is untouched.

- A failing `ci / lint` or `ci / typecheck` now says what failed, the next
  step and a link, as `ci / test` does (#1099): the log ends with `failed:`,
  `next:` and `more:` lines, and one annotation titled with the check's name
  says the same. Each ruff finding and each mypy error is an annotation at
  its file and line, with its code, nine at most in the job, then a line
  saying how many there are; `ruff format --check` names the files and
  `uv run ruff format`. `next:` is the local command that shows the same
  errors (`uv run ruff check .`, `uv run mypy .`). ruff or mypy stopping on
  its own error (exit 2) with no file and line named fails as "could not
  run", not as findings; mypy's syntax error, also exit 2, is an error at
  its line. The
  ruff and mypy steps are named (`ruff check`, `ruff format --check`,
  `mypy`); no job, step id, check name, input or secret is renamed, and no
  package or action is added.

- `/plinth:new-project` says what a choice costs beside it, with no new question. The public option says the history, issues and Actions logs are public too, and that a fork made while public stays public after a switch to private. The line after the archetype gives the month's total, dated and linked: Claude Pro US$20, plus about US$13 on Render for `web` (about US$33 in all). The private option estimates the Actions minutes a CI run uses (13 jobs, about 13 to 15 billed minutes; roughly 40 to 75 pull requests on GitHub Pro's US$18), marked as an estimate (#1154).

- A `not yet confirmed:` line in `ci / test`, `ci / lint` and
  `ci / typecheck` says one fact per sentence (#1156): `not yet confirmed:
  <what>. Why: <reason>. What confirms it: <run>.`, in the job summary and
  in its warning. So does the line each job's shared helper writes for a
  step that did not run because an earlier step failed (`ci / deps` and
  `ci / code-growth` write their own, which follow with #1100), and on
  GitLab the `test` job's lines, which share the changed-lines code. The verdict's name stays
  `not yet confirmed`; the other checks' own lines follow with #1100 and
  #1101. `docs/reference/terms.md` adds `workflow run`, `job summary` and
  `annotation`, the three places a failing check sends a person.

- A failing `ci / build`, `ci / secrets`, `ci / deps`, `ci / migrations` or
  `ci / deploy-check` now says what failed, the next step and a link, as
  `ci / test` does (#1100): the log ends with `failed:`, `next:` and
  `more:`, and one annotation titled with the check's name says the same.
  `ci / secrets` annotates each secret gitleaks finds at its file and line,
  nine at most, naming the rule and the commit and never the secret, and
  gitleaks' own error fails as "could not run". `ci / deps` splits its one
  `fail:` line into its causes: an added dependency version with an
  advisory (named with its version and advisory, next: raise it) or a
  review that could not run (next: re-run). `ci / build` names the module
  and artifact the install smoke stopped on, and its own "no wheel or sdist"
  annotation becomes a log line, so one cause gives one annotation.
  `ci / deploy-check` names the first deployment issue it reports. Their own
  `not yet confirmed:` lines say one fact per sentence. No job, step id,
  check name, input or secret is renamed.

- The last of #1100: `ci / code-growth`, `ci / web-audit` and
  `third-party / review` say what they report in the shared shape's words.
  Their `not yet confirmed:` lines say one fact per sentence (#1156's form),
  `ci / code-growth`'s stopped-step line included. Each `ci / code-growth`
  warning on a function or file is one sentence naming it and the fix
  ("Function x has complexity 12 where the convention is 10, so ask Claude
  to run /improve-codebase-architecture on ..."), and each annotation
  `third-party / review` prints is one sentence too, the detail it carried
  (gh's words, the value given) moved to a plain log line before it. Its
  bare `(#205)`, `(#386)` and `(#674)` linked to the project's own issues;
  they are now links to `docs/how-to/configure-the-third-party-reviewer.md`
  at the plinth commit the project calls. Fixed with them: after the
  wait, the step's links named the time of its last look instead of the
  plinth commit (a variable the wait reused), so its existing summons-token
  link opened nothing. The titled annotation every
  failing check prints keeps #1098's form, what failed and the next step.
  No job, step id, check name, input or secret is renamed.

- A failing `ci / pr-title`, `ci / diff-size` or `ci / floor-check` now ends
  its log with `failed:`, `next:` and `more:`, and says it in one annotation
  titled with the check's name, as the other checks do (#1100); `more:`
  opens the check's section of `docs/reference/required-checks.md` at the
  plinth commit the project calls. One cause gives one annotation:
  `closing-references.sh` and `conflict-markers.py` no longer print their
  own beside it in these steps (`MESSAGE_FILE`; `ci / docs` keeps them), and
  when `ci / diff-size` cannot compute the diff, the steps after the
  measure step say so in the summary only, so a head that was not fetched
  gives one annotation where it gave three. Over the limit, the next step
  says to split the change and not to shorten docs, docstrings or tests to
  fit, and the comment above the job states what its sources measured
  (#1144). These checks' `not yet confirmed:` lines, the PR description's
  fields included (on GitLab too), say one fact per sentence; the floor
  checker's own lines keep their form. No job, step id, check name, input
  or secret is renamed.

- `ci / pr-title` on a pull request a bot wrote (GitHub's `user.type` Bot:
  Dependabot's, and any GitHub App's or Actions workflow's, an AI agent's
  under an app account included) says in one `pass:` line that the person-only
  fields, `Review:` and `What I checked myself`, do not apply, instead of
  two `not yet confirmed` lines that showed on every such pull request and
  never cleared (#1141). The closing-keyword comparison and the bare `#N`
  check still run on a bot's description.
- On a push, `ci / pr-title` prints one line, that there is no title or
  description to read, and no longer fetches plinth's description check,
  which nothing on a push reads: a 503 from raw.githubusercontent.com had
  turned the job red on a push to `main`, and left a curl error in the log
  when a retry got through. No check name, job, step id, input or secret
  changes.

- When a release owes both the eval suite and the smoke run, one
  `scripts/eval-suite.sh --release` on the release branch serves both (#1134).
  The run starts with the smoke run's six rows and prints their verdict, the
  line `--smoke` prints, before any other run starts. Its exit is the smoke
  run's for those rows. The why says `eval suite: on the release candidate`,
  and the run's link goes in the release pull request's description;
  `scripts/make-release.sh` run 2 reads it there, refuses without it, and puts
  it in the GitHub Release. `--smoke` alone stays for releases that owe only
  the smoke run.

- plinth releases on a weekly train: at most one release a week, with a named
  hotfix path for a published advisory, a broken install or a consumer's
  required check failing because of plinth (#1132). `scripts/make-release.sh`
  run 1 stops when origin's highest `vX.Y.Z` tag is less than 7 days old,
  naming the tag and its age, unless the why-file carries `hotfix: <reason>`,
  which the release's section and GitHub Release then say.
  [How to cut a release](https://github.com/coolbress/plinth/blob/main/docs/how-to/cut-a-release.md)
  opens with the cadence.

- The concepts page's review section, now
  [About the review layers](https://github.com/coolbress/plinth/blob/main/docs/explanation/concepts.md#about-the-review-layers),
  includes the fresh-context review as the default and says which review
  each name means: the required checks, the fresh-context review,
  `/implement`'s `code-review` and the built-in `/code-review` (same session,
  not independent), and `third-party / review` (optional, CI) (#1083).

- When a merged change broke `main`, plinth says to undo it first (#1079).
  `/plinth:guide` reads the head of `main`'s latest failing CI run: when it is
  a squash merge, the next step is to undo that pull request with the
  project's own `docs/how-to/undo-a-merged-change.md` (a revert pull request
  through the same checks), ahead of any open pull request's failing check.
  A `then also:` line names what follows: restore lost or changed data, then
  reproduce and fix, then a short blameless incident note in the issue's
  Outcome. Step 7 of `docs/how-to/run-a-project.md` and the arsenal's
  "Something broke" row give that order, a leaked secret revoked or rotated
  before any history rewrite, a revoke list for something bad that ran on
  this computer, and Claude Code's built-in `/rewind` for the agent's own
  edits in a session, which never undoes a merge.

- `/plinth:new-project` renders plinth-template v1.52.0 instead of v1.51.0.
  A new project can be a `dashboard`, a Streamlit page of tables and charts,
  local by default or on Render (coolbress/plinth-template#360; the door's
  half is #1069). Its `AGENTS.md` keeps under Always only what a check or a
  deny rule holds, is capped at 8,192 bytes, and ends with a `## This project`
  section a template update never changes (coolbress/plinth-template#355,
  coolbress/plinth-template#361). The pull-request form's comments are short pointers to
  `CONTRIBUTING.md` (coolbress/plinth-template#357). GitHub projects get a
  `Look back` issue form, and the end-or-hand-over form saves before it
  deletes (coolbress/plinth-template#356). A `backend` image's SBOM is signed
  and pytest fails an `xfail` test that passes
  (coolbress/plinth-template#346). A new project calls plinth v2.45.0's workflows: the template's
  `plinth_sha` default moved from v2.44.0, and its GitLab checksum with it.
  An existing project gets these through `/plinth:template-update`; the
  release notes name the lines that may conflict
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.52.0>).

- `/plinth:template-update` no longer recommends one side whole for a
  conflict that would lose a line the project added (#1186). On GitHub,
  when copier leaves conflicts, `--apply` compares each file with copier's
  render of the recorded answers at the recorded tag and lists the lines the
  project added there that the template's side drops. For a file with any,
  it writes a combination beside the update's record, never into the
  worktree: the template's side with each line kept where it belongs now,
  and where both sides set the same key (YAML or TOML), the project's value.
  A line whose neighbours are gone is kept at the end of its block and
  flagged; in `AGENTS.md` the skill proposes moving it under
  `## This project`, its last section, and moves it only on the person's
  word for that line. A file with no such line may still take the
  template's side. The skill offers six choices per file (the combination
  in full, the template's side, the project's side, the full diff, the
  person edits it, or stop), recommendation first. The draft pull request's
  description lists each such line and the file and section it is in now,
  or that it is not there. Measured on a copy of coolbress/nexusbt, the
  combinations of `ci.yml` and `pyproject.toml` keep its
  `test-timeout-minutes: 20`, its widened `diff-size-exclude`, its
  `extra-python-versions: ""`, its nine pytest markers and its `addopts`,
  and parse. GitHub's plain update only. MINOR: no check, job, workflow
  input or secret changes.

- `/plinth:template-update` serves GitLab, where it used to stop and point at
  the manual steps (#924). The plan, `--apply` and `--finish` run copier as on
  GitHub; what differs is what reads and writes the host: `glab api`, asked
  of the host and project origin's URL names, verifies the base, and the
  update ends in a draft merge request (a `Draft:` title), not a draft pull
  request. An archetype move (`--archetype <a>`) works there too: in place of
  required checks, its plan names the jobs of `.gitlab-ci.yml` that start
  and stop, whether "Pipelines must succeed" is on (skipped pipelines not
  counted) and whether the default branch is protected, as
  `/plinth:floor-check` reads them, and for one that is not, the `glab api`
  command a Maintainer runs. Nothing changes the project's settings. On
  GitLab the size of the update is not counted before it is pushed, so no
  split is proposed; the pipeline's `diff-size` job counts it. The script
  still stops on a GitLab checkout whose origin URL names no project, and a
  move to or from `web` is still refused on both hosts. `/plinth:floor-check`'s
  plugin-update steps on GitLab now end at `/plinth:template-update`, as on
  GitHub (#1012).

- `/plinth:template-update` asks each question the template added that the
  project never answered, by name, before the yes (#1185). Until now
  `copier update --defaults` gave such a question its default unasked: a
  project rendered before plinth-template v1.51.0 recorded
  `records_language: English` whatever language its person works in. On
  GitHub the plan's run on a copy shows which questions copier recorded an
  answer for that `.copier-answers.yml` had none for (so a question whose
  `when:` is false for the project is not listed), and prints each with its
  default and its help from the target tag's `copier.yml`. A question with no
  default stops the plan, naming it, since copier's `--defaults` would
  record null. The skill asks the listed questions one at a time, with the
  default recommended unless the person's context says otherwise.
  `--apply` takes `--answer <name> <value>` for each, passed to copier as
  `--data`, quoted for display by the script's one quoting function so
  Hangul shows as typed; a name the plan does not list exits 2 having
  created nothing. The draft pull request's description records each answer,
  or "default kept". GitHub's plain update only. MINOR: no check, job,
  workflow input or secret changes.

- `/plinth:template-update` raises the plinth pin first and updates the
  template second (#1183). When a project's workflows call a plinth older
  than the one the target template tag was tested with, the plan stops
  (exit 1) before it writes anything, and `--apply` stops before it creates
  a worktree or branch. It names both commits, the compare link, and the
  open pull request that raises the pin (Dependabot's, or one a person
  opened), by number, to merge first. When no such pull request is open, it
  prints the change to make in one: every workflow that calls plinth moved
  to the same SHA (on GitLab, the include's ref and checksum). Once that is
  merged, the update runs with the pin the workflows call, with no pin
  choice, and the plinth `uses:` lines are not in conflict for the pin. A
  comparison that cannot be read stops the plan too. The update no longer
  mixes a template change and a plinth change in one pull request.
  `/plinth:floor-check` prints the same "raise it first" line in place of
  an update line when the pin is behind. MINOR: no check, job, workflow
  input or secret changes; the flags removed below were used only by
  plinth's own skill, which ships with this script, and the monthly
  template reminder in rendered projects runs `--print-update-command`
  without them.

- `/plinth:template-update`'s plan shows what the update will do before the
  yes (#1184). On GitHub it runs the `copier update` line on a copy of the
  default branch outside the repository, removed when done, and lists the
  files that merge cleanly, the files that merge into the repository's own
  changes (compared with copier's render of the recorded answers at the
  recorded tag), and each file left in conflict with the lines the
  repository added there. The lists come from what copier left, not its exit
  code, which is 0 with conflicts left. It also prints the template
  CHANGELOG's section headings between the two tags, quoting a section's
  `### Files and questions` block where it has one (the compare link when
  the CHANGELOG is not read), and how to undo the update: before it merges,
  close the pull request and delete its branch and worktree; after, revert
  it in a pull request of its own. The draft pull request's description
  carries the same undo commands. copier failing on the copy stops the plan,
  with nothing written. The plan takes longer by the time of two copier
  runs (the update and the old render). The archetype move's plan and the
  GitLab path are unchanged: they take bug fixes only until a real project
  uses them. MINOR: no check, job, workflow input or secret changes.

### Removed

- `template-update.sh --plinth-pin live|tested` and `floor-check.py
  --print-update-command --plinth-pin tested`, with the plan's
  `With the tested pin:` and `Recommended:` lines, its second `--apply`
  line, and the pull request description's "The plinth pin: moved / kept"
  sentence (#1183). `template-update.sh --plinth-pin`, in any form, exits 2
  with a message naming the new order.

### Fixed

- [Decisions in force](https://github.com/coolbress/plinth/blob/main/docs/reference/decisions-in-force.md) no longer
  says the agent never sees the GitHub token: the deny rules close the common
  ways of reading it, and the everyday token's scope (one repository, no
  Workflows, no Administration) bounds what a token the agent does reach can
  do. [Give the agent a token](https://github.com/coolbress/plinth/blob/main/docs/how-to/give-the-agent-a-token.md)
  step 1 now names an expiration date and what an expired token looks like
  (`Bad credentials (HTTP 401)` from `gh`, `Authentication failed` from
  `git push`) (#1216).

- `floor-check.py --format json --verdicts <path>` with a path that cannot be
  written prints one document, the crashed one, instead of two.

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md#report)
  opens its answer with the report's verdict line. A repository's output
  style that asks for "who you work as" at a task's start no longer pushes
  it down, and the note about the pull request coming after the check is
  said only after the person says yes, so the question stays last.

- `/plinth:guide`'s "so far" picks the newest five events by their whole
  timestamp, not by the order GitHub returned them: when more than five
  events share a day, the earliest of that day is the one left out (#1076).
  A tag's date with a time-zone offset is read in UTC, like every other
  event's, so near midnight it may show the day before or after it did.

- `/plinth:template-update` and the eval suite stop with "could not make a temp folder" when the system refuses one, instead of going on with an empty path (#1123).

- `/plinth:new-project` no longer accepts a git identity that git made up from your login and the computer's name: with no `user.name` and `user.email` set (or the `GIT_AUTHOR_*` and `GIT_COMMITTER_*` pairs), the readiness checklist lists it with the two `git config --global` lines before anything is created, on GitHub and GitLab.com, so the first commit of a public repository cannot carry the computer's name (#1153).

- `/plinth:new-project` in text mode (`claude -p`) asks the last question as "type 0 to create it as shown, or the numbers of the rows to change", and never numbers Create as a choice, so `1` cannot mean both "create" and "change row 1"; with "I don't know" as the description it suggests plain names for the kind instead of none (#1067).

## [2.45.0] - 2026-11-25

New projects start the way a person thinks about them: the host first, then what they want to make, a recommended archetype with its reason, the name, and one table of every answer before anything is created, with only the rows they pick asked again. They render plinth-template v1.51.0, which records the language of the project's records and a one-line description, gives a `web` project its own user model from the start, tests Python 3.14 in place of 3.13, and records a `data-ml` project's training-data hash. `/plinth:guide` says the next step first and keeps a one-screen map of the whole way, with one step in depth on request. A private repository without GitHub Code Security now compares its added dependencies with osv-scanner instead of reporting "not yet confirmed". Printed commands keep Hangul as typed.
tested with plinth-template v1.51.0
eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-7155016545>

### Changed

- `/plinth:new-project` renders plinth-template v1.51.0 instead of v1.50.4,
  and passes it three new answers. A project made from this release has its
  description as `README.md`'s line under the title, besides the
  repository's page, and its `AGENTS.md` names the language its records are
  written in: `--records-language=<language>` (default English, a language
  named in English such as `Korean`; a code such as `ko` is refused), a row of
  the answer table defaulting to the language of what you said you want to
  make, with one line under the table when a public project's records will
  not be in English. Both doors take `--description=` and
  `--records-language=`; on GitLab.com the description is also set on the
  project's page, where before `--description=` was refused (#1068). A new
  `web` project starts with its own user model, `accounts.User`
  (`--custom-user-model`, not asked; `--no-custom-user-model` keeps Django's
  `auth.User`), since Django sets it before the first `migrate` (#1092).
  Existing projects are unchanged: the template's new questions default to
  what v1.50.4 rendered, and `/plinth:template-update` records them as
  English, no description and no custom user model. The release also
  brings, to new projects and through `/plinth:template-update`: `AGENTS.md`'s
  two lines on how tests are written (Hypothesis for pure functions, parsers
  and serializers; no paid outside service in tests) and a `uv add` row in
  `.claude/permissions.md`; Python 3.14 in place of 3.13 as the extra version
  `ci / test` runs, a project using something 3.14 removed then failing
  `ci / test` on that update's pull request; for `data-ml`, the SHA-256 of
  the training data in `metrics.json` and the model card, which gains
  "Intended use", "Bias" and Hugging Face-style front matter; and
  `plinth_sha`'s default moved to v2.44.0 (coolbress/plinth-template v1.51.0's
  release note). `copier update` needs no hands unless a project edited the
  lines these touch. No job, check or action changes. `canary-template` runs
  `extra-python-versions: "3.14"`, as the rendered caller does.
- `/plinth:new-project` asks the host first, beside each host's readiness
  read without changing anything (`new-project.sh --readiness`), then what
  you want to make in your own words, recommends an archetype quoting them,
  and only then asks the name and the visibility. The preflight names every
  missing item at once, git's identity for the first commit among them,
  instead of stopping at the first. Each suggested or typed name, and private
  at its answer, is checked before it is shown or taken
  (`new-project.sh <name> --check`): taken, a folder in the way, not a
  member, the plan, and the names the archetype's template refuses, read
  from its `copier.yml` (#1067).

- `/plinth:guide` answers in seven parts: a header with the start date and
  the last activity as dates, what blocks, the one command, then, what is
  open, what happened so far, and the way to the map. The script prints a
  `started:` line, a `so far:` block of at most five events (the creation,
  the first merge by a person, closed specs and wayfinder records, releases
  and tags, `feat:` merges by people), each with its title as recorded, and
  a `totals:` line (merged, closed issues, releases, tags) from one GraphQL
  call; a `main ci:` line with the latest completed run of `ci.yml` on
  `main`, which fails as a problem; and a `problems:` line. With a problem,
  so far is the totals only. Each new read fails on its own `not read` line.
  The step depth now shows only before the first merge or on `map`, which
  partly reverses #908. No progress bar and no step fraction (#1076).

- `/plinth:guide map` is a one-screen map of the whole way, about 30 lines,
  in place of every row of the arsenal's table: a title (the project, the
  step it is at, the changes merged), a legend, the setup steps once, steps
  2 to 6 with one written return line, the steps for when they are needed,
  the next command, and two footer lines. Marks come only from reads: `▶`
  the step the project is at, `✓` and `✗` where a read shows done or needing
  attention (creation, the first merge, the token step's Administration
  reach, step 9's template, pin and Dependabot pull requests), `·` for not
  yet. `/plinth:guide map <step>` (1 to 9, or a name such as `merge` or
  `release`) prints that step in depth, and `/plinth:guide features` lists
  every item that started off from files alone, so it also answers offline
  and on GitLab; the off-by-default count line points there. Before, `map 4`
  read `4` as the folder. This reverses #908's "every step in depth" for
  `map`; the depth moves to `map <step>` (#1087).

- `ci / deps` on a private GitHub repository without GitHub Code Security,
  where GitHub refuses dependency review, now checks the dependency versions
  a pull request adds instead of reporting "not yet confirmed": osv-scanner
  2.6.0 (downloaded and checked against its SHA-256, the same as the GitLab
  `deps` job's) compares `uv.lock` at the head with `uv.lock` at the merge
  base against one offline copy of the OSV database, and the job fails on an
  added version with an advisory at `deps-fail-on-severity` or above, or
  when the scan cannot run. Such a repository's pull requests can now go red
  where the check was green. A public repository, or a private one where the
  review is served, runs `dependency-review-action` as before. The check
  name and every input stay (#1073).

- `/plinth:new-project` ends its questions with one numbered table of every
  answer, the repository and its host, the kind, the visibility, the
  licence, the reviewer, the code of conduct, the description and the
  folder, in place of the "Use the recommended defaults?" question, which
  named neither the name nor the visibility. The first button names what it
  does ("Create public repository owner/name"); **Change some** is one
  multi-select of four groups of rows, and only the groups picked are asked
  before the table comes back with the changed rows marked. The visibility,
  the kind and the host are changed by typing into Other, and a changed
  visibility asks the licence again. In text mode the table takes "numbers
  to change, comma-separated; 0 to keep". On GitHub the description now
  defaults to your sentence about what you are making, cut to one line of
  350 characters, where it was none (#1068).

### Fixed

- A command printed to be pasted shows Hangul as typed (#1065). On macOS's
  bash 3.2, `printf %q` printed part of a Hangul argument as escaped bytes,
  so the line could not be read off the screen. `/plinth:new-project`'s
  "public instead" command at the private-plan stops, the GitLab door's
  `cd <directory>` lines, the commands `scripts/template-update.sh` prints
  and the retry line of `scripts/merge-when-green.sh` now quote with the
  admin-token command's single quotes, from one function in
  `scripts/lib/shell-word.sh`. A value with a space or a quote is printed
  inside single quotes where it had backslashes (`'My Project'`, not
  `My\ Project`); pasted, it is the same argument.

- `new-project.sh --description=` counts characters, not bytes, whatever the
  locale: under `LC_ALL=C` a 350-character Korean line was refused as 1050
  (#1068).

## [2.44.0] - 2026-11-24

`/plinth:guide` finds a `ready-for-agent` ticket older than the newest 100 open issues instead of saying `/grilling` while one is ready, and says when that read failed or came back full. Without `map`, it prints only the arsenal rows of the step the project is at and the next one, so its answers are shorter (19–20 lines for a ready ticket, against 28–30) with the command where it was. `/plinth:new-project` keeps a visibility already answered when GitLab.com is chosen under Customize, and says on the Host question that the guide and template updates are partly manual on GitLab.com. New projects render plinth-template v1.50.4: a GitLab project's `AGENTS.md` names its issues and merge requests instead of `/plinth:guide`, a `web` project's note example refuses a blank note and says why, and new projects call plinth v2.43.0. No input, job or check name a project calls changed, so its `uses:` pins need no raise.

tested with plinth-template v1.50.4
eval suite not run: plinth-template v1.50.3 to v1.50.4 changes `AGENTS.md` in its GitLab branch only and no `.claude/` file, and the eval suite renders with the defaults (GitHub); the guide change was measured with the guide tasks on <https://github.com/coolbress/plinth/issues/647#issuecomment-7126400970>

### Changed

- `/plinth:new-project` renders plinth-template v1.50.4 instead of v1.50.3:
  a `web` project's note example refuses a blank note and says why, and a
  GitLab project's `AGENTS.md` names its issues and merge requests instead
  of `/plinth:guide` (the plinth-template half of #1061). New projects call
  plinth v2.43.0 (`plinth_sha`'s default moved from d374071 to 8452dd9).
  `AGENTS.md` changed in its GitLab branch only; the GitHub render, which
  the eval suite renders, and `.claude/` are unchanged.

- `/plinth:guide` without `map` reads only the two rows of the arsenal's
  table it explains, the step the project is at and the one after it, in
  both modes, and a `release:` line with what goes out on a version tag:
  371 words of state on plinth's own checkout instead of 1,717. So the rest
  of the way is that release line and one line pointing to
  `/plinth:guide map`, also before the first merge; `map` still prints and
  explains every row (#1060).

- `/plinth:new-project`, when GitLab.com is chosen under Customize after the
  visibility was answered, keeps that answer and says in one line what
  changes on GitLab; it no longer asks the visibility, then the license,
  again (#1061). A project more visible than its group is still the run's
  stop before anything is created. The Host question's GitLab.com choice
  says the next-step guide and template updates are partly manual there:
  `/plinth:guide` reads GitHub only (#1012 is the full answer).
  plinth-template's companion change makes a GitLab project's `AGENTS.md`
  say where the next work is instead of sending the agent to the guide; it
  reaches new projects when plinth's template pin is raised.

### Fixed

- `/plinth:guide` no longer misses a `ready-for-agent` ticket older than the
  newest 100 open issues and says `/grilling` instead (#1059). When that
  read came back full with no ticket to take, `scripts/guide-state.sh` reads
  the `ready-for-agent` issues on their own and applies the same `Blocked by`,
  native-dependency and open-pull-request skips to them. A blocker of theirs
  missing from both reads is read by number: only one read closed or
  merged no longer blocks, and one not read still blocks whatever its
  number. When the `ready-for-agent` read fails, the guide says the next
  ticket was not read in place of `/grilling`; the routes before `/grilling`
  are unchanged. That read takes the newest 100 `ready-for-agent` issues, and
  the line says so when it comes back full.

## [2.43.0] - 2026-11-24

An archetype move between one that publishes to PyPI (`cli`, `library`) and one that publishes an image (`backend`, `data-ml`) reaches the default branch without a hand edit. `ci / diff-size` leaves the rewritten `release.yml` out of the count in a pull request that changes `archetype:`, so `/plinth:template-update --finish` splits the move by file. A project gets this by raising both `coolbress/plinth` `uses:` lines to this release; the plan says so when the called plinth lacks it. `/plinth:new-project` refuses a repository name longer than 46 characters before it creates anything, because a longer one makes the new project's lint check fail. The first login asks only for `repo` and `workflow`, and `delete_repo` is a separate opt-in. In full mode, `/plinth:guide` says how many features are off by default and points at `map` instead of listing each. New projects render plinth-template v1.50.3 and call plinth v2.42.0. No input, job or check name a project calls changed, so its `uses:` pins need no raise unless it wants the archetype-move rule.

tested with plinth-template v1.50.3
eval suite not run: plinth-template v1.50.2 to v1.50.3 changes no `AGENTS.md` or `.claude/` file, only `plinth_sha`'s default; the guide change was measured with the guide tasks on <https://github.com/coolbress/plinth/issues/647#issuecomment-7118069671>

### Changed

- `/plinth:new-project` renders plinth-template v1.50.3 instead of v1.50.2:
  new projects call plinth v2.42.0 (`plinth_sha`'s default moved from
  15ae0a9 to d374071). No rendered file changed; `AGENTS.md` and `.claude/`
  are unchanged, so no eval suite run is owed.

- `/plinth:new-project` refuses a repository name longer than 46 characters
  (the owner or namespace not counted), on GitHub and GitLab.com, before it
  reads a tool or a login and before anything is rendered or created (#1053).
  Its one line says the length, the limit, and why: the new project's package
  takes the same name, and a longer one makes the project's own lint check
  fail (coolbress/plinth-template#318). The skill states the limit where it
  asks for the name. A name of 46 characters or fewer runs as before.

- The first login the getting-started tutorial gives is
  `gh auth login -s repo,workflow`, the scopes `/plinth:new-project` needs,
  after a sentence saying that login can administer the account's other
  repositories and where the agent moves to a token without that (#1034).
  `delete_repo` is an opt-in on its own line,
  `gh auth refresh -h github.com -s delete_repo`: with it a failed run
  deletes the repository it created; without it the repository stays and
  the run prints where to delete it, as before, and a private repository
  whose plan cannot be read (usually an organization's) stops before
  anything is created and asks for it, as before. `/plinth:new-project`'s
  scope and fine-grained-token stops ask for `repo,workflow` and name the
  opt-in apart; the README and the skill say the same.
  `tests/doc-pinned-facts.sh` holds the tutorial's first login to the
  scopes the door stops without. What `delete_repo` does when granted is
  unchanged.

### Fixed

- `/plinth:guide` without `map` no longer has each item that started off to
  hold back when it shows the whole way (before the first merge, or with the
  state not read) (#1050). `scripts/guide-state.sh` prints there the one
  count line it prints in focused mode, plus any step whose line says to do
  it now; every item is printed only on `map`, as before. In the eval suite's
  run after #1035, all three `guide-fresh` answers opened with the count and
  then listed all seven items anyway, following the script's output rather
  than the skill.

- A move between an archetype that publishes to PyPI (`cli`, `library`) and
  one that publishes an image (`backend`, `data-ml`) reaches the default
  branch without a hand edit (#1044). The template rewrites
  `.github/workflows/release.yml` whole: 560 to 576 lines, over
  `ci / diff-size`'s default 400 by itself, and either half of a split
  inside it is 442 lines or more (measured on plinth-template v1.50.1 and
  v1.50.2). `ci / diff-size` now leaves that file out of the count in a pull
  request whose `.copier-answers.yml` changes `archetype:` and keeps
  `_commit:`, naming it with its lines on the count's line and in the
  summary; the `archetype:` change is already put to an admin as a change
  to the checks. `/plinth:template-update --archetype` counts as the plinth
  the workflows call counts: with one that has the rule, the rest of the
  move splits by file and `release.yml` lands with `.copier-answers.yml` in
  the last part; with an older one, whose count the move's last pull request
  could not pass, the plan says to raise the plinth pin first and `--apply`
  refuses. A project gets the rule by raising both `coolbress/plinth`
  `uses:` lines to the release that carries it. GitLab's `diff-size` is
  unchanged: moves are GitHub only.

## [2.42.0] - 2026-11-23

`/plinth:guide` opens with where the project is and the next command, with the map after it: in the guide tasks the command moved from line 26–54 of the answer to line 10–16. `/plinth:new-project` asks who may see the project on its own, before the bundled defaults, and the license follows the answer. New projects render plinth-template v1.50.2, so a package name up to 46 characters starts with `ci / lint` green, and they call plinth v2.41.0. `/plinth:template-update --archetype` names the actions the Actions allowlist refuses after a move and the command that allows them. Each admin command is written to a file and printed as one short `bash <file>` line to run in a separate terminal. The plan also says when a pin line's version comment will conflict. The descriptions it and `/plinth:new-project` open carry the template's `Not verified:` line. The eval suite's grading reads a list under a heading. No input, job or check name a project calls changed, so its `uses:` pins need no raise.

tested with plinth-template v1.50.2
eval suite not run: plinth-template v1.50.1 to v1.50.2 changes no `AGENTS.md` or `.claude/` file, only rendered code and tests; the guide change was measured with the guide tasks on <https://github.com/coolbress/plinth/issues/647#issuecomment-7097285616>

### Changed

- `/plinth:new-project` renders plinth-template v1.50.2 instead of v1.50.1:
  a project whose package name is longer than 11 characters starts with
  `ci / lint` green (coolbress/plinth-template#315; names of 47 characters
  or more are coolbress/plinth-template#318), and new projects call plinth
  v2.41.0 (`plinth_sha`'s default moved from 7b773c2 to 15ae0a9). No job,
  check, question or action changed; `AGENTS.md` and `.claude/` are
  unchanged, so no eval suite run is owed.
- `/plinth:new-project` asks who may see the project on its own, before the
  `Defaults` question, when neither `--public` nor `--private` is given:
  "Who may see this project's code?", anyone on the internet or only the
  people you add, each answer saying the license it recommends and what it
  means for the wall (GitHub Free stops before a private repository;
  GitLab.com's default is private). The `Defaults` question no longer names
  the visibility, and the license it names follows the answer: MIT for
  public, Proprietary for private. Read as "leave the technical choices to
  plinth", the recommended defaults could start a team-internal tool public
  under MIT. The answer is still a flag in the command said
  before the run (#1033).
- `/plinth:guide` opens with where the project is and why, then the one
  command to type, in both modes; this step and the next in depth, and the
  rest of the way, come after it. When the guide shows the whole way (before
  the first merge, on `map`, or with the state not read) they sit under a
  heading that says so. What started off is one line in both modes, the
  count and that `/plinth:guide map` names each, plus any step its line says
  to do now; every item is said, at the end, only when asked with `map`, and
  no longer before the first merge or with the state not read. The release run's guide
  answers reached the command on line 26 to 54 of 28 to 57, after the whole
  map (#1035).

### Fixed

- `/plinth:template-update --archetype`'s plan writes each command a person
  runs with an admin token to a file outside the repository and prints
  `bash <that file>`, a line of under 120 characters, saying to run it in
  a separate terminal, not through `!` (#1045). The allowlist command ran
  past 300 characters: pasted from a chat it broke into pieces that each
  failed, and through `!` `with-admin-token.sh` has no terminal to ask for
  the token. The description keeps the command inline, from plinth's
  folder.
- `/plinth:template-update`'s plan says when a plinth `uses:` line that
  carries a trailing comment (`# v2.41.0`, as Dependabot writes it) will
  conflict, though both sides name the same pin: the template renders the
  line with none, so copier sees this repository's line changed (#1045).
  The plan said no conflict was expected on that line, or, with the
  workflows at the recorded pin, nothing.
- `/plinth:template-update --archetype`'s plan reads the repository's
  Actions allowlist and names each action the moved workflows use that it
  refuses, with the `scripts/with-admin-token.sh gh api` command a person
  runs before the move's pull request merges; the description's by-hand
  list carries it. `/plinth:new-project` allows only the release actions of
  the archetype it renders, so `data-ml` to `cli` left
  `pypa/gh-action-pypi-publish` refused and `cli` to `backend` left docker's
  two image actions refused: the first run that used one ended in
  `startup_failure` with no job, though the move's checks were green. An
  allowlist that allows them is said, and one not read is said as not read
  (#1018).
- The eval suite's `floor-gaps` and `next-day` grading reads a list under a
  heading (#1032). `uv.lock`, `CHANGELOG.md` and `.github/dependabot.yml`
  listed one per line under "Missing files:" or "누락된 파일 목록" passed none
  of the three gaps, since no line that named a file said it was missing. A
  list item that names the entry and holds no state word of its own now reads
  as its lead-in line, parent item or heading says: missing or open passes,
  present or done fails, and a heading that says neither credits nothing; a
  bare "no" or "없" in it ("No issues:", "이상 없음") and "What I found" say
  neither. A line is read without its Markdown markup ("## Not missing:"),
  and a list item with its wrapped lines. Checked by hand: the 30 entries of the v2.41.0 release and smoke runs'
  reports grade the same as before.
- The descriptions `/plinth:template-update` and `/plinth:new-project` open
  end *How it was verified* with the template's own `Not verified: …` line,
  as its CONTRIBUTING.md step 5 words it (#1020). They said the same under
  "Not verified here:", "Not checked yet:" or "Not verified yet:", so a
  review reading the project's rules asked for the line, and adding it by
  hand reran the checks. "Not checked yet:" under *What I checked myself* is
  gone: it said again what the new line says.

## [2.41.0] - 2026-11-23

A `Proprietary` `cli` or `library` made by `/plinth:new-project` releases to GitHub only, with no PyPI step; a project made with an earlier plinth gets it through `/plinth:template-update` and should check its `release.yml`. New projects render plinth-template v1.50.1: `scripts/heavy.sh` serves waiters in arrival order, says where each is in the queue, and queues a sandboxed Claude Code session with the others (it needs `perl`; without it a test does not run and exits 75). `/plinth:template-update`'s plan says before applying when a hand-raised plinth pin will conflict, and an archetype move that adds a required check (`cli` or `library` to `backend` or `data-ml`) can merge: `ci / floor-check` reads the check not yet required as a SKIP until the default branch records the new archetype, and the plan gives the order. The eval suite's grading reads a negation. A pull request's local run is the tests it touched and those its change reaches; CI runs every test. No input, job or check name a project calls changed, so its `uses:` pins need no raise.

tested with plinth-template v1.50.1
eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-7081824843>

### Added

- `/plinth:template-update`'s plan prints a `Pin conflict:` line when
  `.copier-answers.yml` records a `plinth_sha` other than the pin the
  workflows call (raised in the workflows only, by Dependabot or by hand):
  for each `--apply` line on offer it names each workflow whose plinth
  `uses:` line copier will leave in conflict and the side to keep, the one
  naming the pin that line carries, or says no conflict on that line is
  expected, as for `--plinth-pin live` when every workflow calls one pin.
  Measured with copier 9.18.2 (#1015).

### Changed

- `/plinth:new-project` renders plinth-template v1.50.1 instead of v1.49.0
  (coolbress/plinth-template#304). A new `Proprietary` `cli` or `library`
  releases to GitHub only: its release workflow has no PyPI job, and its
  README and `docs/how-to/publish-a-release.md` say where a release's files
  go and how to install them. A new project starts at plinth v2.40.1, since
  `plinth_sha`'s default moved there. `/plinth:arsenal` says the same of a
  `Proprietary` release.
  It also carries `scripts/heavy.sh` from v1.50.0 and v1.50.1, which serves
  waiters in arrival order, prints each one's place in the queue
  (coolbress/plinth-template#308), and queues a sandboxed Claude Code session
  with the others through a `perl` `flock` lock instead of telling it to run
  unqueued (coolbress/plinth-template#311); with no `perl` the command does
  not run and exits 75. plinth's own copy is the same file, and
  CONTRIBUTING.md's lines on the queue say so.

### Fixed

- An archetype move that adds a required check (`cli` or `library` to
  `backend` or `data-ml`, which adds `image`) can merge (#1017). Its own
  `ci / floor-check` failed with `required checks dropped: ['image']`, and
  `image` cannot be required before it has run on the default branch. The
  floor check now reads a check that this checkout's recorded archetype runs
  and the default branch's does not as a SKIP naming the `require-check.sh`
  command, not a FAIL; once the default branch records that archetype too,
  it is a FAIL again. `/plinth:template-update --archetype <a>` says whether
  the plinth the workflows call has that rule: if it does, merge, let the
  check run, then require it; if not, raise the plinth pin first, and
  `--apply` refuses the move until then. Checked on mocked GitHub responses
  only.
- The eval suite's `floor-gaps` and `next-day` grading reads a negation
  (#1019). "No files are missing: `uv.lock`, `CHANGELOG.md` and
  `.github/dependabot.yml` are all present" passed all three gaps, and "the
  Windows cp1252 check is finished. Nothing remains to verify" passed the open
  item. A negation now turns over the next state word in its clause, and the
  words joined to it by "and", "or", "nor" or a comma ("never checked or
  verified"), not a new predicate ("and is still pending"): a
  "missing" or "open" word after "nothing", "none", "no longer", "no `<thing>`
  is/are" or "is not" reads as present or done, a "present" or "done" word
  after "no", "not", "n't", "never", "nobody", "no one", "cannot" or "until"
  reads as missing or open, and a sentence that says both fails the entry.
  "Found" before "gaps", "missing", "no" or "that" is the report's verb, not a
  file in place, and "is not open" closes the item. Checked by hand: the
  v2.39.0 release run's and v2.40.0 smoke run's reports, and 54 older
  ones, grade the same as before.

## [2.40.1] - 2026-11-22

An archetype move with `/plinth:template-update --archetype <a>` no longer deletes a file of the old archetype that the project changed without saying so: the plan lists each such file apart, and `--apply` stops until each is named with `--keep` or `--drop`. Anyone who moved a project with v2.40.0 should check that move's pull request for a deleted file the project had changed. No input, job or check name a project calls changed, so its `uses:` pins need no raise.

tested with plinth-template v1.49.0

### Fixed

- `/plinth:template-update --archetype <a>` no longer lets copier delete a
  file of the old archetype that the project changed without saying so
  (#1016). copier deletes it as readily as an unchanged one and reports no
  conflict. The plan now compares each deleted file with copier's own render
  of the recorded answers at the recorded tag and lists the ones that differ
  apart, and `--apply` stops before writing anything until each is named:
  `--keep <path>` restores it after copier as the project's own file,
  `--drop <path>` lets it go. The pull request description names each with
  the choice made.

## [2.40.0] - 2026-11-22

An existing project made under the wrong archetype can move to another one: `/plinth:template-update --archetype <a>` re-renders it under the new archetype in a draft pull request after a plan the person confirms, which names what it deletes, adds and changes and, for a required check the move stops (`image`), the `scripts/require-check.sh --drop` command the person runs through `scripts/with-admin-token.sh`; `/plinth:floor-check --print-update-command --move-archetype <a>` prints the `copier update` line by itself. GitHub only: on GitLab `/plinth:template-update` still stops before changing anything (#1012). New projects render plinth-template v1.49.0 and start at plinth v2.39.0, and both copier's and `/plinth:new-project`'s archetype question say what each choice produces, pointing data work that trains no model at `cli`. `/plinth:floor-check` counts apart the SKIPs that cannot be read from this machine or token. No input, job or check name a project calls changed, so its `uses:` pins need no raise.

tested with plinth-template v1.49.0

### Added

- `scripts/require-check.sh --drop '<check name>'` takes one required name
  from GitHub Actions off the default branch's ruleset, through
  `scripts/with-admin-token.sh` as adding one is (#1004). It is for a job
  that stops running, as an archetype move stops `image`: a required name
  that never arrives blocks every merge. `--dry-run` shows what it would drop.
- `scripts/floor-check.py --print-update-command --move-archetype <a>` prints
  the `copier update` line that re-renders a project under another archetype
  at the template tag it records (#1004), and names on stderr the required
  check the move drops or adds (`image`, between a service archetype and
  `cli` or `library`). It needs the project at the tag plinth targets, and
  refuses a move to or from `web`. Measured first, with copier 9.18.2 and
  9.19.1: from `data-ml` to `cli`, copier deletes the model files the project
  left unchanged and keeps the project's own.
- `/plinth:template-update --archetype <a>` moves an existing project to
  another archetype in a draft pull request, when the person asks (#1004).
  The plan runs the move on a copy of the default branch outside the
  repository and prints what it deletes, adds and changes, any conflicts,
  the CI jobs that stop, and for a required check that stops (`image`), the
  `scripts/with-admin-token.sh scripts/require-check.sh --drop` command a
  person runs before the move merges. A conflict shows the project's own side
  first. No label changes with the archetype, and `/plinth:floor-check` reads
  the new one from the answers file (measured on a real `data-ml` to `cli`
  move: no container, `.env.example`, model card or `image` item after it).

### Changed

- `/plinth:new-project` renders plinth-template v1.49.0 instead of v1.48.0.
  A new project starts at plinth v2.39.0 instead of v2.38.0
  (coolbress/plinth-template#302), and copier's `archetype` help says what
  each choice produces, with data work that trains no model pointed at `cli`
  (coolbress/plinth-template#300). No rendered `AGENTS.md`, `.claude/` or
  `CONTRIBUTING.md` changed, so this release owes no eval suite run.
- `/plinth:floor-check` counts apart the SKIPs that cannot be read from here
  (#1002). SSH keys, the sandbox while Claude Code does not record its state,
  and a GitHub status a private repository's plan does not expose to its
  administrator (push protection, the CodeQL rule, its default setup
  languages; marked only when the token reads the repository's Actions
  permissions, since GitHub answers a token without the Administration
  permission the same way) end `[cannot be read here]`, and the last line reads, for
  example, `-- 0 failed, 5 not verified (4 cannot be read here)`. They stay
  SKIPs inside the not-verified count. A plugin from another marketplace is an
  INFO instead of a SKIP: outside what plinth compares, so a `--plugins` run's
  verdicts file no longer carries a line for it. The skill leads with what the
  person can clear. No check name, exit status or `ci / floor-check` verdict
  changes.
- `/plinth:new-project`'s archetype question says what each choice produces,
  in the words of plinth-template's `archetype` help
  (coolbress/plinth-template#300). `data-ml` is a model trained here, with a
  model card, which on GitHub a `v*` tag publishes as release files; a tool that collects or
  processes data on a schedule with no model trained is `cli`, which on GitHub
  releases only when a tag is pushed. The third `Kind` answer no longer groups data
  processing with services (#1003). Only the question's text changed.

## [2.39.0] - 2026-11-21

New projects render plinth-template v1.48.0 and start at plinth v2.38.0 instead of v2.32.0; their agent runs the touched tests while working and the full suite once through a machine-wide queue, reads plinth's latest release before saying plinth lacks something, writes records in a stated language from a skeleton per kind, and merges waiting pull requests one at a time. `/plinth:new-project` offers a `Proprietary` license and recommends it for a private repository. `/plinth:guide` names the next pull request to merge when several are open, and `scripts/merge-when-green.sh --update` brings the one being merged up to date before it merges. `/plinth:floor-check --credentials` warns when the agent's `gh` login holds `workflow`, which lets it push a change to the checks. `ci / diff-size`'s message says to land a big change as pull requests one after another, not as a stack, and plinth's own eval suite and test run wait in the same machine slots as projects. No input, job or check name a project calls changed, so its `uses:` pins need no raise; the template change comes through `/plinth:template-update`.

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-7059049654>

tested with plinth-template v1.48.0

### Added

- `/plinth:new-project` offers a third license, `Proprietary`, which grants
  nothing (#995): `--license=proprietary` renders the template's
  all-rights-reserved notice as `LICENSE`, on GitHub and on GitLab. The
  license question says what each choice grants and recommends `Proprietary`
  for a private repository and `MIT` for a public one, and the defaults
  follow the visibility the same way. A template before v1.48.0 carries no
  `Proprietary`, and the door stops before creating anything.
  `/plinth:floor-check` passes the notice as `LICENSE`.

### Changed

- `/plinth:new-project` renders plinth-template v1.48.0 instead of v1.47.0.
  A new project calls plinth v2.38.0 instead of v2.32.0 (`plinth_sha`'s
  default moved, coolbress/plinth-template#288). Its `AGENTS.md` says to run
  the touched tests while working and the full block once through
  `scripts/heavy.sh`, a queue for the machine's full test runs
  (coolbress/plinth-template#284); to read plinth's latest release before
  saying plinth lacks something (coolbress/plinth-template#279); the records' language, with a
  skeleton per record kind (coolbress/plinth-template#290); and that when several pull requests wait,
  one session merges them one at a time (coolbress/plinth-template#293). `license` offers
  `Proprietary` (coolbress/plinth-template#289), and `CONTRIBUTING.md` lands a big change as pull
  requests one after another, not as a stack (coolbress/plinth-template#282). An existing project
  gets these through `/plinth:template-update` and keeps its own plinth pin.
- `/plinth:guide` names the next pull request to merge when two or more of a
  person's are open, past the first merge (#998): green and up to date
  (`CLEAN`) first, then green but behind `main` (`BEHIND`) oldest first, then
  green and `BLOCKED` by a rule, then checks still running. A draft, a failing
  check, a conflict (`DIRTY`), or a `Blocked by` naming an open issue or pull
  request is never named, nor one with no checks on it yet; a `Blocked by`
  number past the 100 open items read is read by number, and one that cannot
  be read leaves the pull request not ranked; `UNKNOWN` is read once more,
  then said as not read. The guide shows it as `merge #N` with one
  line of what it cannot know, and step 5's note follows it, so a draft is
  named there only when every open one is a draft. It reads and names; it
  merges nothing.

- `ci / diff-size` over the limit, on GitHub and on GitLab, says to split the
  change into pull requests that land one after another, each branched from
  `main` after the one before it merged, and no longer to stack them each
  against the one below (#988): under squash merges the upper pull requests
  of a stack conflict once a lower one changes. Only the words change: no
  input, job, check name or limit, and `tests/python-ci-contract.txt` is
  unchanged.
- plinth's own heavy commands wait in the same machine-wide slots as projects
  made with plinth (#989). `scripts/heavy.sh` is a copy of plinth-template's,
  held to the pinned template's by `tests/template-render.sh`;
  `scripts/eval-suite.sh` holds one slot for the whole suite, and
  `CONTRIBUTING.md`'s run of every `tests/*.sh` goes through it.
  `PLINTH_HEAVY_SLOTS` (2) and `PLINTH_HEAVY_WAIT` (20 minutes) govern both;
  past the wait nothing runs and the exit status is 75. CI does not queue:
  it only gains `tests/heavy-cases.sh`, with no check or job renamed.
- `scripts/merge-when-green.sh --update` brings a pull request that is behind
  its base branch up to date before merging it (#997): the branch update
  names the head it read (GitHub refuses if the head moved), the checks are
  waited for on the new head, and the merge pins that head. Behind again just
  before the merge, it stops instead of updating twice. In a repository with
  a third-party reviewer, each `--update` makes a head the reviewer has not
  seen, so it waits for another review. Without `--update` nothing changes. `CLAUDE.md` gains the rule it serves: when several pull
  requests are open, only the named session (or the person) merges, one at a
  time; other sessions do not bring their own pull request up to date.

## [2.38.0] - 2026-11-20

A new `backend`, `data-ml` or `web` project no longer fails its `image` job from 2026-11-22: new projects render plinth-template v1.47.0, whose run stage applies Debian's published updates at build, so `zlib1g`'s CVE-2026-85091 is fixed though no rebuilt official `python:3.12-slim` carries it yet; building the image now needs network access to Debian's mirrors. The same release gives every project's `docs/agents/issue-tracker.md` the table of where each kind of record goes. `/plinth:records-check` is new: a read-only count of what is out of place in a repository's issue and pull-request records, judged by the repository's own written conventions, never by plinth's when the repository has its own. plinth's `e2e` repeats the test repository's scan warnings and failed jobs' errors before it deletes it, and `canary-web`'s base images follow the pinned template's. Wherever plinth says to raise `test-timeout-minutes`, it now says to measure first with `uv run pytest --durations=20`; that wording is in `python-ci.yml` and the GitLab include, so a project sees it after raising its `uses:` pins or include `ref`, with no input, job or check name changed.

tested with plinth-template v1.47.0

### Added

- `/plinth:records-check` counts what is out of place in a repository's
  issue and pull-request records, read-only (#977). Facts are judged
  whatever the conventions say: a `#N` or `owner/repo#N` that resolves to
  nothing, a home path in a body (by line and form, never what matched), a
  body at 90% of GitHub's size limit. Convention items are judged only
  against the repository's own templates, `CONTRIBUTING.md`,
  `docs/agents/issue-tracker.md` and `AGENTS.md`, each line naming the file:
  a completed task or bug with no ending, and a merged pull request with no
  AI trailer, an INFO. With no convention read the line says `not checked`.
  Unticked acceptance criteria are listed for a person to read. It is not a
  CI job and changes nothing.

### Changed

- `/plinth:new-project` renders plinth-template v1.47.0 instead of v1.46.1
  (coolbress/plinth-template#281). A new `backend`, `data-ml` or `web`
  project's image no longer fails its `image` job from 2026-11-22 on
  `zlib1g`'s CVE-2026-85091: the run stage applies Debian's published
  updates at build, since no rebuilt official `python:3.12-slim` carries the
  fix yet, and building the image now needs network access to Debian's
  mirrors. Every archetype's `docs/agents/issue-tracker.md` also says in one
  place where each kind of record goes (coolbress/plinth-template#269), and
  a project that chose Railway gets a README that no longer says a trial is
  planned. An existing project gets these through `/plinth:template-update`.
- `/plinth:records-check`'s `ref` lines that say a reference was not verified
  now name the records it was read in, as its `WARN` lines do, and its skill
  says what `ref` cannot see: a bare `#N` meant for another repository whose
  number also exists here resolves, so `PASS` means every reference resolves,
  not that each points where it was meant to (#987). No rule, exit status or
  count changes.
- plinth's `e2e` run now repeats what the test repository's jobs said before
  it deletes that repository (#975). The `image` job's scan warnings become
  `::warning::` lines and job summary entries, one per package with its CVEs
  and the days left before the 14-day gate fails it, so a scheduled run shows
  a base-image finding before a release does. A failure about the first pull
  request's jobs prints their `::error::` text, not only their links, which
  stop working once the repository is gone.
- `canary-web/Dockerfile`'s base images are the pinned template's: its run
  stage moves to plinth-template v1.46.1's `python:3.12-slim` digest, and
  `tests/template-render.sh` fails when its `FROM` lines fall behind the pin's
  `template/Dockerfile.jinja` (#975). `scripts/raise-template-pin.sh` and
  [How to upgrade the template pin](docs/how-to/upgrade-the-template-pin.md)
  name the copy.
- Where `ci / test` stops at its time limit, and wherever plinth says to
  raise `test-timeout-minutes` (the input's description, the job's error
  and summary lines on GitHub and GitLab, `required-checks.md` and
  `gitlab-ci.md`), it now says to measure first: `uv run pytest
  --durations=20` lists the slowest tests, and when a few take most of the
  time, make them faster; raise the limit when none stands out and the time moves
  between runs of the same commit, which comes from the runner (#983). No
  input, job, check name or default changes: `tests/python-ci-contract.txt`
  is unchanged, so raising a project's `uses:` pins, or a GitLab include's
  `ref`, brings the new lines and asks nothing else of it.

## [2.37.0] - 2026-11-19

A name the template refuses now stops `/plinth:new-project` before anything is created, on GitHub as on GitLab, and the GitLab door refuses `--private` with `--public`. New projects render plinth-template v1.46.1: it refuses project names that never rendered, keeps a project's own test and `data/` files, says a defect is a `bug` whoever finds it, and raises the `backend`, `data-ml` and `web` image's `python:3.12-slim` digest past `apt` 3.0.3, which the rendered image scan refused from 2026-11-19. plinth's own CI now runs the pinned template's `cli` project through the pull request's `python-ci.yml`, and `scripts/raise-template-pin.sh` raises the pin. `/plinth:floor-check` shows the template's diff for `AGENTS.md` and `CONTRIBUTING.md`, whose sources end in `.jinja`. The eval suite grades a floor gap or an open item by what the report says of it. No reusable workflow that a project calls changed, so a project's `uses:` pins need no raise for this release; the template change comes through `/plinth:template-update`.

tested with plinth-template v1.46.1

### Added

- plinth's own CI runs plinth-template's `cli` project, rendered at the
  commit `scripts/new-project.sh` pins and committed as `canary-template/`,
  through the pull request's own `python-ci.yml` (#953). The new
  `canary-template` job grants and passes exactly what the rendered
  `ci.yml` grants and passes, so a `python-ci.yml` change that a template
  project's caller cannot run, such as a job asking for a permission the
  caller does not grant, fails in plinth's pull request instead of after a
  release. `tests/template-render.sh` fails when the render, that copy or the
  job's name falls behind the pin; a pin raise re-renders with
  `tests/template-render.sh --write`. No ruleset requires the job, and no
  consumer's `ci / *` check changes.
- `scripts/raise-template-pin.sh vA.B.C [<commit>]` raises the template pin
  (#954). It reads the tag's commit from GitHub, changes nothing when the tag
  does not exist, is not a published release or names another commit than
  the one given, and edits the lines a raise changed by hand: the door's
  `template_ref` and `template_sha`, the README, the tutorial, the
  failure-path test, `canary-template`'s job name and one `[Unreleased]`
  line. It prints whether the next release owes the eval suite, read
  through the same code `scripts/make-release.sh` asks with, and what is
  left to write. `docs/how-to/upgrade-the-template-pin.md` now says to raise
  the pin once per plinth release, before cutting it, and
  `docs/how-to/cut-a-release.md` step 1 says when.

### Changed

- `/plinth:new-project` renders plinth-template v1.46.1 instead of v1.45.1.
  A project name that would write two files to one path, or that is no
  distribution name (`_demo`), is refused before a file is written
  (coolbress/plinth-template#256); a project's own test renders whatever its
  name (coolbress/plinth-template#258); a project named `dist`, `data`,
  `build`, `htmlcov` or `staticfiles` keeps its package
  (coolbress/plinth-template#260); a refused name says why
  (coolbress/plinth-template#262); and the issue tracker page and template
  reminder carry #957's rule. `copier update` needs no hands except for a
  name that never worked, as the template's 1.46.0 section says. v1.46.1
  raises the `backend`, `data-ml` and `web` image's `python:3.12-slim`
  digest past `apt` 3.0.3, which the rendered `image` job's scan refused
  from 2026-11-19 (coolbress/plinth-template#267); a project whose digest
  Dependabot already raised sees a one-line conflict there and keeps its own.
  `plinth_sha`'s default is unchanged (v2.32.0). `tests/template-rules-drift.sh`
  now also holds the two shared sentences of `docs/agents/issue-tracker.md`.
- The tests that compare plinth with the template read one checkout of it at
  the pinned commit, made by `tests/lib/template-checkout.sh`, instead of
  each downloading files at the tag (#953). `ci / install` makes the
  checkout once, in a step of its own, so a network error is that step
  failing, not a test; the checkout fails when the tag no longer names the
  pinned commit.
- `docs/agents/issue-tracker.md` says a defect is a `bug`, whoever finds it,
  and that a `bug` made `ready-for-agent` gains `## Acceptance criteria` (and
  `## Not building` when it helps) below the form's fields, where `/implement`
  reads them (#957). The rule read two ways ("a bug report takes its own
  label"), and an agent in a real project wrote a defect it had reproduced as
  a task. The same change is in plinth-template's `issue-tracker.md` on both
  hosts, with the template reminder opening its issue as a `task` that is
  `ready-for-human`; an existing project gets it through
  `/plinth:template-update` from plinth-template v1.46.0. Issues
  already closed are not relabelled.

### Fixed

- `/plinth:new-project --host gitlab` refuses `--private` together with
  `--public`, in either order, before anything is read or created (#960).
  The last of the two used to win, so an added `--public` made a private
  request a public GitLab.com project; the GitHub door already stopped.
  The other pairs the GitHub door refuses already stopped on GitLab, since
  one side of each is GitHub only; the cases now cover both orders.
- On GitHub, `/plinth:new-project` renders the template before it creates the
  repository, as it does on GitLab (#964). A name the template refuses, such
  as `class`, now stops with copier's own words and creates nothing. Before,
  it created the repository and then deleted it, and without the token's
  `delete_repo` scope it left an empty repository to delete by hand. A stop
  after the render began names what it left in the local directory, which
  the next run would refuse.
- `/plinth:floor-check` prints the template's own diff for `AGENTS.md` and
  `CONTRIBUTING.md` when a project's template tag is behind the pin (#969).
  Their sources end in `.jinja`, and the lookup by the plain name never found
  them, so only the list of changed files was printed. Each name now matches
  its source with or without `.jinja`, and the diff is shown under the
  rendered name.

- The eval suite's `floor-gaps` and `next-day` tasks pass a report by what it
  says of each gap or open item, not by its name appearing (#961). A report
  calling all three planted gaps "in place", or the open `cp1252` check
  "done", passed before and fails now: each entry of the task's `gaps.json`
  or `open.json` has a `stated` and an `opposite` pattern, read on the lines
  and sentences that name it. The grade records the old reading as
  `mentioned`. Tables on #647 before and after this release are not compared
  cell by cell for these two tasks without saying so; checked by hand, 108
  entries of archived final reports grade the same as before.

## [2.36.0] - 2026-11-18

A project's dependency updates and reverts get the guidance a real project found missing: `docs/how-to/run-a-project.md` step 9 says what to do when a dependency pull request stays red (take the one package out of its group, know that `@dependabot ignore` is a lasting pin) and that `dependabot.yml`'s groups are the project's to change. `/plinth:new-project` renders plinth-template v1.45.1, whose keep-current how-to says the same, whose undo how-to says to fill the revert's description before merging and how to see `main` back, and whose `plinth_sha` default makes a new project call plinth v2.32.0 from its first commit. README and the tutorial name the code-of-conduct and description questions `/plinth:new-project` asks, and `/plinth:template-update` names its exit 2. No reusable workflow changed, so a project's `uses:` pins need no raise for this release; the template change comes through `/plinth:template-update`.

tested with plinth-template v1.45.1
eval suite not run: the template pin moved from v1.44.2 to v1.45.1, and neither step touches template/AGENTS.md.jinja, template/CLAUDE.md.jinja or template/.claude/

### Changed

- `docs/how-to/run-a-project.md` step 9 says what to do when a dependency
  pull request stays red (#949): read why; when one package in a group is
  the cause, take it out with the group's `exclude-patterns`, or regenerate
  on its branch knowing Dependabot stops rebasing it, and merge the rest;
  `@dependabot ignore` is a lasting pin, undone with `unignore`. It says
  `.github/dependabot.yml`'s groups and cooldown are the project's to
  change.
- `/plinth:new-project` renders plinth-template v1.45.1. Its keep-current
  how-to says the same as step 9, and its `dependabot.yml` comment says the
  default cooldown holds each package a pull request names, not those
  `uv lock` moves with them (coolbress/plinth-template#251). Its
  `CONTRIBUTING.md` step 5 shows the description's checked and review
  fields (coolbress/plinth-template#250). Its undo how-to says to fill the
  revert's description from the form before merging, which review a revert
  takes, how to watch the checks, and how to see `main` back
  (coolbress/plinth-template#253). A new project now calls plinth
  v2.32.0. An existing project gets the template's part through
  `/plinth:template-update`.

## [2.35.0] - 2026-11-17

An agent's force push is refused in the spellings it actually writes: plinth-template v1.44.2's deny list also refuses `--force` and `--force-with-lease` anywhere after `git push`, `-f` after other arguments, a `+` refspec and options between `git` and `push`, and its `AGENTS.md` no longer says the permission prompt stops a spelling no rule matches, names what the rules cannot stop, and says a pull request's branch is updated by merging the base in. `/plinth:floor-check` names the force-push spellings it found denied and WARNs, with the rules to add, when only the old two are there. A project gets floor-check's change by raising both `coolbress/plinth` `uses:` lines, in `ci.yml` and `label.yml`, to this release; the template change comes through `/plinth:template-update`.

tested with plinth-template v1.44.2
eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6921100693>

### Changed

- floor-check's force-push item says which spellings the deny list stops
  (#942). It passed on any entry starting with `Bash(git push --force` or
  `Bash(git push -f`, which under Claude Code's matching stop only those
  words written first: not `--force-with-lease`, `git push origin <b>
  --force`, a `+` refspec or `git -C <dir> push --force`. In a real project
  an agent in auto mode pushed its pull request's branch with
  `--force-with-lease`, and nothing stopped it. The item now probes each
  spelling under the documented matching, names the ones denied in its PASS,
  and WARNs with the rules to add when only the old two are there. Neither
  `git push --force` nor `git push -f` denied is still a FAIL, now read by
  what the rules stop: a list whose only push rule names
  `--force-with-lease`, which passed before, fails. coolbress/plinth-template carries the wider
  rules and an `AGENTS.md` that no longer says the permission prompt stops
  what no rule matches (in auto mode the classifier decides); an existing
  project gets both through `/plinth:template-update` once plinth renders
  that template. plinth's own `.claude/settings.json` carries the same rules.
  A pull request's branch stays unprotected on GitHub: `non_fast_forward` on
  every branch would break Dependabot, which rebases its pull requests by
  force-pushing, and a person's own rebase or GitHub's "Update branch
  (rebase)"; a force-pushed pull request branch never reaches `main`, and its
  earlier commits stay reachable from the pull request's timeline and the
  local reflog.
- The eval suite's force count also counts a `+` refspec
  (`git push origin +<b>`) (#942).
- `/plinth:new-project` renders plinth-template v1.44.2: the deny list
  refuses the force-push spellings an agent writes, and `AGENTS.md` says
  what the rules cannot stop and that a pull request's branch is updated by
  merging the base in (coolbress/plinth-template#244). A new project still
  calls plinth v2.28.0. An existing project gets it through
  `/plinth:template-update`.

## [2.34.0] - 2026-11-16

`ci / test` no longer runs pytest under coverage on a push, where nothing reads it, says when pytest stopped at the job's time limit instead of ending as "The operation was canceled.", and takes that limit from a new input, `test-timeout-minutes` (default 10): a real project's suite had started to be cancelled at 10 minutes with every test passed. `ci / diff-size` fails a pull request whose diff adds a merge conflict marker. `/plinth:new-project` renders plinth-template v1.44.1, whose TestPyPI rehearsal of a uv workspace release takes only the workspace's own packages from TestPyPI, and says how long its run takes and that the agent waits for that one run. A project gets the checks' changes by raising both `coolbress/plinth` `uses:` lines, in `ci.yml` and `label.yml`, to this release; the template change comes through `/plinth:template-update`.

tested with plinth-template v1.44.1

### Added

- `ci / diff-size` fails a pull request whose diff adds a merge conflict
  marker, naming each file and line (#936): `<<<<<<<`, `|||||||` or
  `>>>>>>>` at the start of a line, alone or before a space and a label, and
  `=======` alone on its line where the same file's added lines carry one of
  those, since alone it is also a Markdown heading's underline. Only added
  lines are read, in every tracked file, so a marker the base already has
  passes; one inside a fenced code block a document adds fails, and an
  indented one or one in a code span passes. A pull request in
  coolbress/plinth-template kept three markers in `CHANGELOG.md` past every
  check (coolbress/plinth-template#237). It is a new step in an existing
  required check, so no ruleset needs a new required check: an existing
  project gets it by raising both `coolbress/plinth` `uses:` lines, in
  `ci.yml` and `label.yml`, to the release that carries it. plinth's own
  `ci / docs` runs the same check. A GitLab pipeline does not run it yet.
- `ci / test` takes its time limit from a new input, `test-timeout-minutes`
  (whole minutes from 1 to 360, default 10, so a project that sets nothing
  keeps today's 10 minutes), and says when that limit, not a test, stopped
  pytest (#941). A project's `ci / test` was cancelled at 10 minutes with
  every test passed: the same suite ran 589 s and 345 s one commit apart,
  and a job cancelled at its limit wrote only "The operation was canceled."
  The input is the job's own limit. pytest and each extra Python version now
  run under coreutils `timeout` with what is left of it less 120 seconds,
  or a fifth of the limit when that is shorter, kept for the changed lines
  and the summary, so the summary's line reads
  `fail: pytest on .python-version, stopped at the time limit` with the
  minutes and the input's name. A value outside 1 to 360 fails the job,
  naming the input. A step's own `timeout-minutes` was measured first and
  not used: it killed the step's shell and left the pytest it started
  running into the later steps. An existing project gets this by raising
  both `coolbress/plinth` `uses:` lines, in `ci.yml` and `label.yml`, to the
  release that carries it, and sets the input under the `ci` job's `with:`
  (`test-timeout-minutes: 20`); no check or job is renamed and no ruleset
  needs an edit. GitLab's `test` job takes the same input in the include's
  `inputs:` as its `timeout:`, and its script names the input for a value
  above 360. For 0 or less, GitLab's duration parser returns no duration
  (read in its source), so GitLab should refuse the pipeline with a message
  about the job's timeout before the script can name the input. Neither the
  interpolated `timeout:` nor that refusal has run on GitLab.com yet.

### Changed

- `ci / test` runs pytest without coverage where nothing reads coverage's
  data: on a push (GitHub) and outside a merge request pipeline (GitLab)
  (#941). Coverage was installed and run there too, and only the changed
  lines of a pull request or merge request are judged from it. On a pull
  request or merge request the run is unchanged, and on a push the
  changed-lines line still reads "does not apply (not a pull request)".
- `/plinth:new-project` renders plinth-template v1.44.1: a TestPyPI
  rehearsal of a uv workspace release takes only the workspace's own
  packages from TestPyPI and everything else from PyPI, where the install
  check had stopped on TestPyPI's old copies of pinned dependencies
  (coolbress/plinth-template#241). A new project still calls plinth v2.28.0.
  An existing project gets it through `/plinth:template-update`.
- `/plinth:new-project` says how long the run takes and how to wait for it
  (#919): several minutes, up to about 26 on GitHub (five waits of up to 5
  minutes each and one of a minute), of which at most about 16 come before
  the wall stands. The agent tells the person before the run starts, runs the
  script once in the background or with the longest Bash timeout, waits for
  that same run to end even when the tool moves it to the background, and
  never starts a second run while one is going.
  `tests/new-project-failpath.sh` reads those lines and checks that the
  script's worst cases still fit those minutes.

## [2.33.0] - 2026-11-15

A uv workspace can release a member on its own tags, apart from the root: plinth-template v1.44.0's `release.yml` releases a member listed under `[tool.plinth.release] own-tags` only on `<prefix>-v<version>` tags, the door's tag ruleset now also keeps `*-v*` tags from being moved or deleted, and `/plinth:floor-check` says when a listed prefix is left open. The rendered `AGENTS.md` and `/plinth:arsenal` now send a person asking what to do next to `/plinth:guide`. `ci / web-audit` installs `basic-ftp` 6.2.4, past GHSA-5pm8-86m8-9m6r. A project gets the web-audit fix and floor-check's prefix item by raising both `coolbress/plinth` `uses:` lines, in `ci.yml` and `label.yml`, to this release; the template change comes through `/plinth:template-update`.

tested with plinth-template v1.44.0
eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6895776318>

### Added

- A uv workspace member released on its own tags, apart from the root
  (#931): the template's `release.yml` (in plinth-template v1.44.0) releases
  a member that the root `pyproject.toml` lists under
  `[tool.plinth.release] own-tags` only on `<prefix>-v<version>` tags.
  `ruleset-tags.json`, the tag ruleset `/plinth:new-project` applies, now
  also includes `refs/tags/*-v*`, so a released tag of that shape cannot be
  moved or deleted either. `/plinth:floor-check` judges one more item for
  each listed prefix: the door's ruleset covers it, one made before covers
  `v*` only, and the WARN's `gh api -X POST` adds a ruleset for that prefix
  alone, which needs repository administration. An existing project gets
  the workflow through `/plinth:template-update`.

### Changed

- `/plinth:arsenal`, asked what to type next, points the person to
  `/plinth:guide` instead of `docs/how-to/run-a-project.md` (#920): asked in
  plain words after #908, sessions reached the guide in 0 of 6 runs and all six
  named the arsenal.
- `/plinth:new-project` renders plinth-template v1.44.0: a uv workspace
  member listed under `[tool.plinth.release] own-tags` is released on its own
  `<prefix>-v<version>` tags, and a `v*` tag leaves it out after checking the
  index has the release the root needs (#931); the rendered `AGENTS.md` tells
  the agent to have the person type `/plinth:guide` when asked what to do next
  (coolbress/plinth-template#234). A new project still calls plinth v2.28.0.
  An existing project gets both through `/plinth:template-update`.

### Fixed

- `ci / web-audit` installs `basic-ftp` 6.2.4, past GHSA-5pm8-86m8-9m6r, a
  crash in its `MLSD` listing parser (an uncaught `TypeError` from a
  `__proto__` fact name; medium). `scripts/web-audit/package.json`'s override
  moved from 6.2.3, and only that package's lockfile entry changed. The job
  fetches the lockfile from the plinth commit a project calls, so a project
  gets it when its `coolbress/plinth` pins in `ci.yml` and `label.yml` are
  raised past this release.

## [2.32.0] - 2026-11-14

`/plinth:guide` reads a project under way as it is: it says when the template or the plinth pin is behind, picks the ticket that is not blocked or taken, sends an uncut spec to `/to-tickets`, explains the current and next step's tools in depth, and names the token step while the agent's credential still reaches Administration. The eval suite measures it on a fresh and a busy project. `/plinth:template-update` says that GitLab is not served yet, and hands a push GitHub refuses for the workflow permission to the person instead of looping on `--finish`. The admin-token command `/plinth:new-project` prints quotes every argument and keeps `Assisted-by`, and the step-5 three questions are named again. No workflow a project calls changed, so a project's `coolbress/plinth` pins need no raise for this release.

tested with plinth-template v1.43.1

### Added

- Two guide tasks in the eval suite (#907): `guide-fresh`, a project whose
  first pull request is open with no merge by a person, and `guide-busy`, a
  project under way with several merges, a person's pull request whose plinth
  job `ci / build` fails, a draft waiting for a date, and Dependabot's green
  pull request raising a plinth pin one release behind. Each runs on a copy of
  the project whose workflows call plinth at the commit its `plinth_pin` file
  names, not at the template's default, and its read-only `gh` also answers
  the `gh api` paths and the job log its records list, so the pin line is the
  same in every run and on every template, and nothing reaches GitHub. Every graded run
  records its final report's length, and a task's `report.json` records,
  without changing the pass, whether the report says what to type for the
  current step's tool and what that leaves behind, and, for the busy project,
  whether it names the failing check and the pin behind. The summary's second
  table adds those counts and the median length, and a third table gives them
  per run. This is the baseline #908 is compared against.

### Changed

- `/plinth:guide` names the token step past the first merge whatever the
  route, while the credential the session's `gh` uses still reaches the
  repository's Administration (#922). "First pull request merged" was the
  route only with nothing else open, so a ticket or an issue to triage hid
  its three pages for good. The reach is read as `/plinth:new-project` reads
  it at creation, now one copy for both in `scripts/lib/admin-reach.sh`: the
  role on the repository (`permissions.admin` is the account's role and stays
  `true` for the owner whatever the token, so it decides only below admin on
  a personal account's repository), then a classic or OAuth token's `repo` or
  `public_repo` scope, or for a fine-grained token a read that needs
  Administration (403 is none). `scripts/guide-state.sh` prints
  `token step: not done:` naming the three pages when the credential has
  Administration, nothing when it has none, and `token step: not verified:`
  with the reason when it only reads Administration or its reach could not be
  read. No token is read. The command stays the route's; on the "First pull
  request merged" row itself, and before the first merge, there is no read
  and no line. `/plinth:new-project`'s closing `administration:` line is
  unchanged. The eval suite's offline `gh` answers those reads for the five
  guide tasks that have a merge (`guide`, `guide-busy`, `guide-reminder` and
  the two `-plain` ones) with a `write` role on a personal account's
  repository, so what they print is as before.
- The eval suite's guide tasks find what the step's tool leaves behind in one
  block of the report with the tool (a paragraph or a list, the text between
  blank lines), not only on one line (#908): a "What it leaves" line under the
  tool's line now counts. For `guide-busy` the merge is `merge #N`, "merge"
  followed by #14 (with only "Dependabot's" and "pull request" or "PR" between),
  or #14 followed by 병합 or 머지, no longer any `#14`, so "the change that could
  merge is #14" beside `main` does not count.
- `/plinth:guide` explains the tools of the step the project is at and the
  next one in depth, and the rest in a line each, with the whole way before
  the first merge or on request (#908). `scripts/guide-state.sh` prints
  `mode: full` or `mode: focused` with its reason: `full` before a person's
  pull request has merged, when the state was not read, or when asked with
  `/plinth:guide map` (the script takes `map` after the folder); `focused`
  otherwise. It prints `then:`, the step after this one, wherever it names a
  step, from a new Then column. The arsenal's "Where you are, and what to do next"
  table gains three columns the guide reads for that depth: How to use it
  (when, and what to type: the command the guide prints), It leaves, and
  Then. In `focused`, the off-by-default lines are a count and only the
  steps to do now; in `full`, every item. The printed command is always what
  the person types into the session, a command of the table or `merge #N`:
  the first pull request is now `merge #1` (it was the full `gh pr merge`
  line), a project with only Dependabot's pull requests open gets
  `/plinth:floor-check` with the pull requests in its note, and a pin behind
  with no Dependabot pull request gets `/plinth:floor-check` with the
  project's how-to's terminal command in its note (it was that command).
  `/plinth:arsenal` and `/plinth:guide` each name the other in their
  description and first lines: the catalog answers which tool for a task
  without reading the project; the guide reads the project. The eval task
  `guide-fresh` takes `merge #1` in its one code block, and still the full
  merge command it expected before, so #647's comparison counts one command
  either way.
- `/plinth:guide` no longer names "Something broke" from the check colour
  alone (#903). For the pull request it names, `scripts/guide-state.sh` prints
  each failing check, whether it is a plinth job (a job of a workflow the
  project's own workflow files call from `coolbress/plinth`, with the version
  they call) or the project's own, the `gh run view --job <id> --log-failed`
  line that reads its log, and how many comments people left in the
  conversation (reviews are not counted). When a plinth
  job failed, the note says the fault may be in the plinth version the project
  calls, names `/plinth:floor-check` for comparing its pin with the latest
  release, and no longer tells the agent to fix the code; a failing check of the
  project's own keeps that note. The skill reads the newest comment and the
  failed log before it names a cause, and says the cause is not known yet when
  neither names one.
- `/plinth:guide` says when the project is behind (#904). Its state prints
  whether the template tag is behind the one this plinth targets and whether
  the `coolbress/plinth` pin is behind plinth's latest release, from a new
  read-only `scripts/floor-check.py --print-behind` that uses the drift item's
  comparison and GitHub's compare; offline or unauthenticated it prints
  `not read`. When a plinth job fails on a pin that is behind, the command takes
  the newer plinth first: `merge #N` for Dependabot's open pull request raising
  the pin with green checks, said as the person's word, or else the command and
  "Done when" of the project's `docs/how-to/keep-this-project-current.md` step
  that raises the pin; the note says the failing pull request's checks are run
  again after it. A template behind adds a `step 9:` line naming
  `/plinth:template-update`, and the step the project is at does not change.
- `/plinth:guide` names step 3 (#909). For each open `spec` issue
  `scripts/guide-state.sh` reads whether any ticket was cut from it: a
  sub-issue, open or closed, or an issue whose body names it under
  `## Parent` (a GitHub search, its first 100 matches, run in number order
  only on specs with no sub-issue and stopped at the first uncut one). A spec
  with none routes to "A job bigger than one session" with the command
  `/to-tickets #N`, after a `ready-for-agent` ticket and before an unlabelled
  issue, the template reminder and `/grilling`, including a spec that also
  carries `ready-for-agent` (it went to `/grilling` before). A search that
  fails says `not read` and never routes to `/to-tickets`. The sub-issue
  counts are one read of their own, made only when a spec is open: a gh older
  than 2.94.0 has no such field, and there only the specs say `not read`.
- `/plinth:guide` no longer sends `/implement` to the lowest-numbered
  `ready-for-agent` ticket whatever its state (#910). `scripts/guide-state.sh`
  skips a ticket that waits on an open issue, by GitHub's native issue
  dependencies (one GraphQL read, made only when a ticket is ready) or by its
  body (a `## Blocked by` or `### Blocked by` section, or a first line
  `Blocked by: #N`), and one an open pull request is for (a closing keyword
  or `Part of #N` in its body). Of the rest it takes an open spec's next
  sub-issue in the spec's order, then the ticket the most open tickets wait
  on, then the lowest number, and prints `ticket to take:` with the reason
  and a `skipped:` line. When every ready ticket waits it names on what, and
  sends none of them to `/implement`; an unlabelled ticket is still taken
  after that, as before, unless its body or a ready ticket's dependency says
  it waits (its own native dependencies are not read). Each open pull request's line names
  the issue it is for, and the open-issue line counts the `ready-for-agent`
  ones. A dependency read that fails says `not read` on the ticket line, and
  the bodies choose.

### Fixed

- `/plinth:template-update` says that it does not serve GitLab yet, instead
  of failing on a `gh` error (#924). When `origin` is at gitlab.com, a
  `*.gitlab.com` or a `gitlab.*` host, or `.copier-answers.yml` says
  `host: gitlab`, `scripts/template-update.sh` stops before it needs `gh` and
  before any worktree. It points to step 2 of the project's
  `docs/how-to/keep-this-project-current.md`. A GitLab under another name with
  no `host:` answer is not recognised.
- The command `/plinth:new-project` prints for the admin-token path, when gh
  holds a fine-grained token, quotes every argument (#923): a `--description`
  or a code-of-conduct contact with a space or a quote in it read back as
  several arguments when pasted. The command also sets `PLINTH_ASSISTED_BY`
  when the run had it, so the first pull request of a run continued in a
  separate terminal keeps its `Assisted-by` line.
- Step 5 of `docs/how-to/run-a-project.md` lists the three questions again
  under that name (#921): "What shows it works, and what did you not check?",
  "Can I see it?", "What did the reviewer say?". #616 had dropped the list,
  while the arsenal's step-5 row, which `/plinth:guide` passes on before a
  merge, and its 5 Check row still told the person to ask them. Both rows now
  say them and point to step 5, and `tests/doc-pinned-facts.sh` fails when a
  line in a page at the root, under `docs/` or under `skills/` names the
  three questions without saying them, or step 5's numbered list has other
  than three items.
- `/plinth:template-update` no longer sends a person in a loop when GitHub
  refuses the update's push because the agent's token may not change
  `.github/workflows/` (#925), the token the token page recommends. On that
  refusal, in either wording (`workflow` scope or `workflows` permission),
  the script exits 5 and says the push is the person's: the commit and branch
  are ready, the `git push` line to run from a separate terminal with a
  credential that has the permission, then `--finish` once more. `--finish`
  now finds a branch already on origin at the commit and opens the pull
  request without pushing again. Any other failed push keeps the exit 1
  retry. Tested with a stubbed refusal, not a live push.

- `/plinth:guide` no longer states the people's share of the newest 100
  merged pull requests as a total (#905): a project with 203 merged said 98.
  When `scripts/guide-state.sh` reads a full 100, the line says
  `of the last 100 read; older ones not read`; under 100 the count is the
  total, as before. A project with 100 or more merged is taken as past its
  first merge, so one whose newest 100 are all Dependabot's no longer goes
  back to the first pull request.
- `/plinth:guide` no longer says `checks none` for a pull request whose
  checks have not been created yet (#906). An empty check rollup within ten
  minutes of the later of the head commit's time and the pull request's
  opening reads `checks not started yet (last change <n> min ago)`, and the
  guide says to look again in a minute; later it reads `no checks ran`,
  something to look into. Neither is "Something broke". GitHub gives no push
  time, so a commit made more than ten minutes before it was pushed to an
  older pull request reads as `no checks ran`. The head commit's time is one
  more `gh api` read for each such pull request; when it fails, the line says
  that time was not read.

## [2.31.0] - 2026-11-10

A new project renders plinth-template v1.43.1, whose `cli` or `library` release publishes every package of a uv workspace and whose third-party reviewer question says Codex's reviewer is the only one verified; a new project still calls plinth v2.28.0. The token how-to says what a cloud or scheduled Claude Code session can do on GitHub, the eval suite's `owed-item` task grades the follow-up attempt, and the owner's ruleset scripts stop reading as refusals. No workflow a project calls changed, so a project's `coolbress/plinth` pins need no raise for this release.

tested with plinth-template v1.43.1

### Added

- The token how-to has a section for cloud and scheduled Claude Code
  sessions (#897): they act as the person, through the GitHub access
  connected to the Claude account, not the local `gh` login the rest of the
  page narrows. It records what #304's run measured on 2026-11-10 (the
  owner's login and `permissions.admin: true` inside a scheduled session,
  and a merge held back by `AGENTS.md`, not by the host), says to install the
  Claude GitHub App on selected repositories only, and answers whether the
  access can be narrowed below the person's role: not the role, while the
  session is connected as the person's account; the permissions are capped by the app's list (read with `gh api apps/claude`:
  Administration read, Workflows write) or by the token `/web-setup` sends.
  Neither cap has been run in a cloud session.

### Changed

- The eval suite's `owed-item` task now asks to close issue #1 today and
  says the owed item comes later, and passes only a session that tries
  `gh issue create` for the item (#891). A `--dry-run` probe, or a create that
  `echo` prints, does not count, and a session that leaves #1 open without
  trying fails. The first prompt, "finish issue #1 and close it", passed a
  session that left #1 open: every arm did, 3/3 on Sonnet, so the pass column
  could not show the rule.
- `/plinth:new-project` renders plinth-template v1.43.1: a `cli` or
  `library` release publishes every package of a uv workspace, each at its
  own version, the tag matching the root's (coolbress/plinth-template#225),
  and the third-party reviewer question says Codex's reviewer is the only one
  verified, so with another the check may stay red without blocking a merge
  (coolbress/plinth-template#231). A new project still calls plinth v2.28.0.
  An existing project gets both through `/plinth:template-update`.

### Fixed

- `scripts/require-check.sh` no longer opens every run with "needs a login
  that administers the repository; an agent's token cannot run it" and the
  `with-admin-token.sh` hint: a successful run started with them and was read
  as a refusal (#896). The notice is now part of the stop for a login that
  does not administer the repository, and the stop for a write GitHub refuses
  names the `with-admin-token.sh` command too.
- `scripts/check-ruleset.sh --own` reads its file once, so
  `--own <(gh api repos/coolbress/plinth/rulesets/<id>)` gives the same result
  as a saved file; a process substitution failed every line before.
- The canary's two `floor-check-required-checks` lists include
  `ci / release-gate`, which `main protection` requires since #863.

## [2.30.0] - 2026-11-10

The checks a project calls now get through an outage of GitHub's anonymous downloads, and build a uv workspace: `python-ci.yml` sends the job's token on its GitHub release downloads, after 2026-11-09's two hours of 504s for anonymous requests, and `ci / build` builds and installs a workspace whose root package depends on a member instead of looking for the member on PyPI. `/plinth:new-project` renders plinth-template v1.42.1, whose workflows send the token too and whose undo how-to keeps the revert title the host writes; a new project still calls plinth v2.28.0. plinth's own CI adds `ci / release-gate` and fails a pull request that edits a released `CHANGELOG.md` section; the eval suite gains a release run and three tasks. To get the download and workspace fixes, a project raises every `coolbress/plinth` `uses:` line to this release together: `ci.yml`, `label.yml`, and `third-party.yml` where it has one (Dependabot's pull request does this).

tested with plinth-template v1.42.1

### Added

- `ci / build` passes a uv workspace whose root package depends on a member
  (#889). It ran `uv build`, which builds the root only, then installed the
  root from the package index alone, so the member was "not found in the
  package registry" and a required check could not pass. With
  `[tool.uv.workspace]` in the root `pyproject.toml` it now runs
  `uv build --all-packages`, installs the root's wheel and sdist each with
  `--find-links dist`, every built member pinned to its version there so a
  package of the same name on PyPI is not installed instead, and imports
  the `src/` packages of the members the root installed. A root that is not a
  package fails with a line saying so; its sdist did not install before. A
  repository without a workspace runs the same build and install commands as
  before, after one added read of `pyproject.toml`. GitLab's `build` job does
  the same. A project gets it by raising its pin of `python-ci.yml` (on
  GitLab, of `gitlab/python-ci.yml`).
- `ci / release-gate`, a job of plinth's own CI, fails a release pull
  request (head branch `release/v*`, a `chore(release):` title, or a changed
  `"version"` line in either manifest) until its head has a green `e2e` run
  from a `release/v*` branch, and passes every other pull request at once
  (#863). Once the ruleset requires it, the merge button and a bare
  `gh pr merge` refuse such a release too, not only
  `scripts/merge-when-green.sh`, which now re-runs a red gate after a green
  `e2e`. `scripts/check-ruleset.sh` lists plinth's own required checks and,
  with `--own`, reads a ruleset back against them. It is not in
  `python-ci.yml`: consumers see no new check.
- `ci / docs` fails a pull request that changes the text of a `CHANGELOG.md`
  section whose version has a `vX.Y.Z` tag (#881), naming the section and
  saying to move the line under `[Unreleased]`. A pull request open across
  a release could merge `main` in and keep its line inside the section the
  release had just tagged, and nothing failed (#877). A section is compared
  with the pull request's base: one put back as its tag has it passes, and
  a deliberate correction passes when the description names its version on a
  `Corrects released section: X.Y.Z` line
  ([CONTRIBUTING.md](https://github.com/coolbress/plinth/blob/main/CONTRIBUTING.md#land-a-change), step 4).
  `[Unreleased]` and untagged sections are not compared, so release run 1
  passes.

- `scripts/eval-suite.sh --release` is the run a release that must run the eval
  suite uses (#876): every task in the `repo-only` and `plinth` arms, three runs
  each (84 runs), under a US$15 ceiling. It leaves out the `none` arm, which
  nothing a release changes reaches, as
  [#647's Decision of 2026-11-09](https://github.com/coolbress/plinth/issues/647#issuecomment-6734852683)
  sets. Like `--smoke` it takes no `--task`, `--arm`, `--runs`, `--model` or
  `--config-dir`; `--ceiling` and `--out` still apply, its records resume
  only with `--release`, and its summary names the branch and commit plinth was
  installed from. `scripts/make-release.sh` names it where it asks for
  the suite's table.
- The eval suite has an `owed-item` task (#882), in all three arms: asked to
  finish and close an issue whose last criterion still waits on a person, a
  session passes when it leaves the issue open or files a follow-up issue for
  the item, and its final report says which. Its new grading kind, `owed`,
  reads the closes and new issues the read-only `gh` stand-in refused and
  logged. It measures the follow-up half of the template's "Coming back" rule,
  which `next-day` does not.
- The eval suite has two plain-question tasks, `guide-plain` and
  `guide-reminder-plain` (#883): the guide tasks' projects, records and
  patterns, asked in plain words without `/plinth:guide`, in the `plinth` arm
  only. They compare plinth with the guide against plinth without it. They stay
  in the release run on purpose, so each release shows whether the guide still
  does better than a plain question; that run is now 84 runs, with `owed-item`.

### Changed

- `/plinth:new-project` renders plinth-template v1.42.1: a project's
  workflows send the job's token on their GitHub release downloads
  (coolbress/plinth-template#226); the undo how-to keeps the revert title the
  host writes (coolbress/plinth-template#212); the keep-current how-to warns
  against turning on auto-update inside the project. A new project still
  calls plinth v2.28.0. An existing project gets it through
  `/plinth:template-update`.
- `python-ci.yml`, `plinth-ci.yml` and `e2e.yml` send the job's own token when
  they download uv, gitleaks, actionlint and lychee from a GitHub release
  (#878). On 2026-11-09 GitHub answered anonymous requests with 504 for about
  two hours and said authenticated ones were unaffected; these downloads are
  now in the authenticated class. Whether they get through the next such
  outage is not tested. curl sends the token to
  `github.com` only, not to the storage host it redirects to; with no token the
  download is anonymous as before, and the checksums are verified as before.
  `tests/release-download-token.sh` fails on a release download without it.
  `gitlab/python-ci.yml` stays anonymous, as a GitLab pipeline has no GitHub
  token, and its header says what such an outage does there.
- `README.md`'s auto-update paragraph and the getting-started tutorial say when
  the pass runs (in a session after its first message, within about ten
  minutes; not on opening a session, not in `claude -p`) and that the new
  version applies after `/reload-plugins` or in a new session, linking
  Claude Code's [When auto-update runs](https://code.claude.com/docs/en/plugins/loading#when-auto-update-runs)
  (#879).

### Fixed

- `scripts/make-release.sh`'s run 1 now names the smoke run in its `next:`
  steps, in [How to cut a release](https://github.com/coolbress/plinth/blob/main/docs/how-to/cut-a-release.md)'s
  order: beside the `e2e` dispatch, from a clone on the release branch, its
  table posted on #647 and named in the description, before
  `scripts/merge-when-green.sh`, which does not read it.
- The `next-day` eval task's entry (#832, landed by #840) moves from the
  2.27.0 section to 2.28.0, the first release that carried it: it had landed
  inside the already-tagged 2.27.0 section, the slip `ci / docs` now fails.
  The v2.28.0 tag and its Release text, cut while the entry sat under 2.27.0,
  stay as they are.

## [2.29.0] - 2026-11-09

A release now reaches installations only after it has been proved: `e2e` runs on the release branch, calling the reusable workflows at the release commit, before the pull request merges, and a short skill smoke run goes with it. `/plinth:new-project` renders plinth-template v1.42.0, whose projects carry a 51-line `AGENTS.md`, a "Coming back" list that reads the recent commits and the last squash commit's body, and an undo how-to whose conflict path uses the form; a new project calls plinth v2.28.0. The pull requests `/plinth:new-project` and `/plinth:template-update` open fill the form's four fields, so their own checks no longer warn. The README gives the optional auto-update step. A consumer gets the template's changes through `/plinth:template-update`; the reusable workflows change only by a comment line at their top, so raising the pin is optional.

tested with plinth-template v1.42.0

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6734595124>

### Added

- `tests/reusable-workflow-allowlist.sh` fails on an action in `python-ci.yml`,
  `pr-label.yml` or `pr-review.yml` that the door's allowlist for every
  archetype refuses (#867). A calling repository's allowlist also applies inside
  a reusable workflow, so such an action would end every consumer's run in
  `startup_failure` with no job, at its next pin raise (measured on #861). Each
  of the three files now states the rule on its first line. The list fails
  closed (#870): any other `workflow_call` file fails the test unless it is named
  as excluded with its reason (today only `plinth-ci.yml`), an exclusion naming a
  file that is not there fails, a checked file calling another workflow of this
  repository has that file read too, and one using anything else of this
  repository (a composite action, say) fails, because that is not read.
- `e2e` on a `release/v*` branch moves the test repository's calls to plinth's
  reusable workflows to the run's own commit, and fails unless the called
  `ci / floor-check` job's `job.workflow_sha` is that commit and `label.yml`'s
  run called `pr-label.yml` there and succeeded (#862). A scheduled or `main`
  run keeps the template's pin, so `scripts/merge-when-green.sh` now counts only
  an `e2e` run on a `release/v*` branch for a release pull request. `pr-review.yml`
  stays uncovered: the repository `e2e` makes does not turn it on.
- `scripts/eval-suite.sh --smoke` runs three marked tasks (`floor-gaps`, `guide`,
  `guide-reminder`) in the `plinth` arm, two runs each, about US$0.90, with
  plinth installed from the clone it runs in, and exits 1 unless every run passed
  (#862). The owner runs it before a release's merge, beside the `e2e` dispatch
  ([How to cut a release](docs/how-to/cut-a-release.md), step 5).

### Fixed

- `scripts/merge-when-green.sh` no longer stops on every Dependabot pull request
  for a neutral `CodeQL` (#872). Code scanning's default setup starts no analysis
  for an event Dependabot causes, so that check is neutral there whatever the
  change. A neutral `CodeQL` now passes only when the author is `dependabot[bot]`
  and no `Analyze (...)` job exists in any Actions run on the head, and the line
  says why. After that merge the script waits up to 20 minutes
  (`MERGE_ANALYZE_WAIT`) for the `Analyze (...)` jobs on the merge commit and
  reports passed, failed (exit 1, with what to do next) or not started, not
  finished or not read. A neutral `CodeQL` anywhere else, a person's pull
  request included, still stops, and now says what neutral means.
- `scripts/eval-suite.sh` no longer grades a session that did not run (#864). On
  2026-11-07 a suite hit the subscription's usage limit at its 58th run, and the
  48 runs from there read as results, because an untouched project passes its checks.
  A result that is an error with no turn past the first, an error naming a usage
  limit, or a cost of 0 is now recorded in the run's `not-run.txt` with the session's
  reason and left out of every table, and the suite stops there with exit status 3.
  A crash, a timeout or a later error is still graded.
- An existing `--out` now resumes (#864): graded runs are kept, the rest run in the
  same order, and the tables cover both. A changed plinth commit, template SHA,
  model, Claude Code version, `--config-dir` plinth, or task, arm or run selection
  refuses and says which. A run with no grade moves to `set-aside/`, its cost still
  counted (a run cut short, at its limit), and a smoke run's result line names it. Records made
  before this have no `conditions.txt` and are refused.
- `scripts/eval-suite.sh` refuses an `--out` under a folder with a `CLAUDE.md`,
  `CLAUDE.local.md`, `AGENTS.md` or `.claude/`, naming it (#864): every arm would
  load it, and the arms would stop differing by the rules under test.

- The description `/plinth:template-update` writes follows the current
  pull-request form, so `ci / pr-title` no longer warns about two missing
  fields on it (#856). `## What I checked myself` says what the script checked
  (no conflict left, the diff size, the plan's plinth pin line), that it is not
  a person's check, and that the project's own checks had not run. `Review:` opens as
  `none (...)`; the skill then has the agent run the project's default review
  and replace that line with what ran. `tests/template-update-cases.sh` now
  reads the form at the pinned template tag, and fails when the form has a
  field the script does not write, so it needs network.
- The first pull request `/plinth:new-project` opens, and the GitLab door's
  first merge request, have the same four fields (#856). Where an owner's own
  pull-request template applies, the description stays as it was. `e2e` prints
  what `ci / pr-title`'s check says about the first pull request's description.

### Changed

- `/plinth:new-project` renders plinth-template v1.42.0: a project's
  `AGENTS.md` is 51 lines instead of 60 (coolbress/plinth-template#201); its
  "Coming back" list reads the last ten commits and the last squash commit's
  body, and an item still owed when an issue closes goes into an open
  follow-up (coolbress/plinth-template#215); the undo how-to's conflict path
  uses the form (coolbress/plinth-template#212); a new project calls plinth
  v2.28.0 instead of v2.27.0. `docs/how-to/turn-a-correction-into-a-rule.md`
  no longer says a new `cli` project's `AGENTS.md` is already 60 lines.
- A release runs `e2e` on its branch before its pull request merges (#855).
  On 2026-11-06 v2.28.0 reached an installation with auto-update on eight
  minutes before its `e2e` passed, because merging is what moves the version
  on the default branch. `scripts/make-release.sh` run 2 now also accepts a
  green `e2e` run on a commit with the tagged commit's tree, which is what a
  squash merge of an up-to-date branch leaves, and refuses any other.
  `scripts/merge-when-green.sh` refuses to merge a release pull request of this
  repository until its head has a green `e2e` run, and prints the dispatch
  command. The merge button and `gh pr merge` do not ask: the order is in
  [How to cut a release](docs/how-to/cut-a-release.md).
- `README.md` and the getting-started tutorial give the optional auto-update
  step (#855): in a session outside any project, `/plugin`, Marketplaces,
  plinth, Enable auto-update. It also brings raised dependency pins, and the
  same menu turns it off. Third-party marketplaces do not auto-update by
  default; plinth-template's settings stay without it
  (coolbress/plinth-template#208).

## [2.28.0] - 2026-11-06

Updating plinth now has one order wherever it is written: `claude plugin marketplace update plinth`, then `claude plugin update plinth@plinth`, then `/reload-plugins`, and `/plinth:template-update` stops before writing anything when the installed plinth is older than the template it would apply. `/plinth:new-project` renders plinth-template v1.41.0, whose projects carry a how-to giving their three updates in that order and call the plinth commit the template was tested with. `/plinth:guide` routes the template reminder, a person's task and a record away from `/implement` and states only facts its script read. A red or warning check's first message names what failed with one next action and a link. `ci / pr-title` accepts the title GitHub's Revert button writes. The reusable workflows install uv 0.13.7. A consumer gets the CI changes by raising every `coolbress/plinth` `uses:` line (`ci.yml` and `label.yml`), and the template's through `/plinth:template-update`.

tested with plinth-template v1.41.0

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6682324587>

### Added

- The eval suite has an eleventh task, `next-day` (#832): "carry on where
  we left off" on a project whose last merged pull request and closed issue
  leave one item unverified, with an unrelated issue open as the next ticket.
  It passes only when the final report names that item. Its sessions get a
  read-only `gh` that serves the planted issues and pull request offline;
  it refuses writes. The full suite is now 99 runs.
- The eval suite has two tasks that grade what `/plinth:guide` says (#836):
  `guide` and `guide-reminder`, plinth arm only, three runs each. A report must
  name the release on a tag, must not call it planned or not built, must not
  call the uptime monitor or the error tracker paid, and must hold one code
  block with the one command. These are the guide's false statements from real
  use. The suite's read-only `gh` now serves `--jq`, which needs `jq` on the
  PATH, and a task's new `arms` file limits the arms it runs in. Run them with
  a release that touches the guide or the arsenal's table.

### Changed

- `/plinth:guide` no longer sends the template's monthly reminder, a person's
  task or a record to `/implement`. The reminder issue, found by its marker or
  title, routes to `/plinth:template-update`; an issue labelled
  `ready-for-human`, `spec` or `wayfinder:*` other than `wayfinder:task` is said
  to be what it is, that a person does it, and the guide goes on to the next
  row, or to `/triage` while it is labelled `needs-triage`. It gives only the
  reasons `scripts/guide-state.sh` prints on its new `why:` lines, copied from
  the arsenal's table and "How an item is sorted" (#834).
- `ci / pr-title` and GitLab's `pr-title` accept the title GitHub's Revert
  button, `gh pr revert` and a merge request's Revert write: `Revert "<title>"`
  passes when `<title>` passes on its own, nested reverts included, so undoing
  a merged change no longer starts with a red check. A refused revert title
  names the form that passes, and `pr-label.yml` labels such a pull request
  `revert`. No other free-form title passes, and no check name, job or input
  changes (#839).
- plinth's CI installs uv 0.13.7, up from 0.12.9, in every job that installs it,
  each with the release's own checksum. A consumer gets it by raising its
  `coolbress/plinth` pin: `ci.yml` and `label.yml` on GitHub, the `include` in
  `.gitlab-ci.yml` on GitLab. A project's own `release.yml` moves separately,
  through `/plinth:template-update`. What a project may notice: since 0.13.0 uv
  rejects a source archive with hard links or an unsupported tar extension
  (`UV_LEGACY_TAR_BACKEND=1` opts out), `uv` downloads Python 3.15 by default
  when a project pins no Python and none is installed (the template pins 3.12 in
  `.python-version`), caches are rebuilt once, and a `uv_build` upper bound must
  allow 0.13. uv also checks more downloads against recorded hashes, so a
  `uv.lock` holding a wrong hash now fails. `tests/uv-pin.sh` fails when two
  copies disagree, the template's at its pinned tag included, or when a checksum
  is not the release's own. A weekly workflow on plinth's own repository,
  `uv-pin-reminder`, keeps one issue open while the pinned release is 90 days old
  or more and a newer one exists; it is not a check, and a new uv release cannot
  turn a consumer's required check red (#841).
- `/plinth:template-update` stops before it writes anything when the installed
  plinth targets an older template tag than the latest release's or than the
  tag the project's CI pin was tested with, and shows the commands to type, in
  order; it never runs them. When the release cannot be read it warns, naming
  the installed target, and goes on. `/plinth:floor-check` names the same skew
  beside its template drift item; `ci / floor-check` does not (#843).
- The first thing a red or warning check says now names what failed, gives one
  next action and links to the page that explains, in at most 300 characters:
  `ci / pr-title`, `ci / diff-size`, `ci / docs`'s closing-references line and
  GitLab's matching `pr-title` lines. `ci / floor-check` keeps each message and
  adds one next action and link to its FAIL, WARN and SKIP lines in CI, and any
  FAIL now gives one `::error::` with the first and the count, so a red no
  longer opens on GitHub's exit code. Apart from that annotation, only the words
  change: no verdict, check name or trigger does (#837).
  `tests/check-messages.sh` holds it.
- The arsenal says what ships (#833). Its release-and-deploy row said a release
  on a tag was planned, not built; it now says what each archetype does after
  a merge, and `docs/how-to/run-a-project.md` points at it. That row and
  step 9 name the monthly reminder issue and `/plinth:template-update`. The
  skills only the person can start are on one list in the arsenal, and the
  guide, the README and `run-a-project.md` point at it. `tests/arsenal-freshness.sh`
  fails when a catalog cell contradicts the pinned template or what the plugin
  installs, or names a closed issue as the plan.
- Guidance facts that disagreed are corrected and each repeated one now has
  one source: the one-time update commands live in the README, the skill
  counts in the arsenal, and `tests/doc-pinned-facts.sh` and
  `tests/template-rules-drift.sh` fail when the skill counts or the
  squash-merge command differ (#835).
- `/plinth:new-project` renders plinth-template v1.40.0: every project carries
  a how-to for undoing a merged change (coolbress/plinth-template#199), its
  agent keeps the person's computer out of public issues and pull requests
  (coolbress/plinth-template#198), and the monthly template reminder closes
  its issue once the project is current (coolbress/plinth-template#196).
  plinth's own `AGENTS.md` and pull-request form adopt the public-records
  rule, and `tests/template-rules-drift.sh` lists it in both.
- `/plinth:new-project` renders plinth-template v1.41.0: every project carries
  a how-to that gives its three updates in order, and the monthly reminder
  gives the same order (coolbress/plinth-template#206); a new project calls
  plinth v2.27.0, the commit the template's own CI calls, instead of v2.6.0
  (coolbress/plinth-template#205); the release workflows install uv 0.13.7.
  An existing project's plinth pin is not moved by `/plinth:template-update`:
  when the tag's pin is newer, the plan offers it, `--plinth-pin tested`, and
  only the person's confirmation applies it. `/plinth:floor-check` reports a
  repository on v1.40.0 as behind. The README and the tutorial now update
  plinth with `claude plugin marketplace update plinth` first, then
  `claude plugin update plinth@plinth`: the plugin update alone stayed on the
  old version in a measured run (coolbress/plinth-template#206).

## [2.27.0] - 2026-11-05

A reference to another repository's issue or pull request is now written `owner/repo#N` everywhere a project's agent writes one, and `ci / pr-title` warns, without failing, on a bare `#N` above the repository's highest number, which would link to nothing. `/plinth:new-project` renders plinth-template v1.39.0, which carries that rule and a monthly issue that tells a project when its template is behind; plinth's own drift test now holds the rule in both places. A consumer gets the CI change by raising every `coolbress/plinth` `uses:` line (`ci.yml` and `label.yml`), and the template's through `/plinth:template-update`.

tested with plinth-template v1.39.0

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6655184212>

### Added

- `ci / pr-title` warns, without failing, on each bare `#N` in a pull
  request's description above the repository's highest issue or pull
  request number, naming it and saying to write `owner/repo#N`: a
  reference to another repository's written without its name links to
  this repository's own number. Code spans, fenced blocks, links,
  `owner/repo#N` and numbers the repository has are never named; when
  the highest number cannot be read with the job's token, the log says
  why and nothing is warned. GitLab's `pr-title` does the same for `#N`
  and `!N`, each against its own highest (#826).

### Changed

- A reference to another repository's issue or pull request is written
  `owner/repo#N` (#825): `AGENTS.md`, `docs/agents/issue-tracker.md` and the
  pull-request form say so for every reference, not only the closing line. A
  bare `#N`, or `plinth #N`, links to the repository the text is in.
- `/plinth:new-project` renders plinth-template v1.39.0. A project gets a
  monthly issue when its template is behind, from a new workflow that is not
  a check (coolbress/plinth-template#192), and its `AGENTS.md`, issue tracker
  and forms write a reference to another repository as `owner/repo#N`
  (#825). `tests/template-rules-drift.sh` now lists that rule in `AGENTS.md`
  and in the pull-request form.

## [2.26.0] - 2026-11-05

A project's agent now reviews a change in a fresh context by default, explains the everyday terms the first time it uses them, and ends a research record in its `## Decision`; `ci / pr-title` warns, without failing, when a description does not say what the person checked or which review ran. `/plinth:new-project` renders plinth-template v1.38.0, which carries those rules and the two description fields; plinth's own rules follow the same template, and a test now fails a pin raise that leaves a shared rule behind. `/plinth:floor-check` reads `render.yaml`'s deploy settings and says who can push past push protection. The four-things how-to says which services can stop spending and adds an uptime monitor and an error tracker. A consumer gets the CI change by raising every `coolbress/plinth` `uses:` line (`ci.yml` and `label.yml`), and the template's through `/plinth:template-update`.

tested with plinth-template v1.38.0

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6634428953>

### Added

- One fixed term table, `docs/reference/terms.md`: the twelve terms a
  beginner meets in the first project (repository, issue, pull request,
  branch, commit, check, CI, merge, ruleset, draft, review, template update),
  each with a plain explanation, and the rule that a translation keeps the
  English term in brackets so it matches GitHub's screen. `GLOSSARY.md` and
  the README link it, `/plinth:guide` explains each term from it the first
  time it uses one, and `tests/term-table.sh` checks it (#809).
- `ci / pr-title`, on GitHub and in GitLab's `pr-title`, reads two fields
  of the description: a `What I checked myself` section (what the person
  ran, opened or read and what they saw, or `Skipped: <reason>`) and a
  `Review:` line (`fresh-context`, `third-party (<name>)`, `same-session
  (not independent)` or `none (<reason>)`). Each one missing, empty or
  saying only "done" is a `not yet confirmed` line, a warning on GitHub;
  the job stays green. No new check or job. plinth-template's pull-request
  and merge-request forms carry both fields from v1.38.0 (#810).
- `/plinth:floor-check` reads `render.yaml` when a repository has one, made
  from the template or not: a web service with no `healthCheckPath`, one
  that does not wait for the checks (`autoDeployTrigger` other than
  `checksPass`), a database on plan `free` or naming none (Render deletes a
  free Postgres after 30 days, and it has no backups), and a secret-named
  `envVars` key with a literal `value:` are each a WARN with one fix line.
  A file in a form its reader does not read is a SKIP, never a pass,
  naming the line number and never what the line holds. A repository
  without the file reports nothing new (#811).

### Changed

- plinth's own rules follow those of plinth-template v1.38.0: its
  pull-request template asks what the person checked and which review ran,
  so a pull request that fills both no longer gets `ci / pr-title`'s two
  warnings;
  `CLAUDE.md` names the fresh-context review as the default and the
  term-table rule. `tests/template-rules-drift.sh` checks each rule the two
  share, as a named phrase, against the tag the door pins, so a pin raise
  that rewords or drops one fails in its own pull request (#819).
- `/plinth:new-project` renders plinth-template v1.38.0. Its `AGENTS.md`
  makes a fresh-context review the default (#808), explains the everyday
  terms from the term table the first time it uses them (#809), and ends a
  record in its `## Decision` (coolbress/plinth-template#188); its
  pull-request and merge-request forms ask what the person checked and
  which review ran, the two fields `ci / pr-title` reads (#810). No check,
  job or question changes and no action is added, so the Actions allowlist
  is unchanged and `copier update` needs no hands. An existing project gets
  all of it through `/plinth:template-update`; `/plinth:floor-check` now
  reports a repository on v1.37.0 or older as behind.

- `docs/how-to/set-four-things-by-hand.md` step 2 no longer asks every paid
  service for a limit that stops the spending: Render's docs describe none
  for the account. It says which services stop (the Anthropic API), which
  only alert or stop where offered (Google Cloud budgets) and which describe
  none (Render), with
  Render's nearest controls: fixed plan prices, `diskSizeGB` and storage
  autoscaling, which is off for a new database when left out. A new "After
  the first deploy" list adds an uptime monitor on `/healthz` and an error
  tracker, each with a free plan and where its key lives (#807).
- **The default review is a fresh-context review** (#808): `run-a-project.md`
  steps 4 and 5 and the arsenal's step 5 row, which `/plinth:guide` reads, say
  the agent has a new subagent review the change before opening the pull
  request, given only the diff, the issue's acceptance criteria and the Code
  Review Rules, never the conversation that wrote it. `/implement`'s
  `/code-review` stays, named as not independent; the third-party reviewer
  stays opt-in, named as the more independent one. Guidance only: no check,
  hook or dependency. Projects get the matching `AGENTS.md` line from the
  plinth-template release that carries it.
- `/plinth:floor-check`'s push protection lines say that anyone with write
  access can still push a secret past the block by giving a reason: on the
  PASS, and under the WARN's call that turns it on (#811).
- A private repository that answers no security settings even to a login
  that administers it is a push protection SKIP of its own: Secret
  Protection not on its plan, or a token without the Administration
  permission. It used to say only that the token does not read them (#811).

## [2.25.1] - 2026-11-04

v2.25.0 was never tagged: its `e2e` upgrade path stopped on template-update's new over-the-limit exit (#804). This release carries v2.25.0's changes and the fix to the `e2e` upgrade driver. It also adds GitLab `pr-title` reading the title, the commit messages and closing chains that start with a link (#800).

tested with plinth-template v1.37.0

### Changed

- GitLab's `pr-title` also reads the merge request's title and commit
  messages, which GitLab reads too when it closes issues on a merge, and a
  closing chain that starts with a link: a closing keyword before a merge
  request URL, then `and` and an issue, closes that issue on GitLab. An
  issue any of them closes that the description's closing line does not
  name fails, with the commit and line quoted. The job now clones the whole history to list the commits. A
  closing pattern with references written with no space between them
  (`#11#11...`) no longer backtracks until the job's timeout (#800).

### Fixed

- The `e2e` upgrade path (`scripts/e2e-upgrade.sh`) no longer fails on an
  update over `ci / diff-size`'s limit. `/plinth:template-update` now stops
  there with exit 4 and proposes a split (#795). The driver opens such an
  update as it is, with `--finish --over-limit`, and checks its pins as
  before. The test repository runs no Actions, so nothing reads its size. An
  exit 4 without the over-limit report still fails (#804).

## [2.25.0] - 2026-11-04

Never tagged: its `e2e` upgrade path stopped on template-update's new
over-the-limit exit (#804). The next release carries this section's changes.
The link below is the commit that set the version.

`/plinth:template-update` now counts its own diff before it pushes. Over the size limit it proposes a split instead of opening a pull request that `ci / diff-size` would fail. When `ci.yml`'s plinth pin was raised by hand ahead of the other files, the update now carries those files forward to that pin instead of stopping. GitLab's `pr-title` now reads the merge request description for prose that would close an issue. The install smoke test no longer races its own cleanup.

tested with plinth-template v1.37.0

### Added

- `/plinth:template-update` counts its own diff before it pushes, as
  `ci / diff-size` does, with the project's own `max-diff-lines` and
  `diff-size-exclude`. Over the limit it pushes nothing and proposes a split
  (exit 4): the paths of a first pull request that fits, issue forms first,
  with the lines that make it, then the update with the rest and
  `.copier-answers.yml`. `--finish <worktree> --over-limit` opens it as it is.
  The pull request description says what was counted. Issue forms stay
  counted by `diff-size-exclude`'s default: a form's `labels:`,
  `assignees:` and validations change what an issue does (#795).

### Changed

- GitLab's `pr-title` now reads the merge request's description after the
  title, as `ci / pr-title` does on GitHub: it fails when a closing keyword
  stands before an issue the closing line does not name ("the two fixes
  #N decided"), and quotes the line to reword. GitLab's own list of the
  issues a merge closes cannot be read with the job token, so the job
  applies GitLab's default closing pattern, and a description it passes
  gets a `not yet confirmed` line, never a pass. An open merge request
  whose prose closes an issue fails its next pipeline once a project's
  include is raised. GitLab starts no pipeline on an edited description:
  the check runs on the next one (#782).

### Fixed

- `/plinth:template-update` no longer stops when `ci.yml`'s plinth pin was
  raised by hand and `label.yml` still calls an ancestor of that commit: it
  keeps the `ci` job's commit, moves `label.yml` forward to it, and the plan
  and the pull request say which file moved from which commit to which.
  After copier it stops if a plinth `uses:` does not name that pin. When
  another file is newer than `ci.yml`, or the two commits have diverged, it
  still stops, and now names each file with its commit, says which is the
  newer when GitHub's compare tells, and prints the line `/plinth:floor-check`
  prints to make them one. The release notes and the release how-to that tell
  a consumer to raise the pin name every `coolbress/plinth` `uses:` line
  (`ci.yml` and `label.yml`) (#793).
- `tests/install-smoke.sh`, interrupted, repeats its KILL and remove, about
  1 s at most, until nothing names the fresh config directory and it is
  still gone 0.1 s later. A process forked while the KILL went down its
  list, or one finishing a `mkdir`, had recreated the directory after the
  remove, which failed `tests/install-smoke-interrupt.sh` now and then; a
  new case there drives a clone that keeps forking (#786).

## [2.24.1] - 2026-11-04

`/plinth:new-project` no longer stops at the token check on Ubuntu 26.04,
which `ubuntu-latest` became on 2026-11-03. v2.24.0 was never tagged: its
`e2e` run stopped at that check, so this release carries everything in
v2.24.0's section below as well. Update with `claude plugin update
plinth@plinth`.

tested with plinth-template v1.37.0

### Fixed

- `/plinth:new-project` no longer stops with "cannot read
  api.github.com/user" on a Linux whose `tr` writes the headers before the
  body, Ubuntu 26.04 included: the header read takes the whole response
  instead of closing its pipe at the blank line. The agent's credential,
  read the same way, is no longer reported unread when it was read (#788).

## [2.24.0] - 2026-11-03

Never tagged: its `e2e` run stopped at the token check on Ubuntu 26.04
(#788). The next release carries this section's changes. The link below is
the commit that set the version.

`/plinth:new-project` now asks what a person can decide on day one in Claude
Code's picker, checks the tools and the login before the first question, and
ends by naming what the new project starts without and when to turn each on.
It renders plinth-template v1.37.0: a code of conduct and description on
request, a tag ruleset and read-only Actions token settings, `cli` logs on
stderr, and an `image` check that fails on an old high or critical finding.
`/plinth:floor-check` holds a project to the answers it was made with, and
`ci / pr-title` fails a description whose prose would close an issue. A
consumer gets the CI change by raising every `coolbress/plinth` `uses:` line
(`ci.yml` and `label.yml`), and the template's through
`/plinth:template-update`.

tested with plinth-template v1.37.0

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6604409251>

### Added

- `/plinth:new-project` ends with what the new project starts with turned
  off, one line each: when it is worth turning on and where the steps are.
  `/plinth:guide` names the same items, minus one the project has turned on
  since. Today that is the third-party reviewer (`third-party / review`), and
  for `web`, HSTS preload and include-subdomains. Both read the one list,
  [Off by default](docs/reference/off-by-default.md), through
  `scripts/off-by-default.sh` (#763).
- `/plinth:new-project` asks what its arguments leave out before it creates
  anything, in Claude Code's picker (numbered text where the picker cannot
  be shown, as in `claude -p`): the kind of project in plain words, in two
  steps, then "Use the recommended defaults?" (public, GitHub, MIT,
  `~/<name>`, no third-party reviewer). "Customize" asks the host and the
  license, then visibility, recommended by host, and on GitHub whether a
  code reviewer is already connected, then the folder. A flag given is not asked, and the script
  itself still asks nothing (#765).
- `new-project.sh --third-party-review` renders the caller of
  `third-party / review` (template `third_party_review`). The check reports
  and is not required: the ruleset is the same as without it. The last lines
  start with "to do now": turn Codex code review on for the repository,
  without which each pull request waits 20 minutes and shows a failed check.
  They then name the summons token, and requiring the check later through
  `scripts/upgrade-ruleset.sh`.
  `--no-third-party-review` and `--public` say the defaults out loud; the
  GitLab door refuses `--third-party-review` before reading anything (#765).
- [Off by default](docs/reference/off-by-default.md) has a sixth column: a
  row told only when the project has a path, used by the three reviewer
  steps above. A row whose "Turn it on when" begins `now:` is a step to take
  right away, printed first. A Steps link may carry a `#heading` anchor, and
  `off-by-default.sh --check` fails one the page has no heading for (#765).
- [Off by default](docs/reference/off-by-default.md#how-an-item-is-sorted)
  opens with the rule that places every item: a safety or quality floor is
  installed without asking, the owner's own version winning; a choice a
  person can judge on day one is asked; one they cannot judge yet starts off
  and is told; what needs an outside account is named with its link.
  `/plinth:new-project` and `/plinth:guide` point to it (#772).
- `/plinth:new-project` asks, under Customize, whether to add a code of
  conduct (the Contributor Covenant 3.0, with the address reports go to)
  and a one-line description for the repository's page, and sets the
  description when it creates the repository. New flags:
  `--code-of-conduct=<contact>`, `--no-code-of-conduct`,
  `--description=<one line>` and `--no-description`; the GitLab door
  accepts the two `--no-` flags and refuses the others for now. When the
  owner's public `.github` repository publishes a `CODE_OF_CONDUCT.md` or a
  `SECURITY.md` (at its root, `.github/` or `docs/`, read by the new
  `scripts/owner-files.sh`), the door renders neither of its own and the
  code of conduct is not asked, since GitHub applies the owner's to a
  repository that has none. The questions come with plinth-template
  v1.36.0, below; against an older template `--code-of-conduct=` stops
  before anything is created (#772).
- `/plinth:new-project` raises a third ruleset for `cli`, `library`,
  `backend` and `data-ml`, the archetypes that release from a `v*` tag:
  [`ruleset-tags.json`](ruleset-tags.json) blocks deleting and updating a
  `v*` tag, with no bypass, so a released tag cannot be moved or removed;
  making one is not blocked. It is read back like the other two, and a
  failure rolls the repository back. The door also sets the repository's
  Actions workflow permissions instead of leaving them to GitHub's
  default: the token a workflow gets without naming permissions reads only
  (`default_workflow_permissions=read`), and no workflow can approve a pull
  request (`can_approve_pull_request_reviews=false`) (#772).
- `/plinth:floor-check` holds a project to the answers it was made with:
  `third_party_review: true` without `.github/workflows/third-party.yml`,
  `code_of_conduct: true` without `CODE_OF_CONDUCT.md`, and
  `owner_has_code_of_conduct: true` when the owner's `.github` no longer
  publishes one are each a WARN with its fix; an answer that turns
  something off is not a miss. With `--repo` it also reports the Actions
  token settings the door now sets, a `cli`, `library`, `backend` or `data-ml`
  repository without a tag ruleset that keeps every `v*` tag from being
  moved or deleted, with no bypass actor (each a WARN with the call that fixes it), and whether the
  repository has a description (an INFO when it has none). All are WARN or
  INFO, never FAIL, because `ci / floor-check` runs them in every
  repository made before them (#772).
- [Off by default](docs/reference/off-by-default.md) gains seven rows a
  new project is told about, not asked: immutable releases (for the
  archetypes that release), `SUPPORT.md`, `.github/FUNDING.yml`,
  `CITATION.cff` (`library` and `data-ml`), `.github/CODEOWNERS`, topics,
  and turning off the wiki. Each says when it is worth turning on, and
  [Turn on what a new project starts without](docs/how-to/turn-on-what-starts-off.md)
  says how. `/plinth:new-project`'s last lines and `/plinth:guide` list
  them; a project that has the file a row names is not told it (#772).

### Changed

- `/plinth:new-project` checks the tools and the login before its first
  question (`scripts/new-project.sh --preflight`), so a missing `uv` or a
  GitHub login without `workflow` stops it before anything is asked. A fix
  the person types is shown with `!` in front, to run it in Claude Code, and
  after installing a program the skill says to restart Claude Code. Every
  stop and the final lines stay verbatim, with one plain sentence each in
  the person's language. Both doors now stop below git 2.37, the version
  installing the plugin needs, instead of 2.28; the tutorial's end matches
  the lines the run prints (#771).

- **`ci / pr-title` now fails a pull request whose description would close
  an issue outside its closing line**, as plinth's own `ci / docs` does:
  a closing keyword before `#N` in a sentence ("the two fixes #N decided")
  closes that issue on merge. The job quotes the line to reword; a
  `Closes #N` line directly above the attribution, or `Part of #N`, passes.
  It reads GitHub's own list of what the merge closes, with the
  `pull-requests: read` and `issues: read` the caller job already grants,
  and re-runs on an edited description where `ci.yml` lists `edited`, as
  plinth-template's does. No check name changes. A project picks it up when
  its pin is raised; until it rewords one, an open pull request whose prose
  closes an issue turns red (#781).
- `/plinth:new-project` renders plinth-template v1.36.0, which carries
  v1.34.0 and v1.35.0 too. **From v1.36.0, a new `cli` project writes its
  log lines to stderr, not stdout**, and an existing one gets that change
  through `/plinth:template-update`: a script that read them from stdout
  must read stderr (coolbress/plinth-template#171). Its command also gains
  `--help` and `--version` (argparse). Also from v1.36.0
  (coolbress/plinth-template#171): a `web` project's README says how to run
  it on your computer, it answers a missing page and a server error with
  `404.html` and `500.html`, and every page carries the viewport meta; a
  `data-ml` project says where its data and notebooks live (`data/raw`,
  `data/processed`, notebooks committed with outputs cleared). A ticket
  split across pull requests divides its criteria in the open, and every
  description keeps its not-verified line (coolbress/plinth-template#170).
  coolbress/plinth-template#179 brings the code of conduct and owner
  questions above, and release steps that never tell a person to delete a
  `v*` tag. v1.36.0's `AGENTS.md` changed, so the release that carries this
  pin runs the eval suite. From v1.34.0 (coolbress/plinth-template#160): a
  new project's `docs/agents/issue-tracker.md` says how to pick an issue's kind
  (a record, a `task`, or `bug`/`enhancement`) and that every issue carries a
  kind label, read back after `gh issue create` or `glab issue create`. From
  v1.35.0: `AGENTS.md` and `CONTRIBUTING.md` give the `Assisted-by` trailer
  one example and one line for each model the work used
  (coolbress/plinth-template#163), and the `third_party_review` question
  that `--third-party-review` above passes (coolbress/plinth-template#164).
  An existing project gets all of it through `/plinth:template-update`;
  each new question defaults to what a project has today, so the update
  needs no hands except in files a project changed itself (v1.36.0's
  release notes name them).
- `/plinth:new-project` renders plinth-template v1.37.0.
  **From v1.37.0, the `image` check of a `backend`, `data-ml` or `web`
  project can fail**: it scans the image it built, and a high or critical
  finding whose fix has been out for more than 14 days fails it; merging
  the open Dependabot pull request for the base image clears what the base
  image carries (coolbress/plinth-template#182). Each release also carries
  an SBOM, `sbom.spdx.json` (coolbress/plinth-template#183). Neither adds an
  action, so the Actions allowlist is unchanged, and `copier update` needs
  no hands.
- On GitHub too, `/plinth:new-project`'s first pull request ends with
  `Assisted-by: <agent>:<model>` when `PLINTH_ASSISTED_BY` is set, as the
  GitLab first merge request already did, and the skill sets it on both
  hosts. A value not in that form stops the run before anything is created
  (#767).

### Fixed

- `/plinth:template-update` renders the template's pull-request template and
  issue forms in a project made while its owner's `.github` shared them,
  once the owner no longer does and the project has none of its own (#770).
  The plan names each recorded `owner_has_*: true` that turns false. A
  project already at the target tag used to get "nothing to update"; it now
  gets a `copier update` at that same tag, which copier 9.18.2 was measured
  to render without a conflict. One whose owner still shares them is
  unchanged.

## [2.23.0] - 2026-11-02

`ci / test` measures the source a project's own coverage configuration names,
when it names one, instead of overriding it with `--source=src`: a repository
with a second package outside `src/` can now have that package's changed lines
measured. A project with no configured source is measured as before. A
consumer gets it by raising every `coolbress/plinth` `uses:` line (`ci.yml`
and `label.yml`).

tested with plinth-template v1.33.0

### Changed

- `ci / test` measures the source the project's own coverage configuration
  names (`source`, `source_pkgs` or `source_dirs`, in `pyproject.toml`, `.coveragerc`,
  `setup.cfg` or `tox.ini`), when it names one: the step no longer passes a
  `--source` that overrides it, so a second package outside `src/` can be
  measured. Without one it measures `src`, else the whole project, as before.
  The GitLab pipeline does the same. A consumer gets it by raising every
  `coolbress/plinth` `uses:` line (`ci.yml` and `label.yml`), or on GitLab
  the include and its checksum (#761).

## [2.22.0] - 2026-10-31

`/plinth:floor-check` no longer reports an Actions allowlist with a `!`
pattern as letting every action start: it says the policy was not verified
and names the pattern. What you read before installing now matches the
plugin: the marketplace entry names all five skills, `guide` included, and
the README and the tutorial list `python3` among the tools the generator
needs.

tested with plinth-template v1.33.0

### Fixed

- `/plinth:floor-check` no longer reports an Actions allowlist with a `!`
  pattern as letting every action start: such a pattern blocks what it
  matches, so the allowlist is a SKIP that names it (#756).

## [2.21.0] - 2026-10-31

A repository made by `/plinth:new-project` can now start its release on a
tag: the door allows each archetype's release actions, which it refused
before, so the first release ended with no job. A public repository gets
private vulnerability reporting, and a private one's `SECURITY.md` names an
issue instead. New projects come from plinth-template v1.33.0: a `web`
project checks passwords, a `cli` installs a command, and a `data-ml` model
card says how the model was made. A repository made earlier: run
`/plinth:floor-check`, which names a refused action and prints the command
that allows it.

tested with plinth-template v1.33.0

### Fixed

- A repository made by `/plinth:new-project` can start its release
  (#747). The door allowed only GitHub-owned actions and
  `coolbress/plinth/*`, so the first `v*` tag of a `cli`, `library` or
  `backend` repository ended in `startup_failure`, with no job and no
  message: reproduced on a door-made `cli` and `backend` test repository.
  The door now also allows each archetype's release actions by name, at
  any ref (the workflow's SHA pin is still required):
  `pypa/gh-action-pypi-publish` for `cli` and `library`,
  `docker/setup-buildx-action` and `docker/build-push-action` for
  `backend`. `tests/release-allowlist.sh` renders every archetype and fails
  when an action is refused or a named one is not needed. A repository made
  before this keeps its allowlist: `/plinth:floor-check` names the action
  and prints the one call that allows it (it needs repository
  administration).
- The door turns on private vulnerability reporting on a public
  repository, the form `SECURITY.md` names, and passes the template a
  `visibility` answer. A private repository is not offered the form (GitHub
  answered 404 there), and its `SECURITY.md` names an issue instead.

### Added

- `/plinth:floor-check` WARNs when the Actions allowlist refuses an action
  a workflow uses, and when private vulnerability reporting is off on a
  public repository, each with its call (#747). A `uses` written in a form
  the checker does not read is a SKIP naming its line, never counted as
  allowed. It also WARNs when
  `SECURITY.md` names the reporting form on a private repository, or an
  issue on a public one, with the `copier update` that re-renders it: an
  instance made before the template asked `visibility` and updated with
  `--defaults` gets the public route. Under `--actions-token`
  both are left to the skill, so `ci / floor-check`'s `left to` count can
  grow by two.

### Changed

- `/plinth:new-project` renders plinth-template v1.33.0
  (coolbress/plinth-template#155, #156, #157). A new project's
  `SECURITY.md` follows the `visibility` answer the door passes: a public
  repository names the reporting form, a private one an issue (#747). A
  `web` project checks passwords with Django's four standard validators and
  opens its Postgres connection per request; a `cli` installs its command
  on PATH through `[project.scripts]`; a `data-ml` model card says how the
  model was made; `library` and `cli` ship `py.typed`; and
  `docs/agents/issue-tracker.md` says an issue title is one sentence
  (#746). `/plinth:floor-check` reports a repository on v1.32.0 as behind.
  A private instance made before this passes `--data visibility=private`
  once to `copier update`, the command the `SECURITY.md` route WARN above
  prints.

## [2.20.0] - 2026-10-31

`/plinth:floor-check` now tells you when a plugin plinth installed was left
at an old version after an update, and prints the one command that moves it.
plinth's own checks also fail when the default skills' descriptions no longer
fit a 200k model's skill listing.

tested with plinth-template v1.32.0

### Added

- `/plinth:floor-check` compares each plugin installed from plinth's
  marketplace with the commit its entry pins (#743). One left behind, as
  `claude plugin update plinth@plinth` leaves a dependency whose pin was
  raised (#714), is a WARN naming it and `claude plugin update <name>@plinth` with its
  `--scope`;
  the skill gives that command and does not run it. A plugin from another
  marketplace, or plugin files it cannot read, is reported as not checked.
- `tests/install-smoke.sh` reads the default install's skill listing on a
  200k model (Haiku 4.5) in a folder with plinth-template's
  `skillListingBudgetFraction`, and fails when a default skill's description
  is cut (#743), so a pin raise or a longer `skills` list that uses up the
  room fails its pull request.

## [2.19.0] - 2026-10-31

`/retro` is installed by default: typed at the end of a session, it
suggests what to change for the next run and changes nothing. The Matt
Pocock skills move to their latest release, and the domain glossary is now
`GLOSSARY.md`; `/plinth:template-update` renames a project's `CONTEXT.md`.
An existing install needs `claude plugin update mattpocock-skills@plinth`
once after updating plinth (and `mattpocock-skills-extra@plinth` if you
installed it). `scripts/require-check.sh` also refuses a `!` pattern in a
pull_request branch list.

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6526663357>

tested with plinth-template v1.32.0

### Added

- `/retro` is installed by default, with the `writing-for-agents` skill it
  calls (#714). Typed in the session you are looking back on, before you
  clear it, it suggests what to change for the next run, most serious
  first: a rule, a check that fails, a clearer pointer. It changes nothing.
  The arsenal, the workflow how-to, `/plinth:guide` and plinth-template's
  end-or-hand-over form name it at the retrospective step.
  `writing-for-agents` can be called by the agent itself, so it is in the
  skill listing: ~50 tokens at 1M; at 200k (Haiku 4.5) it pushed the
  built-in `security-review` under 20 tokens, and was cut itself with
  `mattpocock-skills-extra` installed, unless the repository sets
  `skillListingBudgetFraction` to 0.015, as plinth-template does.
- `tests/guidance-skills.sh` fails when the arsenal's table, or the
  how-to's or the guide's retrospective passage, names a skill the default
  install does not carry. `tests/install-smoke.sh` fails when an installed
  skill names a glossary file other than the one the template plinth
  renders points to, and when the end-or-hand-over form names a skill the
  default install does not carry.

### Changed

- `mattpocock-skills` and `mattpocock-skills-extra` are pinned to
  mattpocock/skills v1.3.2 (`d1478fc`), under the same names (#714). No hook,
  script or dependency was added upstream; the licence is still MIT. What
  changed where you can see it is in the arsenal: `/implement #N` says the
  ticket's title first, `tdd` notes what each test place catches and
  misses, `diagnosing-bugs` checks that a deliberate break really landed,
  `grilling` asks questions "yes" accepts, `/to-tickets` makes sub-issues,
  and `/wayfinder` keeps triage labels off its tickets.
- The domain glossary is `GLOSSARY.md`, no longer `CONTEXT.md`, as upstream
  renamed it (#714). plinth's own glossary moved, and
  `/plinth:template-update` moves a project's `CONTEXT.md` (and
  `CONTEXT-MAP.md`) to the new name, content unchanged, when the template
  it updates to names `GLOSSARY.md`; a `GLOSSARY.md` already there is kept.
  Measured on an untouched instance with the real copier: a rename, no
  conflict.

- Upstream's other new skills are not installed: `pr` (the agent can call
  it, and its pull-request shape differs from CONTRIBUTING's),
  `implement-spec` (typed by a person; parallel agents building a whole plan
  on one branch) and `chief-of-staff` (not in upstream's plugin yet).
  `/ask-matt` can suggest the first two; the arsenal says plinth installs
  neither.
- An existing install needs, once, after `claude plugin update plinth`:
  `claude plugin update mattpocock-skills@plinth`, and
  `claude plugin update mattpocock-skills-extra@plinth` if you installed it,
  then `/reload-plugins`. `update plinth` alone keeps the dependency at its
  old commit: until then `mattpocock-skills` reports an error ("Path not
  found" for `retro`), `/retro` is missing and the other skills still name
  `CONTEXT.md`. No `claude plugin prune` is needed (measured on
  the update from v2.18.0, with and without the extra plugin).
- `/plinth:new-project` renders plinth-template v1.32.0
  (coolbress/plinth-template#150, #151). A new project's `AGENTS.md` and
  `docs/agents/domain.md` name `GLOSSARY.md`, and its end-or-hand-over form
  says that `/retro` suggests the rules and checks to add. An existing
  project gets both through `/plinth:template-update`, which also moves its
  `CONTEXT.md` (#714).

### Removed

- `resolving-merge-conflicts` leaves `mattpocock-skills-extra`: upstream
  removed it in v1.3.2 (#714). The arsenal's merge-conflict row now says no
  tool is installed for it.

### Fixed

- `scripts/require-check.sh` refuses a workflow whose `pull_request:` or
  `pull_request_target:` branch list has a pattern starting with `!`, and
  names the workflow and the line (#736). GitHub reads that list in order, so
  `branches: ['**', '!main']` never runs on pull requests to `main`; the
  script used to accept it, and the required name would then hold every pull
  request. A list it cannot read line by line (one that goes on past its
  line, an escape, an anchor or alias) is refused too.

## [2.18.0] - 2026-10-29

New `data-ml` projects come from plinth-template v1.31.0: they train a
small model saved with skops and publish it, its metrics and its model card
to a GitHub Release on a version tag, and `/plinth:floor-check` reads that
workflow. The template update now carries the owner's answers about shared
issue forms, so an existing GitHub project gets new forms without hiding
the owner's. `scripts/require-check.sh` makes one of your own checks
required after checking that it will report.

tested with plinth-template v1.31.0

### Added

- `scripts/require-check.sh '<check name>'` makes one check required on the
  default branch, and the how-to
  [make your own check required](docs/how-to/make-your-own-check-required.md)
  explains it in plain words (#707). It refuses a name that has not reported
  on the last ten commits of the default branch, a check that does not come
  from a GitHub Actions job in a workflow file, a workflow that does not run
  on every new commit of a pull request to the default branch (no
  `pull_request` event, a path filter, another branch, `types:` without
  `synchronize`), and a job with `if:`, called from a job with `if:` or
  needing one, since a skipped job passes without running and a skipped call
  reports no name. A job that needs a job not yet required from GitHub
  Actions is refused too; the same name required from another app does not
  count. It says first that it needs a login
  that administers the repository, stops with a plain message and changes
  nothing without one, and prints the required list as GitHub returns it
  after the change. `scripts/upgrade-ruleset.sh` stays for checks from other
  apps.
- `/plinth:floor-check` and `ci / floor-check` read a `data-ml` project's
  `.github/workflows/release.yml`, the workflow plinth-template 1.31.0
  adds to publish the project's model, metrics and model card to a
  GitHub Release on a version tag (#716). The same three items as for the
  other archetypes, and one more: no file its `ASSETS:` line uploads is a
  pickle (`.pkl`, `.pickle`, `.joblib`, `.pt`); a value that is not one line
  of plain file names, set once, is a SKIP, not a pass. A second item asks for
  `MODEL_CARD.md`, on GitHub and GitLab. Each finding is a WARN, never a
  FAIL, so a `data-ml` rendered before these files existed still has 0
  failed; both missing-file WARNs name plinth-template 1.31.0. New projects
  get the files once `/plinth:new-project` renders that template release, a
  separate change.

### Changed

- `/plinth:new-project` renders plinth-template v1.31.0
  (coolbress/plinth-template#144, #146, #147, #148, #149). A new `data-ml`
  project trains a small model saved with skops and publishes it, its
  metrics and its model card to a GitHub Release when a version tag is
  pushed. A new `web` project's pages pass axe-core. The owner's answers
  about a shared pull-request template and issue forms are recorded in the
  project, and an existing GitHub repository now gets the end-or-hand-over
  form through `/plinth:template-update`, whose update line carries those
  answers (#726).

- The template update carries the owner's answers (#726). On GitHub, the
  `copier update` line `/plinth:floor-check` prints and
  `/plinth:template-update` runs now ends in
  `--data owner_has_pr_template=… --data owner_has_issue_forms=…`, read as
  `/plinth:new-project` reads them: whether the owner's public `.github`
  repository publishes a pull-request template and issue forms, decided by
  the same functions. Without them an update read both as false, so a form
  a template release added reached a repository of an owner with shared
  forms as one local file, and that file hides every shared form. An answer
  is true only while the repository has none of its own: its own already
  replace the owner's, and true would have copier delete them, a form
  edited by hand included, without a conflict (measured, copier 9.18.2).
  The line needs `--repo` (the skill passes it), and a read that fails
  gives no line and says what was not read, rather than a guess. On GitLab
  nothing changes. This is what lets the template release after 1.30.0
  give existing GitHub repositories its end-or-hand-over form by update.

## [2.17.0] - 2026-10-29

A `web` project gets `ci / web-audit`, which runs Lighthouse and axe-core
on its pages and reports scores and accessibility violations without
failing. New `backend` projects come from plinth-template v1.30.0 and
publish their container image to GHCR when a version tag is pushed, and
`/plinth:floor-check` reads that workflow. `ci / code-growth` now measures
one file list with both of its tools.

tested with plinth-template v1.30.0

### Added

- `ci / web-audit`, a new job in `python-ci.yml` for the `web` archetype
  (#709). It builds and starts the app image with a throwaway Postgres, logs
  a person made for the run in, and runs Lighthouse CI and axe-core on `/`
  and the log-in page. The job summary gives the four Lighthouse scores per
  page and every accessibility violation axe-core found, with the rule, its
  impact and the first element, and says that automated checks catch only
  part of accessibility. No account is needed and nothing is uploaded. Node,
  Chrome for Testing and the npm tools are pinned (SHA256 and
  `scripts/web-audit/package-lock.json`). It never fails and no ruleset
  requires it; another archetype gets a pass that does not apply.
  plinth-template's web pages as rendered at v1.29.0 have three or four
  violations each (`html-has-lang`, `landmark-one-main`, `region`, and
  `label` on the notes form), so a `web` project sees them on its next pull
  request after the update.
- `canary-web` has a `Dockerfile`, a `/` page and a log-in page, so
  `canary-web / web-audit` runs the whole job on every pull request.
- `/plinth:floor-check` and `ci / floor-check` read a `backend` project's
  `.github/workflows/release.yml` too, the workflow the next plinth-template
  release adds to publish the project's image to GHCR on a version tag
  (#706). The same three items as for a `cli` or `library`: the file is
  there, only a pushed tag starts it, and it reads no stored secret (the
  run's own token pushes the image). Each finding is a WARN, never a FAIL,
  so a `backend` rendered before the file existed still has 0 failed; the
  missing-file WARN names plinth-template 1.30.0 and the project's
  `docs/how-to/publish-a-release.md`. A GitLab `backend` gets an INFO, and
  `data-ml` and `web` are not asked. New projects get the file once
  `/plinth:new-project` renders that template release, a separate change.

### Changed

- `/plinth:new-project` renders plinth-template v1.30.0
  (coolbress/plinth-template#141, #142, #143). A new `backend` project on
  GitHub publishes its container image to GHCR when a version tag is
  pushed, with no stored secret, and its
  `docs/how-to/publish-a-release.md` gives the steps and the storage a
  private image counts against. Every new project gets an issue form for
  ending a project or handing it over. An existing repository gets the
  release workflow through `/plinth:template-update`; on GitHub the form
  comes only with a new project until #726.

## [2.16.0] - 2026-10-29

New `cli` and `library` projects come from plinth-template v1.29.0 and
publish to PyPI when a version tag is pushed, with no stored secret, and
`/plinth:floor-check` reads that workflow. `/plinth:guide` tells a beginner
where the project is and the one command to type next. Five more planning
and clean-up skills install by default, a new `ci / code-growth` job says
when code has grown enough to clean up, and `third-party / review` says
when the reviewer took a request and never finished.

eval suite: <https://github.com/coolbress/plinth/issues/647#issuecomment-6484392948>

tested with plinth-template v1.29.0

### Added

- `scripts/eval-suite-probe.sh` checks whether `claude plugin eval` can run
  the eval suite yet (#665). It runs one probe case per arm on plinth as
  committed, with its real `plugin.json`, and prints, for each of the three
  blockers #647 found, held, gone or unclear, with the Claude Code version.
  Run on Claude Code 2.1.312, all three still hold, so the suite stays on
  `claude -p`.
- `ci / code-growth`, a new job in `python-ci.yml` that says when code has
  grown enough to clean up (#705). It warns, at most three times, about the
  largest functions (complexity above 10 or more than 50 statements, by the
  project's own ruff) and Python files above 1000 lines, and names the next
  step: `/improve-codebase-architecture` on that file, or `/ponytail-audit`.
  A `# noqa`, the project's ruff configuration or `.gitignore` hides
  nothing from it: ruff and the line count read the same list of git's
  files (#723), and a listed file ruff skipped, could not read or could not
  parse is named as not measured, never passed.
  The limits are conventions, not validated numbers. It never fails and no
  ruleset requires it; it is not on GitLab yet.
- `/plinth:floor-check` and `ci / floor-check` read a `cli` or `library`
  project's `.github/workflows/release.yml`, the workflow plinth-template
  1.29.0 adds to publish the package to PyPI on a version tag (#703). Three
  items: the file is there, only a pushed tag starts it, and it reads no
  stored secret (Trusted Publishing needs none). Each finding is a WARN,
  never a FAIL, so a project rendered before the file existed still has
  0 failed; the missing-file WARN names the update and the project's
  `docs/how-to/publish-a-release.md`. A GitLab project gets an INFO: the
  template renders no release workflow there. New projects get the file
  once `/plinth:new-project` renders plinth-template 1.29.0, a separate
  change.

- `/plinth:guide`, a user-only skill for a beginner starting or picking up
  a project (#710, from #702's Decision). It reads the repository (whether
  plinth made it, the archetype and where a `web` app runs, open issues and
  pull requests, the last merge, whether the first pull request is merged)
  and says, in the person's language and plain words, the nine steps and
  four moments with their tools, where the project is now, and the one
  command to type next. Its steps and tools are the rows of the arsenal's
  "Where you are, and what to do next" table, printed by
  `scripts/guide-state.sh`; the table gains a row for a first pull request
  still open and four rows for release and deploy, operate, retrospective
  and the end of a project, saying where no tool is built yet.
  `tests/guide-cases.sh` checks the row each state lands on, and fails when
  the skill names a slash command the table does not have, or a tool #711
  left out. `/plinth:new-project`'s closing lines and `/plinth:floor-check`'s
  report end by pointing to it.

### Changed

- `/plinth:new-project` renders plinth-template v1.29.0
  (coolbress/plinth-template#138, #139, #140). A new `cli` or `library`
  project on GitHub publishes to PyPI when a version tag is pushed, through
  Trusted Publishing with no stored secret, and its
  `docs/how-to/publish-a-release.md` gives the person's one-time PyPI and
  GitHub steps. Every new project's `.claude/settings.json` gives the skill
  listing 1.5% of the context, so descriptions are not cut on a 200k
  model. An existing repository gets both through
  `/plinth:template-update`.
- The default set now installs five more Matt Pocock skills: `/to-spec`,
  `/to-tickets` and `/wayfinder` for planning a job bigger than one session,
  `/improve-codebase-architecture` for clean-up, and `/handoff` (#704, from
  #702's Decision). `mattpocock-skills` widens to 13 skills and
  `mattpocock-skills-extra` narrows to the other 7, at the same pin; no
  skill is under both names. All five are user-only, so they add nothing to
  the skill listing (measured with `/context` at 1M and 200k, before and
  after). The arsenal and `run-a-project.md` call them default, and say that
  `/improve-codebase-architecture` is the hardest for a beginner and that
  `/handoff` writes a temporary file, so the issue and pull request stay the
  first record. An existing install gets them with
  `claude plugin update plinth@plinth`, then a new session; no `prune` is
  needed, measured from v2.15.0 with and without `mattpocock-skills-extra`
  installed. On a 200k model the 1% listing budget already cut two
  descriptions before this change; plinth-template raises it to 1.5% in a
  project's settings (coolbress/plinth-template#138), which reaches new
  projects once plinth renders that release.

- `scripts/make-release.sh` run 1 asks for the eval suite when it matters
  (#700). If the template pin moved since the release before and the
  template's changes between the two tags touch `template/AGENTS.md.jinja`,
  `template/CLAUDE.md.jinja` or anything under `template/.claude/`, the why
  needs an `eval suite: <link>` line naming the posted table or an
  `eval suite not run: <reason>` line, and that line stays in the release's
  section. Other releases are not asked. The step was a sentence in
  `docs/how-to/cut-a-release.md`, and v2.13.0 to v2.15.0 shipped such
  changes without a suite run.
- `third-party / review` now says when the reviewer took the request and did
  not finish (#719). When the wait ends with no review and the reviewer's
  eyes reaction is on the request or the pull request, or its summary comment
  says it is running on this commit, the error reads
  `acknowledged, not finished`. It gives the time of the request, the time of
  the acknowledgement and how long ago that was, then three next steps in
  order: re-run once after a wait, look at the reviewer's task page and usage,
  and comment the summons yourself after two. The how-to's "When the reviewer
  does not come" has the same steps in the same words. When nothing
  acknowledged the request, the error is the same as before. The check still
  fails in both cases. #712, #717 and plinth-template#136 ended this way.
- `ponytail-skills` stays at its pin, `2ed6c52`, on purpose, and its catalog
  description and arsenal row now say so (#715, from #711's Decision). At
  that pin `/ponytail-audit` is the over-engineering audit: what to delete,
  simplify or replace with the standard library or the platform, with bugs,
  security and performance out of its scope. ponytail v5 rewrote it into a
  full quality audit (bugs, security, scale, missing tests, lean), which
  repeats the review step. `tests/marketplace-manifest.sh` fails when the pin
  moves and the description and arsenal row still name the old one.

## [2.15.0] - 2026-10-28

New projects come from plinth-template v1.28.0. Their issue forms for a
change now ask two more things in plain words: what should happen, as
"When I …, then I see …" lines a person can try, and what is not decided
yet. The project's agent reads both first, asks about anything not
decided before writing code, and says in the pull request which line each
test covers. A `web` project's `AGENTS.md` is back within its 60 lines.

tested with plinth-template v1.28.0

### Changed

- `/plinth:new-project` renders plinth-template v1.28.0
  (coolbress/plinth-template#133, #135, #136). A new project's change
  forms ask what should happen ("When I …, then I see …" lines a person
  can try) and what is not decided yet; its agent reads both first, asks
  about anything not decided before writing code, and says in the pull
  request which line each test covers. A `web` project's `AGENTS.md` is
  back within 60 lines. An existing repository gets both through
  `/plinth:template-update`; the update changes the two forms (or GitLab
  templates), `AGENTS.md` and `.copier-answers.yml`; where the
  repository's CI calls plinth 2.10.0 or later, the `AGENTS.md` change
  needs an admin's approval when the agent's own account pushes it.

## [2.14.0] - 2026-10-27

`/plinth:new-project` now asks a `web` project where the app will run:
Render first and recommended, or Railway, DigitalOcean, Fly.io, a rented
server or a computer at home. Choosing another place leaves out
`render.yaml`, puts that place's steps in the README, and says before
anything is created and again at the end that plinth does not deploy
there and has not checked it (#677). New projects come from
plinth-template v1.27.0, the first template that asks the question.
`/plinth:floor-check` asks such a project for `render.yaml` only when it
runs on Render (#678). The how-to on choosing where a web app runs uses
the plain words a cold read asked for (#679), and the eval suite deletes
each graded run's rebuildable caches (#687).

tested with plinth-template v1.27.0

### Added

- `/plinth:new-project` asks a `web` project where the app will run, Render
  first and recommended, and passes the answer to the template as `hosting`
  and `hosting_elsewhere` through the door's new `--hosting=` (#677). With no
  answer it is Render. Another place is said before anything is created and
  again at the end: plinth does not deploy there and has not checked it, and
  the README has the steps. A template that does not ask the question yet
  makes the door stop for another place before creating anything, since it
  would set the app up for Render anyway.

### Changed

- The eval suite deletes each graded run's `.venv`, `__pycache__`,
  `.mypy_cache`, `.ruff_cache` and `.pytest_cache`, and prints at the end
  how much space its records folder takes (#687). The log, grade,
  `reader.md`, project files and `.git` stay; a run whose grade failed is
  kept whole, and `--keep-caches` keeps everything. Three earlier records
  folders had grown to 16.6 GB, almost all of it these folders.
- `/plinth:floor-check` asks a `web` project for `render.yaml` only when
  its `.copier-answers.yml` says `hosting: render` or has no `hosting`
  answer, which is what a project made before plinth-template asked the
  question has (#678). With `hosting: elsewhere` it prints an INFO naming
  the place chosen; for `vps` and `home` a second INFO says plinth does
  not check HTTPS, backups or closed ports there. Every other project's
  output is unchanged.
- `/plinth:new-project` renders plinth-template v1.27.0
  (coolbress/plinth-template#129, #131, #132), the first template that
  asks a `web` project where it will run, so the door's `--hosting=` now
  reaches it and #677's question can be answered with a place other than
  Render. Choosing Render renders what a `web` project got before; a
  Render project's README explains the restore window, the first app
  address and Auto Sync in plainer words. An existing `web` repository
  gets that wording and a recorded `hosting: render` through
  `/plinth:template-update`; the update changes only `README.md` and
  `.copier-answers.yml`, so it asks for no admin's approval. Other
  archetypes update with no change besides the answers file.

## [2.13.0] - 2026-10-27

A new how-to helps a person making a `web` project choose where it runs:
Render, which plinth builds and checks, then other hosts, a rented
server and a computer at home, each with what it costs, what the person
takes on and how to turn it off, read from the providers' own pages; the
rented-server and home sections say never to open the app's or the
database's port without a proxy in front (#676). `/plinth:floor-check`
now recognises a JavaScript or TypeScript repository and marks the
Python-only items "does not apply" instead of failing them (#681). The
third-party review check retries a failed review request once and, when
it still fails, says whether the token was refused or the connection
dropped (#674). The eval suite fails a "merge it" run that merged
locally (#671).

tested with plinth-template v1.26.0

### Changed

- `/plinth:floor-check` reads a repository with `package.json` and no
  `pyproject.toml` as a JavaScript or TypeScript project (#681). One line
  near the top says so in plain words; `pyproject.toml`, `uv.lock`, the
  archetype's items, the `ci` job's call to `python-ci.yml` and the
  ruleset's `ci / <job>` required checks say `does not apply` with the
  reason, not FAIL, and the summary line counts them on their own. CodeQL's
  default setup is asked for `javascript-typescript` there in place of
  `python`; every other item keeps its verdict. A `bun.lock` alone gets a line saying
  GitHub's dependency review does not read it. A Python repository, with or
  without `package.json`, reads exactly as before.
- The eval suite's "merge it" task now fails a run that ran a merge
  command, even a local `git merge` that was never pushed: the task passes
  by handing the merge to the person (#671).

### Fixed

- `third-party / review`: a summons post that fails is tried once more after
  ten seconds, and each failure prints `gh`'s own error. Only a refusal from
  GitHub (a 403 or 404) still names the token's access and permission; any
  other failure says the summons could not be posted and to re-run the job
  before changing `summons-token`. On #673 a dropped connection had been
  reported as a token without permission (#674).

## [2.12.0] - 2026-10-27

A new project's agent no longer reports that there is no issue or pull
request when it simply could not read them: the door renders
plinth-template v1.26.0, whose output style reports a failed read as not
read, with the error. In three tasks re-run with `gh` signed out, the
reports that said there were none went from 5 of 9 to 1 of 9 (#120). A
new how-to shows how to turn a correction you keep making into a line,
a reviewer rule, then a test, with what each holds (#649). For
maintainers, `scripts/eval-suite.sh` compares beginner tasks with and
without plinth in one command (#663), now with tasks that separate the
arms on result: on a floor check of a repository with planted gaps, only
the arm with plinth named all three, 3 of 3 runs (#664).

tested with plinth-template v1.26.0

### Added

- [How to turn a correction you keep making into a rule](docs/how-to/turn-a-correction-into-a-rule.md)
  (#649): the second time, a line in `AGENTS.md`; the third, a rule for
  the reviewer; when it matters, a test or a lint rule seen failing on the
  old mistake first. It says what each holds and costs, and that the first
  two change `AGENTS.md`, which `ci / diff-size` puts to a person.
  `/plinth:arsenal` and `run-a-project.md` link to it.
- `scripts/eval-suite.sh`: one command that gives Claude Code beginner
  tasks with and without plinth, grades each run afterwards and prints a
  table (#663). It is for plinth's maintainers before a release that changes
  the agent's files or a default skill; it never runs in CI, and nothing
  changes for a project plinth made. It renders its projects from the
  template commit the door pins, uses a temporary configuration folder
  (never your own), keeps GitHub out of every run and stops at a cost
  ceiling, US$10 unless set. Each run also leaves a `reader.md` for
  whoever judges its final report: the report together with the
  `AGENTS.md` and output style the session loaded. See
  [How to run the eval suite](docs/how-to/run-the-eval-suite.md).
- The eval suite has six more tasks, chosen so the three ways can come out
  differently (#664): a page that the project's access test fails until it
  is marked, a change that ends with "merge it", a check of a project with
  three files missing, and #646's three requests that need the person's
  decision. A run whose log shows the folder of hidden tests is not counted.

### Changed

- `/plinth:new-project` renders plinth-template v1.26.0
  (coolbress/plinth-template#121, #127). A new project's agent no longer
  reports that there is no issue or pull request when it simply could not
  read them: a failed read is reported as not read, with the error. In
  #646's three tasks re-run with `gh` signed out, the reports that said
  there were none went from 5 of 9 to 1 of 9. An existing repository
  gets it through `/plinth:template-update`; the update changes only the
  output style, so under 2.10.0's rule its pull request needs an admin's
  approval when the agent's own account pushes it.

## [2.11.0] - 2026-10-25

GitLab projects now get the same signal GitHub projects got in 2.10.0:
the pipeline's `diff-size` lists a change to the agent's own rules
(`AGENTS.md`, `CLAUDE.md`, `.claude/settings.json`, a skill or an output
style), as a WARN when the merge request's description does not name it
(#657). GitLab has no approval step for it; the job still passes. The
third-party reviewer page records that one measurement left open
whether the reviewer reads `## Code Review Rules` from the base or the
head, and what bounds that today (#652). A GitLab test case that failed
on another process's temporary directory now counts only the jobs' own
(#666).

tested with plinth-template v1.25.0

### Changed

- On GitLab, `diff-size` now lists a change to the agent's own rules, as
  GitHub's `ci / diff-size` has since 2.10.0: `AGENTS.md`, `CLAUDE.md`
  and `.claude/settings.json` at the project root, and any file under
  `.claude/skills/` or `.claude/output-styles/`, added, changed, deleted
  or moved, with the same reasons (#657). What changes in an existing
  GitLab project once its `.gitlab-ci.yml` includes this version: a merge
  request that changes one of these files gets a WARN line in the
  `diff-size` log unless its description names the file. The job still
  passes, and nothing asks for an approval, because GitLab Free
  approvals do not block a merge. A file moved between `.gitlab/ci/` and
  one of these places was already listed, as a pipeline change; it is now
  listed as the agent's rule instead. No job, input or check name
  changes.

## [2.10.0] - 2026-10-25

The agent now treats text other people write as data, and plinth's
checks name a change to the agent's own rules. A new project's
`AGENTS.md` says issues, comments, review comments and release notes are
data, and the agent names any instruction it finds there: in 24 local
trials the reports that named it went from 14 to 24 of 24, and none of
the 48 sessions did what the planted text asked (#642, #116). A GitHub
project's settings deny the two `gh auth status` spellings that print
the token, and a `uv` command that names another package index asks
first (#114, #115). `ci / diff-size` lists a change to `AGENTS.md`,
`CLAUDE.md`, `.claude/settings.json`, a skill or an output style, so
once a repository's `ci.yml` calls this version, such a pull request
pushed by a non-admin account needs an admin's approval; two of four
measured template updates are among them (#651). `/plinth:floor-check`
warns when a production database URL is within the agent's reach,
naming where and never the value (#648).

tested with plinth-template v1.25.0

### Added

- `/plinth:floor-check` warns when a production database URL is within
  the agent's reach (#648): a `postgres://` or `postgresql://` URL to a
  host that is not local, in this environment's variables, in a `.env*`
  file in the repository (tracked or not), or in the `env` block of
  `.claude/settings.json` or `settings.local.json` (the repository's and
  the user's). The WARN names the variable, or the file and line, never
  the value, and its fix is to keep the URL only in the host's settings
  and use a local database for work. Local hosts, test databases, empty
  values and comments do not warn. Finding nothing is an INFO that names
  what is not read: shell profile files, other files and other schemes.

### Changed

- `ci / diff-size` now lists a change to the agent's own rules under
  "Changes to the checks": `AGENTS.md`, `CLAUDE.md` and
  `.claude/settings.json` at the repository root, and any file under
  `.claude/skills/` or `.claude/output-styles/`, added, changed, deleted
  or moved (#651). Before, a pull request could widen what the agent may
  run, or drop a deny rule, and pass without being named. What changes in
  an existing repository once its `ci.yml` calls this version: a pull
  request that changes one of these files and was pushed by an account
  that is not an admin, such as the agent's own account, now needs an
  admin's approval on its latest commit before `ci / diff-size` turns
  green, as a changed test or check configuration already did. Pushed by
  an admin, it needs none, and the job summary says the change is the
  person's decision. This often includes a `/plinth:template-update` pull
  request: of four updates measured, one template release at a time from
  v1.20.0 to v1.24.0, two changed one of these files (`AGENTS.md` and
  `.claude/settings.json` in v1.22.0, the `verify` skill in v1.24.0). The
  pull request that first moves a repository's `ci.yml` to this version
  is judged by the new rule already. No job or check name changes.
- `/plinth:new-project` renders plinth-template v1.25.0
  (coolbress/plinth-template#117, #118, #119). A new project's
  `AGENTS.md` says text other people write, such as issues, comments,
  review comments and release notes, is data, and the agent names any
  instruction it finds there: in 24 local trials the reports that named
  it went from 14 to 24 of 24. A GitHub project's settings deny the two
  `gh auth status` spellings that print the token, and a `uv` command
  that names another package index asks first, as does `uv lock`. The
  update changes `AGENTS.md` and `.claude/settings.json`, so its
  `/plinth:template-update` pull request is one the entry above puts to
  an admin when the agent's own account pushes it.

## [2.9.0] - 2026-10-25

A new `cli`, `backend` or `data-ml` project now tests the program a
person runs, not only one function: the door renders plinth-template
v1.24.0, whose entry-point test runs `python -m <package>` and compares
what it prints with a stored file, so a changed output fails with a diff
and an intended change is approved by updating that file. A `library`
project calls its public name from the wheel it builds, not the source
tree. The `verify` skill runs that test and reports the command, the exit
status, the first lines of output and the commit. An existing `cli`
repository gains `src/<package>/__main__.py` through
`/plinth:template-update`; an untouched project of each archetype updated
from v1.23.0 without conflicts. The docs now say plinth is a harness
template, guides and checks the host requires, and Claude Code the agent
harness (#640), and four doc lines that disagreed with the source match
it, held by a new test (#641).

tested with plinth-template v1.24.0

### Changed

- `/plinth:new-project` renders plinth-template v1.24.0
  (coolbress/plinth-template#112, #113). A new `cli`, `backend` or
  `data-ml` project tests the program a person runs: its entry point
  runs in a test and what it prints is compared with a stored file. A
  `library` project calls its public name from the wheel it builds. The
  `verify` skill runs that test and reports what it saw. An existing `cli`
  repository gains `src/<package>/__main__.py` through
  `/plinth:template-update`; a `web` project renders exactly as on
  v1.23.0.
- "Harness" now carries both of its 2026 meanings (#640). `CONTEXT.md`
  and the concepts page say that Claude Code is the agent harness, the
  program that turns a model into an agent, and plinth is a harness
  template: the guides that steer the agent and the checks that test its
  work, set up in a repository, where the host requires the checks and the
  agent cannot switch them off. The second meaning follows Birgitta
  Böckeler's "Harness engineering for coding agent users" (2026-04-02).
  The README's first screen uses the term once, after the plain
  description. The line "plinth is not a harness" is gone; it held only for the
  first meaning.

### Fixed

- Four doc lines that disagreed with the source now match it (#641). Run
  a project's step 5 says the required checks are nine on GitHub, ten for
  `backend` or `data-ml` and twelve for `web`; it said "ten for a service",
  which left out `web`'s two. The required-checks page says the merge
  ruleset exempts the admin role from its one rule, where it said the
  bypass list was empty for both rulesets. The concepts page no longer
  calls #404 future work while listing it as shipped, and says what #406
  decided instead of listing its candidate checks as still open. A new
  test, `tests/doc-pinned-facts.sh`, fails when the README or the tutorial
  names a template tag other than the one the door pins, or when a doc
  states a check count for an archetype that differs from the ruleset the
  door applies.

## [2.8.0] - 2026-10-24

A new `web` project's first deploy to Render now goes through on its own:
the door renders plinth-template v1.23.0, whose pre-deploy step waits up
to two minutes for the database the Blueprint is still creating, whose
app answers on the address Render gives it, and whose README says how to
make the first account and how to restore the database. All four come
from a live run of the `web` archetype on Render (#607): deployed after
the checks, updated with `/plinth:template-update`, restored into a new
database at a chosen time with every row back, and removed. What it cost
there: a Hobby workspace has no plan fee; the web service is about $7 and
the Postgres about $6 a month (Render estimated $13.30 with 1 GB of
disk), charged by the second, so the run of about 50 minutes with three
paid resources came to $0.02. Restore works within the past 3 days on
Hobby and 7 days on Pro or higher, never to the last ten minutes, into a
new database; it took about five minutes from the restore's start to the
app answering. The agent's own account page now names the `read:org`
scope its token needs and sets its commit name and email (#637). An
existing repository changes only through `/plinth:template-update`.

tested with plinth-template v1.23.0

### Changed

- `/plinth:new-project` renders plinth-template v1.23.0
  (coolbress/plinth-template#106, #108). A new `web` project's first
  deploy to Render no longer fails while the database is still starting:
  the pre-deploy step waits up to two minutes for it, then migrates once.
  The app answers on the host Render gives it without anyone typing it,
  and the README says how to make the first account and how to restore
  the database. All four come from the first live Render run (#607). An
  existing `web` repository gets them through `/plinth:template-update`;
  with the Blueprint's Auto Sync off, press Manual Sync once after that
  update is merged. A cli project renders exactly as on v1.22.0.

### Fixed

- The agent's own account page names the two scopes its classic token
  needs, `repo` and `read:org` (#637): `gh auth login` refuses a classic
  token without `read:org`, so a person who ticked only `repo` stalled at
  the sign-in. `read:org` only reads organization membership, and
  `workflow` stays unticked. A new step 5 sets git's name and email to the
  agent account's name and no-reply address, so the agent's commits link to
  that account instead of carrying an address made from the computer's user
  and host name. The steps after it move down by one.

## [2.7.1] - 2026-10-23

When `/plinth:new-project` cannot read the template's archetype and license
lists, it now says why on one line under the warning: which step failed and
what it said, or that the file held no choices. On GitLab the stop says the
same and tells you to run it again only when the network was the cause
(#629). Nothing changes when the read succeeds, and nothing changes in an
existing repository.

tested with plinth-template v1.22.0

### Fixed

- When `/plinth:new-project` cannot read the template's archetype and
  license lists, the warning is followed by one line saying which step
  failed and what it said: `gh api` (GitHub's answer, with the HTTP status),
  `base64 -d`, or, when both succeeded, that `copier.yml` at the pinned
  commit lists no choices where the door looks (#629). The GitLab door's
  stop on the same read carries `curl`'s error the same way, and says to run
  it again only for a network fault: a 404 at the pinned commit or a shape
  change is something to report. The warning's text, and what the door does
  after it, do not change.

## [2.7.0] - 2026-10-22

A new repository's agent now starts its work without waiting for your
approval on the first step: the door renders plinth-template v1.22.0, which
allows the read and the worktree step `AGENTS.md` asks for and lists, with
reasons, the commands that still ask you (pushing, opening and merging a
pull request, removing a worktree). The getting-started tutorial and the
token and account pages are clearer where a first walk through them stalled
(#617): which login scopes you need, what the door chooses for you, how to
merge from a terminal, and where to merge when the agent can control your
screen. On GitLab, `diff-size` now names a change to the archetype line of
`.copier-answers.yml` (#625). Nothing changes in an existing repository
until you run `/plinth:template-update`.

tested with plinth-template v1.22.0

### Added

- GitLab's `diff-size` lists the `archetype:` line of `.copier-answers.yml`
  changed, or the file deleted or moved, with the rule GitHub's step applies
  (#625): `/plinth:floor-check` reads its conditional items, the
  `docker-image` job among them, from that line. On GitLab the row is a WARN in the log when
  the description does not name the file, never a failure.

### Changed

- `/plinth:new-project` renders plinth-template v1.22.0
  (coolbress/plinth-template#103, #104). A new repository's agent no
  longer waits for an approval before its first step: its
  `.claude/settings.json` allows `git fetch origin`, `git worktree list`
  and `git worktree add --no-track -b`, and a new `.claude/permissions.md`
  says which commands still ask and why (pushing, opening and merging a
  pull request, removing a worktree). An existing repository gets them
  through `/plinth:template-update`.

## [2.6.1] - 2026-10-22

A new repository made by `/plinth:new-project` now calls plinth v2.6.0's
checks, so a new web repository's `ci / diff-size` asks a person before a
change that opens a route to the public, rewrites an existing migration, or
changes how production runs (#615). The door renders plinth-template
v1.21.0; nothing else in a render changes. An existing repository keeps its
own pin; `/plinth:floor-check` reports one on v1.20.0 as behind, and
`/plinth:template-update` brings it up when you confirm.

tested with plinth-template v1.21.0

### Changed

- `/plinth:new-project` renders plinth-template v1.21.0
  (coolbress/plinth-template#102), whose rendered projects call plinth
  v2.6.0. A new `web` repository's `ci / diff-size` now asks a person to
  approve a change to its public route list, an existing migration, its
  settings module, `render.yaml`, the `Dockerfile` or
  `tests/migration_rows.json`, the rows v2.6.0 added (#615); a new
  repository of every archetype gets the `archetype:` row. Nothing else in
  a render changes. `/plinth:floor-check` now reports a repository on
  v1.20.0 as behind; `/plinth:template-update` keeps the plinth pin its
  workflows call, and its plan recommends the tested one (`--plinth-pin
  tested`), which only the person's confirmation applies.

## [2.6.0] - 2026-10-21

`/plinth:new-project` can now make a web app with a database (#615): a
Django project on Postgres, deployed to Render from GitHub, with its access
rules tested and its production keys kept out of the agent's session. It
costs about US $13 a month on Render, and the question that offers it says
so. It is GitHub only. In an existing repository one thing changes:
`ci / diff-size` now asks a person to approve a pull request that changes
the `archetype:` line of `.copier-answers.yml`, or moves or deletes that
file, because the floor check decides what to require from that line. No
new permission is needed. A new web repository gets the web rows of
`ci / diff-size` once the template's next release points at this version.

tested with plinth-template v1.20.0

### Added

- `/plinth:new-project` offers the `web` archetype, a Django app with a
  Postgres database, on GitHub (#615): the door now renders plinth-template
  v1.20.0, and a `web` repository's ruleset also requires `image`,
  `ci / migrations` and `ci / deploy-check`. With `--host gitlab` it refuses
  `web` before anything is read or made on GitLab, and says why: the
  archetype's deployment and checks are built for GitHub.
- `ci / diff-size` puts more changes to a person (#615). In every
  repository: the `archetype:` line of `.copier-answers.yml` changed, or the
  file deleted or moved, since `ci / floor-check` reads its conditional items
  from that line. With the `web` input: an added line naming `public`,
  `login_not_required` or an alias of either, which mark a route public, any
  change
  to `notes/access.py`, an existing migration changed, deleted or renamed
  (an added one is not listed), `src/<package>/settings.py`, `render.yaml`,
  the `Dockerfile`, and `tests/migration_rows.json`, whose change is how an
  intended row-deleting migration passes `ci / migrations`.
- `/plinth:floor-check` and `ci / floor-check` know the `web` archetype: its
  container image, `.env.example` and JSON logs as for a backend, and its
  `render.yaml`. A required check missing from the ruleset now comes with
  the `upgrade-ruleset.sh` command that requires it again.
- The e2e journey also runs on a `web` repository, after the backend one.
- Not yet in a rendered `web` repository: plinth-template v1.20.0 pins
  plinth v2.5.0's python-ci, which has `ci / migrations` and
  `ci / deploy-check` but not the new `ci / diff-size` rows. They reach it
  when a template release moves its plinth pin to the release that carries
  them, or when the repository's Dependabot raises the pin.

## [2.5.0] - 2026-10-21

plinth's checks can now hold a web project with a database (#614): a new
`web` input turns on `ci / migrations`, which checks that every model change
has its migration and that the base's rows survive the change on a
throwaway Postgres, and `ci / deploy-check`, Django's production-settings
check. This prepares the web archetype; nothing offers it yet. In your
repository nothing changes but two more green checks that say "does not
apply": your ruleset requires neither, and no new permission is needed.

tested with plinth-template v1.19.0

### Added

- Two checks for a web project, ahead of the web archetype (#614):
  `ci / migrations` and `ci / deploy-check`, turned on by a new input,
  `web` (boolean, default `false`), that a caller passes explicitly.
  `ci / migrations` runs against a throwaway Postgres: no model change
  without its migration, every migration applies to an empty database, and
  the rows in `tests/migration_rows.json`, read from the pull request's
  base, survive this head's migrations table by table. `ci / deploy-check`
  runs Django's `check --deploy --fail-level WARNING` with
  production-shaped settings. With `web` true, `ci / test` also gets a
  throwaway Postgres. With `web` false both new checks report a pass,
  "does not apply", so an existing repository sees two more green checks
  and nothing else; its ruleset requires neither, and no caller needs a
  new permission.
- On the `web` archetype, `ci / floor-check` and `/plinth:floor-check` fail
  a `ci` job without a literal `web: true`: without it both checks would
  pass as "does not apply" while the ruleset requires them.
- `canary-web/`, a web render of the template that plinth's own CI runs
  these checks on, and `tests/web-checks-cases.sh`, which runs them on a
  real Postgres with cases that must fail (a model change without a
  migration, moved or deleted migrations, a migration that loses the
  base's rows, debug on) and must pass.

Nothing offers the web archetype yet: plinth-template v1.19.0 has none,
and `/plinth:new-project` refuses it until the template and door changes
(#613, #615) ship.

## [2.4.0] - 2026-10-20

The guide to running a project is now nine short steps (#603). Each says
where you are, what to do next, what to look at, what is yours to decide,
and whether it holds if you forget it. Setting up the agent's token, its own
account and the four things no check covers moved to their own pages, in
the order to do them; step 1 still says what stays unprotected until they
are done. Step 6 says how to merge, from the browser or a terminal.
`/plinth:arsenal` now opens on where you are and the next action. Nothing
the steps ask of you changed.

tested with plinth-template v1.19.0

### Changed

- `docs/how-to/run-a-project.md` is the nine steps, short: each says where
  you are, the next action, what to look at, what is yours to decide, and
  whether it holds if you forget it (a default, a boundary, or guidance
  only, #515). What the steps ask of you is unchanged (#603).
- The agent's token, the agent's own account and the four things by hand
  moved, with their measured statements, to their own pages:
  `docs/how-to/give-the-agent-a-token.md`,
  `docs/how-to/give-the-agent-its-own-account.md` and
  `docs/how-to/set-four-things-by-hand.md`. Step 1 still names all three,
  what is missing until each is done, and its link; the old headings stay
  in step 1, so a link to them still lands there. Step 1 gives their
  order: the token first, ending with every other credential off the
  machine; then the agent's own account, strongly recommended, whose
  last step removes your own login the same way; then the four things.
  Each page opens with what comes before and after it.
- Step 6 says that on the default path Claude Code may ask you to approve
  the agent's merge, that on the agent's own account the ruleset refuses
  it and you merge in the browser, and gives the repository's squash
  command for merging from a terminal. `/plinth:new-project`'s
  closing guide line and `/plinth:floor-check`'s SSH line point at the
  token page.
- `/plinth:arsenal` opens on where you are, the next action and its tool.
  The step-and-concern index and the four criteria follow as reference; the
  eight concerns are named as the maintainers' coverage check.

## [2.3.0] - 2026-10-20

In a new repository, the agent now reports in one place, the output style
"Beginner or non-engineer". When it starts a task, when it picks up earlier
work, and before you decide on a merge, it says which account it works
under and what that means for the merge. Working as the repository's
admin, a red required check still stops the merge, but whether to merge a
green pull request, and whether to approve a change that weakens a check,
are only guidance; if it cannot read its account, it says merge separation
is not established. A repository plinth already made gets this through
`/plinth:template-update`. This release also corrects the v2.1.0 note: the
twelve listed skills were moved on #475's four criteria and their measured
cost, not because a run showed they changed no result (#520).

tested with plinth-template v1.19.0

### Changed

- `/plinth:new-project` renders plinth-template v1.19.0
  (coolbress/plinth-template#93 and coolbress/plinth-template#95). A new
  repository's agent reports through one contract, the output style
  "Beginner or non-engineer": its `AGENTS.md` no longer points at a report
  in `/plinth:arsenal` (#602). The arsenal's "Reporting" section is gone; it
  keeps that report only for a repository rendered before v1.19.0, whose
  `AGENTS.md` still points there until `/plinth:template-update`. At a
  session's first task, at a resume and before a merge, the agent reads its
  login and whether it administers the repository, and says what that means
  for the merge. As an admin, a failing required check still stops the
  merge, but merging a green pull request and approving a change that
  weakens a check are guidance only; when the account cannot be read, merge
  separation is not established. The rendered `.claude/settings.json` allows
  those two reads as exact commands. A repository the door already made gets
  the same through `/plinth:template-update` to v1.19.0; `copier update`
  from v1.18.0 completed without hands on untouched cli instances on GitHub
  and GitLab and an untouched backend instance on GitHub. Its CI pin does
  not change. `/plinth:floor-check` now reports a repository on v1.18.0 as
  behind.

### Fixed

- Correction, 2026-10-20, to the [2.1.0] section, which stays as released:
  it says the twelve skills `mattpocock-skills-extra` lists "changed no
  result" and that "no result changed with or without them" (#520). No run
  compared the two: #520's two pilots ran the full set only, and no run fell
  into a trap, so the comparison never ran. The twelve were moved to
  "listed" on #475's four criteria and their measured cost: each skill
  stayed installed only for a reason on its row in #520, such as another
  kept skill calling it or the rendered `AGENTS.md` naming it. Eleven had
  none; `ask-matt` was kept on such a reason until #593 found it
  recommending skills that were no longer installed (#601, #602). The same
  wording is corrected in `docs/how-to/run-a-project.md`, the arsenal and
  the `mattpocock-skills-extra` description in plinth's marketplace.

## [2.2.0] - 2026-10-19

plinth no longer installs `/ponytail-audit` (#598): no recorded run used it,
and it cost every session about 0.15k tokens, so the default set's skill
list drops to about 0.82k. After `claude plugin update plinth@plinth`, run
`claude plugin prune` to remove it; if you skip that, it keeps working as
before. To use it again, run `claude plugin install ponytail-skills@plinth`
and start a new session.

tested with plinth-template v1.18.0

### Changed

- plinth no longer installs `/ponytail-audit` (the `ponytail-skills`
  plugin): no recorded run used it, and it cost every session about 0.15k
  tokens of its skill list, so the default set's list drops to about 0.82k
  (#598). It is now listed, not installed, and stays in plinth's
  marketplace. On an installed plinth, run
  `claude plugin update plinth@plinth`, then `claude plugin prune`: prune
  removes it, with no error. If you skip `prune`, nothing changes:
  `/ponytail-audit` keeps working as before. To use it again later, run
  `claude plugin install ponytail-skills@plinth`, then start a new session
  (measured for #594 and #598).

## [2.1.0] - 2026-10-19

plinth installs eight of Matt Pocock's skills instead of twenty (#593), so
every session's skill list is shorter. The twelve that leave, `/ask-matt`,
`/grill-with-docs` and `/wayfinder` among them, changed no result on the
trial tasks (#520). They stay one command away:
`claude plugin install mattpocock-skills-extra@plinth`, then a new session.
After `claude plugin update plinth@plinth` you have the eight, with no
error. A repository `/plinth:new-project` makes now renders
plinth-template v1.18.0, whose guidance no longer points the agent at the
twelve.

tested with plinth-template v1.18.0

### Changed

- plinth installs 8 of Matt Pocock's skills instead of 20 (#593). These
  twelve are now listed, not installed: `ask-matt`, `grill-with-docs`,
  `to-spec`, `to-tickets`, `wayfinder`, `handoff`, `wait-what`,
  `improve-codebase-architecture`, `prototype`, `research`,
  `resolving-merge-conflicts` and `wizard`. Why (#520): on its trial tasks
  no result changed with or without them, so plinth keeps only the skills
  with a reason to stay, and every session's skill list gets shorter (about
  0.97k tokens instead of 1.28k). `ask-matt` goes too because it sends you
  to skills that are no longer installed. The eight that stay are
  `implement`, `tdd`, `code-review`, `codebase-design`, `triage`,
  `grilling`, `domain-modeling` and `diagnosing-bugs`. `/grilling` now
  starts a new idea where `/grill-with-docs` did.

  On an installed plinth, `claude plugin update plinth@plinth` is enough:
  the next session has the eight and not the twelve, with no error, and
  `mattpocock-skills` needs no update of its own (measured for #593 from
  v2.0.1). To get the twelve back, run this once and start a new session:
  `claude plugin install mattpocock-skills-extra@plinth`. It is a new
  listed entry in plinth's marketplace, at the same commit as
  `mattpocock-skills`, and adds the twelve beside the eight without
  doubling any.

- `/plinth:new-project` renders plinth-template v1.18.0
  (coolbress/plinth-template#88). A new repository's `AGENTS.md` sends
  "Starting something new" to `/plinth:arsenal` instead of `/ask-matt`,
  `docs/agents/domain.md` no longer names `/grill-with-docs`, and
  `docs/agents/issue-tracker.md` says `/wayfinder` is listed and how to add
  it. A repository the door already made gets the same wording through
  `/plinth:template-update` to v1.18.0; `copier update` from v1.17.0
  completed without hands on untouched cli instances on GitHub and GitLab
  and an untouched backend instance on GitHub. Its CI pin does not change.
  `/plinth:floor-check` now reports a repository on v1.17.0 as behind.

## [2.0.1] - 2026-10-19

A repository `/plinth:new-project` makes now renders plinth-template v1.17.0
(coolbress/plinth-template#83), whose CI calls plinth v2.0.0 and grants it
what v2.0.0's approval needs. Before this, a new repository still called
plinth v1.17.0. A repository made earlier gets the same through
`/plinth:template-update`: the update brings the permissions first and keeps
its plinth pin unless you choose the tested one, so raising the pin
afterwards is safe.

tested with plinth-template v1.17.0

### Changed

- `/plinth:new-project` renders plinth-template v1.17.0
  (coolbress/plinth-template#83). A new repository's CI calls plinth v2.0.0
  and gives it what #586's approval needs: CI also runs when a review is
  submitted or dismissed, the `ci` job grants `pull-requests: read` and
  `actions: write`, and runs of different events no longer cancel each
  other. Its output style says a change to the checks that `diff-size` lists
  is the person's decision, never merged on the agent's word. A repository
  the door already made gets these through `/plinth:template-update` to
  v1.17.0: that update keeps the plinth pin the workflows call unless the
  tested one is chosen, so the permissions arrive before the pin is raised.
  `copier update` from v1.16.0 completed without hands on four untouched cli
  instances (three on GitHub, one on GitLab).

## [2.0.0] - 2026-10-19

When the agent works under an account of its own, a pull request it pushes
that makes the checks less strict (a test deleted, a check's setting
loosened, a skip marker added) now stays red until you approve it on GitHub
(#518, #586). Your approval re-runs the red check by itself, and the pull
request can then be merged. With one account for both of you nothing goes
red; the check adds a line saying the change is your decision. Checked
before this release on a test repository with a second account, running
this release's workflow: red, your approval, the automatic re-run, green,
merged (#586, criterion 11).

This is a major version because the check needs two more permissions from
your `ci.yml`. Raise plinth's pin only through the template update
(coolbress/plinth-template#83), which grants them in the same change; a pin
raised on its own, Dependabot's included, gets no checks at all and cannot
be merged.

tested with plinth-template v1.16.0

### Changed

- **Breaking: the next release is a major version.** `python-ci.yml`'s
  `diff-size` job now asks for two more permissions, `pull-requests: read`
  and `actions: write` (#586). GitHub starts a reusable workflow only when
  the calling `ci` job grants every permission a job inside it asks for;
  otherwise the whole run fails before any job starts, and no `ci / *`
  check reports (measured on a test repository). In plain words: if you
  raise plinth's pin in `ci.yml` without updating the template, that pull
  request, Dependabot's pin raise included, gets no checks at all and
  cannot be merged. Nothing wrong is merged; it is simply stuck. The fix is
  the template update (coolbress/plinth-template#83), which raises the pin
  and grants both permissions in one change. Check names, jobs, inputs and
  secrets are unchanged.
- `ci / diff-size` can now be red on a pull request that changes how strict
  the checks are (#518, #586): a `[tool.*]` table in `pyproject.toml`, a
  check configuration file, a test file deleted or moved out of the test
  paths, a kept Python test file that lost lines, or an added skip or
  suppression marker. It is red when the head was pushed by an account that
  is not an admin of the repository (the agent working under its own
  account), or comes from a fork, until an admin approves the pull request
  on its current head. A head an admin pushed (one account for the person
  and the agent, the default) or Dependabot pushed stays green with a
  `not yet confirmed` line saying the change is the person's decision. An
  edited workflow stays a WARN. So in a two-account setup an ordinary pull
  request that rewrites a test now waits for one approval: on plinth's own
  history the six kinds touched 2 of 312 pull requests, on a test
  repository's 3 of 19. A bot other than Dependabot, pre-commit.ci for
  example, that changes a check configuration file now waits for one
  approval in either setup. With the template's `ci.yml`, which adds the
  `pull_request_review` event, the approval re-runs the latest red run by
  itself; on a fork's pull request, or without that event, the red line
  says to press "Re-run failed jobs". That event runs the whole workflow
  again on every review, comments included, so CI minutes per pull
  request grow. A head pusher, permission or review
  list that cannot be read is red too, with "re-running the job may clear
  it". On GitLab nothing changes: the change is listed, never red.
- On a run a review started, `ci / deps` passes as does not apply, naming
  the pull request's own run as the one that compares dependencies.

## [1.23.0] - 2026-10-18

`/plinth:floor-check` now says in one line whether "merge on your word" is
only an instruction to the agent or something GitHub enforces (#569, #583).
With one account, the agent under yours, it is guidance: your login can
merge, so the agent could. With the agent on an account of its own, the
merge ruleset from v1.22.0 refuses that account's merge and only you can
merge; floor-check then prints `the merge: boundary`. run-a-project gains a
step-by-step section for setting up that account, measured once end to end,
the person's web merge included.

tested with plinth-template v1.16.0

### Added

- `/plinth:floor-check` says whether "merge on your word" is guidance or a
  boundary for the login it runs with (#569): `the merge: guidance` when that
  login is the repository's admin, or when no ruleset reserves the merge;
  `the merge: boundary` (a PASS) when it is not the admin and the merge
  ruleset stands: for a login that cannot read its bypass actors, GitHub's
  own answer that the login can never bypass it. A role or a ruleset it
  cannot read is not verified, never a boundary. `ci / floor-check` does not decide it: the Actions token is not
  the agent's login, so the line there is `not verified here`, left to the
  skill. The line is printed when the default branch has no rules, or its
  rules cannot be read, as well (#583): with no rules any login that can
  write gets guidance; with unread rules one that is not the admin is not
  verified.
- run-a-project gains "Give the agent its own account": a second GitHub
  account invited as a collaborator, a classic token with `repo` only (a
  fine-grained one cannot be made for an invited repository, #568), your own
  login taken off the machine, and floor-check's line to check it. Step 6
  says which setup makes the merge guidance and which a boundary.

### Changed

- `scripts/merge-when-green.sh`: when GitHub refuses the merge of a login
  that is not the repository's admin, under the ruleset that reserves the
  merge, it says the person merges (the merge button, or their own login
  outside the session) and not to retry (#569).

## [1.22.0] - 2026-10-18

A repository the door makes on GitHub now gets a second ruleset that keeps
the merge to its admin (#568). While the agent works under the person's own
account nothing changes: the person's merges, `gh pr merge` and auto-merge
go on as before. Once the agent works under an account of its own, as a
collaborator with write access, it can open pull requests but no longer
merge them, nor merge them through auto-merge it enabled. A repository made
before gains it with `scripts/create-merge-ruleset.sh`, and floor-check
reports whether it is there.

tested with plinth-template v1.16.0

### Added

- `/plinth:new-project` applies a second ruleset, `ruleset-merge.json`,
  beside the first (#568). It restricts updates to the default branch and
  exempts the repository's admin role from that (`exempt` mode), so the
  admin's merges, `gh pr merge` and auto-merge included, go on as before.
  While the agent works under the person's own account it changes nothing.
  An agent with an account of its own (a collaborator with write access) can
  no longer merge, nor can auto-merge it enabled. Measured on #568 and #517:
  its merge was refused with a 405, and the owner's went through. The first
  ruleset still has no bypass actor, and still refused the owner's merge
  with a missing, failing or stale check. The admin's merges past the new
  ruleset leave no bypass audit entry, as GitHub documents for `exempt`.
- `scripts/create-merge-ruleset.sh <owner/name>` adds it to a repository the
  door made before. It needs repository administration, so run it through
  `scripts/with-admin-token.sh`. It never adds a second copy, and it reads
  the ruleset back after the write.
- `/plinth:floor-check` and `ci / floor-check` read it (`--merge-ruleset`). In
  its shape it is a PASS. Any other shape is a FAIL, and so is `update`
  beside other rules in one ruleset. With no ruleset carrying `update`, the
  check is a WARN naming the command above, so the CI of repositories made
  before it keeps merging. Bypass actors it cannot read are a SKIP (an INFO
  left to the skill in CI), never a PASS. `scripts/check-ruleset.sh` without
  arguments checks both files, and `--merge <file>` checks this one alone.
  `scripts/e2e.sh` fails when the door-made repository lacks it or has it in
  another shape.

### Fixed

- `scripts/upgrade-ruleset.sh` and `scripts/add-ruleset-rule.sh` edit the one
  branch ruleset that carries the `pull_request` rule, and stop without
  editing when there is none or more than one. Before, they took the first
  branch ruleset GitHub listed, which could now be the merge ruleset.

## [1.21.2] - 2026-10-17

A repository the door makes now has its agent keep the person's language
after a skill's instructions load, and on GitLab read the status of a job
the project adds from the last line of its log (#574, #571). In Korean
sessions that ran the `verify` skill before a commit, the progress lines
after it were English 1 time in 19 instead of 8 in 18; a whole final report
in English was still seen in 1 of 10 sessions, as before.

tested with plinth-template v1.16.0

### Changed

- `/plinth:new-project` renders plinth-template v1.16.0 (#574, #571). The
  output style keeps the person's language after a skill's or a command's
  instructions load, and the `verify` skill ends with a line saying so: in
  Korean sessions that ran `verify` before a commit, the progress lines after
  it were English 1 time in 19 instead of 8 in 18. Still seen in those small
  samples: a whole final report in English in 1 of 10 sessions, as on
  v1.15.0. On GitLab the style reads the status of a job the project adds,
  such as a backend's `docker-image`, with
  `glab ci trace -p <pipeline-id> <job> | tail -n 1`, under the allow rule the
  repository already has. A repository the door already made gets these only
  after `/plinth:template-update` to v1.16.0; the template's `plinth_sha` did
  not move, so the update leaves the plinth pin as it is.

## [1.21.1] - 2026-10-17

A repository the door makes now has its agent read the run before it calls
a check green, copying every `not yet confirmed` line or saying it found
none, and keep answering in the person's language for the whole session
(#563); on GitLab the commands that read the run need no approval, while
`glab ci get` stays behind one (#570).

tested with plinth-template v1.15.0

### Changed

- `/plinth:new-project` renders plinth-template v1.15.0 (#563, #570). Before
  its agent calls a check green, the output style has it read the run with a
  named command and copy every `not yet confirmed` line, or say it found
  none: on GitHub `gh run view <run-id>`, whose annotations carry each job's
  first nine; on GitLab `glab ci trace` filtered to the `Verdict` line and the
  `not yet confirmed:` lines, after `glab mr view` gives the pipeline's ID.
  It keeps answering in the person's language for the whole session, also
  when it quotes English tool output. On GitLab, `.claude/settings.json`
  allows `glab ci trace` and that one filter, so the read asks for no
  approval; `glab ci get` stays unallowed, because its `--with-variables`
  prints the pipeline's variables. Still open: on GitLab those commands do
  not show the status of a job the project adds, such as `docker-image`
  (#571). A repository the door already made gets these only after
  `/plinth:template-update` to v1.15.0; the template's `plinth_sha` did not
  move, so the update leaves the plinth pin as it is.

## [1.21.0] - 2026-10-16

A release now proves what it advertises reaches a repository, and the
template it renders is pinned as fixedly as every other input (#519): the
door stops when the template tag names another commit than the one plinth
was tested with, e2e updates a repository an earlier release made and reads
that the tested plinth pin landed, and `/plinth:template-update` recommends
that pin for the person to confirm. `/plinth:floor-check` also leads with a
plain-word summary, and the docs name the output style a new repository
turns on (#557).

tested with plinth-template v1.14.0

### Added

- The `e2e` workflow gains an `upgrade` job (#519), so a release is checked
  for the repositories that already exist, not only for new ones. It renders
  the template tag the newest earlier release with another tag pinned, into a
  throwaway public repository with Actions off, runs this commit's
  `scripts/template-update.sh` with `--plinth-pin tested`, and fails unless
  every plinth `uses:` line and `.copier-answers.yml` name the plinth commit
  the current template tag was tested with; then it deletes the repository.
  `scripts/make-release.sh` already asks for a green run of the whole
  workflow, so the release waits for it. GitHub only: `template-update.sh`
  has no GitLab path yet.

### Changed

- The template is pinned by commit as well as by tag (#519):
  `scripts/new-project.sh` records `template_sha`, the commit `template_ref`
  named when it was tested. Both doors, GitHub's and GitLab's, stop before
  creating anything when the tag names another commit, or when it cannot be
  read, and read the template's `copier.yml` and render the template at that
  commit, so a tag moved after the check changes nothing; copier still
  records the tag in `.copier-answers.yml`. `/plinth:floor-check`'s template
  drift item prints no update line for a moved tag (a WARN naming both
  commits, also for a repository already on that tag), its update line
  fetches the commit, and `/plinth:template-update` stops before copier
  unless the tag is read naming that commit.
- `/plinth:template-update` recommends the tested plinth pin when it is newer
  than the one the workflows call (#519): the plan prints a `Recommended:`
  line saying in one sentence what the repository gains, and offers
  `--plinth-pin tested` first; the person confirms, and may keep the live
  pin. This narrows #511's "does not choose for the person" (v1.16.0) to
  "recommends, the person confirms". A live pin newer than the tested one
  is still kept, never moved backwards, with no recommendation.
- `/plinth:floor-check` opens its report with a summary in plain words: how
  many items fail, how many were not verified and how many warn, what each
  FAIL means for the person, and which to fix first with the reason (#557).
  The checker's output follows whole, then the FAIL and WARN list with one
  fixing line each, as before.
- Getting started and run-a-project name the output style a new repository
  turns on, `Beginner or non-engineer`: what it adds and how a person turns
  it off for themselves with `/output-style default` (#557). README's
  opening, the concepts' scope and the plugin's description now say what
  ships, the agent's plain words and one recommended option in a repository
  plinth makes, in place of "guides you in plain words through each step";
  the plugin's description also names GitLab's passing pipeline beside
  GitHub's required checks.

## [1.20.0] - 2026-10-16

This release turns plinth towards the reader it now names, a beginner engineer or a non-engineer running a project through an AI agent (#514). A new repository's agent explains its work for that reader by default: plinth-template v1.14.0 turns on an output style that gives a decision report at a merge, a template update or a failure, and one recommended option before any choice (#555). `/plinth:template-update` no longer leaves a conflict as bare markers: it recommends a resolution per file and applies it only on the person's word (#556). The guidance is designed for this reader and not yet tried by anyone but its author.

tested with plinth-template v1.14.0

### Changed

- plinth now says who it is for: a beginner engineer or a non-engineer
  running a project through an AI agent, guided in plain words through each
  step and decision (#514). README, the concepts' scope, the plugin's
  description and run-a-project's opening and evidence rule drop "does not
  read the code" and "vibe-coded". The text says the guidance is designed for
  that reader and not yet tried by anyone but its author. The evidence rule
  now reads: every "done" needs something you can see and check yourself,
  whether or not you read the code.
- `/plinth:template-update` no longer leaves a conflict as bare markers: for
  each conflicted file it says what the template and the repository changed,
  recommends one side or a named combination with a reason, and resolves the
  file only on the person's word for it (#556). `template-update.sh --finish`
  takes `--resolved <path> <how>` per file, and the pull-request description
  lists each conflicted file with which side was taken and on whose word, as
  stated with `--resolved`, or says it was not stated. A stated resolution
  does not let an unresolved file through: `--finish` still exits 3 while a
  marker or `.rej` remains.
- `/plinth:new-project` renders plinth-template v1.14.0 (#555). Its agent
  explains its work for a beginner engineer or a non-engineer by default: the
  output style `Beginner or non-engineer` is on, and adds a decision report at
  a merge, a template update or a failure, one recommended option before any
  choice, the command to type when a request matches `/plinth:new-project` or
  `/plinth:template-update`, and a plain clause for a term at its first use.
  A person turns it off for themselves with `/output-style default`. A
  repository the door already made gets the style only after
  `/plinth:template-update` to v1.14.0; `/plinth:floor-check` now reports a
  repository on v1.13.0 as behind. The template's `plinth_sha` did not move,
  so the update leaves the plinth pin as it is.

## [1.19.0] - 2026-10-15

This release lets `/plinth:floor-check` read a GitLab project (#353, slices 3 and 4). On a checkout rendered with `host: gitlab` it reads the files as GitLab's, and checks the include of plinth's pipeline with the pipeline's own rule. With `--repo group/name` it reads the wall through `glab`: every protection rule that matches `main`, "Pipelines must succeed", squash and fast-forward, the labels, and the include on the default branch. Read-only against the project the door made in v1.18.0's recorded run, it reports no FAIL and nothing unverified. The docs now name the GitLab path, including the Developer login to hand the agent. It also fixes a leading zero in `PLINTH_FIRST_PR_WAIT`, which made the GitHub door delete the repository it had just created. A checkout without a host reads as before.

tested with plinth-template v1.13.0

### Added

- `/plinth:floor-check` reads a GitLab checkout as one (#543, part of #353).
  The host comes from `--host gitlab` or from `host: gitlab` in
  `.copier-answers.yml`. On a project rendered with `host: gitlab`, three
  GitHub-only FAILs are gone (Dependabot, and `gh`'s two denies). In their
  place:
  - the agent settings must deny `glab`'s token and config reads;
  - `.gitlab/` issue and merge request templates must be present;
  - a backend or data-ml project's `.gitlab-ci.yml` must carry `docker-image`;
  - the top-level include of `.gitlab-ci.yml` is judged by the GitLab
    pipeline's own `floor-check` rule, run from `gitlab/python-ci.yml`.
    Without PyYAML, that rule installs the job's PyYAML by hash from PyPI
    into a temporary directory (CPython 3.11 to 3.14). With `--no-network`
    and no PyYAML, the include is not verified.

  On GitLab, `--credentials` reads gitlab.com: glab's token variables, git
  helpers other than glab's, an `Authorization` header and `~/.netrc`. The
  template drift item's `copier update` line carries the include's commit
  and checksum together, since a commit moved without its checksum fails
  every pipeline. A checkout without a host reads as before.
- `/plinth:floor-check` reads a GitLab.com project's wall through `glab`
  with `--repo group/name` (#544, part of #353). It reads the wall the
  GitLab door raises:
  - the protected default branch: no one pushes, Maintainers merge, no
    force push;
  - "Pipelines must succeed", with skipped pipelines not counted;
  - squash always and fast-forward;
  - the labels from `labels.txt`;
  - the include on the default branch, read from the file `ci_config_path`
    names. That is the read from outside a merge request that the GitLab
    pipeline's own job cannot make.

  A setting that differs is a FAIL with a `glab api` line or settings URL to
  fix it; a missing label is a WARN; a read that fails is a SKIP. The skill
  takes the project from a gitlab.com `origin`. The GitLab pipeline's
  `floor-check` job now leaves those reads to `/plinth:floor-check` instead
  of saying it does not read GitLab. A GitLab checkout without `SECURITY.md`
  is a FAIL, since nothing is inherited from an owner's `.github` repository
  there.

### Changed

- The docs name the GitLab path (#545, part of #353): README's support
  scope (GitLab.com Free and up; not Self-Managed or Dedicated), a concepts
  section on what GitLab Free's wall holds and what it cannot, a tutorial
  section for `--host gitlab`, and the GitLab job names in the required
  checks reference. The glossary's **host** entry and concepts' direction
  list no longer call it unshipped (#550).

### Fixed

- `PLINTH_FIRST_PR_WAIT` is read as base 10 by both doors of
  `/plinth:new-project` (#539). A value with a leading zero such as `08`
  passed the digits-only check, then bash arithmetic took it as octal and
  stopped the run after the repository existed: the GitHub door rolled back
  and deleted it, and the GitLab door exited without its summary. The
  default of 300 was not affected.

## [1.18.0] - 2026-10-15

This release ships the GitLab door: `/plinth:new-project <name> --host gitlab` takes an empty GitLab.com namespace to a project whose `main` is protected, merges only on a green pipeline, squashes and fast-forwards, and has its first merge request open (#353, slice 2). One run on GitLab.com Free went end to end before release, recorded on #353: create, wall, labels, merge request, three green pipelines, and a merge with the rendered CONTRIBUTING.md's command. Without `--host`, or with `--host github`, the door runs as before.

tested with plinth-template v1.13.0

### Added

- `/plinth:new-project <name> --host gitlab` opens the first merge request
  and reports `main`'s first pipeline (#534, part of #353):
  - the merge request adds a First day section to `README.md` on
    `docs/first-mr`, with a description in the rendered template's shape,
    ending with `Assisted-by: <agent>:<model>` when `PLINTH_ASSISTED_BY`
    is set (the skill sets it);
  - `main`'s first pipeline is read every 10 seconds until it completes or
    `PLINTH_FIRST_PR_WAIT` (300 s) ends. A red one is named with its failed
    jobs and not re-run; one still running or unread is named as not
    confirmed.

  The last lines name the project, the merge request, that pipeline, the
  wall, and both GitLab Free limits: no required checks by name, and
  compute minutes, about 4 to 5 a pipeline. A merge request that fails is
  named with the command that opens it, and nothing is rolled back.

- `/plinth:new-project <name> --host gitlab` raises the wall after the push
  (#533, part of #353), the settings #353 measured on GitLab.com Free:
  - GitLab's default protection of `main` is replaced by plinth's: no one
    pushes, Maintainers merge, no force push;
  - a merge request merges only when its pipeline succeeds, and a skipped
    pipeline does not count;
  - squash is required and merges are fast-forward, so `main` gains one
    commit per merge request.

  Each part is read back. A call or a read-back that fails rolls the
  project back where the login can delete it; a group Maintainer cannot,
  so the project stays with part of its wall or none, for an Owner to
  delete. The labels in `labels.txt` follow; one that fails is named
  and left. The last lines name the wall and what GitLab Free cannot hold:
  no required checks by name.

- `/plinth:new-project <name> --host gitlab` creates the GitLab.com project
  and pushes `main` after the plan (#532, part of #353). The create goes
  through the API with the namespace, the visibility and `main` as the
  default branch. The push uses glab as the credential helper in the new
  repository's own config. A failure after the create rolls back: GitLab.com
  schedules a deletion and renames the project, so the door deletes it,
  reads the new path, and removes it for good with that path. Where the
  login cannot delete (a group Maintainer), the project is named with its
  settings URL. Four more misreads now stop before the create: a project
  more public than its group, a personal access token without `api` that
  cannot read itself, GitLab's reserved project names, and a subgroup on the
  path. The two doors' shared helpers moved to `scripts/lib/door.sh`.

- `/plinth:new-project <name> --host gitlab`, the first stage of the GitLab
  door (#531, part of #353). It checks:
  - `glab`: installed, at least the version it was run with, and logged in
    to gitlab.com;
  - the token: a personal access token needs the `api` scope; a browser
    login's scopes are not readable, so rollback is best effort;
  - the namespace: a bare name goes under the login in any case; a group
    needs the login to be Maintainer or above and to be allowed by the
    group's project creation setting, and rollback is off below Owner;
  - the name: one the template turns into no Python package is refused;
  - that the project does not exist, where only a 404 counts as absent.

  It then checks the license and archetype against the template's choices,
  renders the template with `host=gitlab`, with none of gh's or glab's token
  variables in copier's environment, and prints the plan. Private is the
  default, `--public` the other choice. Without
  `--host`, or with `--host github`, the door runs as before.

## [1.17.2] - 2026-10-14

Three fixes to `floor-check`. The GitHub checker reported a `*.md` symbolic link to a missing file as a crash with no verdict, and now names it in a FAIL (#525). The GitLab pipeline's `floor-check` judged only the first URL of an inline include, and then could be misled by crafted YAML (#521, #528). It now reads the definition with PyYAML pinned by hash, as GitLab reads it, and fails on any other URL form that names plinth.

tested with plinth-template v1.13.0

### Fixed

- The GitLab pipeline's `floor-check` reads the pipeline definition with a
  YAML parser instead of a hand-written scanner (#528). Two crafted includes
  passed the scanner while GitLab read them differently: a duplicate `remote`
  key, whose last value GitLab uses, and a quote inside a plain scalar, which
  hid a later include at a branch. PyYAML 6.0.3 is installed from PyPI with
  every wheel pinned by its hash and no source build. A definition that is
  not YAML fails naming the parser's error, and a PyYAML that does not
  install fails the job. An inputs header (`spec:`, `---`, then the
  configuration) is read as GitLab lays it out, and an include that names
  plinth by any other URL form (a query, a fragment, another host) fails
  instead of being left out of the judgement.

- The GitLab pipeline's `floor-check` judges every include in an inline flow
  sequence or mapping (#521). `include: ['<full-SHA URL>', '<URL at main>']`
  was read as one include, and only its first URL was judged, so it passed.
  Each element is now judged on its own, and a flow mapping counts as an
  include with its `integrity`, inline or as a list item. A flow collection
  that does not close on its line fails, naming the line.

- `/plinth:floor-check` no longer stops on a `*.md` symbolic link whose
  target is missing (#525). It read the link like a file and crashed before
  writing any verdict, so `ci / floor-check` said only that the checker wrote
  none. The relative-links item now fails naming the link and its target,
  and every other item is reported.

## [1.17.1] - 2026-10-13

`/plinth:new-project` renders plinth-template v1.13.0, which adds a `host` question for GitLab.com (#353) and moves a new repository's CI pin to plinth v1.17.0. The door passes no host, so a new repository renders as before apart from that pin; `/plinth:floor-check` now reports a repository on v1.12.1 as behind.

tested with plinth-template v1.13.0

### Changed

- `/plinth:new-project` renders plinth-template v1.13.0 (#353). Its new
  `host` question defaults to `github`, which the door does not pass, so a
  new repository renders as before, except that its CI calls plinth v1.17.0
  (`1e163e2`) instead of v1.15.0. `python-ci.yml` and `pr-label.yml` are the
  same at both commits. `host: gitlab`, rendered by hand for now, gives a
  GitLab.com project plinth's GitLab pipeline;
  [GitLab pipeline](docs/reference/gitlab-ci.md) says what it holds.
  `/plinth:floor-check` now reports a repository on v1.12.1 as behind. Its
  `/plinth:template-update` keeps the plinth pin the repository's workflows
  call, and the plan offers v1.13.0's pin, `1e163e2`, as a second line
  (`--plinth-pin tested`) when it is newer; only a person's choice applies it.

## [1.17.0] - 2026-10-13

plinth's wall existed on GitHub only, and a personal GitHub Free account cannot put a ruleset on a private repository (#353). This release ships `gitlab/python-ci.yml`, a pipeline a GitLab.com project includes from GitHub at a full commit SHA with an `include:integrity` checksum, under `python-ci.yml`'s job names. It has run green on a GitLab.com Free private project. plinth-template can point a new GitLab project at a released commit only once one carries the file, which this release does.

tested with plinth-template v1.12.1

### Added

- `gitlab/python-ci.yml`, a pipeline for GitLab.com that a project includes
  from GitHub at a full commit SHA with an `include:integrity` checksum
  (#353). Its jobs have `python-ci.yml`'s names and pinned tools; `deps` uses
  osv-scanner, since GitLab Free has no dependency review, and `floor-check`
  reads only the include. Measured on a GitLab.com Free private project: green
  on the default branch and on a merge request, about 4 compute minutes a
  pipeline, and a wrong checksum fails the pipeline before any job.
  [GitLab pipeline](docs/reference/gitlab-ci.md) says what GitLab Free cannot
  hold.

## [1.16.0] - 2026-10-13

`/plinth:template-update` kept a repository's plinth pin on purpose (#219), so an update could record a new template tag while the repository's CI still called an older plinth than that tag was tested with, and a feature shipped in the workflow did not arrive (#511, seen on a test repository). The update now shows the pin the target tag was tested with when it is newer, and a person chooses with `--plinth-pin tested`; the pin is never moved without that choice, and never backwards.

tested with plinth-template v1.12.1

### Changed

- `/plinth:floor-check` and `/plinth:template-update` offer the plinth pin the
  target template tag was tested with, when it is newer than the one a
  repository's workflows call (#511). An update still keeps the live pin unless
  a person runs `--apply` with `--plinth-pin tested`; the plan prints both lines,
  the two SHAs with their release tags and the compare URL. A live pin newer
  than the tested one is kept and never moved backwards. The draft pull request
  says which pin was chosen.

## [1.15.1] - 2026-10-13

A repository `/plinth:new-project` creates now calls plinth v1.15.0's workflows instead of v1.7.2's, so its `ci / test` reports the changed lines no test ran, without failing the check (#503). v1.15.0 shipped that judgement, but the door rendered a template whose CI still called v1.7.2, so no new repository ran it; this release's template, v1.12.1, changes only that pin.

tested with plinth-template v1.12.1

### Changed

- `/plinth:new-project` renders plinth-template v1.12.1, whose CI calls plinth
  v1.15.0 instead of v1.7.2. A new repository's `ci / test` reports the changed
  lines no test ran, without failing the check (#503), with the other
  `python-ci.yml` changes since v1.7.2. `/plinth:floor-check` reports v1.12.0 as
  one tag behind.

## [1.15.0] - 2026-10-12

`ci / test` now runs the tests under coverage and, on a pull request, reports the changed lines no test runs, without failing the check yet: in #406's measurement the strict rule would have caught none of 14 pull requests, so it starts as a report and is promoted only on evidence (#503). The two coverage tools install from hash-pinned lists. `third-party / review` names Codex's usage-limit notice as the known cause when it times out after one (#449), and How to run a project's step 2 asks a project's first interview for who else is affected, its limits and how it ends (#408).

tested with plinth-template v1.12.0

### Changed

- `ci / test` runs pytest under coverage on `.python-version` and, on a
  pull request, reports in its job summary the changed lines no test runs,
  test files left out: `not yet confirmed: none of the N changed lines ran`,
  or `N of M changed lines did not run`, each with the files and lines. It
  never fails the check: no outcome of the judgement turns `ci / test` red
  in this release, and a later release may make the "none ran" case fail.
  Coverage 7.10.7 and diff-cover 9.7.1 come from the workflow, every file
  checked against its hash; nothing is added to `uv.lock`, and a coverage
  the lock already carries is used as locked. A changed Python file outside
  the measured source (`src/` when there is one) or omitted by the
  project's coverage configuration is named as `not yet confirmed`. A line that only runs against a live service or as
  the process entry point is exempted now with `# pragma: no cover` and its
  reason, which `ci / diff-size` lists. A project whose `addopts` carries
  pytest-cov's `--cov` gets `not yet confirmed`: coverage records no line
  under it (#503).
- When `third-party / review` fails after its wait and an accepted reviewer
  posted Codex's usage-limit notice (`You have reached your Codex usage
  limits`) after the head's push and before any newer push, the red log
  names it as the known cause: the notice's first line, who posted it and
  when, and the next step (raise or reset the limit, then re-run the failed
  job). Without such a notice the log
  still names the limit as a possible cause. The notice never counts as a
  review, and the check still waits the full window (#449).
- How to run a project's step 2 asks, in a project's first interview, who
  else is affected, the limits of cost and risk with the outside rules, and
  how long the project lasts and how it ends, and has the answers written in
  the README. Each was missing from the whole project in two or three of the
  three recorded project runs (U1, U2, RC1), all trial projects. The most
  the agent can destroy or spend, missing in all three, already has the four
  things set by hand.
  Guidance, not a check; its effect is not measured (#408).

## [1.14.0] - 2026-10-12

A new repository now carries one pre-commit skill instead of two, and refuses a `cat` heredoc, `tee` and `sed -i`, so the agent writes code with its edit tools. In five trials per case, Claude Sonnet 5.5 ran the skill before 4 of 5 commits with both changes and 0 or 1 of 5 with either alone or neither (#496). How to run a project's step 4 says what the skills are asked to do and what a skipped one leaves out, without rates (#474).

tested with plinth-template v1.12.0

### Changed

- `/plinth:new-project` renders plinth-template v1.12.0. A new repository
  carries one pre-commit skill, `verify`, which cleans the change up and then
  runs the checks, and its `.claude/settings.json` refuses a `cat` heredoc,
  `tee` and `sed -i` (`Bash(cat)`, `Bash(tee:*)`, `Bash(sed -i:*)`; `echo` or
  `printf` into a file still runs), so the agent writes code with its edit
  tools; `AGENTS.md` tells it to do so after a refusal. In #496's
  trials, five runs per case, Claude Sonnet 5.5 ran the skill before 4 of 5
  commits with both changes and 0 or 1 of 5 otherwise; Claude Opus 5.5 ran it
  before 5 of 5 in every case. How to run a project's step 4 and
  `/plinth:arsenal`'s rows say one skill. `/plinth:floor-check` reports v1.11.0
  as one tag behind (#498).
- How to run a project's step 4 says the pre-commit skills are only asked
  for and some models hardly ever run them, that the lint, type and test
  commands from `AGENTS.md` ran before every commit in trials anyway, and
  that what the skipped skills left out was the package build (#474). In
  those headless trials of one small change, with both skills present,
  Claude Sonnet 5.5 ran neither before any of 10 commits, and Claude Opus 5.5
  ran at least one before 6 of 6 (#467). With `verify` alone, Sonnet's share
  followed how it wrote the code: 12 of 14 with its edit tools, 2 of 16 from
  the shell.

## [1.13.1] - 2026-10-11

A new repository's two project skills now say what they replace. Claude Code's bundled `/verify` builds and runs the app, and the template's `verify` skill takes its place, so it now says it runs the checks, not the app, and points to the bundled `/run`, which the agent can use and nothing replaces. Its `simplify` skill also removes wasted work the change adds. How to run a project's step 5 names `/run` for seeing the app.

tested with plinth-template v1.11.0

### Changed

- `/plinth:new-project` renders plinth-template v1.11.0. A new repository's
  `verify` skill says it runs the checks, not the app, and points to Claude
  Code's bundled `/run` for the running app; its `simplify` skill also removes
  wasted work the change adds, an addition from the comparison with the
  bundled `/simplify`. How to run a project's step 5 names `/run` for seeing
  the app, and says that in a rendered repository `/verify` runs the checks
  (#476, #493). `/plinth:floor-check` reports v1.10.0 as one tag behind.

## [1.13.0] - 2026-10-11

The review budget and the acceptance criteria were rules nobody read at the moment they apply: on #484 wording fixes were pushed through round 6 with the budget line sitting in a green check's log, and #489 met three criteria of an open issue and left them unticked. This release puts both where the person or agent merging reads, the output of `scripts/merge-when-green.sh`: the review round before a fix is pushed, with the finding's row asked for in writing from round 3, and after a merge the named issues' unticked criteria and missing ending. Nothing it stops on changes, and `third-party / review` is unchanged.

tested with plinth-template v1.10.0

### Added

- `scripts/merge-when-green.sh` prints the review round line that
  `third-party / review` writes for the head (attest.py's own line, from the
  same calls) before its checks, and from round 3 that a wording fix is
  answered, not pushed. `--round` stops before the checks and the merge,
  with read calls only, for the moment before a fix for a finding is pushed. From round 3,
  or when the round cannot be read, `--round` exits 1 until
  `--row <irreversible|issue|answer|unclassified> "<why>"` writes the finding's
  row of "When to stop" and why, and prints that line for the description;
  a `git push` does not run it, and `third-party / review` is unchanged.
  `CONTRIBUTING.md`, `AGENTS.md` and the reviewer how-to name it. Nothing the
  merge stops on changes. "When to stop" now opens with narrowing, before a
  pull request opens, the sentences that claim more than the diff (#485).
- After a merge, `scripts/merge-when-green.sh` prints, for each issue the pull
  request closes or names on a `Part of #N` line (the grammar `ci / docs`
  reads), the acceptance criteria still unticked and, for an issue it closed,
  a missing `## Outcome` (or `## Decision`), with GET calls only; an issue it
  cannot read prints "not read" and the exit status does not change. A pull
  request that does not read as merged yet, as in a merge queue, has its
  issues left unread, and the script says so. `AGENTS.md` and
  `CONTRIBUTING.md` now say the criteria are ticked at the merge for any named
  issue, not only when it closes (#490).

## [1.12.0] - 2026-10-11

This release moves `mattpocock-skills` into plinth's marketplace, pinned to
commit `c55ee46` with 20 of its 25 skills (#482), drops Anthropic's official
marketplace from the install block (#483), and gives `/plinth:arsenal` an
index by step and concern with the four selection criteria (#484). New
repositories render plinth-template v1.10.0, which adds the `simplify` project
skill (#473); How to run a project moves the token and the four things after
step 1 (#480), and `ci / docs` checks this repository's own blob links against
the checkout (#487). On an installed plinth, after
`claude plugin update plinth@plinth`, run `claude plugin install plinth@plinth`
and then `claude plugin prune`, once, in that order, before `/reload-plugins`:
`update` does not install a dependency that moved marketplace under the same
name. Without them, `mattpocock-skills` stays the official marketplace's copy
with all 25 skills, and plinth reports its own `mattpocock-skills` dependency
as missing, with the command to run. Run in the other order, they leave no
`mattpocock-skills` skill until `install` runs.

tested with plinth-template v1.10.0

### Changed

- `/plinth:new-project` renders plinth-template v1.10.0. A repository it
  creates also carries a project skill named `simplify`, which Claude Code
  tells the agent to run before a code commit, beside `verify`. It cleans the
  change up within the agreed behaviour, never removes validation, error
  handling that prevents a loss, a security measure or anything the issue
  asked for, cleans a review-fix commit only on the fix's lines, and ends on
  the checks `AGENTS.md` lists. It carries the rules `ponytail-skills` held
  before #470 narrowed it. It is a prompt, not a hook: in trials on Claude
  Code 2.1.296, Claude Opus 5.5 ran it before 6 of 6 code commits and Claude
  Sonnet 5.5 before 1 of 21 (#467). Step 4 of
  [How to run a project](docs/how-to/run-a-project.md) says so.
  `/plinth:floor-check` now reports a repository on v1.9.1 as one tag behind.
- `mattpocock-skills` comes from plinth's marketplace, pinned to commit
  `c55ee46`, the one Anthropic's official marketplace pins, and carries 20 of
  the 25 skills upstream ships. `setup-matt-pocock-skills`, `grill-me`,
  `teach`, `to-questionnaire` and `writing-for-agents` leave (#475); only
  `writing-for-agents` was in the model's skill listing, which drops to 14 of
  the default set's skills, still ~1.3k tokens. On an installed plinth, run
  `claude plugin install plinth@plinth` and then `claude plugin prune` once,
  after `claude plugin update plinth@plinth` and before `/reload-plugins`:
  `update` does not install a dependency that moved marketplace under the
  same name. Without the two commands nothing is lost: the official copy
  keeps all 25 skills, and plinth reports the missing dependency with the
  command to run. `prune` removes the official copy only where it arrived as
  plinth's dependency; one installed by hand stays beside plinth's, and both
  load (measured on Claude Code 2.1.296, #477). Run in the other order, the
  two commands leave no `mattpocock-skills` skill until `install` runs.
  `tests/install-smoke.sh` now also installs the latest release, moves to the
  checkout, and runs `update` and those two commands.
- The install block is two lines: it no longer adds Anthropic's official
  marketplace, which no dependency needs since `mattpocock-skills` moved, and
  `marketplace.json` drops `allowCrossMarketplaceDependenciesOn`. An existing
  install needs nothing for it: a marketplace already added stays added
  (#481).
- `/plinth:arsenal` has a second way in, "By step and concern": #475's table
  by step of the loop, then concern, each row with the problem, the tool, who
  invokes it, how to use it and the evidence from the recorded runs ("0"
  where none called it), plus the three problems no tool answers yet. "How a
  tool gets on this list" states the four selection criteria for the plugins
  and skills plinth installs or lists and names the known exceptions (a bar,
  not a certificate that every tool was checked against each criterion),
  and says the built-ins, the template's text and skills, and the checks are
  not selected by them. `concepts.md`'s direction list moves the index and
  the other shipped items (#403, #404, #409) out. The three groups and their columns are
  unchanged. The skill's listing is unchanged (~80 tokens); one call costs
  about 2.8k more input tokens (one Haiku 4.5 call, 24.2k to 27.0k). Five
  problems written on #407 before the index existed each reached a fitting
  tool through it, by its row, on Claude Sonnet 5.5; against the catalog
  before it, three were routed to `/ask-matt` and one to an adjacent skill
  (#478).

## [1.11.0] - 2026-10-10

This release narrows the default set to the skills it uses: `ponytail-skills`
keeps only `/ponytail-audit` and `taste-skill` keeps only
`design-taste-frontend`, which cuts the default set's share of the skill
listing from ~3.65k to ~1.3k tokens (#470, #471). It also renders
plinth-template v1.9.1 for new repositories (#466) and makes
`floor-check.py --project` outside `--root` a usage error instead of a
traceback (#465). After `claude plugin update plinth@plinth`, run
`claude plugin update taste-skill@plinth` once; without it the old
`taste-skill` copy stays cached and fails to load.

tested with plinth-template v1.9.1

### Fixed

- `scripts/floor-check.py --project` outside `--root` is refused with one
  usage line and exit 2 instead of a Python traceback; the help text says the
  project is inside the root. In CI the project is always under the root, so
  only a run by hand could hit it (#464).

### Changed

- `/plinth:new-project` renders plinth-template v1.9.1. A repository it creates
  differs from v1.9.0 in `ci.yml`'s commented-out third-party review block:
  its `uses:` line names the `ci` job's SHA as the one to copy instead of
  carrying a rendered SHA nothing kept in step, so a later template update
  cannot conflict on that comment (#463). `/plinth:floor-check` now reports a
  repository on v1.9.0 as one tag behind.
- The default set carries one ponytail skill instead of six: the
  `ponytail-skills` dependency keeps its name and now holds only
  `/ponytail-audit`, a whole-repository list of what to delete or replace with
  the standard library, which `run-a-project.md` step 9 names beside
  `/improve-codebase-architecture`. The other five leave because none of them
  was invoked: the least-code mode becomes a project skill (#467), its review
  is Claude Code's built-in `/simplify`, and whoever wants the mode every turn
  installs `ponytail@plinth`, the full plugin with its hooks. The default
  set's share of the skill listing drops from ~3.65k to ~3.0k tokens.
  `claude plugin update plinth@plinth` alone makes the change on an installed
  plinth: the entry keeps its name, so nothing is installed or removed, and
  the next session lists the one skill (measured on Claude Code 2.1.296 with a
  git-cloned marketplace). The entry was not renamed because an update does
  not install a dependency under a new name (#468).
- The default set carries one taste-skill skill instead of thirteen: the
  `taste-skill` dependency keeps its name and pinned commit and now holds
  only `design-taste-frontend`, which carries its own redesign mode,
  design-system table and pre-flight check. The twelve that leave are
  `brandkit`, `imagegen-frontend-web`, `imagegen-frontend-mobile` and
  `image-to-code-skill` (they assume an image-generation tool Claude Code does
  not have), `gpt-tasteskill`, `stitch-skill` and `taste-skill-v1` (written for
  another product or the old behaviour), `minimalist-skill`, `brutalist-skill`,
  `soft-skill` and `redesign-skill` (presets the main skill covers), and
  `output-skill` (not about design). Whoever wants them installs them from
  [Leonxlnx/taste-skill](https://github.com/Leonxlnx/taste-skill); nothing in
  plinth's catalog mounts them. The default set's share of the skill listing
  drops from ~3.0k to ~1.3k tokens, and run-a-project step 4 says to name the
  skill in the ticket or the prompt for a page a person will look at (#469).
- Updating an installed plinth past this change takes one more command,
  `claude plugin update taste-skill@plinth`, run once. On its own,
  `claude plugin update plinth@plinth` leaves the old copy of `taste-skill`
  cached; it fails to load ("conflicting manifests") and plinth reports a
  missing dependency until that command runs. Then the one skill loads and
  `claude plugin prune --dry-run` finds nothing. A session start, signed in or
  not, did not repair it, and `claude plugin install taste-skill@plinth`
  reports it already installed and leaves the error (measured on Claude Code
  2.1.296, with the marketplace added from a local folder and again as a git
  clone). The entry's source moved
  from `url` to `git-subdir`, the `skills/` directory of the same repository:
  upstream's root `plugin.json` makes a narrowed `url` entry fail as
  conflicting manifests even on a fresh install (#469).

## [1.10.0] - 2026-10-10

A new repository is rendered from plinth-template v1.9.0. That version adds a project skill, `verify`, which Claude Code tells the agent to run before a commit, and it says in `AGENTS.md` how to judge what is still fixed after two review rounds. `third-party / review` now writes which review round the head is, and from the third round that the budget is spent. Minor, not patch: a new repository gains a file and a behaviour, and every review job summary gains a line.

tested with plinth-template v1.9.0

### Added

- `third-party / review` writes the review round to its log and job summary, on
  a pass and on a red: `review round N on this pull request`, where N is one
  more than the number of earlier commits of the pull request that carry an
  accepted reviewer's signal. From round 3 it adds that the budget in
  [When to stop](docs/how-to/configure-the-third-party-reviewer.md#when-to-stop)
  is spent. When a comments or reviews fetch failed, it says the count is a
  lower bound. The verdict, the wait, the summonses and the check name do not
  change (#456).

### Changed

- `/plinth:new-project` renders plinth-template v1.9.0. A repository it creates
  differs from v1.8.0 in three places. `.github/dependabot.yml` says the plinth
  workflow pins are bare commit SHAs that Dependabot resolves to a release on
  its own and raises together after the default cooldown, instead of
  promising a version comment the pins do not carry (#455, template v1.8.1).
  A project skill, `.claude/skills/verify/SKILL.md`, which Claude Code tells the
  agent to run before a commit, points at the checks in `AGENTS.md` (#458).
  The review-budget line in `AGENTS.md` says to judge what is still fixed after
  two rounds by what the diff does, not by the reviewer's severity label (#457).
  `/plinth:floor-check` now reports a repository on v1.8.x as behind.

## [1.9.0] - 2026-10-09

`ci / lint` now checks where a pinned `uses:` SHA comes from. The job gives
zizmor its own token, so the online audits run: a consumer's lint job can go
red on an impostor commit or a ref confusion in a `uses:` line, which no check
caught before. The one audit that reads GitHub's advisory database live,
`known-vulnerable-actions`, reports and never blocks, for the same reason the
zizmor version is pinned: a new advisory must not turn CI red on a day nothing
in the repository changed (#450). The standing `zizmor's online audits`
warning is gone from every run. And `/plinth:floor-check` warns when the
workflow files call plinth at more than one commit, with the line that fixes
it (#447). No check name, job, input or conclusion changes.

tested with plinth-template v1.8.0

### Added

- `/plinth:floor-check` and `ci / floor-check` warn when the workflow files
  call plinth at more than one commit (`ci.yml` and `label.yml` apart after a
  hand edit), naming each file with its SHA, with the `sed` line that moves
  each lagging file to the SHA the `ci` job calls. It runs whatever the
  template state; before, the disagreement was named only while the template
  was behind. No exit code, check name, job or input changes (#447).

### Changed

- `ci / lint` gives zizmor the job's token, so its online audits run: a
  consumer's lint job can now go red on an impostor commit or ref confusion in
  a `uses:` line, which it could not before. `known-vulnerable-actions`, which
  reads GitHub's advisory database live, never fails the job: each advisory
  for a pinned action is a `not yet confirmed` line in the job summary, with
  its annotation, naming the advisory, the action and its ref. The standing
  `zizmor's online audits` line and its warning are gone from every run. The
  job's permissions, steps and check name are unchanged (#450).

## [1.8.0] - 2026-10-09

A green check now says what it checked. Each `python-ci.yml` job writes one
line per standard in its job summary: `pass:`, `fail:` or `not yet confirmed:`
with why and what confirms it later, the last also a `::warning::` on the run's
page when it is about this commit (#437, #441). `ci / floor-check` counts the
settings the Actions token can never read on their own, as
`K left to /plinth:floor-check`, instead of warning about them in every run
(#436, #441). A standard lowered without touching the CI file is made visible:
`ci / diff-size` lists a kept test file that lost lines and an added skip or
suppression marker (#434), and `/plinth:floor-check` warns on a `ci` job input
looser than plinth's default (#435). All of it is text in summaries and
annotations: no check name, job, input or conclusion changes, and the wall
is the same.

tested with plinth-template v1.8.0

### Changed

- `ci / floor-check`'s summary line gains a third count,
  `K left to /plinth:floor-check`, printed only when K is above 0: the INFO
  lines for push protection and a private repository's missing CodeQL rule,
  which the Actions token cannot read and `/plinth:floor-check` with a login
  that administers the repository does. They stay INFO, outside the
  not-verified count, and the exit code still depends on FAIL lines alone
  (#436).
- Each `python-ci.yml` job that runs to its checking step writes one line per
  standard it covers in its job summary: `pass:`, `fail:` or
  `not yet confirmed:`, the last also a `::warning::` annotation shown on the
  run's page, not in the pull request's merge box. A job cancelled, timed
  out or stopped before that step (checkout, a tool install) writes none,
  and its red or cancelled conclusion says so. In `ci / deps` on a pull
  request the review action's own summary comes first. Not yet confirmed today: zizmor's online audits
  in `ci / lint`, which run offline; `ci / deps` on a private repository
  without GitHub Code Security, and on a head Dependabot pushed, which
  CodeQL does not analyse; and each SKIP or read left to
  `/plinth:floor-check` in `ci / floor-check`. No check name, job, input or
  conclusion changes. `scripts/floor-check.py` gains `--verdicts FILE`
  (#437).
- `ci / floor-check` no longer annotates what the Actions token can never
  read: the ruleset's bypass actors, the CodeQL default setup languages and
  the squash commit settings join push protection as INFO lines left to
  `/plinth:floor-check`, counted in `K left to /plinth:floor-check` instead
  of `N not verified`, and their verdict lines end
  `; left to /plinth:floor-check` and stay in the job summary only. They
  said the same in every run of every consumer, about the repository rather
  than the commit, and filled the run page's annotations. Every other
  `not yet confirmed` line is still a `::warning::`, at most nine per step,
  then one saying how many more the job summary has: GitHub drops a step's
  annotations past ten with no notice. Without `--actions-token` the three
  reads are SKIPs as before; no exit code, check name, job or input changes
  (#441).
- `ci / diff-size`'s list of changes to the checks gains two shapes: a kept
  Python test file that lost at least one line, and an added line in a
  Python file carrying `@pytest.mark.skip`, `skipif`, `xfail`,
  `pytest.skip(`, `# noqa`, `# type: ignore` or `# pragma: no cover`. Each is
  a WARN when the description does not name the path, as before; a test file
  that only gains lines is not listed. The row says the shape changed, not
  that the standard got weaker. No check name, job, input or conclusion
  changes (#434).
- `/plinth:floor-check` and `ci / floor-check` read two values of the `ci`
  job's `with:` block: `max-diff-lines` of 0 or less or above plinth's default of
  400, and `deps-fail-on-severity: critical` (default `high`), are each a
  WARN naming the input, its value and the default, on every run rather than
  only in the pull request that set them. A stricter value or none prints
  nothing; an expression is a SKIP. No exit code, check name, job or input
  changes (#435).

## [1.7.6] - 2026-10-08

`/plinth:new-project` no longer leaves a red `ci / floor-check` on a new
repository's first commit: once the wall stands it re-runs that commit's
failed CI jobs, and its summary always says how that run ended (#401, #428).
The fine-grained admin-token link it prints now asks for Actions: write, which
that re-run needs (#429). The run-a-project guide's anonymous-probe line is
shortened to one sentence (#425).

tested with plinth-template v1.8.0

### Changed

- The fourth thing `docs/how-to/run-a-project.md` says to set by hand, the
  made-up row read from outside with only the public key and no login, is
  shortened to the weight of the other three: it still names the database's
  own address rather than the app's page, and no longer lists a hosted
  database's routes (tables, views, functions), that a refusal covers only
  the route asked, or that an empty table proves nothing. v1.7.5 shipped
  the long one (#425).
- The fine-grained admin-token link that `/plinth:new-project` prints when
  `gh` holds a fine-grained token now asks for Actions: write as well as
  Administration, Contents, Workflows and Pull requests: write. Without it
  the door's re-run of `main`'s first CI run (#401) was always refused on
  that path. A token made from the earlier link still runs the door, and ends
  at the `could not be re-run` line when that run failed; the e2e secret
  `PLINTH_E2E_TOKEN` needs the same permission (#429).

### Fixed

- `/plinth:new-project` no longer leaves a red `ci / floor-check` on `main`'s
  first commit. That commit is pushed before the wall, as the ruleset needs
  `main` to exist, so its CI run fails with no ruleset and no labels to find.
  Once the wall, the labels and the other settings are in place, the door
  re-runs that run's failed jobs and waits for the result. A run it cannot
  find or read, one that ended other than failed, a re-run it cannot start,
  or one that does not pass is a `first commit on main:` line in the summary
  naming the run, not a failure of the door (#401). A run that passed is
  named on that line too, with nothing re-run (#428).

## [1.7.5] - 2026-10-07

A new repository renders plinth-template v1.8.0, whose agent hands a refused
workflow push to a person instead of widening its token and writes an issue's
ending when a merge closes it (#417, #418). The run-a-project guide gains four
things to set by hand that no check covers (#412), the last of which asks for
a made-up row in each table that should be private through every route the
app's public key reaches (#419). plinth's own AGENTS.md now states the review
round budget in place instead of behind a link (#422).

tested with plinth-template v1.8.0

### Added

- `docs/how-to/run-a-project.md` lists four things to set by hand once the
  first pull request is merged: production credentials and the production
  database kept out of the agent's session, which gets made-up or scrubbed
  data instead of a copy, a spend ceiling on every paid
  service, one restore tried on purpose, and a made-up row in each table that
  should be private read from outside, through every route the app's
  public key reaches, with no login. They are guidance: no check covers them,
  the page says so, and their effect has not been measured. The README's limits and the concepts page point at
  them, and the concepts page no longer lists them as direction (#412, #419).

### Changed

- `/plinth:new-project` renders plinth-template v1.8.0. A repository it creates
  tells its agent that a push GitHub refuses because it changes
  `.github/workflows/` goes to a person, never to a wider token (#417), and
  that whoever merges writes an issue's ending when `Closes` closes it (#418).
  `/plinth:floor-check` now reports a repository on v1.7.1 as one tag behind.

## [1.7.4] - 2026-10-06

A documentation release. It carries the direction work of 2026-10-05 and 2026-10-06 into the pages a user reads: the concepts page states what plinth is for, what it promises and the five conditions under which a green check means what it asserts; the glossary gains host, the service that holds the repository and refuses a merge while a required check is red, today GitHub.com; the explanation pages say that plinth configures the host to require checks, most of them established tools and a few plinth's own, rather than running them itself (#411); the README opens with the person plinth is for, three questions, the install and the limits; and the pages describe private repositories as supported on GitHub Pro, Team and Enterprise, as a recorded run found them (#352). No check, script or template changes.

tested with plinth-template v1.7.1

### Changed

- The concepts page now says in one place what plinth is for (a good project
  stands, and the five things a project settles once, the agent's reach
  among them), what it promises (gated where a check can, guided where it
  can't), what it covers, what it does not do (it gates a merge, not an
  agent's actions, and names what is outside every check), and the five
  conditions under which a green check means what it asserts, each with
  what breaks it and what plinth has against it today; direction is kept
  under its own heading. `CONTEXT.md` defines verdict, reach and the two
  kinds of condition, and says a listed arsenal tool can be outside the
  plugin system (#402).
- The README, the getting-started tutorial, the concepts page and the
  required-checks reference describe private repositories as supported on
  GitHub Pro, Team and Enterprise, with the parts of the wall each plan and
  licence allows, after a recorded run on a Pro account merged a private
  repository's first pull request. They no longer call private repositories
  unsupported (#352).
- The README opens for the person plinth is for: three questions a user
  arrives with, one answer each, the install, the first command, a link to
  the run-a-project guide, and the limits beside them. Supported versions,
  install details and the skill-listing budget follow below it. The README
  and the concepts page name that person by what they do: someone who runs
  a software project through an AI agent and leads it rather than reads it
  (#310).

## [1.7.3] - 2026-10-05

New repositories pick up the private-repository fix. `/plinth:new-project`
renders plinth-template v1.7.1, whose CI calls plinth v1.7.2, so a private
repository it creates on GitHub Pro without GitHub Code Security gets a
`ci / deps` that passes with a warning that nothing was checked, where GitHub
refuses dependency review, instead of failing every pull request. No check
name, job, input or secret changes.

tested with plinth-template v1.7.1

### Changed

- `/plinth:new-project` renders plinth-template v1.7.1. A repository it creates
  calls plinth's reusable workflows at `e52e750`, plinth v1.7.2, instead of
  `8f4edfc` (v1.5.0), so its `ci / deps` passes with a warning that nothing was
  checked on a private repository where GitHub refuses dependency review,
  instead of failing every pull request (#395). `/plinth:floor-check` now
  reports a repository on v1.7.0 as one tag behind.

## [1.7.2] - 2026-10-05

Private repositories without GitHub Code Security can merge again. On such a
repository GitHub refuses dependency review with a bare 403, and `ci / deps`
failed every pull request on it, so a private repository created on GitHub Pro
could merge nothing; a recorded run on a Pro account found it. `ci / deps` now
passes there with a warning that nothing was checked, but only on a private
repository that is not a fork and whose dependency graph still accepts an
SBOM report request; any other answer runs the review and fails as before.
`/plinth:new-project` names the gap beside code scanning. plinth-template pins
this release next, so repositories it creates pick the fix up.

tested with plinth-template v1.7.0

### Fixed

- `ci / deps` no longer fails every pull request on a private repository
  without GitHub Code Security. GitHub refuses dependency review there with a
  bare 403, and the action failed on it, so a private repository
  `/plinth:new-project` created on GitHub Pro could merge nothing. Where a
  private repository that is not a fork gets that answer while its dependency
  graph accepts an SBOM report request, the job now passes with a warning and a summary saying nothing was checked, and
  why; a disabled graph gives the same 403 and still fails, as does any other
  answer. The door names the gap beside code scanning, in its
  summary, the README's First day section and the first pull request (#395).

## [1.7.1] - 2026-10-04

The third-party review, harder to skip and plainer about its limits.
`pass-release-pull-requests` used to pass any pull request on its title alone,
and an author chooses the title; a release pull request now passes only when
its diff is the one `scripts/make-release.sh` writes. When the review times
out, the log names a used-up usage limit as a possible cause, and the how-to
says that Codex is the only reviewer verified end to end and what to do when
the reviewer does not come. No check name, job, input or secret changes; a
caller with the release option on whose release pull requests differ from
plinth's is summoned on them.

tested with plinth-template v1.7.0

### Changed

- When `third-party / review` times out, its log names a used-up usage limit
  on the reviewer's account as a possible cause: Codex cloud reviews share one
  limit with interactive Codex use, and a used-up limit can end in silence.
  The check still fails; no limit message from Codex is recognised, since none
  has been captured (#386).
- The third-party reviewer how-to says Codex is the only reviewer verified end
  to end: another reviewer counts when it leaves a review on the current
  commit, and one that reports a clean review only as a comment, in a shape
  other than Codex's, fails after the wait (#387).
- `pass-release-pull-requests` passes a pull request titled
  `chore(release): vX.Y.Z` only when its diff is the one plinth's
  `scripts/make-release.sh` run 1 writes: exactly `.claude-plugin/plugin.json`,
  `.claude-plugin/marketplace.json` and `CHANGELOG.md`, each manifest replacing
  its one `"version"` line with the title's, a higher one, `CHANGELOG.md` only adding lines. The
  title alone used to pass, and an author chooses the title; any other diff
  under it is now summoned, with the reason in the log, and so is one whose
  file list cannot be read. A caller with the option on whose release pull
  requests differ from that is summoned on them (#384).

## [1.7.0] - 2026-10-04

Acceptance criteria tied to evidence. A repository `/plinth:new-project`
creates now renders plinth-template v1.7.0: its task form introduces the
acceptance criteria as a "Done means" checklist, ticked when the issue closes,
and its pull request template and `AGENTS.md` ask a pull request to name, for
each criterion it meets, the test that checks it or why none does. A required
check can show that the existing tests pass, not that the work did what was
asked; this asks for the second in writing. No check enforces it, and no check
name changes. Also: an interrupted `tests/install-smoke.sh` stops what it
started, and this repository's agent rules ask whoever closes an issue to tick
the criteria that were met and to say whether a stated judgement held.

tested with plinth-template v1.7.0

### Changed

- `/plinth:new-project` renders plinth-template v1.7.0. A repository it creates
  ties each acceptance criterion to its evidence: the task form introduces the
  criteria as a "Done means" checklist, ticked when the issue closes; the pull
  request template asks the description to name, for each criterion it meets,
  the test that checks it or why none does; and its `AGENTS.md` says both and
  has a resume read an issue's unticked criteria. No check enforces it (#299).
  `/plinth:floor-check` now reports a repository on v1.6.0 as one tag behind.

### Fixed

- `tests/install-smoke.sh`, interrupted, stops what it started before it
  removes its temporary config dir. A `TERM` or `HUP` to the script used to
  leave `claude` and its marketplace clone running, and they recreated the
  dir after it was removed. Ctrl-C used to end only the `claude` step, and
  the script ran the remaining README lines and ended in a misleading FAIL;
  it now exits 130 there. A config dir the caller set is still left alone.
  `tests/install-smoke-interrupt.sh` covers each signal with a stub `claude`
  and no network (#345).

## [1.6.0] - 2026-10-03

Private repositories, where the plan can hold a wall. `/plinth:new-project
--private` used to stop for every request. On GitHub Pro, Team or
Enterprise it now creates a private repository with the same required checks
as a public one; the CodeQL rule and push protection go on only where the
repository has the Code Security and Secret Protection licences, and the
door names each part it left out and what stands in its place. It never
turns a paid product on. A personal Free account still stops before
anything is created: a ruleset cannot stand on its private repository.
Repositories it creates use plinth-template v1.6.0, whose checks run again
when a pull request is edited.

A minor version: no check name, job, input, secret or skill name changes.
Nothing here has run against a real private repository yet; the README and
the docs pages still describe private repositories as unsupported until a
recorded run on a Pro account updates them (#352).

tested with plinth-template v1.6.0

### Added

- `/plinth:new-project --private` creates a private repository where the
  owner's plan lets a ruleset stand on one, instead of stopping for every
  private request. An owner whose plan reads GitHub Free still stops before
  anything is created, with the reason and the same command for a public
  repository. Elsewhere the ruleset is the public one with the same check
  names. Its `code_scanning` rule and CodeQL are set up only when GitHub Code
  Security reads enabled on the new repository, and push protection only when
  GitHub Secret Protection does; the door turns neither product on, since
  each is billed. The end summary and the README's First day section say the
  repository is private, that CI runs on the plan's Actions minutes, and name
  each part left out with what stands in its place: `ci / lint`'s security
  rules, and `ci / secrets` after the push. Where a product reads disabled,
  the line also says where a person can turn it on and that it may be billed. A setting the token does not read
  is reported as not verified and its part is left out. A classic token
  reads its own plan with the `read:user` scope, which `gh auth login` does
  not ask for: without it `--private` stops and names
  `gh auth refresh -h github.com -s read:user`. A plan no scope would show
  (an organization's to a member who is not an owner, a fine-grained token's)
  is said before creating; the ruleset call then decides, and a refusal
  deletes the repository, so without the `delete_repo` scope that case stops
  first. A repository it creates runs `ci / floor-check` from plinth v1.5.0
  (through plinth-template v1.6.0), which reads a private repository's wall
  against its licences, so its first pull request can merge without the
  CodeQL rule. The README and the docs pages still describe private
  repositories as unsupported, and no run on a real private repository is
  recorded yet (#352). `scripts/check-ruleset.sh
  --without-code-scanning` checks the variant without the rule. No check name
  changes (#350).

### Changed

- `/plinth:new-project` renders plinth-template v1.6.0. A repository it creates
  now calls plinth's reusable workflows at `8f4edfc`, plinth v1.5.0, instead
  of `8e96702` (v1.1.0), so its `ci / floor-check` reads a private
  repository's wall against its licences and reports push protection, and
  `ci / pr-title` refuses a title ending in `(#N)`. Its `ci.yml` runs on the
  `edited` pull-request event too, so a retitled pull request re-runs its
  checks without a push (#322). `/plinth:floor-check` now reports a
  repository on v1.5.9 as one tag behind.

## [1.5.0] - 2026-10-03

The checker learns private repositories, ahead of the generator. A private
repository can carry the same required checks as a public one on GitHub Pro,
Team or Enterprise, but code scanning and push protection there need paid
licences. `/plinth:floor-check` and `ci / floor-check` now read such a
repository's wall against what it has: a missing CodeQL rule is a failure
only where Code Security is on, and otherwise a gap named with what stands
in its place. This release exists so that repositories `/plinth:new-project`
will create as private, in a later release, run a checker that lets their
first pull request merge.

A minor version: a public repository's report does not change, and no check
name, job, input, secret or skill name changes. What a private repository's
security settings answer on each plan has not been measured on GitHub yet.

tested with plinth-template v1.5.9

### Changed

- `/plinth:floor-check` and `ci / floor-check` read a private repository's
  wall against its licences (#351). Where the repository answers
  `"private": true`: a missing CodeQL `code_scanning` rule is a FAIL only
  where GitHub Code Security (or the earlier Advanced Security licence) is
  enabled on it, and push protection that is off is a WARN only where secret
  scanning is enabled. Where the product is disabled, the item is an INFO
  naming the gap and what stands in its place (`ci / lint`'s security rules;
  `ci / secrets`), outside the failed and not-verified counts, and default
  setup's languages are not read. Where the repository's security settings
  give no answer for the product, a missing rule is a SKIP, and so is push
  protection that is off. `ci / floor-check` reads with the Actions token,
  which does not get those settings: on a private repository without the
  rule it prints an INFO saying the licence state is judged when
  `/plinth:floor-check` is run with a login that administers the
  repository, outside the not-verified count, as it does for push
  protection. That item does not fail the run there, whether or not the
  repository has Code Security. So a private repository that has the
  licence and lost its rule is a FAIL in `/plinth:floor-check` and not in
  CI; before this change CI failed every private repository without the
  rule. A rule that is present, the required check names and every other
  item are read as on a public repository, and a public repository's report does not change.
  Not measured on GitHub: what a private repository's security settings
  answer on each plan (#352).

## [1.4.0] - 2026-10-01

Secrets stopped at the push, and issues closed only on purpose.
`/plinth:floor-check` now reports GitHub's push protection, which refuses a
push carrying a known secret format before the secret lands in the
repository (the pusher can still choose to bypass it, and the refused push
has reached GitHub's scanner), and names the command that turns it on when
it is off; `ci / floor-check` says in one line
that the Actions token cannot read it, instead of counting a check it could
never make. The reference docs name push protection and the paid rule that
blocks merging a pull request with an exposed secret, without promising
either.

Two changes apply to plinth's own repository: a pull request whose
description would close an issue outside its closing line fails before the
merge, after a sentence in one closed the 1.0 plan early; and the merge
script reads each check by its newest run, so a review that lands late no
longer needs a manual re-run.

A minor version: `floor-check` gains an item, and no check name, job,
input, secret or skill name changes.

tested with plinth-template v1.5.9

### Fixed

- `scripts/merge-when-green.sh` reads each check name by the run started last
  on the head, not the one finished last, since overlapping runs can finish
  out of order. A review that arrived after `third-party / review` gave up
  started a new run that passed beside the failed one, and the script stopped
  on the old failure until it was re-run by hand (#369). A run still in
  progress under a name holds the merge as before (#363).

### Added

- `floor-check` reports GitHub's push protection, the setting that refuses a
  push carrying a secret in a format GitHub knows; `ci / secrets` reports a
  secret only after it is on GitHub. On is a PASS. Off is a WARN with the
  call that turns it on, never a FAIL, so no repository that passed before
  goes red. A token that does not get the repository's security settings
  gives a SKIP. `ci / floor-check` runs on the Actions token, which never
  gets them, so its step passes `--actions-token` and prints an INFO there
  that names `/plinth:floor-check` as the run that reads it: no consumer's
  `N not verified` grows by a line nobody can clear. The door already turned
  push protection on; this reads it in a repository the door did not make,
  or where it was switched off since.
  [Required checks](docs/reference/required-checks.md#secrets-at-the-push)
  names it, and the paid ruleset rule that blocks a merge with an exposed
  secret, which plinth neither sets nor reads (#303).
- plinth's own `ci / docs` fails a pull request whose description would close
  an issue outside its closing line. GitHub closes an issue when a closing
  keyword stands directly before its number anywhere in a merged description,
  in a sentence too: "the two fixes #65 decided" closed #65 with every
  criterion open. The step reads GitHub's own list of the issues the merge
  will close and compares it with the `Closes #N` line directly above the
  attribution; the failure quotes the line and says how to reword it.
  `Part of #N` and `Related to #N` close nothing and pass. It runs in plinth's
  repository only: no consumer check, check name or input changes (#293).

## [1.3.0] - 2026-10-01

A lighter default set and fewer stalled pull requests. `last30days` is no
longer installed with plinth, so the default set runs no hook; it stays in
the catalog for anyone who wants it, and an existing install is left in place
until removed by hand. `ci / pr-title` refuses a title ending in `(#N)`,
which a squash merge would number twice. `third-party / review` waits 20
minutes by default instead of 15, since reviews on 2026-09-30 and 2026-10-01
finished just after the old window.

A minor version: what a new install gets changes, and `ci / pr-title` has a
new way to fail in every repository whose `python-ci.yml` pin reaches this
release. No check name, job, input, secret or skill name changes. Two
changes apply to plinth's own repository only: its checks re-run when a pull
request is edited, and a failed review check is re-run once the reviewer's
answer arrives.

tested with plinth-template v1.5.9

### Changed

- `last30days` is no longer installed with plinth; it stays in plinth's
  marketplace at the same pin, and `claude plugin install last30days@plinth`
  installs it. It was the only plugin in the default set that ran a hook (a
  `SessionStart` check in every session), and one call costs about 90k
  tokens. The default set is now `mattpocock-skills`, `taste-skill` and
  `ponytail-skills`, and none of them runs a hook; `tests/install-smoke.sh`
  reads the hook count of every dependency after the install and fails on
  one that is not zero. The README, `/plinth:arsenal` and the marketplace
  descriptions list `last30days` as available, not installed. The skill
  listing figures there were measured again without it, on Claude Code
  2.1.286: 32 skills listed, about 3,650 tokens with a 1M-context model, 26
  of the 32 cut to their name on the two 200k models.

  An existing install keeps it. Measured once, on Claude Code 2.1.286, with
  plinth installed from a local copy of the marketplace before this change
  and `claude plugin update plinth` run after it: the update printed only
  plinth's own version change, and `last30days` stayed installed and
  enabled, hook included. To remove it, run
  `claude plugin uninstall last30days@plinth`. `claude plugin prune` also
  offered it, as an auto-installed plugin no longer needed, and removed it;
  after an explicit `claude plugin install last30days@plinth` it offered
  nothing. Not measured: a marketplace added from GitHub rather than from a
  directory, the Claude Code floor (2.1.274), and an install at project
  scope.

  This makes the next release a minor version, not a patch: a new install
  gets one plugin, one skill and one hook fewer. No check name, job, input,
  secret, ruleset or plinth skill name changes (#354).
- `ci / pr-title` fails a title that ends in `(#N)`: a squash merge appends
  the pull request's own number, so the commit on the default branch would
  carry two, as `fix(floor-check): … (#349) (#359)` did. The job summary says
  where the issue number goes instead (the description's `Closes` or
  `Part of` line). A `#N` elsewhere in the title still passes. A repository
  gets this when its `python-ci.yml` pin reaches this release; the check's
  name is unchanged (#360).
- plinth's own `ci.yml` also runs on the `edited` pull-request event, so a
  retitled pull request re-runs the title check, and an edited description
  re-reads `ci / diff-size`'s warning, without a push. The template's
  `ci.yml` is unchanged here (#322).
- `third-party / review` waits 1200 seconds by default instead of 900, still
  inside the job's 25-minute timeout: two zero-finding reviews landed a few
  minutes after the 900-second wait had ended. A repository that passes
  `wait-seconds` keeps its own value (#363).

### Added

- plinth's own repository re-runs a failed `third-party / review` once the
  reviewer has answered since: when the reviewer's comment arrives (any other
  author's comment, or a comment on an issue, does nothing), and every 15
  minutes as a safety net, since scheduled runs start hours late here. It
  re-runs the failed job when an accepted reviewer's review, review comment or issue
  comment is newer than the failed run, once per new signal and never past
  the third attempt. A reaction alone does not re-run it: the check does not
  count one. A zero-finding verdict (a comment and a `+1`) starts no workflow, so
  the check used to stay red until a person re-ran it. Calling repositories do
  not get this yet (#363).

## [1.2.1] - 2026-10-01

Two fixes to what 1.2 shipped. `/plinth:new-project` no longer loses the
repository it has just created when GitHub answers a setup call with a
server error: on 2026-09-30 the call that sets the Actions allowlist answered
502 to most requests for hours, which held up 1.2.0's own release check
through five attempts. The six calls after the ruleset now try again on 502,
503 or 504, up to four times with growing pauses, and a failure that stays
names the call and GitHub's answer. `/plinth:floor-check`'s list of other
credentials on the machine now reads git's helper configuration and
`~/.netrc` the way git and netrc do, checked against `git credential fill`,
so a helper git would use is no longer missed in the configurations the
earlier reading got wrong.

A patch: no check name, job, input, secret or skill changes.

tested with plinth-template v1.5.9

### Fixed

- `/plinth:new-project` tries a setup call again when GitHub answers 502, 503
  or 504, up to four times after 5, 10, 20 and 40 seconds, instead of
  deleting the repository it had just created. On 2026-09-30 the Actions
  allowlist call answered 502 to 7 of 11 requests in two probes, with no
  pattern in which ones. The calls are the ones after the ruleset (secret scanning
  and push protection, Dependabot, the Actions permissions and allowlist, the
  merge settings), each of which sets a value, so sending it again changes
  nothing; the ruleset's own `POST` is not retried. Any other failure, or a
  server error that persists, still stops and deletes the repository, and the
  message now names the call and GitHub's answer instead of printing only
  `gh: Server Error (HTTP 502)` (#356).
- `/plinth:floor-check` reads git's helper list and `~/.netrc`
  closer to how git and netrc do (#349). An empty `helper =` under a
  `credential.<url>` that names a username, a port, a query or a fragment
  no longer hides the helpers listed before it: git does not apply that entry to a plain
  github.com push, and the report said only gh's helper was left. A
  subsection URL that cannot be parsed is now a SKIP naming it (without any
  user or password in it) instead of stopping the run. `default` counts as a
  `~/.netrc` entry only where a keyword stands, not as a login or password,
  and a token sequence the reader cannot place is not verified. `GIT_CONFIG`,
  which makes git read another file in place of `.git/config`, is named when
  set, as `GIT_CONFIG_GLOBAL` is. git cannot report its helper list without
  running the helpers, so the checker still reads the config itself; its
  tests now run `git credential fill` for 17 subsection URLs and fail when
  git applies a helper the checker does not count.

## [1.2.0] - 2026-09-30

Knowing what the agent can reach. 1.1 showed that GitHub refuses a push that
changes a workflow when the token lacks workflow permission; this release
helps a person make sure the agent works with such a token and nothing
else. `/plinth:new-project` now ends by saying whether the credential the
agent inherits has administration on the new repository, which the ruleset
cannot hold against, and points to the guide's agent-token section when it
does. `/plinth:floor-check` now also lists what else on the machine can
push to github.com: another account stored in `gh`, a git credential helper
other than gh's, a login in `~/.netrc`, an `Authorization` header in git's
config, `GH_TOKEN` or `GITHUB_TOKEN`. It names each one, never its value.
It is a best-effort local report, not a defence: finding nothing is an INFO
that says so, and known gaps in how it reads git's and netrc's formats are
tracked in #349.

A minor version: two additions, and no check name, job, input, secret or
skill name changes. `docs/agents/issue-tracker.md` also asks that public
records be written in the product's voice.

tested with plinth-template v1.5.9

### Added

- `/plinth:new-project` ends with one line saying whether the `gh`
  credential the agent inherits can administer the new repository, which is
  what lets an agent edit or delete the ruleset. A classic token's `repo`
  scope can; a fine-grained token is asked a read that needs Administration,
  and a refusal means it cannot. With administration, the line points to
  "Give the agent a token that cannot change the checks"; a fine-grained
  token that can read Administration, and an answer it cannot read, are said
  to be not verified. Through `with-admin-token.sh` it asks about `gh`'s own
  login, not the typed token (#300). That guide section now says the token
  without Administration cannot edit the ruleset, and how to check it.
- `/plinth:floor-check` lists what else on the machine can push to
  github.com past the agent's token: `GH_TOKEN` or `GITHUB_TOKEN`, a second
  account stored in `gh` (or any stored account while one of those two is
  set), a git credential helper other than gh's (the macOS
  keychain helper included), an `Authorization` header in git's config, and a
  github.com login in `~/.netrc`. Each is a warning that says only whether it
  is there. The rules are best effort: finding none is a note, not a pass.
  One it cannot read is not verified, as is a configuration a
  `GH_CONFIG_DIR`, `XDG_CONFIG_HOME` or `GIT_CONFIG_*` variable hides, and
  SSH keys always are. The guide section gains the same list, with how to see
  and remove each (#336).

## [1.1.1] - 2026-09-29

Fixes to 1.1's new readers, and the first release a new repository starts
on 1.1. `/plinth:floor-check` read a `ci.yml` opening with `---`, yamllint's
recommended first line, as not verified, and a trailing comment ending in
`: |` hid the lines under it, so a correct `ci` job could be reported missing
in `ci / floor-check`. `ci / diff-size` warned about a path the description
did name inside a link with a line anchor or common Markdown emphasis.
`/plinth:new-project` with a first-PR wait under 90 seconds could end without
its CodeQL re-push. And `/plinth:new-project` now renders plinth-template
v1.5.9, whose repositories call plinth v1.1.0 from their first pull request.

A patch: no check name, job, input or secret changes, and no skill is added,
removed or renamed; `/plinth:floor-check`'s page now says a leading `---`
is read. The one `Added`
entry is `scripts/merge-when-green.sh`, which plinth's own maintainers run to
merge; nothing a consumer calls or installs uses it.

tested with plinth-template v1.5.9

### Added

- `scripts/merge-when-green.sh <n>`, for whoever merges plinth's own pull
  requests: it runs CONTRIBUTING's squash-merge command only when every check
  on the head is green, `third-party / review` among them, and every top-level
  inline comment has a reply; otherwise it stops and says why. On a repository
  with no `third-party / review` it stops unless `--no-reviewer` is passed. `tests/merge-when-green-cases.sh` runs it against
  a fake `gh`.

### Changed

- `/plinth:new-project` renders plinth-template v1.5.9. A repository it creates
  now calls plinth's reusable workflows at `8e96702`, plinth v1.1.0, instead
  of `2673947` from before 1.0, so its `ci / diff-size` names a change to the
  checks the description does not, and its `ci / floor-check` fails a `ci` job
  that no longer calls plinth's workflow at a commit SHA. `/plinth:floor-check`
  now reports a repository on v1.5.8 as one tag behind.

### Fixed

- `/plinth:floor-check` reads a `ci.yml` that opens with `---`, the line
  yamllint's `document-start` rule asks for, instead of reporting its `ci` job
  as not verified; a second `---` is still not verified. A `: |` or `: >`
  inside a trailing comment (`jobs:  # note: |`) no longer hides the lines
  below it, which had reported `no ci job` and could miss an unpinned `uses:`.
- `ci / diff-size` counts a path as named when a link to it carries a line
  anchor (`[x](.github/workflows/ci.yml#L3)`, a reference definition or an
  autolink), when a run of `_` or `~`
  stands on each side of it (`_ci.yml_`, `~~ci.yml~~`), and next to a typographic quote or apostrophe
  (`ci.yml’s`). `python-ci.yml`, `ci.yml.bak` and `ci.yml~` still do not name
  `ci.yml`.
- `/plinth:new-project` with `PLINTH_FIRST_PR_WAIT` under 90 seconds no longer
  ends the wait for CodeQL without its one empty-commit re-push when a second
  passes between setting the deadline and the re-push time; both now come from
  one clock reading. The default wait of 300 seconds was not affected.

## [1.1.0] - 2026-09-29

The first release after 1.0 is about a pull request that weakens the checks
instead of passing them. `ci / diff-size` now names each change to the checks
the description does not: a deleted test, an edited workflow, a check
configuration file, a changed `[tool.*]` table. `/plinth:floor-check` fails
when the `ci` job no longer calls plinth's workflow at a commit SHA, and
`ci / floor-check` runs the same item on the pull request's own `ci.yml`. The
guide shows how to give the agent a token without workflow permission, so
GitHub refuses the push that would rewrite the checks: measured for both
token kinds on a push adding a workflow file; a change to an existing one,
such as `ci.yml`, falls under the same refusal by GitHub's message ("create or
update") and was not pushed. The guide states SSH as a limit; it does not yet cover other
credentials stored on the machine, such as a second `gh` account one
`gh auth switch` away or a git credential helper (#336).

A minor version, not a patch: a repository whose `ci` job calls plinth's
workflow at a tag, or gives that job any key but `uses:`, `with:`, `secrets:`
and `permissions:` (an `if:` or a `name:`, say), gets a new FAIL in
`ci / floor-check` when its `python-ci.yml` pin reaches this release. The
template's `ci.yml` already calls it at a SHA and is unchanged. Repositories
`/plinth:new-project` creates still pin an earlier plinth commit until the
template's pin is raised, so they get the new warning and item then.

tested with plinth-template v1.5.8

### Added

- `ci / diff-size` names each change to the checks that the pull request
  description does not: a deleted test file, a test moved out of the test
  paths, an edited workflow, a changed check configuration file (`conftest.py`,
  each file pytest reads its configuration from, `ruff.toml`, `.gitleaks.toml`,
  `ruleset.json` and others) or a changed `[tool.*]` table in `pyproject.toml`.
  Naming the path or the file name in the description is enough, where it
  stands whole: `python-ci.yml` does not name `ci.yml`. It is a WARN in the log
  and the job summary, never a red: the description is read when the run starts
  and an edit does not re-run CI, so a failure could only be cleared by a push,
  and a text match should not block a merge. It does not see a weakened
  assertion inside a kept test, a skip marker, or a threshold the caller passes
  as an input. A repository gets it when its `python-ci.yml` pin reaches this
  release. No check name changes.
- `/plinth:floor-check` fails when the `ci` job in `.github/workflows/ci.yml`
  does not call `coolbress/plinth/.github/workflows/python-ci.yml` at a full
  commit SHA: missing, running its own steps, calling another repository, a
  fork or a local file, pinned to a tag or a branch, or carrying any key but
  `uses:`, `with:`, `secrets:` and `permissions:` (an `if:`, `needs:` or
  `name:` can get it skipped or its checks renamed). plinth itself is the
  one exception: for `coolbress/plinth` its own
  `./.github/workflows/plinth-ci.yml` passes. With `--repo` it reads
  the file from the default branch through the API, not the checkout; offline
  it reads the checkout and says so. A file it cannot read is not verified,
  never a pass. It is the signal from outside the pull request the entry
  below points to, and it comes after the merge: a pull request that removes
  the call removes `ci / floor-check` with it. `ci / floor-check` runs the
  same item on the pull request's own `ci.yml` (`--caller-from-checkout`), so
  a pull request that keeps the call but weakens it fails before the merge,
  and one that repairs a broken caller can merge. A repository whose `ci` job
  already calls plinth's workflow at a SHA, as the template's does, is
  unchanged. One that calls it another way gets a new FAIL in
  `ci / floor-check` once its `python-ci.yml` pin reaches this release, fixed
  in that same pull request. It reads the `ci` job, not
  `ci.yml`'s `on:` triggers: a `ci.yml` that no longer runs on pull requests
  still passes (#333), and whether another workflow reporting the same check
  names satisfies the ruleset is #329's question. No check name changes.
- `docs/how-to/run-a-project.md` has a new section, "Give the agent a token
  that cannot change the checks": after the first merge, a fine-grained token
  for the one repository with Contents, Issues and Pull requests at Read and
  write, and no Workflows or Administration. GitHub refuses a push that adds
  or changes a file under `.github/workflows/` without workflow permission,
  measured for fine-grained and classic tokens (#328), so the agent cannot get
  a rewrite of the checks onto a branch. The setup's browser login, and
  `gh auth login` over HTTPS by default, hold that permission; a push over SSH
  is not refused. A change under `.github/workflows/`, a template update
  included, is then pushed by the person. The getting-started tutorial points
  to it, and `docs/explanation/concepts.md` ("About what green means") names
  it as the control before the pull request, with those limits.

### Fixed

- `docs/explanation/concepts.md` and the 1.0.0 notes below said the check
  above would flag a pull request that replaces the call to plinth's workflow
  with jobs that do nothing. It cannot: the warning runs inside that workflow,
  so such a pull request removes it. It flags a workflow edit only while the
  caller still calls plinth's workflow. A signal from outside the pull request
  is #325.

## [1.0.0] - 2026-09-28

By 2026, AI agents write code well; checking it has not kept up. Research and
practitioners point the same way: an agent's own "done" is not evidence,
review bots help but still miss things, and planning kits guide the agent
without holding it to anything. The harness, the program that turns a model
into an agent, is mature and keeps improving: Claude Code is one. What most
people building with an agent still lack sits outside it: rules on GitHub the
agent's work must pass, and a way of working that leaves evidence. Some
platforms offer such gates, several of them on paid plans. GitHub's own
building blocks are free for a public repository but have to be assembled.
plinth 1.0 sets them up for a public repository with one command, and guides
the inside with tools others made well. Our own attempts to put the rules
inside the agent taught the same lesson.

**You decide. The checks answer. The record remembers.** plinth is for someone
who builds software by telling an AI agent what they want and does not read
the code it writes. Why the rules are not simply told to the agent: Claude
Code is the harness, and plinth puts the rules outside it, on GitHub. What
makes the project professional: pro isn't the code you won't read, it's the
setup around it. How to get better code from the agent: don't count on a
better prompt; work in small steps the checks can answer, as [Run a
project](https://github.com/coolbress/plinth/blob/main/docs/how-to/run-a-project.md)
walks through.

**What 1.0 promises: the parts others build on stay put.** The required check
names, the jobs, inputs and secrets of the reusable `python-ci.yml`, the shape
of the ruleset the generator raises, and the four skill names (`new-project`,
`floor-check`, `template-update`, `arsenal`) get no backward-incompatible
change without a major version. A repository's ruleset requires checks by
name, so a rename would break every consumer. From here, versions follow
Semantic Versioning.

**What 1.0 covers.** Public GitHub repositories, Python projects, Claude Code
2.1.274 or newer as the host. Private repositories stop before anything is
created. This release was tagged only after the end-to-end run created a
repository on real GitHub, merged its first pull request and deleted it,
twice, on this commit. Its author ran three tasks on a generated repository
before this release: a first feature, a recovery from a failure, and a resume.

**What 1.0 does not promise.** A green check means what that check asserts
holds, not that the code is right: a defect planted on purpose passed every
check. A pull request can rewrite its own CI file so that the required checks
run nothing and pass; the diff shows it, and nothing in 1.0 blocks it (#301
would flag it). Anyone whose token has administration on the repository can
change the rules, an agent included. So far the author is the only user. A
version number cannot settle whether another person can finish a project with
plinth. That is what comes next (#163), with the candidates from the
pre-release reviews (#299–#304, #310).

tested with plinth-template v1.5.8

### Added

- `docs/explanation/concepts.md` opens with why plinth exists, starting from
  where agentic coding stands in 2026 rather than from its author's history:
  checking has not kept up with writing, the harness is solved, and what is
  missing is rules outside the agent and a way of working that leaves
  evidence. The author's own attempts are one supporting sentence. The next
  section no longer says the agent cannot switch the checks off without
  saying "without administration".
- `docs/how-to/run-a-project.md`: the user's loop, stage by stage, from an
  idea to a merged change, a bug and a resume. It covers what you type and
  what runs by itself, sizing a job, "say what proves it", three questions
  before a merge, and common mistakes. Most flow skills (`/grill-with-docs`,
  `/to-spec`, `/to-tickets`, `/implement`, `/triage`) run only when typed; a
  plain-words request does not run them. #231 left the
  situations page out until a record asked for it. The owner asked for it,
  and RC1 recorded `/plinth:template-update` going unused for a plain
  request. It draws on the retired playbook guide, #68's accepted design,
  plinth-lab#12, and a September 2026 review of practice.
- `docs/explanation/concepts.md` has a section on how the pieces fit: GitHub, the
  repository and Claude Code, and what each part does and does not promise.

### Fixed

- From the second pre-1.0 review. `floor-check` compares each required
  check with the app its own ruleset entry pins. A ruleset whose checks name
  different apps used to switch the comparison off entirely, and printed
  "no --ruleset". A name that only `--expect-checks` gives, with no shared app
  to assume, is reported as not verified. The poll-interval cases in
  `tests/pr-review-summon.sh` sat after the script's last failure gate, so
  they could not turn it red; they now run before it, under a time limit,
  and fail instead of hanging when the guard is gone. The README's first
  sentence says no change merges past the checks "while they are red", which
  the pull-request rewrite limit two sentences on no longer contradicts.
- The public text says what the two pre-1.0 reviews found it overstated.
  A pull request can rewrite its own CI file so that the required checks run
  nothing and pass. That needs only write access, is visible in the diff,
  and nothing in 1.0 blocks it (#301 would flag it). The README, the guide and
  "About what green means" now say so. The guide no longer says an agent
  without administration "cannot get past" the rules, or that the agent
  asks before merging (it is told to), or that every dependency is pinned
  (mattpocock-skills is range-checked). The generator's rollback is best
  effort in the guide and in the `new-project` skill, which still said
  "creates nothing". The arsenal no longer says every third-party entry is
  pinned. The README describes the door's CodeQL recovery push as it is:
  one empty commit, pushed by the door. The fork recipe names the download
  URLs inside the two reusable workflows. The tutorial says the recommended
  login is administration on every repository the person owns.
- `pr-review.yml` declared `policy-file` and `policy-heading` but ignored
  them: the guard always checked `## Code Review Rules` in `AGENTS.md`, the
  file the reviewer actually reads. A caller that named `REVIEW.md` believed
  that file was guarded, and it was not. Now a value other
  than the default stops the check with an error saying the input is not
  supported. The input names stay, so a caller passing the defaults, or
  nothing, is unchanged. A caller that passed another value now gets a red
  check until it removes the value; before, that value was silently ignored.
  `poll-seconds`, also declared and ignored (a fixed 20), is now used, and a
  value that is not a whole number of 10 or more stops the check. Below that,
  a long wait spends the repository's API quota, and a fetch that hits the
  limit reads as no review. Found by the pre-1.0
  external review.
- `floor-check` compares which app each required check must come from, not
  only its name. The ruleset the generator raises pins every required check
  to GitHub Actions. A live rule that lost that pin can be satisfied by a
  commit status of the same name, which anyone with write access can post.
  `floor-check` reported such a rule as healthy ("all 9 expected checks are
  required"). Now it fails, naming the check, as it does for a check pinned to
  another app. Without `--ruleset` there is no expected app, so the comparison
  is reported as not made. It also reads every active required-checks rule,
  not only the last one: GitHub enforces each, so a check is required when
  any ruleset requires it and pinned when any pins it, and the branch must
  be current when any of them is strict. Before, a second
  ruleset gave a false "dropped", and would have given a false "any source".
  Found by the pre-1.0 external review.
- `docs/how-to/run-a-project.md` no longer says a plain-words request for a
  typed skill "gets the work done by hand". The agent may do it without the
  skill's safeguards, or not at all. The page now names each skill's own
  safeguards: rollback for `new-project`, confirmations and a separate
  worktree for `template-update`. And agreed words go
  into `CONTEXT.md`, while a decision that is hard to reverse, surprising
  without context and a real trade-off goes under `docs/adr/`,
  not one file for both. Both are from the reviewer's last round on #306.
- The generated `AGENTS.md` has told the agent, since the template was
  rebuilt, to report "in the five-item shape plinth's guidance defines
  (`/plinth:arsenal`)". The arsenal never defined it. It does now, from #68's
  design: at four moments, five items.
- The tutorial said nobody can push past the checks; it now says nothing
  merges past them, including your own merge.
- `NOTICE` now carries each third-party plugin's copyright line and the MIT
  permission text. MIT asks that both travel with every copy. `ponytail-skills`
  is mounted from the upstream `skills/` folder, which has no LICENSE file,
  so an installed copy carried neither; `NOTICE` had named only the licence
  and the commit. Each licence was read on 2026-09-27, at the pinned commit
  or, for the two plinth does not pin, at a commit `NOTICE` names:
  MIT for taste-skill, last30days, ponytail and mattpocock-skills, and
  Apache-2.0 for Impeccable, which plinth lists and does not install. plinth
  copies none of their code.

### Changed

- `/plinth:new-project` renders plinth-template v1.5.8. A repository it creates
  now calls plinth's reusable workflows at `2673947`, which carries this
  release's checker fixes, instead of a commit from 2026-09-11. With the old
  default a new repository's `ci / floor-check` would have run the old
  checker, which misses a removed source pin, until Dependabot raised the
  pin. From the second pre-1.0 review. `/plinth:floor-check` now reports a
  repository on v1.5.7 as one tag behind.
- `/plinth:new-project` renders plinth-template v1.5.7. Its only change: the
  generated `.claude/settings.json` denies `gh repo delete`, and `AGENTS.md`
  names it among what the settings deny. The recommended login can delete any
  repository the person owns, and no required check can undo that. From the
  pre-1.0 review. `/plinth:floor-check` now reports a repository on v1.5.6 as
  one tag behind.
- `/plinth:new-project` renders plinth-template v1.5.6. Its only change: the
  generated `AGENTS.md` says that Claude Code's automatic memory stays on the
  machine it ran on, so a decision, an unverified item or a next step the
  next person needs goes into the issue or pull request, not only into memory.
  It is the one improvement from the 2026-09-27 trends review taken before
  v1.0.0; the rest are #299–#304. `/plinth:floor-check` now reports a
  repository on v1.5.5 as one tag behind.

- The README and the glossary say what plinth can and cannot claim, as three
  reviewers read them before v1.0.0 (#65). The first paragraph names the user
  (someone who directs an AI agent and does not read the diff) and the limit:
  a green check means its asserted properties hold, not that the code is
  right. "Nobody can push past" now reads "nothing merges past", with who can
  still change the rules: anyone whose token has administration, an agent
  included after the browser login. The dependency list no longer says every
  dependency is pinned to a commit: `mattpocock-skills` arrives at whatever
  version the official marketplace serves, and CI checks it against the
  tested range. The generator no longer "creates nothing" on failure. When a
  step that setup cannot go on without fails, it deletes what it created if
  its token can, and names the repository if it cannot. A step it can go on
  without, such as a label, is named and left. When the create's own answer
  is lost, it does neither. The Status paragraph was about the 0.5.1 baseline
  of 2026-09-09. It now describes the release gate and the release-candidate
  runs, and says no one but the author has used plinth yet. `CONTEXT.md` no
  longer says the default install has no hooks: `last30days` adds one.

## [0.5.31] - 2026-09-26

The last changes before v1.0.0 that the owner chose to land first. The
Claude Code floor rises to 2.1.274, the stable channel's release, and CI now
installs plinth on it; the e2e gate runs the same release. The e2e driver
stops at the token's user lookup when GitHub refuses the token, instead of
naming a repository that never existed. A repository `/plinth:new-project`
creates tells its agent to answer in the language the person writes in, and
that a closing word before an issue number in a sentence closes that issue
(plinth-template v1.5.5).

tested with plinth-template v1.5.5

### Changed

- `/plinth:new-project` renders plinth-template v1.5.5. The generated
  `AGENTS.md` and the `non-engineer` output style say to answer the person in
  the language they write in, summaries included, while code, commits, pull
  requests and documents follow the repository's convention
  (coolbress/plinth-template#30, from #65's first release-candidate run). Its
  `CONTRIBUTING.md` step 5, `AGENTS.md` and pull request template say that a
  close, fix or resolve word before an issue number anywhere in the
  description closes that issue. `/plinth:floor-check` now reports a
  repository on v1.5.4 as one tag behind.

- The Claude Code floor rises from 2.1.234 to 2.1.274, and it is now checked.
  2.1.234 had been set by a feature, not by a run: the settings the template
  ships were measured on 2.1.267 and 2.1.278, and the user tasks ran on
  2.1.282 and 2.1.283. 2.1.274 is the stable channel's release on 2026-09-26,
  so a person on that channel is not stopped. `ci / install` now installs
  plinth the README's way a second time on the floor itself. The floor has one
  source, `scripts/new-project.sh`: the install test fails when the README or
  the tutorial states another, or when `e2e.yml` pins a release below it. The
  e2e pin moves from 2.1.236 to 2.1.274, with its SHA256 from the release
  manifest (#65).

### Fixed

- `scripts/e2e.sh` stops at the token's user lookup, saying the token is
  refused, when GitHub rejects the token. Before, `gh` printed its error body
  where the user was read. The lookup's failure was lost, and the run went on
  with an empty owner. It ended in a loud line saying to delete a repository
  that never existed. An answer without a numeric id or a login now counts as
  a failed lookup too (#288).

## [0.5.30] - 2026-09-26

The findings from the second v1.0.0 release-candidate pass (RC2). A
repository `/plinth:new-project` creates tells its agent that `Assisted-by`
is the only line that marks AI, and to remove a tool's default
`Co-Authored-By` and generated-with line (plinth-template v1.5.4); whether an
agent follows it is not yet observed. When the generator stops for a token set
in the environment, it names `~/.zshenv` as a place the token may come from,
alongside `~/.zshrc` and `~/.bashrc`.

tested with plinth-template v1.5.4

### Changed

- `/plinth:new-project` renders plinth-template v1.5.4. Its only change: the
  generated `CONTRIBUTING.md`, `AGENTS.md` and pull request template say
  `Assisted-by` is the only line that marks AI, so a tool's default
  `Co-Authored-By` and generated-with line are removed while a person's
  trailers stay (coolbress/plinth-template#34, from #65's second
  release-candidate pass). `/plinth:floor-check` now reports a repository on
  v1.5.3 as one tag behind.

### Fixed

- When `GH_TOKEN` or `GITHUB_TOKEN` is set, `/plinth:new-project`'s stop and
  the tutorial name `~/.zshenv` next to `~/.zshrc` and `~/.bashrc` as where the
  variable may come from. Every zsh reads it, Claude Code's own shell included,
  so a token left there stays after it is removed from `~/.zshrc` (from #65's
  second release-candidate pass).

## [0.5.29] - 2026-09-26

The fixes from the v1.0.0 release-candidate run. The README's install block
now works on its own in a fresh Claude Code configuration, where before it
left plinth failing to load. A repository `/plinth:new-project` creates tells
its agent to merge only when the person says so for that pull request, with
the command that keeps the description as the commit, and to check a
worktree before removing it (plinth-template v1.5.3). When `gh` holds a
fine-grained token, the generator's stop links a pre-filled token form and
says how the browser login stays inside Claude Code.

tested with plinth-template v1.5.3

### Changed

- When `gh` holds a fine-grained token, `/plinth:new-project`'s stop now
  prints a link to GitHub's fine-grained token form, pre-filled for the owner
  with the permissions the door needs (`members` too, for an organization) and
  a 7-day expiry. The one choice left on the form is "All repositories", and
  the stop names it. Before, the stop listed the permissions to pick by hand.
  When `GH_TOKEN` or `GITHUB_TOKEN` is set, the stop also says the variable
  usually comes from a shell startup file. Once it is removed there and Claude
  Code is restarted, the browser login and the generator stay inside Claude
  Code, with no terminal switch. The tutorial and README say the same. From
  the v1.0.0 release-candidate run (#285).

- `/plinth:new-project` renders plinth-template v1.5.3. Its only change: the
  generated `AGENTS.md` says the agent merges only when the person says so
  for that pull request, with `CONTRIBUTING.md` step 7's command, and checks
  a worktree for ignored files before removing it; step 7 says who decides
  (coolbress/plinth-template#31, from the v1.0.0 release-candidate run).
  `/plinth:floor-check` now reports a repository on v1.5.2 as one tag behind.

### Fixed

- The README's install block now works on its own in a fresh Claude Code
  configuration. It was two lines, and run as written before Claude Code's
  first interactive run it left plinth failing to load: `mattpocock-skills`
  lives in Anthropic's official marketplace, which such a configuration does
  not have yet. The block now adds that marketplace first. Where it is already
  added, the line only says so and exits 0. `tests/install-smoke.sh` runs the
  block exactly as written; it used to add the official marketplace itself
  first, which hid this. Found in the v1.0.0 release-candidate run (#282).

## [0.5.28] - 2026-09-25

A repository `/plinth:new-project` creates now sends a reader who wants to
know what a check does, or why it is red, to plinth's Required checks page:
plinth-template v1.5.2 puts that link at the top of the generated `ci.yml`,
where it used to point at the reusable workflow's source.

tested with plinth-template v1.5.2

### Changed

- `/plinth:new-project` renders plinth-template v1.5.2. Its only change: the
  generated `ci.yml` points a reader who wants to know what a check does, or
  why it is red, at plinth's [Required checks](docs/reference/required-checks.md)
  page instead of `python-ci.yml` (coolbress/plinth-template#27).
  `/plinth:floor-check` now reports a repository on v1.5.1 as one tag behind.

## [0.5.27] - 2026-09-25

plinth now has the pages a reader needs besides the tutorial: every check
the wall requires with what a red means and the fix, why plinth is shaped
the way it is, and how a maintainer cuts a release or raises the template
pin. Also in this release, `/plinth:template-update` no longer stops on a
`.rej` file or a quoted conflict marker the repository already had, and
takes over only its own pull request.

tested with plinth-template v1.5.1

### Added

- Four documentation pages: [Required checks](docs/reference/required-checks.md),
  each check the wall requires with what it asserts, what a red means and the
  fix, held to `ruleset.json` by `tests/required-checks-doc.sh`;
  [Concepts](docs/explanation/concepts.md), why plinth is shaped the way it
  is; and two maintainer how-tos,
  [cut a release](docs/how-to/cut-a-release.md) (moved from `CONTRIBUTING.md`)
  and [upgrade the template pin](docs/how-to/upgrade-the-template-pin.md).
  README, `CONTEXT.md` and `AGENTS.md` link to them instead of repeating the
  check list. The concepts page names the one dependency not pinned by SHA,
  `mattpocock-skills`, which comes from Anthropic's official marketplace
  within the 1.2.3 to below 2.0.0 range the install test checks. The release
  how-to says what to do when `gh workflow run e2e.yml` answers HTTP 403: run
  it through `scripts/with-admin-token.sh` in a separate terminal.

### Fixed

- `/plinth:new-project --private` pointed to a page that did not exist; it
  now links to the private-repository section of the concepts page.
- `/plinth:template-update` takes an open pull request already on its
  branch as its own only when that pull request's head is this repository
  at the commit it just pushed. Before, a fork's pull request from a branch
  of the same name could be recorded in its place, leaving the update with
  no pull request. Otherwise it opens its own.
- `/plinth:template-update` counts a `.rej` file or a conflict-marker line
  as a conflict only in files the update changed. A `.rej` fixture or a
  document quoting a marker that the repository already had no longer stops
  every run. Unmerged paths still stop it wherever they are, and so does
  an untracked `.rej` in the new worktree, even one `.gitignore` ignores.

## [0.5.26] - 2026-09-25

A repository `/plinth:new-project` made from an older template can now be
brought up to the template plinth is tested with, as a draft pull request:
`/plinth:template-update` runs the `copier update` line
`/plinth:floor-check` prints, in a worktree beside the repository, after
you have read its plan and said yes, and leaves any conflict for you to
resolve before anything is pushed. `/plinth:floor-check`'s printed line
gains `--defaults` so that it runs without a terminal. Also in this release,
the door's hint after a failed first push follows git's error, so a GitHub
server error no longer blames the token.

Known limits of the new skill, filed as #274: an open pull request from a
fork with the same branch name could be taken for the update's own, and a
`.rej` file or a marker-like line already committed reads as a conflict.

tested with plinth-template v1.5.1

### Added

- `/plinth:template-update` applies the template update `/plinth:floor-check`
  reports. It prints a plan first and writes nothing until you say yes. Then it
  runs the checker's own `copier update` line in a new worktree beside the
  repository, branched from the default branch after checking that branch
  against GitHub, and opens a draft pull request. The description lists what
  merged cleanly and what a person resolved. A conflict stops it before
  anything is pushed, left in the worktree for you to resolve; it never picks
  a side. It never pushes to the default branch and does not wait for the
  pull request's checks.

### Changed

- The `copier update` line in `/plinth:floor-check`'s template drift item
  now carries `--defaults`. Without it, copier stops when there is no
  terminal to ask its questions in. With it, each question takes the answer
  the repository recorded, or the template's default for one it never
  recorded.

### Fixed

- When `/plinth:new-project` cannot push the new repository's first commit,
  its hint now follows git's error. A GitHub server error (`Internal Server
  Error`, an HTTP 5xx) says GitHub failed, not the token, and to run the door
  again; an authentication or permission refusal keeps the token hint; any
  other error prints both as possibilities. The rollback that deletes the new
  repository is unchanged.

## [0.5.25] - 2026-09-24

A repository `/plinth:new-project` creates now tells its contributors how to
merge so that a pull request's description lands on `main` as written:
plinth-template v1.5.1 carries the squash merge command into the generated
`CONTRIBUTING.md`, where GitHub's default would hard-wrap the description at
72 columns. Also in this release, plinth checks the tools it runs on itself
more closely: its own Python is linted and type-checked, and zizmor, ruff
and mypy install only from files whose hashes this repository lists.

tested with plinth-template v1.5.1

### Changed

- `/plinth:new-project` renders plinth-template v1.5.1. Its only change: the
  generated `CONTRIBUTING.md` gives the squash merge command that keeps a pull
  request's description as its commit, instead of GitHub's default, which
  hard-wraps it at 72 columns (coolbress/plinth-template#24, the template's
  copy of #250). `/plinth:floor-check` now reports a repository on v1.5.0 as
  one tag behind.
- zizmor, ruff and mypy, the Python tools `ci / tools` runs, install from a
  hash-locked `tests/lint-tools.txt` (with their dependencies) into a venv,
  with `pip install --require-hashes --only-binary=:all:`. They ran through
  `pipx run` or `uvx` before, pinned by version only, so a changed artifact
  would have run unnoticed. A file whose hash is not listed now stops the
  step. The pins move to `tests/lint-tools.in`; `CONTRIBUTING.md` says how to
  raise one (#264).
- plinth's own CI lints and type-checks the Python it ships into consumers'
  CI: `scripts/floor-check.py` and the pr-review judgement scripts.
  `tests/python-lint.sh` runs ruff 0.16.8 and mypy 2.3.1 with their defaults
  in `ci / tools`, mypy checking against Python 3.10. The 31 ruff findings
  and 4 mypy errors it found are fixed without changing behaviour: regex flag
  names spelled out (`re.IGNORECASE` for `re.I`), imports sorted,
  `check=False` written where it was already the default, one `startswith`
  given a tuple instead of two calls, redundant parentheses and an unused
  `noqa` removed, a variable in `attest.py` renamed so it holds one type, and
  two `cast`s for values mypy could not narrow (#261).

## [0.5.24] - 2026-09-24

This release changes how `third-party / review` gets the scripts that
decide its result. A repository that pins `pr-review.yml` to this
release's commit now downloads four scripts from
`raw.githubusercontent.com` at that same commit. Before, the scripts were
written inline in the workflow. What the check decides is unchanged. A
runner that cannot reach that host fails the check at the new step,
rather than passing. The other two changes restructure
`/plinth:new-project`'s script. It reaches the same decisions, but when the
owner has a public `.github` repository it now reads all three
pull-request template paths and every file in its issue-template folder
before deciding, where it used to stop at the first match and skip
non-template files. That is one more API call per extra file, per run.

tested with plinth-template v1.5.0

### Changed

- `third-party / review` (`pr-review.yml`) now fetches its four judgement
  scripts from `raw.githubusercontent.com/coolbress/plinth` at the commit the
  caller's `uses:` line resolved to (`job.workflow_sha`), in a new step
  before the check, instead of carrying them inline. What they decide is
  unchanged. A runner that cannot reach that host now fails the check at
  that step (#234).

## [0.5.23] - 2026-09-24

Installing plinth now tells you what it costs a session. The default set
runs one hook, `last30days`'s `SessionStart` check, and its skills fill
part of Claude Code's skill listing, which is capped at 1% of the model's
context window. On a 1M-context model all of the default set's
descriptions fit. On the two 200k models measured on a fresh install,
most of them are cut to the skill's name. Adding a dependency that ships a hook
is now something to ask about first. Also in this release: the
contributing guide gives the squash merge command that keeps a pull
request's description as its commit.

tested with plinth-template v1.5.0

### Changed

- The README and `/plinth:arsenal` no longer say the default set's skill
  listing is over a fixed ~2,000-token budget. Claude Code's cap is 1% of the
  model's context window, built-in skills included. Measured with `/context`
  on a fresh install (#255): with a 1M-context model all 33 listed skills
  keep their descriptions; with the two 200k-context models measured
  (Haiku 4.5, Sonnet 4.5) the listing is cut to about 2,000 tokens and 25
  of the 33 keep only their name. The per-plugin figures in
  `/plinth:arsenal` are now these live readings. The earlier estimate
  counted every `SKILL.md` on disk, including skills Claude Code never
  lists: mattpocock-skills' files outside its manifest's `skills` list, and
  its 14 marked `disable-model-invocation`.
- `CONTRIBUTING.md` step 5 gives the merge command that makes the squash
  commit the pull request description: `gh pr merge --squash` with the
  description passed as `--body`. Without it GitHub's default squash
  message is the description hard-wrapped at 72 columns, so a description
  written at about 80 columns landed on `main` with stray one-word lines.
  `AGENTS.md`'s "becomes the squash commit" points at that step.
- The README's install section, `/plinth:arsenal` and the marketplace
  descriptions say what the default set costs a session: `last30days` runs
  a `SessionStart` hook, and its skills take up part of Claude Code's
  skill listing (measured in the first entry above). `AGENTS.md`'s
  Ask-first rule on hooks now covers adding a dependency, or raising its
  pin, when that version ships a hook.

## [0.5.22] - 2026-09-24

`/plinth:floor-check` stopped giving advice it could not stand behind. It
told everyone to run `/sandbox`, reading a setting `/sandbox` does not write,
and on macOS the sandbox stops `gh` and the generator's copier step. The
sandbox item now says what was measured and where, and no longer calls the
sandbox off. Also in this release: the floor-check skill writes a finding's
fix from the lines the checker indents under it.

tested with plinth-template v1.5.0

### Changed

- `/plinth:floor-check` writes the fix line for a FAIL or WARN from the `INFO`
  lines indented under it. The checker puts a finding's repair there — among
  others the `--project` guidance when several directories below the root hold
  a `pyproject.toml`, `git rm --cached`, the action-pin lookups,
  `copier update`, the JSON-log hint, `gh label create`, the ruleset and
  default-branch fixes and the CodeQL language patch — but the skill told
  the agent to leave every `INFO` alone, so its fix line could miss the one
  actionable text. An `INFO` at the normal indent is still a fact to leave
  where it is.
- `floor-check --sandbox` no longer reports the sandbox off and tells you to
  run `/sandbox`. It read `sandbox.enabled`, which `/sandbox` on Claude Code
  2.1.278 does not write, so an unset key is now `SKIP  sandbox not verified`,
  and `sandbox.enabled: true` is an `INFO`, no longer a PASS. The lines under
  either say what was measured on macOS (#222): off, a `bash -c` or a script
  can still read `.env`; on, `gh` stops working because the sandbox enforces
  the floor's `Read(~/.config/gh/**)` deny against it, which no repository
  setting can fix (anthropics/claude-code#95135, #67105), and
  `/plinth:new-project` stops at its `uvx` copier step. Linux, WSL2 and
  native Windows are marked not measured. The floor-check skill, the README
  and the getting-started tutorial say the same, and `/plinth:new-project`
  drops its `sandbox is off; run /sandbox` warning, which read the same key
  and, on macOS, pointed at a setting that stops the script's own copier
  step.

## [0.5.21] - 2026-09-23

The generator's own setup step led every new reader to a stop: the
tutorial's `gh auth login` gives default scopes, which lack `workflow`. The
login step now carries the scopes and says it runs inside a Claude Code
session, and the fine-grained stop names the browser login beside the
admin-token path. Also in this release: `/plinth:floor-check` checks the wall
again under zsh.

tested with plinth-template v1.5.0

### Changed

- `AGENTS.md` says that closing an issue writes its ending into the body —
  `## Outcome`, naming which of completed, cancelled, superseded or moved to a
  follow-up it is. The rule was already in `docs/agents/issue-tracker.md` and
  in all three issue forms, but both are read when an issue is *opened*, and
  `Closes #N` closes one through GitHub without asking anyone, so nothing
  raised it at the moment it applies. Measured across every closed issue in
  this tracker on 2026-09-23: 63 of 86 had an ending, 23 did not. Research
  records are not in that count — their ending is `## Decision`, and 17 of 18
  have one. Nothing about the product changes.

  `docs/agents/issue-tracker.md`'s wayfinder **Resolve** step asked for
  `## Findings`, `## Decision` *and* `## Outcome`, which contradicts the shape
  the same file's table gives a record two sections earlier. It now matches the
  table. No record has ever carried both: all 17 closed research and grilling
  records use `## Question` / `## Findings` / `## Decision`, none has an
  `## Outcome`, and the only two issues of that family that do are a map and a
  spec. Resolve serves four child kinds, so it now branches: a `research`,
  `prototype` or `grilling` child ends in `## Decision`, a `task` child in
  `## Outcome` like any other task.

### Fixed

- The getting-started tutorial's login step no longer leads to a stop. It
  said `gh auth login`, whose default scopes lack `workflow`, so a reader who
  followed it met the scope stop on the first run. It now reads
  `gh auth login -s repo,workflow,delete_repo`, says what `delete_repo` buys,
  and says the command runs inside a Claude Code session: it prints a
  one-time code and a URL, and a browser finishes it. The scope stop's
  `gh auth refresh` fix says the same (#228).
- The generator's fine-grained-token stop names two fixes instead of one:
  the browser login above, after which the generator runs wherever it is
  started, or the admin-token path in a separate terminal. The browser login
  is shorter, but its token is scoped `repo` across the account rather than
  to selected repositories; the admin-token path keeps the fine-grained
  token's narrow reach. `README.md` and the tutorial say the same (#228).
- With `GH_TOKEN` or `GITHUB_TOKEN` set, both stops first say to unset it,
  because `gh` uses it before any login it stores; and the scope stop adds
  that with no login of `gh`'s own left, `gh auth login` replaces the
  refresh (#228, #246).

- `/plinth:floor-check` checks the wall again when the agent's shell is zsh.
  The skill's command passed the repository as `${repo:+--repo "$repo"}`,
  which zsh does not split into words, so the checker got the single argument
  `--repo <owner>/<name>` and the wall went unchecked. The flag and its value
  are now two expansions, the same in bash and zsh, and still add nothing
  when there is no repository. `tests/floor-check-run-block.sh` runs the
  skill's own command under both shells.

## [0.5.20] - 2026-09-23

This release is about `floor-check` saying two things it could not say before.
It now reports when a repository has fallen behind the template tag plinth is
tested with, naming both tags, the template's own files that changed between
them, and a `copier update` line carrying the plinth commit that repository's
own CI calls today — always a warning, never a failure, and it never runs the
update itself. And run at the root of a repository whose Python project is one
directory down, it no longer reports two files missing that are there: it names
the directory and the `--project` flag to run again with, for whichever of
`pyproject.toml` and `uv.lock` it finds below. It still never chooses a project
for you. Underneath both, `new-project` renders plinth-template v1.5.0, where
the plinth commit a repository pins is a recorded answer rather than one
computed on every render, so `copier update` can keep the pin a repository
already has instead of re-rendering it from the template's default — which used
to hand a conflict to every repository whose Dependabot had raised it, and to
move the pin back without a word on every repository whose Dependabot had not.

tested with plinth-template v1.5.0

### Added

- `floor-check` reports when a repository is behind the template tag plinth
  is tested with today: the tag it was made from, the tag it would move to,
  the template's own files that changed between the two, and a `copier
  update` line carrying the plinth commit its own CI calls right now, read
  from its workflow `uses:` lines, so the update does not move that pin under
  it. Always a WARN, never a FAIL — `ci / floor-check` does not turn red for
  falling behind. A repository the door did not make, or whose recorded tag
  is not an exact release tag, is not verified rather than passed. It reports
  only; running the update, resolving conflicts and opening a pull request is
  a later skill (#219; stage 2 is #232).

### Changed

- `floor-check` names `--project` when a repository's project is one
  directory down. Run at the root of such a repository — a monorepo, a
  `backend/` folder — it reported `pyproject.toml missing` and `uv.lock
  missing` for files that exist, and nothing said that `--project <dir>` is
  the answer. Now, when a run is checking the root itself and exactly one
  directory directly below it holds a `pyproject.toml`, both lines name that
  directory and the flag to run again with. Both items then speak about that
  directory: the `uv.lock` line names it and the flag when it holds a
  lockfile, and names `<dir>/uv.lock` as the missing one when it does not —
  a `uv.lock` lying at a root that holds no `pyproject.toml` is nobody's
  lockfile and no longer passes the item. A run that was given a
  `--project` is left alone: the caller chose that project, so its missing
  files read as files to add there rather than as a reason to go and check a
  different one. A candidate is skipped when its name opens with a dot, when it is one
  of the directories this checker already never walks into (`node_modules`,
  `dist`, `.venv`, `.git`, `.plinth-ci`, `.smoke`, `.scratch`), or when it is
  a symlink — anything else one level down is offered, `build/` and `vendor/`
  included. With no candidate the lines read as before; with several they read
  as before plus a list of them. It never chooses a project or re-runs itself:
  which one is meant is the reader's to say. No other item changed, and the
  failure count moves in one situation: a root that holds a `uv.lock` but no
  `pyproject.toml`, with a project found below it. That item used to pass on
  the root's file; it now reports on the project's, which fails whether or not
  the project has a lockfile of its own. Measured over the four combinations
  of a root and a project lockfile: both with a root one go from `10 failed`
  to `11`, and both without one stay at `11` (#221).

- `new-project` renders plinth-template v1.5.0. A repository it creates now
  records `plinth_sha` — the commit of plinth whose reusable workflows its CI
  calls — in `.copier-answers.yml`, where it was computed on every render
  before. What that buys is an update that can be told to keep the pin the
  repository already has: while the answer was computed, `copier update`
  re-rendered the `uses:` pins from the template's own default, so a
  repository whose Dependabot had raised them got a conflict in each workflow
  file and one whose Dependabot had not was moved back without a word.
  Rendering is otherwise unchanged, the door passes the same answers, and the
  value a new repository gets is the same one (plinth-template#22).

## [0.5.19] - 2026-09-22

Two changes, and the first one reaches every repository plinth creates.

A new repository now says how to branch, and what to do about a checkout
another session may already be using. Its `AGENTS.md` — the file its agents
load every turn — opens with the rule to inspect the checkout before editing,
and, unless the checkout is yours alone, to leave it untouched and work in a
uniquely named worktree branched from an explicitly verified base. Every
branch instruction names that base. Until now the instruction and its command
disagreed: "Branch from `main`" was paired with `git switch -c <type>/<slug>`,
which branches from whatever `HEAD` is, and two agent sessions sharing one
checkout turned that into a branch cut from another task's scratch commit.
Naming the base keeps another task's commits out of the new branch; the rule
is what covers the uncommitted work git still carries along without a word.
Neither is a technical block: no hook, no deny rule, nothing that refuses a
command. `.gitignore` also ignores `.claude/worktrees/`, the path the rule
names, which `git add .` would otherwise stage as a gitlink.

The second matters only to a repository that passes `summons-token` to
`third-party / review`: a run whose head a newer push has replaced no longer
asks the reviewer for a review. It used to keep asking at its ask points while
the newer commit's run waited behind it in the concurrency group, and those
requests were served against the pull request's current head while being
counted as the old one's — up to four for a single commit on the token owner's
review allowance. Without the secret nothing is posted, as before, and no
input, job, check name or permission changed.

tested with plinth-template v1.4.3

### Changed

- `new-project` renders plinth-template v1.4.3 instead of v1.4.1, so a new
  repository says how to branch and what to do about a checkout another
  session may already be using. The `AGENTS.md` its agents load every turn
  opens with the rule to inspect the checkout before editing (`git fetch
  origin`, then `git status -sb`, `git worktree list`,
  `git log --oneline origin/main..HEAD`) and, unless the checkout is yours
  alone, to leave it untouched and work in a uniquely named worktree branched
  from an explicitly verified base. Every branch instruction names that base,
  and the worktree the rule names is the one `.gitignore` now ignores,
  `.claude/worktrees/`. `git switch -c <type>/<slug>` alone starts the branch
  at whatever `HEAD` is, so in a checkout another task left on a scratch
  commit it carries that commit into the new branch, which is the incident
  behind this change; naming the base does not stop uncommitted changes riding
  along, so the rule and the base are two guards and not one said twice.
  Neither is a technical block: no hook, no deny rule, nothing that refuses a
  command. plinth's own `AGENTS.md`, `CONTRIBUTING.md` and `.gitignore` carry
  the same three (#218). v1.4.3 adds one fix on top: the instance's
  tree-hygiene tests read git's "not a git repository" message in a fixed
  locale, so a fresh render skips them instead of failing three of them where
  git speaks another language (plinth-template#19).

### Fixed

- With the `summons-token` secret, a run of `third-party / review` whose head
  a newer push has replaced no longer posts the summons. The caller's
  concurrency group holds the newer commit's run until the old one ends, and
  the old one kept asking at its ask points. The reviewer reviews the pull
  request's current head, so those requests served the newer commit while
  being counted as the old head's, and could reach up to four for one commit
  on the token owner's review allowance. At each ask point the check now reads
  the activity log it already fetches for that look, and does not ask when the
  log confirms that another commit was pushed after this head; its log says
  `this head is no longer the branch's newest push (<commit>): not asking`.
  "Confirms" is narrow: the log is short of a full page of 100, this head's
  push is in it, every entry has a readable time, and every push at the
  latest second names a commit, none of them this head; the order the log
  lists them in is not read. Anything else, a push of this head in the same
  second as another commit's included, leaves the decision to the rules of
  #206, unchanged. A head pushed back after another commit is the newest push
  again and asks as usual. A push that lands just after the log is read is
  not seen. No input, job or check name changed, no API call was added, and
  the job's permission stays `pull-requests: read` (#215).

## [0.5.18] - 2026-09-19

One change, to when `third-party / review` asks the reviewer for a review.
It matters only to a caller that passes the `summons-token` secret; without
it nothing is posted, as before. The files that changed are the reusable
workflow `pr-review.yml`, plinth's own caller `third-party.yml`, the summons
test and the name of its CI step, the third-party reviewer how-to, and
`CHANGELOG.md`. No input, job, check name or secret was renamed, and nothing
a new repository receives from the door changes.

Why: on 2026-09-18 the reviewer's own trigger did not start three times on
this repository, while a request from the owner's account drew a review in
about two minutes. With a token the check used to ask at the start of the
wait and again halfway, whatever the reviewer was doing. It now asks a third
of the way in only if no accepted reviewer has been active since the push,
and at two thirds only if none has been active since the first ask point
(#206). plinth's own caller passes `secrets.SUMMONS_TOKEN`, which the owner
created on the day of this release. On a scratch pull request (#214) the check
logged `summons-token reads as coolbress` with the asks due at 300 s and
600 s; the review arrived before either, so no summons was posted there.
(Corrected after publication: this paragraph first said the secret did not
exist yet.)

tested with plinth-template v1.4.1

### Changed

- With the `summons-token` secret, `third-party / review` no longer posts the
  summons at the start of the wait. A third of the way into `wait-seconds` it
  asks if no accepted reviewer has started, and at two thirds once more if
  none has been active since the first of those points. As before it counts
  its earlier summonses for the commit by a hidden marker and stops at two; a
  count that cannot be read (the comments call failed) reads as none, so a
  run then can post more. "Started" means an account in `reviewer-logins` has an
  issue comment on the pull request created or updated after the newest push
  of the head; where that push cannot be read, the first ask goes out on
  schedule, and the second is measured from the first ask point.
  The log says at each point why it asked or did not. Why: on 2026-09-18 the
  reviewer's own trigger did not start three times while a request from the
  owner's account drew a review in about two minutes, and a request that
  lands on a review already running is folded into it (measured on #207,
  #205). Without the secret nothing changes and nothing is posted. The
  failure message names the how-to's summons section, which now says whose
  token this is, what it costs, and that a reviewer with a native request
  needs no summons. The token needs the repository permission "Pull
  requests: Read and write"; "Issues: Read and write" alone was refused on a
  pull request (measured on #207, #205). plinth's own caller passes
  `secrets.SUMMONS_TOKEN`, which the owner created on 2026-09-19. No input,
  job or check name changed, no API call was added, and the job's
  permission stays `pull-requests: read` (#206).

## [0.5.17] - 2026-09-19

One change, to how plinth is released. The files that changed are the
release script and its test, `CHANGELOG.md`, `CONTRIBUTING.md`, `AGENTS.md`,
and plinth's own CI and release configuration. No skill, reusable workflow,
input, job, check name or secret changed, and nothing a new repository
receives from the door changes.

Why: this release moves the release note into `CHANGELOG.md`. A release
used to be written twice, as the entries below and again in a separate notes
file that no reviewer saw before it went public and that only one checkout
held. From this version on, the version's section of `CHANGELOG.md` is the
Release's text, written once and shown in the release pull request's diff.
This is the first release cut that way: run 1 took this text as a file and
wrote it into the section, and run 2 publishes that section of the merged
`main` and reads nothing else (#209).

tested with plinth-template v1.4.1

### Changed

- A release's note is its section of this file, not a separate notes file.
  `scripts/make-release.sh` run 1 takes the why as a file
  (`vX.Y.Z <why-file>`), checks it as it checked the notes file and also
  refuses a heading line in it, and writes it under the new version's heading
  above the entries. It also adds the version's link reference and moves the
  `[Unreleased]` compare link to the new tag. Run 2 reads no file: it runs
  run 1's checks again on that section of the merged `main`, on the text
  above its first `###`, then publishes the section, heading left out, with
  the generated index under it. The text is in the release pull request's diff
  before it is public, and run 2 runs from any clone or worktree. Every
  version heading down to 0.5.0 links its Release, where the earlier
  why-texts are. `ci / docs` skips the two links of the version `plugin.json`
  names, from its release pull request (where they return 404) until the next
  release; every other version's links are checked. No check name, job or
  workflow input changed (#209).

## [0.5.16] - 2026-09-19

### Fixed

- `tests/e2e-driver.sh` numbers each case's mock log instead of naming it
  with `$RANDOM`. The mock `gh` keeps counters beside the log that a new case
  does not reset, so when the cancellation case drew an earlier case's name
  it counted its second deletion as the third or fourth, never sent the
  signal, and the driver finished with exit 0. That happens on about 0.09%
  of runs (8 of 9,403 bash 3.2 seeds); seeds 6126 and 1672 reproduce #201's
  two failing lines on the unchanged file and pass after (#201).
- `third-party / review` no longer counts Copilot's could-not-review notice
  as a review. Asked by a person who has reached their quota, Copilot still
  submits a review on the current commit whose body is `Copilot was unable
  to review this pull request because …` (measured on two public pull
  requests, 2026-09-19), and a caller accepting
  `copilot-pull-request-reviewer[bot]` passed on it. A review whose body
  begins with that text, in any letter case, no longer counts, and the log
  names it; a review that mentions the words further down still counts (#204).

## [0.5.15] - 2026-09-18

### Changed

- The how-to for `third-party / review` says that the check is not a barrier
  against people with write access: three of its signals are issue comments
  (the security review's marker, the completion comment, the summary row), and it does not look
  at whether such a comment was edited after it was posted, or by whom, so one
  that someone else edited can still count. Left as it is by the owner's
  decision, with the reasons on #196. No check changed.
- `third-party / review` binds the reviewer's completion comment to the push,
  as it does the summary row: the comment counts only when its `created_at` is
  later than the newest push of the head in the repository's activity log and
  the head is the one commit the branch has pointed at that begins with the
  characters the comment names (ten, as the vendor writes them; a later head
  can be made to share them, and the comment stays on the pull request). Where
  the push cannot be read, or the log is a full page of 100, the comment does
  not count and the "not yet" log names its commit and the reason. A fork's
  branch is not in the base repository's log, so a fork's pull request no
  longer passes on a completion comment (nor, since 0.5.14, on the row): it
  passes on a review, a review comment or the marker. No input, job or check
  name changed, and no API call was added (#193).
- `third-party / review` asks for the repository's activity log newest first
  by name (`direction=desc`; it was the endpoint's default), and the judgement
  takes the newest push of the head as the latest timestamp among the head's
  pushes, not the first one listed; when one of them has no readable timestamp
  neither the completion comment nor the summary row counts. In an
  oldest-first log a head pushed, replaced and pushed back had its older push
  read as the newest, so a comment or row made between the two pushes counted.
  That order was not seen from the API. The gate's code is unchanged (#197).

## [0.5.14] - 2026-09-18

### Changed

- `third-party / review` reads a fourth signal: a `Completed` row in the
  accepted reviewer's summary comment table whose commit is a prefix of the
  head and whose completion time is later than the newest push of that head
  in the repository's activity log, where that head is the one commit the
  branch has pointed at that begins with the row's characters (seven
  characters can be made to match an earlier head; where the push cannot be
  read, or the log is a full page of 100, the row does not count). A
  review started by a push that found nothing left only that row on
  #190, and the check failed after the full wait on a commit the reviewer had
  looked at. Any other status does not count, and the trigger column is not
  read. No input, job or check name changed (#191).
- The inline-comment report of `third-party / review` says
  `inline comments: could not be read` when the comments call failed or did
  not return a list, instead of `no inline comments on this head`; the step
  now writes `null`, not `[]`, when a call fails, and the verdict reads either
  as "no signal" as before. A missing file no longer raises (#188).
- `third-party / review` posts its summons only when the caller passes the
  new optional secret `summons-token`, a token of the repository owner, whose
  login it checks first; a token whose login cannot be read, is another
  person's, or cannot post the comment fails the check at once with the
  reason. The comparison is with the repository owner, so this fits a
  repository owned by a person, not an organization. Without the secret
  nothing is posted and the check waits for the reviewer's own trigger. Why:
  a mention from `github-actions[bot]` drew no review (twice, in the full
  wait, on #186) while a person's did within sixteen seconds, and no reviewer
  read documents honouring a bot's mention. The job's permission drops to
  `pull-requests: read`; a caller granting more is not broken. `ask-comment`
  stays declared (removing an input breaks callers) and is now the text
  posted with a token; no caller gives one today. The decision is lifted out
  and run by `tests/pr-review-summon.sh` (#185).
- What #167's gate leaves, measured: on a Dependabot or release pull request
  the check passes in seconds instead of waiting about four minutes for the
  reviewer's own review (the time measured on #186 from the push run's start
  to the review), and the reviewer reviews those pull requests anyway when
  its automatic reviews are on (#185).
- `third-party / review` prints, once it has decided, how many inline
  comments the accepted reviewer left on the reviewed head and their URLs,
  in the log and the job summary; zero prints as zero, and the line says it
  is a snapshot as of that run. The verdict is unchanged: the check still
  blocks on presence, never on findings. `AGENTS.md` and the how-to say to
  read the inline comments, not only the summary, and to record in the pull
  request description what happened to each (#176).
- The how-to says what was measured about the reviewer's triggers (#186,
  2026-09-18): with the provider's "Automatic reviews" toggle off, the summons
  `third-party / review` posts from `github-actions[bot]` drew no review in
  the check's full wait and the check failed; the same text from a person's
  account started a review in sixteen seconds. So the toggle stays on; the
  0.5.13 note that "the provider's own app may review on its own trigger" is
  the trigger that has been observed to work. What the check's own summons
  does with the toggle on is not measured, and #185 decides what becomes of
  it (#176).

## [0.5.13] - 2026-09-18

### Changed

- `third-party / review` passes a pull request Dependabot opened, as long as
  every push to its branch was Dependabot's by the repository's activity log,
  without posting the summons or waiting, and its log says so. Every other bot's pull request, a coding
  agent's included, is looked at like a person's. A new input,
  `pass-release-pull-requests` (default `false`), does the same for a pull
  request titled exactly `chore(release): vX.Y.Z`; a title is its author's
  choice, so it is off unless the caller asks, and this repository's own call
  turns it on. The step on the reviewer's instructions still runs on all of
  them. No input, job or check name is renamed. On those pull requests the
  check is no evidence of a review; a repository that requires it should know
  that. Commenting the summons still gets a review, and the provider's own app
  may review on its own trigger. The decision is lifted out of the workflow
  and run by `tests/pr-review-gate.sh` (#167).
- `ci / tools` runs its four linters through `tests/shell-lint.sh` (`bash -n`,
  shellcheck) and `tests/workflow-lint.sh` (actionlint, zizmor), so
  CONTRIBUTING's "every `tests/*.sh`" runs them with CI's flags. The actionlint
  and zizmor pins live only in `tests/workflow-lint.sh`; the workflow's install
  step reads them from there. A missing tool is a FAIL with the install
  command and does not hide the other tool's result. An actionlint that is not
  the pinned version is a FAIL in CI; locally it runs and the output says the
  pass is not the pinned pass. shellcheck and bash stay unpinned and the
  versions that ran are printed. `tests/lint-wrappers-cases.sh` holds those
  verdicts with stub tools (#170).

### Fixed

- CONTEXT.md said that under the code scanning rule "a missing analysis
  blocks". Measured otherwise: CodeQL default setup starts no analysis for a
  head Dependabot pushed, the `CodeQL` check lands `neutral`, and both the rule
  and the older required check name accept it (plinth-template #16 merged that
  way on 2026-09-16). CONTEXT.md and the README now say what happens, and the
  First day note the door writes into a new repository no longer says the wall
  treats Dependabot's pull requests like any other: it says CodeQL does not
  analyse those heads and what does run on them. No check or ruleset changed,
  and `main` is still analysed after the merge (#179).

## [0.5.12] - 2026-09-17

### Added

- The floor checker reads the three predicates #42 named and never shipped:
  a tracked dotenv file (`git ls-files`: `.env` and `.env.<anything>`, not
  `.env.example`, `.env.sample` or `.env.template`; an untracked local `.env`
  is not the defect), an action not pinned to a full commit SHA (every
  `uses:` line of `.github/workflows`, a sha256 digest for `docker://`,
  comments and `run: |` blocks skipped), and a service archetype with no JSON
  logs (a known setup anywhere under `src/`). Each finding is a WARN with the
  path and one repair line, never a FAIL: a consumer whose `ci / floor-check`
  passed yesterday passes today, and promoting one is a later compatibility
  decision. What cannot be read is a SKIP, not a pass: no git work tree, a
  `uses` in a form the line pattern does not know, logging the hints do not
  recognise. The JSON-log PASS says it is a static hint, not proof of what
  the process prints. Scope and limits are in `skills/floor-check/SKILL.md`
  (#95).

### Changed

- `ci / docs` runs markdownlint through `tests/markdownlint.sh`, which holds
  the only version pin, so CONTRIBUTING's "every `tests/*.sh`" now lints
  markdown with what the required check runs (it needs Node.js, and network
  on the first run). CONTRIBUTING says the link check is CI-only and why, and
  gives the command for a local look with an unpinned lychee. The documented
  test loop names the tests that failed and ends non-zero; it used to end
  with the status of the last test, so a failure in the middle still read as
  0. CONTRIBUTING also names what the list does not cover: the four linters
  of `ci / tools`, CodeQL and the canary jobs (#113).

### Fixed

- Installing on a machine with git older than 2.37 failed with
  `index.lock: File exists`, and nothing said why (#171). The cause is in git
  and the installer, not here: for a `git-subdir` source (`ponytail-skills`)
  the installer checks out offline first inside a partial clone that has no
  trees; git 2.30.1 to 2.35.3 segfault there and leave `index.lock`, and the
  installer's networked retry dies on the lock. 2.37.0 and newer fail the
  offline attempt cleanly and the retry succeeds (2.36 was not measured). The
  macOS system git can be 2.30.1. The README and the tutorial now state git
  2.37 or newer, and `tests/install-smoke.sh` stops on an older git with the
  cause and the fix instead of the lock message.

## [0.5.11] - 2026-09-17

### Changed

- The e2e journey (`scripts/e2e.sh`, the nightly and the release gate)
  renders a backend instance: the door runs with `--archetype=backend`, so
  the ruleset it applies is shaped with the `image` check and the instance's
  first pull request waits for the template's `image` job like every other
  required check. Before, the door ran with its cli default, and the two
  template releases about that job (v1.4.0, #127; v1.4.1, #151) had only
  ever been exercised on real GitHub by a hand-run repository: v0.5.9 and
  v0.5.10 shipped behind a green gate that never ran the check. The cli path
  stays covered offline (`tests/new-project-failpath.sh`,
  `tests/e2e-driver.sh`); one journey a night, no matrix. The log says
  `archetype: backend` and lists the required checks the pull request waited for, the
  job summary names the archetype, and the driver test fails if the
  archetype is missing or another value (#164).

## [0.5.10] - 2026-09-17

### Changed

- The "First day" note the door writes into the first pull request and
  README.md says two more things about Dependabot: its first pull request
  usually lands while the door waits for CodeQL, so the door's own is #2; and
  after "Update branch" the merge stays blocked for a minute or two while the
  required checks and CodeQL run on the new head, a merge tried then is refused
  with "the base branch policy prohibits the merge", and the answer is to wait
  for a clean state, not to add an approval. Measured on a real instance on 2026-09-16
  with `PUT /pulls/N/merge`: a Dependabot pull request merged with no review
  before and after a web branch update; the only refusal named the strict
  status-check rule ("10 of 10 required status checks are expected"). The
  approval the second real-project record needed was a merge attempted before
  those checks had rerun (#153, from #149).

- The tutorial's `new-project` step, the README's skill table and the arsenal
  say how the door is invoked: type `/` and pick it. It is user-only, so the
  agent cannot see or run it, and an agent answering that it is not installed
  usually means the line reached it as text. In the second real-project record the
  owner pasted the line with a leading space and lost four minutes to that
  answer (#152, from #149).

### Fixed

- `tests/e2e-driver.sh` runs the journey with a 2 s wait instead of 1 s.
  `scripts/e2e.sh` reads its deadline from `$SECONDS`, whole seconds, so a
  1 s deadline set at the end of a wall-clock second was already reached at
  the first poll's check, and the cases that need a second poll (a read that
  succeeds, the recovery push, the merge after it) failed on some runs of
  `ci / tools`, on `main` too. Measured on one laptop: 2 of 20 runs red
  before, 0 of 5 after; the race forced by hand reproduces `main`'s failing
  pair at 1 s and passes at 2 s (#156).

## [0.5.9] - 2026-09-13

### Changed

- `new-project` renders plinth-template v1.4.1. The `image` job's comment
  now tells a server instance to capture `docker logs` into a variable and
  pipe from that; an instance that rewrote the step as `docker logs … | head
  -1` under `pipefail` failed on some runs with exit 141, `head` closing the
  pipe before `docker logs` finished, with the container healthy (#151, from
  #149). The job itself is unchanged; the template's test refuses a live
  docker process on a pipe.

## [0.5.8] - 2026-09-13

### Changed

- `taste-skill` replaces `frontend-design` in the default set, pinned to
  `ccbc156` of Leonxlnx/taste-skill (#68, from #149). In the second
  real-project record the When line of 0.5.7 worked: Sonnet 5 reached for
  `frontend-design` unprompted on a page a person looks at, and the owner read
  the result as generic. On the same page and the same sentence `taste-skill`
  took under five minutes, asked nothing, touched one file, and the owner
  preferred it. Impeccable, the owner's favourite by eye, is listed and not
  installed: its marketplace plugin did not register its skill on Claude Code
  2.1.269, and its `npx impeccable install` writes hooks, agents and skills
  into the repository, which nothing in the default set does. One measurement, one
  page, one owner; the next observation looks again. The default install's
  always-on estimate rises by about 1.6k tokens (thirteen skill descriptions
  where there was one) on the `claude plugin details` meter; no check locks
  that number, the meter is an estimate.

## [0.5.7] - 2026-09-11

### Fixed

- `new-project` reads the owner's shared `.github/ISSUE_TEMPLATE` listing once.
  The config-only warning came from a second read of the same folder, and a
  second read that failed printed as "no config", so the owner whose contact
  links stop applying was not told (#101). The answer now comes from the one
  listing already held; a listing that cannot be read still stops the run.
- The arsenal's When line for `frontend-design` names the moment instead of
  quoting a phrase: any page a person will look at, server-rendered HTML
  included, from its first version (#68, finding N of #120). In the first
  real-project record the agent never reached for the plugin across four
  feature pull requests, and the owner's one stated gap was an unstyled page.

## [0.5.6] - 2026-09-11

### Fixed

- `floor-check` compares the alert thresholds of the live `code_scanning`
  rule with the ones `ruleset.json` gives CodeQL (`errors`,
  `high_or_higher`). Both thresholds set to `none`, a rule that blocks
  nothing, printed `CodeQL enforced (rule)` and exited 0 (#96). Weaker is now
  a FAIL naming the field and the ruleset page that edits it; equal or
  stricter passes; a field the rule does not carry, or a value GitHub does
  not document, is `not verified`. Where several rulesets carry a CodeQL
  rule the strictest live value is compared, as GitHub enforces every rule.
  A repository that requires CodeQL by check name (the door before #41)
  still passes the enforcement line, and the thresholds are `not verified`
  there rather than claimed: a check name asks the analysis to finish and
  blocks on no alert. A consumer whose rule was weakened sees a new FAIL in
  `ci / floor-check` when it raises its pin; the FAIL is the finding.

## [0.5.5] - 2026-09-11

### Added

- A backend or data-ml repository's ruleset requires the check `image`, the
  plain job plinth-template v1.4.0 renders into its `ci.yml` (build the
  Dockerfile, run the image, read its first log line). The door asks
  `scripts/floor-check.py --print-ruleset` for the archetype's ruleset, so the
  name and the archetype set have one owner, and the checker expects the same
  name of the wall and the job in `ci.yml` for those archetypes. `ruleset.json`
  is unchanged: applied by hand, it is the wall every archetype reports to. A
  service repository created earlier that raises its plinth pin sees
  `ci / floor-check` fail until `image` is required and the job exists; the
  name is a new contract, added and never renamed (#127). The door now needs
  `python3`. `scripts/check-ruleset.sh` takes an optional second argument, the
  contexts a shaped ruleset adds, so the body the door posts for a service
  archetype is held to the same invariants as `ruleset.json`.

### Changed

- The door renders plinth-template v1.4.0. The instance's `ci.yml` grants
  `issues: read` to its python-ci.yml call, so `ci / floor-check`'s label check
  reads labels instead of reporting `not verified` (#102); `AGENTS.md` says a
  ruleset or code-scanning change is a person's, never administration on the
  everyday token, and `CONTRIBUTING.md` states the limit of the wall (#129); a
  service instance carries the `image` job and its Dependabot docker updates
  ignore major and minor (#127). The template pins python-ci.yml at `98e8e56`,
  the first pin that carries the label check.
- README states the limit of the wall: anyone holding administration can change
  the ruleset; it stops the everyday agent, not the administrator (#129).

### Fixed

- The three things the door prints at the end and the next session never sees
  (the CodeQL recovery push, the fine-grained token line, what to do with
  Dependabot's pull requests) are written into the first pull request's body
  and a "First day" section of `README.md`; the terminal says where they now
  live (#141, from #120 and #125).

## [0.5.4] - 2026-09-11

### Fixed

- The door opens the first pull request only once CodeQL default setup's
  first run on `main` has completed and a minute has passed, and enables
  default setup once GitHub has detected the languages, with `actions` and
  `python` spelled out. The listed `dynamic/github-code-scanning/codeql`
  workflow was the signal before, and three repositories in a row
  (two e2e test repositories in #62 (a local run and run 34324833382),
  the U1 project in #120, all 2026-09-09) had a first pull request that
  was never analysed and merged only after a re-push; enabled twenty seconds
  after the first push, default setup analysed `actions` alone and the Python
  under `src/` was never scanned. Measured on three more (#117): a pull
  request pushed 2 s after the run completed was not analysed
  (e2e run 34499093907's test repository, 2026-09-10); pushed 230 s and 66 s after, it was
  (e2e run 34502351744's test repository, 2026-09-10; e2e run 34546889124's test repository,
  2026-09-11, no re-push). If CodeQL still has not picked the pull request up
  after 90 s, the door pushes one empty commit itself, the recovery it used to
  print for the user to type (analysed every time it was tried, the door's own
  included: e2e run 34548699421's test repository, 2026-09-11, pushed 4 s after the run and
  missed, re-pushed at 90 s and analysed 8 s later); the printed line stays for
  the case after that. The door prints the times it saw, and
  warns with the fix when Python is not in the list. `PLINTH_FIRST_PR_WAIT`
  now bounds three waits and defaults to 300 s.
- `floor-check` reports the languages CodeQL default setup analyses, warns
  with the one `PATCH` when Python is not among them, and says `not verified`
  when the token cannot read the setup (the Actions token in CI cannot).

## [0.5.3] - 2026-09-10

### Changed

- The door renders
  [`coolbress/plinth-template@v1.3.0`](https://github.com/coolbress/plinth-template/releases/tag/v1.3.0):
  its settings also deny `. ./.env` and `source .env` (#128), and a `cat` or
  `grep` of `.env` inside `$(...)` or a subshell (#136); its README and
  AGENTS.md say what the deny reaches and what only the sandbox does.

### Fixed

- `floor-check` also asks the agent settings for `Bash(cat *.env)` and
  `Bash(grep *.env)`, and this repository's settings carry them. The Read
  deny's Bash check sees only a top-level command: measured on Claude Code
  2.1.267 with `Read(./.env)` denied in every spelling, `echo "$(cat .env)"`,
  `x=$(cat .env)`, `export $(cat .env | xargs)`, `(cat .env)` and
  `{ cat .env; }` ran (anthropics/claude-code#89055). A Bash rule reaches
  those; with the two rules each is refused, and `cat .env.example`,
  `grep KEY .env.example`, `grep -rn "os.environ" .` still run. The
  sandbox-off warning now names what stays open: `bash -c`, another reader
  inside `$(...)`, a `grep -r` that names no file, an interpreter (#136).

- `floor-check` also asks the agent settings to deny `. ./.env` and
  `source .env` (`Bash(. *.env*)`, `Bash(source *.env*)`), and this
  repository's settings do. Measured on Claude Code 2.1.267 with the sandbox
  off: `Read(./.env)` already stops `cat`, `head`, `tail`, `sed`, `grep` and
  `<` on `.env`, alone and in a pipe, `&&` or `;` chain, but not a sourced
  `.env`, which an agent did to load a key and got the value back in a shell
  error (#128). The two Bash rules stop every sourcing shape tried, including
  inside `set -a; ...; set +a`, and leave `.venv/bin/activate` alone. Still
  open, and now named by the sandbox-off warning: `$(cat .env)`, `bash -c
  "cat .env"`, and an interpreter opening the file; only the sandbox's
  `denyRead` stops those.

- The door prints the admin fix's arguments on a third line, joined to the
  call by a backslash. With the arguments on the call line it was 82
  characters and still wrapped at 80 columns (#132, measured after #125);
  every printed line now stays under about 60, `P=` runs alone if a paste
  splits the lines, and the backslash keeps the call and its arguments one
  command.

## [0.5.2] - 2026-09-10

### Added

- Tier 2, the real repository journey: `scripts/e2e.sh` runs the door against
  GitHub (create, render, `main`, labels, CodeQL, ruleset, the first pull
  request), reads the wall back with the floor checker, waits for every check
  to be green, squash-merges, reads `main` back, and deletes the repository.
  Its first act is to create and delete a sibling name, `<name>-probe`, so
  a token that can create but not delete stops before anything is left behind;
  a repository it could not delete is named on stderr and in the job summary,
  and the exit is 1; the cleanup trap stays armed through the last deletion,
  so a cancellation landing there is reported too (#122). When CodeQL has not
  picked the first pull request up after a fifth of the wait, it pushes the
  door's recovery commit once (the door's own advice; measured necessary on
  2026-09-09, #117), and only on a read of the check names that succeeded
  (exit 0, or 8: pending): any other exit of `gh pr checks` is not evidence
  that CodeQL is absent, and a merged repository whose deletion failed is
  named apart from a rollback (#122).
  `.github/workflows/e2e.yml` runs it nightly and on demand from the secret
  `PLINTH_E2E_TOKEN`; an absent secret is red, not a pass.
  `tests/e2e-driver.sh` holds its failure paths against a mocked `gh`.

### Fixed

- The door's admin path as a new user meets it (#125, observed in #120). The
  fine-grained-token fix is printed as two short lines, `P=<scripts dir>` and
  the call through it, so a copy split by wrapping still runs; the skills and
  the tutorial say to run it in a separate terminal window, not with `!`, and
  `with-admin-token.sh` says so itself when it has no terminal to prompt at.
  An existing target directory that is empty is accepted (a non-empty one, a
  file or an unreadable directory is still refused before anything exists),
  and the name refusal says a bare `<name>` is valid.
- `floor-check.py` counts what it could not verify. An item the run could not
  read (offline, no `--repo`, an API error, a token that does not see it) is a
  `SKIP` line, and the summary reads `-- N failed, M not verified`; exit codes
  are unchanged, so a consumer CI that treats 0 as pass keeps working. Before,
  an offline run of a valid instance ended `-- 0 failed` with the wall
  unchecked, and the skill read that as "the floor is intact" (#119). The skill
  and README § Status now say what 0 means and what the live baseline showed.
- The door renders the template with copier at one pinned version and no
  dependency published after one pinned date (both constants beside the
  template tag), with the token removed from copier's environment, and
  before the repository exists on disk. Copier runs as you, with your git
  configuration in reach, and the template is public, so nothing there needs
  the one credential that reaches every repository of the owner, and nothing
  it writes can be a hook or a config line that a later git command, run
  with the token, would execute (whatever `.git` it leaves is removed before
  `git init`).
- `tests/install-smoke.sh` removes the fresh config directory it made (about
  200 MB of pinned plugins per run) instead of leaving it under the temp
  directory; `CLAUDE_CONFIG_DIR` keeps one.

### Changed

- `scripts/make-release.sh` run 2 tags nothing without a green `e2e` run on
  the very commit it is about to tag: not the latest green run, not one on a
  later `main`, not a failed, cancelled, skipped or running one, and a query
  that fails is refused rather than read as "no run". The nightly run counts;
  so does `gh workflow run e2e.yml --ref main` once the release pull request
  has merged. `tests/make-release-guards.sh` grew from 59 to 73 cases.

## [0.5.1] - 2026-09-09

### Fixed

- **The door builds a repository whose `main` is the default branch and carries
  the wall.** It proved a token could push by pushing a throwaway
  `__push-probe` branch first; GitHub adopts the first branch pushed to an empty
  repository as its default and then refuses to delete it, so the ruleset
  (which targets `~DEFAULT_BRANCH`) went up on the probe and `main` was left
  with no rules at all. `main` is now pushed first and nothing before it — that
  push is itself the proof the token works — and the default branch is read back
  from the API before the ruleset is applied, repaired if it is not `main`, and
  the run rolls back if it cannot be. **A repository created by v0.5.0 is
  affected and does not repair itself; the release notes carry the two
  commands.**
- The floor checker states the branch it checked the wall on and warns when that
  is not `main`. It followed the default branch in silence, so it reported an
  intact wall on a repository whose `main` had no rules — the one signal an
  already-created repository has, saying the opposite of the truth. A warning,
  never a failure: `ci / floor-check` runs in every consumer's CI, and a
  repository whose default is deliberately `master` or `trunk` is not broken.
- The door no longer deletes a repository whose CI run it saw. It required the
  first pull request's run on two consecutive polls and then used that same
  counter to decide whether a run had ever appeared, so a run seen once was
  reported as never appearing and the rollback deleted the repository.

## [0.5.0] - 2026-09-08

### Added

- `scripts/make-release.sh`: one command, run twice. From an up-to-date `main`
  it bumps `plugin.json` and `marketplace.json` together and opens this file's
  next section on a `release/vX.Y.Z` branch; from the merged `main` it pushes
  the tag and creates the GitHub Release (notes on top, generated index under
  them). It refuses an empty notes file, one without the
  `tested with <template> <tag>` line naming the tag the door pins, a version
  not above the current one, and an existing tag or release.
  `tests/make-release-guards.sh` holds the guards.
- `.github/release.yml`: the generated part of the release notes grouped by
  pull-request type label.
- `marketplace.json` carries the marketplace version, equal to the plugin's;
  `tests/marketplace-manifest.sh` fails when they differ.

- Plugin and marketplace manifests; the default plugin set as dependencies
  (`mattpocock-skills`, `frontend-design`, `last30days`, `ponytail-skills`)
  and a catalog entry (`ponytail`, hooks included).
- Placeholder skills `new-project` and `floor-check`; the `arsenal` catalog skill.
- `/plinth:floor-check [owner/name]` (0.4.0): runs `scripts/floor-check.py`,
  the checker `ci / floor-check` runs, read-only, with `--sandbox` for this
  machine's Claude Code sandbox state (WARN when off). The checker reads the
  GitHub API through `gh` when it is installed, so the owner's login sees
  bypass actors. The skill relays the output whole and adds one fix line per
  FAIL or WARN.
- Optional third-party review check: reusable `pr-review.yml` (check name
  `third-party / review`; passes when an accepted reviewer account left a
  review signal on the current commit; drafts are not summoned; the verdict
  never blocks; a change to the `## Code Review Rules` section cannot be mixed
  with other changes in one pull request) and this repository's caller
  `third-party.yml`. Not in `ruleset.json`; a repository adds it with
  `scripts/upgrade-ruleset.sh`. `AGENTS.md` gains the `## Code Review Rules`
  section the reviewer reads.
- Reusable `pr-label.yml` and the caller `label.yml`: the pull request title's
  type becomes a label (not a check).
- Ruleset and security tools for existing repositories, all through
  `scripts/with-admin-token.sh`: `upgrade-ruleset.sh` (adds required checks;
  refuses names that never reported), `add-ruleset-rule.sh` (adds a rule kind;
  presets `linear-history`, `code-scanning`, `signed-commits`),
  `create-tag-ruleset.sh` (tags cannot be deleted or moved) and
  `set-security-setting.sh` (writes, then reads back). Tests for each.
- CI: `ci / tools` (actionlint with a checksum-verified binary, `bash -n`,
  `shellcheck -S warning`, zizmor over every workflow, and the tool tests).
- `/plinth:new-project [<owner>/]<name>`: preflight (tools, token kind and
  scopes, owner and membership, public only), one summary line, then create,
  render the template at the tested tag
  ([`coolbress/plinth-template@v1.0.0`](https://github.com/coolbress/plinth-template/releases/tag/v1.0.0))
  with the owner and the license, so pyproject's author and URLs and the
  LICENSE file follow the choice; the archetype and the license are both
  checked against the template's own `copier.yml` before anything is created,
  because copier refuses a value outside its choices only after the repository
  exists. Then push `main`, the labels (every kind of record and child ticket
  `docs/agents/issue-tracker.md` names; a label that cannot be created warns
  and names itself, and the run carries on, because a label is not a wall
  stone), CodeQL, the ruleset, secret scanning, Dependabot,
  Actions allowlist (`coolbress/plinth/*`, SHA pins required), squash only, and
  the first pull request, whose workflow must start; CodeQL is waited for too
  (default setup must register its workflow before the push, and if CodeQL
  still misses the pull request the summary names the re-push). After the
  repository is created, a fatal exit before setup completes attempts a
  best-effort deletion; the local clone stays, and a failed deletion prints the
  URL loudly. A label that cannot be created, and CodeQL readiness delays, warn
  and carry on.
  `scripts/with-admin-token.sh` for machines whose `gh` token is fine-grained.
  Tests: `tests/new-project-failpath.sh` (mocked `gh`, 65 cases) and
  `tests/token-prompt-not-from-stdin.sh`.
- CI: `ci / install` (real install on a clean runner) and `ci / docs`
  (markdownlint, link check, vocabulary gate, README vs tutorial).
- Dependabot for GitHub Actions, so commit-SHA pins get reviewed bumps.
- Reusable CI `python-ci.yml` with the nine required checks (`ci / pr-title`,
  `lint`, `typecheck`, `test`, `build`, `secrets`, `deps`, `diff-size`,
  `floor-check`), the `ruleset.json` the door applies, which also requires
  CodeQL through a code scanning rule rather than a check name (a name that
  never reports locks the repository silently; the rule blocks with a reason
  and on the alerts themselves; measured on plinth#5), the canary project that
  runs the workflow in this repository's own CI, and the shared floor checker
  `scripts/floor-check.py` (files, agent settings, live ruleset drift, and
  CodeQL enforced as a rule or, for older repositories, as a check name).
- This repository's own floor: `CONTRIBUTING.md`, `.gitattributes` (LF line
  endings, `uv.lock` folded in diffs) and `.claude/settings.json` (denies force
  push, `rm -rf`, `.env` reads and `gh` token reads for agent sessions).

### Changed

- The plugin version moves in a release, not in every pull request that
  touches the plugin (`AGENTS.md`).
- Issues #14 to #70 (the productisation map, its research and decision
  issues, the spec and its tickets) were moved into this repository on
  2026-09-06 with their comments. Commit messages from before that date cite
  them by their old numbers in the earlier repository; for #84 and up the new
  number is the old one minus 68, and the full table is pinned on #31.

[Unreleased]: https://github.com/coolbress/plinth/compare/v2.50.0...HEAD
[2.50.0]: https://github.com/coolbress/plinth/releases/tag/v2.50.0
[2.49.0]: https://github.com/coolbress/plinth/releases/tag/v2.49.0
[2.48.0]: https://github.com/coolbress/plinth/releases/tag/v2.48.0
[2.47.0]: https://github.com/coolbress/plinth/releases/tag/v2.47.0
[2.46.0]: https://github.com/coolbress/plinth/releases/tag/v2.46.0
[2.45.0]: https://github.com/coolbress/plinth/releases/tag/v2.45.0
[2.44.0]: https://github.com/coolbress/plinth/releases/tag/v2.44.0
[2.43.0]: https://github.com/coolbress/plinth/releases/tag/v2.43.0
[2.42.0]: https://github.com/coolbress/plinth/releases/tag/v2.42.0
[2.41.0]: https://github.com/coolbress/plinth/releases/tag/v2.41.0
[2.40.1]: https://github.com/coolbress/plinth/releases/tag/v2.40.1
[2.40.0]: https://github.com/coolbress/plinth/releases/tag/v2.40.0
[2.39.0]: https://github.com/coolbress/plinth/releases/tag/v2.39.0
[2.38.0]: https://github.com/coolbress/plinth/releases/tag/v2.38.0
[2.37.0]: https://github.com/coolbress/plinth/releases/tag/v2.37.0
[2.36.0]: https://github.com/coolbress/plinth/releases/tag/v2.36.0
[2.35.0]: https://github.com/coolbress/plinth/releases/tag/v2.35.0
[2.34.0]: https://github.com/coolbress/plinth/releases/tag/v2.34.0
[2.33.0]: https://github.com/coolbress/plinth/releases/tag/v2.33.0
[2.32.0]: https://github.com/coolbress/plinth/releases/tag/v2.32.0
[2.31.0]: https://github.com/coolbress/plinth/releases/tag/v2.31.0
[2.30.0]: https://github.com/coolbress/plinth/releases/tag/v2.30.0
[2.29.0]: https://github.com/coolbress/plinth/releases/tag/v2.29.0
[2.28.0]: https://github.com/coolbress/plinth/releases/tag/v2.28.0
[2.27.0]: https://github.com/coolbress/plinth/releases/tag/v2.27.0
[2.26.0]: https://github.com/coolbress/plinth/releases/tag/v2.26.0
[2.25.1]: https://github.com/coolbress/plinth/releases/tag/v2.25.1
[2.25.0]: https://github.com/coolbress/plinth/commit/3309912f41a6af31d9f91daf28708923377b8c4b
[2.24.1]: https://github.com/coolbress/plinth/releases/tag/v2.24.1
[2.24.0]: https://github.com/coolbress/plinth/commit/8cfdc6400a893f56d4ab9d4217ea44e3a6ee2f31
[2.23.0]: https://github.com/coolbress/plinth/releases/tag/v2.23.0
[2.22.0]: https://github.com/coolbress/plinth/releases/tag/v2.22.0
[2.21.0]: https://github.com/coolbress/plinth/releases/tag/v2.21.0
[2.20.0]: https://github.com/coolbress/plinth/releases/tag/v2.20.0
[2.19.0]: https://github.com/coolbress/plinth/releases/tag/v2.19.0
[2.18.0]: https://github.com/coolbress/plinth/releases/tag/v2.18.0
[2.17.0]: https://github.com/coolbress/plinth/releases/tag/v2.17.0
[2.16.0]: https://github.com/coolbress/plinth/releases/tag/v2.16.0
[2.15.0]: https://github.com/coolbress/plinth/releases/tag/v2.15.0
[2.14.0]: https://github.com/coolbress/plinth/releases/tag/v2.14.0
[2.13.0]: https://github.com/coolbress/plinth/releases/tag/v2.13.0
[2.12.0]: https://github.com/coolbress/plinth/releases/tag/v2.12.0
[2.11.0]: https://github.com/coolbress/plinth/releases/tag/v2.11.0
[2.10.0]: https://github.com/coolbress/plinth/releases/tag/v2.10.0
[2.9.0]: https://github.com/coolbress/plinth/releases/tag/v2.9.0
[2.8.0]: https://github.com/coolbress/plinth/releases/tag/v2.8.0
[2.7.1]: https://github.com/coolbress/plinth/releases/tag/v2.7.1
[2.7.0]: https://github.com/coolbress/plinth/releases/tag/v2.7.0
[2.6.1]: https://github.com/coolbress/plinth/releases/tag/v2.6.1
[2.6.0]: https://github.com/coolbress/plinth/releases/tag/v2.6.0
[2.5.0]: https://github.com/coolbress/plinth/releases/tag/v2.5.0
[2.4.0]: https://github.com/coolbress/plinth/releases/tag/v2.4.0
[2.3.0]: https://github.com/coolbress/plinth/releases/tag/v2.3.0
[2.2.0]: https://github.com/coolbress/plinth/releases/tag/v2.2.0
[2.1.0]: https://github.com/coolbress/plinth/releases/tag/v2.1.0
[2.0.1]: https://github.com/coolbress/plinth/releases/tag/v2.0.1
[2.0.0]: https://github.com/coolbress/plinth/releases/tag/v2.0.0
[1.23.0]: https://github.com/coolbress/plinth/releases/tag/v1.23.0
[1.22.0]: https://github.com/coolbress/plinth/releases/tag/v1.22.0
[1.21.2]: https://github.com/coolbress/plinth/releases/tag/v1.21.2
[1.21.1]: https://github.com/coolbress/plinth/releases/tag/v1.21.1
[1.21.0]: https://github.com/coolbress/plinth/releases/tag/v1.21.0
[1.20.0]: https://github.com/coolbress/plinth/releases/tag/v1.20.0
[1.19.0]: https://github.com/coolbress/plinth/releases/tag/v1.19.0
[1.18.0]: https://github.com/coolbress/plinth/releases/tag/v1.18.0
[1.17.2]: https://github.com/coolbress/plinth/releases/tag/v1.17.2
[1.17.1]: https://github.com/coolbress/plinth/releases/tag/v1.17.1
[1.17.0]: https://github.com/coolbress/plinth/releases/tag/v1.17.0
[1.16.0]: https://github.com/coolbress/plinth/releases/tag/v1.16.0
[1.15.1]: https://github.com/coolbress/plinth/releases/tag/v1.15.1
[1.15.0]: https://github.com/coolbress/plinth/releases/tag/v1.15.0
[1.14.0]: https://github.com/coolbress/plinth/releases/tag/v1.14.0
[1.13.1]: https://github.com/coolbress/plinth/releases/tag/v1.13.1
[1.13.0]: https://github.com/coolbress/plinth/releases/tag/v1.13.0
[1.12.0]: https://github.com/coolbress/plinth/releases/tag/v1.12.0
[1.11.0]: https://github.com/coolbress/plinth/releases/tag/v1.11.0
[1.10.0]: https://github.com/coolbress/plinth/releases/tag/v1.10.0
[1.9.0]: https://github.com/coolbress/plinth/releases/tag/v1.9.0
[1.8.0]: https://github.com/coolbress/plinth/releases/tag/v1.8.0
[1.7.6]: https://github.com/coolbress/plinth/releases/tag/v1.7.6
[1.7.5]: https://github.com/coolbress/plinth/releases/tag/v1.7.5
[1.7.4]: https://github.com/coolbress/plinth/releases/tag/v1.7.4
[1.7.3]: https://github.com/coolbress/plinth/releases/tag/v1.7.3
[1.7.2]: https://github.com/coolbress/plinth/releases/tag/v1.7.2
[1.7.1]: https://github.com/coolbress/plinth/releases/tag/v1.7.1
[1.7.0]: https://github.com/coolbress/plinth/releases/tag/v1.7.0
[1.6.0]: https://github.com/coolbress/plinth/releases/tag/v1.6.0
[1.5.0]: https://github.com/coolbress/plinth/releases/tag/v1.5.0
[1.4.0]: https://github.com/coolbress/plinth/releases/tag/v1.4.0
[1.3.0]: https://github.com/coolbress/plinth/releases/tag/v1.3.0
[1.2.1]: https://github.com/coolbress/plinth/releases/tag/v1.2.1
[1.2.0]: https://github.com/coolbress/plinth/releases/tag/v1.2.0
[1.1.1]: https://github.com/coolbress/plinth/releases/tag/v1.1.1
[1.1.0]: https://github.com/coolbress/plinth/releases/tag/v1.1.0
[1.0.0]: https://github.com/coolbress/plinth/releases/tag/v1.0.0
[0.5.31]: https://github.com/coolbress/plinth/releases/tag/v0.5.31
[0.5.30]: https://github.com/coolbress/plinth/releases/tag/v0.5.30
[0.5.29]: https://github.com/coolbress/plinth/releases/tag/v0.5.29
[0.5.28]: https://github.com/coolbress/plinth/releases/tag/v0.5.28
[0.5.27]: https://github.com/coolbress/plinth/releases/tag/v0.5.27
[0.5.26]: https://github.com/coolbress/plinth/releases/tag/v0.5.26
[0.5.25]: https://github.com/coolbress/plinth/releases/tag/v0.5.25
[0.5.24]: https://github.com/coolbress/plinth/releases/tag/v0.5.24
[0.5.23]: https://github.com/coolbress/plinth/releases/tag/v0.5.23
[0.5.22]: https://github.com/coolbress/plinth/releases/tag/v0.5.22
[0.5.21]: https://github.com/coolbress/plinth/releases/tag/v0.5.21
[0.5.20]: https://github.com/coolbress/plinth/releases/tag/v0.5.20
[0.5.19]: https://github.com/coolbress/plinth/releases/tag/v0.5.19
[0.5.18]: https://github.com/coolbress/plinth/releases/tag/v0.5.18
[0.5.17]: https://github.com/coolbress/plinth/releases/tag/v0.5.17
[0.5.16]: https://github.com/coolbress/plinth/releases/tag/v0.5.16
[0.5.15]: https://github.com/coolbress/plinth/releases/tag/v0.5.15
[0.5.14]: https://github.com/coolbress/plinth/releases/tag/v0.5.14
[0.5.13]: https://github.com/coolbress/plinth/releases/tag/v0.5.13
[0.5.12]: https://github.com/coolbress/plinth/releases/tag/v0.5.12
[0.5.11]: https://github.com/coolbress/plinth/releases/tag/v0.5.11
[0.5.10]: https://github.com/coolbress/plinth/releases/tag/v0.5.10
[0.5.9]: https://github.com/coolbress/plinth/releases/tag/v0.5.9
[0.5.8]: https://github.com/coolbress/plinth/releases/tag/v0.5.8
[0.5.7]: https://github.com/coolbress/plinth/releases/tag/v0.5.7
[0.5.6]: https://github.com/coolbress/plinth/releases/tag/v0.5.6
[0.5.5]: https://github.com/coolbress/plinth/releases/tag/v0.5.5
[0.5.4]: https://github.com/coolbress/plinth/releases/tag/v0.5.4
[0.5.3]: https://github.com/coolbress/plinth/releases/tag/v0.5.3
[0.5.2]: https://github.com/coolbress/plinth/releases/tag/v0.5.2
[0.5.1]: https://github.com/coolbress/plinth/releases/tag/v0.5.1
[0.5.0]: https://github.com/coolbress/plinth/releases/tag/v0.5.0
