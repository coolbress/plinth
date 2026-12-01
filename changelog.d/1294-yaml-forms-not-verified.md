### Fixed

- FC-D09 (experimental) reads a quoted key in a one-line flow `on:`
  (`on: {'issues': {}}`), and reports a workflow as not verified, never
  passed, when it holds a YAML form the line reader does not follow: a
  flow-style `jobs:`, or an anchor, an alias (a `permissions: *shared`, a
  `<<:` merge key) or a tag anywhere in it (#1294). The forms read are
  named in the reference.
