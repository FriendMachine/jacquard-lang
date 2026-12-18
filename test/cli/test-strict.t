Strict verification does not credit an unfinished exploration scaffold (TEST.9).

  $ export JACQUARD_PRELUDE=../../prelude
  $ cat > coin.jac <<'EOF'
  > multi effect Coin where {
  >   flip : () -> Bool
  >   count : () -> Int
  > }
  > twice(n) = if flip() then n else count()
  > EOF

The scaffold marks what it leaves open with three prelude functions: the outcomes of
an operation whose result type cannot be listed, the property, and each default
argument. It still runs as generated, and an ordinary run says what to replace.

  $ jacquard test --scaffold coin.jac > coin-explore-test.jac; echo "exit:$?"
  exit:0
  $ grep -c "scaffold.todo-" coin-explore-test.jac
  4
  $ jacquard test --cache-dir cache coin.jac coin-explore-test.jac; echo "exit:$?"
  PASS twice-explored/twice on every outcome (TODO: state the property) (1 check, 1 execution explored, complete)
    note: unfinished scaffold: replace scaffold.todo-outcomes with the operation's outcomes, scaffold.todo-property with the property every run must satisfy, scaffold.todo-argument with an argument you chose; `jacquard test --strict` fails this test
  1 passed, 0 failed, 0 skipped, 0 refused
  cache: 0 hit, 1 ran
  exit:0

`--strict` reports the same test UNFINISHED and exits 1. The verdict comes from the
test's definition, so a cached result is not credited either.

  $ jacquard test --strict --cache-dir cache coin.jac coin-explore-test.jac; echo "exit:$?"
  UNFINISHED twice-explored/twice on every outcome (TODO: state the property): it still uses scaffold.todo-outcomes, scaffold.todo-property, scaffold.todo-argument [cached]
  0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  cache: 1 hit, 0 ran
  exit:1

Reformatting changes nothing: the markers are found by identity, not by text.

  $ jacquard fmt coin-explore-test.jac > formatted-test.jac; echo "exit:$?"
  exit:0
  $ jacquard test --strict --no-cache coin.jac formatted-test.jac > formatted.out; echo "exit:$?"
  exit:1
  $ sed -n 1p formatted.out
  UNFINISHED twice-explored/twice on every outcome (TODO: state the property): it still uses scaffold.todo-outcomes, scaffold.todo-property, scaffold.todo-argument

One marker left is enough, even on a path the test never runs: here `count` is
never performed, because the finished case only explores `flip() = True`.

  $ cat > one-left.jac <<'EOF'
  > count-outcomes() = scaffold.todo-outcomes()
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [True]))
  >   | count() resume k -> k(explore.branch("count", count-outcomes()))
  > }
  > twice-explored : Test
  > twice-explored = Case("twice returns its argument when the coin is heads", fn () -> {
  >   let runs = explore.all(fn () -> coin-world(fn () -> twice(4)))
  >   check.true(list.all?(runs, fn (run) -> match run { | (value, _) -> eq(value, 4) }), "four")
  > })
  > EOF
  $ jacquard test --no-cache coin.jac one-left.jac > one-left.out; echo "exit:$?"
  exit:0
  $ sed -n 1,2p one-left.out
  PASS twice-explored/twice returns its argument when the coin is heads (1 check, 1 execution explored, complete)
    note: unfinished scaffold: replace scaffold.todo-outcomes with the operation's outcomes; `jacquard test --strict` fails this test
  $ jacquard test --strict --no-cache coin.jac one-left.jac; echo "exit:$?"
  UNFINISHED twice-explored/twice returns its argument when the coin is heads: it still uses scaffold.todo-outcomes
  0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  exit:1

