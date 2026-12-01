### Fixed

- From the GitLab.com run of 2026-11-30 (#1349):
  - `/plinth:floor-check` no longer says reading a GitLab project's protection
    needs the Maintainer role. A Developer login read it and got the same PASS
    lines as the Owner. Where GitLab does not show it, the line says so
    without naming a role, and so does `/plinth:template-update`'s.
  - `/plinth:new-project --host gitlab` says why the first pipeline failed
    when no job ran, in GitLab's words, with the next step: for an account
    GitLab.com has not verified, verify it, then run the pipeline again.
