### Changed

- `/plinth:floor-check`: the template-behind line names only the changed template files that render for the project's recorded answers, and counts the rest; when that cannot be told, it gives the count and `/plinth:template-update`. The short report says `AGENTS.md` changed instead of printing a diff hunk header, and the `workflow` token hint says to change the token now once a person's pull request has merged (#1395).
