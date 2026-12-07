### Fixed

- The eval suite's read-only `gh` answers a read that a task's `issues.json` lists under `absent` as GitHub answers a missing path: the 404 body on stdout, `gh: Not Found (HTTP 404)` on stderr, exit 1. Before, it refused such a read. `adopt-yes` lists `repos/trial/notes-api/contents/`, so floor-check on the adopt branch finds no `ci.yml` on the default branch and judges the checkout's (#1479's path), as it would on GitHub. A write to such a path, and a path no pattern finds, are still refused. (#1106)
