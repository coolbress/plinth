### Added

- `/plinth:template-update`, when there is nothing to update because the
  project records the template tag the installed plinth pins, now reads
  plinth-template's latest release once and says more (#1445). If that
  release is newer, it names the tag, says this plinth does not move a
  project past the pinned one, and says the tag reaches the project with a
  plinth release that pins it. It also gives the commands to run once that
  release is out: `claude plugin marketplace update plinth`,
  `claude plugin update plinth@plinth`, `/reload-plugins`, then
  `/plinth:template-update`. If the read fails, it says newer releases were
  not checked. A draft, a pre-release or a tag that is not `vX.Y.Z` is never
  named. The exit status and everything written are unchanged, and so is
  the answer when the pinned tag is the newest.
