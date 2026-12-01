### Changed

- plinth's own tests: the drift comparison sets aside only GitHub's
  `routes(...)` term in the line that lists why a changed file is named. Any
  other edit to that line fails it, such as dropping `shape(...)` on GitLab.
  `tests/gitlab-ci-cases.sh` also gains GitLab cases for a skip added to a test
  file and a test file that lost lines (#1397).
