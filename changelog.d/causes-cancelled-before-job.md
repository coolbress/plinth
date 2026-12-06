### Fixed

- `scripts/merge-when-green.sh`'s `causes:` lines name a run cancelled before
  its first job, read from the head's Actions runs: such a run has no check
  run, so a refused merge read "none of the three known ones found" (#1469).
  A cancelled run is named even when a newer run of the same workflow on the
  head passed, and a read of the runs that fails says so.
