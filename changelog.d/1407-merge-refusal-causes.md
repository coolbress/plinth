### Added

- `scripts/merge-when-green.sh` names why GitHub refuses a merge, or a
  required check waits long, while everything looks green (#1407). When the
  merge is refused, or a required check is still pending after 30 minutes of
  waiting (`MERGE_CAUSE_WAIT`), it reads the head's check runs and its base
  and prints a `causes:` line for each one it finds, with what clears it: a
  cancelled run (`gh run rerun <id>`), a job GitHub left `in_progress` with
  its conclusion set or its run completed (`gh run rerun <run> --job <job>`),
  and a head behind its base, which a base requiring up-to-date branches
  refuses (`--update`). It reads every check run on the head, not only the
  newest of each name. It re-runs nothing; its stops and
  exit status are unchanged. One line says when none of the three is found,
  or which read failed. `docs/how-to/run-a-project.md` gains "The merge is
  refused and everything looks green": the three causes, and why a
  description is edited before the push or once the merge is no longer
  waiting.
