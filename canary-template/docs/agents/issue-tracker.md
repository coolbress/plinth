# Issue tracker: GitHub

Issues, specs and tickets for this repository live in its GitHub Issues. Read
and write them with the `gh` CLI. (This file is what `setup-matt-pocock-skills`
would create; it is pre-filled, so do not run that skill unless you change
trackers. Original: mattpocock/skills, MIT.)

## Before you write anything

Read the repository you are writing into: its `AGENTS.md`, its `CONTRIBUTING.md`,
and the issue and pull-request templates that actually apply. "Actually apply"
includes your owner account's `owner/.github` defaults, which GitHub uses when
the repository has none of its own — and a local `.github/ISSUE_TEMPLATE`
holding any template or a `config.yml` replaces that shared set entirely, per
folder, never per file.

Writing through `gh` or the API does not exempt you from the template. It only
means nothing renders it for you, so you read it and follow it yourself.

**This file describes your repository's conventions.** They came from the
template, and they are yours to change — a team that settles on a different
shape edits this file and the forms together, and is not in violation of
anything. Writing into someone else's repository, use theirs.

## Four kinds of issue

Name the kind, and the form you write it in, before you write the body.
A defect is a `bug`, whoever finds it: a person who reports it, or an agent
that reproduced it and can say what the fix must do. A feature request is an
`enhancement`. Any other issue takes its kind from its result. When the result
is a decision, an answer or a map, the issue is a record (`wayfinder:research`,
`wayfinder:grilling`, `wayfinder:map`, or `spec`); when the result changes code
or documents, it is a `task`. When work
waits on a decision, open the record first, and open the task after the
decision, from it. Every issue carries a
kind label: after `gh issue create`, read it back with
`gh issue view <n> --json labels` and add the label if it is missing.

The forms are in `.github/ISSUE_TEMPLATE`. The CLI does not render a form, so
from `gh` write the body under the form's field labels as headings and add the
form's label yourself.

