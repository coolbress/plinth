# Triage labels

Skills refer to five triage roles by name. This table maps those names to the
label strings in this tracker. Labels are created by hand (`gh label create`);
no skill creates them. (mattpocock/skills seed, MIT.)

| Label in mattpocock/skills | Label in our tracker | Meaning |
| --- | --- | --- |
| `needs-triage` | `needs-triage` | A maintainer has to evaluate it |
| `needs-info` | `needs-info` | Waiting on the reporter |
| `ready-for-agent` | `ready-for-agent` | Fully specified; an AFK agent can take it |
| `ready-for-human` | `ready-for-human` | Needs a human to implement |
| `wontfix` | `wontfix` | Will not be done |

When a skill names a role (for example "apply the AFK-ready triage label"), use
the string in the right-hand column. To use different words, change only that
column.

A task or feature whose "Not sure yet" holds a question for the person is
`needs-info` until the answer is written in its body, then `ready-for-agent`;
an item there that states its default does not hold the ticket back.
`/plinth:guide` names such a ticket with a line to ask first, and
`floor-check records` asks about one still labelled `ready-for-agent`.

The first four describe the state of an open issue, so closing an issue removes
them: `scripts/merge-when-green.sh` takes them off each issue its merge closed,
and whoever closes one by hand removes them too. `wontfix` stays, since it says
how the issue ended. The script removes these four strings by name
(`triage_labels` in it), so a tracker that changes the right-hand column
changes that line too.
