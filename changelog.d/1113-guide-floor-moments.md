### Added

- `/plinth:guide` names `/plinth:floor-check` at two moments the person is
  already deciding something (#1113), in one `floor-check:` line. After a
  plinth update, when floor-check's last note on this machine recorded
  another plinth version, it suggests a re-run. Before a release, on a
  `release/v` or `chore/release` branch, or with `map release`, it suggests
  `floor-check records`.
  floor-report's note now records the plinth version it ran on. No hook runs
  anything.
