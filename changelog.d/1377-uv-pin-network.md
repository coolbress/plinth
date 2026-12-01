### Fixed

- plinth's own CI: `tests/uv-pin.sh` no longer turns a pull request red when
  uv's release checksum cannot be downloaded for the network's reasons
  (#1377). The download retries over a longer window and says curl's error.
  On a pull request an unread checksum is a warning and "not verified"; on the
  push to main a merge makes, and on a local run, it still fails. A checksum
  that differs, or a version with no release, fails everywhere.
