# Verification Walkthrough

Every command on this page is run by the test suite: `test/cli/walkthrough.t`.

Part of the Jacquard agent guide: one program, from a test scaffold to an
exported regression. Work in an empty directory with `jacquard` on your `PATH`
and `JACQUARD_PRELUDE` set ([the core guide](../SKILL.md)). Use one shell
session throughout: section 6 defines a shell function that later commands
call. Output follows its `$ ` line; `...` marks text left out.

## 1. The program

`step` is one control step of a thermostat. It reads the room through the
`multi` effect `Plant`, so a test decides what each reading is. The bug: when
the first reading is cold and the second is lost, the heater is left on.

```sh
cat > thermostat.jac <<'EOF'
multi effect Plant where {
  read : (Text) -> Option Int
  heater-on : (Text) -> ()
  heater-off : (Text) -> ()
}
cold?(t) = int.lt?(t, 20)
-- Switch the heater on when the room is cold, then confirm with a second
-- reading. Without a reading the heater must end up off.
step(room) =
  match read(room) {
    | None -> { heater-off(room); "off" }
    | Some(t) ->
        if cold?(t) then {
          heater-on(room)
          match read(room) {
            | Some(t2) ->
                if cold?(t2) then "heating" else { heater-off(room); "off" }
            | None -> "heating"
          }
        } else { heater-off(room); "off" }
  }
EOF
jacquard check thermostat.jac
```

## 2. Generate a scaffold

```text
$ jacquard test --scaffold thermostat.jac > thermostat-test.jac
$ jacquard test --no-cache thermostat.jac thermostat-test.jac
PASS step-explored/step on every outcome (TODO: state the property) (1 check, 0 executions explored, complete)
...
$ jacquard test --no-cache --strict thermostat.jac thermostat-test.jac
UNFINISHED step-explored/step on every outcome (TODO: state the property): it still uses scaffold.todo-outcomes, scaffold.todo-property, scaffold.todo-argument; its exploration completed no execution
0 passed, 0 failed, 0 skipped, 0 refused, 1 unfinished
```

The scaffold's `plant-world` answers `read` with `explore.branch("read",
read-outcomes())`; its Case calls `step(scaffold.todo-argument(""))`. It
cannot list the outcomes of an `Option Int`, so `read-outcomes()` is
`scaffold.todo-outcomes()`, an empty list that prunes every execution: the
plain run passes on 0 executions. `--strict` reports UNFINISHED and exits 1.

## 3. Model the outcomes, choose an argument, state a property

Replace the three markers. The outcomes are your model: a cold room (16), a
warm room (23), no signal. `explore.all` runs `step` once per path of outcomes
it meets and returns a `(value, path)` pair per execution.

```sh
cat > thermostat-test.jac <<'EOF'
read-outcomes() = [Some(16), Some(23), None]
plant-world(body) =
  handle body() {
    | return v -> v
    | read(_) resume k -> k(explore.branch("read", read-outcomes()))
    | heater-on(_) resume k -> k(())
    | heater-off(_) resume k -> k(())
  }
plant-runs(thunk) = explore.all(fn () -> plant-world(thunk))
known?((answer, _)) = list.contains?(["heating", "off"], answer, text.eq)
step-explored : Test
step-explored =
  Case("step answers heating or off on every reading", fn () ->
    check.true(list.all?(plant-runs(fn () -> step("hall")), known?),
      "known answer"))
