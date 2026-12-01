### Changed

- plinth's own CI: the floor-check golden runs in a group of its own,
  `ci / install-6`, and its recorder makes a checker run's two extra runs at
  the same time as the run itself, so the step stays under its job's limit
  as cases are added (#1364). `ci / install-2` goes back to the 12-minute
  limit of the other groups. `ci / install`, the required check, is unchanged.
