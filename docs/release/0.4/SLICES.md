# Jacquard Core 0.4 change log

These changes follow 0.3.0. Intermediate inventory counts describe individual revisions.

A handler clause that discards its continuation with `resume _` no longer
crashes `check`, `run` or `test` when its declaration is stored: the `.jqd`
encoding spells the wildcard binder as the first of `unused-resume`,
`unused-resume-2`, ... that the clause does not mention, and the declaration's
identity equals its named twin. A handler inside `quote` must name its
continuation (new E1245): quoted code is name-addressed data, and a generated
name could capture a spliced reference. `warp.t` runs check, run, fmt and both
Warp lanes on such a suite and pins the quoted refusal. The source inventory is now `1195 / 78 / 36`.

Cram transcripts no longer hide a tool's exit status behind a pipeline. Every
command that piped `jacquard`, `jac`, a demo script or a built native program
into an excerpting filter now writes the output to a file, prints `exit=N`
when the tool fails, and excerpts the file; 142 intentional refusals and usage
errors are now pinned in their transcripts. The new `cram-status` law
(`test/test_cram_status.ml`, two cases) parses each command with a small shell
lexer and fails on any pipeline whose non-final stage runs a tool or script in
any `test/**/*.t`; on the previous crams it reports 272 such stages. The
source inventory is now `1197 / 78 / 36`.

RW.8 adds `jacquard review run` (`docs/behavior-review.md`): two checked
versions of an entry are each checked with a cases file and a generated driver,
run over the product of declared List or Distribution domains (or a seeded
sample) under an observation policy, with operations modeled at the root by
pure terms, and compared case by case. The report groups differing cases by
exact conjunctions over declared fields, picks deterministic witnesses, keeps
agree, differ, inconclusive, failed and unrun counts, and writes the
behavior-review request and report format 1. `review.t` covers the DES.1 §6
scheduling example (16 cases, 3 differ, witness case 11), determinism and
witness replay, effect-only differences, adapters, budgets, sampling and every
refusal (E1010–E1015); `test_behavior_review.ml` adds four cases. The source
inventory is now `1201 / 79 / 36`.

DOC.1 brings `docs/SKILL.md` up to the current language and puts it under the
documentation doctest. Its examples called `console.print`, which does not
exist (E0301); they now use `println`, and every `jacquard` fence is a named,
self-contained doctest (20 examples: 7 run, 13 check). The guide now covers
the 0.3.0 surface it lacked (`try`, `opaque type`, scoped effect instances,
`--fuel`, `jacquard interface`), `jacquard review run`, the world operations
by name, positional constructor field syntax (E1225), `text.join-list` and
`text.slice` bounds, and current limits (the local `let rec` effect bug, E0610
for `jac diff` on runnable files, `--manifest` checking only top-level
expressions, formatter definition order, W1201 for a parameter named like a
constructor; DOC.5 later stopped raising W1201 for a bare-name parameter, and
a nested parameter pattern still raises it). Differences from the 0.3.0
release are marked **Since 0.3.0**. The source inventory is now
`1201 / 79 / 56`.

EXP.1 adds `jacquard run --record LOG` (`docs/exploration-log.md`): the
evaluator's application frames carry their source span to the root operation
event (`Observation.Operation.site`), and the recording writes an owner-only
exploration-log-v1 of every root-reaching operation and Dist choice under an
observation policy, with exposed secret plaintext redacted and step and byte
bounds that stop the run (E1016) rather than truncate. Plain runs are
unchanged. `exploration-log.t` pins recording, source sites, output parity,
permissions, refusals, bounds, policy selection and a twenty-payload secret
check; `test_exploration_log.ml` adds two cases. The source inventory is now
`1203 / 80 / 56`.

EXP.2 adds `dist.named(name, d)` (`docs/stdlib.md`), a prelude function that is
exactly `sample(d)` under every handler. While `jacquard run --record` records,
the evaluator tags the `sample` a `dist.named` application performs with its
name and call site, and the exploration log writes a `choice-name draw=k` line,
so the draw is addressed by `(name, k)` (`docs/exploration-log.md` §2a);
unnamed samples stay position-addressed. Values, output and fuel of plain runs
are unchanged. `exploration-log.t` pins parity with `sample` under
`infer enumerate`, `infer lw`, a seeded root grant and Warp, the `(name, k)`
addressing inside a recursion, and that an in-language driver's choices are not
steps; the parser refuses a name on a non-choice step. The new prelude term
changes the prelude identity, so the demo projects are re-pinned. The source
inventory is unchanged (`1203 / 80 / 56`).

MODEL.1 slice 1 accepts the model-dependency design
(`docs/designs/model-dependencies.md`) and implements its document format and
dependency key (`src/model_doc.ml`): a strict `jacquard-model-v1` parser; the
validation of a document against its checked source (closed literal
assumptions, UTF-8 text inputs, exported term arguments, and each result's
application checked at the entry's types, with the effects beyond the driver's
recorded as world effects); and the canonical `jacquard-model-dependency-v1`
record with its domain-separated key. Refusals are E1800-E1805. No command uses
it yet; `jacquard model eval` and `explain` follow. `test_model_doc.ml` adds six
cases, including key-level invalidation for each dependency axis. The source
inventory is now `1209 / 80 / 56`.

MODEL.1 slice 2 adds `jacquard model eval DOC` (`src/model_eval.ml`,
`docs/designs/model-dependencies.md` §3.3a). Each result runs as one
invocation under its driver and fuel budget with no root handler, and its
outcome is projected under the document's policy inside that budget. A fully
replayable outcome is stored as `model-result-v1` under its dependency key,
owner-only and atomically, in `.jacquard/model-cache/`, and is served while the
key is unchanged. Fuel-bound, opaque, truncated, excluded and granted results
are shown with their reason and never stored; an entry that needs a root grant
is refused (E1806) unless `--allow` is given, which disables the cache. Corrupt
cache files are ignored and replaced (W1800). The slice also tightens the
slice 1 format: an injective call-label encoding, relative paths only, no
unapplied constructors with fields in assumptions, result names checked
against exported terms, the policy's interface pin, and single-descriptor
bounded file reads. `model-eval.t` pins fresh and cached runs, byte equality
with a fresh cache, per-axis invalidation, corruption, the refusal set,
`--allow`, `--no-cache` and JSON; `test_model_eval.ml` adds three cases. The
source inventory is now `1212 / 81 / 56`.

MODEL.1 slice 3a adds evaluation history and `jacquard model explain DOC
[RESULT]` (`src/model_history.ml`, `docs/designs/model-dependencies.md`
§3.5a). With a cache, `model eval` appends an owner-only history record per
result whenever its key changes, and snapshots assumption text, inputs and the
policy by content. `explain` computes each result's current dependency record
without evaluating and reports it as never evaluated, current, stale with every
differing key component, or history unavailable, plus what changed at its last
recomputation; a pruned snapshot is shown as unavailable. `model-eval.t` adds
the explain transcript and command-level invalidation for call labels and the
policy; `test_model_eval.ml` adds two history-format cases. The source
inventory is now `1214 / 81 / 56`.

MODEL.1 slice 3b completes `jacquard model explain`
(`docs/designs/model-dependencies.md` §3.5a). Each history record now names the
closure manifest of its entry and of each term argument: every reachable
declaration with its names and a retained snapshot of its body. When an entry
or term argument changes, `explain` lists the callees that changed, were added
or were removed. A refresh record no longer moves a result's evaluation time,
outcome or previous key. `model-eval.t` pins callee naming through a term
argument, stable history length over repeated evaluations, and the JSON of an
unknown result, callees compared by name and kind, and a pruned body making an
unchanged result unknown until the next evaluation restores it;
`test_model_eval.ml` adds a case for history records written before closures
existed. The history-v1 record gained an optional `entry-closure` line; no
release carried the earlier layout, and records without the line still parse.
The source inventory is now `1215 / 81 / 56`.

RT.2 slice 1 accepts the allocation-limits design
(`docs/designs/allocation-limits.md`) and adds `jacquard run --alloc CELLS`: a
process-wide `Alloc_meter` beside the fuel meter, `Eval.with_invocation
~alloc` with the same nesting, sticky exhaustion and deferred-refusal rules as
fuel, and E0921 (exit 2, incomplete). The evaluator charges alloc-v1 cells
before closures, tuples and constructor values, environment bindings, and
continuation capture and resumption; a memoized term's allocation is charged
once per invocation, so warm and cold runs cost the same. Natives, the other
drivers and the registry ceilings follow in later slices. `alloc.t` pins the
reported count, the exact boundary, exhaustion and the interaction with
`--fuel`; `test_invocation.ml` adds seven cases, including driver-made
resumptions under exact enumeration and warm/cold agreement on the budget that
ran out; `alloc.t` also shows a memoized initializer that allocates forever
stopping at the budget. The source inventory is now `1222 / 82 / 56`.

DOC.1 completes the SKILL.md fix: a new `skill-greet` example runs `greet`
with `grants=console` and checks what it prints, so a SKILL.md example now
exercises Console authority end to end. The source inventory is now
`1222 / 82 / 57`.

RT.2 slice 2a makes every driver treat allocation exhaustion as it treats fuel
exhaustion: the scheduler stops the whole run instead of failing one task,
exact enumeration and likelihood weighting keep E0921 instead of reporting a
model failure (E0902), an observation transcript records the run as
`incomplete code=E0921` (and refuses `failed code=E0921`), and bounded
commands exit 2. `Eval.exhaustion` names whichever budget ran out, fuel first.
`jacquard infer enumerate|lw` and `jacquard host worker` accept `--alloc`.
`test_invocation.ml` adds a case covering a wrapping native driver, likelihood
weighting, a scheduled task and a driver entered after exhaustion;
`test_observation_policy.ml` extends its status and impossible-transcript
cases; `alloc.t` and `host-worker.t` show the new options. The source
inventory is now `1223 / 82 / 57`.

RT.2 slice 2b adds `jacquard test --alloc CELLS`: each discovered test runs
under its own allocation cap, through the new `Eval.with_scope ?fuel ?alloc`
(one memo epoch for both caps; `with_fuel_scope` is now its fuel-only form). A
test that runs out is `INCOMPLETE ... allocation budget exhausted`, is never
cached, and makes the run exit 2 unless a test failed; Warp keys bounded
results on `alloc=alloc-v1:CELLS` after any fuel component, and its group,
property and runner guards treat either budget's exhaustion alike. A native
that returns a nested invocation's E0921, even wrapped in a diagnostic, now
exhausts the enclosing invocation, but only when an invocation actually ended
out of allocation while the native ran (`Alloc_meter.nested_exhaustions`): an
error that merely carries the code exhausts nothing. A scope whose enclosing
allowance is smaller than its cap reports that allowance as the limit.
`test_invocation.ml` adds two cases: allocation scopes (own cap, aggregate
reached and the limit that bound it, first budget out, no exhaustion left
behind after a smaller nested or scoped cap, memo cost per scope) and the
native error (wrapped nested exhaustion, and a forged E0921 that exhausts
nothing), both failing without their fixes; `alloc.t` shows `test --alloc`.
The source inventory is now `1225 / 82 / 57`.

RT.2 slice 2c charges every trusted native as the design's table says, through
the classes in `Native_alloc`. A native that knows its result's size charges it
before building it; `text.split` charges per piece as it goes; a rendering
counts its output bytes as they grow and stops at the remaining allowance, so
an exponentially shared value stops at the budget, and text it discards
(`code.hash`, `pmf`, an inference key) is charged too. Comparing without
rendering costs nothing; `code.diff` counts what it keeps and charges its text
before joining it; `code.form` costs one cell plus one per child. A
result of constant size is charged on return. Nodes are counted once each by
physical identity, a result does not charge what it shares with its inputs, and
likelihood weighting charges each run it retains, so `dist.sample-lw` and
`infer lw` stop at the budget even for a model that allocates nothing per run.
`test_invocation.ml` adds a case: every installed trusted native is classified,
exact costs, the boundary, rendering and join limits, distinct-node counting,
shared inputs, equal forms fitting their budget, and bounded sampling. Counts
that include natives grow: `alloc.t`'s chain costs 706 cells, and exact
enumeration pays for its keys. External reads and `eval` are next. The source
inventory is now `1226 / 82 / 57`.

RT.2 slice 2d charges root handlers, the grants that answer effects at the
root. A handler's result is charged on return for the nodes it adds to its
arguments (a scalar costs nothing, unit one cell, a file's text one plus one
per started 8 bytes); a handler that runs code, such as `eval-code`, is charged
by the evaluator instead, so its result is not charged twice. External text is
bounded before it is read: `read` checks the file's length against the
remaining allowance and refuses with E0921 without reading, an infer cache
entry likewise, and console lines are read at most one byte past the
allowance. `eval-code` charges one cell per kernel node before converting its
payload, counting a shared subform once per occurrence, so code shared
exponentially is refused instead of expanded. `test_invocation.ml` adds a case:
exact handler costs, a 256 MiB sparse file and a 2^22-node payload refused
without being read or converted, the bounded line reader, and the two handler
classes. The source inventory is now `1227 / 82 / 57`.

A follow-up ends console input once a line is refused as too long (owner
decision 2026-11-03), so no later read (the next test under `test --alloc`)
sees the rest of that line, which is never read; and corrects the `run --alloc`
help: a file is refused before it is read, a console line one byte past the
allowance. The root-handler case also covers a driver
dispatching a captured operation and a scope's own budget bounding a read.

