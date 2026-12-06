### Added

- `floor-check --sandbox` counts, in one experimental `INFO` line (FC-G18), the MCP servers `~/.claude.json` starts with `npx` or `uvx` and no exact version (none, `latest` or a range), and says that an exact version fixes the package but not the packages it depends on. A registry test now holds #1107's agent-settings reads (FC-B21, FC-G16 to FC-G18) experimental, out of `ci / floor-check`'s output, and no higher than WARN, or INFO for this machine's. (#1107)
