### Fixed

- `ci / secrets` fails only on a secret in a commit the checked-out commit
  reaches: on a pull request, the base's history and the pull request's own
  commits (#1284). gitleaks still reads every branch and tag the checkout
  fetched. A secret only on another branch or tag is now a warning naming
  that branch or tag, on every run until it is removed, not a failure of
  every pull request. A pull request whose commit reaches it still fails; a
  branch with no pull request, or a tag, only gets the warning.
