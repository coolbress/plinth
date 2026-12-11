### Fixed

- `floor-check records`: a convention rule whose text first entered the history in a merge commit itself (a conflict resolution, or an edit made during the merge) now takes that merge's date as its cut-off, instead of a later commit touching the same text; issues closed in between are judged again instead of counted as old debt (#1379).
