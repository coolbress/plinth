### Changed

- `floor-check records`: the next run reads only what changed since the last one, and, by number, the records the last one left: not verified, with a finding nobody fixed, with a question waiting, or quoted in the project story. Before, one such record made every run read the whole window again. At most 200 are read by number; when more than that are not verified or have a question waiting, the window is kept and the run says so (#1109).
