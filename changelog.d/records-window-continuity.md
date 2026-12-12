### Fixed

- `floor-check records`: in a window, a parent outside it that a child inside names in `## Parent` (or as its GitHub parent) is read by number and asked about; one that cannot be read is not verified and keeps the window. FC-R03 is not verified in a window, never a pass, since a child outside it that names its parent only in its own `## Parent` cannot be found; `--all` reads them (#1339).
- `floor-check records`: a run that leaves questions for a later run keeps the window, and the next run now asks first the questions the last one did not show, so a fourth question is asked even when the first three are left unanswered. The state file keeps the shown questions as short hashes, no text (#1339).
