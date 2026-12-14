# Contributing

Changes land through pull requests only. `main` is protected by a ruleset
that requires the checks below; nobody pushes to it directly, the owner included.
The ruleset stops the everyday agent, not the administrator: the owner, or
anyone holding administration, can change it, which is why the agent never
holds administration (`AGENTS.md`).

## Run the checks

```bash
uv sync --locked
uv run ruff check . && uv run ruff format --check .
uv run mypy .
uv run pytest
uv build
```

CI runs each of these as a separate check (`ci / lint`, `ci / typecheck`,
`ci / test`, `ci / build`) and adds a secret scan, a dependency review, a
diff-size limit, a title check, a floor check and CodeQL. The list of
required checks is the repository's ruleset, not this file. Warnings are errors
in pytest (`filterwarnings = ["error"]`); a third-party warning that blocks gets
one narrow ignore in `pyproject.toml`, with its reason.

## Land a change

1. For anything bigger than a typo, open an issue first, with acceptance criteria
   a check or a reviewer can confirm. A typo goes straight to a pull request.
   Choose the path by what goes wrong if it is wrong: settled and easy to undo,
   write the ticket directly; crossing several parts (money, dates, identity,
   data migrations, public records) or able to leave data wrong, `/grilling`
   first, always. The rest, and tickets written from decisions already
   recorded: [issue-tracker.md](docs/agents/issue-tracker.md#choose-the-path).
2. Branch from `origin/main`, always naming the base. Unless the checkout is
   yours alone — no command tells you whether another session is in it — make
   the branch in its own worktree: `git fetch origin`, then
   `git worktree add --no-track -b <type>/<slug> .claude/worktrees/<slug> origin/main`.
   In a checkout that is yours alone, `git switch -c <type>/<slug> --no-track
   origin/main` does the same in place. Without the base either command starts
   the branch at whatever `HEAD` is, which carries another task's commits into
   yours. `--no-track` leaves the branch with no upstream: tracking
   `origin/main`, a bare `git push` refuses and the fix git prints first is
   `git push origin HEAD:main` — a push to `main`, not to your branch.
3. Commit. A commit made with AI carries the trailer `Assisted-by: <agent>:<model>`
   (the Linux kernel's form, e.g. `Assisted-by: Claude:claude-opus-5-5`), one
   line for each model the work used. `Assisted-by` is the only line that
   marks AI: remove a tool's default `Co-Authored-By` for the AI and its
   generated-with line. A person who co-wrote the change keeps their
   `Co-authored-by`.
4. Open a pull request. Its title is `type(scope): summary`, checked by
   `ci / pr-title`; the eleven types are `feat` `fix` `docs` `style` `refactor`
   `perf` `test` `build` `ci` `chore` `revert`. Do not invent a type; extra
   meaning goes in the scope (`docs(research):`, `fix(security):`).
5. The description becomes the body of the squash commit, so write it as one,
   in this shape:

   ```text
   ## What and why

   The problem, what actually changed, the result, and why this approach.

   ## What I checked myself

   What you ran, opened or read before saying "merge", and what you saw,
   or Skipped: <reason>

   ## How it was verified

   What was run and what it showed, and follow-ups.
   Not verified: what was not checked, or nothing

   Review: which review ran (fresh-context, third-party, same-session, none)

   Closes #N

   Assisted-by: <agent>:<model>
   ```

   Under What I checked myself goes what you ran, opened or read yourself
   before saying "merge", and what you saw: a command's output, a page, a
   number. A pasted output keeps home paths out: `~/...`, or the condition it
   shows. Or `Skipped: <reason>` when you did not check. Left empty, or "done"
   alone, `ci / pr-title` warns; it does not fail. A test named
   under How it was verified shows the criterion was exercised, not that it
   is proved.

   The not-verified line is always there, as `Not verified: nothing` when that
   is true: a small fix or a docs-only change drops it most often. When a
   ticket is split across several pull requests, each one says which
   criteria it meets and which it leaves to a later one, and the one that
   closes the issue lists every criterion with the pull request that met it.

   The issue link goes after the verification section, directly above the
   attribution. `Closes #N` only when the pull request completes that issue;
   partial work links with `Part of #N`, related work with `Related to #N`.
   Any reference to another repository's issue or pull request, anywhere in
   the description: `owner/repo#N`. `Closes` drives GitHub's auto-close, so
   the wrong verb closes an unfinished issue. So does a close, fix or resolve word (in any form) before `#N`
   anywhere in the description, a sentence included: "the two fixes #N
   decided" closes #N. Word such a sentence another way. With no issue to link, omit the line. A person's trailers
   (`Co-authored-by`, `Signed-off-by`) stay, in one contiguous block at the end
   with `Assisted-by`; a tool's default AI lines do not (step 3).

   This is your repository's convention, not a rule imposed from outside — if
   your team settles on a different shape, change this file and the templates
   together. Check the template that actually applies before you write: a local
   `.github/PULL_REQUEST_TEMPLATE.md`, or your owner account's `.github`
   defaults when there is none. `gh pr create --body`/`--body-file` bypasses it,
   so read it yourself. Delete its comment lines — GitHub keeps HTML comments in
   the squash message.
6. Before merging, read the description against the final diff: what changed
   and why, what was verified and what was not, as of the last commit. A
   review fix that changed the scope changes the description too, because
   the description is what lands on `main`.

   Say what was actually run, and name what was not. A review run in the same
   session that wrote the change is not an independent review; do not
   describe it as one. When you change
   behaviour, verify the boundaries and partial failures of the inputs and
   states it touches, record which paths you exercised and which you did not,
   and do not widen the result of a few cases into a guarantee about all of
   them. Put user-facing explanation and history where it belongs — `README.md`,
   `CHANGELOG.md`, or the page that covers it; not every change needs a README
   edit.
7. Merge when every required check is green, on the word of the person the
   change is for: an agent merges only on their word for that pull request.
   Squash is the only merge method; the commit is the pull request title and
   description, and the branch is deleted on merge. The description is the commit only when the merge passes
   it: without a body, GitHub's default squash message is the description
   hard-wrapped at 72 columns, and `gh pr merge --squash` takes that default.

   ```bash
   body="$(gh pr view <n> --json body --jq .body)" &&
     gh pr merge <n> --squash --match-head-commit <sha> --body "$body"
   ```

   The `&&` stops the merge when the read fails, rather than merging with an
   empty body, and no file is left in the checkout to be committed later.
   `--match-head-commit` names the head the description was read against: a
   commit pushed after it stops the merge. It pins the commits only; the
   description is read when the command runs, so finish editing it first.

   When several pull requests are open, only the session the person names,
   or the person, merges them, one at a time. Read the next one's head
   (`gh pr view <n> --json headRefOid --jq .headRefOid`) and whether it is
   behind `main` (`gh pr view <n> --json mergeStateStatus --jq
   .mergeStateStatus`, read again while it says `UNKNOWN`). Only when it says
   `BEHIND`, bring only that one up to date (`gh pr update-branch <n>`) and
   read its head again until it differs from the head before the update (the
   command can return before the new head shows). Otherwise it is current:
   `gh pr update-branch` would answer that it is already up to date and the
   head would not move, so go on with the head you read. Then wait for its
   required checks, merge it with the command above and `--match-head-commit`
   on that head, and take the next. Each merge leaves every other pull request behind `main`, so
   bringing them all up to date after each merge costs about N(N-1)/2 CI runs
   instead of N. A session not told to merge leaves its own pull request
   behind. Leave the description alone while waiting: `ci.yml` runs on
   `pull_request: edited`, so an edit starts the whole workflow again and
   cancels the run in progress, `ci / test` included, and `label.yml` runs
   on it too.
8. After a merge, the change's worktree (step 2) and local branch stay. plinth's
   `scripts/clean-worktrees.sh` removes them, the way `/plinth:guide`'s
   between-pieces-of-work row says: it first lists what it would remove and
   keeps, as a plan. The list removes nothing, but may fetch a merged
   pull request's last head from its own ref (objects only: no ref, no
   `FETCH_HEAD`, no working tree) once the installed plinth carries that
   change. It removes only what that plan listed, on the person's word, and keeps a worktree with work in it (a
   change, an untracked file, a commit after the pull request, an ignored
   file other than a cache such as `.venv/` unless the person read its name).

