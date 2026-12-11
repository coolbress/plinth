### Fixed

- `floor-check.py --guess-archetype` reads a requirements line only when it is one plain requirement on one line (a name, extras, a version specifier, markers); a continued line, an option, a URL or path, a hash, or a line it does not parse makes no guess, with evidence naming the file. A continued `django \` no longer drops Django and guesses `cli` beside a `[project.scripts]` entry (#1390).
- `floor-check.py --guess-archetype` prints another template's source only when it is a `gh:<owner>/<name>` or `https://<host>/<owner>/<name>` address; anything else, such as a forward-slash Windows path or a relative path, is `other-template:local` and not printed (#1390).
