### Fixed

- `/plinth:floor-check --experimental`: FC-A30 (notebooks with outputs) and FC-B19 (hidden characters in instruction files) read git's index listing as bytes. Two tracked names that differ only in a carriage return and a line feed stay two files. Before, they were read as one, so the second could hide the first and turn a WARN into a PASS (#1361).
