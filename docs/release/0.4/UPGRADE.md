# Upgrading from 0.3.0

Regenerate dependency pins in dependency order with `jac project pin`, review
the new contexts and rebuild bundles. Regenerate review reports before replay.
The test report uses schema 2. The old test cache is ignored.
External host SDKs pinned to the 0.3 kit should keep that toolchain until updated.

## Diagnostic changes

The following catalogue rows changed since 0.3.0. Their current wording
and remedies are in [the catalogue](../../errors.md).

- E0316 — an effect row names the root twin `E@task` of an effect that has none: only Channel and the root-grantable effects (clock, console, dist, eval, fs, infer, net, secret) have a twin, the label such an effect carries outside a task that leaves it to the root grant
- E0837 — a task (an `async.spawn` child or an `async.scope` body) performs an effect, other than Async, Channel or a root-grantable effect, that no handler inside the task handles; a task runs on a fresh continuation, so a handler outside it never handles its operations
- E0838 — an inference model run on a fresh continuation (the thunk of `dist.sample-lw` or `dist.sample-lw-v1`) performs an effect, other than Dist or a root-grantable effect, that no handler inside the model handles; the driver has no scheduler and a handler outside the model never handles its operations. `jacquard infer enumerate` and `jacquard infer lw` also refuse a model whose row names a root twin (`dist@task`): its task leaves those operations to the root, and inference never sees them
- E0839 — the world passed to `explore.traced` or `explore.traced-up-to` performs an effect, other than `explore` or a root-grantable effect, that it does not handle (its own, or one of the body it calls); the exploration runs the world on a fresh continuation, so a handler outside the call never handles its operations
- E0902 — runtime failure inside inference
- E0902 — runtime failure during exhaustive property execution
- E0904 — observe at the sampling root, outside an inference driver
- E0905 — exhaustive verification budget exceeded: an exhaustive property over its budget, or an `explore.up-to`/`explore.all` exploration that reached its execution limit before every outcome was explored
- E0911 — an exact risk model supplied an invalid finite distribution or non-comparable observation value
- E0917 — inference failed numerically: every possible path or run underflowed to zero weight, or a weight or the total is non-finite or negative, or an enumeration or likelihood-weighting draw (including `support`, the in-language enumerators' draw, and the prelude's `dist.pmf`, which folds over `support`) came from a categorical with a negative, NaN or infinite weight or a total that overflows when summed in ascending order, refused at the draw
- E0921 — the invocation's alloc-v1 allocation budget ran out, or a registry ceiling (`--max-tasks`, `--max-channels`, `--max-frontier`) was reached; the run is incomplete, neither a pass nor a failure (docs/designs/allocation-limits.md)
- E0922 — an inference model opened `async.scope`; no inference driver (`dist.sample-lw`, `jacquard infer`, a model document's enumerate or lw result, a `posterior.*-v1` builtin) has a scheduler, so the scope cannot run. The posterior builtins report it inside E1544 (exact) or E1547 (approximate)
- E1010 — a behavior review's version does not check with the cases file, the cases file redeclares a version name or has a top-level expression, a named term is missing, or the prelude lacks the standard identities the review uses
- E1011 — the two versions' entry contracts (checked signature by identity and call labels) differ and no adapter with the old contract is named
- E1012 — a review domain is not a finite List or Distribution of its parameter's type, is empty, has invalid weights or unsupported values, a field or handler is impure or fails, or the case needs an operation no `--handle` models, or runs a task that leaves an effect to the root grant (`E@task`), which no `--handle` handler sees
- E1013 — the two versions' review domains are not equal
- E1014 — the observation policy cannot apply to both versions: it is pinned to an interface, or lists an operation one version lacks
- E1015 — `--sample` without `--seed` (or the reverse), sampling a List domain, a sample count outside 1..`--max-cases`, or a non-positive `--max-cases` or `--fuel`
- E1016 — `run --record` cannot proceed: the log path exists, `--max-steps` or `--max-bytes` is not positive, the log cannot be written, or a bound was reached (the run stops, exit 2, and the log ends `bounded=`)
- E1017 — `test --scaffold` was not given exactly one `.jac` file; the file is a directory; the file declares no `multi` effect to explore, or none the scaffold can explore (each skipped effect is named with its reason: it takes parameters, it has no operations, it is not `multi`, a later declaration replaces it, or a later declaration took the name of one of its operations); it already defines a name the scaffold would define, or redefines a prelude name the scaffold relies on (the type `Test`; `Case`, `True`, `False`, `check.true`, `list.all?`, `explore.all`, `explore.branch`), names taken from what the file installs, including raw `jqd { }` blocks and generated field accessors; or the file and the scaffold do not load and check as `jacquard test` would load them (a top-level expression, or two generated names that coincide, as for `valid?` beside `valid`), with the diagnostics that say why
- E1018 — `review replay`, `review export` or `review branches --replay` cannot use the report: it is not the report format byte for byte, it declares no such case (or witness) or did not run it, or the files, names and policy given do not make the report's request (the differing request line is named)
- E1019 — `review export` or `review branches --replay --expect` cannot pin the case: it was not reproduced, did not run to a result in the new version, differs only in operations that the export cannot distinguish, the policy does not record its result in full, a value cannot be written as a pattern, the review used `--handle`, the generated Case does not check, or (for `review branches`) the Case itself does not pass when `jacquard test` runs it with the version whose result it pins
- E1020 — `test --report FILE` or `review branches --report FILE` cannot write the report (for a review, FILE is one of its source files, a directory, in a directory that does not exist, or not a regular file). For a test run: it was given with `--scaffold`, or FILE is one of the test files, is a directory, is the cache directory, exists and is not a regular file, is in a directory that does not exist, or cannot be removed or created. The path is checked, by creating the file, before any test runs, because an existing FILE is removed first
- E1103 — native toolchain, grant, or build configuration cannot produce the executable
- E1225 — malformed type/effect declaration structure; the declarations around it keep their names (see the check command's recovery report). `Some(a)` declares a positional field, like `Some a`
- E1245 — a handler clause inside quoted surface syntax discards its continuation with `resume _`; quoted code is name-addressed data, so the handler must name it
- E1543 — a posterior-risk model cannot be resolved by exact hash or does not have the closed `(GovernanceCall) ->{Dist} Risk` signature (a row naming the root twin `Dist@task` is refused too)
- E1544 — exact posterior configuration is invalid or bounded exhaustive inference fails
- E1547 — non-authorizing approximate evidence cannot be constructed safely
- E1721 — `eval-code` or the `Eval` effect is reachable from a bundle root: a run step, a test root, or an exported callable of any context in the graph (a dependency's export the root never calls included), including through a returned closure (quoted data is not code; live splices are); also when the tool's prelude lacks the pinned `eval-code` and `Eval` declarations, so reachability cannot be ruled out
- E1800 — the document is malformed: a wrong header, a missing or repeated `source` or `policy` line, an unknown line or driver, a missing, repeated or unknown driver setting, a noncanonical number, an absolute path, a carriage return, or a document over 64 KiB
- E1801 — a name is declared twice across the document's assumptions, inputs and results
- E1802 — a result argument names no assumption, input or exported term; names a result (results are not arguments in model-v1); or a declared name (an assumption, input or result) is also an exported term of the source; or `model explain` names a result the document does not declare
- E1803 — an assumption (or an inline numeric argument) is not closed literal data: it does not parse or resolve, computes (an unapplied constructor with fields included), or uses a sealed constructor of an opaque type
- E1804 — the document, or a named source, input or policy file, is missing, not a regular file or over 16 MiB; an input is not UTF-8; or the policy is not canonical `observation-policy-v1` or is pinned to another interface
- E1805 — a result's entry is not an exported term of the source, or the entry does not check when applied to the result's arguments
- E1806 — `jacquard model eval`: a result's entry needs a root grant (for example `console`) that `--allow` did not give; the result is not run

## Migration details


Notes for the next release's upgrade section, collected as changes land:

- **E0811 for field types.** A nominal type whose field type names a type
  variable its header does not declare (`type Box = | Box(value: a)`) is
  refused with E0811 (unbound type or row variable). The 0.3 notes summarise
  the nominal-field refusals without naming this code;
  `docs/effect-payload-containment.md` states the rule.
- **Rebound prelude constructors in projects with entries.** A root project
  that runs an entry may declare its own type with a prelude type's name and
  constructors (for example `opaque type Bool = | False | True`); the entry
  check no longer refuses it (E1731). An entry's own constructor that collides
  with a visible one is still E1731, and E1731 now names the root's own
  constructors as `of this project`.
- **E0837 for effects a task leaves to an outer handler.** A spawned child or
  an `async.scope` body runs on a fresh continuation under the scheduler, so a
  handler outside the task never handled its operations: such a program checked
  and then failed at run time with `Failed("unhandled effect ...")`. The
  checker now refuses it with E0837. A task must handle inside its own thunk
  every effect other than Async, Channel and the root-grantable effects; move
  the handler into the thunk passed to `async.spawn` or `async.scope`. Only
  effects the task itself performs count: a handler, an annotation or a
  sibling callback around the spawn or scope call is unaffected (except for a
  thunk the parent both calls and spawns, and for a wrapper signature that
  names one row variable for the task row and the call row, such as
  `(() ->{Async | e} a) ->{| e} TaskResult a`: give it two, as in
  `forall a | e e1. (() ->{Async | e1} a) ->{| e} TaskResult a`), and every
  effect a task performs, granted ones included, still appears in the caller's
  row for `--allow` and manifests. `docs/concurrency.md` states the rule.
- **Effects a task leaves to the root are charged to the root.** A
  root-grantable effect (such as `console` or `dist`) or Channel that a task
  performs under an in-language handler written around the task (such as
  `console.scripted`, `dist.enumerate`, `clock.fixed` or a user Console
  handler) is no longer discharged by that handler, which never sees the
  task's operations. Previously such a program checked as pure and its
  child's operation went to the root grant anyway, or failed without it. Now
  a root-grantable effect needs its root grant (`--allow`, E0814 in manifests,
  host preflight and Warp world grants): grant it or handle it inside the
  task. Channel needs no grant; the scheduler manages it. Outside the task
  such an effect carries a separate label, its root twin, which printed
  signatures, interfaces and diagnostics show as `Console@task` (signatures)
  or `console@task` (diagnostics). So the printed signature of a function
  whose task leaves an effect to the root changes, for example from
  `() ->{Console} TaskResult ()` to `() ->{Console@task} TaskResult ()`;
  signatures of other functions are unchanged. An effect row written in the
  program may name the twin (`Console@task`; only Channel and the
  root-grantable effects have one, E0316 otherwise), so printed signatures can
  be written back as annotations. An annotation that names only `Console` on
  such a function, open or closed, is now a mismatch: write `Console@task`,
  remove the annotation, or handle the effect inside the task. A row the
  prelude fixes cannot name the twin, so a Warp `Case`, `Prop` or `WCase` whose
  body runs a task that leaves an effect to the root, and a `judge.model`
  model callback (closed `{Infer}`) that does, are now refused: handle the
  effect inside the task. A host-protocol target may carry the twin in its
  closed annotation; its pinned interface lists the base effect. A handler
  written directly around such a task gets warning W0802, and a behavior
  review refuses a case whose task leaves an effect to the root (E1012).
- **Inference models: E0838, `@task` rows and E0922.** The model passed to
  `dist.sample-lw` or `dist.sample-lw-v1` runs on a fresh continuation, so a
  handler around the driver call never handled its operations: a model that
  performed `emit` or `throw` under an outer handler checked and then failed at
  run time with E0902. The checker now refuses it with E0838; a model must
  handle inside itself every effect other than Dist and the root-grantable
  effects (Async and Channel included: a driver has no scheduler). A
  root-grantable effect a model leaves to the root is charged as its root twin,
  so the printed signature of a function whose model prints changes from
  `{Console}` to `{Console@task}`, and a closed `{Console}` annotation or a row
  the prelude fixes no longer accepts it: write `Console@task` or handle the
  effect inside the model. The printed signatures of `dist.sample-lw`,
  `dist.sample-lw-v1` and their unannotated wrappers gain a second row
  variable. `jacquard infer enumerate` and `jacquard infer lw` refuse a model
  whose row names a root twin (E0838), and `posterior.run-exact-v1` and
  `posterior.sample-evidence-v1` refuse a model annotated with `Dist@task`
  (E1543). A model that opens `async.scope` under any of these drivers, or a
  model document's enumerate or lw result, now stops with E0922 instead of an
  E0902 "unhandled effect" or "type error". A wrapper of `dist.sample-lw`
  annotated with one row variable for both the model and the call (such as
  `(() ->{Dist | e} a) ->{| e} List (Pair a Real)`) now joins the two rows, so
  a handler around a use of it is refused with E0838; give it two row
  variables, as the inferred signature does.
- **Inference drivers own Dist under `--allow dist` (correction).** With a
  root `dist` grant (`--allow dist`, or `--dry-run`), `dist.sample-lw`,
  `dist.sample-lw-weights-v1`, `dist.sample-lw-v1`, a model document's
  `enumerate` and `lw` results, `posterior.run-exact-v1`,
  `posterior.sample-evidence-v1` and Warp properties now give the same result
  as without the grant: the driver's (or document's, or configuration's) seed
  decides, a model's `observe` no longer fails with E0902, exact enumeration
  explores every path, and a root draw after a driver call follows `--seed`
  as if the driver were absent. Native binaries running `dist.sample-lw`,
  `dist.sample-lw-weights-v1` or `dist.sample-lw-v1` change the same way. Outputs of programs that combined a dist grant with one of these
  drivers therefore change. `jacquard run --record` with the grant now
  records a driver's draws as captured steps (`result missing`), as it already
  did without the grant. The Warp cache tag moves from `warp-v2` to `warp-v3`,
  so every cached Warp verdict is recomputed once. No identity changes.
- **Categorical draws follow their weights (correction).** An empty
  `Categorical([])` is now refused wherever a distribution is recognised, like
  an empty `UniformInt` range (`arithmetic error: categorical support is
  empty`): `support` and `pmf` on it, the released `dist.enumerate` and
  `dist.enumerate-v1` stop instead of returning `nil` or an impossible
  outcome, and `jacquard infer enumerate` reports E0902 instead of E0901. The
  root sampler (`--allow dist`) refuses a categorical with a negative, NaN or
  infinite weight, or whose weights sum to infinity or zero, where it used to
  return `()`, the last entry, or an entry the weights did not select.
  Whether weights sum to infinity is decided by their sum in ascending order,
  so it does not depend on the order of the entries. Enumeration and
  likelihood weighting refuse such a draw (other than zero mass) with E0917 at
  the draw, whatever the model observes afterwards and whichever entry comes
  first: `jacquard infer enumerate` and `infer lw`, `jacquard dist-diff` and a
  model document's `enumerate` and `lw` results report that numeric failure
  (`numerical`), and the in-language `dist.enumerate`, `dist.enumerate-v1`,
  `dist.sample-lw-v1` and `dist.sample-lw-weights-v1` stop with E0917 instead
  of returning a posterior or an `err` value. `support` therefore refuses such
  weights too, and so does the prelude's `dist.pmf`, which folds over
  `support`; the `pmf` builtin stays raw. Likelihood weighting refuses only
  the draws its runs reach. The released `dist.sample-lw` reports E0901
  when every run drew from zero mass (a zero-mass run beside possible ones is
  a zero-probability row) and E0902 for invalid weights.
  `posterior.run-exact-v1` on a model sampling `Categorical([])` reports
  `E1544 … E0911` instead of `E1545`. Warp's sampled and exhaustive lanes fail
  such a generator instead of crashing or passing over zero cases, and the
  Warp cache tag moves from `warp-v3` to `warp-v6` (with the `UniformInt`
  change below), so cached verdicts are recomputed once. Warp's sampled lane and `jacquard review`'s sampled cases
  draw over the same total as the root sampler, and `jacquard review` judges
  a Distribution domain's total by the same ascending-sum rule (E1012), also
  after merging equal values (in exhaustive reviews too, and whatever the
  order of the equal values). The `jacquard dist-diff` posterior cache key moves from
  `dist-diff-v2` to `dist-diff-v3` (now `dist-diff-v4`, see below) for the same reason: an older entry may hold
  a posterior from weights enumeration now refuses. A NaN weight in these messages is written `nan` on every
  platform. Valid distributions draw exactly as before, in the interpreter and
  in native binaries (except `UniformInt` ranges of more than 2^32 values; see
  the next note). No identity changes.
- **UniformInt ranges wider than Int (correction).** Every non-empty
  `UniformInt` range is now drawn, scored and enumerated correctly, including
  ranges whose size exceeds the largest Int such as
  `UniformInt(min-int, max-int)`. Before, such a range drew `lo` every time or
  values outside its bounds, `pmf` returned a negative or infinite mass,
  `support` returned `nil` or crashed, and native binaries drew differently
  from the interpreter. A range of more than 2^32 values is now drawn exactly
  uniformly from integer RNG bits (with rejection, so one draw can consume
  several RNG outputs), so seeded draws from such ranges change in both
  engines, including ranges whose size fits in an Int, such as
  `UniformInt(0, 4294967296)` or `UniformInt(0, max-int - 1)`. Before, the
  float formula, in a range of more than 2^52 and fewer than 2^53 values, made
  some values at least twice as likely as others or left them unreachable, and
  a range of more than 2^53 values could reach at most 2^53 of its values. Seeded draws from ranges of at most
  2^32 values are unchanged; they still scale one uniform float by the size
  n, which reaches every value and is uniform to within a factor below
  1 + 10^-6, while `pmf` reports the ideal 1/n. The
  enumeration cap's error now names the exact size. Warp shrinks a
  `UniformInt` choice over more than 2^16 values by trying `lo` and then
  halving the distance, so shrunk counterexamples for such ranges can differ.
  The Warp cache tag is `warp-v6` (see above), and the `jacquard dist-diff`
  posterior cache key moves on to `dist-diff-v4`, because an earlier driver
  enumerated the full range as empty and cached a posterior missing that
  branch. Both caches recompute once. No identity changes.
- **Bernoulli and UniformInt have element types (soundness fix).** A
  construction of the prelude's `Bernoulli(p)` is now a `Distribution Bool` and
  of `UniformInt(lo, hi)` a `Distribution Int`, matching what sampling, `pmf`,
  `support`, the inference drivers, Warp and native code produce. Before, both
  were `Distribution a` for any `a`, so a draw could be used at any type: for
  example `text.length(sample(Bernoulli(0.5)))` checked and then failed at run
  time, `pmf(Bernoulli(0.5), "x")` returned `0.0`, and
  `observe(Bernoulli(0.5), 3)` gave a `NaN` weight. Such programs are now
  refused at check time (E0801, or E0804 against an annotation), and so is an
  annotation that claims a draw is polymorphic, such as
  `forall a. () ->{Dist} a` over `sample(Bernoulli(0.5))`: write `Bool` (or
  `Int`). Printed signatures narrow accordingly, for example from
  `forall a. () ->{Dist} a` to `() ->{Dist} Bool` and from
  `forall a. () ->{} Distribution a` to `() ->{} Distribution Bool`, so the
  interface-v1 `signature` of an exported function that builds or samples one
  of these distributions changes, and with it the interface identity and
  `interface diff`; term and prelude hashes do not change. A behavior review
  domain that is a Bernoulli or UniformInt for a parameter of another type is
  refused (E1012), and host protocol v0 refuses a `bernoulli` or `uniform-int`
  value sent for a `Distribution T` whose `T` is not `Bool` or `Int` (E1603).
  Patterns are unchanged: a match on a distribution keeps its declared type
  and exhaustiveness still lists all three constructors. A program's own type
  with the same constructor names is unaffected.
