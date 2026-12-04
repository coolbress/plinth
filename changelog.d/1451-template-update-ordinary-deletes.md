### Fixed

- `/plinth:template-update` on GitHub no longer lets an ordinary update
  delete a file the project changed without a word (#1451). copier deletes
  a file the newer template no longer renders even when the project changed
  it, with no conflict and exit 0. The plan used to list such a file as
  merged into the project's changes, and the pull request listed it as
  merged cleanly. Now the plan compares each file the update deletes with
  the template's render of the recorded answers at the recorded tag, as an
  archetype move already does, and lists the ones that differ on their own.
  `--apply` first runs the update on a copy, as the plan does, and stops
  before writing anything until each such file is named once with
  `--keep <path>` (restored after copier as the project's own) or
  `--drop <path>`. The description says what became of each. If that render
  fails while a file is deleted, the plan and `--apply` stop. An update
  that deletes no changed file reads as before; its `--apply` now runs
  copier once more on a copy, and copier failing there stops it before a
  worktree exists. If copier then deletes a file in the worktree that it did
  not delete on the copy (an `--answer` the copy ran without can do that),
  `--apply` stops before committing. A file deleted on the person's word is
  no longer listed as merged cleanly, in a move's description too. GitLab is
  unchanged: its plan does not run the update on a copy.
