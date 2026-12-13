# `jacquard test --report FILE` writes a versioned JSON report

- New flag `--report FILE` on `jacquard test`: format `jacquard-test-report`, version 1. Printed
  output and exit status are unchanged.
- One entry per printed verdict: status, whether the run credits it, what its count counts
  (checks, sampled or exhaustive property cases, relational), exploration count with its
  completeness and whether it is a sum over schedules, cache provenance, unfinished-scaffold
  reasons and unresolved markers, and failure messages.
- A test that reported no exploration has `"exploration": null`, distinct from zero executions.
- Run-level totals, capped explorations, discovered tests and the exit status are included, so
  the exit status can be derived from the report.
- The file is removed first and written only when the suite reaches its summary.
- Not in version 1: exploration limits, pruned-path counts, per-exploration counts and the path
  of a failing execution.

See `docs/warp-testing.md`, "A report for machines".
