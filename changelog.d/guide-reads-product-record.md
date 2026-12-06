### Changed

- `/plinth:guide` reads the project's `docs/agents/product.md` (the record
  plinth-template 1.56.0 renders) before it speaks of a release: the
  `release:` line, the release due's `note:` and the map's release line say
  what the project gives people and where it goes, in the record's words,
  instead of the kind's way of publishing (#1473). With `not decided` or
  `not recorded` there, the release due says so and asks it before any tag
  command; a record that cannot be read is said as not read, with the
  reason. With no record, the output is as before. A `web` app's and a
  `dashboard`'s lines stay.
