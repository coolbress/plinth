### Changed

- `floor-check.py` judges packaging and testing apart (#1106). With no
  `pyproject.toml`, `setup.py`, `setup.cfg` or `requirements*.txt`, no
  archetype and no Python project one directory down, it says "no Python
  packaging metadata found": `pyproject.toml`, `uv.lock` and the
  archetype's items are `N/A` instead of FAILs, a line says where a Python
  test or lint configuration was found (or that none was), and the `ci` job,
  the wall and every other item keep their verdicts.
