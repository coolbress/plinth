### Changed

- The merge plan takes a workflow's install step as what `ci.yml` does only when it is the install the rendered `ci.yml` runs, `uv sync --locked`. Extras, `--dev`, a group, an added package, a requirements file, `pip install` and `uv pip install` are reported, and so is a tool run with `uvx` (its latest release, not the locked one), as what the new file does not do, and the workflow is not offered for removal (#1115).
- With a tracked `.env`, the adopt plan and its pull request body say the files are still in the git history and ask the person to rotate every key and password in them at its issuer, whether or not the history read found it (#1115).
