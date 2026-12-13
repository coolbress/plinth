### Fixed

- `floor-check records` reads GitHub's answers as UTF-8 whatever the machine's locale, and a connection dropped while it reads is a record not read instead of a crash (#1109).
