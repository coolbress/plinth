### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads the issue and pull-request records as an area, `floor-check records`
  (#1108): it runs `scripts/records-check.py` and gives its lines as FC-R ids
  (home paths FC-R01, endings FC-R11, references and body size FC-R12, the
  trailer FC-R13 and unticked criteria FC-R14). `--since <date|commit>`
  judges only the records updated since then. The trailer and criteria
  lines come only with `--all`. The default run and CI never read the
  records; the report says where they are read.
