### Added

- `/plinth:guide` reads an adopted repository (#1113): with
  `.plinth-adoption.yml` on the default branch and no ruleset, it says
  "Waiting for the first run on main" until ci has passed there once, then
  "Put the ruleset up, now possible", each with `/plinth:floor-check wall`.
  Two rows join the arsenal's table. A read that fails keeps the "A
  repository plinth did not make" row.
