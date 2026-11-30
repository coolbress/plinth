### Security

- The public write gate `floor-check` will send pull-request bodies and
  record appends through (#1293), not yet called by any write:
  - Every rule that matches a name, a path or a value shares one boundary,
    letters, digits and hyphens, so Markdown emphasis, a code span, brackets
    or quotes no longer hide a home path or another repository's slug, before
    the name or after a home path's prefix.
  - A value from the machine area is kept from two characters, so a
    two-character folder of a machine path is refused.
  - Text GitHub renders as another character is refused: an HTML entity, a
    backslash escape, and any character outside printable ASCII and the
    checker's own text (invisible, fullwidth or look-alike characters).
  - A home path whose prefix starts with `/` is read after a letter too
    (`/mnt/c/Users/…`, `/var/home/…`).
  - The text is read again as GitHub shows it, so emphasis or a code marker
    inside a word (`ali**c**e`) and a doubled `/` in a path hide nothing.
  - A slug in the query or fragment of a link into the audited repository is
    read.
