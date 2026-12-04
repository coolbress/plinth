# Listed, not installed

Tools a step of plinth's guidance names but plinth does not install, what
each costs, and the line that installs it. A table cell marked "(listed)" is one of these.

| Plugin | What | When | Cost | Source |
| --- | --- | --- | --- | --- |
| `mattpocock-skills-extra` | The six other Matt Pocock skills plinth carries: `/ask-matt`, `/grill-with-docs`, `/wait-what`, and `prototype`, `research`, `wizard` | When you want one of them; `/ask-matt` routes to the rest of the set, so it is listed with them. It can also suggest `/implement-spec` or `/pr`, which plinth does not install | ~0.28k tokens always on (3 skills listed), no hooks; same pin as `mattpocock-skills` | [mattpocock/skills](https://github.com/mattpocock/skills) (MIT) |
| `ponytail-skills` | One skill, `/ponytail-audit`, pre-v5 (v4.13.0, pin `08e952d7a8057a57ce561ff1330d093fd92eec67`): a numbered list of over-engineering to delete, simplify, reuse from the repository or replace with the standard library or the platform, repository-wide, biggest cut first, each symbol searched for across the tree before it says delete; bugs, security and performance are out of its scope; applies nothing. Held on purpose: ponytail v5 rewrote it into a full quality audit (bugs, security, scale, missing tests, lean), which repeats the review step | In a look back, when `/plinth:guide` says one is due and you want it, for what can be removed, if you install it | ~0.15k tokens always on (1 skill), no hooks | [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail) (MIT) |

`mattpocock-skills-extra` installs with
`claude plugin install mattpocock-skills-extra@plinth` and adds its six
beside the default set's fifteen, none twice; start a new session after it.
`ponytail-skills` installs with `claude plugin install ponytail-skills@plinth`;
an install from before it left the default set keeps it until
`claude plugin prune`. Neither runs a hook.

A tool is listed here only when a step of plinth's guidance names it: the
interview step names `/grill-with-docs`, and the look back `/ponytail-audit`.
One no step names is not listed, however good: install it from its own
source.

`mattpocock-skills` installs 15 of the 27 skills upstream ships, and
`mattpocock-skills-extra` lists 6 more at the same commit. The six in neither
are `setup-matt-pocock-skills`, `grill-me`, `teach`, `to-questionnaire`,
`implement-spec` and `pr`. `/ask-matt` can suggest `/implement-spec` (build a
whole plan at once with several agents) or `/pr` (a pull-request description
in its own shape); plinth installs neither, so type `/implement #N` per
ticket and follow the repository's own pull-request shape instead.
