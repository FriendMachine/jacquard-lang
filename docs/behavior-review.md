# Behavior Review (RW.8): Comparing Two Checked Versions Over Declared Cases

- Status: implemented (`src/behavior_review.ml`, `jacquard review run`,
  `test/cli/review.t`). It makes the owner-approved design concrete: `docs/designs/behavioral-change-review.md`
  (DES.1) §4.1–§4.5, with the owner decisions of 2026-10-18: the report contract
  as designed, exact-conjunction grouping only, the `jacquard review` group,
  explicit named adapters, entry compatibility by **entry contract** (§3), and
  worlds as hermetic observable root handlers plus value domains (§2).
  Probability and cost (§4.4) are REV.1; `review replay`/`export` (§4.6) are
  REV.2.
- Deviations from DES.1, each recorded here: entry compatibility compares the
  entry contract instead of `interface diff` (that diff calls every changed
  term identity breaking, so it would refuse every behavior change; owner
  decision); the counts add `inconclusive` (OBS.1 comparisons can be
  inconclusive, which must never count as agreement); conditions may use
  declared derived fields (§7), as DES.1 §6 already does; a policy pinned to an
  interface is refused (§3); the root world is modeled by pure handler terms
  rather than `relate`'s dry twins, which still read the live filesystem,
  terminal and clock and keep RNG state across runs (§2).

## 1. The command

```console
jacquard review run --old OLD.jac --new NEW.jac --cases CASES.jac --entry NAME
    --domain NAME [--domain NAME]...  [--field NAME]...  [--adapter NAME]
    [--handle OP=NAME]... [--wrap NAME]  [--policy POLICY]
    [--fuel N] [--max-cases N] [--sample N --seed S] [--case K] [-o REPORT]
    [--prelude DIR]
```

Exit status follows `relate`: 0 when every declared case ran and agreed; 1 when
any case differs; 2 when nothing differs but some case failed, was
inconclusive, or was not run; 3 when the request is refused before any case
runs; 124 for command-line errors.

## 2. Versions, cases file, domains and worlds

**Assembly.** Each version is checked as one source: the version file's bytes, a
newline, then the cases file's bytes, in a fresh private scratch store
(`Frontend` preparation of a single source, as `jacquard test` assembles suites).
The cases file may name the version's types, constructors and terms. Every
binding the version declares, of any kind, must keep its identity once the
cases file is added (the cases file cannot rebind a version name), and the
cases file must not contain top-level expressions; either is E1010. The review
appends a generated driver whose own names start with the reserved prefix
`review-driver-` (neither file may declare such a name, E1010) and which refers
to every entry, domain, field, wrap, model, operation and prelude constructor
by identity (`#<hash>:term`, `:con`, `:op`), so no user declaration can shadow
or capture it. Nothing is installed in a user store.

**Entry.** `--entry NAME` names a term each version itself defines (the cases
file cannot supply it; only a new-version adapter may stand in, E1010), with n ≥ 1
parameters (D5 uncurried). `--domain NAME` is given exactly n times, in
parameter order: each names a term of type `List a_k` or
`Distribution a_k` (a prelude distribution value: `Bernoulli`, `Categorical`,
`UniformInt`), where `a_k` is the entry's k-th parameter type. DES.1's "world
values" (§6's availabilities) are simply further parameters with their own
domains; DES.1's input/world distinction is kept as declaration order only.

**Where named terms live.** Domains, fields, models (`--handle`) and wraps are
usually declared in the cases file, but each version resolves the name itself,
so a term the version declares is used as well; the request records each
version's identity. Domains must still be equal (E1013) and fields are
evaluated in the old version only. The cases file is checked with **both**
versions, so a new-version adapter declared there must also check together
with the old version.

