### Fixed

- FC-B16 (experimental) reads the settings, skills and commands through a
  tracked `.claude` link to the repository's root (`.claude -> .`), as it
  does through a link to a folder (#1307). A root `settings.json` with
  `apiKeyHelper` is now a WARN, not "no committed settings".
