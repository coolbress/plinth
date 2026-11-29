### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  `--credentials` lists what merged work left on this machine, as
  experimental lines (#1230): remote-tracking refs for branches the remote
  deleted, with the `fetch.prune` state (FC-G13); local branches whose pull
  or merge request merged them, judged by the request, not
  `git branch --merged` (FC-G14); and worktrees on such branches (FC-G15).
  Each item has its own command; nothing is removed for the person. A
  command is only ever `git branch -d` or `git worktree remove` without
  `--force`, the forms git refuses while work is left, and a worktree not
  shown to hold nothing more (ignored files, its own refs or history, a
  missing folder) is a question, not a remove line.
