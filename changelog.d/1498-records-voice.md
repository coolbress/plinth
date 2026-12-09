### Added

- `ci / pr-title` shows a warning, never a failure, for a pull request's description that says who did the work rather than what was done and decided: "implementing session", "coordinating session", "merging session", "for the owner, who", "delegated the choice". The warning names the phrase and what to write instead (the fact, or `Decided <date>: …`); the squash commit is the description, so this reaches the commit too. A GitLab merge request's `pr-title` shows the same warning (#1498).
- `/plinth:floor-check records` has FC-R19: the issues and pull requests, open or closed, whose body holds one of those phrases, counted per phrase with the first five listed, for a person to read; it rewrites nothing and fails nothing. Experimental (#1498).

### Changed

- `docs/agents/issue-tracker.md`, What a record has to carry: a decision is written without an actor and dated ("Decided 2026-12-08: …"); no agent session, worker or coordinator appears as an actor and no delegation is told; how independent a verification was is stated as a fact ("read by its author, not by a second review", "run before the pull request"). The list is multi-word only: a single word (session, worker, agent, owner) matched mostly a Claude Code session in a rule, a process worker or a review line (#1498).
