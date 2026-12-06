### Changed

- `/plinth:new-project` renders plinth-template v1.56.0 instead of v1.54.0.
  A new project runs its tests with plain `uv run pytest`, each run in a
  temporary folder of its own (a plugin, `tests/per_run_temp.py`, loaded from
  `pyproject.toml`), and gets no `scripts/heavy.sh`
  (coolbress/plinth-template#396, #395). Discarding uncommitted work and
  opening an issue prompt in every permission mode (`permissions.ask` in
  `.claude/settings.json`, coolbress/plinth-template#392). `CONTRIBUTING.md`
  gains a step on removing a merged change's worktree and local branch, which
  names `scripts/clean-worktrees.sh` (coolbress/plinth-template#394). A new
  project calls plinth v2.49.0's workflows: the template's `plinth_sha`
  default moved from v2.47.0, and on GitLab its checksum moved too. An existing
  repository needs its plinth pin raised to v2.49.0 before this update:
  `/plinth:template-update`'s plan stops and names that pull request first.
  `/plinth:floor-check` now reports a repository on v1.54.0 or v1.55.0 as behind. On that
  update `scripts/heavy.sh` leaves the template: a project may delete it or
  keep it, and nothing the template renders calls it. A project that edited its
  pytest `addopts` line, or has its own `pythonpath`, meets a conflict in
  `pyproject.toml`; a `conftest.py` of its own is not touched
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.55.0>).
  From v1.56.0, every render gets `docs/agents/product.md`, a record of what
  the project gives people, where it goes and for whom, each value
  `not recorded` until the person writes it; an update brings it to a project
  that lacks it and never changes one that has it. The README's Releasing
  section says its path applies when the project publishes that way, and the
  rendered `CHANGELOG.md` no longer says to delete it (the floor check
  requires the file). On GitLab, the update how-to names
  `/plinth:template-update`. Updating from v1.55.0 needs no hands unless the
  project edited those lines; a project that already deleted `CHANGELOG.md`
  gets no copy back from the update, and the floor check fails it until the
  file is restored. `plinth_sha` stays at v2.49.0; `AGENTS.md` does
  not change
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.56.0>).