A finished test passes strictly. Its `0`, `False` and empty list are its author's
values: only the markers are placeholders. The first case prunes on purpose (tails is
ruled out) and still completes an execution.

  $ cat > finished.jac <<'EOF'
  > coin-world(heads-only, body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", if heads-only then [True] else [False, True]))
  >   | count() resume k -> k(explore.branch("count", [0, 1]))
  > }
  > pruned : Test
  > pruned = Case("heads returns the argument", fn () -> {
  >   let runs = explore.all(fn () -> coin-world(True, fn () -> twice(0)))
  >   check.true(list.all?(runs, fn (run) -> match run { | (value, _) -> eq(value, 0) }), "zero")
  > })
  > small : Test
  > small = Case("twice stays below two", fn () -> {
  >   let runs = explore.all(fn () -> coin-world(False, fn () -> twice(0)))
  >   check.true(list.all?(runs, fn (run) -> match run { | (value, _) -> lt(value, 2) }), "small")
  > })
  > EOF
  $ jacquard test --strict --no-cache coin.jac finished.jac; echo "exit:$?"
  PASS pruned/heads returns the argument (1 check, 1 execution explored, complete)
  PASS small/twice stays below two (1 check, 3 executions explored, complete)
  2 passed, 0 failed, 0 skipped, 0 refused, 0 unfinished
  exit:0

Definitions are stored by content, so the markers carry bodies no one writes by
accident: hand-written helpers that behave like them are ordinary code. A finished
test beside an unfinished one is judged on its own. In `early`, only the default
argument is left: `twice` returns before `count` is ever performed.

  $ cat > hand.jac <<'EOF'
  > none() = []
  > keep(x) = x
  > always(run) = True
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [True]))
  >   | count() resume k -> k(explore.branch("count", none()))
  > }
  > hand : Test
  > hand = Case("hand-written helpers", fn () -> {
  >   let runs = explore.all(fn () -> coin-world(fn () -> twice(keep(4))))
  >   check.true(list.all?(runs, fn (run) -> always(run)), "holds")
  > })
  > early : Test
  > early = Case("default argument left", fn () -> {
  >   let runs = explore.all(fn () -> coin-world(fn () -> twice(scaffold.todo-argument(0))))
  >   check.true(list.all?(runs, fn (run) -> match run { | (value, _) -> eq(value, 0) }), "zero")
  > })
  > EOF
  $ jacquard test --strict --no-cache coin.jac hand.jac; echo "exit:$?"
  UNFINISHED early/default argument left: it still uses scaffold.todo-argument
  PASS hand/hand-written helpers (1 check, 1 execution explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  exit:1

Definitions written next to each other, with nothing between them, are still judged
one by one: only the test that reaches the marker is unfinished.

  $ cat > adjacent.jac <<'EOF'
  > good-helper() = [True]
  > bad-helper() = scaffold.todo-outcomes()
  > fine = Case("finished beside a marker helper", fn () -> {
  >   check.true(list.all?(good-helper(), fn (x) -> x), "all")
  > })
  > open = Case("unfinished", fn () -> {
  >   check.true(list.all?(bad-helper(), fn (x) -> x), "all")
  > })
  > EOF
  $ jacquard test --strict --no-cache adjacent.jac; echo "exit:$?"
  PASS fine/finished beside a marker helper (1 check)
  UNFINISHED open/unfinished: it still uses scaffold.todo-outcomes
  1 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  exit:1

The replaced property does its job: a version with a bug fails it.

  $ sed 's/then n else/then int.add(n, 7) else/' coin.jac > bug.jac
  $ jacquard test --strict --no-cache bug.jac finished.jac > bug.out; echo "exit:$?"
  exit:1
  $ grep -c "^FAIL" bug.out
  2

An exploration that completes no execution, a test that makes no checks and a run
that finds no test are not credited either. Without `--strict` the first two pass.

  $ cat > empty.jac <<'EOF'
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", []))
  >   | count() resume k -> k(explore.branch("count", []))
  > }
  > nothing-explored : Test
  > nothing-explored = Case("every run is small", fn () -> {
  >   let runs = explore.all(fn () -> coin-world(fn () -> twice(0)))
  >   check.true(list.all?(runs, fn (run) -> match run { | (value, _) -> lt(value, 2) }), "small")
  > })
  > no-checks : Test
  > no-checks = Case("looks only", fn () -> {
  >   let ignored = twice
  >   ()
  > })
  > EOF
  $ jacquard test --no-cache coin.jac empty.jac; echo "exit:$?"
  WARN no-checks/looks only: made no checks
  PASS nothing-explored/every run is small (1 check, 0 executions explored, complete)
  2 passed, 0 failed, 0 skipped, 0 refused
  exit:0
  $ jacquard test --strict --no-cache coin.jac empty.jac; echo "exit:$?"
  UNFINISHED no-checks/looks only: it made no checks
  UNFINISHED nothing-explored/every run is small: its exploration completed no execution
  0 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  exit:1

