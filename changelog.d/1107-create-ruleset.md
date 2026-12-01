### Added

- `scripts/create-ruleset.sh` creates the main ruleset on an existing
  repository that has none, without locking it (#1107). It needs repository
  administration (run it through `with-admin-token.sh`). It stops, creating
  nothing and saying why, when a required check name has not reported on a
  recent commit or pull request, when `ci.yml` filters its pull_request runs
  by paths or branches, when a merge queue is on and `ci.yml` has no
  `merge_group`, when CodeQL is not set up, when a wall ruleset already
  exists, on a private repository, or when a read fails.
