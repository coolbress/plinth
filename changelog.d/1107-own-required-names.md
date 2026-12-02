### Fixed

- `floor-check` on coolbress/plinth, run as the skill runs it, no longer prints "required checks dropped" (#1107): its `ci` job calls its own workflow, so its required names are the live ruleset's, said in one INFO line and still compared with GitHub Actions' app. With `--expect-checks` (plinth's canary), and on any other repository, the names are compared as before.