## Review findings

The default review is a fresh-context review, before the description is
written: a new subagent (not a fork of this session) or a new session, given
only the diff (`git diff origin/main...HEAD`), the issue's acceptance criteria
and `AGENTS.md`'s Code Review Rules, never this conversation; its findings go
in the description as it reported them. `/implement`'s `/code-review` is
briefed and summed up by the session that wrote the change, so it is not
independent; say which review ran.

Fix what is irreversible or reaches others before merging; a recoverable
inconvenience is fixed if it is a few lines with a case, otherwise an issue;
after two fix rounds, only the irreversible class is fixed and the rest becomes
issues. Judge the class by what the diff does, not by the reviewer's severity
label: a line of guidance that could say more exposes nothing, so it is never
that class. When a finding repeats the last one's kind, rewrite once for the
whole kind. Say on the thread what was not changed and why.

## Several sessions at once

Before editing, inspect the branch, working-tree changes, worktree list and
commits ahead of the intended base: `git fetch origin`, then `git status -sb`,
`git worktree list`, `git log --oneline origin/main..HEAD`. Identify what
belongs to this task. Those show the state of the checkout, not who else is
using it: no command shows another session, so a clean checkout on `main` is
not proof that it is yours alone. When it is not, or when it holds unrelated or
unexplained work, leave it untouched and work in a uniquely named worktree
branched from an explicitly verified base (step 2). Never switch, reset, rebase
or stash another task's checkout.

