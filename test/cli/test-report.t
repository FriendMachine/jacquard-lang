`jacquard test --report FILE` writes the run as JSON (TEST.6): format
`jacquard-test-report`, version 2. Each test that explored lists its explorations, each with its
limit, completed, pruned and abandoned paths, and whether it was capped (TEST.10).

  $ export JACQUARD_PRELUDE=../../prelude
  $ cat > pay.jac <<'EOF'
  > type Outcome = | Ok | Rejected | Timeout
  > multi effect Pay where {
  >   charge : (Int) -> Outcome
  > }
  > one() = 1
  > both() = { let a = charge(1); let b = charge(2); (a, b) }
  > pay-world(outcomes, body) = handle body() {
  >   | return v -> v
  >   | charge(n) resume k -> k(explore.branch("charge", outcomes))
  > }
  > all = [Ok, Rejected, Timeout]
  > plain : Test
  > plain = Case("no exploration at all", fn () -> check.true(eq(one(), 1), "one"))
  > zero : Test
  > zero = Case("every path pruned", fn () ->
  >   check.eq(list.length(explore.all(fn () -> pay-world([], both))), 0, int.eq, int.show, "none"))
  > single : Test
  > single = Case("one execution", fn () ->
  >   check.eq(list.length(explore.all(fn () -> pay-world(all, fn () -> one()))), 1, int.eq, int.show, "one"))
  > nine : Test
  > nine = Case("nine executions", fn () ->
  >   check.eq(list.length(explore.all(fn () -> pay-world(all, both))), 9, int.eq, int.show, "nine"))
  > exact : Test
  > exact = Case("exactly at the limit", fn () ->
  >   check.eq(list.length(explore.up-to(9, fn () -> pay-world(all, both))), 9, int.eq, int.show, "all"))
  > over : Test
  > over = Case("over the limit", fn () ->
  >   check.eq(list.length(explore.up-to(5, fn () -> pay-world(all, both))), 5, int.eq, int.show, "kept"))
  > nested : Test
  > nested = Case("an exploration inside each execution", fn () -> {
  >   let inner = fn () -> list.length(explore.all(fn () -> pay-world(all, fn () -> charge(1))))
  >   check.eq(list.length(explore.all(fn () -> pay-world(all, fn () -> { let c = charge(0); inner() }))), 3, int.eq, int.show, "outer")
  > })
  > wrong : Test
  > wrong = Case("a failed assertion", fn () ->
  >   check.eq(list.length(explore.all(fn () -> pay-world(all, both))), 8, int.eq, int.show, "executions"))
  > silent : Test
  > silent = Case("no checks", fn () -> ())
  > open : Test
  > open = Case("unfinished scaffold", fn () ->
  >   check.true(list.all?(explore.all(fn () -> pay-world(scaffold.todo-outcomes(), both)), fn (run) -> scaffold.todo-property(run)), "TODO"))
  > EOF

What the run prints and its exit status are the same with and without `--report`.

  $ jacquard test --no-cache --seed 1 pay.jac > plain.out; echo "exit:$?"
  exit:1
  $ jacquard test --no-cache --seed 1 --report report.json pay.jac > with.out; echo "exit:$?"
  exit:1
  $ cmp plain.out with.out && cat with.out
  PASS exact/exactly at the limit (1 check, 9 executions explored, complete)
  PASS nested/an exploration inside each execution (1 check, 12 executions explored, complete)
  PASS nine/nine executions (1 check, 9 executions explored, complete)
  PASS open/unfinished scaffold (1 check, 0 executions explored, complete)
    note: unfinished scaffold: replace scaffold.todo-outcomes with the operation's outcomes, scaffold.todo-property with the property every run must satisfy; `jacquard test --strict` fails this test
  FAIL over/over the limit (5 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 5 executions, before every outcome was explored)
  PASS plain/no exploration at all (1 check)
  WARN silent/no checks: made no checks
  PASS single/one execution (1 check, 1 execution explored, complete)
  FAIL wrong/a failed assertion (9 executions explored, complete)
    - executions: expected 8, got 9
  PASS zero/every path pruned (1 check, 0 executions explored, complete)
  8 passed, 2 failed, 0 skipped, 0 refused
  FAIL 1 exploration stopped at the execution limit during this run (E0905)

