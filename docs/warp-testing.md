# Warp — The Jacquard Testing Framework, Design and Implemented Reference

Status: Warp ships in Jacquard 0.3 with typed discovery, hermetic/world lanes,
seeded and exhaustive properties, schedule exploration, cache, coverage, and
relational cases. Historical phasing in section 11 remains as the design
record, and statements explicitly marked as future work remain non-claims.

Companion to the stdlib design; assumes its rings, conventions, and notation.
"Warp" is the shipped framework name (the warp is the fixed set of threads the
jacquard weaves through, which is what a test suite is to a program). The
library names themselves live under `test.*` and `check.*`, because the
stdlib's first principle says predictable names beat clever ones, and that
principle applies to its own tooling.

The framework has three unfair advantages, all inherited rather than built. Rows
prove hermeticity, so the checker sorts unit tests from integration tests and makes
flakiness impossible for the former. Handlers replace the entire mocking industry,
because injecting a fake world is what a handler is. Merkle hashing replaces test
selection, because a pure test's hash changes exactly when its transitive
dependencies do. Everything below is elaboration of those three sentences.

Unless a fence is labeled `jacquard doctest=...`, blocks in this design document
are signature catalogs, command sketches, cache-key notation, or explicitly
described pseudocode rather than complete source files. Executable fences are
kept byte-identical with fixtures by the docs-doctest lane.

---

## 1. Core: one effect, two test types

```jacquard doctest=warp-check-effect mode=check fixture=warp-check-effect.jac stdout=warp-check-effect.stdout stderr=empty exit=0
multi effect Check a where {
  check : (Bool, Text) -> ()
  fail : (Text) -> a
}
```

A test is an ordinary definition of an ordinary type. There is no annotation, no
naming convention, no registration call:

```jacquard doctest=warp-test-types mode=check fixture=warp-test-types.jac stdout=warp-test-types.stdout stderr=empty exit=0
type Test =
  | Case Text (() ->{Check} ())
  | Prop Text (() ->{Dist, Check} ())
  | Group Text (List Test)

type WorldTest =
  | WCase Text (() ->{Check, Fs, Net, Clock, Console} ())
```

Discovery is type-directed: `jacquard test` scans the name index for definitions whose
checked type is `Test` or `WorldTest`. The interesting part is the rows in the
constructor fields. `Case` holds a thunk with the closed row `{Check}`, so the
checker rejects any test body that touches the clock, the filesystem, randomness, or
anything else unhandled. You cannot accidentally write a flaky unit test; the
program does not typecheck. `WorldTest` is where world rows are legal, and the
unit/integration split stops being a convention enforced in code review and becomes
two types the compiler distinguishes.

Test files use the same extension-based syntax selection as the rest of the
CLI: `jac test suite.jac` reads public surface syntax, while `suite.jqd` remains
available for kernel/debug fixtures. Both routes are declaration-only; a
top-level expression fails with `E1001` before discovery.

One consequence stated as policy: the runner never retries a `Test`. A hermetic
failure is real by construction, and retry loops exist only in the `WorldTest`
lane, where the row admits an unreliable world.

## 2. Assertions

Dictionary-passing pays off here, since messages come from `Show` and comparison
from `Eq`, explicitly. This is an interface catalog: the function bodies live
in the prelude and standalone signatures are not complete surface source.

```text
check.true : (Bool, Text) ->{Check} ()
check.eq : forall a. (a, a, Eq a, Show a, Text) ->{Check} ()
check.some : forall a b. (Option a, b, Text) ->{Check} ()
check.fails : forall a | e. (() ->{Abort | e} a, Text) ->{Check | e} ()
check.throws : forall a b | e. (() ->{Throw | e} a, (b) ->{| e} Bool, Show b, Text) ->{Check | e} ()
```

`check.fails` deserves a note: testing a failure path means handling the failure,
so the assertion is itself a handler around the body, about five lines of ring 1.
The runner (`test.run : forall a | e. (() ->{Check | e} a) ->{| e} Report`) is a `Check` handler
that collects soft failures and catches `fail`; a `Case` whose report contains zero
checks draws a warning, so a test cannot silently assert nothing.

## 3. Handlers are the fixture system

Ring 3's world effects each ship a test handler, and together they make mock
libraries a category error rather than a dependency:

| handler | behavior |
|---------|----------|
| `clock.fixed(t)` | `now` returns `t`; `sleep` advances it, so timeout logic runs instantly |
| `fs.in-memory(files)` | a `Map Text Text` pretending to be a disk |
| `net.scripted(script)` | responses served from a list; running out is a failure |
| `console.scripted(lines)` | canned input, captured output |
| `infer.scripted / infer.cached` | canned or cache-backed model completions, per the whitepaper's `Infer` direction |

Composition is nesting, and a `WorldTest` that installs all its own fake-world
handlers becomes a `Test`, checked as such. That sentence is the migration path
from integration to unit coverage, and the types verify each step of it.

### Record and replay

Fixtures beyond hand-written scripts come from recording. Serialization uses the
language's own homoiconic form as the wire format. The record-shaped `Codec`
is deliberately pseudocode because records are unsupported, and the two test
entries are signatures without bodies.

```text
type Codec a = MkCodec { encode : (a) ->{} Code, decode : (Code) ->{} Option a }

test.record : (() ->{E | e} a, codecs) ->{E | e} (a, Log)     -- per world effect E
test.replay : (Log, () ->{E | e} a) ->{| e} a
```

A `Log` is a list of (operation, arguments, result) triples as `Code`, stored
content-addressed like everything else. That placement matters: a test referencing
a fixture references its hash, so editing a fixture changes the test's hash and the
cache (§7) invalidates itself with no bookkeeping. Replay has two modes. Strict
mode fails when the live op sequence diverges from the log, which turns every
recorded fixture into an interaction contract and makes behavior drift a test
failure with a diff. Loose mode matches by operation and arguments, for tests that
should tolerate reordering.

## 4. Properties: generators are distributions

A generator is a `Dist` computation, so the property system is a reuse of ring 2
rather than a subsystem. These are signature sketches with omitted bodies and
an ellipsis standing for additional combinators, so they are not executable.

```text
prop.for : (Distribution a, (a) ->{Check | e} ()) ->{Dist, Check | e} ()

gen.list : (Distribution a, Int) ->{Dist} List a
gen.option, gen.result, gen.pair, ...            -- combinators over Distribution
```

The flagship behavior falls straight out of the M3 thesis. The same `Prop`, byte
for byte, runs under two handlers. This fence is a shell command sketch, not
Jacquard source.

```console
jacquard test                      -- sampling handler: N random cases, seeded
jacquard test --exhaustive         -- enumeration handler: every case, budget-bounded
jacquard test --schedules 100 --seed 42  -- reproducible Async interleavings for Cases
```

Under sampling it is QuickCheck. Under enumeration, for generators with small
finite support, the identical property becomes a proof over the whole scope, and
the runner reports "verified exhaustively (128 cases)" instead of "100 samples
passed". Small-scope exhaustiveness stops being a separate tool with separate
generators; it is a flag.

The schedule lane is separate from property-data sampling. It reruns each
hermetic Case under unbiased SplitMix64 bounded-integer choices from the exact
runnable queue. The root seed is mixed with the Case's Merkle member hash and
length-framed relative group/Case label path, excluding the renameable top-level
name, plus the leaf's zero-based structural index path. The framing distinguishes
embedded NUL bytes and the indices distinguish duplicate labels, while a rename
or another test being added, removed, or served from cache does not move its
stream. The same identity is pinned in the replay trace header. A failure prints
the child decision seed and exact rerun command; a canonical versioned log is
included only when the scheduler completed one. Scheduled failures are not
cached, preventing a moved suite from receiving a stale source/prelude command.
`--schedules` requires a positive count and an explicit `--seed`; it never
consults host randomness.

