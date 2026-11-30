### Fixed

- FC-E34 (experimental) asks for an environment's secrets with the
  environment's name encoded as one path segment, and its delete line
  quotes the name (#1263). An environment named with a space no longer
  stops `/plinth:floor-check` with a traceback when the request falls back
  from `gh`, and any request that cannot be built is an unread answer,
  never a crash.
