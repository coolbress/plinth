"""One temporary root for each run of the suite, as a pytest plugin.

`pyproject.toml` loads it with `-p per_run_temp`, so no `conftest.py` is
involved and a project's own is never touched.

pytest keeps every run's temporary files under `/tmp/pytest-of-<user>`, shared
by all runs of one user, and a run's cleanup of it can fail another run with a
`ResourceWarning`, which `filterwarnings = ["error"]` makes a failure. Two runs
at once is ordinary: two sessions on one machine, or a session and a person.
A run of its own folder shares nothing, and removes it when it ends; with
`--basetemp <dir>` the folder is the caller's and stays for debugging.
"""

from __future__ import annotations

import shutil
import tempfile
from pathlib import Path

import pytest

_OWN = pytest.StashKey[Path]()


@pytest.hookimpl(tryfirst=True)
def pytest_configure(config: pytest.Config) -> None:
    # `--basetemp` given by the caller stays theirs. An xdist worker takes its
    # folder from the run that started it.
    if config.option.basetemp is not None or hasattr(config, "workerinput"):
        return
    root = Path(tempfile.mkdtemp(prefix="pytest-run-"))
    config.option.basetemp = root
    config.stash[_OWN] = root


def pytest_unconfigure(config: pytest.Config) -> None:
    root = config.stash.get(_OWN, None)
    if root is not None:
        shutil.rmtree(root, ignore_errors=True)
