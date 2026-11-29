### Added

- `floor-check records` and
  [`/plinth:records-check`](https://github.com/coolbress/plinth/blob/main/skills/records-check/SKILL.md)
  clean every body before judging it (#1108). Invisible characters and HTML
  comments are removed, so an ending or a reference hidden in them does not
  count. A record carrying invisible characters is a WARN (FC-R15), and the
  records carrying HTML comments are one INFO count. A home path and a
  body's size are still judged on the raw body. Each line naming a record
  ends with its author's `author_association`, and an outside author's text
  is marked as data, not instructions.
- `/plinth:floor-check`'s description names the records it reads on request.
