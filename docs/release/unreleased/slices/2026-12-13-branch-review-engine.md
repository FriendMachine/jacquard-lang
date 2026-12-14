# Library: comparing two versions under one model, condition by condition

- New library module `Branch_review` (no command yet): it pairs the executions of two
  `Branch_trace` trees explored under the same model and judges each pair with the verdict table
  of `docs/designs/observable-branches.md` §6.
- A pair is two executions in which every choice both made, named by site and occurrence, took
  the same outcome. The trees need not have the same size: one execution pairs with every
  execution of the other side that asked about things it did not. Each pair carries an exact
  share, and the shares of two complete trees sum to 1 (`covered`).
- Verdicts: `agree`, `allowed`, `differ kind=decision|effect|failure`, `failed`, `excluded`,
  `unmatched reason=ambiguous|excluded-one-side`, `inconclusive reason=conflict|unsupported`.
  Only `agree` counts as agreement.
- The same-question rule compares the arguments of the call a shared choice answers in full,
  whatever the observation policy hides; a declared `skip` position is the only exception.
- Declared exceptions (`allow insert`, `allow value`, each optionally limited by a choice
  outcome) and `correlate` are applied as the design states; the result counts the pairs that
  used each exception.
- Limits: a capped tree keeps its finished executions and the case is `incomplete`, with the
  unexplored share per side; the pair limit keeps the first pairs in order. Conditions can be
  sampled with a seed, giving one pair per sampled world.
- A request binds the entry and model identities, the input, the policy, the scope, the limits
  and the fuel, and has a canonical encoding and identity. Two different models are refused.
- `review run` and every existing report are unchanged.

See `src/branch_review.mli` and `test/test_branch_review.ml`, which checks the design's fixtures
A to F and the commit model of `demos/worlds/commit`.
