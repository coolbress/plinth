### Added

- [`/plinth:floor-check`](https://github.com/coolbress/plinth/blob/main/skills/floor-check/SKILL.md)
  reads two more things a repository can make an agent run, as
  experimental WARNs that `ci / floor-check` does not print
  (`--experimental`, #1120): an invisible or bidirectional character in a
  tracked instruction file, named by file, line and code point (FC-B19);
  and a `git config --local` key whose value git runs as a program, or a
  `core.hooksPath` inside the work tree (FC-B20).
