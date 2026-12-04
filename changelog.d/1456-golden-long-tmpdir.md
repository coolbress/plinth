### Fixed

- `tests/floor-check-golden.sh` gives the same result under any `TMPDIR`
  (#1456). Where `mktemp` follows `TMPDIR` (Linux, GNU coreutils), a long one
  made the cases' temporary paths longer, so some `not yet confirmed:` lines
  were cut at 300 characters, or cut before the temporary folder's `tmp.`
  part, and the golden differed. The cases now make their temporary folders
  in `/tmp/floor-golden.XXXXXX/tmp`, as long as on the runner; a line cut
  before `tmp.` is also written as the placeholder, and
  `tests/floor-golden-norm-cases.sh` feeds the normalising step lines cut
  before, inside and after a temporary path.
