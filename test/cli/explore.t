`explore.all` explores every outcome of every choice point (WARP.1), and `jacquard test` says
how many executions each test explored and whether exploration was complete (TEST.4).

  $ export JACQUARD_PRELUDE=../../prelude

A forwarding handler maps each operation of the user's effect onto `explore.branch`. Two operations
with three outcomes each give nine executions, each with its path.

  $ cat > pay.jac <<'EOF'
  > type Outcome = | Ok | Rejected | Timeout
  > multi effect Pay where {
  >   charge : (Int) -> Outcome
  >   refund : (Int) -> Outcome
  > }
  > checkout() = match charge(5) {
  >   | Ok -> "paid"
  >   | _ -> match refund(5) { | Ok -> "refunded" | _ -> "stuck" }
  > }
  > both() = { let a = charge(1); let b = charge(2); (a, b) }
  > pay-world(body) = handle body() {
  >   | return v -> v
  >   | charge(n) resume k -> k(explore.branch("charge", [Ok, Rejected, Timeout]))
  >   | refund(n) resume k -> k(explore.branch("refund", [Ok, Rejected, Timeout]))
  > }
  > runs(thunk) = explore.all(fn () -> pay-world(thunk))
  > result(run) = match run { | (v, _) -> v }
  > stuck(run) = text.eq?(result(run), "stuck")
  > nine : Test
  > nine = Case("two charges explore nine executions", fn () ->
  >   check.eq(list.length(runs(both)), 9, int.eq, int.show, "executions"))
  > checkout-test : Test
  > checkout-test = Case("checkout can get stuck", fn () ->
  >   check.true(list.any?(runs(checkout), stuck), "some execution is stuck"))
  > capped : Test
  > capped = Case("a capped exploration fails", fn () ->
  >   check.eq(list.length(explore.up-to(5, fn () -> pay-world(both))), 5, int.eq, int.show, "kept"))
  > exact : Test
  > exact = Case("a tree of exactly the limit is complete", fn () ->
  >   check.eq(list.length(explore.up-to(9, fn () -> pay-world(both))), 9, int.eq, int.show, "all"))
  > EOF
  $ jacquard test --cache-dir cache pay.jac; echo "exit:$?"
  FAIL capped/a capped exploration fails (5 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 5 executions, before every outcome was explored)
  PASS checkout-test/checkout can get stuck (1 check, 7 executions explored, complete)
  PASS exact/a tree of exactly the limit is complete (1 check, 9 executions explored, complete)
  PASS nine/two charges explore nine executions (1 check, 9 executions explored, complete)
  3 passed, 1 failed, 0 skipped, 0 refused
  cache: 0 hit, 4 ran
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  exit:1

A cached result repeats the count; a test that hit its limit is never cached.

  $ jacquard test --cache-dir cache pay.jac; echo "exit:$?"
  FAIL capped/a capped exploration fails (5 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 5 executions, before every outcome was explored)
  PASS checkout-test/checkout can get stuck (1 check, 7 executions explored, complete) [cached]
  PASS exact/a tree of exactly the limit is complete (1 check, 9 executions explored, complete) [cached]
  PASS nine/two charges explore nine executions (1 check, 9 executions explored, complete) [cached]
  3 passed, 1 failed, 0 skipped, 0 refused
  cache: 3 hit, 1 ran
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  exit:1

An exploration that reaches its limit fails wherever it runs, even in a top-level value that
several tests read, so no test can pass on executions it skipped.

  $ cat > shared.jac <<'EOF'
  > multi effect Coin where { flip : () -> Bool }
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > runs = explore.up-to(1, fn () -> coin-world(fn () -> flip()))
  > first : Test
  > first = Case("reads the capped value", fn () -> check.true(list.empty?(runs), "never reached"))
  > EOF
  $ jacquard test shared.jac > shared.out 2>&1; echo "exit:$?"
  exit:1
  $ grep -c "E0905" shared.out
  2

