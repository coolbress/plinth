### Added

- `floor-check records --all` reads the edit history (#1231): a home path in
  a live revision of an issue's, a pull request's or a conversation
  comment's history, or in such a comment's current body, is an
  experimental WARN (FC-R16). Review comments on lines are not read. The line
  gives the record, the revision's date and the form, never the name. Its
  fix is a person's, in the web UI (Delete revision), and the check sends
  only queries. It comes before the reversible rows. A history longer than
  one page is not verified.