| Kind | Form and label | Shape |
| --- | --- | --- |
| A defect, reported by anyone; a feature request | Bug (`bug`), Feature request (`enhancement`) | The form's fields: what happened, steps, expected, environment, logs; or what you are blocked on, how you would like it, what you tried. A `bug` made `ready-for-agent` gains `## Acceptance criteria` (and `## Not building` when it helps) below the form's fields, in the same issue: `/implement` reads them |
| A task, one thing to build | Task (`task`) | `## Parent`, `## What to build`, `## Acceptance criteria`, `## Not building`, `## Blocked by`; while open, decisions go under `## Decisions` (dated) and the result under `## Outcome` |
| The end of the project, or handing it over | End or hand over this project (`task`) | The steps as a checklist (final export, billing, a mirror when the account closes, data, keys, users, package, image and service, collaborators, repository), the handover steps, `## Not needed` for those that do not apply, and three questions: what went well, what the agent kept getting wrong, which rule or check to add |
| A look back, when a version was tagged, ten `feat:` pull requests merged or 30 days passed | Look back (`task`) | The title `Look back YYYY-MM-DD`, seven fixed questions, and at most three tickets, each a sub-issue |
| A record: research, a decision, a map, a spec | blank issue; the kind is a label: `wayfinder:map`, `wayfinder:research`, `wayfinder:grilling`, `wayfinder:prototype`, or `spec` (`/plinth:new-project` creates them), plus the triage label while open | Research, grilling and prototype: `## Question`, `## Findings`, `## Decision`, `## Used by`. The map: `## Destination`, `## Notes`, `## Decisions so far`, `## Not yet specified`, `## Out of scope`. The spec keeps its own shape. Each starts from its skeleton under [Record skeletons](#record-skeletons) |

The body is the record and stays canonical; comments are conversation, and
a decision made in a comment is moved into the body. A decision made in a
pull request description or a comment goes into the issue's `## Decisions` too:
the issue is where the next session looks. Add one triage label
from [triage-labels.md](triage-labels.md): `needs-triage` by default,
`ready-for-agent` when the issue is fully specified.

## Choose the path

Which path an idea takes is chosen by what goes wrong if it is wrong, and
whether it can be undone:

| The work | The path |
| --- | --- |
| The direction is settled, the place to change is small, and it is easy to undo (a colour, a label's wording) | Write the ticket directly: what "done" means, and what is not being built. No interview. |
| The direction is settled but a question is still open | Write the ticket with the question under "Not sure yet". It is not ready for an agent until the answer is in its body. |
| It crosses several parts or rules (money, dates, identity, data migrations, public records), or a mistake would leave data or public records wrong | `/grilling` first, always; then the plan and the tickets. |
| Nobody knows yet whether it can work | Not a ticket yet: a research or prototype record first. |

### Tickets written from decisions already recorded

When the decisions are already written down, from an earlier `/grilling`, in a
map issue's `## Decisions so far` or a long conversation that settled them, tickets may be written straight
from them, without a new `/grilling` interview. Each such ticket:

- names the decision it comes from (the issue and its dated line);
- says how "done" is checked: a test, a check or a review;
- says what is not being built, under `## Not building`.

## What a record has to carry

Whatever the format, these survive:

- **An issue**: the problem, why it is worth solving, what done looks like, the
  decisions taken and their reasons, and the outcome on closing.
- **A pull request**: the final change, why this approach, the evidence and its
  limits, and the related issue.

When a discussion or a review changes the conclusion, update the body. Keep the
earlier reasoning and the reason it was corrected; a record that shows only the
final answer cannot be argued with.

Closing an issue writes its ending into the body: `## Outcome`, saying
whether it was completed, cancelled, superseded or moved to a follow-up and what
was verified, with each acceptance criterion that was met ticked and any left
unticked named with why. `Closes #N` in a pull request description closes the issue
on merge without anyone writing that, so whoever merges writes it.

Distinguish **completed** from **cancelled**, **superseded**, and **moved to a
follow-up** — closing is not one state. An item still owed when an issue closes
goes into an open follow-up issue that the Outcome links, where a read of open
issues finds it. Distinguish an automated check from an agent review from a
person's own use of the thing from something not run at all.

Claude Code's automatic memory stays on the machine that wrote it, so a
decision or a next step the next person needs goes into the issue or pull
request, not only into memory.

A filled-in section is not value and an edited file is not completion. Judge by
what the record says happened, not by whether the headings are all present.

Fields, labels and syntax that automation depends on are followed exactly:
`Closes` auto-closes, a label drives triage queries, and a form's field id is
read by tooling. Precision there is not style.

### Everyday terms

The first time you use one of the everyday terms in plinth's term table
(https://github.com/coolbress/plinth/blob/main/docs/reference/terms.md:
repository, issue, pull request, branch, commit, check, CI, merge, ruleset,
draft, review, template update) with the person, add its plain explanation once, in their language,
and keep the English term in brackets after the translation, the same word
every time, so it matches the host's screen.

### Public records

Write issues and pull requests as public records, which they are on a public
repository: they record the product, not the computer it was made on. An
environment detail goes in when a result depends on it or it limits what was
observed, written as the condition without the person: "a checkout path
containing a space", "git 2.36", "on one machine". Home paths, account and
folder names and credential values stay out, or are replaced by what matters
about them: `~/...` for a path in the home folder, or the condition the path
shows ("a path containing a space"). A pasted error message is the usual way in,
since tools print full home paths: read it before it goes in. Local housekeeping
the result does not depend on stays out too: what was installed, registered or
removed on the person's computer, and which sessions ran. Keep decisions, dates, numbers, links,
acceptance criteria and checkbox states. An issue's or pull request's edit
history is public too: text taken out later is still in the earlier revisions
until someone with write access deletes them.

Outside readers may read these records too, so write them in the product's
voice, not as a person's story. A record carries product facts and decisions. A
decision is written without an actor and dated: "Decided 2026-12-08: …", not
"the owner decided". No agent session, worker or coordinator appears as an
actor ("the implementing session ran the tests", "the coordinating session"),
and no delegation is told ("decided for the owner, who delegated the choice"):
who handed what to whom is not a product fact. How independent a verification
was is stated as a fact about it: "read by its author, not by a second review",
"run before the pull request", "at the merge". Someone doing a task is "a
maintainer" or the role they have, not a person the reader has to know; a
circumstance is written as the condition it sets ("no one outside the project
has run it yet"), not as who could not do what. A rule addressed to whoever
does the work still names them, as `AGENTS.md`'s rules about sessions and
`CONTRIBUTING.md`'s "Several sessions at once" do: this is about narrating, in a record, who did it. A merged
description and a commit message cannot be corrected afterwards, so read for
this before the merge.

## Conventions

- **Another repository's issue or pull request**: A reference to another repository's issue or pull request is `owner/repo#N`; a bare `#N`, or `plinth #N`, links to this repository's own `#N`. That holds in bodies, comments and the closing line alike.
- **Create an issue**: `gh issue create --title "..." --body "..."`. Multi-line bodies via heredoc.
- **Change an issue's body**: fetch it fresh into a file not used before (`gh issue view <n> --json body --jq .body > <new file>`), edit a copy of it, and just before sending compare the live body with that fetch (`gh issue view <n> --json body --jq .body | diff - <new file>`); send the copy (`gh issue edit <n> --body-file <copy>`) only when they match, and fetch again when they do not: an edit made from a stale copy wipes whatever someone wrote in between.
- **Issues that name each other**: create each one with a placeholder where the others' numbers go, then edit the real numbers in. Issues and pull requests share one counter, so a number guessed before creating belongs to whatever is opened first.
- **Title**: one sentence saying what the issue does, such as "Let a reader filter the report by date". Not a pull request's `type(scope):` form: nothing reads an issue title but people scanning a list. A record's title starts with its kind's prefix, in English: `Map:`, `Research:`, `Decision:` for a grilling, or `Prototype:`, as [Record skeletons](#record-skeletons) shows.
- **A ticket from a spec or plan**: keep its id (such as `T4.2`) and its original title in `## Parent`, beside the parent's `#N`, so a search for the id still finds it.
- **Read an issue**: `gh issue view <number> --comments`
- **List issues**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'` (filter with `--label`, `--state`)
- **Comment**: `gh issue comment <number> --body "..."`
- **Labels**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Close**: `gh issue close <number> --comment "..."`

`gh` reads the repository from `git remote -v`, so run it inside the clone.

## Pull requests as a triage surface

**PRs as a request surface: no.** *(Change to `yes` to treat external PRs as feature requests; `/triage` reads this line.)*

## When a skill says "publish to the issue tracker"

Create a GitHub issue. Acceptance criteria map to checks (see `AGENTS.md`).

## When a skill says "fetch the relevant ticket"

`gh issue view <number> --comments`

## Where each record goes

Each kind of record has one place. Before you write one, find its row; a record
written somewhere else is a record the next session cannot find.

| What a reader asks | Where it is |
| --- | --- |
| What changed, and when | the commit log and the pull request |
| Why this way, what was verified | the pull request description, which becomes the squash commit body |
| How a ticket ended, what was not verified | that issue's `## Outcome` |
| What was decided in a ticket | that issue's `## Decisions` |
| How a question was researched and decided | a record issue, one question each, ending in `## Decision` |
| A design decision to keep | an ADR, when [domain.md](domain.md)'s three conditions hold |
| The rule itself | the spec or the standard the project keeps |
| What is still to do, and a rule across tickets | the open issue a closed ticket's `## Outcome` links, or a map note for a ticket not cut yet; a rule across tickets in the map |

A document states the rule; whether it is done is the issue's to say.

A merge is not noted anywhere else: the pull request, the issue's `## Outcome` and
`git log` record it.

The map holds only what is still in force: a rule that holds across tickets, a
note for a ticket not cut yet, or a change to the map or to a milestone's
status. A note leaves the map when its ticket is cut.

Point at another record by its issue and section or rule name, never at a dated
line of the map: the map's lines move or leave.

## Wayfinding operations

A **map** is one issue; tickets are its **child** issues. The `/wayfinder`
skill can work a map with these steps, but plinth does not install it: it is
listed only, and `claude plugin install mattpocock-skills-extra@plinth` adds
it. Without it, follow the steps by hand.

- **Map**: one issue labelled `wayfinder:map`. `gh issue create --label wayfinder:map`
- **Child ticket**: a sub-issue of the map (`gh api` sub-issues endpoint). If sub-issues are unavailable, add it to the map's task list and start the child body with `Part of #<map>`. Label: `wayfinder:<type>` (`research` / `prototype` / `grilling` / `task`). Assign yourself when you claim it.
- **Create a child**: a `research`, `prototype` or `grilling` child (and the map itself) is a record, so start its body from its kind's skeleton under [Record skeletons](#record-skeletons), with its title prefix and every section; a `task` child starts from the Task form's headings. The wayfinder skill's own ticket body, `## Question` alone with the answer as a resolution comment, gives way to it: the answer goes into the child's `## Decision`. The skill's rule that a map and its tickets carry only `wayfinder:` labels gives way to this page's triage labels. A skill's example format does not override this page.
- **Already written another way**: edit each record in place, fetching its body fresh first (`gh issue view <n> --json body --jq .body`): add the missing sections and, where its language departs from `AGENTS.md`'s convention, rewrite it in the project's language, keeping every fact. Do not close and re-create it: that breaks links, sub-issue links and the map's task list. The edit history keeps the old text.
- **Blocking**: GitHub native issue dependencies. `gh api --method POST repos/<owner>/<repo>/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`, where `<blocker-db-id>` is the numeric **database id** (`gh api repos/<owner>/<repo>/issues/<n> --jq .id`), not `#number` or `node_id`. Fallback: start the child body with `Blocked by: #<n>, #<n>`. Unblocked once every blocker is closed.
- **Frontier query**: open children of the map with no open blocker and no assignee, first in map order.
- **Claim**: `gh issue edit <n> --add-assignee @me`, the session's first write.
- **Resolve**: put the answer in the body — the shape the table under Four kinds of issue gives that child's kind, and the body is the record, a comment is not. A `research`, `prototype` or `grilling` child is a record: `## Findings` and `## Decision`, and `## Decision` is its ending, so it does not also take an `## Outcome`. A `task` child is a task like any other and ends in `## Outcome`. Then `gh issue close <n>`. The map gains one line (gist + link) under its Decisions-so-far only when the answer is a rule that holds across tickets; a closed ticket is not noted there.

## Record skeletons

A record starts from its kind's skeleton: write the block to a file, fill in
each `<…>` or leave it for the work to fill, and pass the file with `--body-file`.
Every section stays, empty or not; the title keeps its English prefix. The
body is written in the language `AGENTS.md` names for records.

### A map (`wayfinder:map`)

`gh issue create --title "Map: <destination>" --label wayfinder:map --label needs-triage --body-file <file>`

```markdown
## Destination

<what reaching the end of this map looks like, in one or two lines>

## Notes

<the domain, the skills every session reads, standing preferences>

## Decisions so far

<one line (gist + link) per rule that holds across tickets>

## Not yet specified

<questions coming that cannot be stated sharply yet>

## Out of scope

<work ruled out of this map, with the closed issue that ruled it out>
```

### Research (`wayfinder:research`)

`gh issue create --title "Research: <question>" --label wayfinder:research --label needs-triage --body-file <file>`

```markdown
## Question

<the one question this record answers>

## Findings

<what was read, tried or asked, with links; empty until the work starts>

## Decision

<the answer and its reason; this section is the record's ending>

## Used by

<the issues and pull requests that act on the decision; empty until one does>
```

### A grilling (`wayfinder:grilling`)

`gh issue create --title "Decision: <question>" --label wayfinder:grilling --label needs-triage --body-file <file>`

```markdown
## Question

<the one question this record answers>

## Findings

<what was read, tried or asked, with links; empty until the work starts>

## Decision

<the answer and its reason; this section is the record's ending>

## Used by

<the issues and pull requests that act on the decision; empty until one does>
```

### A prototype (`wayfinder:prototype`)

`gh issue create --title "Prototype: <question>" --label wayfinder:prototype --label needs-triage --body-file <file>`

```markdown
## Question

<the one question this record answers>

## Findings

<what was read, tried or asked, with links; empty until the work starts>

## Decision

<the answer and its reason; this section is the record's ending>

## Used by

<the issues and pull requests that act on the decision; empty until one does>
```

A child made a sub-issue needs no `Part of #<map>` line; with the task-list fallback, put it first.
