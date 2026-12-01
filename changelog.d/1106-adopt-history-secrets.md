### Added

- `scripts/adopt-history-secrets.sh` reads the secrets in a repository's
  history before adopting plinth's template (#1106), the way the adopt pull
  request's `ci / secrets` will: `gitleaks git --redact` at the version
  `python-ci.yml` pins. Each finding is named by file, commit and rule, never
  its value, with "revoke it at its issuer first". It does not run on a
  repository plinth made, says when gitleaks is missing or another version,
  and runs no filter or textconv driver the repository configures.