EOF
```

```text
$ jacquard test --no-cache --strict thermostat.jac thermostat-test.jac
PASS step-explored/step answers heating or off on every reading (1 check, 5 executions explored, complete)
1 passed, 0 failed, 0 skipped, 0 refused, 0 unfinished
```

Five executions. The test cannot see the bug: the buggy execution returns
`"heating"`, a known answer. What is wrong is what `step` did.

## 4. A property over the trace

`jacquard lookup` prints the signatures, and `jacquard lookup trace.` lists
the trace queries:

```text
$ jacquard lookup explore.traced
explore.traced : forall a b | e e1 e2. ((() ->{| e2} a) ->{Explore | e1} b, () ->{| e2} a) ->{| e} List (ExploredRun a b)
...
$ jacquard lookup trace.each-followed
trace.each-followed : (List TraceEvent, TraceMatch, TraceMatch, Text) ->{} TraceAnswer
...
$ jacquard lookup OpAnswered
OpAnswered : (Text, Text) ->{} TraceMatch  (constructor)
```

`explore.traced(world, body)` explores like `explore.all` and records, per
execution, each operation of `body` that reached `world`, with its answer, in
order.
`trace.each-followed(trace, pattern, by, what)` holds when every `pattern`
event has a `by` event after it; `trace.check` asks it of every execution.
Answers are spelled as `debug.inspect` does: `None` is `"none"`.

```sh
cat >> thermostat-test.jac <<'EOF'
fail-safe(trace) =
  trace.each-followed(trace, OpAnswered("read", "none"), OpCalled("heater-off"),
    "no signal and the heater is not switched off")
fail-safe-explored : Test
fail-safe-explored =
  Case("the heater is switched off after a lost signal", fn () ->
    trace.check(explore.traced(plant-world, fn () -> step("hall")),
      "fail safe", fail-safe))
EOF
```

## 5. Find the failing execution

```text
$ jacquard test --no-cache thermostat.jac thermostat-test.jac
FAIL fail-safe-explored/the heater is switched off after a lost signal (5 executions explored, complete)
  - fail safe: on path [read=0,read=2]: no signal and the heater is not switched off: read("hall") = none; trace: read("hall") = some(16) ; heater-on("hall") = () ; read("hall") = none
PASS step-explored/step answers heating or off on every reading (1 check, 5 executions explored, complete)
1 passed, 1 failed, 0 skipped, 0 refused
```

The run exits 1. The path names each choice `site=index`, from 0: first
`Some(16)`, then `None`; then come the breaking event and the whole trace.

## 6. Review the fix against the old version

The fix switches the heater off when the second reading is lost; both tests
pass on it (`2 passed`). `jacquard review branches` explores two versions
under one model and pairs executions that took the same outcomes. The model,
inputs and exception terms go in a cases file; nothing checks that `plant`
stays equal to `plant-world`.

```sh
sed 's/| None -> "heating"/| None -> { heater-off(room); "off" }/' thermostat.jac > thermostat-v2.jac
jacquard test --no-cache --strict thermostat-v2.jac thermostat-test.jac
cat > cases.jac <<'EOF'
plant(body) =
  handle body() {
    | return v -> v
    | read(_) resume k -> k(explore.branch("read", [Some(16), Some(23), None]))
    | heater-on(_) resume k -> k(())
    | heater-off(_) resume k -> k(())
  }
rooms = ["hall"]
lost = None
heating = "heating"
off = "off"
EOF
review() { jacquard review branches --old thermostat.jac --new thermostat-v2.jac --cases cases.jac --entry step --model plant --domain rooms "$@"; }
```

```text
$ review --report review.txt > review.out
$ cat review.out
...
  agree=4 allowed=0 differ-decision=1 differ-effect=0 ...
  witness differ kind=decision: old execution 2, new execution 2, share 1/9
    old: read#1=some(16), read#2=none | returned "heating" | read("hall") ; heater-on("hall") ; read("hall")
    new: read#1=some(16), read#2=none | returned "off" | read("hall") ; heater-on("hall") ; read("hall") ; heater-off("hall")
...
result: 1 condition(s) differ
```

With no exception the review exits 1; the witness is the path the test found
(`read#2` is occurrence 2 of site `read`). The intended change needs two
declarations, each limited to that condition by `@OUTCOME@OCCURRENCE@SITE`
(`lost` is a cases-file term): the new side may call `heater-off`, and the
answer may go from `heating` to `off`.

