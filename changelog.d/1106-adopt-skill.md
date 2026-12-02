### Added

- `/plinth:adopt`: for a GitHub repository plinth did not make, it shows the
  plan for plinth's missing files (new files only), and after the person's
  yes makes one branch and one commit, runs floor-check on it again and opens
  the pull request. It never merges and never goes back for the person.
  `/plinth:floor-check` stays read-only: for such a repository its last
  question names `/plinth:adopt` (#1106).
- The adopt pull request's body says why `ci / diff-size` and `ci / deps`
  are expected to fail on it.
