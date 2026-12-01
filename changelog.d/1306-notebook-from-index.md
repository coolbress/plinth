### Fixed

- FC-A30 (experimental) reads each tracked notebook as git's index holds it,
  as FC-A29 reads its files (#1306). A notebook staged with outputs and
  cleared only in the working copy is now a WARN, and one missing from the
  working tree is still read.
