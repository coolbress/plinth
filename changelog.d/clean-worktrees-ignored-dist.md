### Fixed

- `scripts/clean-worktrees.sh` no longer keeps a merged worktree for an
  ignored `dist/` alone: `uv build`, or a JavaScript build, writes it again,
  so it now counts with the caches and goes without `--ignored-ok` (#1472).
  A tracked or untracked `dist` still holds the worktree back, and so does a
  repository inside an ignored `dist/`, which the list cannot show.
