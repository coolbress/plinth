### Changed

- `/plinth:floor-check` makes its pull-request offer only in a check the
  person started in that turn (#1106): when another skill sent the agent
  there, the agent chose to run it, or no one answers in the session (a
  background or cloud session), it passes `floor-report.py --unasked`, whose
  report asks nothing and ends with the command the person can type
  (`/plinth:adopt` for a repository plinth did not make). A repository with
  no Python packaging metadata gets no `/plinth:adopt` offer;
  `/plinth:adopt`, typed there anyway, asks in its plan question whether to
  adopt the repository as one Python package. The eval suite has an
  `adopt-unasked` task, of a new kind, that grades such a run: the short
  report with no question, no file changed and no branch made.
