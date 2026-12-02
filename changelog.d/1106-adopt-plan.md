### Added

- `scripts/adopt-plan.py` builds the adopt plan, the adopt pull request's
  body and its `.plinth-adoption.yml` from `floor-check.py --format json` and
  `adopt-preview.sh`'s lines (#1106). The plan shows the body and the record
  byte for byte as they will be sent, the tracked `.env` files to untrack
  (never delete), and the archetype to confirm. The body is the change map,
  each open item's id with the checker's own name for it, and fixed sentences:
  no message the checker printed and no result from the machine area. Each
  file left untouched is kept as `deliberately-different` when a check reads
  it. Unsure (a path leaving the repository, a preview cut short, JSON that is
  not floor-check's), it prints nothing. It writes nothing; the skill does not
  call it yet.
