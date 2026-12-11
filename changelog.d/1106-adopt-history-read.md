### Added

- `/plinth:adopt` reads the history's secrets before the plan, as `ci / secrets` will, and shows what it found in the plan. Each finding carries its `.gitleaksignore` fingerprint; a key the person says is revoked at its issuer goes into a new `.gitleaksignore` in the adopt pull request, or, when the repository already has one, is listed for the person to add. The pull request's body says when `ci / secrets` is expected to fail on keys not yet listed in the commits it reaches (#1106).