Results cached by an ordinary run are not credited by a later strict run.

  $ jacquard test --cache-dir empty-cache coin.jac empty.jac > warm.out; echo "exit:$?"
  exit:0
  $ jacquard test --strict --cache-dir empty-cache coin.jac empty.jac; echo "exit:$?"
  UNFINISHED no-checks/looks only: it made no checks [cached]
  UNFINISHED nothing-explored/every run is small: its exploration completed no execution [cached]
  0 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  cache: 2 hit, 0 ran
  exit:1

A file with no function the scaffold can explore yields no test, and so no credit.

  $ cat > holder.jac <<'EOF'
  > multi effect Coin where {
  >   flip : () -> Bool
  > }
  > type Holder = | Holder(action: () ->{Coin} Bool)
  > EOF
  $ jacquard test --scaffold holder.jac > holder-explore-test.jac; echo "exit:$?"
  exit:0
  $ jacquard test --no-cache holder.jac holder-explore-test.jac; echo "exit:$?"
  0 passed, 0 failed, 0 skipped, 0 refused
  exit:0
  $ jacquard test --strict --no-cache holder.jac holder-explore-test.jac; echo "exit:$?"
  0 passed, 0 failed, 0 skipped, 0 refused, 0 unfinished
  UNFINISHED no test was discovered
  exit:1

A property is held to the same rules: one none of whose cases makes a check has made
no checks (an ordinary run now says so too), and so has one that ran no case. An
exploration that completes nothing is counted on its own, so another exploration in
the same test does not hide it.

  $ cat > gaps.jac <<'EOF'
  > unchecked = Prop("no check", fn () ->
  >   prop.for(fn () -> sample(UniformInt(0, 3)), fn (x) -> ()))
  > checked = Prop("small", fn () ->
  >   prop.for(fn () -> sample(UniformInt(0, 3)), fn (x) -> check.true(lt(x, 4), "small")))
  > hidden = Case("one empty exploration beside a full one", fn () -> {
  >   let runs = explore.all(fn () -> explore.branch("s", []))
  >   let other = explore.all(fn () -> 1)
  >   check.true(list.all?(runs, fn (r) -> False), "vacuous")
  > })
  > EOF
  $ jacquard test --seed 1 --cache-dir gaps-cache gaps.jac; echo "exit:$?"
  PASS checked/small (prop: 100 cases, seed 1)
  PASS hidden/one empty exploration beside a full one (1 check, 1 execution explored, complete)
  WARN unchecked/no check: made no checks
  3 passed, 0 failed, 0 skipped, 0 refused
  cache: 0 hit, 3 ran
  exit:0
  $ jacquard test --strict --seed 1 --cache-dir gaps-cache gaps.jac; echo "exit:$?"
  PASS checked/small (prop: 100 cases, seed 1) [cached]
  UNFINISHED hidden/one empty exploration beside a full one: an exploration it relies on completed no execution [cached]
  UNFINISHED unchecked/no check: it made no checks [cached]
  1 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  cache: 3 hit, 0 ran
  exit:1
  $ jacquard test --strict --seed 1 --no-cache --exhaustive gaps.jac > exhaustive.out; echo "exit:$?"
  exit:1
  $ sed -n 1,3p exhaustive.out
  PASS checked/small (verified exhaustively (4 cases))
  UNFINISHED hidden/one empty exploration beside a full one: an exploration it relies on completed no execution
  UNFINISHED unchecked/no check: it made no checks
  $ jacquard test --strict --seed 1 --no-cache --samples 0 gaps.jac > nosamples.out; echo "exit:$?"
  exit:1
  $ grep -c "^UNFINISHED" nosamples.out
  3

An exploration that runs while the test's value is built belongs to every case of it.

  $ cat > built.jac <<'EOF'
  > built = {
  >   let runs = explore.all(fn () -> explore.branch("s", []))
  >   Group("built", [
  >     Case("first", fn () -> check.true(list.all?(runs, fn (r) -> False), "vacuous")),
  >     Case("second", fn () -> check.true(list.all?(runs, fn (r) -> False), "vacuous")),
  >   ])
  > }
  > EOF
  $ jacquard test --strict --cache-dir built-cache built.jac; echo "exit:$?"
  UNFINISHED built/built/first: an exploration it relies on completed no execution
  UNFINISHED built/built/second: an exploration it relies on completed no execution
  0 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  cache: 0 hit, 2 ran
  exit:1
  $ jacquard test --strict --cache-dir built-cache built.jac > built-cached.out; echo "exit:$?"
  exit:1
  $ grep -c "UNFINISHED.*cached" built-cached.out
  2

