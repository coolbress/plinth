### Added

- `scripts/create-ruleset.sh` creates the main ruleset on an existing
  repository that has none, without locking it (#1107). It needs repository
  administration (run it through `with-admin-token.sh`). It stops, creating
  nothing and saying why, when a required check name has not reported from
  GitHub Actions on a recent commit of the default branch or a pull request
  merged into it; when `ci.yml` has no pull_request trigger, filters its
  pull_request runs (paths, branches, or types without synchronize), or is in
  a form it does not read for certain; when a merge queue is on and `ci.yml`
  has no `merge_group`; when CodeQL is not set up; when a wall ruleset already
  exists; on a private repository; or when a read fails.
