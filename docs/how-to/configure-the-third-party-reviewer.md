# Configure the third-party reviewer

Add a review signal from a reviewer other than the author's own agent session
to the checks on a repository, and optionally to its wall.

The check is `third-party / review`. It passes when the Codex code reviewer
(`chatgpt-codex-connector[bot]`) has left a review, a review comment, a
completion comment, or a `Completed` row in its summary comment's table, on
the pull request's current commit. The row is there because a review started
by a push that found nothing has left only that (measured on #190, 2026-09-18:
the check waited the full window on a commit the reviewer had looked at, #191);
a `Running` row does not count. A review counts unless its body begins with a
could-not-review notice the check knows. It knows one, Copilot's `Copilot was
unable to review this pull request`, which Copilot submits as a review on the
current commit when the person who asked for the review has reached their
quota (measured on two public pull requests, 2026-09-19, #204); the check's
log names such a review and says why it was not counted. The row names its
commit in seven characters and the completion comment in ten, which a later
head can be made to share, so
each counts only when its time (the row's completion, the comment's
`created_at`) is later than the newest push of the current head in the
repository's activity log, and the head is the one commit the branch has
pointed at, by that log, that begins with those characters; where that push
cannot be read (a fork's branch, a failed call, a log of a full page of 100
pushes) neither counts and the log says which was left out and why. A fork's
branch is not in the base repository's log (measured on two fork pull requests
of `cli/cli`, 2026-09-18), so a pull request from a fork passes on a review, a
review comment or the security review's `completed` marker, not on the
completion comment or the row: a
zero-finding review that leaves only those waits the window and fails, and a
person asks for another review or merges past an optional check (#193). That is evidence of
participation: it does not say the whole change was reviewed, that the
findings were handled, or anything about the code's quality. It never blocks
on what the reviewer said. Nor is it a barrier against people with write
access to the repository. Three of the signals are issue comments (the security
review's marker, the completion comment, the summary row), and the check does not look at
whether such a comment was edited after it was posted, or by whom, so one that
someone else edited can still count. GitHub lets people with write access edit
other people's comments (its documentation; not tried here); the pull request
page marks an edited comment and keeps its history (#196). Drafts and Dependabot's pull requests are not
summoned, nor release pull requests where that is turned on ([below](#pull-requests-it-passes-without-summoning)); any other ready pull request must
show a signal on its current head. The check posts a summons only when the
caller gives it a person's token ([below](#summoning-the-reviewer)); without one
it waits for the reviewer's own trigger.

## 1. Enable the reviewer on the repository

Turn on Codex code review for the repository in the Codex settings,
`chatgpt.com/codex/settings/code-review` (a ChatGPT subscription; no API key
and no secret in the repository). The page needs a login, so it is not linked.

## 2. Call the reusable workflow

A repository made with `/plinth:new-project --third-party-review` (the
answer yes to "is a code reviewer already connected?") has this file
already, at the commit its `ci` job calls; go on with
[step 3](#3-make-it-part-of-the-wall-optional) once it has reported.
Otherwise, add `.github/workflows/third-party.yml` to the repository:

```yaml
name: third-party
on:
  pull_request:
    types: [opened, synchronize, reopened, ready_for_review]
  pull_request_review:
    types: [submitted]
permissions:
  contents: read
  pull-requests: read
concurrency:
  group: third-party-${{ github.event.pull_request.number }}
  cancel-in-progress: false
jobs:
  third-party:
    uses: coolbress/plinth/.github/workflows/pr-review.yml@<commit-sha> # vX.Y.Z
```

Keep the job name `third-party`; the check name comes from it. To accept a
different reviewer, or wait longer than 20 minutes, pass `reviewer-logins` or
`wait-seconds` under `with:`; `ask-comment` changes the summons text, which is
posted only with a token ([below](#summoning-the-reviewer)).
`reviewer-logins` says whose signal counts; it does not check that the
reviewer is independent of the author. Codex is the only reviewer verified
end to end. Another reviewer counts when it leaves a review or a review
comment on the current commit. A review with no findings reported only as an
issue comment counts in Codex's shape alone: a completion phrase the check
knows and `Reviewed commit:` with the head's prefix, posted after the push. A
reviewer that reports one in any other shape is not recognised, so its clean
pull requests fail after the wait. Which other reviewers work, and what each
needs, is #387. The reviewer reads its instructions
from `## Code Review Rules` in the repository's `AGENTS.md`. The check fails a
pull request that changes that section together with other files, so a rule
change arrives on its own and is visible; it compares only that section and
only within one pull request, so it is not a guarantee that the instructions
cannot be weakened.

Whether the reviewer reads that section from the base branch or from the pull
request's head is not known, so assume it may read the head (#652).

### Pull requests it passes without summoning

On one kind of pull request, and on a second if you turn it on, the step that
looks for a review passes at once, posts no summons and looks for no review;
its log says which. The step before it still runs on them: one that changes
`## Code Review Rules` together with other files fails the check like any
other.

- `Dependabot pull request: not summoned`: the author is Dependabot
  (`dependabot[bot]`) and every push to its branch was Dependabot's, up to
  the current head, by the repository's activity log. The log names the
  account that pushed; a commit's author line does not count, because
  whoever writes a commit chooses it. Once anyone else has pushed to the
  branch, an "Update branch" included, it is looked at like any other, and it
  stays so if Dependabot later overwrites that push. No
  other bot is on the list: a coding agent's account is a bot too (`Copilot`,
  `cursor[bot]`, `claude[bot]`, `devin-ai-integration[bot]`), and what it opens
  is code, which is what the review is for. Renovate is not on it either; it
  has not been measured here.
