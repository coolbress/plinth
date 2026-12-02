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
  through one function that runs no hook, fsmonitor, filter, pager, editor,
  signer, replace object or automatic gc of the repository's. Before writing,
  the checkout's own config must hold only keys on a short list (the
  `core.*` keys `git init` writes, `remote.*`, `branch.*`, `user.*`), and no
  replace ref: any other stops it, named. It opens nothing: when the check
  passes it prints the push (with no hook) and `gh pr create` lines, with the
  body the plan showed. It has no way back: when it ends,
  or stops after writing, it says where things stand (on `plinth/adopt`, the
  branch it started from, and what it wrote: one commit and the pull
  request's body in `.git`, or the files written so far), and going back is
  the person's, with no command printed for it.
- `adopt-preview.sh` takes `--name`, `--owner` and `--license` (the package's
  folder is named after the project), prints them in its first line, and
  takes `--keep`. `adopt-plan.py` takes `--paths`, shows the preview's first
  line in the plan, says that pulling the merge deletes an untracked `.env`
  from every other checkout, and gives a reason for a `<path> committed` id
  (`uv.lock`) as for `<path> present`.