A value computed once and read by several tests counts against each of them, also
when an ordinary run cached their results first and the first reader has since changed.
A test that yields no case has made no checks.

  $ cat > shared.jac <<'EOF'
  > shared = explore.all(fn () -> explore.branch("s", []))
  > first = Case("x", fn () -> check.true(list.all?(shared, fn (r) -> False), "vacuous"))
  > second = Case("y", fn () -> check.true(list.all?(shared, fn (r) -> False), "vacuous"))
  > none = Group("no cases", list.map(shared, fn (r) -> Case("c", fn () -> check.true(True, "t"))))
  > EOF
  $ jacquard test --cache-dir shared-cache shared.jac; echo "exit:$?"
  PASS first/x (1 check, 0 executions explored, complete)
  WARN none: made no checks
  PASS second/y (1 check)
  3 passed, 0 failed, 0 skipped, 0 refused
  cache: 0 hit, 3 ran
  exit:0
  $ sed 's/^first = .*/first = Case("x", fn () -> check.true(True, "fine"))/' shared.jac > edited.jac
  $ jacquard test --strict --cache-dir shared-cache edited.jac; echo "exit:$?"
  PASS first/x (1 check)
  UNFINISHED none: it made no checks; an exploration it relies on completed no execution [cached]
  UNFINISHED second/y: an exploration it relies on completed no execution [cached]
  1 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  cache: 2 hit, 1 ran
  exit:1
  $ jacquard test --strict --no-cache edited.jac > fresh.out; echo "exit:$?"
  exit:1
  $ grep -c "^UNFINISHED" fresh.out
  2

A strict run in which every test is refused ran nothing.

  $ cat > world.jac <<'EOF'
  > printing : WorldTest
  > printing = Wcase("prints a line", fn () -> {
  >   println("hello")
  >   check.true(True, "printed")
  > })
  > EOF
  $ jacquard test --strict --no-cache world.jac; echo "exit:$?"
  REFUSED printing: requires --allow console,fs,clock,net
  0 passed, 0 failed, 0 skipped, 1 refused, 0 unfinished
  UNFINISHED no test ran: every test was skipped or refused
  exit:1

A strict run in which some tests ran and others were refused or skipped verified only
part of the suite: it says so and exits 1. An ordinary run is unchanged.

  $ cat > mixed.jac <<'EOF'
  > ok : Test
  > ok = Case("fine", fn () -> check.true(True, "fine"))
  > printing : WorldTest
  > printing = Wcase("prints a line", fn () -> {
  >   println("hello")
  >   check.true(True, "printed")
  > })
  > EOF
  $ jacquard test --no-cache mixed.jac; echo "exit:$?"
  PASS ok/fine (1 check)
  REFUSED printing: requires --allow console,fs,clock,net
  1 passed, 0 failed, 0 skipped, 1 refused
  exit:0
  $ jacquard test --strict --no-cache mixed.jac --report mixed.json; echo "exit:$?"
  PASS ok/fine (1 check)
  REFUSED printing: requires --allow console,fs,clock,net
  1 passed, 0 failed, 0 skipped, 1 refused, 0 unfinished
  UNFINISHED partial run: 1 test did not run (1 refused, 0 skipped)
  exit:1
  $ grep -A5 '"partial"' mixed.json
    "partial": { "did_not_run": 1, "refused": 1, "skipped": 0 },
    "tests_discovered": 2,
    "capped_explorations": 0,
    "exit": 1
  }
  $ grep '"exit"' mixed.json
    "exit": 1
  $ jacquard test --strict --no-cache --allow console --allow fs --allow clock --allow net mixed.jac; echo "exit:$?"
  PASS ok/fine (1 check)
  hello
  PASS printing/prints a line (1 check)
  2 passed, 0 failed, 0 skipped, 0 refused, 0 unfinished
  exit:0

