### Fixed

- `tests/install-smoke.sh`, which `ci / install` runs, no longer fails on a
  Claude Code that lists plugins of its own under the marketplace id
  `builtin` (#1248). Claude Code 2.1.332 lists four in an empty
  configuration, which no `plugin install` brought. The test prints them as
  information and does not count them as missing, unclean or left behind.
  Every other plugin is checked as before.
