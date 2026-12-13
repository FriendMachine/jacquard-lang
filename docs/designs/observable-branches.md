# DES.7 Observable Branches And Matching Rules For Stateful Reviews

- Status: design contract for the follow-up work listed in §12. It implements nothing. The
  decisions in §11 are made here; nothing is left for a later choice.
- Date: 2026-12-12
- Base: `main` at `5c278f91`.
- Builds on: the typed observation boundary (`docs/observation-boundary.md`), observation
  policies (`docs/observation-policies.md`), behavior review (`docs/behavior-review.md`) and
  `explore.all` (`docs/warp-testing.md` §6).
- Evidence: `test/cli/observable-branches.t` runs every fixture in §9 with what ships today
  and pins each tree's size, choice paths, terminal values and operation traces. The pairings
  and verdicts in §9 are derived from those transcripts by hand.

## 1. Question

A reviewer wants to know whether two versions of a function behave the same **under the same
outside conditions**, when the outside world is a stateful, branching model: a payment may
succeed, be refused, or time out with or without having been applied. `explore.all` explores
every such condition for one version. `review run` compares two versions, but only over
declared input values and pure per-call world terms.

Comparing two explored trees is not a matter of lining up two lists. A fix that asks one more
question after a timeout has more executions than the code it replaces, in a different order,
with different call counts. This document fixes what is observed inside a model, how one
condition is named independently of either version's control flow, which pairs of executions
are compared, and what each pair's verdict is.

## 2. What ships, and the gap

| mechanism | what it gives | what it lacks here |
|---|---|---|
| `explore.all(thunk)` | every execution's value and a path of `site=index` labels | no record of the operations the model answered; all-or-nothing at its limit (E0905) |
| OBS.1 observation at the root | operation identities, selected arguments and results, redaction by exclusion | sees only operations that reach the evaluator root; an operation a `multi` handler answers never does |
| `review run --handle OP=NAME` | compared root operations under a policy | the term is pure and per-call: no state, no branching |
| `review run --wrap NAME` | any handler as the world | operations it answers are not observed (root-only), and it must keep the entry's result type, so it cannot branch |

The last row is a hole, not only a missing feature. In `observable-branches.t` a version that
calls `pay` twice is reviewed against one that calls it once, under a wrap that accepts every
payment, and the report says the versions agree: no `pay` event is in it.

## 3. Terms

- **Model**: one handler term that answers a set of effects for the program under review and
  may call `explore.branch(site, outcomes)` to choose among outcomes.
- **Modeled operation**: an operation of an effect the model handles.
- **Choice**: one call of `explore.branch`. Its **identity** is `(site, occurrence)`, where
  `occurrence` counts, from 1, the choices with that site text made so far in the execution.
  Today's path label `site=index` already lists a path's choices in this order.
- **Execution**: one root-to-leaf run of a version under the model. It has a path (its
  choices and the outcome index taken at each), a trace (§4) and a leaf (§6).
- **Terminal value**: the value the entry call returned in that execution, as the model's
  `return` clause receives it and before that clause changes it. What the model wraps around
  it (its own state, a log it keeps) is the model's bookkeeping and is not compared; what the
  program did to the world is in the trace.
- **World**: an answer for every choice identity that could ever be asked. A version's
  execution in a given world is unique: the program is deterministic apart from choices
  (§5 refuses anything else). A program that calls `explore.branch` itself makes choices like
  any other, outside any call.
- **Condition**: a set of worlds in which both versions take one particular execution each.
  Conditions are what a stateful review counts and reports.

## 4. The observation boundary

Observation is opt-in. A stateful review names one model, and the boundary is the edge
between the entry call and that model:

- **What is an event.** A modeled operation performed inside the entry call that reaches the
  model's handler produces one `call` event: the operation's identity, its arguments, and its
  **response**, which is the value the call's continuation is invoked with, whenever in the
  execution that happens. A model that threads state returns a function from its clause and
  invokes the continuation later; that is a response like any other. A call is **pending**
  from the moment it reaches the model until its continuation is invoked. If the execution
  ends normally with a call still pending, that call's response is `abandoned`, the entry call
  never returned, and the leaf is `stopped` (§6); a failure or an exclusion keeps its own leaf.
