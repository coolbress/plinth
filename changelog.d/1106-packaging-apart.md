### Changed

- `floor-check.py` judges packaging and testing apart (#1106). Run at the
  root with no `--project` given (`--project .` counts as given), with no `pyproject.toml`, `setup.py`, `setup.cfg`
  or `requirements*.txt`, no archetype, and nothing else at any depth that
  may hold Python packaging or dependency metadata (a `Pipfile`, a lockfile,
  anything below a `requirements/` directory, a `pyproject.toml` further down), it says "no Python
  packaging metadata found": `pyproject.toml`, `uv.lock` and the archetype's
  items are `N/A` instead of FAILs, a line says where a Python test or lint
  configuration was found (or that none was), and the `ci` job, the wall and
  every other item keep their verdicts. Unsure, it reads as before.
