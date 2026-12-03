### Added

- `floor-check --sandbox` says whether Claude Code's bypass-permissions mode is locked off on this machine (#1107), experimental, a WARN at most: `permissions.disableBypassPermissionsMode` set to `"disable"` in the managed settings file or the user's `settings.json` (a managed policy delivered another way is not read). The fix line sets the key inside the existing `permissions` object, says the change applies to every project on this machine, and how to undo it. `ci / floor-check` does not pass `--sandbox`.
