### Fixed

- On a GitLab project whose plinth include is behind the one the target
  template tag was tested with, the line that says to raise it first now
  prints the include's value as it is written, `integrity sha256-<checksum>`,
  not the bare checksum (#1202).
