### Fixed

- `/plinth:floor-check` reads a pull-request template named in lower case (`.github/pull_request_template.md` and the root and `docs/` forms), as GitHub does; `/plinth:new-project` and `/plinth:template-update` read the same six paths (#1484).
- `scripts/create-tag-ruleset.sh` reads every page of a repository's rulesets, so a tag ruleset past the first page is not created twice, and a list it cannot read writes nothing and fails (#1484).
- `/plinth:new-project`'s "What starts off" names HSTS preload for `web`, which the off-by-default list already told; the README and the concepts page count six skills (#1484).
