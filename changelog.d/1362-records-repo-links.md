### Fixed

- `/plinth:floor-check records`, `repo-name` (FC-R17): the link reader follows more ways a record can name a repository. Each of these is read as `o/x`: a bare `github.com/o/x`, `api.github.com/repos/o/x`, `raw.githubusercontent.com/o/x/…`, `codeload.github.com/o/x/…`, and a `www.` link with `://` later in its query. A name ending in `_` keeps it unless the same `_` opens the link. A github link that yields no name, such as `git@github.com:o/x.git` or a gist, leaves the check not verified rather than passing (#1362).
