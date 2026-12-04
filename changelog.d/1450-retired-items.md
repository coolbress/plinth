### Added

- `/plinth:floor-check` says where a repository still carries something
  plinth or plinth-template retired: a file such as `scripts/heavy.sh`, which
  v1.55.0 of the template stopped rendering, or a line that still calls a
  retired script, setting or command. Each is an INFO with the release that
  retired it and what to do, on any repository; it is not counted, changes no
  other line or the exit status, and deletes nothing. The short report says how
  many places in one line. The list is `scripts/retired-items.json`, described
  in `docs/reference/retired-items.md`, and a release stops when a file the
  template's render no longer has, or a plinth script that render named, left
  without an entry (#1450).
