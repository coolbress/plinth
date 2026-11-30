### Changed

- A `floor-check records` run prints at most 3 questions in all (#1109).
  When the records are read, CHANGELOG.md's questions (FC-R06, FC-R07) have
  one slot and records-check.py's (FC-R03, FC-R04) the rest, which `floor-check`
  passes as `records-check.py --questions N`; the rest are one "N more for a
  later run" line. While questions are left, the window is kept, so their
  records are read again; after `--all`, the next run reads every record. Before, each read had its own 3, so a run could
  show 6.