The GM.4 governance suite is the concrete policy-scale instance. The eight
named properties in `test/cli/governance-policy-laws.jqd` cover risk and
confidence monotonicity, Forbidden absorption, dry-run totality, tightening,
Call hash stability and sensitivity, and BoundPolicy mismatch rejection. Their
finite exhaustive supports range from 5 to 4,000 cases, spanning all ten valid
live threshold pairs, all four risks, both simulator states where relevant,
and the confidence grid `0.0, 0.25, 0.5, 0.75, 1.0`. A unit `Case` separately
pins adjacent representable values around `0.5`, inclusive endpoints,
out-of-range finite values, NaN, and both infinities. Failure labels carry the
policy values and canonical hashes needed to replay a counterexample.

### Shrinking without shrinkers

Shrinking follows Hypothesis rather than QuickCheck: shrink the choices, never the
value. The sampling handler already sits between the generator and its randomness,
so it records the choice log (which distribution, which outcome) as it runs. The
property driver owns its property's `sample` and `observe` even when the run
grants `dist`: a root grant never answers them, so every draw is logged and
replayable. On
failure, the shrinker edits the log toward canonical simplicity (delete spans,
move `UniformInt` choices toward the low bound, prefer earlier `Categorical`
entries, prefer `False`; a `UniformInt` choice over more than 2^16 values tries
the low bound first and then halves its distance from it, instead of stepping
down one value at a time) and replays the generator with logged choices forced,
sampling fresh only past the log's end. Every candidate the shrinker produces is
a value the generator could emit — candidates that break positional alignment
across sample sites are detected as divergence during replay and skipped, never
misreported — so invariants encoded in the
generator survive shrinking and per-type shrinker functions do not exist anywhere
in the framework. Honest limit: shrink quality depends on each distribution
declaring which outcomes count as simpler, and that ordering is part of ring 2's
contract per constructor.

One asymmetry between the two prop handlers, stated so nobody trips on it: the
SAMPLING driver ignores `observe` (it resumes with unit and drops the weight);
only the EXHAUSTIVE driver scales and prunes branches by observation weight. A
`Prop` that conditions its generator therefore only means what it says under
`--exhaustive`; under sampling the condition is silently inert. Rejection-style
resampling for the sampling lane is future work.

Both drivers refuse a generator whose sample site cannot be drawn from: an
empty `Categorical`, a negative, NaN or infinite weight, or weights that sum to
infinity (summed in ascending order, so the decision does not depend on entry
order) or to zero. The sampling driver reports the property as an error and
the exhaustive driver fails with E0902, instead of drawing entries the weights
did not select or passing vacuously over zero cases. Zero-weight entries of a
site with positive total mass are still pruned. The sampling driver draws over
the same total as the interpreter's draw (`Infer_dist.draw_total`: the
ascending sum when only the entry-order sum overflows), so for the same
uniform it picks the entry the root sampler would.

## 5. Relational cases

Ordinary `Case` says that checks pass in one execution. A relational case says
that the result is unchanged across a controlled variation. Warp discovers one
by its checked `WarpDecl body result input` head, not by its source name:

```text
type Variation body result input =
  | VarySchedule(Int, () ->{} result)
  | VaryWorld((body) ->{} result, (body) ->{} result, body)
  | VaryValue(Distribution (input, input), (input) ->{} result)

type WarpDecl body result input =
  | SameUnder(Text, Variation body result input)
```

The carrier is closed but parameterized: each variant stores everything it
needs, while the type parameters preserve the real payload types. These are
ordinary prelude types and constructors; they add no kernel form, erasure,
existential, or cast.

Choose the variation that names the dimension under test:

- `VarySchedule(n, thunk)` runs a closed thunk under `n` distinct,
  deterministically derived schedules. The derivation mixes the suite
  `--seed` with the declaration's Merkle member hash and length-framed case
  label, so the same declaration and seed repeat exactly. Results are compared
  with run 1 in order. The case owns `n`; a global `--schedules` option does not
  form a second cross-product. Under `--exhaustive`, Warp explores the callable's
  schedule tree with a world cap of `min(n, --budget)` and passes only when that
  bounded search is complete.
- `VaryWorld(handler_a, handler_b, subject)` applies both handlers to the same
  stored zero-argument thunk subject. Use it for a live-shaped handler and a
  scripted or rehearsal twin. The checker requires equal fully elaborated
  subject and outward rows before ordinary unification; different source
  spellings are fine when their checked rows agree. That constraint travels
  with the frozen constructor's checked type, including through aliases.
- `VaryValue(generator, function)` samples one pair from the distribution with
  a seed derived from the suite seed and case identity, then applies the closed
  function to each member. Use it for configuration, secret-like inputs, or
  other values whose influence should be absent from the result. It is exact
  equality for the sampled pair, not a statistical distribution comparison.

All three forms are hermetic. Scheduled thunks, handlers after discharging the
subject row, and value functions close at `{}`; a Channel-using scheduled thunk
therefore receives the same closed-row refusal as an ordinary `Case`. Completed
results are rendered through `Value.show` plus LF and compared with the frozen
RW.2 result-only comparator. A mismatch reports the first canonical
`value-divergence`; a constituent runtime failure remains a hard case failure.

Relational declarations use Warp's hermetic result cache. Their member hash
covers the stored variation values transitively, and the cache key additionally
binds the variation kind, suite and derived seeds, schedule count, and seeded or
exhaustive mode and budget where applicable. Changing the declaration, `n`, or
suite seed reruns the case; `--no-cache` bypasses both lookup and storage.

`SameUnder` intentionally has no root authority. When the varied dimension is
a root grant, process Console, or Secret resolver, use
`jacquard relate` and the Layer-2 contract in
[Relational Warp lanes](relational-warp.md) instead.

## 6. Fault simulation

One small effect turns the fixture handlers into a simulation rig:

```jacquard doctest=warp-fault-effect mode=check fixture=warp-fault-effect.jac stdout=warp-fault-effect.stdout stderr=empty exit=0
multi effect Fault where {
  flaky : (Text) -> Bool
}
```

The scripted world handlers consult `flaky` before each operation and simulate the
failure (timeout, refused connection, missing file) when told to. Three handlers
interpret it. This list names handlers and arguments but omits complete calls
and surrounding test bodies, so it is intentionally elliptical pseudocode.

```text
fault.none                       -- happy path
fault.random(p, seed)            -- chaos with a replayable seed
fault.all                        -- multi-shot: explore BOTH answers at every site
```

`fault.all` is the dev plan's Choose smoke test grown up. It resumes each `flaky`
site twice, so a test body with n fault points explores all 2^n executions
exhaustively and deterministically, and "the retry logic survives every
single-fault and double-fault scenario" becomes a unit test instead of an outage
retrospective. Combined with `clock.fixed` and scripted worlds, this is
deterministic simulation testing in the FoundationDB style, assembled from
library parts, with the exponential budget capped by the same mechanism as
`--exhaustive`.

### Exploring every outcome of your own effect

`fault.all` explores two answers of one built-in effect. For an effect a program declares
itself, `explore.all` explores every answer you list. A forwarding handler answers each
operation with `explore.branch(site, outcomes)`:

