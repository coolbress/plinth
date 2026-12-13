### Fixed

- `floor-check records` finds when a convention written early in the history started much sooner: its slowest history search now reads only the commits up to the first one a plain search found, so a convention adopted late still takes longer. On a history of some 900 commits that search passed its two-minute limit, so a run took more than 17 minutes and could report a convention's cut-off as `not read`, which judges every older record. The dates it finds are the same (#1109).
