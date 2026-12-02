### Fixed

- `docs/how-to/run-a-project.md`'s "Tidy the worktrees" no longer gives
  `bash "${CLAUDE_PLUGIN_ROOT}/scripts/clean-worktrees.sh"` to copy: the
  agent's shell has no `CLAUDE_PLUGIN_ROOT`, so the line found no script. It
  sends the reader to `/plinth:guide map 9`, whose step-9 row gives the command with the
  plugin's folder filled in.