Slice 3a adds the first registry ceilings (§4): `jacquard run --max-tasks N`
and `--max-channels N` bound the tasks retained (spawned, or a nested scope's
body) and the channels open at once across the whole run, counted by
`Retain_meter` and scoped by `Eval.with_invocation` and `Eval.with_scope` as
the allocation budget is. Entries are released when the run's scopes are torn
down, so a nested scope that finished early stays counted until its run ends.
The entry past a ceiling is the incomplete outcome E0921, naming the ceiling
(`Runtime_err.Ceiling_reached`), and sticky. Opening a channel now charges its
declared capacity as cells. `test_invocation.ml` adds a case (exact ceilings,
stickiness, a scope's own ceiling, release after an exception, the capacity
charge) and `test/cli/alloc.t` the command line. The source inventory is now
`1228 / 82 / 57`.

Slice 3b adds the frontier ceiling (§4): `--max-frontier N` bounds an exact
enumeration's pending entries, the support entries not yet explored at every
level of its depth-first search, in `Infer_dist.enumerate_v1` and
`enumerate_risk_exact`. A sample point retains its whole support as it is
materialized, each entry is released as its branch starts, and a search that
ends, however it ends, leaves none counted. Reaching it is E0921 naming
`--max-frontier`; allocation is reported before it and it before the branch
budget. `jacquard run` gains `--max-frontier`, and `jacquard infer enumerate`
and `infer lw` gain all three ceilings. `test_infer.ml` adds a case (the peak
in both enumerators, check order, a scope's own ceiling) and
`test/cli/alloc.t` the command line. The source inventory is now
`1229 / 82 / 57`.

Slice 3c adds the ceilings to `jacquard test` and `jacquard host worker`
(§6). `test --max-tasks`, `--max-channels` and `--max-frontier` bound each
discovered test through the same `Eval.with_scope` as its budgets: each test
counts from zero, one that reaches a ceiling is reported `INCOMPLETE` (naming
the ceiling) and never cached, and Warp keys bounded results on each ceiling
given (`max-tasks=N`, `max-channels=N`, `max-frontier=N`), as it keys on the
budgets (§5). `host worker` passes them to the invocation; a v0 target cannot
spawn, open a channel or enumerate, so none can be reached there yet.
`test/cli/alloc.t` shows the per-test ceiling and the cache keys and
`test/cli/host-worker.t` the worker flags. The source inventory is unchanged.

Slice 3d finishes RT.2's slice 3. `jacquard build` and `jacquard project build`
accept `--alloc`, `--max-tasks`, `--max-channels` and `--max-frontier` only to
refuse them with E1103, naming each one given, before compiling anything:
native code has no allocation or registry accounting (§7). `Eval.register_builtin`
now documents that a registered native ticks fuel and charges its own
allocation. The overhead (§8), measured against the parent of slice 1 on the
same suites and inference demos at both commits, is 0.1 % of median
wall-clock, within the 10 % threshold. `test/cli/alloc.t` shows the refusals.
The source inventory is unchanged.

`test_invocation.ml`'s registry case now also covers cancellation followed by
teardown (§8): a cancelled task stays retained until its scope is torn down,
so three cancelled tasks still need four slots, and the count returns to what
it was when a scope began, including a non-zero count.

`jacquard diff` now prints a readable report by default. Each change is
labelled with the part of the definition it falls in (`authority`, `signature`,
`body`, `clause N` of a match, or an effect's `op` or a type's `con`) and shows
both sides in surface syntax, naming each reference as the side that holds it
binds it; an unnamed reference shows `#` and 12 hex digits, and a reference that
reads the same on both sides but changed identity shows both identities. An
authority change prints the rows by blessed display name (an unblessed effect as
`name#<12 hex>`), then the review line of each removed and added effect. An
added term shows its annotated signature. `--paths` prints the previous report
byte for byte (kernel paths, `--syntax` notation, full hashes) for tools.
`test/cli/diff.t` shows a reformat, a body change that adds a call and widens
authority, a callee edit with its dependents and a rename in both modes;
`escrow.t` and `surface.t` follow. The source inventory is unchanged.

A handler now discharges an effect only when it has a clause for every one of
the effect's operations. A partial handler forwards its omitted operations to
the next handler out, so the effect stays in its residual row; before, the row
dropped it, so a program could check as pure and then stop on an unhandled
operation. Payload effects keep their existing refusal of partial handlers.
Shipped handlers that left an operation out now have a clause for it: the
console capture helpers in `docs/stdlib.md`, `test/cli/world.t` and the
formula notebook's interaction tests gain `read-line`, and the kernel fixtures
in `native.t`, `round-robin.t`, `checker-effects.t` and `test_check.ml` cover
`sleep`, the remaining Async operations and `read-line`. The interposing Check
handlers in `prelude/18-fault.jqd` forward `fail`, so their continuations now
carry `check` (`tiers.t`); no prelude signature changes.
`test/cli/partial-handler.t` and `test_effect_payload.ml` show the refusal, the
inferred row, and a complete outer handler agreeing in both engines. The
source inventory is now `1232 / 83 / 57`.

Behavior review hardening. With partial handlers now keeping their effect, a
`--wrap` that handles only some of an effect's operations leaves the effect in
the case's row, so the review refuses it statically until every one of its
operations is `--handle`d (`review.t`). The driver's prelude constructors and
domain types are taken from the pinned standard prelude identities only; a
modified `--prelude` that lacks them is refused (E1010) instead of being
matched by name. The case product is decoded on demand and domain elements are
read from arrays, so a 1,000,000-case product with `--max-cases 2` runs in
46 MB instead of 530 MB, with a byte-identical report. The readable report
drops only constructor identity qualifiers, so Hash values and quoted code keep
their bytes; a transcript comparison that cannot be made is an internal error
(`Bug_review_comparison`), never an inconclusive case; E1012 world messages
name effects in surface spelling (`Two`). `docs/behavior-review.md` now states
where named terms may live, that the cases file (and an adapter in it) checks
with both versions, and each `--fuel` allowance. The source inventory is now
`1234 / 83 / 57`.

Cram-status law hardening. The `cram-status` scanner now also sees the
scripts of `sh -c`/`bash -c`, wrapper options that take a value (`timeout -s
KILL 60`, `env -u`, `nice -n`, `xargs -I {}`, `time -f`; `env -S` counts as a
tool), a command or backtick substitution used as the command word, tools
inside process substitutions (whose status is never recorded), escaped
backticks inside backtick substitutions, `$((cmd) | ...)` as a command
substitution rather than arithmetic, `;&` and `;;&`, multi-digit and closing
descriptor duplication (`2>&10`, `2>&-`), and stray `)` or `;;` inside a brace
group, loop or if body, which no longer end the compound early. Today's crams
stay at zero violations; 25 of the new detector cases fail on the previous
scanner.
The crams that work inside a pretend checkout (`opaque-types`, the
`project-*` crams) write their captures to the cram's top directory, outside
the project trees. `scripts/dev/cram-status-mutation.py` reruns a cram once
per checked block with the `jacquard`/`jac` exit status shifted by 50 inside
that block only, and fails on any block whose run does not change
(`docs/ci-cd.md`). The source inventory is unchanged at `1234 / 83 / 57`.

Wildcard-continuation follow-ups. The surface printer now shows a continuation
reloaded from its `.jqd` carrier as `resume _` when the name is exactly the
spelling the encoding would pick for that clause (`Kernel.is_wildcard_resume`),
so a reloaded or spliced wildcard clause prints as `resume _` again and
re-encodes to the same text. The rule looks at the spelling, not at where the
name came from: `jacquard fmt` also rewrites a hand-written, unreferenced
`resume unused-resume` (exactly the encoding's pick) to `resume _`, which
keeps the identity. A referenced name, any other spelling, and every clause
inside a quote keep the name, since `resume _` is refused there (E1245); a
clause inside a live `unquote` in a quote is ordinary code and prints `_`. The
printer tracks quote depth as lowering does. `warp.t` pins `resume _` in a live
`unquote` (accepted) and inside a nested quote, with or without an inner
`unquote` (E1245). A unit case covers an operation parameter named
`unused-resume`, which moves the spelling to `unused-resume-2` with an
unchanged identity. The source inventory is now `1235 / 83 / 57`.

Abstract-types hardening, first part. The host boundary's opaque-type walk
(`Host_protocol_v0.boundary_type_supported`, now in the interface) fails
closed: a reachable identity the store cannot resolve to a type or effect
declaration is refused with E1604, since its representation is unknown. The
value guard caches the walk per identity across one value. Warp decodes a test
report by the prelude's constructor identities (`mk-report`, `cons`, `nil`,
`some`, `none`, `true`), so a value with the same constructor names is not a
report. `Prelude_identity.lookup_kind` no longer falls back to the store's
binding for a pinned name whose pinned identity is absent, so a stale bindings
golden or a store with a different prelude makes the builtin unavailable
instead of resolving it by name; names the prelude does not define still
resolve by name. The host preflight fixture now seeds the prelude's own
primitive declarations. The source inventory is now `1236 / 83 / 57`.

Abstract-types hardening, second part. Warp's test-tree walk (`run_value`,
`value_has_prop`) and its relational cache key (`relational_key_string`) read
`case`, `prop`, `group`, `wcase`, `same-under`, `vary-schedule`, `vary-world`,
`vary-value`, `cons` and `nil` by the prelude's identities, so a value built
from same-named constructors is not a test and cannot reach a cached verdict.
Bundle build and read refuse (E1721) when the prelude's `eval-code` and `Eval`
identities are absent, instead of finding nothing to refuse. E0702 names a
bound prelude name whose pinned declaration is absent, instead of calling it an
unexpected kind. `opaque-types.t` lists every changed export for each migration
step and adds a constructor that gains a field beside the rename. The source
inventory is now `1237 / 83 / 57`.

Abstract-types hardening, third part. A C runtime unit test pins `jq_display`
redaction: an opaque value inside a constructor or a tuple renders as
`<opaque NAME>`, while `jq_show`, the structural key, keeps the representation.
E1721's summary and next step now cover a prelude that lacks the pinned
`eval-code` and `Eval` declarations, and `docs/errors.md` lists that cause.
E0702 says a bound prelude name's pinned declaration is absent, without
guessing why. More forged-constructor tests cover Warp's `wcase`,
`vary-world` and `vary-value`, `group` and `cons` in the property check, and
the relational key; another checks that the prelude's own `eval` declaration
yields both eval identities. The source inventory is unchanged at
`1237 / 83 / 57`.

Abstract-types hardening, fourth part. Hash-valid forged bundle objects, rooted
by a forged test entry, are refused (E1738) when they use a dependency's sealed
constructor applied, unapplied or inside a live splice; constructor syntax in
quoted data is not a use. A consumer term calling the private constructing
member of a dependency's recursive group is refused, while one calling the
group's exported member verifies. A dependency context forged to export a term
constructing its consumer's opaque type is refused, and a refused import leaves
no declaration, object file or name in the importing store. `project-bundle.t`
builds against a prelude copy without the `eval` effect and is refused with the
absent-identity cause of E1721. The third part's forged Warp tests also covered
`same-under` and `vary-schedule` in the test-tree walk. The source inventory is
now `1241 / 83 / 57`.

Abstract-types hardening, fifth part. Opaque types cross a host session in
neither direction: a configured operation that returns an opaque type, takes
one, or returns one inside a transparent wrapper is refused when the session
starts (E1604). A forged `effect_ok` carrying an opaque constructor, alone or
inside a transparent one, is refused as an invalid response (E1608) without
resuming the computation or recording an observation. The response decoder
refuses the opaque constructor before the result type is checked, but the
session reports every undecodable response as one E1608, so these tests show
the refusal rather than which check made it; the decoder's opaque refusal is
pinned by its cause on the invoke path. An opaque request argument is refused
(E1604) before any request frame carries it, and an opaque invocation result
ends in an error terminal (E1604) that does not carry it. No terminal names
the constructor. The worker refuses the same signature before any request and
the same forged response after one. In bundles, the forged-constructor cases now
also show the refusal comes from the region rule, a constructor pattern is a
use, quoted data carrying the constructor's identity is not, the recursive
group's two members are checked to share one declaration, a refused import
leaves the store's name file, object directory and bindings unchanged, and
the reader refuses (E1721) a bundle forged to name a prelude without the
`eval` effect. The source inventory is now `1246 / 83 / 57`.

Abstract-types hardening, sixth part. The native and inference matrix: two
native gauntlet twins, byte-identical on both engines and with their
interpreter output pinned in `opaque-matrix.t`, run governance authority
validation, likelihood weighting and `support` after a file rebinds `bool`,
`result`, `ordering`, `option`, `list` and `pair` as its own opaque types (the
builtins still build prelude values), and nested opaque outcomes through
enumeration, nested likelihood weighting and `pmf` (enumeration keeps two
opaque outcomes, each nested driver keeps two, `pmf` finds 0.7, and all print
redacted). `opaque-matrix.t` builds a project natively whose root rebinds
prelude term names while calling its dependency, with output identical to
`project run`; a root that runs an entry may not rebind a prelude constructor
name (E1731), with or without a dependency. Under `relate --vary grant=dist`,
opaque results agree and diverge on the tested seeds as the same Int draw does,
so the comparison keys them by structure (without a policy the divergence
message shows that structure, as run-transcript-v1 messages do, §2.4); under
an observation policy they are the unsupported opaque kind and the runs cannot
be called equal (E1007), while the same policy compares the Int draw. The host
session test now pins the decoder's own opaque refusal by its cause, the
worker's signature refusal has a control run, and the reader's eval-less
refusal is checked by its cause. The source inventory is now `1246 / 84 / 57`.

