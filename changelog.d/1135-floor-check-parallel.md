### Changed

- `tests/floor-check-cases.sh` runs its cases in parallel groups inside one of the machine's heavy slots, and so does the golden re-record (`tests/floor-check-golden.sh`), with every case and the golden file unchanged; `PLINTH_CASES_SERIAL=1` runs them one at a time as before (#1135).
