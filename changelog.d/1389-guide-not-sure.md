### Changed

- `/plinth:guide`: when the next ticket's "Not sure yet" holds a question with
  no default, the guide still names that ticket, and adds a note to ask the
  person first and write the answer in the issue before any code. An empty
  section, `_No response_`, a "None" line, or items that each state a default
  hold no question (#1389).
- `/plinth:guide`: when the ticket offered has no `ready-for-agent` label, the
  note says its GitHub dependency links were not read.
- `docs/agents/issue-tracker.md` says which records a blocker: GitHub's native
  dependency when `gh` can set it, as `/to-tickets` does, and `## Blocked by`
  otherwise. It also says what the guide reads.
