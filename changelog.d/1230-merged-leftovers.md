### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  `--credentials` lists what merged work left on this machine, as
  experimental lines (#1230): remote-tracking refs for branches the remote
  deleted, with the `fetch.prune` state (FC-G13); local branches whose pull
  or merge request merged them, judged by the request, not
  `git branch --merged` (FC-G14); and worktrees on such branches (FC-G15).
  Each item has its own command; nothing is removed for the person, and a
  worktree with changed files is a question, not a remove line.
