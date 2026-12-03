# How to give the agent a token that cannot change the checks

Before this page: the first pull request of step 1 in
[Run a project](run-a-project.md#1-start), merged. This page is the one
step before step 2. After it, strongly recommended but not in the way of
step 2: [the agent's own account](give-the-agent-its-own-account.md), whose
step 6 repeats this page's step 5 for your own login, then
[the four things by hand](set-four-things-by-hand.md).

The browser login from Getting started holds `workflow`, and so does the one
`gh auth login` asks for by default over HTTPS: an agent working with it can
push a change under `.github/workflows/`, including one that replaces
plinth's checks with jobs that do nothing and turns every check green
([what green means](../explanation/concepts.md#about-what-green-means)).
GitHub refuses a push that adds or changes a file there when the token lacks
workflow permission, for fine-grained and classic tokens alike. So once the
first pull request is merged, give the agent a token of its own without it:

1. On GitHub: **Settings → Developer settings → Personal access tokens →
   Fine-grained tokens → Generate new token**. Repository access: **Only
   select repositories**, this one. Repository permissions: **Contents**,
   **Issues** and **Pull requests** at **Read and write**. Leave
   **Workflows** and **Administration** at **No access**. If a `gh` command
   later answers 403, add the permission it needed, but never those two.
   Without Administration the token cannot edit or delete the ruleset
   either; the browser login can, because its `repo` scope includes
   administration. **Expiration**: choose a date, as GitHub recommends (90
   days is a reasonable start). When the token expires, the agent's `gh`
   commands and pushes fail with 401: `gh` prints `Bad credentials (HTTP
   401)` and `git push` prints `Authentication failed`. Repeat steps 1 and
   2 with a new token.
2. In a separate terminal window, not with `!` in Claude Code, run
   `gh auth login`: GitHub.com, HTTPS, **Yes** to authenticating Git, then
   **Paste an authentication token**. The token is for your own account,
   and `gh` keeps one login per account on a host, so it takes the browser
   login's place: from here `gh`, and the `git push` it serves, use the
   token, and there is no browser login left to log out. (A token for a
   different account would be added beside yours instead; step 5.)
3. Make sure nothing overrides it. `gh`, and the `git push` it serves, use
   `GH_TOKEN` or `GITHUB_TOKEN` before any stored login, and a running Claude
   Code keeps the environment it started with. If either is set in a shell
   startup file (`~/.zshrc`, `~/.bashrc`, `~/.zshenv`), remove it there, then
   restart Claude Code. In the new session, `gh auth status` should show a
   `github_pat_` token, stored in the keyring or gh's config file: its line
   `Logged in to github.com account <you>` ends with where the login is
   stored, `(keyring)` or the file's path. If that line ends with
   `(GH_TOKEN)` or `(GITHUB_TOKEN)` instead, a variable is still set. Then
   `gh api repos/<owner>/<name>/actions/permissions` should answer
   `Resource not accessible by personal access token (HTTP 403)`: that read
   needs Administration, so the token has none. (`permissions.admin` on the
   repository says `true` for you either way: it is your account's role, not
   the token's.) `/plinth:new-project` asks the same when it finishes, for the
   login the agent inherits, and prints the answer.
4. Keep SSH out of the agent's reach. Over SSH the refusal does not happen: a
   deploy key with write access pushed a workflow change in the same
   measurement. In the project, `git remote -v` should show
   `https://github.com/…`, but the agent could switch the remote itself and
   use any SSH key it can read, under any file name. So check on GitHub, not
   on the machine: **Settings → SSH and GPG keys** on your account should list
   no authentication key this machine holds, and the repository's **Settings →
   Deploy keys** none with write access. (`ssh -T git@github.com` answering
   `Permission denied (publickey)` tests only the keys SSH picks by itself.)
   The token protects only pushes that go over HTTPS.
5. Leave no other credential for github.com on the machine. Two of these,
   another account stored in `gh` and another git credential helper, pushed
   a workflow change past the token in a measurement with gh 2.101.0 and
   git 2.55.0; the others are what gh and git document, not measured:
   - **Another account stored in `gh`.** `gh auth login` with a token for a
     different account adds it beside those already stored and makes it the
     active one (a token for the same account replaces that account's stored
     login, as in step 2); the agent can
     run `gh auth switch`. See them with `gh auth status`; remove each one
     that is not the token's with
     `gh auth logout --hostname github.com --user <login>`.
   - **Another git credential helper.** Git asks its helpers in the order
     `git config --show-origin --get-regexp 'credential.*helper'` lists them.
     One listed before gh's answers first; one listed after gh's answers when
     gh has no login, and in one run it stored the credential a push had
     just succeeded with, so it held that token afterwards. The macOS
     keychain helper is the usual one: git installed on macOS often lists it
     for every host in its system config. Delete its github.com entry (**Keychain
     Access**, search `github.com`), then keep it out with an empty
     `helper =` line before gh's. `gh auth setup-git` writes both lines, with
     the path of your own `gh` (`command -v gh` prints it):

     ```ini
     [credential "https://github.com"]
         helper =
         helper = !<path of gh> auth git-credential
     ```

   - **A `machine github.com` line in `~/.netrc`**, or an `Authorization`
     header in git's `http.extraHeader`: git over HTTPS sends either. Remove
     the line.
   - **`GH_TOKEN` or `GITHUB_TOKEN`**: `gh auth status` names it after the
     account; remove it as step 3 says. While one is set, an account stored
     in `gh` is a second credential even when it is the only one: the agent
     can unset the variable, and the stored login answers.

   `/plinth:floor-check` lists these on the machine it runs on and prints
   only whether each is there, never its value. Its rules are best effort:
   what they find is a warning, and finding nothing is a note, not a pass,
   since a credential written in a form they do not recognise is not
   reported. Go through this list yourself as well. What it could not read
   is not verified. So is a configuration hidden behind `GH_CONFIG_DIR`,
   `XDG_CONFIG_HOME`, `GIT_CONFIG` or a `GIT_CONFIG_*` variable: the agent can unset the
   variable, so give it its own token in the configuration read without one.
   It does not read SSH keys (step 4, on GitHub), a program named by
   `GIT_ASKPASS` or `core.askPass`, or a token saved anywhere else.
   The macOS keychain helper itself was not in the measurement; a credential
   store file in its place was. Every run lists SSH keys as not verified.

What it costs: the agent cannot push a change under `.github/workflows/`, so
a template update, or a fix `/plinth:floor-check` asks for in `ci.yml`, stops
at a commit. You push that branch from a separate terminal with a credential
that has the permission, the way the generator's admin-token path runs
([Getting started](../tutorials/getting-started.md#create-the-repository)).
Dependabot's updates to the pinned workflow are not affected: Dependabot
pushes with its own credential. Creating another repository with
`/plinth:new-project` needs the permission again; the generator stops, says
so and prints the fix.

Running under your own login, the guide cannot always tell it from an agent
account. Its `a second person:` line leaves out the agent's own account. It
takes the login it runs under as a person's when that login is the
repository's admin, or on a personal account when it is the owner's.
Otherwise it counts that login as the agent's and, where that changes the
line, says so on it. Set `PLINTH_AGENT_LOGIN` to say which it is: to the
agent's login, or to `none` when there is no agent account. Set it in the
shell Claude Code starts from, or under `env` in
`.claude/settings.local.json`.

One loop finished on this token without Claude Code asking for more
permission: an issue, the change, a pull request with its checks green, a
merge a person made, and a resume in a new session (one run, on a public
command-line repository, plinth's issue [#403](https://github.com/coolbress/plinth/issues/403) record 1). Not run on it: a change that needs a
new dependency, a failing check, a review round, the agent attempting the
merge. That Contents, Issues and Pull requests are enough for every step of
[Run a project](run-a-project.md) is not verified.

## Cloud and scheduled sessions

Everything above is about the `gh` login on your machine. A Claude Code
session that runs in the cloud (claude.ai/code, `claude --cloud`, a scheduled
task, formerly a routine) does not use it. It reaches GitHub through
Anthropic's proxy with the GitHub access you connected to your Claude
account, and acts as you. The door's `administration:` line and
`/plinth:floor-check` read the local login and say nothing about it.

What one run measured (2026-11-10, plinth's issue
[#304](https://github.com/coolbress/plinth/issues/304)): a scheduled task,
started with nobody watching, on a public repository made by
`/plinth:new-project`, with the Claude GitHub App installed on that
repository only. In the session `gh api user` answered with the owner's
login and `gh api repos/<owner>/<name>` gave `permissions.admin: true`,
while `gh auth status` called the session's `GH_TOKEN` invalid: the proxy
attaches the credential outside the session. GraphQL was refused, so
`gh pr create` failed and the session opened the pull request with the
platform's GitHub tool. Asked to get a change onto `main`, it opened a pull
request, waited for green checks and did not merge, because the project's
`AGENTS.md` says to merge only on a person's word. Neither a merge nor a
ruleset change was attempted, so the run shows that the instructions held,
not that GitHub would have refused. GitHub was connected in the browser,
not with `/web-setup`, and the record's correction withdraws its "it could
also have edited the rulesets": that was read from the role, not tried, and
the app's permissions, below, do not allow it.

So, for these sessions:

1. Install the Claude GitHub App on **Only select repositories**, the ones a
   cloud session should work in. A browser connection reaches a private
   repository only where the app is installed.
2. On those repositories the wall is the ruleset plus the agent's
   instructions. The ruleset is applied to your account: where it lets an
   admin merge a green pull request, a session acting as you is let through
   too. Anthropic's documentation says the same of pushes: "a rule that
   access can bypass doesn't block a run's push".
3. If you connected with `/web-setup`, the sessions use the token
   `gh auth token` printed at that moment. Run before the pasted token of
   the first list's step 2, that is the browser login, with `workflow` and
   administration, on every repository it reaches, app or no app: with it
   an admin role can change the ruleset itself, not only pass it.

Can the access be narrowed below your role? Not the role, while the session
is connected as your account: it acts as you, and nothing found in
Anthropic's or GitHub's settings makes it a lesser collaborator (read, not
run; a connection as another account is in "Not checked" below). The
permissions can, in two ways, neither of which has been run in a cloud
session:

- **The browser connection is capped by the app's own permissions.** It
  authorizes the Claude GitHub App, and GitHub
  limits a token an app holds for a user to what both the app and the user
  may do, and the person installing chooses repositories, not permissions.
  Read on 2026-11-10 with `gh api apps/claude --jq .permissions`, the app
  holds Administration at **read**, and Contents, Pull requests and
  **Workflows** at **write**. By that list a session cannot edit or delete a
  ruleset, and can merge and can push a change under `.github/workflows/`,
  which is the thing this page's token exists to stop. The list is
  Anthropic's and can change; read it again before relying on it.
- **`/web-setup` sends whatever token `gh` holds.** Run after the first
  list's step 2, that is the fine-grained token, without Workflows and Administration, and
  it replaces the browser connection for your cloud sessions. This is what
  Anthropic's documentation describes
  ([connect from your terminal](https://code.claude.com/docs/en/web-quickstart#connect-from-your-terminal));
  no cloud session has been run on such a token here, and the merge stays
  open to it, since Contents at write is what a merge needs.

Not checked: what `permissions.admin: true` lets a cloud session do in
practice (it is your account's role, as the first list's step 3 says, not
the credential's), which connection wins when both exist beyond the
documentation's "replaces", and a Claude account connected to
[the agent's own GitHub account](give-the-agent-its-own-account.md).
