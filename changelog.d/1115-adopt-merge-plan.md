### Added

- `scripts/adopt-merge.py` builds the merge plan for an adopted repository's own files the template also renders: for each, what stays, what comes in and any conflict. It merges `.gitignore` as a union and `README.md` by appending the template's `##` sections the repository lacks, keeping the repository's text byte for byte as the start; reports a different `LICENSE` and never writes it; never touches the project's code and tests; and prints `.plinth-adoption.yml` with each merged file taken out of `kept`. It writes nothing; applying the plan comes next (#1115).
