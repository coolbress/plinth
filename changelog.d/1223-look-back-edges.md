### Fixed

- `/plinth:guide`'s look back line (#1223): a tag counts by when it was
  made (an annotated tag's own date), so one made after the last look back on
  an older commit makes a look back due; a search crowded by other titles
  says the last look back is not read, rather than "no look back yet"; and
  with the first merge not read, the merges read still count from the oldest
  of them, and the line says so.
