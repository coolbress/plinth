### Changed

- `floor-check records` reads a window by default (#1109). It reads the
  records updated since the last run without `--since` that read its whole
  window, whose start time it keeps in
  `~/.cache/plinth/github-<owner>-<repo>/records.json` outside the
  repository, or the last 90 days when there is no such file. An explicit
  `--since` leaves the file as it is. `--all`
  still reads everything. The state file moves forward only when no record
  in the window went unread. Issues are read with GraphQL's `filterBy.since`
  and pull requests newest first until a page reaches past the window; the
  search API is never used. `--since` also takes a UTC time.
