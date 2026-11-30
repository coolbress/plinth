### Fixed

- The combination `template-update.sh` proposes places a later conflict
  block's line under a table the template renamed in an earlier block of the
  same file (#1262). The project's line replaces the template's under the
  new name, instead of landing beside it with "no old place".
