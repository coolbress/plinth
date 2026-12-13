# Issue tracker: GitHub

Issues, specs and tickets for plinth live in GitHub Issues on
`coolbress/plinth`. Read and write them with the `gh` CLI. (This file is what
mattpocock/skills' `setup-matt-pocock-skills` would create; it is pre-filled,
and plinth does not install that skill (#477). Original: mattpocock/skills,
MIT.)

## Before you write anything

Read the repository you are writing into: its `AGENTS.md`, its `CONTRIBUTING.md`,
and the issue and pull-request templates that actually apply to it. "Actually
apply" includes the owner's `owner/.github` defaults, which GitHub uses when the
repository has none of its own — a local `.github/ISSUE_TEMPLATE` holding any
template or a `config.yml` replaces the shared set entirely, per folder, never
per file.

Writing through `gh` or the API does not exempt you from the template. It only
means nothing renders it for you, so you read it and follow it yourself.

**In a consumer repository, its conventions win.** Everything below is what
*this* repository does and what plinth offers where a repository has nothing.
Use their forms, their fields, their labels. Never rewrite an existing
repository's templates into plinth's shape.

## Three kinds of issue (this repository's default)

Name the kind, and the form you write it in, before you write the body.
A defect is a `bug`, whoever finds it: a person who reports it, or an agent
that reproduced it and can say what the fix must do. A feature request is an
`enhancement`. Any other issue takes its kind from its result: a decision, an
answer or a map is a record; a change to code or documents is a `task`.

The forms are this repository's own, in `.github/ISSUE_TEMPLATE/`: the Bug,
Feature request and Task forms below, End or hand over this project (`task`),
and a `config.yml` that keeps blank issues open for records. The CLI does not
render a form, so from `gh` write the body under the form's field labels as
headings and add the form's label yourself.

| Kind | Form and label | Shape |
| --- | --- | --- |
| A defect, reported by anyone; a feature request | Bug (`bug`), Feature request (`enhancement`) | The form's fields: what happened, steps, expected, environment, logs; or what you are blocked on, how you would like it, what you tried. A `bug` made `ready-for-agent` gains `## Acceptance criteria` (and `## Not building` when it helps) below the form's fields, in the same issue: `/implement` reads them |
| A task, one thing to build | Task (`task`) | `## Parent`, `## What to build`, `## Acceptance criteria`, `## Not building`, `## Blocked by`; while open, decisions go under `## Decisions` (dated) and the result under `## Outcome` |
| A record: research, a decision, a map, a spec | blank issue; the kind is a label: `wayfinder:map`, `wayfinder:research`, `wayfinder:grilling`, or `spec` (the door creates them), plus the triage label while open | `## Question`, `## Findings`, `## Decision`, `## Used by` for research; the map and the spec keep their own shape |

A blocker is GitHub's native dependency when `gh` can set it (the `dependencies/blocked_by` call under [Wayfinding operations](#wayfinding-operations)), and then the body leaves `## Blocked by` out, as `/to-tickets` does; where it cannot, the body's `## Blocked by` (or a first line `Blocked by: #N`) names it. `/plinth:guide` reads both, but the native link only for `ready-for-agent` tickets: for an unlabelled ticket it offers, it says the link was not read.

The body is the record and stays canonical; comments are conversation, and
a decision made in a comment is moved into the body. Add one triage label
from [triage-labels.md](triage-labels.md): `needs-triage` by default,
`ready-for-agent` when the issue is fully specified. A question for the person
under "Not sure yet" makes it `needs-info`, as
[triage-labels.md](triage-labels.md) says.

## Tickets written from decisions already recorded

When the decisions are already written down, from an earlier `/grilling`, in a
map issue's `## Decisions so far` or a long conversation that settled them,
tickets may be written straight from them, without a new `/grilling`
interview. Each such ticket:

- names the decision it comes from (the issue and its dated line);
- says how "done" is checked: a test, a check or a review;
- says what is not being built, under `## Not building`.

Which path an idea takes otherwise is the table in
[run a project, step 2](../how-to/run-a-project.md#choose-the-path-by-what-goes-wrong-if-it-is-wrong).

## What a record has to carry

Whatever the format, these survive:

- **An issue**: the problem, why it is worth solving, what done looks like,
  the decisions taken and their reasons, and the outcome on closing.
- **A pull request**: the final change, why this approach, the evidence and its
  limits, and the related issue.

When a discussion or a review changes the conclusion, update the body. Keep the
earlier reasoning and the reason it was corrected; a record that shows only the
final answer cannot be argued with.

When a later decision reverses an earlier one that others or later work
already relied on (a merged change built on it, or a record older than the day
before), the earlier record gets a dated line saying so, under its
`## Decisions` (its `## Outcome` when it is closed):
`- YYYY-MM-DD: reversed by #N.` What now holds is in #N; words a person adds
after the number are fine. Reversing is fine; the record must say it. A
decision made the same day or the day before, with nothing built on it, is
rewritten as the current decision instead: the edit history keeps the earlier
text. `/plinth:floor-check records` asks about a reversal the earlier record
does not say, drafts the line, and adds it once the person approves it.

Distinguish **completed** from **cancelled**, **superseded**, and **moved to a
follow-up** — closing is not one state. Distinguish an automated check from an
agent review from a person's own use of the thing from something not run at all.

Issues and pull requests are public, and they record the product, not the
owner's computer. An environment detail goes in when a result depends on it or
it limits what was observed, written as the condition without the person: "a
checkout path containing a space", "git 2.36", "with the sandbox on", "on one
machine", "not tried on an open pull request". Home paths, account and folder
names and credential values stay out, or are replaced by what matters about
them. Local housekeeping the result does not depend on stays out too: what was
installed, registered or removed on the owner's computer, and which sessions
ran. Keep decisions, dates, numbers, links, acceptance criteria and checkbox
states. A project term such as the everyday token is not personal and stays. An
issue body's edit history is public too: text taken out later is still in the
earlier revisions until the owner deletes them.

A repository made to measure or try something (a probe, a trial project) is
named in a record as "a test repository", with the conditions that matter
("a public repository under a personal account on GitHub Free, rulesets A and
B"), never by its name or a link. The record carries the result itself: the
values, the outputs and the judgement, so it still reads once the repository
is gone. The run that makes the repository deletes it when the result is
recorded and checks that it is gone (a 404 on reading it); a raw record worth
keeping stays outside the public records.

A real project made with plinth is named in a record only when its owner has
made the link public, for example a public repository whose README says it was
made with plinth, and only while it stays so: when the owner takes the link
back, the name comes out of the record. Otherwise it is "a real project", with
the conditions that matter, as for a test repository.

Outside users read these records, so write them in the product's voice, not
as a person's story. A record carries product facts and decisions. A decision
is written without an actor and dated: "Decided 2026-12-08: …", not "the owner
decided". No agent session, worker or coordinator appears as an actor ("the
implementing session ran the tests", "the coordinating session"), and no
delegation is told ("decided for the owner, who delegated the choice"): who
handed what to whom is not a product fact. How independent a verification was
is stated as a fact about it: "read by its author, not by a second review",
"run before the pull request", "at the merge". Someone doing a task is "a
maintainer" or the role they have, not a person the reader has to know; a
circumstance is written as the condition it sets ("no one outside the project
has run it yet"), not as who could not do what. A rule addressed to whoever
does the work still names them, as the rules in this file about sessions and
checkouts do: the rule is about narrating, in a record, who did it. A merged
description and a commit message cannot be corrected afterwards, so this
reaches the writer before the merge: `ci / pr-title` warns on a short list of
such phrases in a pull request's description, and `/plinth:floor-check
records` lists the issues and pull requests that hold them (FC-R19). Neither
blocks anything.

A filled-in section is not value and an edited file is not completion. Judge by
what the record says happened, not by whether the headings are all present.

Fields, labels and syntax that automation depends on are followed exactly:
`Closes` auto-closes, a label drives triage queries, and a form's field id is
read by tooling. Precision there is not style.

## Closing an issue

- **The ending goes in the body.** Closing an issue writes `## Outcome`,
  saying which of completed, cancelled, superseded or moved to a follow-up it
  is, and what was verified; a record ends in `## Decision` instead (a
  `wayfinder:research`, `:prototype` or `:grilling` child).
- **Tick each acceptance criterion that was met.** One left unticked is named
  in the Outcome with why.
- **Ticking happens at the merge, closed or not.** Whoever merges a pull
  request that names an issue (`Closes`, `Part of`) ticks the criteria it met;
  `scripts/merge-when-green.sh` prints what is left after the merge.
- **`Closes #N` closes the issue without asking anyone**, so whoever merges
  writes the ending.
- **The pull request that finishes building a decision removes its marker.**
  A decision [the decisions page](../reference/decisions-in-force.md) lists
  as `(decided; not built yet: #N)` loses that marker in the pull request
  that closes #N, or that merges its last part. `scripts/make-release.sh`
  stops on a marker whose issue is closed as completed
  (`scripts/stale-decision-markers.sh`, #1221), and names one closed another
  way for a person.
- **A confidence-bearing judgement gets a verdict.** Closing an issue that
  carried one (a `/code-review` CONFIRMED or PLAUSIBLE finding, a
  `ready-for-agent` call judged on what triage knew) says in `## Outcome`, or
  `## Decision` for a record, whether later evidence supports it, contradicts
  it, or leaves it unresolved.

## Conventions

- **Which repository**: a change only to plinth-template is filed there, even though plinth raises its pin afterwards; the pin pull request closes it by hand. A change that also touches plinth (the door, `/plinth:floor-check`, plinth's docs) is filed here, and its template pull request ends `Part of coolbress/plinth#N`.
- **Another repository's issue or pull request**: A reference to another repository's issue or pull request is `owner/repo#N`; a bare `#N`, or `plinth #N`, links to this repository's own `#N`. That holds in bodies, comments and the closing line alike.
- **Create an issue**: `gh issue create --title "..." --body "..."`. Multi-line bodies via heredoc.
- **Change an issue's body**: fetch it fresh into a file not used before (`gh issue view <n> --json body --jq .body > <new file>`), edit a copy of it, and just before sending compare the live body with that fetch (`gh issue view <n> --json body --jq .body | diff - <new file>`); send the copy (`gh issue edit <n> --body-file <copy>`) only when they match, and fetch again when they do not: an edit made from a stale copy once wiped a Decided line someone had just written.
- **Issues that name each other**: create each one with a placeholder where the others' numbers go, then edit the real numbers in. Issues and pull requests share one counter, so a number guessed before creating belongs to whatever is opened first.
- **Title**: one sentence saying what the issue does, such as "Show the export's file size before the download starts". Not a pull request's `type(scope):` form: nothing reads an issue title but people scanning a list. A record may start with its kind, such as `Research:`.
- **A ticket from a spec or plan**: keep its id (such as `T6.16`) and its original title in `## Parent`, beside the parent's `#N`, so a search for the id still finds it.
- **Read an issue**: `gh issue view <number> --comments`
- **List issues**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'` (filter with `--label`, `--state`)
- **Comment**: `gh issue comment <number> --body "..."`
- **Labels**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Close**: `gh issue close <number> --comment "..."`

`gh` reads the repository from `git remote -v`, so run it inside the clone.

## Pull requests as a triage surface

**PRs as a request surface: no.** *(Change to `yes` to treat external PRs as feature requests; `/triage` reads this line.))*

## When a skill says "publish to the issue tracker"

Create a GitHub issue. Acceptance criteria map to checks (see `AGENTS.md`).

## When a skill says "fetch the relevant ticket"

`gh issue view <number> --comments`

## Wayfinding operations

Used by `/wayfinder`, which plinth installs by default (#704); records use these labels and
this shape without it. A **map** is one issue; tickets are its **child** issues.

- **Map**: one issue labelled `wayfinder:map`. `gh issue create --label wayfinder:map`
- **Child ticket**: a sub-issue of the map (`gh api` sub-issues endpoint). If sub-issues are unavailable, add it to the map's task list and start the child body with `Part of #<map>`. Label: `wayfinder:<type>` (`research` / `prototype` / `grilling` / `task`). Assign yourself when you claim it.
- **Blocking**: GitHub native issue dependencies. `gh api --method POST repos/<owner>/<repo>/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`, where `<blocker-db-id>` is the numeric **database id** (`gh api repos/<owner>/<repo>/issues/<n> --jq .id`), not `#number` or `node_id`. Fallback: start the child body with `Blocked by: #<n>, #<n>`. Unblocked once every blocker is closed.
- **Frontier query**: open children of the map with no open blocker and no assignee, first in map order.
- **Claim**: `gh issue edit <n> --add-assignee @me`, the session's first write.
- **Resolve**: put the answer in the body — the shape the table above gives that child's kind, and the body is the record, a comment is not. A `research`, `prototype` or `grilling` child is a record: `## Findings` and `## Decision`, and `## Decision` is its ending, so it does not also take an `## Outcome`. A `task` child is a task like any other and ends in `## Outcome`. Then `gh issue close <n>`, then one line (gist + link) under the map's Decisions-so-far.
