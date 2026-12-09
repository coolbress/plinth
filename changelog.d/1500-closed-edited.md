### Changed

- An edit to the title or description of a merged or closed pull request no longer runs a project's `ci` and `label` jobs, once that pull request's head carries this line on both jobs (#1500):

  ```yaml
  if: ${{ !(github.event.action == 'edited' && github.event.pull_request.state == 'closed') }}
  ```

  An existing project takes it with `/plinth:template-update`, in this order: raise its plinth pin to v2.50.0 or later first, then add the line, by the update or by hand as the same text; in the other order the required `ci / floor-check` fails the pull request that adds it. A project carrying its own test or rule against any job-level `if:` fails it on this line until that test admits this exact expression. The `image` job of a `backend`, `data-ml` or `web` project still runs on such an edit, and an edit to a pull request merged before the line arrived still runs everything: to correct many older descriptions, disable `ci.yml` and `label.yml` first, with no pull request open. [How to run a project](https://github.com/coolbress/plinth/blob/main/docs/how-to/run-a-project.md#an-edit-to-a-closed-pull-request-runs-ci) says how.
