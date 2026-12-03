### Fixed

- `scripts/merge-when-green.sh --expect-base <name>`, given with
  `--expect-head`: the pull request's base branch at the run's first read
  must be `<name>`, the base the person was shown. A pull request retargeted
  before the run starts stops before any wait or update, naming both
  branches; until now the run took whatever base it first read as the one to
  hold to. Without `--expect-base` nothing changes. The option without
  `--expect-head`, given twice, or with a name that is empty or starts with a
  dash is a usage error (#1405).
