### Added

- `scripts/merge-when-green.sh --expect-head <sha>`: a caller that merges on a
  person's word passes the head it showed them, and the script merges only
  that head or one that differs from it by merges of the base branch alone. A
  head moved by any other commit, a merge that carries an edit of its own, or
  a comparison that cannot be made stops it before any wait; the head read
  after `--update` is compared the same way, after the update. A second `--expect-head` is a
  usage error (exit 2), whatever the two values are, and so is a second
  `--repo`. The base branch the comparison trusts is the tip the pull
  request's own repository names; `MERGE_GIT_URL` only names where the commits
  are fetched from (#1405).