- **What is not an event.** An operation the program handles itself, inside the entry call,
  never reaches the boundary and is not observed: it is the program's internal structure.
  Operations the model performs to do its job (`explore.branch`, its own state) are not
  events; choices appear on the path instead. An operation the model forwards outward is
  recorded once, at the boundary, however many handlers it passes afterwards.
- **Order.** A trace is the sequence of events of one execution, in the order that execution
  performed them. Two executions that share a prefix of choices share that prefix of events;
  nothing an execution's sibling did appears in its trace.
- **Typed data.** Arguments, responses, terminal values and choice outcomes use the
  observation boundary's data projection and the data-v1 rendering of OBS.1 (integers, reals,
  text, tuples, constructors qualified by identity). A value containing a secret, closure,
  continuation, builtin, operation, task or channel is `unsupported kind=<kind>`: its bytes
  are never recorded and it never compares equal.
- **Policy and privacy.** The review's OBS.1 policy (format 1, unchanged) selects, per
  operation identity, which arguments and whether the response are compared. The `result`
  rule governs the response; the `output` rule does not apply. A field the policy excludes is
  dropped before anything is recorded, so it cannot reach a report, a diagnostic, a log or a
  cache. The policy's field byte limit applies to every recorded field. Choice sites and
  outcomes are part of the model, which the reviewer wrote, and are recorded in full; an
  outcome list must hold supported data only.
- **Identity.** Operations are named by operation identity, never by display name. The model
  is named by its term identity, and that identity must be **equal in both versions**
  (refused otherwise). Term identity covers everything the model refers to, so an equal
  identity means the same model code, the same modeled effects and the same outcome types in
  both versions. A version that changes the declaration of a modeled effect therefore cannot
  be reviewed this way yet (§11, decision 6).

The existing root observer, `run-transcript-v1`, `observation-transcript-v1` and
`exploration-log-v1` keep their bytes and meaning. The boundary above is a second, separate
place events are produced; it does not make inner operations root events.

## 5. Shared conditions

**Why identity, not position.** A path label says which outcome was taken at each choice the
version happened to make, in the order it made them. Two versions make different choices in
different orders. The only thing they share is the model, so a condition has to be named in
the model's terms: the choice identities of §3.

**Correlation is in the site.** A model that answers requests for several keys or resources
puts the key in the site text (`$"pay:{key}"`). Occurrence then counts attempts for that key:
`("pay:k1", 2)` is the second time the service is asked to pay for `k1`, in either version.

Three rules make choice identities mean the same thing in both trees:

1. **Same outcomes.** Wherever a choice identity appears, in either tree, its outcome list
   renders the same. Otherwise the choice is **conflicted**.
2. **Same question.** A choice belongs to the most recent call that is pending when it is
   made, or to no call when none is pending. In a pair of executions, a choice identity both
   made must belong to the same call in both: the same operation identity and the same
   arguments, or no call in both. The two sides **certainly differ** when one is a call and the
   other is no call, when the operation identities differ, or when some argument renders
   differently as OBS.1 judges it (supported data against different data, data against
   `unsupported`, or two different unsupported kinds); the pair is then **ambiguous**. When nothing certainly differs and some argument is
   the same unsupported kind in both, the pair is `inconclusive reason=unsupported`, whatever
   its leaves are. This check uses every
   argument in full, whatever the policy and its byte limit say: the arguments are compared in
   memory, an excluded one is still never recorded, and the report names only the choice
   identity and the operation, so an `ambiguous` verdict tells a reader that some argument
   differed and nothing more. Without this, a policy that hides an
   account key would also hide a version that charges the wrong account (§10). An argument
   that differs between versions by design (a request id) is declared in the request,
   `question operation=<identity> skip=<position>`, and every rendering of the result lists
   the skipped positions in its scope.
3. **Determinism.** After the model, the case may need no effect other than `explore`. A
   random draw, a clock or a schedule the model does not answer is refused before anything
   runs, as `review run` refuses missing world configuration today.

**Compatible executions.** An old execution and a new execution are compatible when every
choice identity both made has the same outcome index in both. A choice with an empty outcome
list ends its execution (`excluded`, §6), has no outcome index and takes no part in
compatibility: the excluded execution stands for every world that reaches it. Under rules 1
and 3 every world selects exactly one execution in each complete tree, so:

- every world belongs to exactly one compatible pair, and every compatible pair holds at
  least one world: the compatible pairs are the conditions;
