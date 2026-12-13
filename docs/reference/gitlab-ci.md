# GitLab pipeline

plinth ships a pipeline for GitLab.com, [`gitlab/python-ci.yml`](../../gitlab/python-ci.yml),
beside the GitHub workflow `python-ci.yml`. It is the first part of a GitLab
path on GitLab.com Free ([#353](https://github.com/coolbress/plinth/issues/353)).
It has run green on a GitLab.com Free private project, on the default branch
and on a merge request ([measured](#measured-on-gitlabcom-free)).
plinth-template renders a project that includes it (`host: gitlab`, from
v1.13.0), and `/plinth:new-project <name> --host gitlab` creates one.
`/plinth:floor-check` reads a GitLab project: the checkout's files, and
through `glab` the protected branch, the merge checks, squash and
fast-forward, the labels, and this include on the default branch, judged by
this pipeline's own `floor-check` rule.

## Scope

The GitLab pipeline is supported; skills are GitHub-first. What exists for
GitLab keeps working: this pipeline, `tests/gitlab-ci-cases.sh` and the
GitLab path of `/plinth:new-project`, each still run in CI. A new check or
skill goes to GitHub first and need not reach GitLab parity until a GitLab
user is recorded ([#1137](https://github.com/coolbress/plinth/issues/1137)).

A GitLab user is recorded when an issue in this repository comes from someone
running a plinth-made project on GitLab, and that issue is linked here.
Recorded so far: none.

## Include it

A project's `.gitlab-ci.yml` includes the file from GitHub, at a full commit
SHA, and passes inputs only where it wants something other than the default:

```yaml
include:
  - remote: https://raw.githubusercontent.com/coolbress/plinth/<commit-sha>/gitlab/python-ci.yml
    integrity: sha256-<checksum>
    inputs:
      max-diff-lines: 400
```

The checksum is the file's SHA-256 in base64:

```sh
curl -fsSL https://raw.githubusercontent.com/coolbress/plinth/<commit-sha>/gitlab/python-ci.yml \
  | openssl dgst -sha256 -binary | openssl base64 -A
```

The file defines its own `workflow:` rules (merge request pipelines, and the
default branch after a merge) and puts every job in the `test` stage. A
project that defines its own `workflow:` replaces those rules and has to keep
merge request pipelines: on a branch pipeline for a commit an open merge
request carries, `pr-title`, `deps`, `diff-size` and `test`'s changed lines
fail rather than read it as not a merge request. A project that lists
`stages:` keeps `test` among them.

## What the commit SHA and the checksum hold

| | Holds | Does not hold |
| --- | --- | --- |
| The commit SHA in the URL | GitHub serves the same bytes for a commit SHA for as long as it serves them at all: nobody can change the file behind that URL by pushing to plinth | The fetch still depends on GitHub being reachable when the pipeline is created. Without a checksum, nothing on GitLab's side checks the bytes it received |
| `include:integrity` | GitLab compares the fetched file with the checksum before the pipeline starts and fails the pipeline, with no job, when they differ: ``Remote file `…` failed integrity check!``. GitLab.com Free does this (measured below). The keyword arrived in GitLab 17.9 | It is one more value to change with every raise of the commit SHA, and nothing raises it for you: a checksum left behind fails every pipeline until it is corrected |

## The wall on GitLab Free

These are project settings. `/plinth:new-project <name> --host gitlab`
sets them, reads each back, and rolls the project back if one does not hold
(where the login can delete it: a group Maintainer cannot, so the project
stays for an Owner to delete or finish);
on a project made another way they are set by hand:

- The default branch is protected: no force push, changes through merge
  requests only, Maintainers merge.
- The merge check "Pipelines must succeed" is on, and "Skipped pipelines are
  considered successful" is off.
- Squash is required and the merge method is fast-forward, so the default
  branch gains one commit per merge request.
- A merged request's source branch is deleted
  (`remove_source_branch_after_merge`, #1232).

What it cannot hold: GitLab Free has no required checks by name. The merge
check takes the pipeline as a whole, and the pipeline is built from the merge
request's own `.gitlab-ci.yml`. A merge request that removes a job, or the
include, runs without it and still merges when what is left passes. Nothing
inside that merge request's pipeline can see this, `floor-check` included:
only a read from outside the merge request, after the merge, can. Holding
it before the merge takes GitLab Ultimate's pipeline execution policies.

## Jobs

The jobs have `python-ci.yml`'s names and run its checks with the same pinned
tools. `tests/gitlab-ci-cases.sh` keeps the names, the inputs, the tool
pins, the commit types, the coverage requirements, the changed-lines judge
and the diff-size functions the two files share equal, and runs `pr-title`,
`deps`, `floor-check`, `diff-size` and `test` on fixtures, and the other four
failing, with their tools stubbed. GitLab does not enforce the names; this page
and that test keep them. Each job writes its verdict lines (the forms in
[required checks](required-checks.md#what-a-jobs-summary-says)) at the end of
its log under `Verdict`: GitLab has no job summary and no annotations, so a
`not yet confirmed` line appears in the log only. A failed job's log ends with
`failed:`, `next:` and `more:`, as [on GitHub](required-checks.md#when-a-check-fails):
the first `fail:` line, one action, and a link to that job's section of the
required checks. The link is at the plinth commit the project's include line
pins, read from `CI_CONFIG_PATH`; when no such line can be read there, it is
at `main` and says so. A tool download from github.com that fails (GitHub
refuses anonymous downloads at times) ends the job the same way, its next
step a re-run of the pipeline.

| Job | Differs from GitHub |
| --- | --- |
| `lint` | No zizmor: it audits GitHub Actions only, and nothing here audits `.gitlab-ci.yml`. A `not yet confirmed` line says so on every run |
| `typecheck` | Nothing |
| `test` | The changed lines are judged against the merge request's merge base (`CI_MERGE_REQUEST_DIFF_BASE_SHA`); GitLab checks out the merge request's head, not a merge commit. pytest writes a JUnit report (`plinth-junit/`, through `PYTEST_ADDOPTS`, one file per Python version), which the job uploads as `artifacts:reports:junit` on every run, failed ones included. Each test's classname and name carry the version it ran on (`python-3.13.tests.test_a`, `test_ok [python 3.13]`; `python-default` without `.python-version`), because GitLab keeps only the first test of a name across a job's reports. GitLab's documentation says Free shows the report in the merge request's Test summary; that is not measured here yet ([#1101](https://github.com/coolbress/plinth/issues/1101)). GitHub annotates the failed tests instead |
| `build` | Nothing |
| `secrets` | Nothing in the job. GitLab Free has no secret push protection, so this job is the only secret check, and it runs after the secret has reached GitLab |
| `deps` | osv-scanner 2.6.0 (checked against its SHA-256) instead of GitHub's dependency review. It downloads the OSV database once, scans `uv.lock` at the head and at the merge base offline against that one copy, and fails on an advisory the head has and the base does not, at `deps-fail-on-severity` or above. The severity is the advisory's highest CVSS score: critical from 9.0, high from 7.0, moderate from 4.0, low above 0; an advisory with no score counts as at or above. A scan that cannot run (the download, a tool error, a lockfile it cannot read) fails the job. Both scans use an empty configuration of plinth's, so an `osv-scanner.toml` in the project cannot ignore an advisory |
| `diff-size` | The pipeline definition is `.gitlab-ci.yml` and anything under `.gitlab/ci/`. The description is `CI_MERGE_REQUEST_DESCRIPTION`, which GitLab cuts at 2700 characters; a path named past the cut reads as not named. A listed change the description does not name is a WARN in the log, never a failure: GitLab Free has no required approvals. A comparison that could not be made is not a pass: a git call that fails, or the comparison stopping for another reason, fails the job with its own line, as on GitHub. The agent's own rules (`AGENTS.md`, `CLAUDE.md`, `.claude/settings.json`, `.claude/skills/`, `.claude/output-styles/`) are listed as on GitHub, before the pipeline definition, so a move between `.gitlab/ci/` and one of them gives the agent's reason; on GitHub such a change can need an admin's approval, here it is a WARN like the rest. The `web` input's rows are not here |
| `pr-title` | The merge request's title. A draft prefix (`Draft:`, `[Draft]`, `(Draft)`) is left out, since marking the merge request ready removes it without a new pipeline. A title ending in `(#N)` passes: GitLab's squash commit does not add the merge request's number to its title. `Revert "<title>"`, the title of a merge request's Revert, passes when `<title>` passes on its own, nested reverts included. GitLab starts no pipeline when a merge request is retitled, so a title changed after the last pipeline is never checked, and the squash commit takes it. Then the description, [below](#the-description-in-pr-title) |
| `floor-check` | Reads only the pipeline definition (`CI_CONFIG_PATH`, `.gitlab-ci.yml` by default), with PyYAML 6.0.3 installed by hash, so it reads YAML as GitLab does (a duplicate key's last value, GitLab's tags as data); a definition that is not YAML, or a PyYAML that does not install, fails. An inputs header (`spec:`, `---`, then the configuration) is read as GitLab lays it out. A URL that names plinth in any other form than the pinned raw URL (a query, a fragment, another host) fails. It reads the top-level `include:` only, so include this file from the root definition, not from a nested local file. It fails unless every include of this file there is at a full commit SHA, and passes the checksum only when each of those includes names one; otherwise that the fetched bytes are not checked is a `not yet confirmed` line. The protected branch, the merge checks, this include on the default branch after the merge, and the rest of the floor are `not yet confirmed` lines on every run, left to `/plinth:floor-check`, never passes |

### The description in `pr-title`

GitLab closes an issue when a merge request whose title, description or
commit messages have a closing keyword before the issue merges into the
default branch, in a sentence as much as on a line of its own
(`MergeRequest#closes_issues` reads all three). `pr-title` reads all three
and fails when a closing keyword stands before an issue that the
description's closing line (`Closes #N` in a paragraph of its own,
directly above the attribution) does not name, and quotes the title, the
description's line, or the commit and its line to reword. It decides as
`ci / pr-title` does on GitHub, with these differences:

- GitLab's own list of the issues a merge closes
  (`GET /projects/:id/merge_requests/:iid/closes_issues`) answers 404 to
  the job token (`CI_JOB_TOKEN`), measured below. So the job applies
  GitLab's default closing pattern as GitLab's `ClosingIssueExtractor`
  does: the keywords `close`, `fix`, `resolve` and `implement` in every
  form GitLab lists, an optional colon, then a chain of references, each
  any http(s) link (up to 300 characters, not ending in `?!.,:`) or `#N`,
  `project#N`, `group/project#N`, `GL-N`, `[issue:N]` or
  `[issue:group/project/N]`; the issues are then taken out of the matched
  text. So `Closes <a merge request URL> and #7` closes #7, and the job
  fails it, while a link that is not an issue, incident or work item URL
  closes nothing, its `#3` anchor included. A closing line may give each
  issue its own keyword (`Closes #65, fixes #66`).
- What it cannot see is a `not yet confirmed` line on every run that does
  not fail, never a pass: a project's or instance's own closing pattern,
  and a squash or merge commit message template of the project's own.
  GitLab's default templates add no issue the merge request does not
  already close.
- A project that turned off "Auto-close referenced issues on default
  branch", or changed the pattern, can see a fail for an issue GitLab
  would not close. Rewording passes either way.

The commit messages are the merge request's commits, from
`CI_MERGE_REQUEST_DIFF_BASE_SHA` to the branch's head (`CI_COMMIT_SHA`, or
`CI_MERGE_REQUEST_SOURCE_BRANCH_SHA` in a merged results pipeline), read
with `git log`; the job clones the whole history for it. GitLab left
`CI_MERGE_REQUEST_DIFF_BASE_SHA` empty for a merge request whose commits
change no file (measured below); the job then reads the commits not on the
target branch, fetched from the project. In a fork's pipeline that branch
is the fork's, which is not measured. Commits that cannot be listed fail.
A commit message is reworded with `git commit --amend` or `git rebase -i`
and a forced push, which runs a new pipeline.

The description is read whole: `CI_MERGE_REQUEST_DESCRIPTION` when GitLab
did not cut it, and the merge request API with the job token when it did
(at 2700 characters), asking the merge request's own project: a fork's
pipeline runs in the fork. Whether a fork's job token may read the merge
request there is not measured. A description that cannot be read fails.

GitLab starts no pipeline when a description is edited, as for a retitle.
An edited description is checked on the next pipeline only: after
rewording, run a new pipeline for the merge request, or push a commit.
Until then the merge request shows the last pipeline's result, and a
pipeline that passed before the edit lets it merge with the new text.

The description's two fields are read as `ci / pr-title` reads them on GitHub (#810):
a `What I checked myself` section and a `Review:` line. Each one missing, empty or
bare ("done", `Skipped:` or `none` with no reason) is a `not yet confirmed` line in
the verdict, saying how to fill it or skip it with a reason; neither fails the job.
The definitions are `scripts/description-fields.py`'s text.

A bare `#N` above the project's highest issue number, or a bare `!N` above
its highest merge request number, is a `not yet confirmed` line too, one for
each reference, naming it and the `group/project#N` or `group/project!N`
form a reference to another project's is written in (#826). Issues and merge
requests are numbered apart, so each is compared with its own highest. A
reference with a path before it, one inside a code span, a fenced block, an
HTML comment or a link, and a number the project has are never named; it
never fails the job. The highest numbers are read with the job token from the
merge request's project (`GET /projects/:id/issues` and `/merge_requests`,
newest first); whether GitLab lets the job token list them is not measured,
and when it does not, the log says which could not be read and why, and
nothing is named for that kind. A confidential issue the token cannot see
lowers the highest issue number it reads.

A home path in the title, the description or a commit message is not read
here: [`ci / pr-title` fails one on GitHub](required-checks.md#a-home-path-in-a-pull-request)
(#1396), and a new check reaches GitLab when a GitLab user is recorded
([Scope](#scope)).

## Inputs

`working-directory`, `max-diff-lines`, `deps-fail-on-severity`,
`diff-size-exclude`, `extra-python-versions` and `test-timeout-minutes`,
with `python-ci.yml`'s meanings and defaults. `test-timeout-minutes` is the
`test` job's `timeout:`. Before raising it, measure what takes the time:
`uv run pytest --durations=20` lists the slowest tests, and when a few take
most of it, make them faster; raise it when none stands out and the time moves
between runs of the same commit, which comes from the runner. For 0 or less GitLab's duration parser returns no
duration (read in its source, not run on GitLab.com), so GitLab's own
message about the job's timeout comes before the script that names the
input. A runner whose own limit is shorter stops the job first. `floor-check-required-checks` has no GitLab
counterpart: there are no required checks to list.

## Measured on GitLab.com Free

On 2026-10-13, on a private project in a personal namespace on the Free plan,
with plinth's `canary/` project and this file included at commit `2c968ba`
with its checksum:

| Run | Result |
| --- | --- |
| The default branch's first push | All nine jobs passed; the not-a-merge-request jobs said `does not apply` |
| A merge request changing two lines with a test | All nine jobs passed: `diff size, 10 lines`, `all 2 changed lines ran`, no added dependency version with an advisory, the title passed. The merge request could merge |
| A merge request with a wrong checksum | The pipeline failed with no job (`failed integrity check`), and the merge request could not merge (`ci_must_pass`) |
| Compute minutes | GitLab counted 8 minutes for the two green pipelines (500 seconds on `saas-linux-small-amd64`), about 4 per pipeline: the nine jobs run 23 to 34 seconds each, most of it pulling the image and installing tools. At GitLab.com Free's 400 minutes a month per top-level namespace, that is about 100 pipelines a month |

On 2026-11-03 (UTC), on another private project in a personal namespace on the
Free plan, with this file's `pr-title` included as a local file and the
other jobs turned off ([#782](https://github.com/coolbress/plinth/issues/782)):

| Run | Result |
| --- | --- |
| The job token on GitLab's API, from a merge request pipeline | `GET .../merge_requests/:iid/closes_issues` answered 404, `GET .../merge_requests/:iid` answered 200 with the whole description, and GraphQL answered 401 |
| A description with "the two fixes #1 decided" in a sentence | `pr-title` failed, naming #1 and quoting the line. GitLab's own list, read with a maintainer's token, also held #1 |
| The description edited to a closing line only, `Closes #1` | No pipeline started in the 90 seconds after the edit. A pipeline run by hand passed, with the description's `not yet confirmed` line |
| The description edited to `Part of #1` and a reworded sentence | A pipeline run by hand passed, with the same line |
| A 3162-character description whose "fixes #2" stands past the 2700-character cut | `pr-title` failed, naming #2: the description was read whole through the API |
| A commit message on the merge request's branch with "fixes #2", and a description with no closing keyword | GitLab's list held #2, and a squash merge closed #2. The job then read the description only; since [#800](https://github.com/coolbress/plinth/issues/800) it reads the commit messages too |

On 2026-11-04 (UTC), on test projects of the same kind, each deleted after
its run, with this file's `pr-title` included as a local file
([#800](https://github.com/coolbress/plinth/issues/800)):

| Run | Result |
| --- | --- |
| A merge request with a file change, a description with no closing keyword, and a commit message "Fixes #2" | GitLab's own list held #2. `pr-title` failed, naming #2 and quoting the commit and its line |
| A merge request of one empty commit, whose description says "closes" before the first merge request's URL, then "and #3" | GitLab's own list held #3. `pr-title` failed, naming #3 and quoting the line |
| `CI_MERGE_REQUEST_DIFF_BASE_SHA` in those pipelines | Set for the merge request with a file change. Empty, with `CI_MERGE_REQUEST_DIFF_ID`, for merge requests of empty commits only, on the pipeline GitLab started and on one run by hand; the job read the commits not on `main` instead, which `git fetch origin main` fetched |