```text
multi effect Bank where {
  debit : (Text, Int) -> Outcome
  journal : (Text) -> ()
}

bank-world(body) = handle body() {
  | return v -> v
  | debit(account, n) resume k -> k(explore.branch("debit", [Ok, Rejected, Timeout]))
  | journal(line) resume k -> k(())
}

safe-test : Test
safe-test = Case("every execution is safe", fn () ->
  check.true(list.all?(explore.all(fn () -> bank-world(fn () -> transfer("a", "b", 5))), safe?),
             "safe on every execution"))
```

`explore.all(thunk)` resumes the continuation once per outcome, depth first in list order,
and returns one `(value, path)` pair per completed execution. The path names each choice as
`site=index`, for example `["debit=0", "credit=2"]`. An empty outcome list ends that
execution without a result, so a clause can prune. The user's effect must be `multi`:
exploring resumes the continuation captured at `explore.branch`, which includes the forwarding
clause. State an execution needs, such as a simulated bank, is threaded by the forwarding
handler or kept in `state.scoped` inside the thunk; each execution starts from the state at
its branch point.

`jacquard test` reports how many executions each `Case` or `WCase` explored, and whether
the exploration completed:

```text
PASS safe-test/every execution is safe (1 check, 129 executions explored, complete)
```

`explore.all` stops after 10,000 executions, and `explore.up-to(limit, thunk)` sets another
limit. An exploration that reaches its limit before every outcome has been explored is a
runtime failure (E0905, as for an exhaustive property over its budget), wherever it runs:
in a test body, a top-level value, a property or a relational case. It never returns a
partial list. If a program catches the failure (an `async.scope` turns it into a `Failed`
value), the test during which it happened still fails and is not cached, and the run exits
1 with a closing line naming the number of capped explorations, so no test or run passes on
executions it skipped.

An exploration that an effect escapes partway is **abandoned**: it began and never finished,
so it returns nothing and nobody saw the executions it did not reach. The usual way is an
`abort` (or `throw`) inside the explored thunk handled outside `explore.all`:

```
example = Case("exploration", fn () -> {
  let runs = abort.or(fn () -> explore.all(fn () ->
    if explore.branch("flip", [True, False]) then abort() else 1), [])
  check.true(list.all?(runs, fn (r) -> match r { | (v, _) -> eq(v, 2) }), "always 2")
})
```

Here the first execution aborts, `abort.or` returns its fallback `[]`, and the check holds
vacuously although the second execution would have returned `1`. The runner keeps a record of
every exploration from the moment it begins, so it sees this one end without finishing. An
ordinary run still passes the case and adds a note naming the exploration (its number in the
order the case began them), the path it escaped from and how many executions it had
completed:

```text
PASS example/exploration (1 check)
  note: exploration 1 was abandoned on path [flip=0] after 0 completed executions: an effect escaped it before it finished; `jacquard test --strict` fails this test
```

`jacquard test --strict` reports the case `UNFINISHED` with the same reason. An `abort`
handled inside the explored thunk is not an escape: that execution completes with the
handler's value. Pruning with an empty outcome list is not one either: a pruned path ends the
execution on purpose, and the exploration still finishes. An abandoned exploration's count is
not printed on the `PASS` line, which counts only explorations that finished. A hard failure
inside an explored thunk (`fail(message)` or a runtime error) also leaves the exploration
unfinished: the test fails anyway and its `FAIL` line does not mention it, while the `--report`
file records the exploration as abandoned, with `abandoned_on` naming the path of the execution
that failed.

One more shape cannot be credited: an operation inside an exploration answered with
`explore.branch` by a handler *outside* it (for example a world handler between two nested
`explore.all` calls). The outer exploration then resumes the inner one once per outer outcome,
and an escape in one of those resumptions is hidden by another that finishes. The runner marks
such an exploration as resumed by an enclosing exploration (`explore.all`, `explore.up-to` or
`explore.traced`); an ordinary run notes it and `--strict` does not credit the test, even when
every resumption happened to finish. Put the handler inside the inner `explore.all` instead.
A user handler outside the exploration that calls the same continuation twice also
makes completion uncertain. A property driver taking a sample inside the exploration
has the same restriction in sampled and exhaustive runs. Draw the input first, then
explore the executions for that input. A single local resumption remains safe.

The count is the number of executions that finished before the exploration ended, followed by
a completion status. `resumed from outside` means completion is uncertain. `complete` means every outcome was explored, including a tree of exactly the
limit. `abandoned` means that, besides the explorations that finished, the case ran one that
was abandoned (above); a note line names it. `capped` means the exploration stopped at its
limit with outcomes left; the case fails, and the count is the limit, not the size of the tree:

```text
FAIL over-limit/three of four (3 executions explored, capped)
```

