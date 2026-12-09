### Changed

- `floor-check records`: an issue that says it reverses an earlier issue whose body does not say so is a question for the person, quoting the line (FC-R02, experimental); `docs/agents/issue-tracker.md` now says how a reversal is recorded (#1109).
- `floor-check records` reads the earlier issue's reversed-by line without its inline code, a link's text, an in-page anchor or a link title, so only a real reference to the later issue (its `#N`, or a link to it by URL) counts as the earlier issue saying it (#1109).
