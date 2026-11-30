### Fixed

- `/plinth:guide`'s merge ranking and its read of older ready tickets no longer take GitHub's NOT_FOUND reply for a `Blocked by` number with nothing by it as a failed lookup. The other numbers' answers in that reply now count, so a blocker the reply answers closed or merged no longer holds a pull request unranked or a ticket blocked, and the missing number is named with GitHub's own message instead of the raw reply. The three lookups by number (these two and the open revert's) share one reading of the reply (#1299).
