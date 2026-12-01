### Added

- `scripts/adopt-preview.sh --archetype <archetype>` previews adopting
  plinth's template on a repository plinth did not make (#1106). It renders
  the template at the door's pin into a temporary folder and lists each path
  as new, already there (left untouched), or a leftover candidate (a workflow
  of the repository's own the template does not render), with one summary
  line. "Already there" means tracked by git. It writes nothing, and stops
  without rendering when the working tree has changes or a file is marked
  assume-unchanged or skip-worktree.
