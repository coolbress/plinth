### Added

- `floor-check records` counts records from before a convention as old
  debt (#1109). Each convention rule (the ending, the criteria heading, the
  AI trailer) applies from the commit that added its text, found with
  `git log -S` in this checkout; an issue closed or a pull request merged
  before it is one "old debt: N" line instead of a finding or a question.
  A shallow clone, or a convention from the owner's `.github` repository,
  has no cut-off, so every record is judged. Fact checks have none.
