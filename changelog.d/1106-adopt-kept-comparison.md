### Changed

- The adopt preview compares each file the repository already has with the template's version (lines the template's adds and removes, binary, file mode only, or the same), and the adopt pull request's body shows that comparison beside each file it leaves untouched. A file that differs is kept in `.plinth-adoption.yml` as `deliberately-different` unless the person names `not-applicable` or `later` for it (`/plinth:adopt`, `--kept <path>=<reason>`); a file the same as the template's is not kept (#1106).
