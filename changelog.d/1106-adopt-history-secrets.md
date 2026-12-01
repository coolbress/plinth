### Added

- `scripts/adopt-history-secrets.sh` reads the secrets in a repository's
  history before adopting plinth's template (#1106), the way the adopt pull
  request's `ci / secrets` will: `gitleaks git --redact` at the version
  `python-ci.yml` pins. Each finding is named by file, commit and rule, never
  its value, with "revoke it at its issuer first". It does not run on a
  repository plinth made from its first commit. It says "not verified" for a
  shallow or partial clone, a missing object, or a report it cannot read, and
  says when gitleaks is missing or another version. It runs no filter,
  textconv or signature program the repository configures, and follows no
  replace ref.
