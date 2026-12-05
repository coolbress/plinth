### Fixed

- `scripts/clean-worktrees.sh` no longer keeps a merged worktree for an
  ignored `dist/` alone: `uv build`, or a JavaScript build, writes it again,
  so it now counts with the caches and goes without `--ignored-ok` (#1472).
  A tracked or untracked `dist` still holds the worktree back, and so does an
  ignored `dist/` that holds any mark of a repository at any depth (`.git`,
  `HEAD`, a pack, a folder named `objects` or `refs`, another version
  control's folder, in any case) or that cannot be read whole.
