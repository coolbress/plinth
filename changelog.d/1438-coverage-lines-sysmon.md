### Changed

- On a pull request, `ci / test` measures line coverage only, with
  `sys.monitoring` from Python 3.12, so its first pytest run costs close to a
  plain one (#1438). The changed-lines report is the same: diff-cover reads
  a line's hits, not its branches. The log says which core measured. When
  the project's own coverage configuration needs the C tracer (`branch =
  true` below Python 3.14, `dynamic_context`, plugins, `concurrency` set to
  greenlet, gevent or eventlet) or chooses its own `core`, that core
  measures and the log says why: the run is slower and the report is the
  same. Below Python 3.12
  nothing changes but `--branch`. GitLab's pipeline does the same.
