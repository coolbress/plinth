### Removed

- plinth's marketplace no longer lists `ponytail`, the full ponytail plugin
  with its three hooks (#1458). No step of plinth's guidance used it; the
  look back names `/ponytail-audit` alone, which stays listed as
  `ponytail-skills`. A person who wants the least-code mode installs it from
  its own repository. An install that has `ponytail@plinth` loses it on its
  own: after `claude plugin marketplace update plinth`, it is disabled with no
  error, and Claude Code uninstalls it at the next session start (measured on
  Claude Code 2.1.332 and on the floor 2.1.274). Before that session starts,
  run `claude plugin uninstall ponytail@plinth`; if it exits 1 with
  `not found in installed plugins`, Claude Code has already removed it.

### Changed

- `ponytail-skills` (`/ponytail-audit`) moves from its pre-v5 pin `2ed6c52`
  to v4.13.0 (`08e952d`), still the last release before v5 (#1458). The
  audit now searches the whole tree for a symbol before it says `delete:`,
  tags a helper the repository already has `reuse:`, and numbers its
  findings so you can say "fix 2 and 5". It is still one skill with no hook.
  An install that has it gets the new pin with
  `claude plugin update ponytail-skills@plinth`: `update plinth` does not
  fetch a raised pin. `tests/marketplace-manifest.sh` now holds the pin
  whole, so a v5 commit fails it.
