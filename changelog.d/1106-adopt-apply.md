### Added

- `scripts/adopt-apply.sh` applies an adopt plan the person approved (#1106).
  It renders the template again with the same answers and builds the plan
  again; a plan that is not the approved one byte for byte writes nothing.
  Before writing, it stops on a new path that exists on disk (tracked,
  ignored or untracked) or lies under a symlinked folder. On one branch,
  `plinth/adopt`, it adds the template's new files and `.plinth-adoption.yml`,
  untracks the tracked `.env` files (kept on disk), commits once, checks the
  commit holds only that, and runs `floor-check.py` on the branch. It opens
  nothing: when the check passes it prints the push and `gh pr create` lines,
  with the body the plan showed. `adopt-preview.sh` takes `--name`, `--owner`,
  `--license` (the package folder is named after the project) and `--keep`;
  `adopt-plan.py` takes `--paths`.
