# Retired items

What plinth and plinth-template retired that a repository can still carry,
and what to do about each. The list is `scripts/retired-items.json`, in the
plugin; it is not rendered into projects. `/plinth:floor-check` reads it
(FC-A31) and says, as an INFO, where a repository still carries an item. It
reports; it deletes nothing, and the pull request it offers does not remove
one either. A plugin entry plinth no longer installs is a different list:
[Retired entries](dependency-entries.md#retired-entries).

## Where a leftover can sit

- **A file the template rendered.** `copier update` deletes a file the newer
  template no longer renders; a project that has not updated still has it.
- **A line the project wrote** that calls a retired script, setting or
  command. No update sees it.
- **The plugin's own files** are replaced whole by `claude plugin update`;
  nothing of them is in a project, so they need no entry.

Not covered: a host object (a label, a ruleset, a repository setting) and a
file under the template's `_skip_if_exists`. The format refuses a host kind
until FC-A31 reads that object, so that no entry is listed and never looked
for.

## Format

`items` is an array; each item is an object with these keys:

| Key | Required | What it holds |
| --- | --- | --- |
| `kind` | yes | `path`, `script`, `setting`, `command` or `input` |
| `path` | one of `path` and `names` | a path relative to the repository's root; reported when that file is in the working tree |
| `names` | one of `path` and `names` | strings of three characters or more; reported, with the file and line, where a tracked file names one as a whole word |
| `retired_in` | yes | `plinth vX.Y.Z` or `plinth-template vX.Y.Z`: the release that retired it |
| `issue` | yes | `#N`, or `owner/repo#N` for the template's |
| `action` | yes | one line of what to do |

A mention in a changelog (`CHANGELOG`, `CHANGES`, `HISTORY`, `NEWS` or
`RELEASE-NOTES`, alone or with a text extension such as `.md`, or a file under
`changelog.d/`, `changelog/` or `changes/`)
or a Markdown quote line (`>`) is a record, not a call, and is not reported. A
name is matched as a whole word, so `scripts/heavy.sh.bak` is not it; a call
that does not write the listed name (`cd scripts && ./heavy.sh`) is not found,
so list each form a project is told to use. A mention inside a file that is
itself an entry's path is not reported either: that file's own line says so.
`scripts/retired-items.py check` reads the format.

## Keeping the list true

`scripts/make-release.sh` stops a release when, since the release before,
something left without an entry (`scripts/retired-items.py since`):

- a file of `canary-template/`, the template's `cli` render at the pin, needs
  an entry whose `path` is that file;
- a `scripts/` file of plinth that the render named needs an entry whose
  `path` or `names` holds it.

Not held: the files only another archetype renders (`canary-template/` is
the `cli` render), and a setting or command a release stops reading. Add
those by hand in the pull request that retires them.
