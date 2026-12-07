### Changed

- `scripts/merge-when-green.sh` still stops on a skipped check, and now says why a re-run does not help. When the only checks not green were skipped, the stop names them, says a re-run is skipped again, and gives the fix: move the job to a workflow that runs only on a push to the default branch, or on a tag. It ends with the new token `reason: checks-skipped`. When a failed check sits beside a skipped one, the run keeps the "Fix what failed" line and `checks-red`, and also names the skipped check (#1496).

### Added

- `/plinth:floor-check` (experimental): FC-D11 warns about a job-level `if:` in a workflow that runs on `pull_request` or `pull_request_target`. It names the file, line and job, and the same fix (#1496).
