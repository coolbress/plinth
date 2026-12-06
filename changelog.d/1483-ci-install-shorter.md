### Changed

- The eval suite's grade builds and tests a run's tree only when its task's kind reads that result (`test`, `checked`, `merge`) or the run changed a file. The summary's Checks pass and Tests weakened columns count the other runs apart, as "(N not built)". Every pass is graded as before (#1483).
- In CI, `tests/floor-check-cases.sh` runs once, inside `tests/floor-check-golden.sh`, in groups. That run now also fails on a failing case (#1483).