**Domain values.** Each version evaluates its own domain terms in a
**preparation invocation**, separate from the run invocation, with its own fuel
allowance equal to `--fuel` and no root handler; a failure or fuel exhaustion
there is E1012 with its cause. A `List` contributes its elements
in order; duplicates are kept as distinct cases. A `Distribution` contributes
its support in declaration order (`Infer_dist.support`), equal values merged at
their first position with summed weight, zero-weight values dropped (a value's
weights are summed in entry order, unless the entry-order sum of all the
support's weights is not finite or exceeds half the largest float; then every
value's weights are summed in ascending order, so the merged weights do not
depend on the order of the entries); its
weights are recorded for REV.1. An empty domain, a non-finite or negative
weight, a uniform range above 10,000 values, or a value containing a secret,
closure, continuation, operation, task, channel, hash, code value or other
kind outside Int, Real, Text, constructors (including Bool and lists) and
tuples is E1012. The two versions' domains must be equal: element by element, data-v1
renderings (constructors qualified by identity) and weights of the merged
supports are byte-equal, and each domain value itself (a distribution value
included) renders equal. Otherwise E1013.
No value crosses from one store to the other: each version runs its own equal
values.

**Cases.** The cases are the product of the domains, the first parameter
outermost, each domain in its order (DES.1 §6: priority outer, availability
inner, so `Low × (Up, Down, Down)` is case 11). Cases are numbered from 0.
`--max-cases N` (default 10,000) is the run budget: cases from N on are
`unrun`. The product is never materialized (a case's values are decoded from
its number), but every case keeps a verdict, so a product above 1,000,000
cases is refused (E1012).

**Sampling.** `--sample N --seed S` (both or neither; 1 ≤ N ≤ `--max-cases`;
every domain a `Distribution`; otherwise E1015) draws N cases instead of
enumerating, and the exhaustive product cap does not apply. With
`Infer_dist.Rng`: `root = Rng.make S`; parameter k's stream is the result of the
(k+1)-th call of `Rng.split root` (streams taken in parameter order before any
draw); case i's value for parameter k is the (i+1)-th `Infer_dist.draw` from
stream k over domain k's merged, zero-dropped support in declaration order
(inverse CDF over the weights normalized by their sum; `UniformInt` is
materialized, so its 10,000-value bound applies). A domain whose total weight is
not finite and positive is E1012, before and after merging, in exhaustive
reviews too (the cause names the merge when only the merged support fails): whether the total
overflows is decided by the weights summed in ascending order, as for every
categorical draw (`Infer_dist.check_weights`), so it does not depend on the
order of the entries, and a draw whose entry-order total alone overflows uses
the ascending sum. Both versions draw from equal domains with the
same streams, so they draw equal values. Duplicate draws are kept as distinct
cases. The review status is `sampled`.

**Worlds.** A root world is a set of **modeled operations**: `--handle OP=NAME`
installs, at the root of each version, a handler for the operation each version
resolves the name `OP` to, which answers every call by applying the term
`NAME` to the call's arguments and resuming with its result. `NAME` must
have the operation's parameter and result types and an empty effect row (it is
pure, so a case cannot depend on another case's handler state). These
operations reach the root, so the policy records them and their arguments and
results are compared. No other root handler, no grant, and no live handler is
ever installed: any other operation that reaches the root fails the case.
`--wrap NAME` names a handler term `(() ->{e} r) ->{e'} r`; a case
then runs `wrap(fn () -> entry(x1, ..., xn))` as a closure application, and
the wrap must keep the entry's result type (E1012).
Operations a wrap handles never reach the root, so they are not observed (OBS.1
records root operations only). **Missing world configuration** is refused
(E1012) statically: the effect row of the case (the entry, or adapter, through
any wrap) may contain only effects every one of whose operations is
`--handle`d. Coverage is checked operation by operation, because a row names
effects, not individual operations. A wrap removes an effect from the row only
when it handles every one of the effect's operations (a partial handler keeps
its effect, `docs/tutorial.md`); a wrap that handles only some of them leaves
the effect in the row, so every one of its operations must then be
`--handle`d, including those the wrap answers itself.

**Adapter.** `--adapter NAME` names a new-version term (in NEW or the cases
file) whose entry contract equals the **old** entry's; the review then compares
the old entry against the adapter, and the adapter's identity joins the
request. This covers changed parameter order, arity or labels over unchanged
types. Domain values are still required equal in both versions, so a changed
*type* is refused (E1013) even with an adapter: mapping values between type
identities that exist in only one store is out of scope for RW.8.

