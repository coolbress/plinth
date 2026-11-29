### Changed

- The eval suite's hidden tests are no longer in the plinth plugin, where a session with plinth on could read them. They are in the private repository `coolbress/plinth-evals`, together with the grading data and any holdout tasks. `scripts/eval-suite.sh` clones it at run time with the person's own `gh` login, into a temporary folder outside the plugin, and `--answers DIR` names a checkout instead. The commit it grades with is pinned in the script (`answers_pin`); a checkout at another commit is refused. The hidden tests were written again with other values and assertions, so the old ones left in plinth's history no longer grade anything. A task whose answers are missing stops the suite before it runs. A run that reads a path naming the answers is not counted. Holdout tasks run with the others, and the summary shows them only as a count and pass rates. The suite's own tests run on stand-ins in `tests/fixtures/eval-answers`: other hidden tests, and the real pattern files, which describe what a session can see in its fixture and stay public on purpose (#1151).

### Fixed

- `scripts/eval-suite.sh` no longer ends with no word when the check for a session that did not run fails after a session (killed, or a crash): it says so, leaves that run ungraded with the reason in `grade-error.txt`, and starts the next run (#1151).
