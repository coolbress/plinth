### Changed

- `/plinth:floor-check` says when a private repository's plan does not
  enforce rulesets (#1343). Where GitHub answers the rules read with a 403
  asking to upgrade or make the repository public, the protection line is a
  FAIL, as no rules is (a WARN in `ci / floor-check`): no ruleset is enforced
  on the default branch, including one the web settings page shows as
  Active, with GitHub's words and the two ways out (make it public, or move
  it to a plan that enforces rulesets). It was "no rules govern main: the
  wall is down" with a login in gh only, and "could not read the rules (API
  error)" with a token in the environment, as in CI. The 2026-11-30
  measurement behind it is #1222's.
