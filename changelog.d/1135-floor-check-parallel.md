### Changed

- Outside CI, `tests/floor-check-cases.sh` runs its cases in parallel groups inside one of the machine's heavy slots, and so does the golden re-record (`tests/floor-check-golden.sh`). Every case and the golden file are unchanged. They can now wait for a slot and exit 75, like a test run through `scripts/heavy.sh`. A caller that already holds a slot sets `PLINTH_HEAVY_HELD=1`. CI, or `PLINTH_CASES_SERIAL=1`, runs the cases one at a time, as before (#1135).
