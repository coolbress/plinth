### Changed

- CI: the floor checker's golden cases run in two jobs side by side, `ci / install-6` (groups 1 to 4) and the new `ci / install-8` (groups 5 to 11), through `tests/floor-check-golden.sh --part N`; `ci / install` needs both. Each part compares its slice of the golden output, and still reads its ids against the whole registry, the other part's states taken from `tests/fixtures/floor-check-golden/reached.txt` (#1521).
