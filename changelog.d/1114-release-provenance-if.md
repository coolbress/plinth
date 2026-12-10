### Changed

- `floor-check --standards` reads a signing step's and its job's `if:` in `release.yml` (FC-C31): an `if:` that is never true makes the step no step, plinth-template's guard is resolved from the repository's visibility and owner, and any other `if:` is not verified rather than a PASS; a `uses:` key outside a step (under `env:` or `with:`) is no signing step (#1114).
