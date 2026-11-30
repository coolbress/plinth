### Added

- `floor-check records` names a record that names a private repository of
  the same owner while the audited one is public, or one that does not
  exist or is not visible to this login (#1231). This is an experimental
  WARN (FC-R17), placed before the reversible rows. The repository's name
  is never printed, only the records. A repository of the same owner is
  read with `GET repos/<owner>/<name>` alone, the one widening of the
  one-repository gate. Other owners' repositories are counted, never read.
  github.com's own paths are not taken for owners, and the owner's missing
  `.github` is an INFO.
