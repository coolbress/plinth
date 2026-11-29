### Changed

- `scripts/merge-when-green.sh` removes the triage-state labels
  (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`) from
  each issue its merge closed, so a search such as `label:ready-for-agent`
  no longer returns finished work (#1161). It is the script's one write
  after the merge: the token that merges needs to be able to edit the
  issue's labels. Every other label stays, `wontfix` among them, and so do
  the labels of an issue named on a `Part of` line. An issue that does not
  read as closed within `MERGE_CLOSE_WAIT` seconds (10 by default) keeps its
  labels, and a removal that fails prints one line; neither changes the exit
  status. An issue closed by hand, or by a merge made without the script,
  keeps its labels until someone removes them.
