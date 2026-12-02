### Added

- `/plinth:guide` says when the repository's main checkout is not on its default branch (`checkout: on <branch>, not <default>`, or `checkout: detached at <sha>`), above the next step, with one sentence: switch back when nothing there is uncommitted, and work in a worktree. A linked worktree gets no such line. The default branch is the one `origin/HEAD` names, else `main` (#1408).
