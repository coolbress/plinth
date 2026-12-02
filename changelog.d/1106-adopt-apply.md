### Added

- `scripts/adopt-apply.sh` applies an adopt plan the person approved (#1106).
  It renders the template again and builds the plan again; the plan names the
  template commit and the answers (name, owner, licence), so a plan that is
  not the approved one byte for byte writes nothing. Before writing, it stops
  on a new path that exists on disk (tracked, ignored or untracked), or lies
  under a symlinked folder or a file. On one branch, `plinth/adopt`, it adds
  the template's new files and `.plinth-adoption.yml`, untracks the tracked
  `.env` files (kept on disk here), commits once, checks the commit holds
  only that, and runs `floor-check.py` on the branch; it runs no filter
  program of the repository's. It opens nothing: when the check passes it
  prints the push and `gh pr create` lines, with the body the plan showed;
  when it fails, or a step stops after writing, it leaves the branch and
  prints the way back (`git switch -f`, the branch's removal, the new files).
- `adopt-preview.sh` takes `--name`, `--owner` and `--license` (the package's
  folder is named after the project), prints them in its first line, and
  takes `--keep`. `adopt-plan.py` takes `--paths`, shows the preview's first
  line in the plan, says that pulling the merge deletes an untracked `.env`
  from every other checkout, and gives a reason for a `<path> committed` id
  (`uv.lock`) as for `<path> present`.