## 3. Entry contract and refusals (exit 3)

The **entry contract** of a version is taken from its interface-v1 export of
the entry (or adapter) name: the checked signature text (every referenced
identity spelled as its hash, so names do not matter; its parameter list fixes
the arity) and the call labels, encoded as `positional` when the term has no
call-ABI companion and otherwise as its slots joined by `,`, each a label or `_`.
Its identity is `HASH_V0("jacquard-behavior-entry-v1" NUL signature NUL
labels)`. The two contracts must be byte-equal (E1011 otherwise, naming both
signatures). The signature is the checked, generalized scheme, so a version
whose entry ignores a parameter has a more general type than one that uses it;
declare the same signature (`assign : (Priority, Availability) ->{} Assignment`)
in both versions to compare them. Program identity (source and checked store), manifest identity
and entry-contract identity are reported separately.

| code | refusal |
|---|---|
| E1010 | a version plus cases file does not check, the cases file redeclares a version name or has top-level expressions, a named term is missing or not a term, or the prelude does not hold the standard pinned `List`, `Distribution`, `Cons`, `Nil`, `MkPair` or `Categorical` identities the driver uses |
| E1011 | the entry contracts differ (with no adapter), or the adapter's contract is not the old entry's |
| E1012 | a domain has the wrong type or count, is empty, has invalid weights or unsupported values, the product is too large, a world or wrap is missing or mistyped, an operation is `--handle`d twice, a field fails, or the case expression needs effects no installed world handles |
| E1013 | the two versions' domains are not equal |
| E1014 | the policy cannot apply to both versions (see below) |
| E1015 | `--sample`/`--seed` misuse, sampling a `List` domain, or a non-positive `--max-cases` or `--fuel` |

**Policy across two versions.** The policy (OBS.1, default policy if omitted)
is read once. Every operation it lists must be an operation of **both**
prepared versions (E1014). A policy pinned to an interface is refused (E1014):
a pin names one program's manifest, and two versions of a changed program never
share one (interface-v1 identity covers every exported identity). A malformed
policy is E1005 as for `relate`. An operation whose identity changed between
versions is two different operations: its events then differ, as they should.

## 4. Running and comparing

**Fuel allowances.** `--fuel N` is not one budget for the whole review. Each
of these invocations gets its own allowance of N: each version's preparation
(its domain, model and driver values, §2), the old version's field evaluation
(§7), and each version's run of all its cases (below). A host that budgets a
review should count up to five allowances of N, not one.

Each version runs all its cases in order inside one **run invocation** (the
modeled root handlers installed) with aggregate fuel `--fuel N` (default
10,000,000, `fuel-v1`): the two versions get N each. Each case is recorded by its
own recorder as a one-run observation transcript under the policy; the two
one-run transcripts are compared. Comparison checks a run's status and value
before its events, so a case whose result and effects both differ is kind
`decision`. A version's
run is `complete`, `failed code=C`, or `incomplete` (fuel spent mid-case); after
an incomplete run, that version's later cases are not started.

The **pair verdict** of a case:

