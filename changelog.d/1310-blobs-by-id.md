### Fixed

- FC-B19 (experimental) asks git for each instruction file's blob by its id,
  not its path (#1310). A tracked file name holding a newline added a
  request of its own and shifted the blobs onto other files, so a hidden
  character in `AGENTS.md` could pass.
