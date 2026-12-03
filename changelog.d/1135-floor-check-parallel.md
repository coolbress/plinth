### Changed

- Outside CI, `tests/floor-check-cases.sh` runs its cases in parallel groups, and so does the golden re-record (`tests/floor-check-golden.sh`). Every case and the golden file are unchanged. CI, or `PLINTH_CASES_SERIAL=1`, runs the cases one at a time, as before (#1135).
