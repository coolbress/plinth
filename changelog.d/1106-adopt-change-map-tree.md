### Changed

- The adopt pull request's change map, shown in the plan as it will be sent, now covers the repository's whole tree: after the paths the adoption touches, every other tracked file is marked unchanged, by top-level entry (a top-level file as itself, a folder with its count). Past 50 top-level files, or 50 top-level folders, they are one counted line, so the body stays within GitHub's limit (#1106).
