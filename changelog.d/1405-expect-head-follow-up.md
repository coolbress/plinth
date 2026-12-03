### Fixed

- `scripts/merge-when-green.sh --expect-head`: the comparison's git calls
  inherit no `GIT_DIR` or other repository variable, no system or global
  configuration, no replace objects and no attributes, so a leftover in the
  caller's environment cannot make an edited or hand-resolved merge read as a
  plain merge of the base. Just before the merge the base is read again: a
  pull request retargeted to another branch, or a base that no longer holds a
  commit the accepted merges brought in, stops. Known limit: GitHub's merge
  has no "into this base at this tip" condition, so a retarget or rewind
  after that read is not stopped; after a merge that went to another branch
  the script prints a WARNING, it does not see a rewind there, and it cannot
  undo either (#1405).
