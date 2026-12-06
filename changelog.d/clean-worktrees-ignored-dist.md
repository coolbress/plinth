### Fixed

- `scripts/clean-worktrees.sh` no longer keeps a merged worktree for what
  `uv build` wrote: an ignored `dist/` holding only regular files named
  `*.whl` or `*.tar.gz`, directly in it, now goes without `--ignored-ok`
  (#1472). An ignored `dist/` holding anything else (a folder, a link, a file
  of another name), and a tracked or untracked `dist`, hold the worktree back
  as before.
