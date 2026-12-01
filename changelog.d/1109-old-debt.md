### Added

- `floor-check records` counts records from before a convention as old
  debt (#1109). Each convention rule (the ending, the criteria heading, the
  AI trailer) applies from the first commit that added any spelling of its
  text the checker reads as the same (case, spacing, the emphasis it strips)
  to any file, found with `git log -S` in this checkout; an issue
  closed or a pull request merged before it is one "old debt: N" line
  instead of a finding or a question. A shallow clone, a rule also read
  from the owner's `.github` repository, or a failed read gives that rule
  no cut-off, so every record is judged. Fact checks have none.
