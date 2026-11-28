### Fixed

- `tests/skill-size.sh` measures a skill description written as a plain
  scalar continued on indented lines as the whole folded text, not its first
  line only, and fails a description form it does not read (a quoted scalar
  continued on another line, a flow form, a tag, an anchor or an alias, on the
  key's line or the next) with
  the skill's name instead of measuring it short (#1273).
