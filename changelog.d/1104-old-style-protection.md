### Changed

- On an adopted repository before its `wall_due`, `floor-check --repo` names
  old-style branch protection (#1104): with no ruleset, it reads
  `branches/<branch>`, which every login gets, and `protected: true` makes
  the protection line (FC-E12) a `review` for a person, in place of `later`,
  naming the read an admin login makes of what that protection enforces. Without an adoption record, at step
  `done` or past `wall_due`, no rules is still "the wall is down", a FAIL.
