### Changed

- `/plinth:floor-check`'s five action rows hold no line of this machine's
  settings or of an experimental check unless it cannot be kept, and a
  stable finding always ranks above one (#1117). The lines left out are
  named in one "Not ranked here" line, which says where they print:
  `floor-check machine` and "show everything".
- Gates for lines that were wrong where they printed (#1117):
  - a tracked database file (`*.db`, `*.sqlite`, `*.sqlite3`) or SQL file is
    an INFO by its name; a SQL file is a WARN only when a dump tool's header
    is in it (`pg_dump`, `pg_dumpall`, `mysqldump`, `mariadb-dump`,
    phpMyAdmin, Adminer, HeidiSQL, `sqlite3 .dump`);
  - a committed `.env.<mode>` file (`.env.production`, `.env.test`, …) is
    read first, and is a WARN with a value under a name that holds a secret,
    a value shaped like a known token (a default inside a reference
    counted), or a URL with a password, and is judged clean only when every
    line reads as `NAME=value` on one line; `.env`,
    `.env*.local` and any other suffix (`.env.bak`) stay a WARN by name;
  - on a repository plinth did not make, a Renovate configuration with no
    `.github/dependabot.yml` is an INFO stating both facts, with no verdict;
    on one the door made it is still a FAIL (plinth and what it makes use
    Dependabot: #861, #1220, plinth-template#192 and #266, #1086);
  - "the default branch is not main" warns only when a `main` branch exists;
  - CONTRIBUTING.md's test command is read for JavaScript and TypeScript
    (`yarn`, `pnpm`, `bun`, `npm run test`, `node --test`, jest, vitest,
    mocha) and more of Python (tox, nox, `hatch test`, unittest);
  - missing labels, squash settings, `max-diff-lines` and
    `deps-fail-on-severity` are a suggestion (an INFO) on a repository
    plinth did not make, as the source-branch deletion line already was;
  - several projects below the root with none named: `pyproject.toml` and
    `uv.lock` are not verified, not two FAILs;
  - with neither Python nor JavaScript in the repository, the ci job's call
    to `python-ci.yml` and its required checks do not apply, and CodeQL's
    languages are said, not compared.
