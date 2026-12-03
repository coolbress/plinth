### Fixed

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
