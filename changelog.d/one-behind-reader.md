### Added

- `floor-check`: the report prints the `plinth pin:` line `/plinth:guide` prints, from the same function: the plinth commit the project's CI calls against the latest plinth release. It is an INFO even when behind, since Dependabot raises the pin; `ci / floor-check` does not print it (#1341).

### Changed

- `floor-check`: an adopted repository (one with `.plinth-adoption.yml` that plinth's template did not make) reads `template: adopted: no template to drift from`, an INFO, in place of the "not made by the door" SKIP; `--print-behind` says the same (#1341).
