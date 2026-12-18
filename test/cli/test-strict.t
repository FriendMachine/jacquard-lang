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
