# Exploration counts say what they count

- `jacquard test` now prints `explored, capped` where it printed `explored, incomplete`, so the
  word matches the closing line and E0905. Scripts that match the old text need updating; the
  cache format is unchanged.
- A case that explores but makes no checks reports its count on the `WARN` line.
- When one command runs several suites on one evaluator (the test entries of a bundle), each
  suite reports and fails only for explorations capped while it ran. Before, every suite after
  a capped one repeated the failure.
- `docs/warp-testing.md` states what the count is, how sums and cached results read, and which
  side of a limit is `complete`.