Release process, first part. GM12B no longer runs on `release/**` pushes:
release branches are only pull-request heads into `main`, and their pull
requests always rerun the proof, so a release head gets one run instead of
two. Release Evidence groups manual dispatches by the ref they reproduce,
checks out exactly the pushed commit on a push, and cancels only the stale
head of a `release/**` branch. A `jacquard-core-*` tag push reuses an earlier
successful reproduction of exactly the tagged commit and base, found by a
marker artifact whose producing run must be this workflow, started in this
repository by a push of the tagged commit to a release branch, and
successful; a manual dispatch is never reused
(`scripts/release/find-prior-evidence.sh`, pinned by
`release-evidence-reuse.t`). `docs/ci-cd.md` gains a release procedure. The
source inventory is now `1246 / 85 / 57`.

Abstract-types hardening, seventh part. A root project that runs an entry may
rebind prelude constructor names as its own opaque types, as its library check
and the decision record already allowed: the entry check no longer re-reports
clashes between the composed library's constructors and those of its
dependencies or the prelude, which the library check has already judged, and
still refuses an entry's own constructor that collides with a visible one
(E1731). `opaque-matrix.t` now runs such a root against a dependency on both
engines, and on the interpreter without one, and shows that the dependency's
code and the builtins it calls still return prelude values beside the root's
sealed ones. E1731 names the
root's own constructors as `of this project`. The source inventory is
unchanged at `1246 / 85 / 57`.

Release process, second part. The demos Release Evidence reproduces now come
from one list, `scripts/release/run-demos.sh`, which the CI development gate
also runs after the full test suite, so a broken demo fails its pull request
instead of the multi-hour release run; the release transcripts keep their
names. Release Evidence looks for a prior pass only on a tag push, never on a
manual dispatch from a tag, whose `ref` input may name other code. The reuse
finder no longer expands run ids as file name patterns, and its cram refuses
40-character commit and base names that are not lowercase hex. The concurrency
comment and `docs/ci-cd.md` now say that a cancelled stale release head can
still be tagged, and its tag then reproduces in full unless another successful
release push run of the same commit left a marker. The source inventory is
unchanged at `1246 / 85 / 57`.

Release process, third part. Release Evidence now runs its reproduction as
four parallel jobs instead of one serial pass: `scripts/release/reproduce-0.3.sh`
takes `JACQUARD_RELEASE_STAGES` (`core`, `gm12b`, `native-clang`,
`native-gcc`; unset runs everything, as before), and every stage first checks
the clean checkout, the manifests and the historical publications and builds.
An `Identify candidate` job settles the commit and base once and, on a tag
push, looks for a reusable pass; it alone holds `actions: read`. Each stage
checks out exactly that commit and uploads its own transcripts. The required
`Reproduce 0.3 evidence` job passes only when a pass is reused or every stage
passed, runs and fails in a cancelled run instead of being skipped, and only
after a full pass uploads the marker a tag push reuses. No
evidence step is added or removed. The source inventory is unchanged at
`1246 / 85 / 57`.

Release process, fourth part. The published 0.3 documents are frozen at
`jacquard-core-0.3.0`: `docs/release/0.3/DECISION.md`, `EVIDENCE.md` and
`SLICES.md` are restored to their tag bytes, and their inventory is pinned at
`1194 / 78`, as 0.2's is. The work merged after the tag moved from the 0.3
slice log into this one, and the live inventory and the next release's upgrade
notes (including E0811 for undeclared field type variables) are in
`README.md` here. `scripts/release/check-frozen-releases.sh` refuses any change
to the 0.2 or 0.3 documents since their tags; the development gate and Release
Evidence run it, and Release Evidence now verifies the 0.3 manifest at its tag.
The release procedure says how the next release freezes its own documents. No
tests or cram files are added: the source inventory is unchanged at
`1246 / 85 / 57`.


## 2026-11-09-release-process-fifth-part

Release process, fifth part: parallel pull requests. The required CI, Governance
and GM12B workflows also run on `merge_group`, so `main` can merge through a
merge queue that tests each pull request on top of the latest `main` instead of
requiring every open pull request to rebase after each merge. GM12B's scope in
the queue is the whole queued range from where it leaves `main`, so a pull
request touching the proof's closure, or queued behind one that does,
reruns it on the merged result. The live test inventory is no longer recorded
in `docs/release/unreleased/README.md`, `docs/release/dx-jac-export/EVIDENCE.md`
or `docs/release/structured-concurrency/EVIDENCE.md`, which every test-adding
change had to edit: `scripts/release/inventory.sh` prints it from the build,
and `test/test_surface_laws.ml` checks only released inventories, which each
release freezes at its tag. Each change now adds its own entry file here
instead of appending to the shared slice log. The release procedure says how
the next release gathers them and freezes its inventory.

## 2026-11-09-task-effects

Task effects must be handled inside the task (E0837). Every task (an
`async.spawn` child or an `async.scope` body) runs on a fresh continuation
under the scheduler; an operation it does not handle goes to the scheduler
(Async, Channel), then to the root grants, and otherwise the task fails with an
unhandled effect. The checker nevertheless let a handler outside the task
discharge the task's effects, because the frozen spawn operation's row is the
child's row and `async.scope` shares its body's tail with its result, so such a
program checked as pure and failed at run time. A task row variable now carries
a task-row flag beside the scoped-instance flag, set on the spawn child row and
the `async.scope` body tail (not on `dist.sample-lw`, which is not a task).
Binding a flagged variable to a row with any fixed effect other than Async,
Channel or a root-grantable effect, decided by identity, is refused with E0837
naming the effect; a user effect whose name collides with a registry effect is
named in its qualified `unpackaged:<hash>/<name>` form. The task row no longer
shares a tail with the spawn operation's row or the scope call's result row:
each of those gets its own unflagged tail, which the task tail records as an
outward row. Binding the task tail to fixed effects pushes them into every
outward row (a closed or rigid outward row lacking one is a row mismatch), the
new tail inherits the flag and the outward rows, unification unions them, level
lowering lowers the outward rows with the tail, and instantiation and cloning
remap them through the same copy; closing lonely row variables follows the
links transitively, so a helper that spawns a caller's thunk inside a scope or
another task keeps its call row open. So only the task's own effects reach its
row: a handler, annotation or join around the call constrains only the outward
row, while every effect the task performs, granted ones included, still
reaches the caller's row for `--allow` and manifests. The outward tail keeps
the scoped-instance flag, so E0833 is unchanged (Limit L2 still applies to
instances). The root-grantable names now live in
`Effect_registry.root_grantable_names`, which `Prelude.grantable_names`
re-exports. There is no runtime change. `test/cli/task-effects.t` pins the
refusals (outer handler, handler around the spawn inside the body, a body that
performs the effect, a nested scope with the handler between, an outer
`state.run`, a polymorphic helper, a user effect spelled `Clock`) and the
accepted programs (handling inside a child and a grandchild, console and dist
under their grants, a channel, a callback the parent runs before a scope,
handlers and a wider annotation around code that only opens a scope, `if` and
shared-parameter joins, a Warp Case around a scope, a child's console
effect reaching `--manifest` and `--allow`, also through such nested helpers,
and a two-variable wrapper signature), and the known limits (a thunk the parent
both calls and spawns, a one-variable wrapper signature, which are refused
because one function value has one row); `test/test_types.ml` pins the
flag's unification behaviour and the outward rows' propagation, level
lowering, cycles, instantiation and cloning; the diagnostic battery gains an
E0837 case. Consequences of the separate tails: printed helper signatures
show two row variables (`forall a | e e1.`) without the link between them; the
`test/cli/manifest.t` row-cycle program, whose caller row is the child row
plus Net, now checks (it only over-approximates the call); and a rigid
annotation whose call row omits the child's tail, such as
`(() ->{Async | e} a) ->{Async} Task a` on a spawn wrapper, is accepted at the
definition and refuses non-Async children at each use. Left for later: an in-language handler of a root-grantable effect
around a task (`dist.enumerate`, a user Console handler) does not handle the
task's operations but still checks. A user handler that interprets Async in the
language (the native parity seam) runs children inline, where an outer handler
would reach them, but is refused the same way.

## 2026-11-15-dist-named-followups

Named-choice follow-ups. Only the `sample` that a `dist.named` body performs is
now tagged as a named choice: the evaluator reads the name from that body's
scope when the `sample` is performed, and keeps only the `dist.named` call site
between the application and the draw, set after the application has bound its
arguments and cleared by any perform or failed run. Before, the name and site
were held from the application until the next perform of any operation, so an
application cut short by a per-branch fuel cap (`Eval.with_fuel_scope`) handed
its name and site to whatever operation ran next, and a state built by
`Eval.apply_state` on `dist.named` named the next operation performed rather
than its own draw. A `dist.named` applied by a host or native caller, which
has no call site, is now sited at the `sample` in `dist.named`'s own
declaration instead of `site unknown`. Values, output, fuel and plain runs are
unchanged, and the prelude is untouched.

`Exploration_log.parse` now matches the `choice-name` and `argument` keywords
explicitly; the lines it accepts are unchanged (the line was already re-read
exactly when its payload was framed).

`docs/exploration-log.md` §2a corrects which drivers record named draws
(`dist.sample-lw`'s are steps; `dist.enumerate`'s are not), says that k counts
across a native driver's runs, that two names that redact to the same text can
show the same `(name, k)`, where a host-applied draw is sited, and what a draw
through `dist.named` costs: the same as any two-parameter function performing
`sample`, with tagging free and the default policy's projections the only
recording cost.

Evidence: `test/test_invocation.ml` sweeps per-branch fuel caps around a
`dist.named` application and checks that the following `print` and `sample`
are untagged and keep their own sites, and that a host-built `dist.named`
state names its own draw (both cases fail on the previous evaluator, which
named the `print`). `test/cli/exploration-log.t` checks that Warp falsifies a
property with the same case and shrunk choices for `dist.named` and `sample`
under one seed and differently under another, that `dist.named` costs the
same fuel as a user wrapper and a recording under an empty policy costs the
same as the plain run, the `(name, k)` numbering across `dist.sample-lw` runs,
two names that redact alike, and that each parity command's own exit status is
visible. `test/test_exploration_log.ml` refuses near-miss `choice-name` and
`argument` lines.

Left for later: whether k should restart in each branch of an inference driver
(which would repeat addresses within one log) is an open design choice; the
current rule (k counts across branches) is pinned and would change with it. How
a fork engine should address a redacted name is also open.

## 2026-11-15-exploration-log-hardening

Exploration-log hardening. Hashing, resolution and stored-group renumbering now
share one quasiquote traversal, `Kernel.walk_quoted` (with `Kernel.map_quoted`
for rebuilding a payload), used by `Canon.ser_quoted`,
`Resolve.resolve_quote_payload` and `Store.remap_quoted`, so the three cannot
disagree on which `unquote` splices are live. Canonical bytes are unchanged:
the corpus goldens are untouched, and `test/test_canon.ml` pins the hashes of
declarations with live, nested and data unquotes and a group whose members
reach each other through splices, taken from the binary before the change.
`Store.remap_group_refs` returns an option and refuses a live splice that is
not a kernel expression or a group reference the renumbering does not cover,
rather than returning the expression with a reference left as it was.
`Store.in_persisted_order` checks that member hashes are distinct (they are by
construction), refuses a repeated hash in either list, and runs in linear time.

`Exploration_log.parse` checks each step index against a running count and
refuses argument indices that are repeated or not ascending (a recording never
writes them: OBS.1 selections are validated as strictly ascending); selected
argument positions are looked up in an array. When the write of a reserved log
fails, `Exploration_log.write_reserved` empties the file through its descriptor
and removes the path only if it still names the reserved file (same device and
inode), so no partial log is left and a file substituted at the path is never
removed; the E1016 message says whether that cleanup succeeded.
`write_reserved` takes an optional `?write` primitive so tests can fail a write
part way. E1005 for a `--record-policy` with a `--store` source that has
unknown names on its own now says the policy could not be checked and gives a
next step; `test/cli/exploration-log.t` pins the new cause and next step.
`docs/exploration-log.md` describes the cleanup, the argument-index rule and
splice renumbering at any quasiquote depth.

Evidence: `test/cli/exploration-log.t` records a reordered stored group whose
members call each other only through `quote { quote { unquote(unquote(...)) }
}` and checks the log names the current source's sites;
`test/test_exploration_log.ml` pins serving that group in the persisted order,
refusals of repeated, unrelated or differently sized hash lists, renumbering
refusals, repeated and descending argument indices, uppercase hashes in the
program, prelude, policy and operation fields, a long log, a write that fails
part way (the path is removed) and one where another file was put at the path
first (that file is kept and the reserved file is emptied), and a QCheck
property (300 cases, fixed seed) that no payload returned by a secret operation
reaches the log in any field under three policies, with a control showing the
probe detects an unredacted payload. The property found no leak.

Left for later: a recording under a file-size limit cannot be exercised from
the CLI, because the session store writes prelude objects first and
`Store.put_decl` raises an uncaught `Sys_error` when that write fails.

## 2026-11-15-inference-model-effects

