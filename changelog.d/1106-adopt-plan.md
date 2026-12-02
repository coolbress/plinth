### Added

- `scripts/adopt-plan.py` builds the adopt plan, the adopt pull request's
  body and its `.plinth-adoption.yml` from `floor-check.py --format json` and
  `adopt-preview.sh`'s lines (#1106). The plan shows the body and the record
  byte for byte as they will be sent, the tracked `.env` files to untrack
  (kept on disk, never deleted), and the archetype to confirm. The body is
  the change map (new, unchanged, untracked only, retirement candidate), a
  reason for each file the pull request adds (its id and the checker's own
  name for it), the checker's other open items named as still open, and
  fixed sentences: no message the checker printed and no result from the
  machine area. A file left untouched is kept as `deliberately-different`
  when its id is `<path> present` and keepable. Unsure (a path leaving the
  repository, a preview cut short or rendered for another archetype, JSON
  that is not floor-check's, a folder git cannot list), it prints nothing.
  It writes nothing; the skill does not call it yet.
