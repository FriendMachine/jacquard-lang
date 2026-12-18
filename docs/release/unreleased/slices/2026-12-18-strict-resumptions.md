# Crossed exploration boundaries

Strict mode also refuses credit when a user handler reuses a continuation
across an exploration boundary or a property driver draws a sample inside
one. The aggregate completion flag stays false for such a run. A single
resumption and handlers local to the exploration remain valid. The test
cache epoch is now `warp-v10`. See `test/cli/test-strict.t` for sampled,
exhaustive, reversed and cached runs.
