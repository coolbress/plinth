# Floor checks and the OpenSSF Scorecard

Each `/plinth:floor-check` check, set beside the
[OpenSSF Scorecard check](https://github.com/ossf/scorecard/blob/main/docs/checks.md)
that looks at the same property, or marked `plinth-specific` where Scorecard
has no check for it. The ids are the stable ids in the checker's registry
(`scripts/floor_check/registry.py`); `tests/floor-check-scorecard-map.sh`
fails on a check id with no row here, and on a row for an id the registry
does not have.

Decided 2026-11-25: Scorecard is mapped, not added. It is no check and no
workflow of plinth's. Its Code-Review and Contributors checks mark a solo
owner down by design, and that record stands (#1074).

## How to read the table

- A Scorecard name in the last column means the two read the same property.
  It does not mean they give the same verdict: Scorecard scores a property on a
  scale, a floor check passes, warns or fails it, and each reads GitHub through
  its own calls. Where plinth reads a repository on GitLab, the Scorecard
  check named is the one for the same property on GitHub.
- `plinth-specific` covers what Scorecard has no check for: check names in
  rulesets, merge method, the template and its pin, the agent's settings, the
  records, and this machine.

## The rule for a new general check

A pull request that adds a general check to `/plinth:floor-check` (one that
reads a property any repository has, not only a plinth one) says in its
description why Scorecard, zizmor or the CI wall does not already cover it, and
adds the check's row to this table. A check that reads a plinth-specific
property needs no such reason: its row says `plinth-specific`.

## The table

| Check | What it reads | Scorecard check |
| --- | --- | --- |
| FC-A01 | LICENSE present | License |
| FC-A02 | README.md present | plinth-specific |
| FC-A03 | CHANGELOG.md present | plinth-specific |
| FC-A04 | AGENTS.md present | plinth-specific |
| FC-A05 | CONTRIBUTING.md present | plinth-specific |
| FC-A06 | CONTRIBUTING.md says how to build and test | plinth-specific |
| FC-A07 | CONTRIBUTING.md says how to land a change | plinth-specific |
| FC-A08 | CONTRIBUTING.md is not a stub | plinth-specific |
| FC-A09 | SECURITY.md present or inherited | Security-Policy |
| FC-A10 | issue templates present or inherited | plinth-specific |
| FC-A11 | a local ISSUE_TEMPLATE replaces the owner's set | plinth-specific |
| FC-A12 | a Markdown issue template has a name | plinth-specific |
| FC-A13 | an issue form has name, description and body | plinth-specific |
| FC-A14 | an issue form has no unquoted YAML alias | plinth-specific |
| FC-A15 | an issue form labels its issues | plinth-specific |
| FC-A16 | an issue form's body is a list | plinth-specific |
| FC-A17 | at least one issue template GitHub can offer | plinth-specific |
| FC-A18 | Dependabot configured | Dependency-Update-Tool |
| FC-A19 | Dependabot does not run on GitLab | plinth-specific |
| FC-A20 | GitLab issue templates present | plinth-specific |
| FC-A21 | GitLab merge request templates present | plinth-specific |
| FC-A22 | a GitLab issue template labels its issues | plinth-specific |
| FC-A23 | .gitattributes present | plinth-specific |
| FC-A24 | .gitattributes normalises line endings | plinth-specific |
| FC-A25 | .gitattributes folds uv.lock in diffs | plinth-specific |
| FC-A26 | .gitattributes needs no local git config | plinth-specific |
| FC-A27 | relative links in the Markdown documents resolve | plinth-specific |
| FC-A28 | no dotenv file is tracked | plinth-specific |
| FC-A29 | no secret-bearing file is tracked | plinth-specific |
| FC-A30 | no tracked notebook keeps its outputs | plinth-specific |
| FC-A31 | no item plinth or the template retired is still carried | plinth-specific |
| FC-A32 | no executable or compiled code is tracked | Binary-Artifacts |
| FC-A33 | SECURITY.md says how soon a report is answered | Security-Policy |
| FC-B01 | .claude/settings.json present | plinth-specific |
| FC-B02 | .claude/settings.json is valid JSON | plinth-specific |
| FC-B03 | .claude/settings.json denies force push | plinth-specific |
| FC-B04 | .claude/settings.json denies rm -rf | plinth-specific |
| FC-B05 | .claude/settings.json denies gh auth token | plinth-specific |
| FC-B06 | .claude/settings.json denies .env reads | plinth-specific |
| FC-B07 | .claude/settings.json denies `. ./.env` | plinth-specific |
| FC-B08 | .claude/settings.json denies `source .env` | plinth-specific |
| FC-B09 | .claude/settings.json denies `cat .env` | plinth-specific |
| FC-B10 | .claude/settings.json denies `grep KEY .env` | plinth-specific |
| FC-B11 | .claude/settings.json denies gh config reads | plinth-specific |
| FC-B12 | .claude/settings.json denies glab auth status --show-token | plinth-specific |
| FC-B13 | .claude/settings.json denies glab auth status -t | plinth-specific |
| FC-B14 | .claude/settings.json denies glab config get token | plinth-specific |
| FC-B15 | .claude/settings.json denies glab config reads | plinth-specific |
| FC-B16 | the committed Claude Code settings start, send or allow nothing unasked | plinth-specific |
| FC-B17 | .claude is a directory, not a link | plinth-specific |
| FC-B18 | no committed editor task runs when the folder opens | plinth-specific |
| FC-B19 | no instruction file holds a hidden or bidirectional character | plinth-specific |
| FC-B20 | the checkout's git config runs no program of its own | plinth-specific |
| FC-B21 | the tracked .mcp.json holds no secret in plain text | plinth-specific |
| FC-C01 | pyproject.toml present | plinth-specific |
| FC-C02 | uv.lock committed | Pinned-Dependencies |
| FC-C03 | the archetype is known | plinth-specific |
| FC-C04 | read as a JavaScript or TypeScript project | plinth-specific |
| FC-C05 | the Python items do not apply to a JavaScript project | plinth-specific |
| FC-C06 | a Bun lockfile is not the only lockfile | plinth-specific |
| FC-C07 | MODEL_CARD.md present | plinth-specific |
| FC-C08 | the release workflow present | Packaging |
| FC-C09 | the release workflow runs on a pushed tag only | plinth-specific |
| FC-C10 | the release workflow reads no stored secret | plinth-specific |
| FC-C11 | the release uploads no pickle | plinth-specific |
| FC-C12 | render.yaml present | plinth-specific |
| FC-C13 | render.yaml is read | plinth-specific |
| FC-C14 | a Render web service has a health check | plinth-specific |
| FC-C15 | a Render web service deploys after the checks pass | plinth-specific |
| FC-C16 | a Render database is on a paid plan | plinth-specific |
| FC-C17 | no secret-named Render variable carries a literal value | plinth-specific |
| FC-C18 | a web app hosted elsewhere | plinth-specific |
| FC-C19 | Dockerfile present | plinth-specific |
| FC-C20 | every base image is pinned by digest | Pinned-Dependencies |
| FC-C21 | the image does not run as root | plinth-specific |
| FC-C22 | the image installs from the lockfile | Pinned-Dependencies |
| FC-C23 | the image's CMD runs the package | plinth-specific |
| FC-C24 | .dockerignore present | plinth-specific |
| FC-C25 | .dockerignore keeps .git, .env and .venv out | plinth-specific |
| FC-C26 | the service logs JSON | plinth-specific |
| FC-C27 | .env.example present | plinth-specific |
| FC-C28 | .env.example documents every variable the code reads | plinth-specific |
| FC-C29 | the licence is one the Open Source Initiative approves | License |
| FC-C30 | the packaging items do not apply without Python packaging metadata | plinth-specific |
| FC-C31 | release.yml signs what it publishes | Signed-Releases |
| FC-D01 | every action is pinned to a commit | Pinned-Dependencies |
| FC-D02 | the ci job calls plinth's python-ci.yml at a commit | Pinned-Dependencies |
| FC-D03 | the ci job keeps max-diff-lines at or below plinth's default | plinth-specific |
| FC-D04 | the ci job keeps deps-fail-on-severity at plinth's default or stricter | plinth-specific |
| FC-D05 | a web project's ci job passes web: true | plinth-specific |
| FC-D06 | ci.yml carries the image job | plinth-specific |
| FC-D07 | .gitlab-ci.yml carries the docker-image job | plinth-specific |
| FC-D08 | .gitlab-ci.yml includes plinth's GitLab pipeline at a commit, with a checksum | plinth-specific |
| FC-D09 | no AI agent action runs on text others write with a write permission or a secret and no author check | plinth-specific |
| FC-D10 | no workflow reads a registry token from the secrets | plinth-specific |
| FC-D11 | no job in a pull-request workflow carries a job-level if: | plinth-specific |
| FC-E01 | the GitLab default branch is protected | Branch-Protection |
| FC-E02 | a GitLab merge request merges only on a green pipeline | Branch-Protection |
| FC-E03 | a GitLab merge request is squashed and fast-forwarded | plinth-specific |
| FC-E04 | the default branch carries the GitLab pipeline definition | plinth-specific |
| FC-E05 | every label the door creates is present | plinth-specific |
| FC-E06 | the repository is read for the wall | plinth-specific |
| FC-E07 | the default branch is main | plinth-specific |
| FC-E08 | squash commits carry the pull request title and description | plinth-specific |
| FC-E09 | push protection is on | plinth-specific |
| FC-E10 | SECURITY.md names a route this repository takes | Security-Policy |
| FC-E11 | private vulnerability reporting is on | Security-Policy |
| FC-E12 | rules govern the default branch | Branch-Protection |
| FC-E13 | the default branch has a deletion rule | Branch-Protection |
| FC-E14 | the default branch has a non_fast_forward rule | Branch-Protection |
| FC-E15 | the default branch has a pull_request rule | Branch-Protection |
| FC-E16 | the default branch has a required_status_checks rule | Branch-Protection |
| FC-E17 | merge methods stay within the ruleset's | plinth-specific |
| FC-E18 | required checks are strict | Branch-Protection |
| FC-E19 | every expected check is required | Branch-Protection |
| FC-E20 | each required check comes from its expected app | plinth-specific |
| FC-E21 | CodeQL is enforced on the default branch | SAST |
| FC-E22 | CodeQL's alert thresholds are the ruleset's | SAST |
| FC-E23 | CodeQL default setup analyses the project's language | SAST |
| FC-E24 | no ruleset has a bypass actor | Branch-Protection |
| FC-E25 | a ruleset reserves the merge to the repository admin | plinth-specific |
| FC-E26 | the merge is a boundary for this login | plinth-specific |
| FC-E27 | the Actions allowlist lets every action the workflows use start | plinth-specific |
| FC-E28 | the Actions token reads only and cannot approve a pull request | plinth-specific |
| FC-E29 | a tag ruleset keeps released tags from being moved or deleted | plinth-specific |
| FC-E30 | the repository has a description | plinth-specific |
| FC-E31 | Dependabot alerts are on, and none is open | Vulnerabilities |
| FC-E32 | Dependabot security updates are on | plinth-specific |
| FC-E33 | secret scanning is on, and no alert is open | plinth-specific |
| FC-E34 | no registry token among the secrets while release.yml publishes through OIDC | plinth-specific |
| FC-E35 | the approvals required match who can merge | Branch-Protection |
| FC-E36 | a merged request's source branch is deleted | plinth-specific |
| FC-F01 | the recorded template tag is the one plinth is tested with | plinth-specific |
| FC-F02 | this installed plinth targets the newest template tag | plinth-specific |
| FC-F03 | third_party_review: true has its workflow | plinth-specific |
| FC-F04 | code_of_conduct: true has its CODE_OF_CONDUCT.md | plinth-specific |
| FC-F05 | the owner's .github still publishes CODE_OF_CONDUCT.md (answered owner_has_code_of_conduct) | plinth-specific |
| FC-F06 | every plinth workflow pin names one commit | plinth-specific |
| FC-F07 | the recorded host is one this checker reads | plinth-specific |
| FC-F08 | the owner's .github still publishes PULL_REQUEST_TEMPLATE.md (answered owner_has_pr_template) | plinth-specific |
| FC-F09 | the adoption record is read | plinth-specific |
| FC-F10 | the plinth commit the CI calls against the latest plinth release | plinth-specific |
| FC-G01 | this machine's Claude Code sandbox setting | plinth-specific |
| FC-G02 | each plugin from the plinth marketplace is at its pin | plinth-specific |
| FC-G03 | the agent's login lists no scope that changes the workflows, deletes a repository or runs an organization | plinth-specific |
| FC-G04 | no token variable is set in this environment | plinth-specific |
| FC-G05 | no variable moves the gh or git configuration read | plinth-specific |
| FC-G06 | the CLI stores one login for the host | plinth-specific |
| FC-G07 | git asks no credential helper but the CLI's for the host | plinth-specific |
| FC-G08 | git config sends no Authorization header to the host | plinth-specific |
| FC-G09 | ~/.netrc holds no login for the host | plinth-specific |
| FC-G10 | the SSH keys that push | plinth-specific |
| FC-G11 | no production database URL is within the agent's reach | plinth-specific |
| FC-G12 | no plugin from the plinth marketplace is one it no longer lists | plinth-specific |
| FC-G13 | no remote-tracking ref is left for a branch the remote deleted | plinth-specific |
| FC-G14 | no local branch is left whose pull request was merged | plinth-specific |
| FC-G15 | no worktree is left on a branch whose pull request was merged | plinth-specific |
| FC-G16 | Claude Code's settings turn the bypass-permissions mode off | plinth-specific |
| FC-G17 | no MCP server in ~/.claude.json holds a secret in plain text | plinth-specific |
| FC-G18 | the MCP servers ~/.claude.json starts with npx or uvx name an exact version | plinth-specific |
| FC-R00 | the records were read | plinth-specific |
| FC-R01 | no home path is in a record | plinth-specific |
| FC-R02 | every reversal an issue states in the words read is said on the issue it reverses | plinth-specific |
| FC-R03 | every parent's state agrees with its sub-issues | plinth-specific |
| FC-R04 | every completed issue's unticked criteria have a reason in its ending | plinth-specific |
| FC-R05 | no decisions-page line cites a record that says, after the line's date, a later issue reversed it | plinth-specific |
| FC-R06 | no bare #N in CHANGELOG.md follows another repository's reference | plinth-specific |
| FC-R07 | a CHANGELOG.md with releases has tags | plinth-specific |
| FC-R08 | no two open issues share most of their title words, unless one names the other or is its parent | plinth-specific |
| FC-R09 | every decision the last project story showed still holds | plinth-specific |
| FC-R10 | no open issue has every acceptance criterion ticked or a merged pull request that closes it, unless it says why it stays open | plinth-specific |
| FC-R11 | every completed task or bug has its ending | plinth-specific |
| FC-R12 | every reference resolves, and every body is under GitHub's limit | plinth-specific |
| FC-R13 | every merged pull request carries the AI trailer | plinth-specific |
| FC-R14 | completed issues' unticked criteria, for a person to read | plinth-specific |
| FC-R15 | no record hides text: invisible characters or HTML comments | plinth-specific |
| FC-R16 | no home path in a live revision of the edit history, or in a comment | plinth-specific |
| FC-R17 | no record names a private repository of this owner, or one not visible to this login | plinth-specific |
| FC-R18 | no open issue ready for an agent holds a question with no default in Not sure yet | plinth-specific |
| FC-R19 | no record says who did the work rather than what was done and decided | plinth-specific |

## Scorecard checks no floor check reads

Code-Review and Contributors, for the reason above. Beyond them, no floor check
reads these: CI-Tests, CII-Best-Practices, Fuzzing, Maintained,
SBOM and Webhooks. Packaging is read only by the check that the release workflow is present.
