### Fixed

- `floor-check`, run on coolbress/plinth as the skill runs it, no longer
  prints "required checks dropped" (#1107): plinth's `ci` job calls its own
  workflow by local path, so its required names are the live ruleset's
  own, said in one INFO line, and each is still compared with GitHub
  Actions' app. With `--expect-checks` (plinth's canary), and on any other
  repository, the names are compared as before.
