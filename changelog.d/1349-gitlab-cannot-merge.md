### Changed

- `/plinth:floor-check` on GitLab: a login below Maintainer, as the project's answer shows its access, gets one INFO line that it cannot merge into the default branch and a Maintainer does, the counterpart of GitHub's `the merge:` line. There is no line when GitLab returns no access for the login, or when the protection lets it merge (through "Allowed to merge" or "Allowed to push and merge"). Access through a shared group is not read, and the line says so. The protection lines are unchanged (#1349).
