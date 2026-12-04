### Fixed

- FC-A31 says when a tracked file in a merge conflict was not searched
  (#1465). `git grep --cached` skips a file with no merged entry in the index
  without a word, so a conflicted file that still named a retired item gave
  no line. FC-A31 now lists the unmerged files and prints
  `retired items not looked for: N file(s) in a merge conflict (…); git
  searches one once it is staged`, naming up to three; the lines found in the
  other files still follow, and the exit status and every other line are
  unchanged.
