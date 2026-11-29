### Added

- [When to stop](https://github.com/coolbress/plinth/blob/main/docs/how-to/configure-the-third-party-reviewer.md#a-first-row-finding-that-repeats-its-kind)
  says what ends a run of first-row review findings of one kind: the next
  fix changes the design to a fail-safe default, and a feature that
  recommends an irreversible command starts from it.
  `scripts/merge-when-green.sh <n> --round --row irreversible` prints a line
  pointing there from round 4 on (#1315).
