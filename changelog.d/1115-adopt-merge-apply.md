### Added

- `/plinth:adopt` on a repository already adopted (its `.plinth-adoption.yml` present) shows the merge plan for the files it had that the template also renders, and after the person's yes `scripts/adopt-merge-apply.sh` applies it on one branch, in one commit, with each merged file keeping its old text as its start and each merged file taken out of `kept`; it prints the push and the `gh pr create` lines (#1115).

### Changed

- The merge plan shows `README.md` as a check needed, not merged and still kept, when either side has an HTML block or comment outside code fences, or ends inside a fence never closed: its headings are not read with certainty there. A heading indented up to three spaces is read as one.
