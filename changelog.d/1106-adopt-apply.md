### Added

- `scripts/adopt-apply.sh` applies an adopt plan the person approved (#1106).
  It renders the template again and builds the plan again; the plan names the
  template commit and the answers (name, owner, licence), so a plan that is
  not the approved one byte for byte writes nothing. Before writing, it stops
  on a new path that exists on disk (tracked, ignored or untracked), or lies
  under a symlinked folder or a file. On one branch, `plinth/adopt`, it adds
  the template's new files and `.plinth-adoption.yml`, untracks the tracked
  `.env` files (kept on disk here), commits once, checks the commit holds
  only that, and runs `floor-check.py` on the branch. Every git call goes
  through one function that runs no hook, fsmonitor, filter, pager, editor or
  signer of the repository's; a program key in the checkout's config it
  cannot turn off stops it before writing. It opens nothing: when the check
  passes it prints the push (with no hook) and `gh pr create` lines, with the
  body the plan showed. The way back is one line, `adopt-apply.sh --undo`,
  through the same function: back on the branch the run started from, the
  branch and the files the run wrote removed, the `.env` kept; it undoes
  nothing when the tree holds a change the run did not make.
- `adopt-preview.sh` takes `--name`, `--owner` and `--license` (the package's
  folder is named after the project), prints them in its first line, and
  takes `--keep`. `adopt-plan.py` takes `--paths`, shows the preview's first
  line in the plan, says that pulling the merge deletes an untracked `.env`
  from every other checkout, and gives a reason for a `<path> committed` id
  (`uv.lock`) as for `<path> present`.