An exploration that an effect escapes is abandoned. Here `abort` leaves
`explore.all` on the first path, `abort.or` returns `[]`, and the check holds vacuously,
although the second path returns 1. An ordinary run passes it with a note; a strict run
does not credit it, and the report shows the abandoned exploration.

  $ cat > escaped.jac <<'EOF'
  > example : Test
  > example = Case("exploration", fn () -> {
  >   let runs = abort.or(fn () -> explore.all(fn () ->
  >     if explore.branch("flip", [True, False]) then abort() else 1), [])
  >   check.true(list.all?(runs, fn (r) -> match r {
  >     | (v, _) -> eq(v, 2)
  >   }), "always 2")
  > })
  > EOF
  $ jacquard test --no-cache escaped.jac; echo "exit:$?"
  PASS example/exploration (1 check)
    note: exploration 1 was abandoned on path [flip=0] after 0 completed executions: an effect escaped it before it finished; `jacquard test --strict` fails this test
  1 passed, 0 failed, 0 skipped, 0 refused
  exit:0
  $ jacquard test --strict --no-cache escaped.jac --report escaped.json; echo "exit:$?"
  UNFINISHED example/exploration: exploration 1 was abandoned on path [flip=0] after 0 completed executions: an effect escaped it before it finished
  0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  exit:1
  $ grep -A30 '"exploration"' escaped.json
        "exploration": {
          "executions": 0,
          "complete": false,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 0,
          "abandoned": 1,
          "explorations": [
            {
              "run": 1,
              "limit": 10000,
              "completed": 0,
              "pruned": 0,
              "abandoned": 1,
              "capped": false,
              "ended": "abandoned",
              "failing_path": null,
              "abandoned_on": [ "flip=0" ],
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": false,
        "abandoned_exploration": true,
        "cached": false,
        "unfinished": [ "abandoned-exploration" ],
        "unresolved": [],
        "detail": null,
        "failures": null
      }
    ],

The other order completes one path before the escape; it is abandoned all the same, and the
reason says what completed first.

  $ sed -e 's/\[True, False\]/[False, True]/' -e 's/^example/later/' escaped.jac > later.jac
  $ jacquard test --strict --no-cache later.jac --report later.json; echo "exit:$?"
  UNFINISHED later/exploration: exploration 1 was abandoned on path [flip=1] after 1 completed execution: an effect escaped it before it finished
  0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  exit:1
  $ grep -E '"(completed|ended|abandoned_on)"' -A1 later.json
              "completed": 1,
              "pruned": 0,
  --
              "ended": "abandoned",
              "failing_path": null,
              "abandoned_on": [ "flip=1" ],
              "resumed_outside": false

An `abort` handled inside the explored thunk ends that execution with the handler's value,
and an empty outcome list prunes a path on purpose: both explorations finish and are
credited. The report counts the pruned path.

  $ cat > finishing.jac <<'EOF'
  > handled : Test
  > handled = Case("abort handled inside", fn () -> {
  >   let runs = explore.all(fn () -> abort.or(fn () ->
  >     if explore.branch("flip", [True, False]) then abort() else 1, 0))
  >   check.true(eq(list.length(runs), 2), "two runs")
  > })
  > pruned : Test
  > pruned = Case("pruned on purpose", fn () -> {
  >   let runs = explore.all(fn () ->
  >     if explore.branch("flip", [True, False]) then explore.branch("dead", []) else 1)
  >   check.true(eq(list.length(runs), 1), "one run")
  > })
  > EOF
  $ jacquard test --strict --no-cache finishing.jac --report finishing.json; echo "exit:$?"
  PASS handled/abort handled inside (1 check, 2 executions explored, complete)
  PASS pruned/pruned on purpose (1 check, 1 execution explored, complete)
  2 passed, 0 failed, 0 skipped, 0 refused, 0 unfinished
  exit:0
  $ grep -E '"(limit|completed|pruned|abandoned|ended)"' finishing.json
          "abandoned": 0,
              "limit": 10000,
              "completed": 2,
              "pruned": 0,
              "abandoned": 0,
              "ended": "complete",
        "test": "pruned",
          "abandoned": 0,
              "limit": 10000,
              "completed": 1,
              "pruned": 1,
              "abandoned": 0,
              "ended": "complete",

Nested handlers: each exploration is judged on its own, inner abandoned while the outer
completes and the other way round, with `abort.or` inside and outside.

  $ cat > nested.jac <<'EOF'
  > inner : Test
  > inner = Case("inner abandoned, outer completes", fn () -> {
  >   let runs = abort.or(fn () -> explore.all(fn () -> {
  >     let inside = abort.or(fn () -> explore.all(fn () ->
  >       if explore.branch("in", [True, False]) then abort() else 1), [])
  >     explore.branch("out", [1, 2])
  >   }), [])
  >   check.true(eq(list.length(runs), 2), "two outer runs")
  > })
  > outer : Test
  > outer = Case("outer abandoned, inner completes", fn () -> {
  >   let runs = abort.or(fn () -> explore.all(fn () -> {
  >     let inside = explore.all(fn () -> explore.branch("in", [1, 2]))
  >     if explore.branch("out", [True, False]) then abort() else 1
  >   }), [])
  >   check.true(True, "vacuous")
  > })
  > both : Test
  > both = Case("both finish", fn () -> {
  >   let runs = abort.or(fn () -> explore.all(fn () -> {
  >     let inside = abort.or(fn () -> explore.all(fn () -> explore.branch("in", [1, 2])), [])
  >     explore.branch("out", [1, 2])
  >   }), [])
  >   check.true(eq(list.length(runs), 2), "two outer runs")
  > })
  > EOF
  $ jacquard test --no-cache nested.jac; echo "exit:$?"
  PASS both/both finish (1 check, 4 executions explored, complete)
  PASS inner/inner abandoned, outer completes (1 check, 2 executions explored, abandoned)
    note: exploration 2 was abandoned on path [in=0] after 0 completed executions: an effect escaped it before it finished; `jacquard test --strict` fails this test
  PASS outer/outer abandoned, inner completes (1 check, 2 executions explored, abandoned)
    note: exploration 1 was abandoned on path [out=0] after 0 completed executions: an effect escaped it before it finished; `jacquard test --strict` fails this test
  3 passed, 0 failed, 0 skipped, 0 refused
  exit:0
  $ jacquard test --strict --no-cache nested.jac; echo "exit:$?"
  PASS both/both finish (1 check, 4 executions explored, complete)
  UNFINISHED inner/inner abandoned, outer completes: exploration 2 was abandoned on path [in=0] after 0 completed executions: an effect escaped it before it finished
  UNFINISHED outer/outer abandoned, inner completes: exploration 1 was abandoned on path [out=0] after 0 completed executions: an effect escaped it before it finished
  1 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  exit:1

An operation inside an exploration answered with `explore.branch` by a handler outside it is
resumed by the enclosing exploration once per outer outcome; one resumption escapes here and
the other finishes, so it cannot be credited either.

  $ cat > resumed.jac <<'EOF'
  > multi effect Coin where {
  >   flip : () -> Bool
  > }
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [True, False]))
  > }
  > probe : Test
  > probe = Case("inner resumed from outside", fn () -> {
  >   let runs = explore.all(fn () -> coin-world(fn () -> abort.or(fn () -> explore.all(fn () ->
  >     if flip() then abort() else 1), [])))
  >   check.true(True, "vacuous")
  > })
  > EOF
  $ jacquard test --strict --no-cache resumed.jac --report resumed.json; echo "exit:$?"
  UNFINISHED probe/inner resumed from outside: exploration 2 was resumed from outside, so it cannot be shown that every resumption finished
  0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  exit:1
  $ grep '"complete":' resumed.json
          "complete": false,
  $ grep '"resumed_outside"' resumed.json
              "resumed_outside": false
              "resumed_outside": true

