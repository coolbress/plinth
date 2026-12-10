### Changed

- `floor-check records` starts with the project story, in chat only: purpose, direction, decisions in force, open threads and recent changes since a named commit, each line quoted from a record and citing it; 10 lines, or up to 40 with `--story all`. The next run re-checks the decisions the story showed: one a later issue reversed leaves it with an INFO, a `Decided` line gone with nothing saying so is a WARN (FC-R09, experimental). The state file keeps only the anchor commit and those ids (#1109).
