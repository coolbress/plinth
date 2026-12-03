# What `settings.json` allows, and what it leaves to ask

`settings.json` in this folder decides which commands run without an
approval. Every command `AGENTS.md` and `CONTRIBUTING.md` tell the agent to
run either matches a rule in `permissions.allow`, is in `permissions.ask`, or
is in a table below, left to ask on purpose. A command missing from the allow list is a decision, not an
omission, and this file says which and why. A test in the template this
repository was rendered from holds the documents and the list against each
other, so a new command in either document changes this file or the list.

## Asks on purpose

| Command | Why it asks |
| --- | --- |
| `uv add` | `CONTRIBUTING.md` has Hypothesis join the `dev` group the first time a property-based test is written, and adding it rewrites `pyproject.toml` and `uv.lock`. The approval is where the person sees the package and any index option before anything is fetched; see the `uv` rules below. |
| `uv lock` | No document tells the agent to run it on its own: `uv sync --locked` fails when the lockfile disagrees with `pyproject.toml`, and changing the lockfile is the person's call. The approval is also where an index option is seen; see the `uv` rules below. |
| `git push` | It publishes the branch to the host, where other people can read it, and a project is public by default. The approval is the person seeing what leaves the machine. |
| `gh pr create` | The same: it publishes a title and a description to the host. |
| `gh release view --repo coolbress/plinth` | It reads another repository, plinth, over the network, and only before saying plinth lacks something; a rule naming a repository would pass reads of that repository with any other option too. |
| `gh pr merge` | It runs only on the person's word for that pull request, as `AGENTS.md` says; a rule would let a yes for one carry to the next. |
| `gh pr update-branch` | It pushes a merge commit to the pull request's branch on the host and starts its checks again; only the session merging the open pull requests runs it, one at a time, as `CONTRIBUTING.md` step 7 says. |

## Asks in every mode: `permissions.ask`