Inference drivers that run a model on a fresh continuation are now sound about
the model's effects. The likelihood-weighting drivers (`dist.sample-lw`,
`dist.sample-lw-weights-v1` and so `dist.sample-lw-v1`) run their thunk on a
fresh state with an empty handler stack: only Dist (the driver) and the root
grants reach it. Their signature shared one row tail between the thunk and the
call, so a handler around the call appeared to discharge an effect the model
performed: `emit.collect` around a model that emits checked as `{}` and failed
at run time with E0902, `console.scripted` around a model that prints checked
as pure and printed through the root console, and a model that performed
`async.yield` checked and failed. The signature is now built like
`async.scope`'s: the call's row has its own tail, and the thunk's tail carries
the task-row flag with a new kind, `Types.Driver` (the `task_row` field is now a
`task_kind option`; kinds merge to the stricter one, Driver over Task), and the
call's row as its outward row. The Driver policy admits only the
root-grantable effects and root twins; any other effect, Async and Channel
included, is refused with the new checker code E0838. A root-grantable effect
the model leaves unhandled reaches the call as its root twin `E@task`, so it is
charged to the root, a closed `{Console}` annotation no longer accepts it, and
W0802 warns about a handler of it written around the call. A parent effect
performed beside the call (`emit.collect(fn () -> { let p =
dist.sample-lw(m, 4, 1); emit(1); p })`) is still handled around it. The W0802
summary, cause and next step, the twin-mismatch explanation and the
closed-outward-row message now speak of "a task or an inference model"; E0837
stays the task refusal. A refusal that names the scheduler's Async now names it
`async` rather than qualifying it as a user effect.
The top-level drivers read the model's raw row: `jacquard infer enumerate|lw`
refuses a root twin with E0838 before the manifest check (a scope child's
sample goes to the root, so inference never saw it), and the posterior model
gate (`posterior.run-exact-v1`, `posterior.sample-evidence-v1`) requires
exactly the closed `{Dist}` row, refusing `{Dist@task}` and `{Dist, Dist@task}`
with a twin-specific E1543 cause; both previously mapped twins to their base and
accepted such models. No driver has a scheduler, so every driver
(likelihood weighting, enumeration, exact risk enumeration, model documents)
now recognizes the `async.scope` control operation and stops with the new
runtime code E0922 instead of an E0902 "unhandled effect" or "type error"; the
posterior builtins report it inside E1544 or E1547. The runtime E0902 for any other
operation that reaches a driver stays as the backstop for unchecked paths.
`test/cli/inference-models.t` pins the refusals (emit, throw and `-v1` models,
`async.yield` and a channel send in a model, a twin model under `infer
enumerate|lw`, twin-annotated posterior models under both builtins), the
charged programs (a printing model, under `console.scripted` and under a
direct handler with W0802, a scope child's sample in a model, a model
document whose entry leaves Dist to the root from a scope child, which keeps
it in the world and needs the grant), E0922 under every driver including
`dist-diff`, and the accepted programs (the parent-effect shape, a handler
inside the model, a nested driver, a driver inside a scope body, the typed
outcome, an unannotated wrapper, a one-variable annotated wrapper refused at
use, `dist.enumerate` around an emitting model, a plain `{Dist}` posterior
model). `test/test_types.ml` pins the Driver policy, kind merging and the kind
through instantiation and cloning; the `native-effects.t` runtime check of an
outer-handled model operation moves to an OCaml unit test that calls the
builtin without the checker, since the program is now refused at check time.
Churn: the printed signatures of `dist.sample-lw`, `dist.sample-lw-v1` and
their unannotated wrappers gain a second row variable (`forall a | e e1. (() ->{Dist
| e1} a, Int, Int) ->{| e} ...`); the W0802 and twin-mismatch wording in `task-root-effects.t`,
`manifest.t`, `round-robin.t`, the `docs/concurrency.md` row-laundering doctest
and `diags.golden`, which also gains an E0838 case; prelude and corpus hashes
(including the prelude binding goldens) are unchanged. Native builds refuse
`async.scope` already, so the native runtime has no E0922 path.

## 2026-11-15-task-root-effects

Effects a task leaves to the root are charged to the root. After E0837 a task
may still leave Async, Channel and the root-grantable effects unhandled, and
the scheduler or the root grant handles them; but an in-language handler of
such an effect written around the task (`console.scripted`, `dist.enumerate`,
`clock.fixed`, a user Console handler) still subtracted the effect from the
row, because the task's effects reached the spawn or scope call's row as
themselves. Such a program checked as pure (`console.scripted` around a scope
whose child prints had the row `{}` and printed through the root console under
`--allow console`; `dist.enumerate` around a sampling scope was Dist-free and
ignored the child's sample). Now the outward push from a task tail, and the
frozen spawn operation's outward row, map every admitted effect except Async to
a root twin `E@task`: a synthetic label whose identity is the deterministic
hash of a tagged prefix and E's raw identity (`Task_twin`, idempotent, with a
twin-to-base table filled at start-up with the twin of Channel and of every
root-grantable effect, so a twin read back from a store or `.jqd` file is
recognized). No handler or declaration names a twin, so none discharges it; it
stays in the row up to the root. `Types.effect_identities` maps twins to their
base, so the manifest (E0814), `--allow`, host preflight, Warp's
`world_required` and tier statistics see E; model documents' world effects map
twins to their base too, and manifest call-chain origins are recorded under the
base. Store reference walks (`Store.ty_refs`, so closures, bundles and host
target validation) follow a twin to its base declaration. Every type printer
shows a twin as `name@task` right after its base (`Console@task` in printed
signatures, `console@task` in diagnostics, `#<base>@task` in interface
signatures, `Console@task` in review diffs); rows without twins print
byte-identically. A written effect row may name the twin: the surface lexer
accepts `Name@task` for a PascalCase effect name, the parser lowers it to the
kernel name `name@task`, and resolution maps it to the twin's hash when the base
is Channel or a root-grantable effect, refusing any other base with E0316; the
formatter and kernel printers spell it back the same way. Canonical bytes and
hashes of source that does not write `@task` are unchanged. The E0837 policy
admits twins, so a nested task passes them outward unchanged. A row a
programmer writes stays exact otherwise: a row naming only E does not admit
`E@task`, and a row mismatch involving a twin appends a sentence that says to
write `E@task` in the annotation, remove the annotation, or handle the effect
inside the task (and, for rows the prelude fixes, to handle it inside the
task). The Warp `Case`, `Prop` and `WCase` constructors keep their closed
rows, so a case whose body runs a task that leaves an effect to the root is
refused, as is a `judge.model` model callback (closed `{Infer}`) that does; a
`WCase` thunk annotated with exactly the world's effects checks as before. The
behavior review refuses a case whose row holds a twin with a specific E1012
(a `--handle` handler runs around the task and never sees its operations). New
warning W0802 (best-effort, after inference) flags a `handle` that discharges
an effect E whose solved body row holds `E@task`; it cannot see through a
wrapper whose handler body is a parameter row.
`test/cli/task-root-effects.t` pins the charged programs (scripted console and
enumerate around a spawning scope, `clock.fixed` directly and nested in a
child, a direct handler with W0802 and the same handler through a wrapper
without it, nested handlers each warned, a parent and child printing under one
handler), the `Console@task` spelling (print-sigs output written back as
annotations on a function and an annotated caller, a handler around an
annotated function still charged and run under `--allow console`, the
formatter, E0316 on a user effect and on Async, a stored and an exported
definition charged in a fresh process, a behavior review refused with E1012),
the refusals (a Console-only
annotation, a Case, Prop or WCase whose task leaves an effect to the root), the
accepted programs (a WCase body annotated with the world's effects, a handler
around the parent's own print with a pure scope or spawn, a handler inside the
child, a polymorphic helper used both ways, an `if` join), and the
`fs.read-only` known limit (the handler re-performs Fs, so the grant is the
same; the signature shows `Fs@task` beside `Fs`, but the child's write
happens);
`test/test_types.ml` pins the twin identity, idempotence, base mapping, the
pre-registered twins, the spellings, display, the outward label (Async kept, a
twin passed through) and the strict closed row; the diagnostic battery gains a
W0802 case. Churn: the printed signature of every function whose task leaves
an effect to the root now shows `E@task` (transcripts and doctests that print
such signatures), and the `manifest.t` alias-launder and `round-robin.t`
async-child-row diagnostics and the `docs/concurrency.md` row-laundering
doctest name `@task` labels and the twin explanation in place of the
eta-expansion hint; the interface identity of a program with a twin in a
signature changes (`relate-policy.t`); and `round-robin.t` proves routed
cancellation with a granted program instead of a WCase, which can no longer
hold a printing task. There is no runtime change.

## 2026-11-15-wildcard-resume-print

Wildcard-continuation printing, second part. Diff output now prints a
fragment at the quote depth where the differ found it: `Surface_print.print_fragment`
takes `?quote_depth` (default 0), and `Diff` counts the enclosing `quote`s
minus live `unquote`s along its walk and records the depth with each subtree
divergence. Before, a fragment of a quoted handler showed `resume _`, which
lowering refuses inside a quote (E1245) if the text is pasted back; now it
keeps the continuation's name, as the whole-declaration printer already did.
`docs/surface-syntax.md` and the earlier slice entry now say that the printer
decides by spelling alone, so `jacquard fmt` also rewrites a hand-written,
unreferenced `resume unused-resume` to `resume _` (identity unchanged), and that
a clause inside a live `unquote` in a quote prints `_`.
`test/test_diff.ml` pins the depth and rendering of a divergent handler that is
plain, quoted, inside a live splice, and inside a splice under two quotes;
`test/test_surface_handlers_quote.ml` pins `print_fragment` at depth 0 and 1
and the printer for `quote { quote { unquote(...) } }`, where the clause keeps
its name (lowering was already pinned by `test/cli/warp.t`). No other output
changes.

## 2026-11-16-model-explain-followups

Model explain follow-ups. `jacquard model explain` now prints, under each
changed callee, the readable `jacquard diff` of its two retained bodies
(`Diff.form_divergences` and `Diff.render_readable` over the parsed bodies,
each side naming its own members first, then the declarations retained in its
own manifest that the current store no longer holds, so an old body still
names the constructors of a type that has since gained a variant). Callees
are named once per declaration with their kinds, as the surface spells them,
grouped by kind: a declaration's aliases and the members of a group or type
are one change (`callee term bump, inc changed`, `callee con W, type Wrap
changed`); the JSON change keeps
`subject` as the plain names (several, comma-separated, for a grouped change)
and adds `names` (each `{kind, name}`) and `diff`. A declaration
whose stored bytes exceed the 16 MiB retention limit adds a `note:` line (JSON
`notes`) saying why its result stays unknown.

Closure manifests are unchanged for declarations that load: a stored
declaration that cannot be loaded is now listed with body `none` rather than
left out, and `Model_history.parse_closure` accepts a manifest only when its
header, `root` line and every line are well formed. Each process computes a
manifest once per entry or term against one store state, reads each stored
declaration once (retained, hashed and parsed for references, without
`Store.locate_internal`), compares callees through hash tables, and does not
re-read a snapshot it already wrote or verified while it is the same file.

The result cache keeps outcomes per build (`outcomes/<build>/<key>`, the build
being HASH_V0 of the executable image the process is running, read through
`/proc/self/exe`, and the Core version), so a development build never serves
an outcome another build stored, even when the executable's file is replaced
while it runs; keys are unchanged. Where `/proc/self/exe` is unavailable
(macOS, say) or unreadable, or names the dynamic loader (a build started as
`ld.so ./jacquard`), results are `uncacheable (no-build-identity)`: on such a
system the outcome cache is off, while history and `explain` still work. Below the cache
directory, cache files (outcomes, histories, locks, snapshots) and cache
directories (`outcomes`, `outcomes/<build>`, `history`, `history/<doc>`,
`snapshots`) are never read or written through a symbolic link: a linked
outcomes directory serves and stores nothing (W1801), a linked history
directory refuses the record (W1802) and makes the history unavailable to
`explain`, and both warnings then say to make the path a directory of its
own; an outcome path that is a directory is W1801 saying to remove it. Two
evaluations creating a result's history lock at once both use it. Existing
`outcomes`, `history` and `snapshots` directories of the user's are made
owner-only, even one the owner cannot read (the cache directory itself is left as it is).
W1802 now carries a next step: move aside a history larger than 64 MiB
(histories are never compacted), or, for a history holding a record of
another format (named as `format=N`), evaluate with the version that wrote it
or move it aside; `explain` gives the same next steps. `explain` stays
read-only, creates nothing, and says that the next `model eval` repairs a
damaged history.

Test scratch stores made by `Eval_support.fresh_dir` (under `TMPDIR`) are
removed when the test process exits.

Evidence: `test/cli/model-explain.t` pins the manifest bytes of a small
program as the binary wrote them before this change, callee grouping and body
diffs (text and JSON, including a callee matching on a type that gained a
variant, beside `jacquard diff` of the same files), an oversized and a
damaged history, a second build that recomputes rather than serving, the
executable's file replaced while it runs, symbolic links in place of an
outcome, a history and each cache directory, a directory in place of an
outcome, and loosened cache directories made owner-only; `test/cli/model-eval.t` shows the new callee lines, the
explain reasons (including a history of another format) and the retention
note; `test/test_model_eval.ml` pins strict manifest parsing, unreadable
and unparsable declarations listed as `none`, the refusal of a link, FIFO or
directory in place of a cache file, a lock created by another process
between the check and the create, an owner-unreadable directory made
owner-only, and loader names.

Left for later: compacting histories (a choice of what to keep);
`Store.locate_internal` still scans the index linearly for other callers.

