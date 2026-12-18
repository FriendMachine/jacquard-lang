# `jacquard test --strict` refuses abandoned explorations and partial runs; report version 2

- An exploration that an effect escapes (an `abort` or `throw` inside the explored thunk,
  handled outside `explore.all`) is now recorded as abandoned. Before, it reported nothing, so
  `abort.or(fn () -> explore.all(...), [])` could make a check vacuous and still pass under
  `--strict`. Now an ordinary run passes it with a note naming the exploration, the path it
  escaped from and what it completed first; `--strict` reports it `UNFINISHED` and exits 1. The
  rule follows the empty-exploration rule: per exploration, in a `let` around the cases, in a
  top-level value every reader relies on, and from the cache. An `abort` handled inside the thunk
  and pruning with an empty outcome list still finish and are credited.
- An exploration resumed from outside (an operation inside it answered with `explore.branch` by
  an enclosing `explore.all`, `explore.up-to` or `explore.traced`) is not credited under
  `--strict`: one resumption can escape while another finishes. This shape was credited before,
  also when every resumption finished.
- Ordinary runs change only in what they say: a `note:` line under a passing case that relies on
  an abandoned or resumed exploration, and the `--schedules` count wording below.
- A strict run in which some tests ran but others were refused or skipped prints
  `UNFINISHED partial run: N test(s) did not run (R refused, S skipped)` and exits 1. Ordinary
  runs are unchanged.
- One evidence record per exploration (limit, completed, pruned, abandoned, capped, the choice
  path of the first failed check inside it, the path an abandoned one escaped from) is what the
  strict judgment, the printed line, the report and the cache read.
- `--report` is now version 2: `exploration` keeps its version-1 fields and adds
  `distinct_executions`, `abandoned` and the `explorations` records; entries add
  `abandoned_exploration` and the reasons `abandoned-exploration`, `resumed-exploration`; the
  report adds `partial`. No in-repository code reads the report; the behavior review report
  (format 1) is unchanged.
- Under `--schedules N` a case's line gives the executions of one run (`10 executions explored in
  each of 3 schedules`), not the sum over the repeats.
- The test cache moves to `warp-v9`; entries of earlier versions, and entries in their shape, are
  ignored and the test runs again.
- The prelude's `explore.up-to` reports through new hidden builtins (`explore.begin-v0`,
  `explore.at-v0`, `explore.completed-v0`, `explore.pruned-v0`, `explore.note-v1`, replacing
  `explore.note-v0`); prelude goldens, pins and the demo project pins were regenerated.

Evidence: `test/cli/test-strict.t`, `test/cli/test-report.t`, `test/cli/explore.t`,
`test/test_warp.ml`. Left for later: an exploration resumed from outside is refused rather than
verified per resumption; a user handler that resumes one continuation twice around a running
exploration, and a property driver resuming a `sample` made inside one, are not detected; the
report and cache hold one record per exploration with no cap, so a nested exploration run once
per outer execution adds one record each time.
