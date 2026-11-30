### Changed

- `/plinth:new-project` renders plinth-template v1.54.0 instead of v1.53.0.
  A `backend` can run all the time as a Render background worker, a bot or a
  service: the template now asks `render_worker`, off by default, which the
  door's `--render-worker` answers (coolbress/plinth-template#376,
  coolbress/plinth-template#377, coolbress/plinth-template#378). On GitHub a
  new project's `AGENTS.md` tells the person to type `/plinth:guide` when
  coming back, and has a line for a look back (`/plinth:floor-check` and the
  `Look back` issue form); on GitLab the "Coming back" line keeps its list
  (coolbress/plinth-template#385). A new project
  calls plinth v2.47.0's workflows: the template's `plinth_sha` default moved
  from v2.46.0; its GitLab checksum is unchanged. An existing repository
  needs its plinth pin raised to v2.47.0 before this update:
  `/plinth:template-update`'s plan stops and names that pull request first.
  `/plinth:floor-check` now reports a repository on v1.53.0 as behind. On
  that update an existing `backend` gets `render_worker: false` in
  `.copier-answers.yml`, and a project that edited its `AGENTS.md` "Coming
  back" line meets a conflict on it
  (<https://github.com/coolbress/plinth-template/releases/tag/v1.54.0>).