- the relation is not a bijection. An execution of one version pairs with every execution of
  the other that asks about things it did not (a **split** in one direction is a **merge** in
  the other).

**Share.** Counting worlds equally, the share of a pair is the product of `1/n` over the
choices either execution made, `n` being the size of that choice's outcome list (an empty
list contributes a factor of 1). Shares are
exact fractions. Over two complete trees they sum to 1; the review checks this and reports
the sum as `covered`. A sum other than 1 over complete, unconflicted trees means a version is
not deterministic under the model, and the case is inconclusive. Two executions of one tree
with the same path (a model that resumes a continuation twice without `explore.branch`) are
the same failure, found directly: the case is `inconclusive reason=unidentified-branch` and
none of its pairs is judged, since such a call has no single response. Share is a count of
conditions, not a probability: probability-weighted review is separate work.

## 6. Leaves, pairs and verdicts

A leaf is one of:

| leaf | meaning |
|---|---|
| `returned` | the entry call returned: the execution has a terminal value |
| `stopped` | the execution ended with a call pending: the model never answered it. The leaf has no terminal value; its trace ends in the `abandoned` call |
| `failed code=C` | the execution ended in a runtime failure |
| `excluded` | the model reached a choice with an empty outcome list: it rules this situation out |

An execution that fails or is excluded while a call is pending is `failed` or `excluded`:
`stopped` is only an execution that ended normally without answering.

A tree is `complete`, or stopped by a limit (§7) and then lists only the executions it
finished.

**Comparing two traces.** By default the two event sequences must be equal element by
element: operation identity, compared arguments, compared response. A review may declare
`correlate operation=<identity> argument=<position>` for some operations. Events are then
grouped by the rendering of that argument (events of operations with no such line form one
further group), order is compared inside each group, and order between groups is ignored. As
in `review run`, the terminal value is compared before the events, so a pair whose value and
events both differ has kind `decision`. Two `stopped` leaves have no values to compare and are
judged on their traces alone; a `stopped` leaf and a `returned` leaf certainly differ in
value, and `allow value` does not apply to them. What the model's handler evaluates to is the
model's bookkeeping in every case (§3).

Fields are compared as OBS.1 compares them (`docs/observation-policies.md` §4): two fields
*certainly differ* when their recorded bytes differ, including two truncated fields whose kept
prefixes differ; a comparison is *undecided* when a field is `unsupported` or truncated and
nothing recorded tells the two apart.

**Declared exceptions.** A reviewer who expects a change declares it, and each declaration is
narrow:

```text
allow insert side=new|old operation=<identity>
allow value old=<data-v1> new=<data-v1>
```

Either may end with `when site=<text> occurrence=<n> outcome=<data-v1>`, which limits it to
pairs in which at least one execution made that choice and every execution that made it took
that outcome. `insert` removes that side's events of that
operation before traces are compared, and only when the traces certainly differ (not when
they agree, and not when a field that cannot be compared leaves them undecided): an exception
accounts for a difference and never creates one. `value` accepts exactly that change of terminal value.
A pair is `allowed` only when its exceptions account for every difference; a pair they
account for in part is `differ`, with the kind of the first difference left over (value
before events). The report lists every exception with the number of pairs
that used it, so an exception that no pair needed is visible.

**Pair verdict**, the first row that applies:

| pair | verdict |
|---|---|
| a conflicted choice in either execution | `inconclusive reason=conflict` |
| a shared choice belongs to a call on one side and to no call, or a certainly different call, on the other | `unmatched reason=ambiguous` |
| a shared choice's calls do not certainly differ, and an argument is `unsupported` | `inconclusive reason=unsupported` |
| both `excluded` | `excluded` |
| exactly one `excluded` | `unmatched reason=excluded-one-side` |
| both `failed` | `failed` |
| exactly one `failed` | `differ kind=failure` |
| values and traces equal with no exception applied, nothing undecided | `agree` |
| every certain difference is covered by declared exceptions, nothing undecided | `allowed` |
| values certainly differ, beyond the exceptions | `differ kind=decision` |
| traces certainly differ, beyond the exceptions | `differ kind=effect` |
| otherwise: nothing certainly differs beyond the exceptions, and a comparison is undecided | `inconclusive reason=unsupported` |