The same holds when `explore.traced` is the enclosing exploration.

  $ cat > traced.jac <<'EOF'
  > multi effect Coin where {
  >   flip : () -> Bool
  > }
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [True, False]))
  > }
  > probe : Test
  > probe = Case("inner resumed by explore.traced", fn () -> {
  >   let runs = explore.traced(coin-world, fn () -> abort.or(fn () -> explore.all(fn () ->
  >     if flip() then abort() else 1), []))
  >   check.true(True, "vacuous")
  > })
  > EOF
  $ jacquard test --strict --no-cache traced.jac; echo "exit:$?"
  UNFINISHED probe/inner resumed by explore.traced: exploration 2 was resumed from outside, so it cannot be shown that every resumption finished
  0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  exit:1

An abandoned exploration in a `let` around the cases counts against every case, and one in a
top-level value counts against every test that reads it.

  $ cat > around.jac <<'EOF'
  > shared = abort.or(fn () -> explore.all(fn () ->
  >   if explore.branch("s", [True, False]) then abort() else 1), [])
  > first = Case("x", fn () -> check.true(list.all?(shared, fn (r) -> False), "vacuous"))
  > second = Case("y", fn () -> check.true(list.all?(shared, fn (r) -> False), "vacuous"))
  > built = {
  >   let runs = abort.or(fn () -> explore.all(fn () ->
  >     if explore.branch("b", [True, False]) then abort() else 1), [])
  >   Group("built", [
  >     Case("one", fn () -> check.true(list.all?(runs, fn (r) -> False), "vacuous")),
  >     Case("two", fn () -> check.true(list.all?(runs, fn (r) -> False), "vacuous")),
  >   ])
  > }
  > EOF
  $ jacquard test --strict --cache-dir around-cache around.jac; echo "exit:$?"
  UNFINISHED built/built/one: an exploration it relies on was abandoned
  UNFINISHED built/built/two: an exploration it relies on was abandoned
  UNFINISHED first/x: exploration 1 was abandoned on path [s=0] after 0 completed executions: an effect escaped it before it finished
  UNFINISHED second/y: an exploration it relies on was abandoned
  0 passed, 0 failed, 0 skipped, 0 refused, 4 unfinished
  cache: 0 hit, 4 ran
  exit:1