Each execution carries its path, one `site=index` label per choice made on it, so
executions that stop early have shorter paths.

  $ cat > paths.jac <<'EOF'
  > multi effect Coin where { flip : () -> Bool }
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > explore.all(fn () -> coin-world(fn () -> if flip() then flip() else False))
  > EOF
  $ jacquard run paths.jac
  cons((false, cons("flip=0", nil)), cons((false, cons("flip=1", cons("flip=0", nil))), cons((true, cons("flip=1", cons("flip=1", nil))), nil)))

The runner's report channel is not a public name.

  $ printf 'explore.note-v0(1000, True)\n' > fake.jac
  $ jacquard check fake.jac > fake.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p fake.out
    Cause: No name named `explore.note-v0` is in scope.

`explore.all` explores the same executions as a hand-written exploring handler: on the start-up
benchmark's transfer machine both find 129.

  $ sed -n '/^type Outcome/,/^count(rs, v)/p' ../../bench/startup/transfer.jac > transfer.jac
  $ cat >> transfer.jac <<'EOF'
  > bank-world(body) = handle body() {
  >   | return v -> v
  >   | debit(a, n) resume k -> k(explore.branch("debit", [Ok, Rejected, Timeout]))
  >   | credit(a, n) resume k -> k(explore.branch("credit", [Ok, Rejected, Timeout]))
  >   | journal(t) resume k -> k(())
  > }
  > list.length(runs())
  > list.length(explore.all(fn () -> bank-world(fn () -> transfer("S", "D", 5))))
  > EOF
  $ jacquard run transfer.jac
  129
  129

A tree whose last branch is dead completes exactly at its limit.

  $ cat > dead.jac <<'EOF'
  > multi effect Coin where { flip : () -> Bool }
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > list.length(explore.up-to(1, fn () -> coin-world(fn () -> if flip() then explore.branch("dead", []) else 1)))
  > EOF
  $ jacquard run dead.jac
  1

A program that catches the failure still fails: the test that saw the capped exploration fails
and is not cached, and so does the run.

  $ cat > caught.jac <<'EOF'
  > multi effect Coin where { flip : () -> Bool }
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > caught : Test
  > caught = Case("a task swallows the cap", fn () -> {
  >   let ignored = async.scope(fn () -> list.length(explore.up-to(1, fn () -> coin-world(fn () -> flip()))))
  >   check.true(True, "after")
  > })
  > EOF
  $ jacquard test --cache-dir cache2 caught.jac; echo "exit:$?"
  FAIL caught/a task swallows the cap (1 execution explored, capped)
    ! an exploration stopped at its execution limit while this test ran (E0905); a caught failure still fails the test
  0 passed, 1 failed, 0 skipped, 0 refused
  cache: 0 hit, 1 ran
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  exit:1
  $ jacquard test --cache-dir cache2 caught.jac > again.out; echo "exit:$?"
  exit:1
  $ grep -c cached again.out
  0
  [1]

The failure belongs to the case that caught the cap: its siblings in a group are not failed, and
it stays failed when a later sibling runs out of fuel.

  $ cat > group.jac <<'EOF'
  > multi effect Coin where { flip : () -> Bool }
  > coin-world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > spin(n) = if eq(n, 0) then 0 else spin(int.sub(n, 1))
  > suite : Test
  > suite = Group("g", [
  >   Case("a caught cap", fn () -> {
  >     let ignored = async.scope(fn () -> list.length(explore.up-to(1, fn () -> coin-world(fn () -> flip()))))
  >     check.true(True, "after")
  >   }),
  >   Case("b unrelated", fn () -> check.true(True, "fine")),
  >   Case("c burns fuel", fn () -> check.eq(spin(100000), 0, int.eq, int.show, "spun"))
  > ])
  > EOF
  $ jacquard test group.jac > group.out; echo "exit:$?"
  exit:1
  $ grep -c "PASS suite/g/b unrelated" group.out
  1
  $ grep -c "FAIL suite/g/a caught cap" group.out
  1
  $ jacquard test --fuel 200000 group.jac > fuel.out; echo "exit:$?"
  exit:1
  $ grep -c "PASS suite/g/a caught cap" fuel.out
  0
  [1]

