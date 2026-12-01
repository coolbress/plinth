### Fixed

- plinth's own CI: `tests/uv-pin.sh` no longer turns a pull request red when
  uv's release checksum cannot be downloaded for the network's reasons
  (#1377). The download retries over a longer window and says curl's error.
  On a pull request an unread checksum is "not verified"; on a push to main, a
  release or a local run it still fails, and a checksum that differs fails
  everywhere.
