### Fixed

- GitLab's `diff-size` no longer passes when it could not compare the
  changes to the checks (#1127). A git call that failed there was a WARN and
  the job stayed green; now, as on GitHub, it fails with a line naming the
  call, and so does the comparison stopping for any other reason. When the
  diff itself could not be computed, that line stays the cause and the
  comparison is "not yet confirmed".
