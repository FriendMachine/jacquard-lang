# `jacquard review branches`: compare two versions under one model

- New command `jacquard review branches --old OLD --new NEW --cases CASES --entry NAME --model
  NAME [--domain NAME]...`. For every input case it explores both versions under the model and
  compares them condition by condition: a condition is a pair of executions in which every
  choice both made took the same outcome. See `docs/behavior-review.md` §10.
- The summary gives, per case, the size of each tree, the conditions compared and the share
  covered, the count of each verdict, the pairs that used each declared exception, and one
  witness per kind of finding with the choices and recorded calls of both sides.
- Scope: `--skip`, `--correlate`, `--allow-insert` and `--allow-value` (each exception
  optionally limited to one outcome of one choice), `--policy`, and `--adapter` for a new entry
  with a different contract.
- Budgets: `--max-executions`, `--max-events`, `--max-pairs`, `--max-cases`, and `--fuel`, which
  is one budget per version for all cases; a case reached after it is spent is reported as not
  run. `--sample N --seed S` samples conditions.
- Exit 0 when every case is complete and nothing differs, 1 when a condition differs, 2 when
  nothing differs but something is failed, unmatched, inconclusive, incomplete or not run, 3
  when the request is refused.
- `--report FILE` writes the canonical `branch-review-v1` data with the conventions of
  `jacquard test --report`. E1020 now covers both commands, and its summary reads "The report
  cannot be written".
- `review run`, `review replay` and `review export` are unchanged.