A cached re-run gives the same strict verdicts and marks them `[cached]`.

  $ jacquard test --strict --cache-dir around-cache around.jac; echo "exit:$?"
  UNFINISHED built/built/one: an exploration it relies on was abandoned [cached]
  UNFINISHED built/built/two: an exploration it relies on was abandoned [cached]
  UNFINISHED first/x: exploration 1 was abandoned on path [s=0] after 0 completed executions: an effect escaped it before it finished [cached]
  UNFINISHED second/y: an exploration it relies on was abandoned [cached]
  0 passed, 0 failed, 0 skipped, 0 refused, 4 unfinished
  cache: 4 hit, 0 ran
  exit:1
  $ jacquard test --strict --cache-dir escaped-cache escaped.jac later.jac finishing.jac > cold.out; echo "exit:$?"
  exit:1
  $ grep -c "^UNFINISHED" cold.out
  2
  $ jacquard test --strict --cache-dir escaped-cache escaped.jac later.jac finishing.jac; echo "exit:$?"
  UNFINISHED example/exploration: exploration 1 was abandoned on path [flip=0] after 0 completed executions: an effect escaped it before it finished [cached]
  PASS handled/abort handled inside (1 check, 2 executions explored, complete) [cached]
  UNFINISHED later/exploration: exploration 1 was abandoned on path [flip=1] after 1 completed execution: an effect escaped it before it finished [cached]
  PASS pruned/pruned on purpose (1 check, 1 execution explored, complete) [cached]
  2 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  cache: 4 hit, 0 ran
  exit:1

A check that fails inside an explored thunk: the report names the path of the execution it
first failed in (site=index labels, no values).

  $ cat > failing.jac <<'EOF'
  > failing : Test
  > failing = Case("a check fails inside", fn () -> {
  >   let runs = explore.all(fn () -> {
  >     let a = explore.branch("a", [1, 2])
  >     let b = explore.branch("b", [True, False])
  >     check.true(b, "b holds")
  >   })
  >   ()
  > })
  > EOF
  $ jacquard test --no-cache failing.jac --report failing.json; echo "exit:$?"
  FAIL failing/a check fails inside (4 executions explored, complete)
    - b holds
    - b holds
  0 passed, 1 failed, 0 skipped, 0 refused
  exit:1
  $ grep -A3 '"failing_path"' failing.json
              "failing_path": [ "a=0", "b=1" ],
              "abandoned_on": null,
              "resumed_outside": false
            }

