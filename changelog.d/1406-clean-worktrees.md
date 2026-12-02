### Added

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