## 2026-11-18-distribution-element-types

Distribution element types. The prelude's `Distribution a` declares
`Bernoulli Real` and `UniformInt Int Int`, which do not mention `a`, so the
checker gave them `forall a. (Real) -> Distribution a` and
`forall a. (Int, Int) -> Distribution a` while every eliminator produces a
`Bool` and an `Int`. A draw could therefore be used at any type:
`text.length(sample(Bernoulli(0.5)))` checked and then failed at run time,
`pmf(Bernoulli(0.5), "x")` was silently `0.0`, and
`observe(Bernoulli(0.5), 3)` under `dist.enumerate` gave a `NaN` weight.

The checker now types a construction of the two prelude constructors, in an
expression (applied or first-class) or a host-protocol value, as
`Bernoulli : (Real) -> Distribution Bool` and
`UniformInt : (Int, Int) -> Distribution Int`. The rule is a checker contract
(`src/distribution_contract.ml`, used by `Check.con_scheme`) keyed on the
frozen `distribution` declaration hash and the two constructor hashes, in the
way the `VaryWorld` refinement is keyed on its identities, so a program's own
type with the same names or shape keeps its declared type. Patterns keep the
declared scheme: a match learns nothing about `a`, and exhaustiveness is
unchanged. No declaration, prelude, corpus, effect-taxonomy or native pin
changes; the prelude, binding and corpus hash goldens are byte-identical.

Behavior changes, all at check time or the host boundary:

- Narrowed signatures: a function that builds or samples a Bernoulli or
  UniformInt now prints `Bool`, `Int`, `Distribution Bool` or
  `Distribution Int` where it printed a type variable. In the corpus,
  `die-posterior` in `corpus/sigs/24-ring2.jqd` goes from
  `forall a. (Int, Int) ->{} List (Pair a Real)` to
  `(Int, Int) ->{} List (Pair Int Real)`. The interface-v1 `signature` of a
  user export that samples one of these distributions narrows the same way, so
  its interface identity and `interface diff` change (no tracked interface pin
  involves a distribution).
- New check-time refusals (E0801, or E0804 against an annotation) for a draw,
  `pmf` or `observe` at another element type, and for an annotation that
  claims a draw is polymorphic.
- `jacquard review run` refuses a Bernoulli or UniformInt domain for a
  parameter of another type (E1012): the generated typing declaration already
  unified each Distribution domain's element type with its parameter's.
- Host protocol v0 refuses a `bernoulli` or `uniform-int` value sent for a
  `Distribution T` whose `T` is not `Bool` or `Int` (E1603); host ingress uses
  the construction scheme through `Check.force_constructor`.

Evidence: `test/test_distribution_contract.ml` checks that the frozen hashes
equal the prelude pins, that only the exact declaration and constructor pair
is indexed, the construction and pattern schemes, that user lookalike types
keep their declared schemes, and the host-ingress acceptance and E1603
refusals. `test/cli/dist.t` pins the refusals (the run-time repro included),
printed signatures, an exhaustive polymorphic match, the unchanged E0813 for a
`Distribution Int` match without a Bernoulli arm, and a user type with the
same constructor names. `test/cli/review.t` pins the E1012 domain refusal.
`test/cli/task-root-effects.t`, `test/cli/inference-models.t` and
`corpus/golden/sigs.golden` carry the narrowed signatures; the `mixed` annotation there now says `TaskResult Bool`.
`docs/stdlib.md` (Dist and the implementation errata), `docs/SKILL.md` and the
upgrade notes state the rule.

Left for later: the root sampling handler resumes with `()` for an empty
`Categorical` and with the last entry for a zero-mass one, which is a separate
run-time totality fix. Patterns
do not refine the element type (no GADT-style matching).

## 2026-11-19-categorical-draws

Categorical draws follow their weights. Every inverse-CDF draw (the
interpreter's `Infer_dist.draw`, Warp's `fresh_index` and the C runtime's
`draw_dist`) ignored entries it could not select: a draw from
`Categorical([])` resumed the model with `()`, and a zero-mass list gave its
last entry. A negative, NaN or infinite entry was never selected on its
merits, but when no entry was selected the draw fell through to the last one,
whatever its weight (with an overflowing total, `[("a", 1e308), ("b", 1e308),
("c", -1.0)]` could give `"c"`). The root sampler, the released
`dist.sample-lw` (`[((), 1.0)]` for an empty list, a full-mass posterior on the
last entry for a zero-mass one), and Warp's sampled lane (an uncaught
`Failure("nth")` on an empty list) inherited this. `jacquard infer lw`, a model
document's `lw` result and `dist.sample-lw-v1` returned confident posteriors
from invalid weights, and enumeration could too: it classified the path
weights, so an observation after the draw pruned a negative branch, and two
single-entry negative sites multiplied to a positive path weight. Both engines
behaved alike.

Recognition: `Infer_dist.dist_of_value` and the C `check_dist` refuse an empty
categorical with the arithmetic error `categorical support is empty`, the
analogue of an empty `UniformInt` range, so `support`, `pmf`, every driver,
Warp and native code stop on it.

Sampling: `Infer_dist.check_weights` validates a categorical without touching
the stream (the first negative or non-finite weight, then a non-finite sum,
then a zero sum) and `Infer_dist.draw_checked` draws only after it passes.
Whether the sum is finite is decided by the weights summed in ascending order
(`Infer_dist.ascending_total`, the C `ascending_total`), which is the same for
every order of the entries; a sum in entry order is not (the largest float
plus two weights of 2^969, a quarter of its ulp, overflows by exactly half an
ulp: in entry order it stays finite when the largest comes first and overflows
when it comes last). To keep this cheap the sort runs only when the entry-order
total is not finite or exceeds half the largest float, below which no order of
finite, nonnegative weights can overflow. A draw keeps its entry-order total,
so valid draws are unchanged; when only that total overflows, the draw uses
the ascending sum. `Infer_dist.draw_total` is that one total, used by
`Infer_dist.draw` and Warp's `fresh_index` (the C `draw_dist` computes the
same), so every draw picks the same entry for the same uniform. `jacquard
review` validates a Distribution domain with `check_weights` instead of its
own entry-order sum, and also checks the support after merging equal values,
which is what its sampled cases draw from, in exhaustive reviews too (E1012,
with a cause that says the weights fail after merging equal values). Merging
sums a value's weights in entry order, as before, unless the whole support's
entry-order sum is not finite or exceeds half the largest float; then every
value's weights are summed in ascending order, so those merged weights, and
whether the merged support is refused, do not depend on the order of the
entries.
`sample_dist`, and so the root sampler and `VaryValue`, turns a failure into an
arithmetic error that names the weight or the sum; the C `categorical_status`
applies the same order and text. A NaN weight is written `nan` whatever its
sign, in both engines (`Infer_dist.show_weight`, the C `show_weight`), because
the sign of a NaN and C libraries' spelling of it differ between platforms.
Valid categoricals take the same single `Rng.float`, so streams, fuel and
allocation charges are unchanged.

Enumeration and likelihood weighting: a draw from a categorical with a
negative, NaN or infinite weight, or with finite weights whose ascending sum
overflows, is refused at the draw with E0917, before any branch is explored or any value
is drawn, so no later factor can prune it. `Infer_dist.invalid_weights` (and
the C `categorical_refusal`) give the reason independent of entry order:
non-finite when any weight is NaN or infinite, else negative mass when any
weight is negative, else non-finite (the ascending sum). `enumerate_v1` and `lw_runs` (behind
`jacquard infer`, `jacquard dist-diff`, model documents and
`dist.sample-lw-weights-v1`) stop there
with an `Invalid_draw` outcome: `jacquard infer` prints the E0917 diagnostic
and a model document says `numerical`. The in-language enumerators
(`dist.enumerate`, `dist.enumerate-v1`) draw through `support`, so the
`support` builtin refuses the same weights with the same E0917 diagnostic, and
`dist.sample-lw-weights-v1` (and so `dist.sample-lw-v1`) stops with it; these
stop the program rather than return an `err` value, because the prelude is
unchanged and a native run cannot be abandoned. `jacquard infer`, the
released `dist.sample-lw` and `dist.sample-lw-v1` report an inner driver's
refusal as their own E0902 runtime failure with the E0917 diagnostic as the
cause, in both engines (the native wrapper keeps the inner code, as it does
for E0901). The in-language enumerators (`dist.enumerate`,
`dist.enumerate-v1`) pass the inner E0917 through unwrapped, as they pass
through any runtime failure. A zero-mass draw keeps its meaning: enumeration
prunes every branch and likelihood weighting makes the run impossible. A run
that is already impossible (after an exact zero observation or a zero-mass
draw) is not refused at a later invalid draw, because enumeration never
reaches a site behind an exact zero factor; it draws there over the shared
total and is dropped when it ends. That differs from the released driver only
when the entry-order total alone overflows: such a run used to fall through to
the last entry and could stop on it (`[(1, 1e308), (1, 1e308), (0, -1e308)]`
behind an exact zero observation, then a division by the draw, was E0902);
it now draws over the ascending sum and ends impossible (E0901), as
enumeration reports. An observation of invalid weights is not a draw: the
`pmf` builtin stays raw, and its factor reaches the classification as a
negative or non-finite path weight as before. The prelude's `dist.pmf` folds
over `support`, so it stops with E0917 on such weights although it draws
nothing.

Every driver that reaches an invalid draw refuses it with E0917, but the
drivers do not reach the same draws. Likelihood weighting refuses only the
sites its runs draw (a site behind `sample(Bernoulli(0.001))` may go unreached
and the posterior comes back), and enumeration stops at the first failure in
its search order, which follows each support's entry order. With several
invalid sites the reason can differ between drivers and seeds, and an earlier
valid categorical's entry order can decide whether enumeration stops with
E0917 at a later invalid draw or with E0902 on a runtime failure in another
branch. The released `dist.sample-lw` (and the
approximate posterior builtin that uses it) weighs a zero-mass run zero and
stops on invalid weights (E0902, or E1547 there). The exact risk boundary
(`posterior.run-exact-v1`) already refused invalid weights at a sample or
observe site (E0911 under E1544) and is unchanged.

Warp: the sampled lane checks each sample site before choosing an index,
including replayed ones, and the exhaustive lane fails a site with invalid
weights or zero total mass (E0902, Warp's code for a runtime failure during
exhaustive execution) instead of a vacuous pass; zero-weight entries of a valid
site are still pruned. Because both lanes now fail generators an earlier driver
passed, `Warp.version` moves from `warp-v3` to `warp-v5`, so a pass cached by
an earlier binary is not served (`warp-v4` is skipped: unreleased builds of
this change used it and could cache a false pass under it).

`jacquard dist-diff` enumerates through `enumerate_v1` and caches posteriors
by the model's hash. A cache written by an earlier binary can hold a posterior
for a model whose draws are now refused (a negative branch pruned by a later
observation, say), so the cache key moves from `dist-diff-v2` to
`dist-diff-v3` and such entries are never read again; refusals are not cached.

This is an erratum: no kernel form, prelude term, signature or operation
identity changes, and the prelude and corpus hash goldens are byte-identical.

Behavior changes:

- `support(Categorical([]))` and `pmf` on it error instead of `nil` and `0.0`;
  `support` of a categorical with a negative, NaN or infinite weight, or an
  overflowing total, stops with E0917 instead of returning the raw list.
- The released `dist.enumerate` on an empty categorical errors instead of
  `nil`, and on invalid weights stops with E0917 instead of returning weights.
- `jacquard infer enumerate` and a model document's `enumerate` result move
  from E0901 (`impossible`) to E0902 (`failure`) for an empty categorical.
- `jacquard infer enumerate`, `infer lw`, `jacquard dist-diff` and
  model-document `enumerate` and `lw` report E0917 (`numerical`) at an invalid draw, where they returned a
  posterior or classified the path weights (`a path weight is negative`).
- `dist.enumerate-v1`, `dist.sample-lw-v1` and `dist.sample-lw-weights-v1`
  stop with E0917 at an invalid draw, where they returned
  `err(inference-numeric-failure-v1 …)`, a posterior, or the raw runs.
- The prelude's `dist.pmf` stops with E0917 on invalid weights, where it
  returned their raw sum, because it folds over `support`.
- A categorical whose finite, nonnegative weights overflow when summed in
  ascending order is refused in every entry order; one whose entry-order sum
  overflows but whose ascending sum does not is drawn by its weights, in
  Warp's sampled lane too (it used to fall through to the last entry, so a
  property that the heavy entry is never drawn could pass). Enumeration's
  posterior still sums path weights in exploration order (see Left for later).
- `jacquard review` accepts a Distribution domain whose entry-order sum alone
  overflows (it was E1012 in some entry orders) and draws it by its weights,
  and refuses one whose merged support overflows (E1012), which it sampled
  from the last entry; the refusal applies to exhaustive reviews too. Whether
  it refuses, and the merged weights of a support whose sum is near the
  largest float, no longer depend on the order of equal values (such a
  domain was E1012 in some orders, and in others was sampled from the last
  entry whatever its weight).
- `jacquard dist-diff` ignores posterior cache entries written under the
  `dist-diff-v2` key.
- `posterior.run-exact-v1` on a model that samples `Categorical([])` reports
  `E1544: exact risk inference failed: E0911: …` (`categorical support is
  empty`) instead of `E1545: exact posterior is impossible because every raw
  class weight is zero`.
- The root sampler, the released `dist.sample-lw` and Warp fail where they
  returned a value or passed. The review command's E1012 refusal of an empty
  domain now names the empty support in its cause.