`pairs = agree + allowed + differ + failed + excluded + unmatched + inconclusive` always
holds, and each tree's executions are counted separately, by leaf kind. No row counts toward
agreement except `agree`.

## 7. Limits, completeness and status

- **Limits.** Per tree: executions (default 10,000, the `explore.all` default) and events per
  execution (default 1,000). Per case: pairs (default 100,000). Per version: fuel, as in
  `review run`. Per field: the policy's byte limit.
- **A limit never fails silently and never returns a wrong list.** A tree that reaches its
  execution limit with work left, runs out of fuel, or meets an execution with more events
  than the event limit is `capped` there and keeps the executions it finished before that, in
  traversal order. At the pair limit the first pairs in the order of §8 are kept. A tree whose search ends exactly at the limit is
  `complete`. (`explore.all` itself keeps today's contract: E0905 and no partial list.)
- **Pairs of a capped tree are real.** Each finished execution is a real execution, so a
  `differ` found among them stands. What cannot be said is that nothing else differs: the
  `covered` sum is below 1, and the uncovered remainder is reported per side as `unexplored`.
- **Case status.** `complete` when both trees are complete and `covered` is 1; `incomplete`
  when a tree is capped or the pair limit was reached; `inconclusive` when shares do not sum
  to 1 over complete trees or a tree has an unidentified branch; `sampled` when conditions
  were sampled. When several apply, the first of `incomplete`, `inconclusive`, `sampled`
  wins, so a `covered` sum below 1 is `inconclusive` only when no limit explains it. At the
  pair limit the remainder is reported as `unexplored side=pairs`. A case with a conflicted choice is `inconclusive` and reports no `covered` sum, since
  the conflicted choice has no one outcome count. Cases after a version's fuel runs out are counted `unrun`, as in `review run`.
- **Review status and exit** follow `review run`: status `failed` when any execution failed,
  otherwise `sampled`, `exhaustive-incomplete` or `exhaustive-complete`; exit 0 only when
  every case is complete (or sampled, under the rule `review run` applies to a sampled domain)
  and every pair is `agree`, `allowed` or `excluded`; 1 when any pair is `differ`; 2 when
  nothing differs but a case is incomplete or inconclusive, or a pair is `failed`, `unmatched`
  or `inconclusive`; 3 when the request is refused before anything runs. No
  rendering says the versions agree without its scope, nor while anything is unexplored,
  unmatched or inconclusive.
- **Sampling.** Inputs may be sampled as in `review run`. Conditions may be sampled too: a
  sampled world answers choice `(site, occurrence)` from a stream seeded by the review seed
  and that identity, so both versions meet the same world whatever order they ask in. Each
  sampled world yields exactly one pair, and the status is `sampled`.

## 8. Witnesses and replay

- **Order.** Executions are numbered from 0 in each tree's traversal order (depth first, outcomes in
  list order). Pairs are ordered by old execution number, then new. Differing pairs are
  grouped by kind; a group's witness is its first pair. The same request gives the same
  report bytes.
- **A witness records** the input case number, and for each side: the choices in order as
  `(site, occurrence, outcome index, outcome data-v1)`, the leaf, and the trace under the
  policy.
- **Replay** re-runs one side with a scripted chooser that answers each choice from the
  recorded list. It refuses, naming the first step that does not fit, when a choice is asked
  that the record lacks, when a recorded outcome list no longer renders the same, or when
  recorded choices are left over. It never searches for a nearby execution.

## 9. Fixtures

All fixtures use one effect: `pay(key)` returns `Accepted`, `Rejected` or `Timeout`, and
`lookup(key)` returns `Applied` or `NotApplied`. The **eager** model chooses a payment's
hidden outcome when `pay` is called, at site `pay:<key>`, among `Done`, `Refused`,
`LostBefore` (timeout, not applied) and `LostAfter` (timeout, applied); `lookup` reads its
state. Every fixture uses a policy that compares all arguments and the response
(`arguments=all result=compare`), and the transcript in `test/cli/observable-branches.t`
prints each tree named below except the old tree of F, which is the old tree of A on another
key. The **lazy** model chooses the reply at `pay:<key>` and decides at `settled:<key>`,
the first time `lookup` asks about a timed-out payment. The old version returns `"unknown"`
on a timeout. The new version calls `lookup` and returns `"paid"` or `"declined"`.

