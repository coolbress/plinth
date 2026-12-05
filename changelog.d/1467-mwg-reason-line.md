### Added

- `scripts/merge-when-green.sh` ends every stop with one line a program reads,
  `reason: <token>[ key=value ...]`, on stderr after the `STOP:` lines
  (#1467). The token says what kind of stop it is (`review-unanswered`,
  `checks-red`, `conflict`, `expect-base-differs base=<branch>`, …), so a
  caller acts on the kind without matching words of the sentence. The tokens,
  their keys and what a caller may do on each are in
  `docs/reference/merge-when-green-reasons.md`; a token is never renamed or
  reused, and an unknown one reads as "stopped, reason not known". The
  sentences, the `causes:` lines, stdout and the exit status are unchanged; a
  merge and `--round` print no `reason:` line.
