### Fixed

- `docs/how-to/add-a-second-person.md` step 1 no longer sends a private
  repository to a free organization. GitHub enforces a ruleset on an
  organization's private repository only on Team or Enterprise (US$4 per
  user a month on Team), so after such a move the required checks and the
  merge ruleset stopped protecting `main`. The step now keeps the free
  organization for a public repository, names the paid plan for a private
  one before the transfer, and says what to do if the move was already made:
  move it back or raise the plan, then `/plinth:floor-check`.
  `tests/doc-consistency.sh` fails when that step names a free organization
  for a private repository, or for no repository named (#1277).
