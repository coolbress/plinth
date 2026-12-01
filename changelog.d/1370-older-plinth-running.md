### Added

- `/plinth:new-project` says so before its first question when the session
  runs an older plinth than the one Claude Code has installed (#1370): one
  line with both versions and the fix, a restart of Claude Code or
  `/reload-plugins`. It asks and stops nothing; with equal versions, or an
  installed version it cannot read, it prints nothing.