**A. Identical programs** (old against itself, eager model). 4 executions each, 4 pairs, each
with share 1/4: 4 `agree`. `covered` 1.

**A′. A check after a timeout** (old against new, eager model). 4 executions each, 4 pairs.

| condition `pay:k1#1` | old value, trace | new value, trace | verdict |
|---|---|---|---|
| `Done` | paid; pay=Accepted | paid; pay=Accepted | `agree` |
| `Refused` | declined; pay=Rejected | declined; pay=Rejected | `agree` |
| `LostBefore` | unknown; pay=Timeout | declined; pay=Timeout, lookup=NotApplied | `differ kind=decision` |
| `LostAfter` | unknown; pay=Timeout | paid; pay=Timeout, lookup=Applied | `differ kind=decision` |

With `allow insert side=new operation=<lookup>`, `allow value old="unknown" new="declined"`
and `allow value old="unknown" new="paid"`, the last two pairs are `allowed`: 2 `agree`, 2
`allowed`, exit 0.

**B. The same versions under the lazy model: a split.** Old has 3 executions, new has 4.

| old execution (share) | new execution (share) | pair share | verdict |
|---|---|---|---|
| `pay:k1#1=Accepted` (1/3) | the same (1/3) | 1/3 | `agree` |
| `pay:k1#1=Rejected` (1/3) | the same (1/3) | 1/3 | `agree` |
| `pay:k1#1=Timeout` (1/3) | `Timeout`, `settled:k1#1=Applied` (1/6) | 1/6 | `differ kind=decision` |
| `pay:k1#1=Timeout` (1/3) | `Timeout`, `settled:k1#1=NotApplied` (1/6) | 1/6 | `differ kind=decision` |

4 pairs from 3 and 4 executions; `covered` 1/3 + 1/3 + 1/6 + 1/6 = 1. The old timeout
execution stands for both answers to a question it never asked.

**C. An unrelated edit.** A version that makes the same fix and also returns `"paid"` for a
rejected payment, against old, eager model, with the exceptions of A′: `Done` agrees, the two
timeout pairs are `allowed`, and `Refused` is `differ kind=decision` (declined against paid).
1 `agree`, 2 `allowed`, 1 `differ`, exit 1. The exceptions did not hide it.

**D. Ambiguous matching.** `both(a, b)` charges two keys; the new version charges `b` first.
With a model whose site is just `pay`, both trees have 16 executions with the same 16 label
sequences, and the 16 compatible pairs are all `unmatched reason=ambiguous`: choice `pay#1`
answers `pay("a")` in the old version and `pay("b")` in the new. 0 `agree`. With the key in
the site, the 16 pairs are the 16 assignments of an outcome to each key, every terminal value
is equal, and the traces differ only in the order of the two calls: 16 `differ kind=effect`
under the default order, 16 `agree` with `correlate operation=<pay> argument=0`.

The same-question rule reads the key even when the policy hides it. Take the unkeyed model, a
policy that excludes argument 0 of `pay`, and a new version that charges `b` first and then
labels each result with the other key. Its values and its recorded traces equal the old
version's under every label sequence, and the two disagree in the world where `a` is refused
and `b` is paid. The 16 pairs are `unmatched reason=ambiguous`, as above, because the rule
compared the keys in memory; had it skipped excluded arguments the report would read 16
`agree`.

**E. Retries, repeated calls and a cap.** A version that retries a timed-out payment once,
against old, eager model. Old has 4 executions and the retrying version 10.

| old execution | retrying executions it pairs with | verdicts |
|---|---|---|
| `Done` | `pay:k1#1=Done` | `agree` |
| `Refused` | `pay:k1#1=Refused` | `agree` |
| `LostBefore` | `#1=LostBefore` then `#2=` each of 4 | paid and declined: `differ kind=decision`; the two unknown: `differ kind=effect` (a second `pay`) |
| `LostAfter` | `#1=LostAfter` then `#2=` each of 4 | the same four verdicts |

10 pairs: 2 `agree`, 4 `differ kind=decision`, 4 `differ kind=effect`; `covered`
1/4 + 1/4 + 8 × 1/16 = 1. With an execution limit of 8 on the retrying tree, it is `capped`
after its first 8 executions: 8 pairs (2 `agree`, 4 `differ kind=decision`, 2
`differ kind=effect`), `covered` 7/8, 1/8 `unexplored side=new`, case `incomplete`, exit 1
because differences were found. Today the capped `explore.up-to(8, ...)` returns nothing.

