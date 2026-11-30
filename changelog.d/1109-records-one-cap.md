### Changed

- A `floor-check records` run prints at most 3 questions in all (#1109):
  CHANGELOG.md's (FC-R06, FC-R07) first, then records-check's (FC-R03,
  FC-R04) in the room left, which `floor-check` passes as
  `records-check.py --questions N`. Before, each read had its own 3, so a
  run could show 6.
