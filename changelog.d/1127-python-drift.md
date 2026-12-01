### Changed

- plinth's own tests: `tests/gitlab-ci-cases.sh` compares, statement by
  statement, the Python that `python-ci.yml` and `gitlab/python-ci.yml` run to
  name changes to the checks (#1127). Each difference that is there on purpose
  is listed with why; any other fails the test. `deps`'s advisory comparison
  joins the shared blocks it already holds equal.
