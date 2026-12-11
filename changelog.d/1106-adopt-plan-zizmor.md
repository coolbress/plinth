### Changed

- The adopt plan says the repository's own workflows are read by zizmor in `ci / lint` once its earlier steps pass. When `FC-D01` is open only for actions or reusable workflows not pinned to a commit, the adopt pull request's body says `ci / lint` fails on them at zizmor, in place of `FC-D01` under what is still open; it stays when it names a `docker://` image or a `uses:` it could not read. floor-check's own read and output do not change (#1106).