When several pull requests are open, only the session the person names, or the
person, merges them, one at a time as step 7 says, and that session does not
edit a description while it waits. A session not told to merge does not bring
its own pull request up to date, even when it is behind.

## Two people

When the project has a second person, two more rules hold:

- A pull request merges only after the other person approves it.
- The person who asked the agent for a change does not approve the agent
  account's pull request for it: the approval is there so that someone who
  did not ask for the change reads it. The agent never approves one.

## Coming back

Coming back to the project, the person types `/plinth:guide`: it reads the
project and names the one command to type next. The agent reads the
issues, their unticked acceptance criteria, the open pull requests and the
recent commits, as `AGENTS.md` says.

## Along the way

- An improvement found during a change becomes a new issue, not part of the
  change.
- An incident that lost data, needed a revert or reached users gets a short
  blameless note in its issue's `## Outcome`: what happened, why, and what
  changes so it does not happen again, about the system, not a person
  (the conditions follow the
  [Google SRE book, ch. 15](https://sre.google/sre-book/postmortem-culture/)).
- On a public repository, a log, a screenshot or an issue attachment holding
  real data publishes it: cut it to what shows the problem, or use made-up
  values. `.gitignore` leaves out `*.log`, CSV files outside `tests/` and
  `src/`, and screenshots at the top level under their usual English names;
  anything else is yours to check before committing.
- Notebooks are committed with their outputs, which can carry data rows,
  paths and printed tokens, so clear outputs before committing (Jupyter's
  "Clear All Outputs"; an optional tool such as nbstripout does it on every
  commit, and is not installed).

## Pull request size

Aim at 200 changed lines and stay under 400; `ci / diff-size` blocks above.
The cap's basis is small, revertable changes whose description says one thing.
The largest published code-review case study (Cisco, one team) recommends 200
to 400 lines per review sitting; that is a pace for the reviewer, not a limit
on a change. To get under the cap, split the change; do not shorten docs,
docstrings or tests to fit. Documentation and lockfiles are not counted. A bigger change is split into
pull requests that land one after another, each branched from `main` after the
one before it is merged. A stack, each branched from the one below, costs
more under squash merges: the lower one lands as one new commit, so the upper
one needs `main` merged in, and when the lower one changed after the upper one
branched, a local merge of `origin/main` to resolve the conflict and a normal
push.

## Tests

- Acceptance criteria live in the issue, as lines a check or a reviewer can
  confirm; a pull request names, for each one it meets, the test that checks it,
  or why none does. When the issue has "What should happen" and "Not sure yet"
  fields, read both first: ask the person about each "Not sure yet" item before
  writing code, and say in the pull request which "When … then …" line each
  test covers.
- A change in behaviour or a bug fix comes with the test that catches it (for a bug, the one
  that reproduces it before the fix), in the same pull request; a documentation, configuration or refactoring change that
  keeps behaviour does not need one, say so in the description. Any other
  change without one says in the description why not.
- Writing the failing test first is encouraged, not enforced.
- A new behaviour has a test that actually runs it. The measure is not coverage
  but whether the test would fail if the behaviour broke.
- Parsers, serializers and round-trip code, where a round trip or an invariant
  can be stated, are worth a property-based test with Hypothesis besides their
  example tests: a property states the behaviour expected, where an example
  only shows the behaviour the code has now. Hypothesis is not a default
  dependency: it joins the `dev` group in `pyproject.toml` the first time one
  is written.
- Tests never call a paid outside service (an AI model's API, a paid data
  source, a messaging platform): they use a fake, and CI needs no key for it.
  A test that calls one costs money on every run, fails wherever the key is
  missing, and puts a key into CI.
- Simplify within the agreed behaviour, the required checks and `AGENTS.md`'s
  rules; the checks a ticket agreed on are not negotiable.