A hard failure (`fail` or a runtime error) inside an explored thunk ends the exploration
unfinished. The test fails anyway and its line does not mention it; the report records the
exploration as abandoned on the path of the execution that failed.

  $ cat > hard.jac <<'EOF'
  > hard : Test
  > hard = Case("a hard failure inside", fn () -> {
  >   let runs = explore.all(fn () -> {
  >     let a = explore.branch("a", [1, 2])
  >     if eq(a, 2) then fail("two is wrong") else 1
  >   })
  >   ()
  > })
  > EOF
  $ jacquard test --strict --no-cache hard.jac --report hard.json; echo "exit:$?"
  FAIL hard/a hard failure inside
    ! two is wrong
  0 passed, 1 failed, 0 skipped, 0 refused, 0 unfinished
  exit:1
  $ grep -E '"(completed|ended|failing_path|abandoned_on|abandoned_exploration|unfinished)"' hard.json
              "completed": 1,
              "ended": "abandoned",
              "failing_path": null,
              "abandoned_on": [ "a=1" ],
        "abandoned_exploration": true,
        "unfinished": [],
      "unfinished": 0,

A cache written by an earlier version is not read. Earlier versions keyed their entries
differently, so this version never looks one up; and an entry in the shape the previous version
wrote (a pass with no exploration recorded), put under this version's own key, is ignored too:
the test runs again, and nothing crashes.

  $ entry=$(grep -l '"example/exploration"' escaped-cache/*.jqd)
  $ sed -i 's/ (explorations .*$/))/' "$entry"
  $ grep -c "explorations" "$entry"
  0
  [1]
  $ grep -o '(outcome (display "example/exploration") (verdict (pass 1))' "$entry"
  (outcome (display "example/exploration") (verdict (pass 1))
  $ jacquard test --strict --cache-dir escaped-cache escaped.jac; echo "exit:$?"
  UNFINISHED example/exploration: exploration 1 was abandoned on path [flip=0] after 0 completed executions: an effect escaped it before it finished
  0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
  cache: 0 hit, 1 ran
  exit:1

A multi-shot resumption crossing the exploration boundary can abandon one path and
finish another. A property driver also takes over the exploration at a sample site.
A handler within the exploration does neither.

  $ cat > outside.jac <<'JAC'
  > multi effect Coin where { flip : () -> Bool }
  > twice : Test
  > twice = Case("outer handler", fn () -> {
  >   let runs = handle abort.or(fn () -> explore.all(fn () -> if flip() then abort() else 1), []) {
  >     | return v -> v
  >     | flip() resume k -> { let _ = k(True); k(False) }
  >   }
  >   check.true(True, "vacuous")
  > })
  > inside = Case("inner handler", fn () -> {
  >   let runs = explore.all(fn () -> handle flip() { | return v -> v | flip() resume k -> k(True) })
  >   check.true(True, "valid")
  > })
  > draw = Prop("property", fn () -> {
  >   let runs = explore.all(fn () -> sample(Bernoulli(0.5)))
  >   check.true(True, "draw")
  > })
  > JAC
  $ for opt in '--samples 2 --seed 1' '--exhaustive'; do jacquard test --strict --no-cache $opt outside.jac; echo "exit:$?"; done
  UNFINISHED draw/property: an exploration was resumed from outside, so completion of every path is unverified
  PASS inside/inner handler (1 check, 1 execution explored, complete)
  UNFINISHED twice/outer handler: exploration 1 was resumed from outside, so it cannot be shown that every resumption finished
  1 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  exit:1
  UNFINISHED draw/property: an exploration was resumed from outside, so completion of every path is unverified
  PASS inside/inner handler (1 check, 1 execution explored, complete)
  UNFINISHED twice/outer handler: exploration 1 was resumed from outside, so it cannot be shown that every resumption finished
  1 passed, 0 failed, 0 skipped, 0 refused, 2 unfinished
  exit:1

The finished path may be the first one resumed. The cache must retain that verdict.

  $ sed 's/k(True); k(False)/k(False); k(True)/' outside.jac > reverse.jac
  $ jacquard test --strict --exhaustive --cache-dir reverse-cache reverse.jac > reverse.out
  [1]
  $ jacquard test --strict --exhaustive --cache-dir reverse-cache reverse.jac > cached-reverse.out
  [1]
  $ grep '^UNFINISHED twice' cached-reverse.out
  UNFINISHED twice/outer handler: exploration 1 was resumed from outside, so it cannot be shown that every resumption finished [cached]
