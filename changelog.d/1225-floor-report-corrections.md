### Fixed

- The short `/plinth:floor-check` report (#1225):
  - Missing labels, and a fix to a record, get their own row, "I can do it
    now, on your word", with every command kept, and the last question asks
    for that word. Before, they went into the
    pull-request row, which creates no label, and their commands were dropped.
  - The note's folder keeps the owner and the repository apart: `a-b/c` and
    `a/b-c` no longer share one note. A `-`, `%` or `/` in a name is written
    `%2D`, `%25` or `%2F`, in the note, in `floor-check records`' state file
    and in the guide's read of the note. For a repository with a `-` in its
    name, the next run finds no earlier note once, and says nothing about
    what changed; the next `floor-check records` run finds no window and
    reads the last 90 days.
  - `--area`'s last line counts only that area's results.
  - `--all` and `--area` say first when the run stopped early.