What the counts say (TEST.7). A case that explores but makes no checks still reports what it
explored, cold and from the cache; a case that runs several explorations reports their sum; and
the two sides of a limit read differently: a tree of exactly the limit is `complete`, one
execution more is `capped`.

  $ cat > counts.jac <<'EOF'
  > multi effect Flip where {
  >   flip : () -> Bool
  > }
  > world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > two() = (flip(), flip())
  > at-limit : Test
  > at-limit = Case("four of four", fn () ->
  >   check.eq(list.length(explore.up-to(4, fn () -> world(two))), 4, int.eq, int.show, "all"))
  > no-checks : Test
  > no-checks = Case("explores, checks nothing", fn () -> {
  >   let runs = explore.all(fn () -> world(two))
  >   ()
  > })
  > over-limit : Test
  > over-limit = Case("three of four", fn () ->
  >   check.eq(list.length(explore.up-to(3, fn () -> world(two))), 3, int.eq, int.show, "kept"))
  > summed : Test
  > summed = Case("two explorations", fn () -> {
  >   let single = explore.all(fn () -> world(flip))
  >   let pair = explore.all(fn () -> world(two))
  >   check.eq(int.add(list.length(single), list.length(pair)), 6, int.eq, int.show, "sum")
  > })
  > EOF
  $ jacquard test --cache-dir counts-cache counts.jac; echo "exit:$?"
  PASS at-limit/four of four (1 check, 4 executions explored, complete)
  WARN no-checks/explores, checks nothing: made no checks (4 executions explored, complete)
  FAIL over-limit/three of four (3 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 3 executions, before every outcome was explored)
  PASS summed/two explorations (1 check, 6 executions explored, complete)
  3 passed, 1 failed, 0 skipped, 0 refused
  cache: 0 hit, 4 ran
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  exit:1
  $ jacquard test --cache-dir counts-cache counts.jac; echo "exit:$?"
  PASS at-limit/four of four (1 check, 4 executions explored, complete) [cached]
  WARN no-checks/explores, checks nothing: made no checks (4 executions explored, complete) [cached]
  FAIL over-limit/three of four (3 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 3 executions, before every outcome was explored)
  PASS summed/two explorations (1 check, 6 executions explored, complete) [cached]
  3 passed, 1 failed, 0 skipped, 0 refused
  cache: 3 hit, 1 ran
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  exit:1

