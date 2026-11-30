### Added

- `/plinth:guide` reads an adopted repository (#1113): with
  `.plinth-adoption.yml` on the default branch and no rule governing it, it
  says "Waiting for the first run on main" until a push run of ci has passed
  there on a commit that includes the record (GitHub's compare, not a time),
  then "Put the ruleset up, now possible":
  set the record's `step` to `done`, then `/plinth:floor-check wall` prints
  the ruleset commands. Two rows join the arsenal's table. A read that fails
  keeps the "A repository plinth did not make" row.
