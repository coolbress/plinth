### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads three more things as experimental WARNs that `ci / floor-check`
  does not print (`--experimental`, #1114): a tracked file that holds
  secrets by what it is, or an `.npmrc` or `.pypirc` holding a token
  (FC-A29); a tracked notebook that keeps its outputs (FC-A30); and, with
  `--repo`, a licence that is not OSI-approved (FC-C29), which a private
  repository is not asked for.
