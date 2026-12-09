### Fixed

- `floor-check records`: FC-R03 reads a parent's reason to stay open in prose only, as FC-R10 does; "stays open" inside a code block or inline code no longer keeps an open parent whose every child is closed from being asked about (#1109).
