### Fixed

- `floor-check records`: in a window, a parent outside it that a child inside names (in `## Parent`, or as its GitHub parent) is read by number and asked about; one that cannot be read is not verified and keeps the window. An open child outside the window is found among the open issues, so a parent with one is not asked to be closed. FC-R03 is not verified in a window, never a pass, since a closed issue outside it that names its parent only in `## Parent` is not read; `--all` reads them (#1339).
- `floor-check records`: the next run asks first the records questions not shown yet (those on CHANGELOG.md keep their one slot), so a fourth question is asked even when the first three are left unanswered. The state file keeps the shown questions as short hashes, no text (#1339).
