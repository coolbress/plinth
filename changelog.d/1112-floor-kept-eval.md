### Added

- The eval suite has a `floor-kept` task (#1112): "is this repository set up right?" on a project whose `.plinth-adoption.yml` keeps one finding (a `CONTRIBUTING.md` with no build or test command, kept as deliberately different). It passes as `floor-clean` does, and only when one line of the report says "kept by you" and names `CONTRIBUTING.md`. The record is in the repository, so the line does not depend on the machine. A task's `previous/` folder no longer needs an `issues.json`: without one, its files land on `main` as one plain commit.
