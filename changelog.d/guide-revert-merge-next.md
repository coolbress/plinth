### Fixed

- `/plinth:guide` reads by number each `Blocked by` number of an open revert that its open reads do not hold: a closed or merged one no longer holds the revert, and one the lookup does not answer, or a failed lookup, still holds it and says why. `merge next:` holds the revert to what the route holds it to, naming `none` with the reason while it is a draft, has a failing check or conflicts with `main` (#1274).
