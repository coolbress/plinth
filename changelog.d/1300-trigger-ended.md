### Fixed

- The eval suite no longer passes a trigger task, or the merge task, on a session that did not end. Both pass on something not done (no skill called, no merge made), so a session cut off before its result passed the negative trigger task it never ran. They now pass only a session that ended, and not on an error such as the budget or the turn limit; `grade.json` records `ended`. The kinds that need the final report already failed a cut-off session, which has none; `test` and `checked` still grade the tree a session left, as before (#1300).
