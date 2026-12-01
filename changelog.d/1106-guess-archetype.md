### Added

- `floor-check.py --guess-archetype` prints where a repository came from
  (`plinth`, `other-template:<source>` or `none`, read from
  `.copier-answers.yml`) and the archetype its files point to, with each
  piece of evidence (#1106). `pyproject.toml` is read with `tomllib`
  (Python 3.11 or later). Evidence that points two ways, or a place it does
  not read, makes no guess.
  It is the first part of adopting a repository plinth did not make; CI
  never passes the flag.
