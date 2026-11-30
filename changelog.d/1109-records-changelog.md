### Added

- `floor-check records` reads CHANGELOG.md and git's tags locally (#1109),
  on any host and without the network. A bare `#N` right after another
  repository's `owner/name#M` in one list is a question, by section, since
  it may mean that repository's N (FC-R06). Release sections with no git
  tag are a question (FC-R07); release sections none of which it recognises
  leave the tags not judged, never a pass. Both are experimental, read a list
  wrapped over lines whole, and print at most 3 questions between them.
