### Added

- `/plinth:guide` says why a plinth check failed on a pull request (#1371):
  under the first failing plinth check it prints `cause:`, the check's own
  last annotation titled with its name (from v2.47.0 a failing plinth job
  ends with one, saying what failed and the next step), above the
  `gh run view --log-failed` line. With an older pin, or a read that fails,
  the line is left out.