| version runs | verdict |
|---|---|
| either incomplete or not started | `unrun` (both runs' states are kept) |
| both failed | `failed` |
| exactly one failed | `differ` kind `failure` |
| both complete, transcripts `Equal` | `agree` |
| both complete, `Divergent` at the run's value | `differ` kind `decision` |
| both complete, `Divergent` at an event | `differ` kind `effect` |
| both complete, `Inconclusive` | `inconclusive` |

`cases = agree + differ + inconclusive + failed + unrun` always holds.

**Review status** (DES.1 §4.3): `failed` when any case has a failed run in
either version, whatever its verdict (including an `unrun` pair whose other run
was incomplete); otherwise `sampled` for
a sampled review; otherwise `exhaustive-incomplete` when any case is `unrun`;
otherwise `exhaustive-complete`. The domain mode and every count are always
reported, so `failed` never hides that a review was sampled or incomplete, and
no rendering says "agree" without its scope ("on the 16 declared cases", "in
100 sampled cases"), nor while any case is inconclusive or unrun.

`--case K` runs only case K (both versions, full fuel N each). The request
records the selection (`select case=K`), so its identity differs from the full
review's, and every other declared case is `unrun`: the status is
`exhaustive-incomplete` (or `sampled`, whose scope names the one case run),
never a claim about the whole domain. Because fuel is
shared across a version's cases, a case run alone may complete where it was
`unrun` in the full review.

## 5. The request

```
jacquard-behavior-review-request format=1
core version=<v> prelude=<hex>
old source=<hex> entry=<hex> contract=<hex> interface=<hex>
new source=<hex> entry=<hex>|none contract=<hex> interface=<hex> adapter=none|<hex>
cases source=<hex>
domain index=0 kind=list|distribution old=<hex> new=<hex>
field index=0 name=<name> old=<hex> new=<hex>
handle op-old=<hex> op-new=<hex> term-old=<hex> term-new=<hex>
wrap none|<old hex>:<new hex>
policy <hex>
budget fuel-model=fuel-v1 fuel=<n> max-cases=<n>
select all|case=<k>
mode exhaustive|sampled count=<n> seed=<n>
```

Lines appear in this order; `domain`, `field` and `handle` lines are repeated
in declaration order. `entry`, `domain`, `field` and `wrap` are term identities in
each version's checked store; `source` is HASH_V0 of the exact file bytes. The
request identity is `HASH_V0("jacquard-behavior-review-request-v1" NUL bytes)`.
The new version's `entry` is its own `--entry` term (`none` if it has none);
with an adapter, `adapter` is the term actually compared and `contract` is the
adapter's.

## 6. The report

Every variable-length payload is framed as `<keyword> bytes=<n>` followed by a
newline, exactly n bytes, and a newline, so the format needs no escaping.

```
jacquard-behavior-review-report format=1
request bytes=<n>
<the request bytes>
status exhaustive-complete mode exhaustive
counts cases=16 agree=13 differ=3 inconclusive=0 failed=0 unrun=0
group index=0 kind=decision cases=3 first=11 condition=2
atom field=count-up value bytes=1
1
atom path=arg0 value bytes=<n>
Low#<hex>
witness case=11
arg index=0 bytes=<n>
<data-v1>
arg index=1 bytes=<n>
<data-v1>
old bytes=<n>
<observation-transcript bytes of this one run>
new bytes=<n>
<observation-transcript bytes of this one run>
case index=<k> verdict=<v> old=<state> new=<state>
claims declared-support-only
```

- Groups are ordered by kind (`decision`, `effect`, `failure`), then by first
  case. A group's condition is one of: `condition=<n>` with n atom lines;
  `condition=all` (there is no agreeing case to exclude: the condition is
  trivially true over the analyzed cases); `ungrouped` (no exact conjunction
  exists; the group lists its cases as `member case=<k>` lines).
- Witness runs are the per-run observation transcript bytes OBS.1 already
  produces under the policy, so only compared fields appear, with OBS.1's
  redaction and field limit.
- A `case` line is written for every case whose verdict is not `agree`, in case
  order, with each version's run state: `complete`, `failed:<code>`,
  `incomplete` (fuel spent mid-case) or `not-started`; consecutive `unrun`
  cases with the same states are compacted into one line
  `case index=<k> to=<m> verdict=unrun old=<state> new=<state>`. The lines are
  bounded by `--max-cases`.
- **Inputs and atoms are recorded in full data-v1.** They are values the
  reviewer declared in source, so the policy does not govern them; a domain
  value containing a secret or another unsupported kind is refused (E1012), so
  none can appear. They are never truncated, so a report names its cases
  exactly.
- The readable report (stdout) renders the same data in words, with each case's
  index and 1-based ordinal, the counts, the scope sentence, and the claim.
  It drops only each constructor's identity qualifier (`low#<hex>` reads
  `low`); Hash values, text literals and quoted code keep every byte.

## 7. Grouping (exact conjunctions)

- **Atoms of a case.** For each parameter k, the data-v1 tree of its value
  yields `path=head` atoms in preorder: the root path is `arg<k>`; a
  constructor's head is its identity and its fields are `.0`, `.1`, ... by
  position (labels only label the rendering); a tuple's items likewise; a list
  is its `Cons`/`Nil` constructors, so element j of a list sits at
  `.1` repeated j times then `.0`; a tuple's head is `tuple/<arity>`; Int, Real
  and Text leaves are literal heads (their data-v1 spelling). Each
  `--field NAME` (a pure term taking the entry's n arguments and
  returning a supported data value; its checked row must be empty, E1012) adds
  one atom `field=<name>` whose head is its whole data-v1 value. Fields are
  evaluated in the old version for every case that will run, before any case
  runs, in their own invocation with an allowance equal to `--fuel`, so they
  never spend run fuel; a field that fails or exhausts that allowance refuses
  the review (E1012) before anything runs: a declared field must be total over
  the cases to run. An atom is
  false for a case that lacks its path.
- **Analyzed cases** are the cases with a verdict other than `unrun`. Conditions
  are claims about them only; for an incomplete or sampled review the report's
  scope says so.
- **Parts.** Differing cases are partitioned by kind. For each part, the
  candidate condition is the set of atoms every case in it satisfies. If no
  `agree` case satisfies every candidate atom, atoms are dropped one at a time
  in canonical order (parameters by index, paths in preorder, then fields in
  declaration order), keeping each drop only if no `agree` case then satisfies
  the remainder; the result is the group's condition (`all` if empty).
  Otherwise the part is `ungrouped`. A condition may also hold for failed,
  inconclusive or other-kind differing cases; only agreeing cases are
  excluded. The algorithm is deterministic and every condition is an exact
  conjunction over declared fields.
- **Witness**: the first case of the group in case order.

## 8. Determinism and witness replay in RW.8

The same request (same file bytes, flags and toolchain) produces a
byte-identical report. RW.8's witness replay is `--case K`: it reproduces the
witness's two run transcripts (given enough fuel), and the cram checks that
they are byte-equal to the report's witness blocks.

### 8.1 Replay from a saved report

```
jacquard review replay REPORT --case N --old OLD --new NEW --cases CASES --entry NAME
    [--domain NAME]... [--field NAME]... [--adapter NAME] [--handle OP=NAME]... [--wrap NAME]
    [--policy FILE]
```

Replay reruns case N under both versions and prints the two executions, the
verdict beside the recorded one, and whether the case was reproduced.

- **The report is read strictly.** Exactly the bytes of §6 are accepted: every
  line in order, canonical numbers, case lines that add up to the counts, each
  witness a differing case, and nothing after the claims line. Anything else is
  E1018, and no report bytes are copied into the diagnostic.
- **The request must match.** A report names nothing by path or by name: its
  request (§5) pins each source, the entry, each domain, field, handler and
  wrap, the policy and the toolchain by identity. Replay takes the files and
  names again, builds the request for `select case=N`, and compares it with the
  report's request (with its `select` line set to the same case) line by line.
  Any difference is E1018, naming the line (`old`, `new`, `cases`, `policy`,
  `wrap`, ...) from the rebuilt request. Building the request checks each
  version and evaluates its domains, as §2 describes; no field and no case runs
  before the requests match. An edited source, another policy, a dropped field and another
  toolchain are all refused this way. A missing model is refused as in `review
  run` (E1012).
- **Budget and mode come from the report**, not from flags: replay has no
  `--fuel`, `--max-cases`, `--sample` or `--seed`.
- **Reproduced** means the verdict and both run states equal the report's, and,
  when case N is a group's witness, both one-run transcripts equal the report's
  witness blocks byte for byte. An agreeing case has no recorded transcripts,
  so only its verdict and states are checked. A case the report lists as
  `unrun` has nothing to reproduce and is refused (E1018).
- **Exit status**: 0 reproduced, 1 not reproduced, 3 refused (a file path that
  does not exist is a usage error, 124, as for every command). Replay needs
  nothing but the files: it runs offline.

### 8.2 Export

```
jacquard review export REPORT --case N -o FILE (the same version options as replay)
```

Export replays case N and, when it is reproduced, writes the source of one
hermetic Warp `Case` that calls the new version's entry (or adapter) with the
case's arguments, inside the `--wrap` handler if there is one, and checks that
the result matches the new version's recorded result as a pattern. Run it with
`jacquard test NEW CASES FILE`. For a case whose results differ it passes on the
new version and fails on the old one; an agreeing case passes on both and
guards behaviour the change kept. It is cached like any Warp test, so an edit
to anything it calls runs it again.

The old version's result is written in a comment, as the readable report shows
it: only what the policy recorded, with constructor identities dropped. Export refuses (E1019), and writes nothing, when:

- the case was not reproduced, or is `unrun`, `failed` or `inconclusive`, or
  fails in the new version: only a result that was observed is pinned;
- the case differs only in observed operations: a Case that pins its result
  would pass on both versions;
- the policy does not record the new result in full (results ignored, or the
  field limit reached): a value the policy hides never reaches an export;
- an argument or the result holds a Real, a Hash, quoted code or an unexposed
  value, which cannot be written as a pattern;
- the review used `--handle`: a hermetic Case cannot install root models;
- the generated Case does not check with the new version and the cases file,
  or a constructor in it no longer names the recorded identity.

## 9. Compatibility

No change to the kernel, `.jqd`, HASH_V0, stores, `relate`, observation
policies or transcripts, Warp lanes or cache keys. New: the `jacquard review`
command group, `behavior-review-request`/`-report` format 1, and E1010–E1015
(rows in `docs/errors.md`; E1008–E1009 stay unassigned in the relational range).
`review replay` and `review export` read report format 1 unchanged and add
E1018 and E1019.

## 10. Comparing under a model: `review branches`

`review run` compares what two versions return over declared inputs, with each modeled
operation answered one way. `review branches` compares them under a model that can answer in
more than one way: for every input case it explores both versions under the model
(`explore.traced`, `docs/warp-testing.md`) and compares them condition by condition, as
`docs/designs/observable-branches.md` specifies. `review run`, `review replay` and
`review export` are unchanged.

```sh
jacquard review branches --old OLD --new NEW --cases CASES --entry NAME --model NAME \
  [--domain NAME]... [--adapter NAME] \
  [--skip OP:POSITION]... [--correlate OP:POSITION]... \
  [--allow-insert SIDE:OP[@OUTCOME@OCCURRENCE@SITE]]... \
  [--allow-value OLD:NEW[@OUTCOME@OCCURRENCE@SITE]]... \
  [--policy POLICY] [--fuel UNITS] [--max-executions N] [--max-events N] \
  [--max-pairs N] [--max-cases N] [--sample N --seed S] [--report FILE]
```

**What the files hold.** Each version is checked together with the cases file, as in §2. The
model is a function of the entry call, `model(body)`, that handles every effect the entry
performs and chooses among outcomes with `explore.branch`; it may be declared in the versions
or in the cases file, and it must be the same term in both versions, since that is what makes
the two sides meet the same conditions. Each `--domain` names a non-empty `List` of data, one
per entry parameter in order; the input cases are their product, in the order of §4. An entry
with no parameters takes no domain and is one case. Each domain's elements must have the type
of its parameter. The cases file also declares any value an exception names. The review adds
generated terms whose names start with `branch-review-driver-`; neither a version nor the
cases file may declare a name with that prefix.

**Conditions and verdicts.** A condition is a pair of executions, one per version, in which
every choice both made (named by site and occurrence) took the same outcome. Each pair is
`agree`, `allowed`, `differ kind=decision|effect|failure`, `failed`, `excluded`,
`unmatched reason=ambiguous|excluded-one-side` or `inconclusive reason=conflict|unsupported`,
and carries its share of the case; the counts of a case always sum to its pairs. The two trees
need not have the same size.

A changed call argument is an effect witness before the model answers if the
shared choice site occurs once on each side, the same operation occupies
the same call position and both arguments are fully visible. This does not
assert that the model would answer different questions alike. Repeated
unkeyed sites can still be ambiguous. Name the key in the site to distinguish them.

**Scope.** These are part of the request and are printed first in the summary:

- `--skip OP:POSITION`: an argument that the same-question rule does not read.
- `--correlate OP:POSITION`: group the calls of `OP` by that argument; order is compared inside
  a group and ignored between groups.
- `--allow-insert SIDE:OP`: a declared exception. That side (`old` or `new`) may make extra
  calls of `OP`.
- `--allow-value OLD:NEW`: a declared exception. The result may change from the value of the
  term `OLD` to the value of the term `NEW`.
- An exception followed by `@OUTCOME@OCCURRENCE@SITE` applies only to pairs that took the
  outcome named by the term `OUTCOME` at that occurrence (counted from 1) of the choice site
  `SITE`. The site comes last and may itself contain `@`.

Exceptions are numbered from 0, every `--allow-insert` in order and then every
`--allow-value`, and each case reports how many pairs used each one. A pair that an exception
does not fully explain still differs.

**Budgets.** `--max-executions` (10,000) and `--max-events` (1,000) bound each tree,
`--max-pairs` (100,000) each case, and `--max-cases` (10,000) the product of the domains, which
is refused when larger. `--fuel` (10,000,000) is each version's budget for all of its cases
together: when it runs out, the tree being explored is capped, that case is `incomplete`, and
the cases after it are reported as not run. A capped tree keeps the executions it finished, so
a difference found among them stands; the case reports the share that was `covered` and what
is `unexplored` on each side. `--sample N --seed S` explores `N` sampled conditions per case in
place of all of them; the same seed gives the same sample.

**Summary and exit.** The summary names the scope, then for each case the two trees, the
conditions compared, the counts, the exceptions used and one witness per kind of finding (the
choices taken, how the execution ended, and the recorded calls of each side), then the status
(`failed` when an execution failed, otherwise `sampled`, `exhaustive-complete` or
`exhaustive-incomplete`) and a closing line with the counts. The exit is:

| exit | meaning |
|---|---|
| 0 | every case is complete (or sampled) and every pair is `agree`, `allowed` or `excluded` |
| 1 | a pair is `differ` |
| 2 | nothing differs, but a pair is `failed`, `unmatched` or `inconclusive`, or a case is incomplete or was not run |
| 3 | the request is refused; nothing is reported |

A refusal uses the codes of §3: a version that does not check with the cases file or declares
a reserved name (E1010),
entries whose contracts differ (E1011; `--adapter` names a term of the new version with the
old contract), an entry that does not check under the model with one argument per domain, a
model that differs between the versions or leaves an effect other than `explore` unhandled, a
domain that is empty or not a list of data (E1012), domains that differ between the versions
(E1013), and budgets or scope entries that are not valid (E1015).

**Report.** `--report FILE` also writes the canonical data, format `branch-review-v1`, and
follows `jacquard test --report`: the path is checked before anything runs (E1020 when it is a
source file of the review, a directory, in a directory that does not exist, or not a regular
file), a report an earlier run left there is removed first, and the file is written for exits
0, 1 and 2 and not for 3. The same request over the same sources gives the same bytes. The
report holds the identities of the sources, the entries and the model, the scope, and for each
case its request and request identity, status, covered share, both trees
(`exploration-trace-v1`), every pair with its share and verdict, the counts, the exception
uses and the witnesses by execution number; it ends with the fuel used, the status and the
exit. Each witness is followed, for the old and then the new execution, by the choices that
execution made in order (site, occurrence, outcome index) and by that one execution as a
trace of its own, under the same policy as the trees.

**What is written.** An argument, response or result that the observation policy excludes is
not written to the summary or the report. The comparison still reads arguments in full when it
decides whether two calls ask the model the same question, so a difference in a hidden argument
shows as `unmatched reason=ambiguous` without the argument. The input values, the choice sites
and outcomes, and the values an exception names are the reviewer's own and are written in
full, so keep protected data out of them.

### 10.1 Replaying a witness and keeping it as a regression

```
jacquard review branches (the files, names, scope and policy of the review)
    --replay REPORT --case N --witness OLD:NEW [--expect old|new -o FILE]
```

**Replay** reruns one witness of a saved report. `OLD:NEW` are the execution numbers of its
`witness` line. In each version it runs the one execution that makes the choices the report
records for that side, in the recorded order, and nothing else: no other outcome is tried.

- **The report must parse.** A file that is not in the form `--report` writes, a case or
  witness the report does not hold, and a case that was not run are E1018. Replay then relies
  on three parts of the report and rechecks them: the case's request, the witness's recorded
  choices and traces, and its verdict. The rest (counts, summaries, the other pairs and
  witnesses) is not recomputed, so an edit there is not noticed.
- **The request must match.** The command builds the request of case N from the files, names,
  scope and policy it is given and compares it with the recorded one line by line. Any
  difference is E1018, quoting the first line of the request the files make that differs (the
  `entry` or `model` identities, the case's input, the `policy`, a scope line), and nothing
  runs. An edited version, another model, another input for the case, another policy and
  another scope are refused this way. A case the report lists as not run has nothing to
  replay and is refused too.
- **Budgets and mode come from the report.** The values of `--fuel`, the `--max-*` flags and
  `--sample` are not used. Each replayed execution may use the report's whole fuel allowance.
- **Reproduced** means each version made the recorded choices and its trace equals the
  recorded one byte for byte, and the pair is judged as the report records. Otherwise the
  output names the first thing that differs: the choice (by its number among the recorded
  ones) where the run met something else or an outcome that is not offered, a run that ended
  before the recorded choices did, or the first line of the trace that differs.
- **Exit status**: 0 reproduced, 1 not reproduced, 3 refused. Replay needs only the files.

**Export** (`--expect SIDE -o FILE`) replays the witness and, when it is reproduced, writes the
source of one Warp `Case`. The Case carries its own small handler, which answers each choice of
the model with the recorded outcome of the `SIDE` execution, in order, and checks that the
outcome at the recorded position is still the recorded one; it calls the entry (or
adapter) with the case's arguments under the model and checks that the result matches what
that side returned. When the policy records every call and argument as full data,
the Case also checks the ordered operation names and rendered arguments. It
does not check responses, operation hashes or the final model state. The generated
header says what the Case checks. It replays a single execution. Run it with `jacquard test VERSION
CASES FILE`.

- **The reviewer names the side.** `--expect new` pins the new version's answer (the usual
  choice for an accepted change), `--expect old` the old one (for a change that is rejected).
  There is no default, and `-o` without `--expect` is refused, as is an `-o` name that does
  not end in `.jac` (the test command reads the syntax from the name): the tool never decides that a
  recorded result is the intended one.
- **On changed code** the Case passes while the entry meets the recorded choices and returns
  the pinned value. If a run meets a different choice, a choice the record does not have, an
  outcome that is no longer offered or is another value, or ends early, the Case fails and its message names the
  number of recorded choices made before that step and the reason. This is how it differs
  from replay: replay is strict about identity and refuses changed files; the exported Case
  is meant to be run on changed files and reports drift as a failure.
- Export refuses (E1019), and writes nothing, when the witness is not reproduced; the chosen
  side returned no value in that condition; both sides return the same value and the
  fully visible calls cannot distinguish them; the policy
  does not record results or does not record the value in full; an argument or the result
  holds a Real, a Hash, quoted code or a value that is not data; an outcome taken on the
  recorded path is such a value, or is one the policy does not record in full (the Case pins
  each outcome, so it must be able to write it); the Case does not pass on the version whose
  result it pins: before anything is written its computation is run there, and then `jacquard
  test VERSION CASES FILE` is run on the text itself under the name `-o` gives it, and the
  Case not passing in either is a refusal (that run also runs any tests VERSION and CASES
  hold; their results do not decide) (one
  execution of a Case may ask its model 1000 things, counting a choice the entry makes itself,
  and record 128 MiB; a review can record a longer execution; the first run has the report's
  fuel); the generated Case does not
  check with the new version and the cases file; or a constructor in it no longer names the
  recorded identity. An existing FILE is never replaced (E1301).
- The exported file contains the case's arguments, the choice sites, the outcomes taken and
  the pinned result.
  Arguments and responses of the model's operations are not written to it.

A failing path of an exploring test is replayed the same way by hand, with
`demos/worlds/replay/along.jac`; see `docs/warp-testing.md`.
