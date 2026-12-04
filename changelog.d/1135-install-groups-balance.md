### Fixed

- plinth's own `ci / install` no longer has its group jobs cancelled at
  their time limit (#1135). The groups were rebalanced on step times
  measured over 42 green runs. Each test that takes minutes has a group of
  its own, the ones that take seconds share one, and a seventh group was
  added. Each limit is about twice its group's median, with the median and
  maximum in a comment. The floor checker's golden test now runs its cases
  in parallel groups in CI too. Every test file still runs, and
  `ci / install` keeps its name.