An exploration inside an explored thunk runs once per outer execution, and every one of them is
counted: two outer executions and four inner ones under each make ten. The count is a number of
executions run, not of distinct paths. Seeded schedules run the case once each and repeat the
same choices, so the line gives the count of one run, not three times as many. An exploration
that an outer handler abandons never ends: it reports no count, and the runner notes that it was
abandoned, the path it escaped from and what it completed first (`jacquard test --strict` does
not credit the case).

  $ cat > more.jac <<'EOF'
  > multi effect Flip where {
  >   flip : () -> Bool
  > }
  > multi effect Stop where {
  >   stop : () -> Int
  > }
  > world(body) = handle body() {
  >   | return v -> v
  >   | flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > two() = (flip(), flip())
  > nested : Test
  > nested = Case("an exploration inside each execution", fn () -> {
  >   let outer = explore.all(fn () -> world(fn () -> (flip(), list.length(explore.all(fn () -> world(two))))))
  >   check.eq(list.length(outer), 2, int.eq, int.show, "outer")
  > })
  > abandoned : Test
  > abandoned = Case("an outer handler abandons the rest", fn () -> {
  >   let first = handle explore.all(fn () -> world(fn () -> if flip() then stop() else 0)) {
  >     | return v -> list.length(v)
  >     | stop() resume k -> 99
  >   }
  >   check.eq(first, 99, int.eq, int.show, "abandoned")
  > })
  > EOF
  $ jacquard test --no-cache more.jac; echo "exit:$?"
  PASS abandoned/an outer handler abandons the rest (1 check)
    note: exploration 1 was abandoned on path [flip=1] after 1 completed execution: an effect escaped it before it finished; `jacquard test --strict` fails this test
  PASS nested/an exploration inside each execution (1 check, 10 executions explored, complete)
  2 passed, 0 failed, 0 skipped, 0 refused
  exit:0
  $ jacquard test --no-cache --seed 1 --schedules 3 more.jac; echo "exit:$?"
  PASS abandoned/an outer handler abandons the rest (schedules: 3, seed 1)
    note: exploration 1 (schedule 1) was abandoned on path [flip=1] after 1 completed execution: an effect escaped it before it finished; `jacquard test --strict` fails this test
    note: 2 more explorations abandoned; `jacquard test --strict` fails this test
  PASS nested/an exploration inside each execution (schedules: 3, seed 1, 10 executions explored in each of 3 schedules, complete)
  2 passed, 0 failed, 0 skipped, 0 refused
  exit:0

A bundle runs its test entries one after another. Each entry answers only for the explorations
capped while it ran: the closing line belongs to the entry that capped, and `b-clean` passes
between two that do not.

  $ export JACQUARD_PRELUDE=$PWD/../../prelude
  $ mkdir -p suites && cd suites && mkdir .git
  $ cat > project.jqd <<'M'
  > (project-v1 (name "suites") (requires (core "0.2")) (namespace suites) (units "lib.jac")
  >   (entries (test a-capped (units "capped.jac")) (test b-clean (units "clean.jac"))
  >     (test c-shared (units "shared.jac")) (test d-shared (units "shared2.jac"))))
  > M
  $ cat > lib.jac <<'EOF'
  > multi effect SuitesFlip where {
  >   suites.flip : () -> Bool
  > }
  > suites.world(body) = handle body() {
  >   | return v -> v
  >   | suites.flip() resume k -> k(explore.branch("flip", [False, True]))
  > }
  > suites.two() = (suites.flip(), suites.flip())
  > suites.shared = explore.up-to(3, fn () -> suites.world(suites.two))
  > EOF
  $ echo 'suites.reads = Case("reads the shared value", fn () -> check.true(list.empty?(suites.shared), "never"))' > shared.jac
  $ echo 'suites.reads-again = Case("reads it again", fn () -> check.true(list.empty?(suites.shared), "never"))' > shared2.jac
  $ cat > capped.jac <<'EOF'
  > suites.capped = Case("stops at three", fn () ->
  >   check.eq(list.length(explore.up-to(3, fn () -> suites.world(suites.two))), 3, int.eq, int.show, "kept"))
  > EOF
  $ cat > clean.jac <<'EOF'
  > suites.clean = Case("explores all four", fn () ->
  >   check.eq(list.length(explore.all(fn () -> suites.world(suites.two))), 4, int.eq, int.show, "all"))
  > EOF
  $ jacquard project pin > /dev/null
  $ jacquard project bundle -o ../suites.bundle > /dev/null
  $ jacquard project test --bundle ../suites.bundle --seed 1 --no-cache; echo "exit:$?"
  entry a-capped
  FAIL suites.capped/stops at three (3 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 3 executions, before every outcome was explored)
  0 passed, 1 failed, 0 skipped, 0 refused
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  entry b-clean
  PASS suites.clean/explores all four (1 check, 4 executions explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused
  entry c-shared
  FAIL suites.reads/reads the shared value (3 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 3 executions, before every outcome was explored)
  0 passed, 1 failed, 0 skipped, 0 refused
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  entry d-shared
  FAIL suites.reads-again/reads it again (3 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 3 executions, before every outcome was explored)
  0 passed, 1 failed, 0 skipped, 0 refused
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  exit:1
  $ jacquard project test --bundle ../suites.bundle --seed 1 --no-cache b-clean; echo "exit:$?"
  PASS suites.clean/explores all four (1 check, 4 executions explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused
  exit:0

A capped value in the library fails every entry that reads it, whichever entries ran before: a
failed value is not kept, so each reader evaluates it, and is capped, again.

  $ jacquard project test --bundle ../suites.bundle --seed 1 --no-cache d-shared; echo "exit:$?"
  FAIL suites.reads-again/reads it again (3 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 3 executions, before every outcome was explored)
  0 passed, 1 failed, 0 skipped, 0 refused
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  exit:1