A command with no allow rule asks only in a mode that asks: in auto mode the
classifier decides, with no prompt. A rule in `permissions.ask` shows the
prompt in every permission mode: default, accept edits, plan, auto and bypass
permissions (in `dontAsk`, where nobody answers, the command is refused). An
ask rule wins over any allow rule, a user-level one included. That held for
the rule alone, after `;` and after `&&`, in `settings.json` and in
`settings.local.json` (measured on Claude Code 2.1.333 with non-interactive
sessions, where a prompt is a refusal; plinth-template#391).
The list holds only commands that are rare in a day's work and costly when
wrong: a prompt that shows many times a day is approved unread.

| Command | Why it asks |
| --- | --- |
| `git reset --hard` | It discards every uncommitted change in the working tree. |
| `git clean` | With `-f` it deletes untracked files, and with `-x` ignored ones too, a local data file included. Every `git clean` asks, `-n` included. |
| `git checkout -- <path>`, `git checkout .` | It overwrites the file with the committed one. This is the row that shows most often. Approve it once you have seen what the path holds. |
| `git restore` | Without `--staged` it overwrites the working tree's copy. Every `git restore` asks, `--staged` included, which discards nothing: a rule cannot tell the two apart, and an ask rule wins over any allow rule. That costs about one prompt a week. |
| `git stash drop`, `git stash clear` | They delete stashed work, and the stash list is shared by every worktree of the repository. |
| `git worktree remove` | It deletes the worktree's ignored files, a local data file included, without a word. `AGENTS.md` asks for `git status --porcelain --ignored` in the worktree first; the prompt is where the person sees that list was read. |
| `gh issue create` | It publishes text to the host, where other people can read it. It is rare in a day's work, so each prompt is read. `gh pr create`, `gh pr edit`, `gh pr comment`, `gh issue edit` and `gh issue comment` are not here: `gh pr create` prompts many times a day, and a prompt that shows that often is approved unread. A pull request's text is read by `ci / pr-title` instead. |

**Which spellings match.** Each git row has its rules twice: as written,
and after `git -C <dir>` (`git -C <dir> restore <path>`). They are not
written as `git * <command>`, which would also match a commit message such
as `git commit -m "chore: clean up"` and prompt on every such commit. The options of the
command itself may come before or after its arguments: `git reset HEAD~1
--hard`, `git checkout HEAD -- <path>`. Each part of a command chained with
`&&` or `;` is matched on its own. `reset --hard`, `clean -fd`,
`checkout -- <path>`, `checkout .`, `restore <path>`, `stash drop` and
`stash clear`, each plain and after `git -C <dir>`, prompted in a session
in default mode and ran with no prompt without the list (measured on Claude
Code 2.1.333; `git worktree remove` was not run). The rules read the text, not git's
arguments, so a few commands that discard nothing ask too, such as
`git restore --staged <path>`, `git clean -n`, and a commit message with
` clean ` or ` restore ` in it after `git -C <dir>`.

**What it does not catch.** This list catches the common slip; it is not a
guarantee. No prompt shows for `env git reset --hard`, a path to git
(`/usr/bin/git restore`), `sh -c '…'` or `bash -c '…'`, a git alias, a
script or a make target that runs the command, `git -c a=b reset --hard`
and other options before the command but `-C`, a path checkout with no
`--` (`git checkout <path>`, `git checkout HEAD <path>`, which overwrites
the file just the same), `git checkout -f`, `git switch -f` or
`git switch --discard-changes`, or a `gh api` call that creates an issue. A
file that only a shell command changed is not in `/rewind`'s checkpoints,
so what these commands discard stays lost. A hook that reads each command
could tell more apart; this template does not ship one.

**See that it works.** In a session in this repository, ask the agent to
run `gh issue create --help`. The prompt must show. If the help text prints with no
prompt, the list is not in effect in that session: say so to the person,
and look for a newer `settings.json` the session did not read (it was not
started in this repository) or a managed setting that overrides it.

## Named only as what not to do

`AGENTS.md` names these as commands never to run, so no rule allows them. What
`permissions.deny` stops outright is listed in `AGENTS.md`.

| Command | Why no rule |
| --- | --- |
| `gh auth refresh` | A refusal is never answered by more scopes; the person changes a setting instead. |
| `scripts/with-admin-token.sh` | Typed by the person, in their own terminal, with a credential the session never holds. |
| `bash -c` | It runs a string as a shell, where a deny rule cannot see the command; only the sandbox stops what it does. |

## What the deny rules catch

`AGENTS.md` names what `permissions.deny` stops; this section says which
spellings each rule catches and what it leaves.

- The token rules: `gh`'s token, from `gh auth token` or from `gh auth status --show-token`
  or `-t`. A spelling with the options in another order, such as `-t` after
  `--hostname`, matches no deny rule and no allow rule: in a mode that asks,
  the person approves or refuses it, and in auto mode the classifier decides.
- The `.env` rules stop the Read tool, `cat`, `head`, `tail`, `sed`, `grep`,
  `<`, `.` and `source`, and a `cat` or `grep` of `.env` inside `$(...)`, a
  subshell or a group; not `bash -c`, another reader inside `$(...)`, a search
  that does not name the file, or a script that opens it, which only the
  sandbox stops.
- The force-push rules read the command's text. They deny `--force`,
  `--force-with-lease` and `--force-if-includes` anywhere after `git push`,
  `-f` as an argument of its own, a `+` refspec, the same with options between
  `git` and `push` (`git -C <dir>`), and each part of a command chained with
  `&&` or `;`. Any git command whose text has ` push ` with a `+`, `--force` or
  ` -f` after it is refused too, such as a commit message or a branch name;
  reword it. They do not stop a path to git (`/usr/bin/git push --force`),
  `sh -c 'git push --force'`, a git alias, combined short flags such as `-uf`,
  or `--mirror`, and in auto mode no prompt asks about those: the classifier
  decides, and it has let a force push through. The boundary is the host's:
  the ruleset refuses a force push to `main`, and nothing refuses one
  to another branch.
- The shell-write rules (a `cat` heredoc, `tee`, `sed -i`) keep the agent's
  edits where the person can review them. A denied call is not a prompt and
  ran nothing, not even the commands chained before it: write the file with
  the edit tools and run those commands on their own.

## Why the allowed rules have the shape they have

- `Bash(git fetch origin)` is the exact command, with no `:*`. A rule without
  `:*` matches that text and nothing longer: `git fetch origin main` and
  `git fetch` ask (measured on Claude Code 2.1.307). A `git fetch:*` prefix
  would also pass `git fetch --upload-pack=<program>`, which runs a program,
  and a refspec that rewrites local branches.
- `Bash(git worktree list:*)` and `Bash(git worktree add --no-track -b:*)`
  are prefixes below the subcommand: neither reaches `git worktree remove`.
  The `add` rule is the spelling `AGENTS.md` gives, not `git worktree add:*`:
  that prefix would also pass `git worktree add -B <branch>`, which resets an
  existing branch's tip, while `-b` refuses when the branch exists and git
  refuses `-b` together with `-B` or `--detach`. So the allowed form writes
  only a new branch and a folder in the checkout: the folder goes with
  `git worktree remove`, the branch with `git branch -D` after it, and
  nothing else changes. It is the first step of every task.
- `Bash(uv sync --locked)` and `Bash(uv build)` are the exact spellings the
  documents and CI use, with no `:*`. A `uv sync:*`, `uv lock:*` or
  `uv build:*` prefix also passed an index option naming any host:
  `uv sync --index-url <url>` ran with no prompt and sent its requests to
  that host. An index option (`--index-url`, `--default-index`, `--index`,
  `--extra-index-url`, `--find-links`) sends a request to a host chosen by
  whatever text the agent read, with whatever the URL carries, so every one
  asks: the person sees the host before anything is fetched. The same holds
  for an environment assignment in front,
  `UV_INDEX_URL=<url> uv sync --locked` (measured on Claude Code 2.1.310).
  `uv lock` has no rule because no document tells the agent to run it on its own.
