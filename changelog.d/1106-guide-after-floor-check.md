### Changed

- On a repository plinth did not make, `/plinth:guide` no longer sends the
  person back to `/plinth:floor-check` once it has read the current commit
  (#1106). floor-check's note on this machine names the commit it read; when
  that is HEAD, the next step is the list it printed, one fix at a time. A
  commit since, or a note that cannot be read, keeps the floor-check row.
