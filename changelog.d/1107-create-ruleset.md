### Added

- `scripts/create-ruleset.sh` creates the main ruleset on an existing
  repository that has none, without locking it (#1107). It needs repository
  administration (run it through `with-admin-token.sh`). It stops, creating
  nothing and saying why, when a required check name has not reported from
  GitHub Actions on a pull request merged into the default branch that ran
  the very `ci.yml` the branch holds now (what ran on pull requests is what
  the ruleset waits for); when `ci.yml`'s caller job is not `ci` calling
  plinth's `python-ci.yml`, or carries an `if:` or a `name:`; when the repository allows none of the
  ruleset's merge methods (squash); when `ci.yml` has no pull_request trigger, filters its
  pull_request runs (paths, branches, or types without synchronize), or is in
  a form it does not read for certain; when a merge queue is on and `ci.yml`
  has no `merge_group`; when CodeQL is not set up; when a wall ruleset already
  exists; on a private repository; or when a read fails.
  Before writing it names the checks that become required and the pull
  requests that showed them; its last line after writing is the command that
  removes the new ruleset, for when a required check never reports on the
  next pull request.