- `release pull request: not summoned`, only with
  `pass-release-pull-requests: true` under `with:`. The title must be exactly
  `chore(release): vX.Y.Z`, the one `scripts/make-release.sh` writes; one that
  only resembles it (`chore(release-notes): …`, `chore(release): v2 docs
  only`) is summoned as usual. The author of a pull request chooses its title,
  so the title is not enough (#384): the diff must also be the one that
  script's run 1 writes. The changed files are exactly
  `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and
  `CHANGELOG.md`; each manifest replaces its one `"version"` line with the
  title's version, higher than the old one, so no second version line is added
  beside it and the version does not go back; `CHANGELOG.md` only adds lines, the `[Unreleased]` link
  aside. Besides those, the changelog fragments `changelog.d/<name>.md` run 1
  writes out may be removed, and only removed. A pull request under that title that also touches a script, moves a
  marketplace entry's pin or removes a changelog line is summoned, and the log
  says why; so is one whose file list cannot be read. What it does not cover
  is the release note's own text. It is off by default, and fits only a
  repository released with plinth's script. This repository turns it on, and
  requires `third-party / review` on `main` (#385).

On these the check is no evidence that anyone looked. If `third-party /
review` is one of your required checks, such a pull request meets it with no
review attached. To have one reviewed, comment the summons (`@codex review`)
on it yourself; the check still passes either way.

### Summoning the reviewer

The check does not start a review by itself. It used to comment `@codex
review` as `github-actions[bot]` whenever no review was attached; measured
on #186 (2026-09-18) that drew no review in the full wait, twice, while the same
text from a person's account started one sixteen seconds later, and of seven
reviewers read that day (Codex, Copilot, CodeRabbit, Gemini Code Assist, Qodo,
Cursor Bugbot, Claude Code) none documents honouring a bot's mention. So the
summons is posted only when the caller passes a person's token. By default no
token is passed, nothing is posted, and the check waits for the reviewer's own
trigger.

The token is a workaround for one failure: the reviewer's own trigger not
starting. On 2026-09-18 it did not start three times on this repository (#199
twice after a push, #200 once after the draft was marked ready), while a
request comment from the owner's account drew a finished review in about two
minutes (#199, #207); the vendor's tracker has the same reports open
(openai/codex#42698, openai/codex#33048). Keep the reviewer's automatic
reviews on; the summons does not replace them. A reviewer that can be requested natively, as Copilot is through a
ruleset rule or the reviewers API (#203), should be requested that way and
needs no summons from this check; the summons is for reviewers whose only
manual trigger is a comment.

```yaml
jobs:
  third-party:
    uses: coolbress/plinth/.github/workflows/pr-review.yml@<commit-sha> # vX.Y.Z
    secrets:
      summons-token: ${{ secrets.SUMMONS_TOKEN }}
```

The schedule below is in releases after v0.5.17. From v0.5.14 to v0.5.17 the
same token posted the summons at the start of the wait and again halfway
through it whenever no review was attached yet, whether or not the reviewer
had started.

The token is one person's, and that has costs. It expires and is rotated by
hand; every summons carries that person's name; the reviews it starts draw on
that person's review allowance with the vendor (manual and automatic reviews
share one usage pool, by the vendor's pricing page, read for #205); and in a
team someone has to decide whose token it is and what happens when they
leave. A bot account or a GitHub App
would be the ordinary answer and does not work here: the reviewer answers only
a person's linked account (measured on #186). A token that stops working
fails the check at once with the reason, not after the wait (#185). Make it a
fine-grained token for this one repository, with an expiry and the repository
permission "Pull requests: Read and write"; nothing else is needed. Measured
on #207, a closed pull request (#205): with "Issues: Read and write" alone the
post was refused (`Resource not accessible by personal access token`), and
with "Pull requests: Read and write" alone it went through. The same post on
an open pull request was not tried.

The token must be the repository owner's, the account connected to the
reviewer: the check reads the token's login before posting and fails at once,
with the reason, when the login cannot be read, is another person's, or the
post itself is refused. The login is compared with the repository's owner, so
this fits a repository owned by a person; in an organization's repository the
owner is the organization and no person's token matches (an input naming the
person is not built until someone needs it). A login read that fails for a
reason other than the token, a rate limit or an outage, fails the same way;
the error line carries `gh`'s own words so the two are told apart, and a
re-run fixes the second. A pull request opened from a fork gets no secrets
from GitHub, so on it the token is empty however the caller is set: nothing is
posted, the log says why, and such a pull request waits for the reviewer's own
trigger or for a person to comment the summons.

When it asks, with a token:

- Nothing is posted when the check starts. When the reviewer's own trigger
  works it shows within seconds (on #195 its summary comment came two seconds
  after the time its row gives as `Running since`), so a stall is plain long
  before the wait is over.
- A third of the way into `wait-seconds` (400 seconds at the default 1200), the
  summons goes out if no accepted reviewer has started.
- Two thirds of the way in, it goes out once more if no accepted reviewer has
  been active since the first of those points, whether or not the first
  summons was posted: a request can draw nothing and work minutes later
  (openai/codex#33048). A third of the wait is left for the review, which
  took about two minutes on #199 and #207.
- At either point, nothing goes out when the branch's activity log, read at
  that point, confirms that another commit was pushed after this head (#215).
  The reviewer reviews the pull request's current head, so a request from the
  old head's run would serve the newer commit and be counted as the old one's;
  the newer commit's own run asks for it. "Confirms" is narrow: the log was
  read and is short of a full page of 100, this head's push is in it, every
  entry has a readable time, and every push at the latest second names a
  commit, none of them this head.
  The order the log lists them in is not read. A push of this head and
  another commit in the same second, or anything unreadable, confirms
  nothing, and the two points above decide. A head pushed back after another
  commit is the newest push again, so its run asks as usual. The log is read
  once per look: a push that lands just after the read, or that the log does
  not show yet, is not seen (whether the log can trail a push has not been
  measured). The old head's run still looks for a review of the old head
  until its wait ends; ending it early is not built.
- Before each summons the check counts its earlier ones for this commit, across
  runs, by a marker hidden in each, and posts none once it counts two. A count
  it cannot read (the comments call failed) reads as none. `ask-comment` is
  the text.

"Started" is a loose test: an account in `reviewer-logins` has an issue comment
on the pull request created or updated after the newest push of the head,
whatever the comment says (Codex's summary comment is created when a review
starts, and CodeRabbit's likewise by #203). Reviews and review comments on the
head are not tested: they pass the check. Where that push cannot be read (the
call failed, the head is not in the log, the log is a full page of 100),
nothing counts as started at the first point and the summons goes out; the
second point is measured from the first, which the check's own clock gives. A
loose test is affordable because of what an extra request costs, measured
on #207 with automatic reviews on (#205): a request that lands while a review of
the head is running is folded into it, one review for two requests, and a
request after that review has completed runs a whole second review. Usually
the check has passed by then and no longer asks. Not always: when a review of
the head has completed but left no signal the check counts (the gap of #191,
or a completion comment or row left out because the push could not be read),
its comment reads as a start at the first point, nothing moves after it, and
the second point asks, which buys that second review on the token owner's
allowance. Telling the two apart would mean reading the vendor's text, which
this test does not do. The log says why at each point, for example
`reviewer active since the push (<time>): <login>, comment updated <time>:
not asking`, `this head is no longer the branch's newest push (<commit>):
not asking` or `nothing from an accepted reviewer since the first ask point
(<time>): asking (2/2)`.

Without a token nothing is posted, the job needs only `pull-requests: read`,
and the check waits for the reviewer's own trigger, which with the provider's
automatic reviews on arrives about four minutes after a push (measured
on #186). An empty secret reads as no token. A caller passes the token as
`secrets.SUMMONS_TOKEN`; with it set, the check logs
`summons-token reads as <login>`, the account the token belongs to (first
seen on #214).

Two things this does not do. It does not stop the provider's own app from
reviewing anyway: Codex starts on its own when a pull request is opened or
marked ready wherever its "Automatic reviews" toggle is on, and no setting
narrows that by author or title (seen on `chatgpt.com/codex/settings`,
2026-09-18: a repository offers `Review all PRs`, `Review team PRs` and
`Follow personal preferences`; the personal toggle, on the code review tab and
the security review tab, is the off switch). Leave that toggle on. A summons
from `github-actions[bot]` is not a substitute for it: it draws no review, as
measured on #186 above.
Another repository measured the same and moved its summons to a token
owned by the Codex-connected person (hide212131/hane#57, read 2026-09-18);
this workflow does the same only when given `summons-token`, so with the
toggle off and no token a pull request gets no review until a person comments
the summons. Do not spell the summons in a pull
request description: one that did (#184) drew a comment from the reviewer
asking for an environment. And skipping the summons skips nothing the toggle
does not already give: on the first Dependabot pull request here (#178) the
reviewer had nothing to say about the bump and one correct comment about this
repository's text next to it.

An agent never writes the summons text (the reviewer's `@` mention) in a pull
request description or comment: the reviewer reads it
as a task and answers with noise (#184, #189). Describe it instead, as "the
summons" or "a review request".

### When the verdict lands after the check gave up

The check fails when its wait ends without a signal. A review with findings
is a `pull_request_review` event, which starts the check again by itself. A
zero-finding verdict is often only an issue comment and a `+1` reaction on the
pull request (#362: both landed a minute after a 900-second wait had ended),
and neither starts a workflow, so the check stays red until someone re-runs it:
`gh run rerun <run-id> --failed`, by a person whose token can re-run jobs.

plinth's own repository does that re-run itself
(`.github/workflows/review-rerun.yml`, #363), on two triggers. The reviewer's
comment starts it at once: any comment in the repository does, and it stops
without a single API call unless an accepted reviewer wrote it on a pull
request; then it reads that pull request alone. A schedule, every 15 minutes,
reads every open pull request as a safety net. It is not the main path because
scheduled runs start hours late here: the nightly e2e, due at 03:17 UTC,
started between 5 h 19 min and 6 h 33 min late on 2026-09-26 to 2026-09-30.
Neither trigger checks out or runs the pull request's code; both run from the
default branch and read the pull request through the API. For the pull
request it reads, it takes the newest run of `third-party.yml` on the head; when
that run failed and an accepted reviewer has left a review, a review comment
or an issue comment (created or edited) since it ended, it re-runs the failed job
with the workflow's own token (`actions: write` on that job only). The re-run
decides, by the rules above; the workflow only asks again. It asks once per
new signal, since a re-run that fails again needs a signal newer than its own
end, and never past the third attempt, manual re-runs included. A reviewer
that never starts leaves nothing to find, so that pull request ends as
before: a failed check and a person's decision. A reaction alone asks for
nothing: the check does not count it, since it names no commit, so a re-run
would only fail again and spend an attempt; the log says `only a reaction
since`. On #359 and #362 a completion comment arrived with the `+1`, and that
comment is what asks. Any failure of the newest run is
re-run, a failed instruction check included, which then fails again; three
attempts bound both. The decision is
`scripts/review-rerun.py` and the step `scripts/review-rerun.sh`; each run's log has one line per open pull
request it read saying what it re-ran or why not. When the comment and the
schedule both re-run the same failed run, the second is refused and its log
says the run is already running again. It is not offered to calling
repositories yet: that is decided once it has run here.

## What to do with the findings

The check turns green when the reviewer has posted, whatever it found. The
findings still have to be handled, in the pull request, before merging:

| The reviewer said | Do |
| --- | --- |
| A defect you can reproduce or confirm from the code | Fix it, add or run the check that would have caught it, push |
| A false positive, or something that does not apply here | Reply on the thread with the reason, pointing at the code or the requirement |
| An important risk you cannot judge | Leave it open and say so in the pull request; ask for another look (`/security-review`, a second reviewer) rather than merging past it |

An agent handling the findings does the same, and does not close the matter
by asking "merge anyway?": the person merging should see what was found, what
was fixed, and what is still open.

Read the inline comments, not only the summary comment. The summary's
wording does not cover them: on #174 the summary read "Didn't find any major
issues" while the same review had left one inline P2 (a step order in `ci /
tools`), and the pull request was merged with it unanswered; the P2 was right
and became #175. Once the check has decided, its log and its job summary list
the accepted reviewer's inline comments on the reviewed head with their URLs,
or say `no inline comments on this head`; when the comments could not be
fetched at all it says `inline comments: could not be read` instead of zero,
and the live query below is the list. That list is what the check saw
when it decided; a review that finishes later (the security review has taken
over 30 minutes) is not on it. The live list, filtered the same way, with
`<login>` one of the caller's `reviewer-logins` (the default is
`chatgpt-codex-connector[bot]`; with several logins, one call per login):

```bash
gh api repos/<owner>/<repo>/pulls/<n>/comments --paginate \
  --jq '.[] | select(.user.login == "<login>" and .original_commit_id == "<head sha>") | .html_url'
```

Without the filter the endpoint returns every review comment on the pull
request, every head and every author. The pull request description then says
what happened to each one: fixed, answered with the reason, or moved to an
issue. On #180 the summary comment still read `running` when the inline
comment was already there.

## When the reviewer does not come

Where `third-party / review` is required, a pull request the check does not
exempt and with no accepted review on its head does not merge, from the web
interface or from `gh pr merge` alike. The exemptions pass with no review:
a draft, a pull request only Dependabot pushed to, and, where the caller turned
it on, a release pull request whose diff is a release's
([above](#pull-requests-it-passes-without-summoning)); none of this section
applies to them. Two things close most gaps on their own, and neither is there
by default: the summons needs a `summons-token`, and the re-run of a late
verdict is `review-rerun.yml`, which plinth runs on its own repository only.
Without them, or when they do not help:

1. Read the check's log: it says whether the summons was posted and why not.
   A post that fails is tried once more after ten seconds, and each failure
   prints `gh`'s own error. When both tries fail, the error says what is known.
   A refusal from GitHub names the token's access and its "Pull requests:
   Read and write" permission: fix the secret, then re-run. A refusal is a 403
   or 404, which `gh pr comment` prints as `Resource not accessible` (measured
   on #207) or `Could not resolve to a` (not measured). Any other failure says
   the summons could not be posted: re-run the job before changing the secret.
   On #673 a dropped connection failed this way, and a re-run with the same
   secret posted it (#674).
2. Comment the summons yourself, from the account connected to the reviewer
   (on a repository a person owns, usually the owner's). When
   the verdict arrives only as a comment, re-run the check from its page.
3. If the reviewer stays silent (an outage, or its usage limit), the pull
   request waits. When Codex answered with its usage-limit notice
   (`You have reached your Codex usage limits`) after the push and before
   any newer commit was pushed, the check still waits the full window, then
   fails naming the notice as the known cause: its first line, who posted it
   and when, and the next step. Otherwise the log names
   the limit only as a possible cause. Nothing re-runs by itself after the
   limit is lifted: raise or reset it in Codex's settings, then re-run the
   failed job, which needs a token with Actions: write. With `summons-token`
   the re-run may post its summons, but no commit gets more than two: after
   two, comment the summons yourself (step 2) before re-running. An admin can
   take `third-party / review` out of the ruleset in Settings and add it back
   afterwards with `scripts/upgrade-ruleset.sh`; say so on the pull request.
   Never merge with `--admin`: it bypasses every other rule as well.
4. If the error says the reviewer acknowledged the commit and attached no
   review within the wait (the log's line above it reads
   `acknowledged, not finished`), the reviewer took the
   request and did not finish within the wait: its eyes reaction is on the
   summons or on the pull request, or its summary comment says it is running
   on this commit. On #712, #717 and plinth-template#136 the eyes came within
   seconds and no review followed in the full wait (#719). The log gives the
   time of the request, the time of the acknowledgement and how long ago that
   was. The check still fails; next, in this order:
   1. Wait a few minutes, then re-run this job once. Where `review-rerun.yml`
      runs (plinth's own repository), a verdict that lands later re-runs it by
      itself.
   2. Still not finished: open the reviewer's own task page,
      `https://chatgpt.com/codex`, and check what is left of its usage limit in
      Codex's settings.
   3. If this commit already had two summonses, comment the summons on the pull
      request yourself, then re-run this job.

   When nothing acknowledged the request, the error stays
   `No third-party review is attached to commit <sha>`, and steps 1 to 3 of
   this section apply.

## When to stop

Before opening a pull request that carries text (a description, a how-to, a
changelog entry), read every sentence that claims more than the diff does (a
cost called measured, every entry said to meet a rule) and narrow it. On
plinth#484 the first three review rounds corrected such sentences: the budget
below bounds the rounds, this removes their cause.

A model reviewer samples; it does not enumerate. Every fix is new surface, and
a new head is a new review, so "until it finds nothing" is not a stopping
rule. On one release script here it took seven rounds and thirteen findings,
and the last four came from the fixes themselves. Stop by the consequence of
what is left, not by the reviewer's severity label:

| What is left | Do |
| --- | --- |
| Irreversible, or reaches other people: a wrong tag or release, `main` polluted, a check name consumers require, a security hole | Fix before merging, whatever round it is |
| Recoverable locally with one command (a leftover branch, a retry that fails) | Fix if it is a few lines and one test case; otherwise open an issue and merge |
| Only the maintainer can cause it, or hypothetical, and the consequence is not in the first row | Reply with the reason; no change |

The first row wins whenever it applies: who can trigger a defect is independent
of how far its consequence reaches. An important risk that cannot be judged
yet is in no row: it stays open until another look classifies it, as the table
above says, and the budget below does not merge past it. Judge the row by
what the diff does, not by the reviewer's P1: a how-to line that could say
more exposes nothing, so it is never the first row (#420 ran six rounds on
one). When a finding repeats the last one's kind, rewrite once for the whole
kind; later findings of that kind are answered, unless they are in the first
row. A first-row finding that repeats its kind has its own rule,
[below](#a-first-row-finding-that-repeats-its-kind).

Budget: after the first review, two rounds of fixes. From the third round on,
fix only the first row; the second row becomes an issue, answered on the
thread with the link; the third row still gets its reply and nothing else; and
the pull request merges. Say on the thread what was not changed and why, so
the next reader does not reopen it. `third-party / review` counts the rounds
for you: its log and job summary say which review round the head is, and from
the third that the budget is spent. It does not stop a round: the summons, the
wait and the verdict are the same in every round. A green check's log is seldom
opened, so in this repository `scripts/merge-when-green.sh <n> --round` prints
the same line without merging; run it before pushing a fix for a finding. From
round 3 it exits 1 until `--row <row> "<why>"` names the finding's row in the
table above (`irreversible`, `issue`, `answer`, or `unclassified` for one that
cannot be judged yet) and why, and prints that for the description. It is a
local command: a `git push` does not run it, and the check does not change.

The same rule bounds the code: a script guards outcomes that cannot be undone
and documents the states that can. A reviewer asking for a guard on a
recoverable state gets the documentation, not the guard.

### A first-row finding that repeats its kind

The first row has no budget, so a design that is safe "unless one of these
cases" has no last round: a reviewer that samples finds one more case each
time. On plinth#1311, which recommended removing worktrees and branches, six
rounds each brought one more way work could be lost (untracked files, index
flags, submodule filters, detached commits, private refs), and each was in
the first row.

The second first-row finding of one kind on the same pull request is the
signal: its fix is not one more case. It changes the design to a
fail-safe default: decide by what is known to be safe, not by a list of what
is known to be unsafe (Saltzer and Schroeder's fail-safe defaults; OWASP's
[positive security model](https://wiki.owasp.org/index.php/Positive_security_model)).
For a recommendation that means:

- recommend a command only in the form the underlying tool itself refuses
  when it sees work it would lose (`git worktree remove` and `git branch -d`
  without a force flag), or do not recommend it. That form is safe only as
  far as the tool refuses: what the tool does not look at (an ignored file,
  a file marked `assume-unchanged`, a commit only a detached head reaches) is
  shown as "check needed", not left to the command;
- when a state cannot be read, show "check needed", never safe.

After that, a later finding of the same kind names a case the tool already
refuses, or one the recommendation already shows as "check needed": it is
answered by naming the design, with no change (`--row answer`). The
exception is a finding that shows the design itself is wrong: a case the
tool does not refuse and the recommendation does not show as "check needed".
That one is in the first row and is fixed.

Three places hold this, and the review itself does not change. At the start:
a feature that recommends an irreversible command starts from this design; it
does not arrive at it in review. The reviewer: on a diff that follows the
design, one more case the tool already refuses is not a finding; a path
where the design itself loses work is. The author: the rule above, and `scripts/merge-when-green.sh <n> --round --row
irreversible "<why>"` prints a line pointing here from round 4 on.

## 3. Make it part of the wall (optional)

Once the check has reported on at least one pull request, add it to the
required checks. This needs repository administration, so it goes through the
token prompt:

```bash
scripts/with-admin-token.sh scripts/upgrade-ruleset.sh <owner/name> 'third-party / review:15368'
```

`15368` is the GitHub Actions app. The tool refuses a name that has never
reported on the repository, because a required check that never arrives means
nothing merges. It looks at the five most recent pull requests and the three
most recent commits on the default branch; run it while the pull request that
reported the check is still among them.

## Optional: a security review by Claude Code

A second opt-in check in the same slot, with an API key instead of a
subscription: [anthropics/claude-code-security-review](https://github.com/anthropics/claude-code-security-review)
reads the diff and comments on security findings. Add it as its own workflow,
put the key in the `CLAUDE_API_KEY` secret, and add
`anthropics/claude-code-security-review@*` to the repository's Actions allowlist
(`/plinth:new-project` allows GitHub-owned actions and plinth only). The action
is not hardened against prompt injection; use it on trusted pull requests only,
and keep "require approval for all external contributors" on.

```yaml
name: security-review
on:
  pull_request:
    types: [opened, synchronize, reopened, ready_for_review]
permissions:
  contents: read
  pull-requests: write
jobs:
  security-review:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 2
          persist-credentials: false
      - uses: anthropics/claude-code-security-review@0c6a49f1fa56a1d472575da86a94dbc1edb78eda # main, 2026-02-11
        with:
          comment-pr: true
          claude-api-key: ${{ secrets.CLAUDE_API_KEY }}
```

Like the third-party review, it is a filter, not a gate: read what it says,
and do not add it to the required checks.

## Review before the pull request

For a look before opening the pull request, from the branch:

```bash
codex review --base main
```

A review by the same agent session that wrote the change is not a third-party
review, whatever tool runs it.