Evidence: `test/cli/categorical-draws.t` covers the root sampler (and the
unchanged stream of a valid categorical at three seeds), `support` and `pmf`,
both `jacquard infer` drivers, the in-language drivers (including a refusal
nested in another driver), model documents, the `dist-diff` cache key (an entry written under
`dist-diff-v2` is not served; the same entry under `dist-diff-v3` is) and both
Warp lanes (including "never the heavy entry" falsified, sampled and
exhaustive, in every entry order of two weight sets whose entry-order sum
alone overflows) and `jacquard review` on such a domain in two orders and
merged, and, sampled and exhaustive, on a value whose duplicate weights near
the largest float are merged in every order. It runs each
refusal in both entry orders, with an observation after the invalid draw,
behind an integer division, at two single-entry negative sites, with an
overflowing sum beside a negative weight and with a sum that overflows by half
an ulp in three entry orders, and compares every root and
in-language case with a native binary, exit status included.
`test/native-gauntlet/g56-categorical-draws.jqd` pins the cases that do not
stop a program (zero mass, a dead run reaching an invalid draw, an observed
invalid weight, the released driver's zero row) on both engines and runs under
the leak check; g46's negative-mass case is now an observation, since a draw
from a negative weight is refused. `test/test_inference_outcomes.ml` checks
that every driver refuses the same single-site models with the same reason, that both
drivers agree on dead runs, the legacy driver's E0901/E0902 and zero rows, the
order of `check_weights`, the ranking of `invalid_weights`, the `nan` text,
the ascending-sum rule at the overflow boundary, and QCheck properties that
`invalid_weights` and the kind of `check_weights` failure ignore entry order
(over ordinary weights and over weights within an ulp of the largest float) and that
`draw_checked` equals `draw` and leaves the stream where `draw` does on
drawable weights, and that Warp's `fresh_index` picks the index and leaves
the stream where `Infer_dist.draw` does (every order of the two weight sets
picks the heavy entry at twenty seeds, and a QCheck property over ordinary and
near-maximum weights). `test/test_behavior_review.ml` checks that the merged
support, and its refusal, are the same in every order of duplicate weights
near the largest float, and that ordinary duplicates keep their entry-order
sum. `test/test_warp.ml` pins `warp-v5` and that `warp-v1` to `warp-v4`
entries are not reused. `docs/stdlib.md` (Dist and the errata),
`docs/errors.md` (E0902, E0917, E1544, E1547), `docs/warp-testing.md`,
`docs/release/inference-outcomes/DECISION.md` and the upgrade notes state the
rule.

Left for later: a likelihood-weighting run that is already impossible keeps
executing, because the native runtime cannot abandon a run midway. A zero-mass
draw resumes it with the categorical's last entry and a later invalid draw with
the inverse-CDF pick over the shared total. Any runtime failure later in such a run still
stops the program where enumeration, which never reaches it, reports E0901: a
model that inspects such a value can stop with E0902, and so can one that calls
an inner driver that refuses its own draw (E0902 with the inner E0917 as the
cause). Enumeration (`jacquard infer enumerate`, `jacquard dist-diff`, model
documents' `enumerate` and `dist.enumerate-v1`) normalises its posterior by
summing path weights in exploration order, so a categorical the draw accepts
whose total is within rounding of the largest float can fail as a non-finite
total in some entry orders, where likelihood weighting returns a posterior;
this is as before. `jacquard infer enumerate` and `jacquard dist-diff` then
report E0917 ("a path weight or the total mass is not finite") and a model
document's `enumerate` result says `numerical`, while `dist.enumerate-v1`
returns `err(inference-numeric-failure-v1(inference-non-finite-v1, …))`. A total of a few subnormals can round the
scaled uniform up to the total and draw the last entry, a zero-weight one
included (as before; fixing it would move valid streams). The
`UniformInt` range overflow (`hi - lo + 1` wrapping for ranges near the whole
`Int` range) and a coded diagnostic for an invalid distribution are separate
changes.

## 2026-11-19-driver-owns-dist

Inference drivers own Dist under a root grant. With `--allow dist` (or
`--dry-run`, which installs the dist grant with seed 0), the evaluator
consulted the root handlers before an inference driver's capture, so the root
sampler answered every `sample` and the root `observe` stub every `observe`
inside an OCaml- or C-implemented driver. `dist.sample-lw`,
`dist.sample-lw-weights-v1` and `dist.sample-lw-v1` ignored their seed and
failed with E0902 on any `observe`; a model document's `enumerate` result
explored one path and was labeled complete, and its `lw` result ignored
`seed=`; `posterior.run-exact-v1` produced wrong exact risk weights and
`posterior.sample-evidence-v1` ignored its configured seed; Warp reported
unreplayable counterexamples and a false exhaustive proof, which its cache
then served without the grant. Native binaries running `dist.sample-lw`,
`dist.sample-lw-weights-v1` or `dist.sample-lw-v1` had the same ordering. In-language handler drivers (`dist.enumerate`,
`dist.enumerate-v1`) and `jacquard infer` were unaffected.

The checked type already discharges Dist at the driver, so the driver now
owns it. The evaluator context carries `driver_ops`, the operations the
capturing driver owns; every capture assigns it for its own duration and
restores the outer value (`Eval.run_state_capturing ?driver_ops`,
`Eval.run_validated_state_capturing ?driver_ops`). While a driver capture is
active, an operation in the set is captured before any root handler: the
`dist` grant, and any other root handler that answers `sample` or `observe`,
such as the world `jacquard review run --handle sample=NAME` installs. The
driver takes its draws ahead of any root handler, not only the `dist` grant. The
inference drivers (`Infer_dist.driver_ops`) and both Warp drivers pass the
prelude's `sample` and `observe` by their frozen identities. Scheduler and
host captures pass none, so a task's `Dist@task` draw still goes to the root
grant, and every other root grant still reaches a model. In the native
runtime, `jq_perform` intercepts `sample` and `observe` for a weighted run
before the grant lookup, and the dist `observe` grant no longer carries an
in-driver branch. `Warp.version` moves from `warp-v2` to `warp-v3` because a
cached verdict could have been computed under the old rule.

This is an erratum: no kernel form, prelude term, signature or operation
identity changes, and the prelude and corpus hash goldens are byte-identical.

Behavior changes: programs that combine a dist grant with one of these
drivers now print the grant-free result; a root draw after a driver call
follows `--seed` as if the driver were absent; `jacquard run --record` with
the grant records a driver's draws as captured steps (`result missing`); every
cached Warp verdict is recomputed once.

Evidence: `test/cli/driver-dist-grant.t` compares granted and grant-free runs
of `dist.sample-lw`, `-v1` and their observing models at two root seeds,
`--dry-run`, a root draw beside a driver, a non-Dist grant inside a model,
nested drivers, `--record`, a task's root draw beside a driver in another
task, model-document `enumerate` and `lw` results, both posterior builtins,
and Warp sampled, exhaustive and cached runs, and checks native
`dist.sample-lw` binaries against the interpreter at the same seeds.
`test/test_dist_lib.ml` runs `Infer_dist.enumerate`,
`likelihood_weighting` and nested drivers on a granted context against a
grant-free one. `test/test_warp.ml` pins the `warp-v3` epoch and that
`warp-v1` and `warp-v2` entries are not reused. `docs/stdlib.md` (errata),
`docs/errors.md` (E0904), `docs/native-plan.md`, `docs/warp-testing.md`
and the upgrade notes state the rule.

Left for later: drivers still capture at the evaluator root rather than
installing a handler frame on the model's fresh continuation, which would
make the ordering structural.

## 2026-11-21-uniform-int-wide-ranges

`UniformInt` ranges whose size exceeds the largest Int are drawn, scored and
shrunk correctly. Every site computed the size as `hi - lo + 1`, which wraps
when `hi - lo` is at least `max-int` (`UniformInt(min-int, max-int)`,
`UniformInt(-1, max-int)`). The interpreter's root sampler and likelihood
weighting then drew `lo` every time from the full range and values outside
other such ranges, `pmf` returned a negative or infinite mass, `support`
returned `nil` for the full range and raised an uncaught
`Invalid_argument("List.init")` for `UniformInt(-1, max-int)` instead of the
enumeration cap, and Warp's sampled lane computed a zero or negative arity, so
it drew only `lo` from the full range and out-of-range offsets from other such
ranges, and every forced replay diverged. The C
runtime computed the size in 64 bits, so it drew differently from the
interpreter (and overflowed for the full range). Exact risk enumeration
(`posterior.run-exact-v1`) computed a large-magnitude narrow range's size in
floats, so `UniformInt(2^60, 2^60 + 5)` weighed each value 1 instead of 1/6.
Every draw scaled one 53-bit uniform float by the size. In a range of more
than 2^52 and fewer than 2^53 values that made some values at least twice as
likely as others or left them unreachable (in `UniformInt(0, 8003926795661438)`,
the value 2^52 is never drawn); a range of more than 2^53 values could reach
at most 2^53 of its values (`UniformInt(0, max-int - 1)` never an odd one).

Every non-empty range is valid. `Infer_dist.uniform_fits`, `uniform_count`
and `uniform_draw` are the one definition the root sampler, the inference
drivers, `pmf`, `support`, exact risk enumeration and Warp's sampled lane use;
the C runtime's `uniform_fits`, `uniform_count` and `uniform_draw` mirror them
in `draw_dist`, `jq_i_pmf`, `pmf_mass` and `support_of`. A range of at most
2^32 values draws by the formula every release used (one uniform float scaled
by the size n), so seeded outputs of such ranges are unchanged in both engines.
Each of the 2^53 equally likely floats gives one value, and every value gets
between q - 1 and q + 1 of them, where q = floor(2^53/n) is at least 2^21, so
every value is reachable and no value is more likely than another by more than
a factor of (q + 1)/(q - 1), below 1 + 10^-6 (exactly uniform when n is a
power of two); `pmf` reports the ideal 1/n. A larger range is drawn exactly uniformly
from integer RNG bits: the top 63 bits of an RNG output are rejected when they are at or above the largest multiple of the
size that is at most 2^63, and otherwise give the offset from `lo` modulo the
size (the full range, 2^63 values, accepts every output). Such a draw consumes
one or more RNG outputs, every value of the range is reachable, and seeded
draws from such ranges change, including ranges whose size fits in an Int
(`UniformInt(0, 4294967296)`, `UniformInt(0, max-int - 1)`). The enumeration cap's error names the exact
size: `UniformInt(min-int, max-int)` has 9223372036854775808 outcomes.

Warp: a `UniformInt` choice index is the offset from `lo`, read as an
unsigned 63-bit number, so the full range's offsets run to 2^63 - 1. The
forced-replay fit check, the shrinker's lowering and its lexicographic order
compare unsigned, the shrink report prints offsets unsigned, and the sampled
lane draws the interpreter's element from the same stream. A `UniformInt`
choice over more than 2^16 values shrinks by trying `lo` (offset 0) first and
then halving its distance from `lo` (the offset less half, a quarter, and so
on of itself), ending with the one-step lowering; every other choice keeps the
one-step lowering. Because an earlier driver could cache a vacuous pass for
such a range, `Warp.version` moves from `warp-v5` to `warp-v6`. An earlier
`jacquard dist-diff` enumerated `UniformInt(min-int, max-int)` as empty and
could cache a posterior missing that branch, so its posterior cache key moves
from `dist-diff-v3` to `dist-diff-v4`.

Evidence: `test/cli/uniform-int-wide.t` runs the root sampler on the full
range, `(-1, max-int)`, `(min-int, 0)`, single-value ranges at both ends, the
top two values, a large-magnitude narrow range, ranges of exactly 2^32 values
at both ends of Int and around zero, ranges of 2^32 + 1, 2^53 and 2^53 + 1
values, and ranges that fit, in the interpreter
and native binaries at the same seeds (including seeds whose first uniform is
near 0 and near 1); it compares 40 seeded streams that interleave wide,
boundary and narrow ranges in both engines and pins a digest of each stream,
and covers `pmf` in and out of range, `dist.sample-lw` (including a model that
returns its wide draws, identical in both engines), the enumeration cap in
both engines, exact risk
enumeration of a large-magnitude narrow range, Warp properties over the full
range (one shrinks and replays from its seed; "never odd" fails) and one over
`(0, max-int - 1)` that shrinks to its exact minimum, and a `dist-diff` entry
planted under `dist-diff-v3` that is not served. `test/test_dist_lib.ml` checks
the rejection rule at its edges, matches wide-range draws against a reference
model of the RNG stream (with rejections observed), checks `pmf` and the cap
message, and a QCheck property checks that `uniform_draw` stays within
`[lo, hi]` for extreme bounds and that ranges of at most 2^32 values keep the
earlier formula. An exact model of the float formula's arithmetic counts the
floats that give each value for n from 1 to 2^32 (every value for small n,
values near the ends, near powers of two and spread over the range for large
n) and checks that each count is between q - 1 and q + 1. `test/test_props.ml` checks the full-range shrink, its seeded
replay, exact offsets at both ends, that forced offsets outside `(-1, max-int)`
and `(0, 5)` diverge, and the shrink over `(0, max-int - 1)`.
`test/test_warp.ml` pins `warp-v6`. `docs/stdlib.md` and
`docs/warp-testing.md` state the rule.

## 2026-11-22-model-history-rotation

Model history rotation. A result's history no longer stops growing at 64
MiB with W1802 and a request to move it aside: when `jacquard model eval`
is about to write a record and the history with it would exceed 64 MiB, or the
history is already too large to read, the evaluation (under the history's
existing lock) moves the whole file to `<result>.N` beside it, N being one more
than the largest N of any entry of that name, whatever its kind, and starts a
new history with the records `jacquard model explain` reports from (the last
record before the latest key's run, that run's first record and the latest
record, byte for byte) followed by the new record. `explain` therefore reports
the same before and after a rotation, including `evaluated_at` for a refresh
under the same key. Only when those records and the new one would not fit in
64 MiB does the new history keep fewer: the records `explain` reports from once
the new record is appended (which still leaves its report unchanged), or, when
even those would not fit, none. The move is a hard link (never following the history or
replacing an entry) followed by an atomic replacement of the history; an
evaluation stopped between the two is completed by the next evaluation that
writes a record, which finds the newest `<result>.N` to be the history itself
and reuses it. A history too large to read starts unseeded, and a damaged one
is moved aside whole and seeded from the records before the damage.
Evaluations that write no record never rotate. The history format
(`jacquard-model-history format=1`) is unchanged, and histories of another
format are still refused and left in place.

A rotation is reported as the new W1804, naming the file that keeps the old
records; W1802 now covers a history that could not be moved aside (its next
step says to move it aside by hand) and no longer covers an oversized one.
`explain` stays read-only: for a history larger than 64 MiB it says the next
`model eval` that records the result moves it to the `<result>.N` it names.
`Model_eval.evaluate`'s `record` callback now returns a
`Model_eval.history_note` (`Repaired`, W1803, or `Rotated`, W1804), and
`Model_history.append` takes an optional `?limit`, used by tests only. On a
file system without hard links a history cannot be moved aside, so every
record written to a full history is W1802.

Evidence: `test/test_model_history.ml` rotates histories under small limits:
`.1` holds the old bytes byte for byte, the new history is the seed and the
new record and parses, and `explain` text and JSON match the same evaluation
without rotation, for a new key (current with a transition, and stale) and for
a refresh under the same key (whose `evaluated_at` stays the run's first
record); numbering skips a symbolic link to the history, a directory and a
FIFO without changing them and ignores `.0` and `.05`; an interrupted rotation
(history and `.1` one file) completes without a `.2`, at the limit or not; an
oversized unreadable history is moved aside and the new record has no
predecessor; a damaged history at the limit is moved aside whole; two
successive rotations make `.1` and `.2`, leaving `.1` unchanged; the smaller
seeds keep `explain` unchanged or start unseeded; a history that cannot be
moved aside (no number left after the largest) is a failure with a next step
and is left as it was; and two processes (the test executable started again,
both made to wait on the history's lock) rotate once and keep both records.
`test/cli/model-explain.t` shows `explain`'s reason for a 70 MiB history, the
W1804 warning, the moved file and the new one-record history.

Left for later: rotated files accumulate until the user deletes them; nothing
prunes them.

## 2026-11-23-cli-startup

CLI start-up is about ten times faster. `jacquard check`, `run` and `test`
spent about 0.6 s seeding the prelude into their scratch store before reading
user code: the store rewrote its whole name index after each of the prelude's
declarations. A test run also reread and reparsed a stored object file on every
lookup of a declaration. `Store.batch_names` now coalesces index writes into
one write when a prelude load, a `check`, or a test-file load ends (flushing
on an exception and before a transaction's snapshot); `run` still persists
each declaration's names as it installs, so an interrupted `run --store`
keeps every name it installed. A store handle keeps the declarations it
has parsed, and finds index entries through a hash table. A trivial `check`
takes 0.05 s of CPU instead of 0.58 s; a test that explores 129 executions
takes 0.07 s instead of 0.93 s. Store files and command output are unchanged.
Evidence: `docs/benchmarks.md` ("CLI start-up") and
`sh scripts/startup-bench.sh`.

## 2026-11-23-explore-every-outcome

`explore.all` explores every outcome of a program's own effects, and
`jacquard test` reports how many executions each test explored. The prelude's
new `multi effect Explore { explore.branch : (Text, List a) -> a }` carries every
choice point: a forwarding handler answers each operation of the user's effect
with `explore.branch(site, outcomes)`, and `explore.all(thunk)` resumes once per
outcome, depth first, returning `(value, path)` per completed execution.
`explore.up-to(limit, thunk)` bounds it (default 10,000). A `Case` or `WCase`
reports `N executions explored, complete`; an exploration that reaches its
limit before exploring every outcome is a runtime failure (E0905) wherever it
runs, never a partial result; even when a program catches it, the test that
saw it fails uncached and the run exits 1. The count
travels through a hidden builtin, so a test's effect row is unchanged and user
code cannot report counts itself. The Warp cache tag moves to `warp-v7`
(entries carry the count). The prelude change re-pins the demo projects.
Evidence: `test/cli/explore.t`.

## 2026-11-23-first-draft-errors

The shapes agents most often write in a first Jacquard draft now either mean
what was intended or are refused with the expected form. A constructor's
positional fields may be declared in parentheses, `World(List Text, Bool)`:
the same declaration (and identity) as `World (List Text) Bool`, which before
could not be written at all when the first field was compound, because the
parser read its parentheses as a field list. The printer keeps the
space-separated form unless the first field prints in parentheses (or comments
inside the parentheses need them). Signatures print a one-element tuple type as
`(a,)`, the form the type grammar reads back (`(a)` only groups). New hints: a missing `resume` before
an operation clause's continuation, `resume(k, v)` in an expression, `p.0`
tuple projection, camelCase and snake_case names, reserved words named as such, and Python-style names (`not`, `len`, `int.eq?`) that suggest the
Jacquard function first. A constructor-pattern arity error names the
constructor in surface spelling and shows its declaration; an operation
without a mode is reported once instead of twice. Evidence:
`test/cli/agent-first-drafts.t`.

## 2026-11-23-name-collisions

`jacquard check` warns (W0302) when a declaration binds a store name that an
earlier declaration of the same source binds in another kind (a type and an
effect sharing a name excepted), for example an
effect operation `charge` after a type and constructor `Charge`. Jacquard
keeps the kinds apart, but a host that binds a program by name cannot:
jacquard-host's `prepare` refuses such programs late, saying only that a name
appears in several declaration groups. The warning names the latest such
declaration of each other kind, with its location. A name-binding host's rule
is broader than this warning, so the warning is a hint, not a guarantee; the
host should still bind by kind and name the clash itself. Evidence:
`test/cli/name-collisions.t`.

## 2026-11-24-agent-papercuts

More of the mistakes agents make on a first Jacquard draft are refused with
the form to use. `eq` applied to Text points to `text.eq?`; a dictionary
applied like a function (`int.eq(a, b)`) explains what a dictionary is and
names `eq`, `text.eq?` and `text.from-int`; `f(x) : Int = x` points to the
signature line; `->` without `{}` shows `(Int) ->{} Int`; `&&`, `!`, `!=` and
`==` name `bool.and`/`bool.and-then`, `bool.not`, `eq` and `text.eq?`. A
function, lambda or let-function parameter named like a constructor (`done`
beside `Done`) no longer raises W1201, since such a parameter binds by intent;
a lowercase pattern in a match arm, a `let` binder or an operation clause (whose
parameters are patterns) still does. `docs/SKILL.md`'s
first-draft list covers these, with a doc-tested example of the main correct
forms.
Evidence: `test/cli/agent-papercuts.t`.

## 2026-11-24-test-scaffold

`jacquard test --scaffold FILE.jac` prints an exploration-test skeleton for
the `multi` effects FILE declares (`docs/warp-testing.md`): a forwarding handler
per effect that answers each operation with `explore.branch` over the outcomes
its result type lists (`Bool`, `()`, or a non-opaque type FILE declares whose constructors
take no fields; any other result gets a TODO outcome list that prunes until it
is filled in), an `explore.all` helper, and a `Case` per single-effect entry
point with placeholder arguments and a TODO property. The output is formatted
and checked with FILE as `jacquard test` loads the two files before it is
printed; a file with no `multi` effect, one that defines a name the scaffold
would define or redefines a prelude name it relies on, or one that cannot be
loaded with its scaffold, is refused with E1017. No `Prop`
placeholders are generated: a `Case` per entry point carries the property.
Evidence: `test/cli/test-scaffold.t`.

## 2026-11-25-skill-split

The agent guide `docs/SKILL.md` is now a core page plus topic pages under
`docs/skill/`, so an agent can write, check, test and explore ordinary
effectful programs from the core page alone. The core keeps install, the
everyday commands and exit codes, the surface syntax with the first-draft
mistakes, effects and handlers with the world operations, the standard prelude
(the names every draft calls), the Warp entry point, the failure modes and the
recommended workflow; it shrinks from 56.8 KB to 39.4 KB. Reference material
moved verbatim to `commands.md`, `code-and-grammar.md`,
`capabilities-and-host.md`, `dist.md`, `warp.md`, `review-and-identity.md` and
`native-and-carriers.md`, listed in
order in `docs/skill/INDEX` and linked from a closing Topic Pages section. Every
moved example keeps its fence and fixture and is still doc-tested.
Evidence: the docs doctest.

## 2026-12-12-exploration-accounting

### Exploration counts say what they count

- `jacquard test` now prints `explored, capped` where it printed `explored, incomplete`, so the
  word matches the closing line and E0905. Scripts that match the old text need updating; the
  cache format is unchanged.
- A case that explores but makes no checks reports its count on the `WARN` line.
- When one command runs several suites on one evaluator (the test entries of a bundle), each
  suite reports and fails only for explorations capped while it ran. Before, every suite after
  a capped one repeated the failure.
- `docs/warp-testing.md` states what the count is, how sums and cached results read, and which
  side of a limit is `complete`.

## 2026-12-12-observable-branches-design

`docs/designs/observable-branches.md` (DES.7) specifies how two versions are compared
under one stateful, branching world model: an opt-in observation boundary at the
model, conditions named by choice identity `(site, occurrence)` instead of path
position, pairing by compatibility with an exact covered share, verdicts for agreeing,
differing, allowed, unmatched, excluded, failed and inconclusive pairs, limits and
capped trees, witness order and replay inputs. It changes no behavior.
Evidence: `test/cli/observable-branches.t` runs the design's six fixtures with what
ships (tree sizes, choice paths, values and operation traces) and shows that
`review run --wrap` reports agreement for a version that pays twice. Left for later:
the tracing, comparison, command and replay work the design lists in its last section.

## 2026-12-12-review-replay-export

### Replay and export from a saved behavior review report

- `jacquard review replay REPORT --case N` reruns one case of a saved report under both
  versions. The report is read strictly, and the files, names and policy given must make the
  report's request line for line, or the replay is refused (E1018) naming the line. The budget
  and sampling mode are read from the report. Exit 0 means both versions ran as the report
  records; for a witness, both observed runs equal the report's bytes.
- `jacquard review export REPORT --case N -o FILE` writes a hermetic Warp `Case` that pins the
  case to the new version's result, with the old result in a comment. Cases that were not
  reproduced, did not run to a result, differ only in observed operations, or whose result the
  policy hides are refused (E1019).
- `Behavior_review` exposes the strict report reader and the request comparison for reuse.

See `docs/behavior-review.md` §8.

## 2026-12-12-scaffold-identity

### `jacquard test --scaffold` chooses entry points by checked identity

`jacquard test --scaffold FILE.jac` now reads each function's checked type and effects instead
of the text of its printed signature.

- A FILE effect spelled like a prelude effect (`Check`) no longer makes functions that use the
  prelude one look explored.
- A name defined more than once gets one decision, for the definition the name is bound to.
- Files that were refused are now accepted: an operation whose result type FILE declares again
  later (its outcome list becomes a TODO when the constructor names were taken), and a function
  that performs an effect FILE declares again later (it gets a comment).
- Every effect that is not explored is named with its reason, in the scaffold or, when none can
  be explored, in the E1017 refusal.
- The scaffold's local names avoid FILE's constructors, so `V` or `Runs` no longer raise W1201;
  field accessors are not treated as entry points; a scaffold without a Case says so; a directory
  argument is refused with E1017 where it crashed.

## 2026-12-12-strict-scaffolds

### `jacquard test --strict` does not credit unfinished scaffolds

- The prelude gains `scaffold.todo-outcomes`, `scaffold.todo-property` and
  `scaffold.todo-argument`. `jacquard test --scaffold` writes them where it used to write a bare
  `[]`, `True` and default arguments, so a generated scaffold still loads and runs unchanged.
- A test whose definition reaches one of these markers is unfinished. An ordinary run adds a note
  naming the markers; `jacquard test --strict` reports the test `UNFINISHED` and exits 1.
- `--strict` also reports as unfinished a test that made no checks, an exploration that completed
  no execution (each exploration counted on its own), and a run in which no test was discovered
  or every test was skipped or refused.
- A `Prop` none of whose cases makes a check is now reported `WARN ... made no checks`, like a
  `Case`, instead of `PASS`. The Warp cache tag moves to `warp-v8`, so results cached by earlier
  builds are not reused.
- Detection walks stored definitions by identity: it does not read labels or comments, does not
  depend on which paths ran, survives reformatting, and treats cached results like fresh ones.
- The prelude identity changes (three new names), so project pins that include it are refreshed.

- A test that yields no case (an empty `Group`) is now reported `WARN <test>: made no checks`;
  before, it printed nothing.

See `docs/warp-testing.md`, "Unfinished scaffolds and `--strict`".

## 2026-12-12-test-report

### `jacquard test --report FILE` writes a versioned JSON report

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

## 2026-12-13-branch-replay

### Replay a branch-review witness and export it as a regression

- `jacquard review branches ... --replay REPORT --case N --witness OLD:NEW` reruns one witness
  of a saved `--report`: in each version, the one execution that makes the recorded choices in
  the recorded order. The files, names, scope and policy must make the recorded request (E1018
  names the differing line); budgets come from the report. Exit 0 when both traces and the
  verdict are reproduced, 1 when not (the first differing step or trace line is named), 3 when
  refused.
- Adding `--expect old|new -o FILE` writes a self-contained Warp `Case` that makes that side's
  recorded choices and pins the value that side returned. The side is always the reviewer's
  choice. Run on changed code, the Case fails with the first step at which the run leaves the
  recorded choices. Refusals are E1019 and write nothing.
- `demos/worlds/replay/along.jac` replays one failing path of an exploring test by hand; see
  "Replaying one failing path" in `docs/warp-testing.md`.
- `docs/behavior-review.md` §10.1 describes both. `review replay` and `review export` are
  unchanged.

## 2026-12-13-branch-review-engine

### Library: comparing two versions under one model, condition by condition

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

## 2026-12-13-commit-model

### Example: a reusable model of a commit whose reply can be lost

- New example `demos/worlds/commit/`: `model.jac` models `submit`, `status` and `undo` for a
  remote change that can be accepted, rejected, or time out before or after it is applied, with
  idempotency keys and a setting for services that do not de-duplicate.
- State is local to each explored execution. The README lists the model's assumptions and what
  it cannot do.
- Two unrelated callers (`clients.jac`) use the same model; `tests.jac` checks it against
  hand-enumerated trees, including the execution that ends with a retried change applied twice.
- Example only: no prelude or CLI change.

Evidence: `test/cli/commit-model.t`.

## 2026-12-13-exploration-traces

### `explore.traced` records what each explored execution asked its model

- New prelude functions `explore.traced(world, body)` and
  `explore.traced-up-to(limit, hidden, world, body)`. They explore like `explore.all` and return
  one `ExploredRun(ended, result, choices, trace)` per execution: how it ended (`RunReturned(value)`,
  `RunStopped`, `RunFailed(code)`, `RunExcluded`), what the world itself returned (where a model
  that threads state leaves its final state), its choices with their occurrence numbers, and
  the operations of the call under test that the model answered, in order, with the response
  each got.
- A runtime failure ends only the execution it happens in. A value that is not data is recorded
  as a marker; `HideArgument` and `HideResponse` keep a named field out of the result.
- Stopping at a limit (executions, 1,000 calls in one execution, 128 MiB of recorded data, weighed at 64 bytes per value node plus text and constructor names) is
  E0905, as for `explore.all`.
- New check E0839: the world of a traced exploration must handle the body's effects itself.
- New library module `Branch_trace`: the same exploration for tools, with capped trees that keep
  their finished executions, a pluggable chooser, and a deterministic `exploration-trace-v1`
  serialization under an observation policy.
- `explore.all`, `explore.up-to`, `explore.branch`, their path labels and every existing
  identity are unchanged. Prelude identity changes (new bindings only).

See `docs/warp-testing.md`, "Traces: what the model was asked", and
`test/cli/exploration-traces.t`.

## 2026-12-13-review-branches

### `jacquard review branches`: compare two versions under one model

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

## 2026-12-13-trace-queries

### `trace.*`: properties over the traces of an exploration

- New prelude functions that ask questions of the traces `explore.traced` returns:
  `trace.at-most`, `trace.each-preceded`, `trace.each-followed`, `trace.separated`,
  `trace.per-key` (one request key at a time), `trace.both`, `trace.all`, and
  `trace.first-failure` / `trace.check` over every execution. Patterns are `OpCalled`,
  `OpCalledWith`, `OpAnswered` and `OpUnanswered`.
- An answer is `TraceHolds`, `TraceFails(why)` or `TraceUnclear(why)`. A question that reads a
  field a hide rule withheld, or a field that is not data, is unclear and does not pass.
- A failing check names the first failing execution's path, the reason and the trace, built
  from what the trace holds: a withheld argument stays `<withheld>`.
- Readers and renderers for one event or trace: `trace.operation`, `trace.argument`,
  `trace.response`, `trace.matches`, `trace.key-of`, `trace.show`, `trace.show-event`,
  `trace.path`, `trace.events`; `trace.count`, `trace.keys` and `trace.for-key`, which are
  `None` when a field they need is not observable; and `trace.certain` with `trace.unclear`,
  the events that certainly match and the events that cannot be told.
- Prelude identity changes (new bindings only).

See `docs/warp-testing.md`, "Asking questions of a trace", and `test/cli/trace-queries.t`.

## 2026-12-14-cli-lookup

### `jacquard lookup`: signatures and runnable examples from the CLI

`jacquard lookup` answers "what is this name and how do I call it" from the prelude, without
reading the guide or dumping the prelude:

- `jacquard lookup NAME` prints a term's checked signature, an operation with its effect and
  mode, a constructor, or the declaration of a type or an effect. A PascalCase type,
  constructor or effect name is accepted as written. A name bound as more than one kind prints
  each binding.
- `jacquard lookup PREFIX.` lists the terms and operations under a prefix with their
  signatures (at most 40, then a count). A word that is not itself a name is read as a prefix.
- An unknown name exits 1 and prints the nearest names with their signatures: the names the
  unknown-name diagnostic (E0301) would offer, and the bare last part of a dotted name
  (`state.get` finds the operation `get`).
- `jacquard lookup --example` lists example topics; `jacquard lookup --example TOPIC` prints a
  complete file to save and run. The first topics are `explore` (test a function on every
  outcome of an effect) and `state` (a handler that keeps state, and `state.run`). The examples
  are the files under `examples/lookup/`, embedded in the binary at build time, and each one is
  run by the test suite. A name an example shows in use points at it.

The command reads only the prelude (`--prelude`, `$JACQUARD_PRELUDE` or `./prelude`); for the
signatures of your own file use `jacquard check FILE --print-sigs`.

Transcript: `test/cli/lookup.t`.

## 2026-12-14-compact-review-output

### Review output sized for review

Measured on the 144 change packets of the ReviewBench v1 corpus, the three review commands
(`check --print-sigs` as a before/after diff, `diff`, `check --manifest`) printed a mean of
16,596 characters per packet on the previous build, most of it the same lint warnings repeated
by each command, and about 2,800 with this change and `--quiet-lint` (about 2,600 with
`diff --compact` as well; largest packet 143,285 before, about 13,400 after).

- `jacquard diff FILE_A FILE_B` counts each file's surface lint warnings on one line of standard
  error instead of printing them; `--lint` prints them.
- A changed term whose inferred signature differs has an `inferred` line showing it before and
  after, so an effect an unannotated term gains through a callee is visible in the diff itself.
  When the two signatures print alike and name different effects, the line shows the effects'
  identities.
- `jacquard diff FILE_A FILE_B --compact` does not list a term that differs only in the identity
  of definitions it references, when each of those is the two files' own definition of one name
  and kind, with no second name for the same body, and the term's inferred signature is the
  same on both sides (effects compared by identity): a closing `re-hashed` line counts and
  names such terms. The default lists every changed definition. When either file does not
  check, nothing is collapsed and standard error says which file.
- `jacquard check --quiet-lint` counts lint warnings on one line of standard error; errors,
  signatures and the manifest verdict are printed as before.
- With `--diagnostic-format json-v1`, neither command prints a count line: the warnings are
  printed as diagnostics.
- Store/store comparison is unchanged. `--paths` lists every changed definition as before; for
  two source files it also counts the lint warnings.

Transcript: `test/cli/diff-compact.t`. See `docs/surface-syntax.md` and
`docs/effect-review.md`.

## 2026-12-14-guide-scaffold-testing

### Agent guide: scaffold and exploration testing, command coverage

- `docs/skill/warp.md` gains a worked exploration test: `jacquard test --scaffold` on a small
  source file, the generated test file and its `--strict` verdict, then a separate finished test
  file with a real property, a model that prunes, and a deliberately false property whose failure
  lists the offending paths. Both command blocks run under the documentation doctest
  (`mode=commands`, fixtures `skill-warp-scaffold` and `skill-warp-explore`), which compares
  their standard output with the recorded `.stdout` fixtures; the output shown in the page is a
  copy of those.
- `docs/SKILL.md` gives the type of `explore.branch` (`(Text, List a) ->{Explore} a`), the
  `List (a, List Text)` result of `explore.all` with its `site=index` paths, pruning, and how a
  test file sees the program's definitions (`jac test PROGRAM.jac TESTS.jac`, program first),
  and links the worked example.
- The guide shows a kind-tagged name, `` `op:ask`(...) ``, for an operation whose name is also a
  constructor's (W0301, then E0802), with a doctested example (`skill-kind-tag`); the compact
  grammar in `docs/skill/code-and-grammar.md` lists the escaped-name kinds.
- The guide names the `dist`, `eval` and `infer` root grants and where each is needed, notes
  that a function type in an effect operation's result also writes `->{}`, and lists
  `jac model eval|explain`, `jac test --scaffold|--strict|--report` and the `jac project fmt`,
  `hash`, `interface` and `bundle` subcommands in `docs/skill/commands.md`.
- The `skill/warp.md` topic hint now matches the page (posterior checks are in
  `docs/warp-testing.md` section 8), and the frontmatter and body describe the topic pages'
  location the same way (`skill/` beside `SKILL.md`, `docs/skill/` in the repository).
- `docs/README.md` lines are wrapped to 80 columns, and `docs/release/unreleased/SLICES.md` no
  longer states W1201 on parameters without DOC.5's later exemption of bare-name parameters.

Evidence: the docs doctest (`test/docs-doctest`).

## 2026-12-14-prelude-name-hints

### Sharper fixes for common prelude name and type mistakes

- E0301 (unknown name), where a value is expected: for a short list of idioms whose prelude
  function takes the same arguments (a bare `not`, `and`, `or`, the Int comparisons such as
  `int.lt`, `list.len`, `text.len`, `list.first`), the next step is that function: "Write
  `int.lt?`." When one name in scope is the unknown name with `?` or `!` added, the next step
  says so (`text.empty` gives "`text.empty?` is in scope: the `?` is part of its name"); the
  resolver does not know that name's type, so it does not say the name fits. Other likely names
  are listed first (another language's prefix such as `string.concat`, idioms with different
  arguments), then similar names, nearest first. A guessed name under a prefix that has nothing
  like it (`list.eq?`) lists the names with that last part under other prefixes.
- E0802 (a dictionary applied as a function): for the Int and Text dictionaries the advice names
  the function for that dictionary (`int.ord` gives the Int comparisons, `text.show` says a Text
  needs no rendering), and no longer suggests functions for other dictionaries.
- E0801: a dictionary passed in the wrong position of a function that takes a dictionary says
  to check the argument order.
- Parser hints: `a!=b` (read as the name `a!` and `=`), `==` at the start of an expression, and
  a signature with its definition on one line (`x : Int = 1`).
- W1201 on a `let` binder (including `let ... = try`) or inside a parameter pattern no longer
  advises writing the constructor there, where a constructor pattern is refused; it says to
  rename the binding or use `match`.

Transcript: `test/cli/prelude-name-hints.t`, which also checks the replacements its messages
offer.

## 2026-12-14-verification-walkthrough

### An executable end-to-end verification walkthrough

- `docs/skill/walkthrough.md` follows one small program, a thermostat control step, through the
  whole verification workflow: a generated test scaffold (`jacquard test --scaffold`, and
  `--strict` reporting it unfinished), a real argument and property with the hidden outcomes
  modeled by `explore.branch`, a property over the execution trace (`explore.traced`,
  `trace.each-followed`), the failing execution it finds, a review of the fix against the old
  version with the intended difference declared as an exception (`jacquard review branches`),
  an exported regression (`--replay ... -o regression.jac`), and what a capped exploration and
  a capped review report. It ends with the limits of the model.
- The commands of the page are run by the test suite, from an empty directory, in
  `test/cli/walkthrough.t`.
- `jacquard lookup --example trace` prints the finished trace test as one file; like the other
  example topics it is run by `test/cli/lookup.t`.
- The core guide's topic list and its Warp entry point link to the page; the command reference
  and `docs/README.md` mention it, and `docs/skill/INDEX` lists it.

## 2026-12-18-branch-calls

### Call arguments as witnesses and regressions

An observable argument change at a single matched call can establish an
effect difference even when the model would answer two different questions.
Repeated sites and hidden differences can still be ambiguous. Export pins
ordered operation names and rendered arguments when the full call sequence
is visible. This covers same-answer witnesses, including a missing call, and
rejects call drift in result regressions. See `test/cli/branch-replay.t`,
`test/cli/review-branches.t` and `test/test_branch_review.ml`.

## 2026-12-18-strict-partial-evidence

### `jacquard test --strict` refuses abandoned explorations and partial runs; report version 2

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

## 2026-12-18-strict-resumptions

### Crossed exploration boundaries

Strict mode also refuses credit when a user handler reuses a continuation
across an exploration boundary or a property driver draws a sample inside
one. The aggregate completion flag stays false for such a run. A single
resumption and handlers local to the exploration remain valid. The test
cache epoch is now `warp-v10`. See `test/cli/test-strict.t` for sampled,
exhaustive, reversed and cached runs.