```text
$ review --allow-insert new:heater-off@lost@2@read --allow-value heating:off@lost@2@read > allowed.out
$ cat allowed.out
...
  agree=4 allowed=1 differ-decision=0 differ-effect=0 ...
  exception 0 used by 1 pair(s): allow insert side=new operation=heater-off when site="read" occurrence=2 outcome=none
  exception 1 used by 1 pair(s): allow value old="heating" new="off" when site="read" occurrence=2 outcome=none
...
result: within this scope nothing differs: of 5 condition(s) in 1 case(s), 4 agree, 1 are declared exceptions and 0 are excluded by the model
```

The review exits 0. An insert exception removes every event of its operation
on that side ([design](../designs/observable-branches.md) section 6), so the
heater has two operations: with one `heater(Bool)`, the new side's
`heater(true)` would go too and the traces would still differ.

## 7. Export the witness as a regression

```text
$ review --replay review.txt --case 0 --witness 2:2 --expect new -o regression.jac
$ jacquard test --no-cache thermostat-v2.jac cases.jac regression.jac
PASS branch-review-...-case0-old2-new2-as-new/step: branch review case 0, witness 2:2 (1 check, 1 execution explored, complete)
1 passed, 0 failed, 0 skipped, 0 refused
$ jacquard test --no-cache thermostat.jac cases.jac regression.jac
FAIL branch-review-...-case0-old2-new2-as-new/step: branch review case 0, witness 2:2 (1 execution explored, complete)
  - step returned something else in the recorded condition
0 passed, 1 failed, 0 skipped, 0 refused
```

The export prints nothing; the last command exits 1. `2:2` are the execution
numbers on the `witness` line; `--expect new` pins the new version's answer and calls.
The Case replays the recorded choices and explores nothing else. Its name
holds the review's identity, shown here as `...`; appending a line to a
source file or to the cases file gives a different one. `-o` must end in
`.jac` ([behavior-review.md](../behavior-review.md) 10.1).

## 8. Partial results

A capped exploration in a test fails rather than return a partial list.
`explore.up-to(3, ...)` meets a tree of five:

```sh
cat > capped-test.jac <<'EOF'
capped-runs() = explore.up-to(3, fn () -> plant-world(fn () -> step("hall")))
capped-explored : Test
capped-explored = Case("step, stopped after 3 executions", fn () ->
  check.true(list.all?(capped-runs(), known?), "known answer"))
EOF
```

```text
$ jacquard test --no-cache thermostat-v2.jac thermostat-test.jac capped-test.jac
FAIL capped-explored/step, stopped after 3 executions (3 executions explored, capped)
  ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 3 executions, before every outcome was explored)
...
FAIL 1 exploration stopped at the execution limit during this run (E0905)
```

The run exits 1. A capped review keeps what it explored, reports how much is
missing, and exits 2:

```text
$ review --allow-insert new:heater-off@lost@2@read --allow-value heating:off@lost@2@read --max-executions 3 > partial.out
$ cat partial.out
...
  conditions compared: 3, covered 1/3 unexplored side=old share=2/3 unexplored side=new share=2/3
...
status: exhaustive-incomplete
result: no difference found, but the review is not conclusive: 0 condition(s) failed, unmatched or inconclusive, 1 case(s) not complete, 0 not run
```

## Limits

- Only the outcomes you listed were explored: 16, 23 or none. A reading of
  20, where `cold?` changes its answer, was never tried.
- Only the sites you named choose; the heater always switches in this model.
- One input, the room `"hall"`, was checked. Timing was not modeled.
- The trace property asks for some `heater-off` after a lost reading. A
  version that switched the heater off and then on again would pass it.
- The exported regression checks the answer and the ordered calls and
  arguments in one recorded condition. The trace test still matters for
  every other condition. Neither checks the physical heater.
- Nothing is said about the real thermostat: the model is your claim about it.
