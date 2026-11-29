### Fixed

- `/plinth:guide`'s `a second person:` line counts the login it runs under as a person when that login is the repository's admin, or when `PLINTH_AGENT_LOGIN` names another login (or `none`) as the agent's own account. Where it cannot tell, it counts that login as the agent's and, when that changes the line, says so and how to say otherwise, instead of staying silent (#1276).
