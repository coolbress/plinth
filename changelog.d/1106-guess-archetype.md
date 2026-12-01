### Added

- `floor-check.py --guess-archetype` prints where a repository came from
  (`plinth`, `other-template:<source>` or `none`, read from
  `.copier-answers.yml`) and the archetype its files point to, with each
  piece of evidence (#1106). Evidence that points two ways makes no guess.
  It is the first part of adopting a repository plinth did not make; CI
  never passes the flag.