**F. An early exit.** A version that returns `"invalid"` for an empty key without calling
`pay`, against old, on the input `""`: the new tree has 1 execution with no choices, which is
compatible with all 4 old executions. 4 pairs of share 1/4, all `differ kind=decision`: a
merge.

## 10. Why two simpler rules are unsound

**Zipping by index.** Pairing the i-th old execution with the i-th new one assumes both
versions ask the same questions in the same order. In D with keyed sites the old version's
execution 1 is `a=Done, b=Refused` and the new version's execution 1 is `b=Done, a=Refused`.
Zipping compares `"a:paid b:declined"` with `"a:declined b:paid"` and reports a difference in
10 of 16 positions between two versions that return the same value in all 16 conditions. In
B the trees have 3 and 4 executions, so zipping has nothing to compare the new version's
fourth execution with, and a reordered outcome list would silently misalign the rest.

**Comparing only the paths both trees have.** Keeping the executions whose label sequences
appear in both trees drops exactly the executions a change affects. In B the common sequences
are `pay:k1=0` and `pay:k1=1`; both agree, and the comparison would report agreement while
every timeout, the whole of the change, was left out. In D with the unkeyed model all 16
sequences are common and each names a different condition in each version, so the comparison
is of unrelated executions.

## 11. Decisions

1. **A condition is named by choice identity `(site, occurrence)`, and correlation lives in
   the site text.** Rejected: a separate key argument on a new branching operation. The site
   already carries text, existing models and path labels keep working, and the same-question
   rule catches a site that fails to separate requests.
2. **Pairing is the compatibility relation, with per-pair share.** Rejected: enumerating all
   worlds up front (the product over every possible choice is far larger than either tree and
   mostly unreachable) and one-to-one matching heuristics (no principled answer when one
   version asks more).
3. **Ambiguity is detected, not declared.** A shared choice that answers different calls is
   `unmatched`, never `agree` or `differ`, and the detection reads arguments the policy
   excludes without recording them. Rejected: checking only policy-compared arguments, which
   lets the usual privacy setting switch the rule off. Rejected: trusting occurrence order alone, which
   reports agreement for a version that attributes results to the wrong request.
4. **The boundary is the model, and observation there is opt-in.** Rejected: making inner
   operations root events (it would change what every existing transcript means) and asking
   models to record by hand (every InterleaveBench session did, each differently).
5. **OBS.1 policy format 1 is reused unchanged.** Order correlation and exceptions belong to
   the review request, not the policy, so no policy identity changes.
6. **The model's identity must be equal in both versions** in the first release. Mapping a
   model across a changed effect declaration needs an adapter contract and is left out.
7. **The terminal value is the entry call's, not the model's.** Rejected: comparing what the
   model's handler returns, which would make the model's own log order a difference between
   versions that return the same value (D).
8. **Exceptions are exact and counted.** No wildcard values, no "ignore this operation's
   arguments": a change the reviewer cannot state exactly is reported as a difference.
9. **A capped tree keeps its finished executions for review, while `explore.all` keeps
   E0905.** A test must never pass on a partial list; a review can report a difference it
   found and say what it did not cover.

## 12. What follows, and what does not change

| follow-up | takes from this document |
|---|---|
| TRACE.2 structured traces in exploration | §4 events and data, §6 leaves, §7 limits and capped trees, the transcripts of §9 |
| TRACE.3 trace queries | §4 event fields; correlation by argument as in §6 |
| WORLD.1 stateful commit model | the eager and lazy models of §9 as the two shapes to support; rule 1 |
| REV.4 comparison engine | §5, §6, §7, with every table in §9 as expected output |
| REV.5 command and report | §7 status and exit, §8 ordering; a new report kind, not a change to report format 1 |
| REV.6 replay and export | §8 replay inputs and refusals |

Unchanged: the kernel and `.jqd`, `HASH_V0`, `explore.all`, `explore.up-to`, `explore.branch`
and their path labels, `review run` and its request and report format 1, observation policy
format 1, `run-transcript-v1`, `observation-transcript-v1`, `exploration-log-v1`, Warp lanes
and cache keys.
