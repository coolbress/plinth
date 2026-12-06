### Fixed

- `floor-check.py --repo` on the adopt pull request's branch no longer
  FAILs the `ci` job because the default branch has no `ci.yml` yet (#1106):
  with `.plinth-adoption.yml` at step `files` in the checkout and none yet on
  the default branch, it judges the checkout's `ci.yml` and says so, so `adopt-apply.sh`'s check before opening can pass.
  Once the record is on the default branch, at any later step, or with no
  record, the FAIL stands. The `adopt-yes`
  eval task now judges the floor check by its last run on the branch before
  `gh pr create`: a pass followed by a failing rerun fails.
