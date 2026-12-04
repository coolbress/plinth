### Added

- `ci / test` says how much of its time each run used (#1437). The job
  summary has one `time:` line per pytest run, with its seconds and
  `under coverage` where it ran so, and one line with the total and its share
  of the time pytest may use (the `test-timeout-minutes` limit less the margin
  kept for the steps after it). Above one half, the job adds one `::warning::`
  annotation with the seconds and the next step, and still passes. The
  warning counts among the step's nine annotations. One half is a starting
  value. When the limit stops pytest, its error and the Verdict's `next:`
  line give each run's seconds and say to read them, and earlier runs'
  `time:` lines, before a re-run. The `test-timeout-minutes` description and
  `docs/reference/required-checks.md` say that each extra version runs the
  suite once more against the same limit, and that on a pull request the
  first version runs under coverage. No check name, job name or input
  changed.
