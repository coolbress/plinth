### Fixed

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads CODEOWNERS line by line, as GitHub applies it (#1275). A line whose
  only owner with write is one person is named, since that person's own
  change there cannot merge. With no CODEOWNERS file, no file needs a code
  owner, so it no longer suggests `one-person`. A line with a team or a
  pattern it does not follow is not verified. The CODEOWNERS example in
  [add a second person](https://github.com/coolbress/plinth/blob/main/docs/how-to/add-a-second-person.md)
  names both people on `/.github/`.
