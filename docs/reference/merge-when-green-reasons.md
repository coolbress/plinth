# merge-when-green reasons

`scripts/merge-when-green.sh` stops in about fifty places. Each stop prints
one or more `STOP: <sentence>` lines, written for a person and reworded when
they can be clearer, and exits 1. Right after them, on stderr too, every stop
prints one line for a program to read:

```text
reason: <token>[ <key>=<value> ...]
```

A caller that acts on why the helper stopped (a merge queue, a wrapper in
CI, an agent's loop) reads this line, not the sentence. The sentence, the
`causes:` lines, stdout and the exit status are what they were before this
line existed.

- **One line per stop**, after the `STOP:` lines: the last line the stop
  writes on stderr.
- **No line otherwise.** A run that merges prints none. `--round` prints
  none for its own result, the exit 1 that asks for `--row` included; only a
  stop before it (the pull request cannot be read, for example) prints one.
  A usage error (exit 2) prints none. After a merge, a failed code-scanning
  analysis on the base branch exits 1 with a `FAIL:` line and no `reason:`
  line: the pull request is merged, so it is not a stop.
- **The token says what kind of stop it is.** Stops that ask the same thing
  of the caller share one token.
- **A value is `key=value`**, only where a caller acts on it, and only as one
  plain shell word (letters, digits and `._/@+-`). A value that cannot be
  written so is left out, and the key is then missing from the line.
- **A token is never renamed or reused** once released; a new kind of stop
  gets a new token. A caller reads a token this page does not list as
  "stopped, reason not known".
- **Exit status:** 1 for every stop, as before.

`tests/merge-when-green-reasons.sh` holds the released tokens: it fails when
one is renamed or removed from the table below.

## Tokens

| Token | Printed when | Keys | What a caller may do |
| --- | --- | --- | --- |
| `not-readable` | A read the run needs failed: the pull request, its head, base, title, branch, checks, inline comments, description, author, Actions runs, e2e runs, the base's tip, or whether the head is behind. | none | Run it again later; if it stops the same way, read the `STOP:` line and fix the access. |
| `setup-missing` | A file the helper needs beside it is missing (`scripts/lib/shell-word.sh`). | none | Restore the checkout; do not retry as is. |
| `not-open` | The pull request is not open (merged or closed). | `state` | Nothing to merge; read `state`. |
| `review-unanswered` | A top-level inline comment has no reply, before the checks or just before the merge. | none | Fix, answer or move each finding, reply on its thread, then run it again. |
| `checks-red` | A check on the head finished and is not green, or a neutral `CodeQL` outside the Dependabot exception. | none | Fix what failed, or re-run a check that failed on something the change does not touch; then run it again. |
| `checks-skipped` | Every check on the head that is not green was skipped, not run: a job whose `if:` is false on a pull request (#1496). A skipped check is not a pass; beside a failed one the stop is `checks-red` and names the skipped ones too. A skipped check `N` that a check named `N / <job>` of the same workflow on the head, started after it or still pending, answers is not counted here: a calling job skipped by an edit to a closed pull request and run again on reopening (#1500). | none | A re-run is skipped again: move the job to a workflow that runs only on a push to the default branch (or on a tag), so a pull request has no check for it; then run it again. |
| `checks-pending` | Every check not green is still pending once the wait ended: it ran out (`MERGE_CHECKS_WAIT`), or a read of the checks failed and ended it early. | none | Run it again later, or read why the check waits. |
| `check-job-hung` | A pending check's Actions job stays in progress after its run completed. | `run`, `job` | Re-run that job (`gh run rerun <run> --job <job>`), then run it again. |
| `no-checks` | No check is reported on the head. | none | Read why CI did not start; push or re-run it. |
| `no-reviewer` | The head has no `third-party / review` check and `--no-reviewer` was not given. | none | Ask the person whether to merge without a reviewer. |
| `conflict` | The pull request has a merge conflict with its base. | none | Resolve it in a new commit on the branch, then run it again. |
| `description-empty` | The description is empty (it becomes the squash commit). | none | Write the description, then run it again. |
| `refused-by-host` | GitHub refused the branch update (`--update`) or the merge. | none | Read the `STOP:` and `causes:` lines; a head that moved is read again before another run. |
| `merge-reserved-to-admin` | GitHub refused the merge, and this login can never bypass the ruleset that restricts updates to the base branch. | none | Do not retry; the person merges. |
| `update-not-seen` | GitHub accepted `--update`, but the head did not move in time (`MERGE_UPDATE_WAIT`). | none | Run it again once the head has moved. |
| `head-moved` | After `--update`, the head's first parent is not the head read before: a commit was pushed besides the update. | `head` | Read the new head, then run it again. |
| `behind-again` | With `--update`, the head is behind its base again just before the merge: something merged meanwhile. | none | Run it again with `--update` once nothing else is merging. |
| `expect-head-differs` | With `--expect-head`, the head is not the expected one, nor it with merges of the base alone. | `head` | Show the person what changed (`git diff <expected> <head>`); do not merge on the old word. |
| `expect-head-unknown` | With `--expect-head`, the comparison could not be made (a fetch or a read failed). | `head` | Run it again; unknown is not the same, so do not merge without the comparison. |
| `expect-base-differs` | With `--expect-base`, the base is not the expected one when the run starts; or, with `--expect-head`, the pull request was retargeted before the merge. | `base` | Show the person the pull request with its base now (`base`), and ask again. |
| `base-rewound` | With `--expect-head`, the base no longer holds a commit an accepted merge of it brought in. | `base` | Show the person the base's history; do not merge on the old word. |
| `release-e2e-not-green` | On coolbress/plinth, a `chore(release): vX.Y.Z` pull request has no green `e2e` run on its head from a `release/v*` branch. | none | Run or wait for the `e2e` run, then run it again. |
| `release-gate-rerun-failed` | On coolbress/plinth, `ci / release-gate` is red and could not be re-run from here. | none | Re-run it from the pull request's Checks tab, then run it again. |

`head` is the head the run read and compared; `base` is the pull request's
base branch as the run read it last; `state` is GitHub's word for the pull
request (`MERGED`, `CLOSED`); `run` and `job` are the Actions ids.