A test that ran several explorations reports their sum, and is `complete` only when every one
of them was. An exploration inside an explored thunk runs once for each outer execution that
reaches it, and each run is counted, so the total is a number of executions run and not a number
of distinct paths. A case run under `--schedules N` explores again in each of the N runs, which
repeats the same choices: its line gives the count of one run, `10 executions explored in each
of 3 schedules`, or `up to 10 executions explored in one of 3 schedules` when the runs differ
(the body's choices depend on the schedule), and never the sum over runs.
A case that explored but made no checks reports the count on its `WARN` line. A cached
result repeats the count it was stored with; a capped case is never cached, so `capped` always
describes this run. The closing line counts explorations, not executions, and counts only those
capped during the suite it closes: when one command runs several suites (the test entries of a
bundle), each suite reports and fails for its own. A top-level value whose exploration is capped
fails every case that reads it, in every suite: a failed value is not kept, so each reader evaluates
it again. `Prop` and relational cases do not print counts. A count is reported by the case
that runs the exploration: an exploration in a top-level value that several cases read is
evaluated once, so only the first case to read it reports the count (its limit still applies
to every reader). Check labels inside an explored thunk do not name the path; collect the
paths from the result to report which executions failed. The `--report` file records, for each
exploration, the path of the execution in which the test's first failed check ran, when that
check ran inside the explored thunk.

`jacquard test --scaffold FILE.jac` writes this boilerplate for you. It checks FILE and prints
a test source to save next to it, then run with `jacquard test FILE.jac FILE-explore-test.jac`:

- for each effect FILE declares without type parameters and with only `multi` operations, an
  `<effect>-world(body)` forwarding handler and an
  `<effect>-runs(thunk)` helper over `explore.all`. An operation returning `Bool`, `()` or a
  non-opaque type FILE declares whose constructors take no fields answers with all its outcomes; any
  other operation answers from a generated `<op>-outcomes() = scaffold.todo-outcomes()` marked
  TODO (the marker is an empty list, which prunes, so the scaffold runs before you fill it in). Types and effects are read from what
  FILE installs, by identity, and declarations in raw `jqd { }` blocks count. A name means its
  last declaration, but an operation keeps the type it was declared against: when a later type
  takes that type's constructor names, the operation's outcomes become a TODO list. An effect
  FILE declares again later with a different declaration, one whose operation name a later
  effect also declares (a handler clause names its operation, and the name now means the later
  one), one with type parameters, one with no operations and one that is not `multi` are not
  explored, and a comment says which and why. A declaration repeated unchanged is the same
  declaration;
- for each top-level function whose checked effects are exactly one of those effects, a `Case` that
  explores it with placeholder arguments (`0`, `""`, `False`, `0.0`, `[]`, `()`, and `0` for a
  type variable), each wrapped in `scaffold.todo-argument(...)`, and checks the property
  `scaffold.todo-property`, which holds for every run, with TODO in its label. Replace the
  placeholders too: an argument such as `0` may divide by zero, or make the function return
  before it performs any operation (one execution explored). A function with
  other parameter types or several effects gets a TODO comment instead, as does one that
  performs an effect that is not explored. A name defined more than once gets one decision, for
  the definition it is bound to, since that is the one a Case calls; generated field accessors
  are not entry points. A scaffold in which no function got a Case ends with a comment saying
  so. A generated name
  drops a trailing `?` or `!` from the name it is built from (`valid?` gets `valid-explored`).

A function whose recursion depends on an outcome, such as `walk(n) = if flip() then
walk(int.add(n, 1)) else n`, has no last execution: each execution finishes, but there are
infinitely many, so any exploration of it stops at its limit and its Case fails with E0905
(`explore.up-to(50, ...)` fails after 50). Each execution is also longer than the one before,
so reaching the default 10,000 takes long and uses much memory. Bound the recursion in the
function instead, for example with a depth parameter. A function that makes many choices can
reach the limit the same way (nine operations with three outcomes each make 19,683
executions).

The output is formatted, and is checked with FILE before it is printed, the way `jacquard test`
loads the two files. E1017 refuses a file with no `multi` effect; a file that already defines a
name the scaffold would define (rename it), or redefines a prelude name the scaffold relies on
(the type `Test`; `Case`, `True`, `False`, `check.true`, `list.all?`, `explore.all`,
`explore.branch`), since the scaffold would then test something else or go undiscovered. Names
are taken from what the file installs, including raw `jqd { }` blocks and generated field
accessors (`type Explore = | Plan(all: Int)` generates the accessor `explore.all`); and a file that `jacquard test`
could not load with its scaffold (a top-level expression, or two generated names that coincide, as
for `valid?` beside `valid`). Evidence: `test/cli/test-scaffold.t`.

A worked example, from `--scaffold` through a finished property, a pruning model and a failing
path, is in the agent guide's [skill/warp.md](skill/warp.md#exploring-every-outcome-a-worked-example);
the documentation tests run its commands and compare their output with the recorded copy.

### Traces: what the model was asked

`explore.all` returns each execution's value and path. A test that needs to know what the
function *did* (was `pay` called once, did a status check come before the retry) used to keep
that record by hand, in the model's state. `explore.traced(world, body)` keeps it:

```text
runs() = explore.traced(fn (body) -> service-world(body), fn () -> charge("k1"))
```

`world` is the model: a function that runs the thunk it is given under its handlers, as the
models above do. `body` is the call under test. The result is one `ExploredRun(ended, result,
choices, trace)` per execution, in `explore.all`'s order:

| part | what it holds |
|---|---|
| `ended` | `RunReturned(value)`: what `body` returned, before the model's `return` clause changed it. `RunStopped`: the execution ended and `body` never returned (the model did not resume a call). `RunFailed(code)`: a runtime failure, by diagnostic code (`uncoded` when it has none). `RunExcluded`: a choice had no outcomes |
| `result` | `Some` of what `world` itself returned, for a run that returned or stopped: `body`'s value as the model's `return` clause left it, which is where a model that threads state puts its final state. `None` for a failed or excluded run |
| `choices` | a `TraceChoice(site, occurrence, index, outcome)` per `explore.branch` call, in order. `occurrence` counts from 1 the choices with that site in this execution, so a retry's second attempt is occurrence 2 of the same site. `$"{site}={index}"` is `explore.all`'s path label |
| `trace` | a `TraceEvent(operation, arguments, response)` per operation that `body` performed and the model answered, in the order the execution performed them. `response` is `Some` of the value the call was resumed with, or `None` if it never was |

Arguments, responses and outcomes are text in the `debug.inspect` spelling (`"k1"`, `timeout`,
`mk-pair(1, 2)`). A value that is not data (a function, a resumption, a secret, a handle) is
recorded as a marker such as `<closure>` or `<secret>`: its contents are never read.
`ended` and `result` hold the program's own values, as `explore.all`'s results do.

What is recorded, as `test/cli/exploration-traces.t` shows case by case:

- Only what crosses the boundary between `body` and the model. An operation `body` handles
  itself is not an event. Neither is an operation the model performs while answering (its
  `explore.branch` calls are the `choices`; a call it forwards to an outer layer of the model is
  the model's own business). An operation of `body` that passes an inner layer and is answered
  by an outer one is recorded once.
- Each execution has its own trace. Executions that share a prefix of choices share that
  prefix of events and nothing else.
- A runtime failure ends the execution it happens in, as `RunFailed`, and the exploration goes
  on with the others. (`explore.all` stops at the first failure.)

To keep a field out of the result, name it: `explore.traced-up-to(limit, hidden, world, body)`
takes a list of `HideArgument(operation, position)` and `HideResponse(operation)`, with the
operation named as the trace names it (`write-file`) or qualified by its effect
(`workspace.write-file`). A rule applies to every operation with that name. A hidden field is
recorded as `<withheld>`: the value is never read into the trace. A rule that names no operation
the execution performs hides nothing and is not reported, so check the spelling against a
trace. Choice sites and outcomes are the model's own text
and are not hidden: a model that puts a key in a site name shows it there.

Limits. An exploration that stops at a limit fails with E0905, like `explore.all`: no test
passes on a shorter list. The limits are the execution limit (10,000, or `limit`), 1,000
recorded calls in one execution, and 128 MiB of recorded data. The data is weighed, not
measured: 64 bytes for every node of a recorded value (a number, a text, a constructor or a
tuple, at any depth) plus the bytes of its text and of its constructor names. A value that is
not data counts as one node and is recorded as a marker: a function as `<closure>`, a quoted
code value as `<code>`, never as its form. An execution weighs its arguments and
responses, each choice it met (64 bytes, the site, and every outcome the choice offered) and
the value it returned; the limit applies to one execution and to the sum over all of them, so
a prefix that several executions share is weighed once for each. The world's own `result`
values are the program's and are not weighed. A value is weighed before it is copied, so one
too large for the limit, such as a small value shared along many paths or a long list of
large outcomes, stops the exploration without being copied. The limit bounds the record, not
the process, whose memory also holds the program's own values. Under
`--alloc` everything recorded and the returned list are charged to the allocation budget, and
running out is E0921 as for any other run. The runner counts the executions like any other exploration
(`4 executions explored, complete`).

The world runs on a fresh continuation. It must handle every effect `body` performs, and may
itself leave only `explore` and the effects a root grant answers (`--allow console`); a handler
around the `explore.traced` call does not reach it, and a program that relies on one is refused
when it is checked (E0839). The modeled effect must be `multi`, as for `explore.all`: a
`once` operation can be resumed in one execution only, and each later execution that resumes
it is a `RunFailed("E0906")`. A model that resumes one call twice in one execution is refused
at run time, since that call has no single response: offer the two answers as outcomes of one
`explore.branch` instead. That includes a model that explores by itself (`explore.all` or
`explore.traced` inside the world) and resumes the call in more than one of those executions;
resuming it in exactly one is recorded as the call's answer. It also includes a model whose
own `explore.traced` answers the call once and then explores a choice that `body` makes
afterwards: when more than one outcome of that choice goes on to run more of `body` (to a
further call, or just to its return), the rest of `body` has run more than once, and the outer exploration is refused in the same way,
whether or not the inner exploration finished. The refusal reads "one execution has no single
trace" and names both causes. A world that calls `body` more than
once in one execution gets one trace with the events of every call, and `ended` holds the value
returned last. An operation performed by a function `body` returned, after the call has
returned, is not an event.

Cost, measured on this implementation with a model of one choice per call, three-way in the
first two rows and two-way in the third (wall time
and peak memory of `jacquard run`, one run each, with the execution limit raised to 200,000):

| tree | `explore.up-to` | `explore.traced-up-to` |
|---|---|---|
| 81 executions, 4 calls each | 0.12 s, 19 MB | 0.09 s, 19 MB |
| 19,683 executions, 9 calls each | 0.51 s, 57 MB | 0.43 s, 156 MB |
| 65,536 executions, 16 calls each | 2.4 s, 218 MB | stops at the 128 MiB limit after 25,811 executions: 0.75 s, 317 MB |

On these fixtures tracing costs memory, not time: the result holds every event of every
execution. Each recorded value is also copied once, so time grows with the data recorded; one
execution that makes 400,000 choices takes about a second.

One cost is the evaluator's and not tracing's own, and neither fuel nor the byte limit counts
it. Like every built-in that runs a function (`dist.sample-lw` is another), `explore.traced`
lets the evaluator check everything `world` and `body` can reach before the first execution,
and check the value each execution's run hands back when it ends. The checks are quick for
ordinary data and slow for a very large value: measured here, the first one takes about 45
seconds for a held list of 3,000,000 elements and about 30 seconds for a held quoted form of
65,536 nodes, whether or not the value is ever passed to the model. An execution that returns
such a value pays again at its end, so a tree whose executions all return one pays once per
execution: with a quoted form of 16,384 nodes returned by every execution, 4 executions take
about 2 seconds and 16 take about 6, the same as `dist.sample-lw` drawing 4 and 16 samples of
the same function. Return small values from large explorations.
`explore.all`, `explore.up-to` and `explore.branch` are unchanged. The prelude gained
definitions, so its identity changed, and with it whatever records that identity (an
exploration log's header, a behavior review's id, a project pin).

### Asking questions of a trace

The `trace.*` functions turn a trace into a property. They are plain functions over the lists
`explore.traced` returns, and each answers `TraceHolds`, `TraceFails(why)` or
`TraceUnclear(why)`.

```text
keyed = [("pay", 0), ("lookup", 0)]

one-accept(trace) = trace.per-key(trace, keyed, fn (events) ->
  trace.at-most(events, OpAnswered("pay", "accepted"), 1, "accepted pay"))

checked(trace) = trace.per-key(trace, keyed, fn (events) ->
  trace.separated(events, OpCalled("pay"), OpCalled("lookup"), "pay again with no lookup between"))

paid-once = Case("a key is accepted at most once", fn () ->
  trace.check(explore.traced(service, fn () -> checkout("k", 5)), "one accepted pay per key", one-accept))
```

A failing check names the first failing execution by its path, then the reason and the trace:

```text
FAIL bad/the hasty caller looks up before paying again (5 executions explored, complete)
  - lookup before paying again: on path [pay:k=2,pay:k=0]: key "k": pay again with no lookup between: pay("k", <withheld>) = accepted; trace: pay("k", <withheld>) = timeout ; pay("k", <withheld>) = accepted
```

A pattern says which events are meant:

| Pattern | Matches an event that |
|---|---|
| `OpCalled(operation)` | calls the operation |
| `OpCalledWith(operation, position, argument)` | calls it with that argument at that position, from 0 |
| `OpAnswered(operation, response)` | calls it and got that response |
| `OpUnanswered(operation)` | calls it and was never answered |

Operations are named as the trace names them. Argument and response texts are spelled as the
trace spells them, which is `debug.inspect`'s spelling: the text `k` is `"\"k\""`, the
constructor `Accepted` is `"accepted"`, the number five is `"5"`.

| Function | Answers |
|---|---|
| `trace.at-most(trace, pattern, limit, what)` | at most `limit` events match |
| `trace.occurs(trace, pattern, what)` | some event matches |
| `trace.each-preceded(trace, pattern, by, what)` | every `pattern` event has a `by` event somewhere before it |
| `trace.each-followed(trace, pattern, by, what)` | every `pattern` event has a `by` event somewhere after it |
| `trace.separated(trace, pattern, by, what)` | between two `pattern` events there is a `by` event |
| `trace.per-key(trace, keyed, property)` | `property` holds for each key's events |
| `trace.both(first, second)`, `trace.all(answers)` | every answer holds; a failure wins over an unclear answer |
| `trace.first-failure(runs, property)` | `None`, or the first run that does not hold, as text |
| `trace.check(runs, label, property)` | the same as a check for a `Case` |

`what` is the text a failure starts with. `keyed` lists each operation that carries a request
key with the position of that argument; `trace.per-key` gives the property one key's events at
a time, in order, so two requests in flight at once are judged separately. Events of operations
that are not listed take no part, so list every operation the property mentions: a `lookup`
that is not listed is not among a key's events, and a rule that needs one fails. A listed
position the call does not have makes the key not observable.

For anything else there are the readers `trace.operation`, `trace.argument`, `trace.response`
(each field is `FieldShown(text)`, `FieldWithheld`, `FieldOpaque(marker)` or `FieldMissing`),
`trace.matches`, `trace.key-of`, and the renderers `trace.show`, `trace.show-event` and
`trace.path`, and `trace.events` for the trace of a run. Four readers answer over a whole trace
and say so when they cannot: `trace.count(trace, pattern)` is `Some(n)`, or `None` when some
event cannot be told against the pattern; `trace.keys(trace, keyed)` and
`trace.for-key(trace, keyed, key)` are `Some(...)`, or `None` when a listed operation's key is
not observable, since that event may belong to any key. `trace.certain(trace, pattern)` is the
events that certainly match and `trace.unclear(trace, pattern)` the events that cannot be
told; the two are meant to be read together, and `trace.certain` alone says nothing about the
events it leaves out.

**A question the trace cannot answer is unclear, and unclear does not pass.** When a hide rule
withheld a field a pattern reads, or the field is not data (a marker such as `<closure>` stands
in it outside any quoted text), the event neither matches nor fails to match. `trace.at-most`
fails when more events certainly match than allowed, and otherwise answers `TraceUnclear` with
the field's name when any event is in that state. `trace.occurs` holds when an event certainly
matches, answers `TraceUnclear` when none does and some event cannot be told, and fails
otherwise. The ordering functions walk the trace and
stop at the first event they meet that breaks the rule or that they cannot judge;
`trace.each-followed` walks from the end of the trace, the others from its start.
`trace.per-key` is unclear when a listed operation's key is not observable. `trace.first-failure` and `trace.check` report that execution as "cannot
tell", so a test cannot pass on a field nobody could see. A hidden field that no pattern reads
changes nothing.

`trace.first-failure` and `trace.check` look at how each execution ended. One the model excluded
is skipped. One that failed at run time is reported as a failure with its code, whatever the
property, because its trace is cut short; filter such runs out first if the failure is expected.
A stopped execution is judged on its trace as it stands, where its last call is unanswered.

Messages are built only from what the trace holds, so a withheld argument is `<withheld>` in a
failure as well. The ordering functions look at one trace; they do not relate two executions,
and they say nothing about operations the model did not answer for the call under test.
`test/cli/trace-queries.t` calls every function above.

### Unfinished scaffolds and `--strict`

A generated scaffold passes as it stands, so a passing run alone does not show that anyone
stated a property. The scaffold therefore marks what it leaves open with three prelude
functions, each of which behaves as the placeholder it stands for:

| marker | behaves as | replace with |
|---|---|---|
| `scaffold.todo-outcomes()` | `[]` | the operation's outcomes |
| `scaffold.todo-property(run)` | `True` | the property every run must satisfy |
| `scaffold.todo-argument(v)` | `v` | an argument you chose |

A test whose definition still reaches a marker, through any chain of references, is
**unfinished**. The runner finds this from the stored definitions and the markers' identities,
not from labels, comments or TODO text, and not from what a run happened to execute: a marker
on a path the test never takes counts, reformatting changes nothing, and a result read from
the cache is judged the same way as a fresh one. A `[]`, `0`, `False` or `True` you write
yourself is your value, never a placeholder, and so is a helper of your own such as
`none() = []` or `keep(x) = x`: definitions are stored by content, so each marker's body
carries a text that makes its identity its own.

Whether a test is unfinished is never stored. It is recomputed on every run from the test's
definition, so marker status is never cached and an entry written by an ordinary run cannot
grant a strict pass. (The cache does record, per outcome, how many explorations completed
nothing; entries from builds before `warp-v8` are not reused.) Replacing a marker changes the test's identity,
which makes its cached result stale in the usual way. The three markers are prelude
definitions: adding them changed the prelude's identity once, and the pins of projects that
record it were refreshed.

An ordinary run reports such a test as it ran and adds a note naming the markers left:

```text
PASS twice-explored/twice on every outcome (TODO: state the property) (1 check, 1 execution explored, complete)
  note: unfinished scaffold: replace scaffold.todo-property with the property every run must satisfy; `jacquard test --strict` fails this test
```

`jacquard test --strict` credits only finished work. It reports `UNFINISHED`, in place of
`PASS` or `WARN`, a test that:

- still reaches a scaffold marker;
- made no checks. For a `Prop` that means no case made a check, which includes a run of
  zero cases (`--samples 0`); an ordinary run reports such a property `WARN`, as it does a
  `Case`;
- ran an exploration that completed no execution (every path was pruned). Each exploration
  is judged on its own: one that completed nothing is not hidden by another in the same test
  that completed something. One that ran while the test's own value was being built (a
  `let` around its cases) counts against every case of that test. A top-level value is
  computed once in a run, but an exploration that completed nothing while it was computed
  counts against every test that reads the value, in whatever order the tests run and whether
  or not their results come from the cache.
- ran or relies on an exploration that was abandoned (an effect such as `abort` escaped it
  before it finished; see "Exploring every outcome of your own effect"), by the same rules: on its own, in a
  `let` around the cases, or in a top-level value the test reads, also from the cache. The
  reason names the exploration by its number in the case, the path it escaped from, and the
  executions it had completed, whether the escape came on the first path or after others
  completed;
- ran or relies on an exploration resumed from outside (see the same
  section);
- yielded no case at all (an empty `Group`, or one built from an empty list): it is reported
  under the test's own name as having made no checks, in ordinary runs too.

Markers are looked for per top-level test: the cases of one `Group` share its definition, so
one marker anywhere in the group makes each of its cases unfinished.

A strict run that discovers no test at all prints `UNFINISHED no test was discovered`, and
one in which every test was skipped or refused prints `UNFINISHED no test ran`. A strict run
in which some tests ran but others were skipped or refused (a world test without its
`--allow` grants) verified only part of the suite: after the closing line it prints, for
example, `UNFINISHED partial run: 1 test did not run (1 refused, 0 skipped)`. Skipped and
refused tests are treated alike, as for `no test ran`: neither ran. The closing line counts
unfinished tests, and any of these makes the run exit 1. An ordinary run reports the same
counts on its closing line and exits as before. A test that prunes
some paths on purpose and still completes an execution passes. Strict mode does not judge
whether a property you wrote is a good one. Evidence: `test/cli/test-strict.t`.

### A report for machines: `--report FILE`

`jacquard test --report FILE` also writes the run as JSON. What the run prints and its exit
status do not change. Once the command line has been read, FILE is removed before anything
else happens, and it is written only when the suite reaches its summary: a missing report means
the run did not get that far (a file that does not load, `--schedules 0`). A command line that
cannot be read at all (an unknown flag, a test file that does not exist, a malformed number;
exit 124) stops before that and leaves an earlier FILE untouched, and so does one that runs
no test (`--help`, `--version`, which exit 0). So take a report as this run's only when the
process's exit status equals the report's `exit`; `--report` with `--scaffold` is refused
(E1020). The path is checked first: one of the test files, a directory, a path
in a directory that does not exist, the cache directory, something that exists and is not a
regular file (a symbolic link counts, whatever it points to), or a file that cannot be created is refused with E1020 before any test runs. The report adds no timings and no paths of its own, so with `--seed` it is the same on every
run; labels, notes and failure messages are copied as printed (a failure under `--schedules`
quotes its replay command, which names the prelude directory it was given). It is UTF-8: a byte
of a label or message that is not valid UTF-8 is written as U+FFFD.

```json
{ "format": "jacquard-test-report", "version": 2,
  "run": { "strict": false, "seed": 1, "schedules": null,
           "properties": { "mode": "sampled", "samples": 100 }, "cache": false },
  "tests": [ { "name": "nine/nine executions", "test": "nine", "kind": "hermetic",
               "status": "pass", "credited": true,
               "evidence": "checks", "checks": 1, "cases": null,
               "exploration": { "executions": 9, "complete": true,
                                "counts": "completed-executions", "schedules": null,
                                "distinct_executions": 9, "abandoned": 0,
                                "explorations": [
                                  { "run": 1, "limit": 10000, "completed": 9, "pruned": 0,
                                    "abandoned": 0, "capped": false, "ended": "complete",
                                    "failing_path": null, "abandoned_on": null,
                                    "resumed_outside": false } ] },
               "empty_exploration": false, "abandoned_exploration": false,
               "cached": false, "unfinished": [], "unresolved": [],
               "detail": null, "failures": null } ],
  "totals": { "passed": 1, "failed": 0, "skipped": 0, "refused": 0, "incomplete": 0,
              "unfinished": 0, "cache_hits": 0, "ran": 1 },
  "partial": null, "tests_discovered": 1, "capped_explorations": 0, "exit": 0 }
```

`run` records the settings that decide what the numbers mean: `strict`, the `seed`, the
`--schedules` count or `null`, how properties were run (`{"mode": "sampled", "samples": N}` or
`{"mode": "exhaustive", "budget": N}`) and whether the cache was in use. `tests_discovered` is
the number of top-level tests found.

One entry of `tests` per verdict the run prints, in the same order:

| field | meaning |
|---|---|
| `name`, `test` | the printed label (`<test>/<case label>`, so a nested case names its path) and the top-level test it belongs to. Two cases given the same label have the same `name` |
| `kind` | `hermetic`, `world` or `relational` |
| `status` | `pass`, `no-checks` (printed `WARN`), `fail`, `skipped`, `refused` or `incomplete` (ran out of a `--fuel`, `--alloc` or registry budget). An entry a strict run prints as `UNFINISHED` keeps the status it would otherwise have and has `credited` false |
| `credited` | whether this run counts the entry as verified: `pass` or `no-checks`, and under `--strict` only with an empty `unfinished` |
| `evidence` | what a passing count counts: `checks`, `checks-under-schedules`, `sampled-cases` (a `Prop` under sampling), `exhaustive-cases` (a `Prop` verified over its whole domain) or `relational` |
| `checks`, `cases` | the number of checks, or of property cases; `null` where the other applies or the test did not pass |
| `exploration` | `null` when the test began no exploration, which is not zero executions. Otherwise the version-1 fields, with the same meaning: `executions` (completed executions, summed over every exploration of every run, nested ones included), `complete` (false when an exploration stopped at its limit, was abandoned, or was resumed from outside), and `counts`: `completed-executions`, or `completed-executions-summed-over-schedules` with the number of `schedules`. Then `distinct_executions`, the completed executions of one run of the test (the largest, if runs differ): without `--schedules` it equals `executions`; under `--schedules N` each run repeats the same choices, so this, not `executions`, is the coverage, and it is a lower bound when the body's choices depend on the schedule. `abandoned` counts abandoned explorations, and `explorations` lists one record per exploration in the order they began (below). Only a `Case` runs under `--schedules`; a world test, a property and a relational test run once and say `completed-executions`. A property or relational test does not report the explorations it runs: its `exploration` is `null`, as its printed line has no count, but an exploration it abandons still makes it `abandoned_exploration` |
| `empty_exploration` | whether an exploration the test ran or relies on (through a value it reads) completed no execution, even when `executions` is above zero because another exploration completed some |
| `abandoned_exploration` | whether an exploration the test ran or relies on (in a `let` around its cases, or a top-level value it reads, from the cache too) was abandoned |
| `cached` | whether the verdict was read from the cache; a cached entry otherwise equals the fresh one |
| `unfinished` | why a strict run would not credit the entry: `scaffold-marker`, `no-checks`, `no-completed-execution`, `abandoned-exploration`, `resumed-exploration`. Filled in whether or not the run is strict |
| `unresolved` | the scaffold markers the test's definition still reaches |
| `detail` | the runner's note as printed (sample counts, seeds, refusal reason, budget); for people, not for parsing |
| `failures` | for `fail`: `checks`, the failed checks' messages, and `error`, the runtime error or `null`, as printed. A case that fails under `--schedules` stops at the failing schedule: its `detail` says which, and its count covers the runs up to it |

`totals` are the numbers of the closing line (`unfinished` counts only under `--strict`) and of
the cache line (`cache_hits`, `ran`; without a cache every entry counts as `ran`). `partial` is
`null` when every entry reached a verdict, and otherwise says how many did not run:
`{"did_not_run": N, "refused": R, "skipped": S}`. It is filled in whether or not the run is
strict; under `--strict` a non-null `partial` makes the run exit 1.
`capped_explorations` is the number of explorations that stopped at their limit during this
suite, caught or not. `exit` is the process's exit status and follows from the rest: 1 for a
failure, a capped exploration, or under `--strict` an unfinished entry, a run in which no
test reached a verdict (`passed`, `failed`, `incomplete` and `unfinished` are all zero), or a
partial run (`partial` is not `null`);
2 for an incomplete test; otherwise 0. A test that yields no case has one entry under its own
name with status `no-checks`.

Each record of `exploration.explorations` is one exploration a test began, in the order it began
them (an exploration inside an explored thunk has one record for each outer execution that
reached it):

| field | meaning |
|---|---|
| `run` | which run of the test began it, from 1: a `Case` under `--schedules N` runs N times; 1 otherwise |
| `limit` | the most executions it could complete (10000 for `explore.all`, the limit given to `explore.up-to` or `explore.traced-up-to`) |
| `completed` | executions that returned a value; for an abandoned exploration, those completed before it was abandoned |
| `pruned` | paths ended by an empty outcome list, on purpose; `null` for `explore.traced`, which does not count them |
| `abandoned` | 1 when an effect escaped the exploration before it finished, otherwise 0 |
| `capped` | whether it stopped at its limit with outcomes left (E0905) |
| `ended` | `complete`, `capped` or `abandoned` |
| `failing_path` | when the test's first failed check ran inside this exploration's thunk, the choice path of that execution up to the check, as `site=index` labels (no values); otherwise `null`. Only an exploration that finished reports it |
| `abandoned_on` | for an abandoned exploration, the choice path of the execution the effect escaped from (`[]` when it escaped before the first choice); otherwise `null` |
| `resumed_outside` | whether this exploration was resumed from outside, so it cannot be shown that every resumption finished; strict mode does not credit it |

When counts add up to more than the executions explored: `executions` sums over every
exploration a test began, so the same execution counts again when it is explored by two tests,
by two cases that each explore it, by two commands (each run reports its own), by an inner
exploration run once per outer execution (each run of it is counted), and by every repeat under
`--schedules` (use `distinct_executions`). A top-level value is computed once per run, so its
exploration is reported only by the first case to read it, and a cached entry repeats the counts
it was stored with: summing `executions` over a report does not give a number of distinct
executions, and summing over several reports counts each test once per report.

Version 2 (this version) replaced version 1's single `exploration` sum by the per-exploration
records above and added `distinct_executions`, `abandoned`, `abandoned_exploration`, the
`abandoned-exploration` and `resumed-exploration` reasons, and the top-level `partial`. Every
version-1 field is still present with its meaning, except that `exploration` is no longer `null`
for a test whose only exploration was abandoned, and `complete` is also false for an abandoned
exploration. No code in this repository reads a test report, so nothing else changed; a reader
of version 1 that ignores unknown fields reads a version-2 report. Failure messages and labels
are the test author's text and are copied as printed. The behavior review report (format 1)
does not use this schema, is read back byte for byte and is unchanged. Evidence:
`test/cli/test-report.t`, `test/cli/test-strict.t`.

### Replaying one failing path

A failed exploring check names its path, for example `on path [pay:k=2,pay:k=0]`: each label
is a choice site and the index of the outcome taken. `demos/worlds/replay/along.jac` reruns
exactly that path. `along(path, world)` is the same model answering each `explore.branch` with
the recorded outcome, in order, so `explore.traced(along(path, world), body)` gives one run and
explores nothing else; `on-path(runs)` hands that run to `trace.check` and the other trace
questions:

```
replayed = Case("hasty, down the failing path", fn () ->
  trace.check(
    on-path(explore.traced(along([("pay:k", 2), ("pay:k", 0)], fn (b) -> service(b)),
                           fn () -> hasty("k", 5))),
    "lookup before paying again", checked))
```

The k-th choice the run meets must be the k-th recorded one. When the code or the model has
changed so that it is not (another choice, a choice the record does not have, an outcome no
longer offered, a run that ends first), `on-path` fails with the number of choices made and
the reason, and the property is not judged. A run that fails before the world returns
is treated the same way, since it cannot show that it made every recorded choice. A corrected
caller usually leaves the buggy path this way. The lasting regression for a failed property is the exploring test itself, which
asks the property of every path; the replay is for working on one counterexample. The choices
are answered inside the model, so the replayed run's own `trace.path` is empty.

`jacquard review branches --replay` does the same for a witness of a branch review, checks the
identities of everything it reruns, and can export the replay as a Case
(`docs/behavior-review.md` §10.1).

## 7. The cache, and what CI stops doing

Hashing is Merkle-transitive: a definition's hash covers the hashes it references,
recursively. So for a hermetic `Test`, one key says everything. The equations
below define cache keys mathematically and are not Jacquard expressions.

```text
memo key (Test)      = (driver-version, the test's own hash)
memo key (Prop)      = (driver-version, hash, mode, samples, seed)
memo key (scheduled Test) =
  (driver-version, hash, scheduler-version, schedule-identity-version,
   schedules, seed)
memo key (SameUnder) =
  (driver-version, hash, variation, suite-seed, derived-seed-if-applicable,
   variation-specific controls)
WorldTest            = never cached
```

`jacquard test` consults the result store before running anything, and the
consequences are blunt. A reformat or comment edit reruns zero tests. A rename
reruns zero tests. Editing `list.map` reruns exactly the tests that transitively
depend on `list.map`, identified by no mechanism at all beyond hashes changing.
Test selection tools, dependency-tag hygiene, and "affected targets" computation
dissolve into a lookup. A green CI run on a no-op change verifies in the time it
takes to scan the index, and the cache is shareable across machines because keys
are content, so one developer's local run warms the team's CI.

The driver version covers native execution semantics that are not represented
by a Jacquard definition hash. SC.17 advances it from `warp-v1` to `warp-v2`
because nested-scope cancellation changed in the shared scheduler driver. The
driver-owns-Dist correction advances it to `warp-v3`: a property's `sample`
and `observe` are the property driver's even when the run grants `dist`
(`--allow dist`), so a root grant can no longer answer a property's draws, and
a verdict cached under the old rule (for example a false exhaustive proof
recorded with `--allow dist`) must not be served. Categorical draws that follow
their weights advance it to `warp-v5`: both lanes now refuse a generator with
invalid weights or zero total mass that an earlier driver passed (vacuously
or by drawing an unweighted entry), so those cached passes must not be served.
(`warp-v4` was used only by unreleased builds of that change, which could
cache such a false pass, so it is skipped.) Drawing `UniformInt` ranges whose
size exceeds the largest Int correctly advances it to `warp-v6`: an earlier
driver drew every value of `UniformInt(min-int, max-int)` from one end (and
values outside other such ranges), so a pass cached from it could be vacuous.
The same bump covers two other changes to sampled `UniformInt` choices: a
range of more than 2^32 values is now drawn exactly uniformly from integer RNG
bits (an earlier driver scaled one float, which in a range of more than 2^52
and fewer than 2^53 values makes some values at least twice as likely as
others or leaves them unreachable), and a choice over more than 2^16 values
shrinks by trying `lo` first and then halving its distance from `lo`.
Reporting explored executions advances it to `warp-v7`: a cached outcome now
records how many executions its test explored, so a cache hit repeats the
count. Strict verification advances it to `warp-v8`: a property none of whose
cases made a check is now recorded as having made no checks (an earlier build
cached it as a pass), and an outcome records how many of its explorations
completed no execution. Existing `warp-v1` to `warp-v7` files remain harmless in
the result store but cannot satisfy a `warp-v8` lookup. The current epoch is
`warp-v10`. It rejects cached passes from before the abandoned and externally
resumed exploration checks.

Coverage gets the same semantic treatment: the interpreter records which
definition hashes were evaluated under test, and `jacquard test --coverage` reports
the store's reachable-but-never-executed definitions. That answers "what code has
no test touching it" at the definition level with zero instrumentation of source
text; line-level coverage via spans can layer on later.

## 8. Testing probabilistic code

Inference code is code, and it finally gets real tests. For discrete models,
enumeration makes assertions exact, so no statistics are involved. These are
interface signatures without term bodies, not complete executable source.

```text
check.posterior : (() ->{Dist} a, List (a, Real), Eq a, Show a, Real) ->{Check} ()
check.same-dist : (() ->{Dist} a, () ->{Dist} a, Eq a, Show a, Real) ->{Check} ()
```

`check.same-dist` is the one that changes practice: it asserts two models induce
the same posterior within tolerance, which is the refactoring test for inference
("the optimized model equals the reference model") that most PPL codebases
conspicuously lack. Sampled assertions exist for models too large to enumerate,
and because the sampler is seeded they are deterministic, hence cacheable; the
documented caveat is that a seed-pinned tolerance can silently overfit its seed,
so the guidance is enumeration wherever the support allows, and generous
tolerances with large N where it does not.

## 9. What a test file looks like

A minimal hermetic case uses the currently shipped constructor and assertion
names and is checked by `dune runtest`:

```jacquard doctest=warp-hermetic-case mode=check fixture=warp-hermetic-case.jac stdout=warp-hermetic-case.stdout stderr=empty exit=0
docs-test : Test
docs-test = Case("documentation example", fn () ->
  check.true(True, "surface doctest"))
```

The larger block below is deliberately pseudocode, not an implemented source
file. It abbreviates required assertion labels and uses placeholders such as
`fixture-log`, `request`, and model definitions that only make sense in a full
application fixture. Those omissions would produce arity and `E0301` unknown-name
diagnostics, so the block is excluded rather than weakening it into a misleading
doctest.

```text
suite : Test
suite = Group("list basics", [
  Case("reverse twice is identity (example)", fn () ->
    check.eq(list.reverse(list.reverse([1,2,3])), [1,2,3],
             eq.for-list(int.eq), show.for-list(int.show))),

  Prop("reverse twice is identity (all small lists)", fn () ->
    prop.for(gen.list(UniformInt(0, 3), 4), fn (xs) ->
      check.eq(list.reverse(list.reverse(xs)), xs,
               eq.for-list(int.eq), show.for-list(int.show)))),

  Case("head! of empty aborts", fn () ->
    check.fails(fn () -> list.head!(Nil)))
])

fetch-retries : WorldTest
fetch-retries = WCase("retry survives any two faults", fn () ->
  test.replay(fixture-log, fn () ->
    fault.all(fn () ->
      check.some(net.with-retries(request, 3), show.response))))

sampler-ok : Test
sampler-ok = Case("optimized model matches reference", fn () ->
  check.same-dist(fn () -> two-coins(), fn () -> two-coins-fast(),
                  bool.eq, bool.show, 1e-9))
```

(The eta-expansions around the named models are load-bearing: a top-level
definition's row is CLOSED at `{Dist}`, and the assertion's thunk parameter
needs an open row — the fresh lambdas get one. See the stdlib errata on
closed rows.)

`jacquard test` runs the first and third definitions hermetically with caching,
`--exhaustive` upgrades the `Prop` to a 256-case proof, and the `WorldTest` runs in
its own lane under whatever grants CI gives it. The signatures did the sorting.

## 10. Deliberately absent

No mocking or spy framework (handlers, §3). No retries on hermetic tests (§1). No
test ordering hooks or shared setup/teardown state, since fixtures are values and
handlers compose instead. No tag taxonomy for selection, because hashes select. No
per-type shrinkers (§4). No separate small-check tool (§4).

## 11. Decisions and dev plan reconciliation

New owner decisions, continuing the table: D12, discovery by checked type as
designed here versus a meta marker (default: by type). D13, the `Codec` story
ships with ring 3 world effects only, user effects bring their own (default: yes).
D14, the name (default: plain `jacquard test`; "Warp" stays a document title).

Implementation slots in as Phase 6, after M3, since properties need `Dist` and
discovery needs the checker. Sized per the dev plan's scheme, inheriting its
global DoD: W6.1 `Check`, runner, assertions (M; report golden tests, zero-check
warning test). W6.2 test types, type-directed discovery, `jacquard test` (M; discovery
finds typed defs only, WorldTest lane gated by grants). W6.3 result cache (M; the
reformat-reruns-zero and edited-dep-reruns-dependents tests, cross-machine cache
hit test). W6.4 sampling runner with choice-log shrinking (L; a seeded failing
property shrinks to a documented minimal case; shrunk candidates proven
generator-valid by construction test). W6.5 exhaustive mode (M; a Prop verified
against a hand-enumerated case list; budget refusal is a clean diagnostic). W6.6
codecs, record/replay, drift modes (L; strict-mode drift failure golden; fixture
edit invalidates cache test). W6.7 `Fault` and `fault.all` (M; the 2^n exploration
counted exactly on a 3-site body). The multi-shot machinery these lean on is
already load-bearing by W2.4, which is why none of this phase is research.