The whole report. `exploration` is null for a test that reported no exploration, which
is not zero executions; `counts` says what the number counts. `unfinished` and
`unresolved` are filled in whether or not the run is strict; the totals are those of
the closing line; `exit` follows from the rest.

  $ cat report.json
  {
    "format": "jacquard-test-report",
    "version": 2,
    "run": {
      "strict": false,
      "seed": 1,
      "schedules": null,
      "properties": { "mode": "sampled", "samples": 100 },
      "cache": false
    },
    "tests": [
      {
        "name": "exact/exactly at the limit",
        "test": "exact",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "checks",
        "checks": 1,
        "cases": null,
        "exploration": {
          "executions": 9,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 9,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 9,
              "completed": 9,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [],
        "unresolved": [],
        "detail": null,
        "failures": null
      },
      {
        "name": "nested/an exploration inside each execution",
        "test": "nested",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "checks",
        "checks": 1,
        "cases": null,
        "exploration": {
          "executions": 12,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 12,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 10000,
              "completed": 3,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            },
            {
              "run": 1,
              "limit": 10000,
              "completed": 3,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            },
            {
              "run": 1,
              "limit": 10000,
              "completed": 3,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            },
            {
              "run": 1,
              "limit": 10000,
              "completed": 3,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [],
        "unresolved": [],
        "detail": null,
        "failures": null
      },
      {
        "name": "nine/nine executions",
        "test": "nine",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "checks",
        "checks": 1,
        "cases": null,
        "exploration": {
          "executions": 9,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 9,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 10000,
              "completed": 9,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [],
        "unresolved": [],
        "detail": null,
        "failures": null
      },
      {
        "name": "open/unfinished scaffold",
        "test": "open",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "checks",
        "checks": 1,
        "cases": null,
        "exploration": {
          "executions": 0,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 0,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 10000,
              "completed": 0,
              "pruned": 1,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": true,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [ "scaffold-marker", "no-completed-execution" ],
        "unresolved": [ "scaffold.todo-outcomes", "scaffold.todo-property" ],
        "detail": null,
        "failures": null
      },
      {
        "name": "over/over the limit",
        "test": "over",
        "kind": "hermetic",
        "status": "fail",
        "credited": false,
        "evidence": "checks",
        "checks": null,
        "cases": null,
        "exploration": {
          "executions": 5,
          "complete": false,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 5,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 5,
              "completed": 5,
              "pruned": 0,
              "abandoned": 0,
              "capped": true,
              "ended": "capped",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [],
        "unresolved": [],
        "detail": null,
        "failures": {
          "checks": [],
          "error": "runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 5 executions, before every outcome was explored)"
        }
      },
      {
        "name": "plain/no exploration at all",
        "test": "plain",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "checks",
        "checks": 1,
        "cases": null,
        "exploration": null,
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [],
        "unresolved": [],
        "detail": null,
        "failures": null
      },
      {
        "name": "silent/no checks",
        "test": "silent",
        "kind": "hermetic",
        "status": "no-checks",
        "credited": true,
        "evidence": "checks",
        "checks": 0,
        "cases": null,
        "exploration": null,
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [ "no-checks" ],
        "unresolved": [],
        "detail": null,
        "failures": null
      },
      {
        "name": "single/one execution",
        "test": "single",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "checks",
        "checks": 1,
        "cases": null,
        "exploration": {
          "executions": 1,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 1,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 10000,
              "completed": 1,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [],
        "unresolved": [],
        "detail": null,
        "failures": null
      },
      {
        "name": "wrong/a failed assertion",
        "test": "wrong",
        "kind": "hermetic",
        "status": "fail",
        "credited": false,
        "evidence": "checks",
        "checks": null,
        "cases": null,
        "exploration": {
          "executions": 9,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 9,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 10000,
              "completed": 9,
              "pruned": 0,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": false,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [],
        "unresolved": [],
        "detail": null,
        "failures": {
          "checks": [ "executions: expected 8, got 9" ],
          "error": null
        }
      },
      {
        "name": "zero/every path pruned",
        "test": "zero",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "checks",
        "checks": 1,
        "cases": null,
        "exploration": {
          "executions": 0,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
          "distinct_executions": 0,
          "abandoned": 0,
          "explorations": [
            {
              "run": 1,
              "limit": 10000,
              "completed": 0,
              "pruned": 1,
              "abandoned": 0,
              "capped": false,
              "ended": "complete",
              "failing_path": null,
              "abandoned_on": null,
              "resumed_outside": false
            }
          ]
        },
        "empty_exploration": true,
        "abandoned_exploration": false,
        "cached": false,
        "unfinished": [ "no-completed-execution" ],
        "unresolved": [],
        "detail": null,
        "failures": null
      }
    ],
    "totals": {
      "passed": 8,
      "failed": 2,
      "skipped": 0,
      "refused": 0,
      "incomplete": 0,
      "unfinished": 0,
      "cache_hits": 0,
      "ran": 10
    },
    "partial": null,
    "tests_discovered": 10,
    "capped_explorations": 1,
    "exit": 1
  }

A strict run credits less, and says so per test.

  $ jacquard test --strict --no-cache --seed 1 --report strict.json pay.jac > strict.out; echo "exit:$?"
  exit:1
  $ tail -3 strict.out
  UNFINISHED zero/every path pruned: its exploration completed no execution
  5 passed, 2 failed, 0 skipped, 0 refused, 3 unfinished
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  $ grep -E '"(name|credited|unfinished)":|"strict"|"exit"' strict.json
      "strict": true,
        "name": "exact/exactly at the limit",
        "credited": true,
        "unfinished": [],
        "name": "nested/an exploration inside each execution",
        "credited": true,
        "unfinished": [],
        "name": "nine/nine executions",
        "credited": true,
        "unfinished": [],
        "name": "open/unfinished scaffold",
        "credited": false,
        "unfinished": [ "scaffold-marker", "no-completed-execution" ],
        "name": "over/over the limit",
        "credited": false,
        "unfinished": [],
        "name": "plain/no exploration at all",
        "credited": true,
        "unfinished": [],
        "name": "silent/no checks",
        "credited": false,
        "unfinished": [ "no-checks" ],
        "name": "single/one execution",
        "credited": true,
        "unfinished": [],
        "name": "wrong/a failed assertion",
        "credited": false,
        "unfinished": [],
        "name": "zero/every path pruned",
        "credited": false,
        "unfinished": [ "no-completed-execution" ],
      "unfinished": 3,
    "exit": 1

A cached run reports the same evidence; only provenance differs. A test that hit its
limit is run again.

  $ jacquard test --cache-dir cache --seed 1 --report cold.json pay.jac > cold.out; echo "exit:$?"
  exit:1
  $ jacquard test --cache-dir cache --seed 1 --report warm.json pay.jac > warm.out; echo "exit:$?"
  exit:1
  $ grep -v '"cached"\|"cache_hits"\|"ran"' cold.json > cold.rest
  $ grep -v '"cached"\|"cache_hits"\|"ran"' warm.json > warm.rest
  $ cmp cold.rest warm.rest && echo "same evidence"
  same evidence
  $ grep '"cache_hits"\|"ran"' warm.json
      "cache_hits": 9,
      "ran": 1
  $ grep -c '"cached": true' warm.json
  9

Under `--schedules` a count is a sum over the scheduled runs, and says so.

  $ cat > nine.jac <<'EOF'
  > nine-only : Test
  > nine-only = Case("nine executions", fn () ->
  >   check.eq(list.length(explore.all(fn () -> pay-world(all, both))), 9, int.eq, int.show, "nine"))
  > EOF
  $ grep -v "^wrong\|^  check.eq(list.length(explore.all(fn () -> pay-world(all, both))), 8\|^over\|^  check.eq(list.length(explore.up-to(5" pay.jac > clean.jac
  $ jacquard test --no-cache --seed 1 --schedules 3 --report sched.json clean.jac nine.jac > sched.out; echo "exit:$?"
  exit:0
  $ grep -A12 '"name": "nine-only' sched.json | grep -E '"(executions|complete|counts|schedules)"'
          "executions": 27,
          "complete": true,
          "counts": "completed-executions-summed-over-schedules",
          "schedules": 3,
  $ grep '"schedules"' sched.json | sort -u
          "schedules": 3,
      "schedules": 3,

A test that runs out of a budget is an entry too.

  $ cat > budget.jac <<'EOF'
  > spin(n) = if eq(n, 0) then 0 else spin(sub(n, 1))
  > long : Test
  > long = Case("too long", fn () -> check.true(eq(spin(1000000), 0), "done"))
  > quick : Test
  > quick = Case("quick", fn () -> check.true(True, "ok"))
  > EOF
  $ jacquard test --no-cache --seed 1 --fuel 20000 --report budget.json budget.jac; echo "exit:$?"
  INCOMPLETE long: computation fuel exhausted (fuel-v1, 20000 unit(s))
  PASS quick/quick (1 check)
  1 passed, 0 failed, 0 skipped, 0 refused, 1 incomplete
  exit:2
  $ grep -E '"(name|status|credited|detail|exit|incomplete)":' budget.json
        "name": "long",
        "status": "incomplete",
        "credited": false,
        "detail": "computation fuel exhausted (fuel-v1, 20000 unit(s))",
        "name": "quick/quick",
        "status": "pass",
        "credited": true,
        "detail": null,
      "incomplete": 1,
    "exit": 2

`kind` and `evidence` say what was run and what a count counts: a property's sampled
cases are not checks, and a world test without its grants is refused, not passed.

  $ cat > kinds.jac <<'EOF'
  > small : Test
  > small = Prop("drawn values are small", fn () ->
  >   prop.for(fn () -> sample(UniformInt(0, 3)), fn (x) -> check.true(lt(x, 4), "small")))
  > printing : WorldTest
  > printing = Wcase("prints a line", fn () -> {
  >   println("hello")
  >   check.true(True, "printed")
  > })
  > steady = SameUnder("schedule-free answer", VarySchedule(3, fn () -> 42))
  > EOF
  $ jacquard test --no-cache --seed 1 --report kinds.json kinds.jac; echo "exit:$?"
  REFUSED printing: requires --allow console,fs,clock,net
  PASS small/drawn values are small (prop: 100 cases, seed 1)
  PASS steady/schedule-free answer (same under schedule: 3 runs, seed 1)
  2 passed, 0 failed, 0 skipped, 1 refused
  exit:0
  $ grep -E '"(name|kind|status|credited|evidence|checks|cases|detail)":' kinds.json
        "name": "printing",
        "kind": "world",
        "status": "refused",
        "credited": false,
        "evidence": "checks",
        "checks": null,
        "cases": null,
        "detail": "refused: requires --allow console,fs,clock,net",
        "name": "small/drawn values are small",
        "kind": "hermetic",
        "status": "pass",
        "credited": true,
        "evidence": "sampled-cases",
        "checks": null,
        "cases": 100,
        "detail": "prop: 100 cases, seed 1",
        "name": "steady/schedule-free answer",
        "kind": "relational",
        "status": "pass",
        "credited": true,
        "evidence": "relational",
        "checks": null,
        "cases": null,
        "detail": "same under schedule: 3 runs, seed 1",
  $ jacquard test --no-cache --seed 1 --exhaustive --report proof.json kinds.jac > proof.out; echo "exit:$?"
  exit:0
  $ grep -A8 '"name": "small' proof.json | grep -E '"(evidence|checks|cases|cached)":'
        "evidence": "exhaustive-cases",
        "checks": null,
        "cases": 4,
  $ grep -A3 '"properties"' proof.json
      "properties": { "mode": "exhaustive", "budget": 10000 },
      "cache": false
    },
    "tests": [

A report left by an earlier run is removed before anything runs, so a run that stops
before its summary leaves no report behind.

  $ echo "stale" > gone.json
  $ echo "broken(" > broken.jac
  $ jacquard test --report gone.json broken.jac > broken.out 2>&1; echo "exit:$?"
  exit:1
  $ ls gone.json 2>&1 | grep -c "No such file"
  1

The report path is checked before any test runs, because an existing file is removed
first: a test file, a directory or a path in a missing directory is refused (E1020).

  $ cp budget.jac keep.jac
  $ jacquard test --report keep.jac keep.jac > refuse.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 1,2p refuse.out
  error[E1020]: The report cannot be written
    Cause: keep.jac is one of the test files; the report would replace it
  $ cmp keep.jac budget.jac && echo "source kept"
  source kept
  $ mkdir adir
  $ jacquard test --report adir keep.jac > refuse-dir.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-dir.out
    Cause: adir is a directory
  $ jacquard test --report missing/r.json keep.jac > refuse-missing.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-missing.out
    Cause: missing/r.json: the directory missing does not exist

  $ jacquard test --report cache-here --cache-dir cache-here keep.jac > refuse-cache.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-cache.out
    Cause: cache-here is the cache directory
  $ jacquard test --report ./test-cache keep.jac > refuse-default.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-default.out
    Cause: ./test-cache is the cache directory
  $ jacquard test --report other-cache --cache-dir ./other-cache/ keep.jac > refuse-spelled.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-spelled.out
    Cause: other-cache is the cache directory
  $ ls -d test-cache other-cache 2>&1 | grep -c "No such file"
  2
  $ jacquard test --scaffold --report scaffold.json pay.jac > refuse-scaffold.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-scaffold.out
    Cause: --report belongs to a test run; --scaffold runs no test and writes no report
  $ ln -s nowhere dangling
  $ jacquard test --report dangling keep.jac > refuse-link.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-link.out
    Cause: dangling exists and is not a regular file; the report would replace it
  $ ls nowhere 2>&1 | grep -c "No such file"
  1
  $ jacquard test --report "" keep.jac > refuse-empty.out 2>&1; echo "exit:$?"
  exit:1
  $ sed -n 2p refuse-empty.out
    Cause: the report path is empty

A world test runs once whatever `--schedules` says, and its count says so; a message
that is not valid UTF-8 is still written as valid JSON.

  $ printf 'a\377b' > bytes.txt
  $ cat > world.jac <<'EOF'
  > explores : WorldTest
  > explores = Wcase("world explores", fn () ->
  >   check.eq(list.length(explore.all(fn () -> pay-world(all, both))), 9, int.eq, int.show, "nine"))
  > bytes : WorldTest
  > bytes = Wcase("odd bytes", fn () -> check.true(False, read("bytes.txt")))
  > EOF
  $ jacquard test --no-cache --seed 1 --schedules 3 --allow console --allow fs --allow clock --allow net --report world.json clean.jac world.jac > world.out; echo "exit:$?"
  exit:1
  $ grep "world explores\|nine/nine" world.out
  PASS explores/world explores (1 check, 9 executions explored, complete)
  PASS nine/nine executions (schedules: 3, seed 1, 9 executions explored in each of 3 schedules, complete)
  $ grep -A12 '"name": "explores/world explores' world.json | grep -E '"(executions|counts|schedules)"'
          "executions": 9,
          "counts": "completed-executions",
          "schedules": null,
  $ grep -A12 '"name": "nine/nine' world.json | grep -E '"(executions|counts|schedules)"'
          "executions": 27,
          "counts": "completed-executions-summed-over-schedules",
          "schedules": 3,

The sum over schedules is not coverage: each schedule repeats the same nine choices, so the
distinct count is nine, and there is one record per exploration and run.

  $ grep -A60 '"name": "nine/nine' world.json | grep -E '"(distinct_executions|run|completed)"'
          "distinct_executions": 9,
              "run": 1,
              "completed": 9,
              "run": 2,
              "completed": 9,
              "run": 3,
              "completed": 9,
  $ LC_ALL=C grep -c "a...b" world.json
  1
  $ LC_ALL=C grep -c "$(printf '\377')" world.json
  0
  [1]

A command line that cannot be read stops before the report is touched, so an earlier
report survives: check the exit status first.

  $ echo "earlier" > earlier.json
  $ jacquard test --report earlier.json no-such-file.jac > unread.out 2>&1; echo "exit:$?"
  exit:124
  $ cat earlier.json
  earlier

An empty strict run reports that nothing was discovered.

  $ echo "one() = 1" > none.jac
  $ jacquard test --strict --no-cache --seed 1 --report none.json none.jac; echo "exit:$?"
  0 passed, 0 failed, 0 skipped, 0 refused, 0 unfinished
  UNFINISHED no test was discovered
  exit:1
  $ grep -E '"(tests|tests_discovered|exit)"' none.json
    "tests": [],
    "tests_discovered": 0,
    "exit": 1
