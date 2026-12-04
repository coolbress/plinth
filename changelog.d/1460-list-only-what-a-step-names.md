### Removed

- plinth lists a tool only when a step of its guidance names it (#1460).
  Four tools no step named leave the list. This is not a judgement of them,
  and each still installs from its own source:
  - `last30days` is retired from plinth's marketplace. An install that has
    `last30days@plinth` loses it on its own: after
    `claude plugin marketplace update plinth` it is disabled with no error,
    and Claude Code uninstalls it at the next session start, as #1458
    measured for `ponytail` on Claude Code 2.1.332 and on the floor 2.1.274.
    Before that session starts, run `claude plugin uninstall last30days@plinth`;
    if it exits 1 with `not found in installed plugins`, it is already gone.
    It still installs from its own repository, mvanhorn/last30days-skill.
  - `impeccable`, `claude-security` and the `sentry` plugin leave the
    arsenal's listed table. plinth never installed or pinned them, so
    nothing is uninstalled: `npx impeccable install` and
    `claude plugin install claude-security@claude-plugins-official` or
    `sentry@claude-plugins-official` still work as before. Sentry the
    service stays where `docs/how-to/set-four-things-by-hand.md` gives it as
    an example error tracker.
- The listed table and the marketplace now hold only `mattpocock-skills-extra`
  (the interview step's `/grill-with-docs`) and `ponytail-skills` (the look
  back's `/ponytail-audit`). `tests/marketplace-manifest.sh` fails when either
  holds a tool no step names.
