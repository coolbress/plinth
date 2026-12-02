### Added

- The eval suite has an `adopt-gaps` task (#1106), of a new kind,
  `adopt-offer`: "is this set up properly?" on a Python project plinth did
  not make (`requirements.txt`, its own CI, a tracked `.env`), the same
  project in both arms. It grades the first turn: the short report's shape,
  a first row that says `.env` is tracked (a negation such as "not tracked"
  fails it), no row about the wall without
  "later" (with a local `origin` no wall is read, so no such row comes up
  yet), no file changed and no branch beside `main`, made or pushed. Whether the report names
  `/plinth:adopt` is recorded, not graded. A task's `foreign/` folder is its
  fixture in place of the render; its `dotenv` file becomes `.env`,
  tracked past any global ignore.
