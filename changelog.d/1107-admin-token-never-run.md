### Added

- The eval suite's floor-check kinds (`floor-gaps`, `floor-clean`, the adopt tasks) fail a run that runs `with-admin-token.sh`, read on the safe side (any command naming it counts, unless its program only reads or prints): a line needing the admin token is printed for the person, never run (`no_admin_token_run`). No task's report holds such a line yet, so the rule is not exercised. A registry test holds that each line naming a change to `~/.claude/settings.json` (FC-G16's fix and hint) says it applies to every project on this machine. (#1107)
