### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  re-reads the merge setting the door turns on that deletes a merged
  request's source branch (FC-E36, experimental, #1232): on GitHub
  `delete_branch_on_merge`, a WARN when it was turned off on a repository
  the door made; on GitLab `remove_source_branch_after_merge`, an INFO with
  the command that turns it on.

### Changed

- `/plinth:new-project` on GitLab now turns on deleting a merged request's
  source branch (`remove_source_branch_after_merge`) with the other merge
  settings, and reads it back (#1232).
