Replaying a counterexample and keeping it as a regression (REV.6). Two sources of
counterexamples: a failing path of an exploring test, and a witness of `review branches`.

  $ export JACQUARD_PRELUDE=$PWD/../../prelude NO_COLOR=1

A failing path of an exploring test
-----------------------------------

The model and the two callers of test/cli/trace-queries.t. `hasty` pays again after a timeout
without looking up; the exploring check finds it and names the path.

  $ cat > lib.jac <<'EOF'
  > type Reply = | Accepted | Rejected | Timeout
  > type Standing = | Applied | NotApplied
  > multi effect Pay where {
  >   pay : (Text, Int) -> Reply
  >   lookup : (Text) -> Standing
  > }
  > service(body) = handle body() {
  >   | return v -> v
  >   | pay(key, amount) resume k -> k(explore.branch($"pay:{key}", [Accepted, Rejected, Timeout]))
  >   | lookup(key) resume k -> k(explore.branch($"lookup:{key}", [Applied, NotApplied]))
  > }
  > careful(key, amount) = match pay(key, amount) {
  >   | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> match pay(key, amount) { | Accepted -> "paid" | _ -> "gave up" } }
  >   | Accepted -> "paid"
  >   | Rejected -> "refused"
  > }
  > hasty(key, amount) = match pay(key, amount) {
  >   | Timeout -> match pay(key, amount) { | Accepted -> "paid" | _ -> "gave up" }
  >   | Accepted -> "paid"
  >   | Rejected -> "refused"
  > }
  > keyed = [("pay", 0), ("lookup", 0)]
  > checked(trace) = trace.per-key(trace, keyed, fn (events) ->
  >   trace.separated(events, OpCalled("pay"), OpCalled("lookup"), "pay again with no lookup between"))
  > EOF
  $ cp ../../demos/worlds/replay/along.jac .
  $ suite() { cat lib.jac along.jac "$1" > suite.jac; jacquard test --no-cache suite.jac; }
  $ cat > found.jac <<'EOF'
  > bad : Test
  > bad = Case("hasty looks up before paying again", fn () ->
  >   trace.check(explore.traced(fn (b) -> service(b), fn () -> hasty("k", 5)), "lookup before paying again", checked))
  > EOF
  $ suite found.jac
  FAIL bad/hasty looks up before paying again (5 executions explored, complete)
    - lookup before paying again: on path [pay:k=2,pay:k=0]: key "k": pay again with no lookup between: pay("k", 5) = accepted; trace: pay("k", 5) = timeout ; pay("k", 5) = accepted
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]

The path is `pay:k=2,pay:k=0`: written as a list, `along` makes exactly those choices, in that
order, and the same property fails on the one run it gives. Nothing else is explored.

  $ cat > replayed.jac <<'EOF'
  > replayed : Test
  > replayed = Case("hasty, down the failing path", fn () ->
  >   trace.check(on-path(explore.traced(along([("pay:k", 2), ("pay:k", 0)], fn (b) -> service(b)), fn () -> hasty("k", 5))), "lookup before paying again", checked))
  > EOF
  $ suite replayed.jac
  FAIL replayed/hasty, down the failing path (1 execution explored, complete)
    - lookup before paying again: on path []: key "k": pay again with no lookup between: pay("k", 5) = accepted; trace: pay("k", 5) = timeout ; pay("k", 5) = accepted
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]

The corrected caller asks the model something else after the timeout, so it leaves that path
at its second choice; the replay says where and judges nothing. Down a path of its own it holds.

  $ cat > changed.jac <<'EOF'
  > same-path : Test
  > same-path = Case("careful, down hasty's failing path", fn () ->
  >   trace.check(on-path(explore.traced(along([("pay:k", 2), ("pay:k", 0)], fn (b) -> service(b)), fn () -> careful("k", 5))), "lookup before paying again", checked))
  > own-path : Test
  > own-path = Case("careful, down a path of its own", fn () ->
  >   trace.check(on-path(explore.traced(along([("pay:k", 2), ("lookup:k", 1), ("pay:k", 0)], fn (b) -> service(b)), fn () -> careful("k", 5))), "lookup before paying again", checked))
  > EOF
  $ suite changed.jac
  PASS own-path/careful, down a path of its own (1 check, 1 execution explored, complete)
  FAIL same-path/careful, down hasty's failing path (1 execution explored, complete)
    - left the recorded path after 1 choice(s): the record chose at pay:k, and the run met lookup:k
  1 passed, 1 failed, 0 skipped, 0 refused
  [1]

The other ways a run can leave the record: a choice the record does not have, an outcome the
choice no longer offers, and a run that ends before the path does.

  $ cat > drift.jac <<'EOF'
  > replay(path) = on-path(explore.traced(along(path, fn (b) -> service(b)), fn () -> hasty("k", 5)))
  > unrecorded : Test
  > unrecorded = Case("a choice the record does not have", fn () -> { let runs = replay([("pay:k", 2)]); () })
  > no-outcome : Test
  > no-outcome = Case("an outcome that is not offered", fn () -> { let runs = replay([("pay:k", 7)]); () })
  > early : Test
  > early = Case("the run ends first", fn () -> { let runs = replay([("pay:k", 0), ("pay:k", 0)]); () })
  > crashed : Test
  > crashed = Case("a run that fails before it returns", fn () -> {
  >   let runs = on-path(explore.traced(along([("pay:k", 2), ("pay:k", 0)], fn (b) -> service(b)), fn () -> { let r = pay("k", 5); text.from-int(div(1, 0)) })); () })
  > judged : Test
  > judged = Case("off the path the property is not judged", fn () ->
  >   trace.check(replay([("pay:k", 2)]), "lookup before paying again", checked))
  > EOF
  $ suite drift.jac
  FAIL crashed/a run that fails before it returns (1 execution explored, complete)
    - the run failed before the world returned, so the replay cannot tell whether it followed the whole recorded path
  FAIL early/the run ends first (1 execution explored, complete)
    - left the recorded path after 1 choice(s): the run ended, and the next recorded choice was at pay:k
  FAIL judged/off the path the property is not judged (1 execution explored, complete)
    - left the recorded path after 1 choice(s): the run met choice pay:k, and the record has no further choice
  FAIL no-outcome/an outcome that is not offered (1 execution explored, complete)
    - left the recorded path after 0 choice(s): choice pay:k no longer offers outcome 7
  FAIL unrecorded/a choice the record does not have (1 execution explored, complete)
    - left the recorded path after 1 choice(s): the run met choice pay:k, and the record has no further choice
  0 passed, 5 failed, 0 skipped, 0 refused
  [1]

A witness of a branch review
----------------------------

The fixtures of test/cli/review-branches.t: the new version asks after a timeout.

  $ cat > service.jac <<'EOF'
  > type Reply = | Accepted | Rejected | Timeout
  > type Standing = | Applied | NotApplied
  > multi effect Pay where {
  >   pay : (Text) -> Reply
  >   lookup : (Text) -> Standing
  > }
  > type Hidden = | Done | Refused | LostBefore | LostAfter
  > reply-of(h) = match h { | Done -> Accepted | Refused -> Rejected | LostBefore -> Timeout | LostAfter -> Timeout }
  > applies?(h) = match h { | Done -> True | LostAfter -> True | Refused -> False | LostBefore -> False }
  > service(site, outcomes, body) = (handle body() {
  >   | return v -> fn (applied) -> v
  >   | pay(key) resume k -> fn (applied) -> {
  >       let h = explore.branch(site(key), outcomes)
  >       k(reply-of(h))(if applies?(h) then Cons(key, applied) else applied)
  >     }
  >   | lookup(key) resume k -> fn (applied) ->
  >       k(if list.contains?(applied, key, text.eq) then Applied else NotApplied)(applied)
  > })([])
  > EOF
  $ echo 'keyed(body) = service(fn (key) -> $"pay:{key}", [Done, Refused, LostBefore, LostAfter], body)' > model.jac
  $ echo 'keyed(body) = service(fn (key) -> $"pay:{key}", [Done, Refused], body)' > narrow-model.jac
  $ version() { cat service.jac "${MODEL:-model.jac}" - > "$1"; }
  $ version old.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ version new.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> "declined" }
  >   }
  > EOF
  $ version respelled.jac <<'EOF'
  > charge(key) = {
  >   let reply = pay(key)
  >   match reply {
  >     | Timeout -> match lookup(key) { | NotApplied -> "declined" | Applied -> "paid" }
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >   }
  > }
  > EOF
  $ version retry.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> match pay(key) { | Accepted -> "paid" | _ -> "unknown" } }
  > EOF
  $ MODEL=narrow-model.jac version narrow-old.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ MODEL=narrow-model.jac version narrow.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> "declined" }
  >   }
  > EOF
  $ cat > cases.jac <<'EOF'
  > keys = ["a", "b"]
  > EOF
  $ review() { jacquard review branches "$@" > out.txt 2>&1; echo "exit:$?" >> out.txt; cat out.txt; }
  $ two() { old=$1; new=$2; shift 2; review --old "$old" --new "$new" --cases cases.jac --entry charge --model keyed --domain keys "$@"; }
  $ two old.jac new.jac --report differ.txt | grep "witness\|^result\|^exit"
    witness differ kind=decision: old execution 2, new execution 2, share 1/4
    witness differ kind=decision: old execution 2, new execution 2, share 1/4
  result: 4 condition(s) differ
  exit:1
  $ grep -A9 "^witness" differ.txt | head -24
  witness old=2 new=2 differ kind=decision
  old-choices 1
  site 5
  pay:a
  occurrence 1 index 2
  old-run 405
  exploration-trace-v1
  policy a9e4cff5d4dd7a3176a3a77a6ce702b85a224f49b7deb7af171f46e88f505afc
  status complete
  executions 1
  --
  witness old=2 new=2 differ kind=decision
  old-choices 1
  site 5
  pay:b
  occurrence 1 index 2
  old-run 405
  exploration-trace-v1
  policy a9e4cff5d4dd7a3176a3a77a6ce702b85a224f49b7deb7af171f46e88f505afc
  status complete
  executions 1

Strict replay
-------------

Replay takes the files and names the report was made from, and one witness by the execution
numbers of its line. Each version makes the choices the report records for it, in order, and
nothing else; the witness is reproduced when both traces equal the recorded ones byte for byte
and the pair has the recorded verdict. It reads no network and no cache.

  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2
  replay of case 0 ("a"), witness 2:2
    old: pay:a#1=lost-before | returned "unknown" | pay("a")
    new: pay:a#1=lost-before | returned "declined" | pay("a") ; lookup("a")
  verdict: differ kind=decision (recorded: differ kind=decision)
  reproduced: both versions made the recorded choices and gave the recorded traces
  exit:0

The request must be the recorded one. An edited version, another model, another policy,
another input for the case and another scope are each refused, naming the line of the request
that differs, before anything runs.

  $ two old.jac respelled.jac --replay differ.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the files and names given do not make the request the report records: line 2 of the request they make is `entry old=88d0f6e74832c3ff42c6f21d4e697127d448b4c2f5ca319de8b3be1fbbfeb43d new=99a52c6a909488240156adcb3963c73fcfa907504...`
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ two narrow-old.jac narrow.jac --replay differ.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the files and names given do not make the request the report records: line 3 of the request they make is `model old=0e96c14c932281f54482a9417a4f035328c74ee442e98f3efd8ea6276212d765 new=0e96c14c932281f54482a9417a4f035328c74ee44...`
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ printf 'jacquard-observation-policy format=1\nresult=compare field-bytes=4096 interface=none\nunlisted=ignore\noperations=0\n' > blind.policy
  $ two old.jac new.jac --policy blind.policy --replay differ.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the files and names given do not make the request the report records: line 6 of the request they make is `policy eef8379e028ca7c6a545f02a1a488a04d472267cdec3162ade1d623e1a5cc8f6`
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ cp cases.jac cases.saved && echo 'keys = ["z", "b"]' > cases.jac
  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the files and names given do not make the request the report records: line 5 of the request they make is `"z"`
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ cp cases.saved cases.jac
  $ two old.jac new.jac --skip pay:0 --replay differ.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the files and names given do not make the request the report records: line 7 of the request they make is `question operation=e2c95bef5f843a83a9a6cf64c4b1aead0c28cf95f347ff5268e6752f97a1c213 skip=0`
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3

The budgets and the mode come from the report, so other flags for them change nothing.

  $ two old.jac new.jac --fuel 5 --max-executions 1 --replay differ.txt --case 0 --witness 2:2 | tail -2
  reproduced: both versions made the recorded choices and gave the recorded traces
  exit:0

A case, a witness or a report that is not there, and a report that is not what the command
writes:

  $ two old.jac new.jac --replay differ.txt --case 7 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the report has no case 7 (it declares 2)
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ two old.jac new.jac --replay differ.txt --case 0 --witness 0:0
  error[E1018]: A behavior review report cannot be replayed
    Cause: case 0 has no witness 0:0; its witnesses (old:new) are: 2:2
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ two old.jac new.jac --replay missing.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: cannot read missing.txt: missing.txt: No such file or directory
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ head -c 400 differ.txt > cut.txt
  $ two old.jac new.jac --replay cut.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the report cannot be read: the report ends early
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ echo "extra" | cat differ.txt - > longer.txt
  $ two old.jac new.jac --replay longer.txt --case 0 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: the report cannot be read: there is text after the exit line
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3
  $ two old.jac new.jac --replay differ.txt --witness 2:2
  error[E1015]: A behavior review's run options are invalid
    Cause: --replay needs --case N
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3
  $ two old.jac new.jac --replay differ.txt --case 0
  error[E1015]: A behavior review's run options are invalid
    Cause: --replay needs --witness OLD:NEW, two execution numbers of a witness line
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3
  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --report again.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: --report cannot be combined with --replay
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3
  $ two old.jac new.jac --case 0
  error[E1015]: A behavior review's run options are invalid
    Cause: --case, --witness, --expect and -o belong to --replay REPORT
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3

A case the review did not reach has nothing to replay. Here the fuel runs out in case 0.

  $ two old.jac new.jac --fuel 200 --report spent.txt | grep "^case\|^exit"
  case 0 ("a"): incomplete
  case 1 ("b"): not run, a version's fuel was spent
  exit:2
  $ two old.jac new.jac --replay spent.txt --case 1 --witness 2:2
  error[E1018]: A behavior review report cannot be replayed
    Cause: case 1 was not run: there is nothing to replay
    Next step: Pass the unchanged report with the same version files, cases file, policy and names it was made from, and a case the report ran.
  exit:3

A report whose recorded choices were edited still parses, and is not reproduced: the replay
names the first thing that differs. Here the old side's recorded outcome is changed from the
lost reply to a refusal, then to an outcome the model does not offer, and then a choice is
recorded that the run never meets.

  $ sed '0,/^occurrence 1 index 2$/s//occurrence 1 index 1/' differ.txt > edited.txt
  $ two old.jac new.jac --replay edited.txt --case 0 --witness 2:2
  replay of case 0 ("a"), witness 2:2
    old: pay:a#1=refused | returned "declined" | pay("a")
    new: pay:a#1=lost-before | returned "declined" | pay("a") ; lookup("a")
  verdict: none (recorded: differ kind=decision)
  not reproduced: the old version: the run made the recorded choices and its trace differs from the record at line 8: `occurrence 1 index 1 of 4 asked-by 0`
  exit:1
  $ sed '0,/^occurrence 1 index 2$/s//occurrence 1 index 9/' differ.txt > edited.txt
  $ two old.jac new.jac --replay edited.txt --case 0 --witness 2:2
  replay of case 0 ("a"), witness 2:2
    old: no execution
    new: pay:a#1=lost-before | returned "declined" | pay("a") ; lookup("a")
  verdict: none (recorded: differ kind=decision)
  not reproduced: the old version: at choice 1 of 1, the record took outcome 9 of pay:a#1, which now offers 4
  exit:1
  $ sed '0,/^occurrence 1 index 2$/s//occurrence 2 index 2/' differ.txt > edited.txt
  $ two old.jac new.jac --replay edited.txt --case 0 --witness 2:2
  replay of case 0 ("a"), witness 2:2
    old: no execution
    new: pay:a#1=lost-before | returned "declined" | pay("a") ; lookup("a")
  verdict: none (recorded: differ kind=decision)
  not reproduced: the old version: at choice 1 of 1, the record chose at pay:a#2, and the run met pay:a#1
  exit:1

Export
------

`--expect SIDE -o FILE` replays the witness and, when it is reproduced, writes one Case that
makes that side's recorded choices and checks that the entry returns what that side returned.
The reviewer names the side; without `--expect` nothing is written.

  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 -o fix.jac
  error[E1015]: A behavior review's run options are invalid
    Cause: -o needs --expect old or --expect new: the side whose result the regression pins is the reviewer's choice
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3
  $ test -e fix.jac || echo "nothing written"
  nothing written
  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --expect both -o fix.jac
  error[E1015]: A behavior review's run options are invalid
    Cause: --expect "both": the side is old or new
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3
  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --expect new
  error[E1015]: A behavior review's run options are invalid
    Cause: --expect needs -o FILE for the exported case
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3
  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --expect new -o fix.jac
  exit:0
  $ cat fix.jac
  -- Regression case exported by `jacquard review branches --replay`.
  -- From case 0, witness 2:2 (differ kind=decision) of branch review c29f747537ed4fbb3dad64d2bc5b61b38c13d19a66b4f408654dd0884d3e6ac7.
  -- It pins the new version's result in the one condition that execution met; --expect new chose that side.
  -- It checks the ordered operation names and arguments. Responses and model state are not pinned.
  -- It makes the recorded choices in order and explores nothing else. If the code or the
  -- model no longer meets those choices, or offers another outcome there, it fails and
  -- names the first step that differs.
  -- Run: jacquard test <the version> "cases.jac" <this file>
  branch-review-rc29f747537ed-case0-old2-new2-as-new-pick(items, n) = match items {
    | Nil -> None
    | Cons(x, rest) -> if eq(n, 0) then Some(x) else branch-review-rc29f747537ed-case0-old2-new2-as-new-pick(rest, sub(n, 1))
  }
  branch-review-rc29f747537ed-case0-old2-new2-as-new-along(path, world) = fn (entry) -> (handle world(entry) {
    | return value -> fn (step, rest) -> match rest {
        | Nil -> (Some(value), "")
        | Cons((site, _, _), _) -> (None, $"the run ended after {text.from-int(step)} recorded choice(s); the next recorded choice was at {site}")
      }
    | explore.branch(site, outcomes) resume k -> fn (step, rest) -> match rest {
        | Nil -> (None, $"after {text.from-int(step)} recorded choice(s) the run met choice {site}, and the record has no further choice")
        | Cons((wanted, index, shown), more) ->
            if text.eq?(wanted, site) then
              match branch-review-rc29f747537ed-case0-old2-new2-as-new-pick(outcomes, index) {
                | Some(outcome) ->
                    if text.eq?(debug.inspect(outcome), shown) then k(outcome)(add(step, 1), more)
                    else (None, $"after {text.from-int(step)} recorded choice(s), outcome {text.from-int(index)} of choice {site} is now {debug.inspect(outcome)}, and the record took {shown}")
                | None -> (None, $"after {text.from-int(step)} recorded choice(s), choice {site} no longer offers outcome {text.from-int(index)}")
              }
            else (None, $"after {text.from-int(step)} recorded choice(s) the record chose at {wanted}, and the run met {site}")
      }
  })(0, path)
  branch-review-rc29f747537ed-case0-old2-new2-as-new : Test
  branch-review-rc29f747537ed-case0-old2-new2-as-new = Case("charge: branch review case 0, witness 2:2", fn () -> {
    let problem = match explore.traced(branch-review-rc29f747537ed-case0-old2-new2-as-new-along([("pay:a", 2, "lost-before")], keyed), fn () -> charge("a")) {
      | Cons(ExploredRun(RunReturned("declined"), Some((Some(_), _)), _, events), Nil) -> if list-eq-with(eq.for-pair(text.eq, eq.for-list(text.eq)), list.map(events, fn (event) -> match event { | TraceEvent(op, args, _) -> (op, args) }), [("pay", ["\"a\""]), ("lookup", ["\"a\""])]) then "" else "the modeled calls or their arguments changed"
      | Cons(ExploredRun(_, Some((None, why)), _, _), Nil) -> why
      | Cons(ExploredRun(RunReturned(_), _, _, _), Nil) -> "charge returned something else in the recorded condition"
      | Cons(ExploredRun(RunFailed(code), _, _, _), Nil) -> text.join("charge failed in the recorded condition with ", code)
      | _ -> "the recorded condition did not give one finished run"
    }
    check.true(text.eq?(problem, ""), problem)
  })

It is run with a version and the cases file. Pinned to the new version's answer it passes on the
new version and on a respelling that behaves the same, and fails on the old one.

  $ jacquard test --no-cache new.jac cases.jac fix.jac
  PASS branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 check, 1 execution explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused
  $ jacquard test --no-cache respelled.jac cases.jac fix.jac
  PASS branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 check, 1 execution explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused
  $ jacquard test --no-cache old.jac cases.jac fix.jac
  FAIL branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 execution explored, complete)
    - charge returned something else in the recorded condition
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]

Pinned to the old version's answer instead, it is the other way round: the reviewer decides
which behavior is intended, and the tool never picks the buggy one for them.

  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --expect old -o keep.jac
  exit:0
  $ jacquard test --no-cache old.jac cases.jac keep.jac
  PASS branch-review-rc29f747537ed-case0-old2-new2-as-old/charge: branch review case 0, witness 2:2 (1 check, 1 execution explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused
  $ jacquard test --no-cache new.jac cases.jac keep.jac
  FAIL branch-review-rc29f747537ed-case0-old2-new2-as-old/charge: branch review case 0, witness 2:2 (1 execution explored, complete)
    - charge returned something else in the recorded condition
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]

On code or a model that no longer meets the recorded choices the Case fails and names the first
step that differs: a version that pays again meets a choice the record does not have, and a
model that no longer offers the lost reply cannot take the recorded outcome.

  $ jacquard test --no-cache retry.jac cases.jac fix.jac
  FAIL branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 execution explored, complete)
    - after 1 recorded choice(s) the run met choice pay:a, and the record has no further choice
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]
  $ jacquard test --no-cache narrow.jac cases.jac fix.jac
  FAIL branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 execution explored, complete)
    - after 0 recorded choice(s), choice pay:a no longer offers outcome 2
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]

A model that offers another outcome at the recorded position is drift too: the Case pins each
outcome, not only its position, so it does not pass on the old code under a reordered model.

  $ echo 'keyed(body) = service(fn (key) -> $"pay:{key}", [Done, LostBefore, Refused, LostAfter], body)' > swap-model.jac
  $ MODEL=swap-model.jac version swapped.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ jacquard test --no-cache swapped.jac cases.jac fix.jac
  FAIL branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 execution explored, complete)
    - after 0 recorded choice(s), outcome 2 of choice pay:a is now refused, and the record took lost-before
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]

Two exported files in one run are two Cases.

  $ jacquard test --no-cache new.jac cases.jac keep.jac fix.jac
  PASS branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 check, 1 execution explored, complete)
  FAIL branch-review-rc29f747537ed-case0-old2-new2-as-old/charge: branch review case 0, witness 2:2 (1 execution explored, complete)
    - charge returned something else in the recorded condition
  1 passed, 1 failed, 0 skipped, 0 refused
  [1]

The exported file is surface source, so its name must end in `.jac`: the test command reads the
syntax from the name.

  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --expect new -o fix.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: -o "fix.txt": the exported case is surface source, and `jacquard test` reads the syntax from the name, so the file must end in .jac
    Next step: Replay with --replay REPORT --case N --witness OLD:NEW, and add --expect old or --expect new with -o FILE to export a regression.
  exit:3
  $ test -e fix.txt || echo "nothing written"
  nothing written

A failing test that the version itself holds does not stop the export: the Case's own result
decides.

  $ { cat old.jac; echo 'known-bug : Test'; echo 'known-bug = Case("a known bug", fn () -> check.true(False, "known bug"))'; } > old-tested.jac
  $ two old-tested.jac new.jac --report tested.txt | grep "^exit"
  exit:1
  $ two old-tested.jac new.jac --replay tested.txt --case 0 --witness 2:2 --expect old -o kept.jac
  exit:0
  $ jacquard test --no-cache old-tested.jac cases.jac kept.jac
  PASS branch-review-rdd1e1eadc4cd-case0-old2-new2-as-old/charge: branch review case 0, witness 2:2 (1 check, 1 execution explored, complete)
  FAIL known-bug/a known bug
    - known bug
  1 passed, 1 failed, 0 skipped, 0 refused
  [1]

A file name that looks like an option is still a file name: the check reads it and nothing else.

  $ cp new.jac ./--report=victim.txt.jac
  $ echo precious > victim.txt.jac
  $ jacquard review branches --old old.jac --new=--report=victim.txt.jac --cases cases.jac --entry charge --model keyed --domain keys --replay differ.txt --case 0 --witness 2:2 --expect new -o odd.jac > /dev/null 2>&1; echo "exit:$?"
  exit:0
  $ cat victim.txt.jac
  precious
  $ jacquard test --no-cache -- --report=victim.txt.jac cases.jac odd.jac
  PASS branch-review-rc29f747537ed-case0-old2-new2-as-new/charge: branch review case 0, witness 2:2 (1 check, 1 execution explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused

The output file is never replaced.

  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --expect new -o fix.jac
  error[E1301]: Export destination already exists
    Cause: exported case output fix.jac already exists; choose a new path or remove it explicitly
    Next step: Correct the export path or input and try again.
  exit:1

What export refuses
-------------------

A witness that is not reproduced, and a policy that does not record results: a value the
policy hides never reaches an exported file.

  $ two old.jac new.jac --replay edited.txt --case 0 --witness 2:2 --expect new -o no.jac
  error[E1019]: A behavior review case cannot be exported
    Cause: the witness does not replay as the report records: the old version: at choice 1 of 1, the record chose at pay:a#2, and the run met pay:a#1
    Next step: Export a case that replays, ran to a result in the new version, and whose result the policy compares in full; pin other cases by hand.
  exit:3
  $ printf 'jacquard-observation-policy format=1\nresult=ignore field-bytes=4096 interface=none\nunlisted=record arguments=all result=compare output=compare\noperations=0\n' > noresult.policy
  $ two old.jac new.jac --policy noresult.policy --report quiet.txt | grep "witness\|^exit"
    witness differ kind=effect: old execution 2, new execution 2, share 1/4
    witness differ kind=effect: old execution 2, new execution 2, share 1/4
  exit:1
  $ grep -c '"declined"\|"unknown"' quiet.txt
  0
  [1]
  $ W=$(grep -m1 "^witness" quiet.txt | sed 's/witness old=\([0-9]*\) new=\([0-9]*\).*/\1:\2/')
  $ two old.jac new.jac --policy noresult.policy --replay quiet.txt --case 0 --witness "$W" | tail -2
  reproduced: both versions made the recorded choices and gave the recorded traces
  exit:0
  $ two old.jac new.jac --policy noresult.policy --replay quiet.txt --case 0 --witness "$W" --expect new -o no.jac
  error[E1019]: A behavior review case cannot be exported
    Cause: the policy does not record results, so there is nothing to pin
    Next step: Export a case that replays, ran to a result in the new version, and whose result the policy compares in full; pin other cases by hand.
  exit:3

An outcome the Case would pin is held to the same rule. Here the policy clips fields to 10
bytes: the results fit, the outcome `lost-before` does not, and nothing is written.

  $ printf 'jacquard-observation-policy format=1\nresult=compare field-bytes=10 interface=none\nunlisted=record arguments=all result=compare output=compare\noperations=0\n' > clip.policy
  $ two old.jac new.jac --policy clip.policy --report clip.txt | grep "^exit"
  exit:1
  $ two old.jac new.jac --policy clip.policy --replay clip.txt --case 0 --witness 2:2 --expect new -o no.jac
  error[E1019]: A behavior review case cannot be exported
    Cause: the policy does not record the outcome taken at choice pay:a in full, so it cannot be written
    Next step: Export a case that replays, ran to a result in the new version, and whose result the policy compares in full; pin other cases by hand.
  exit:3
  $ test -e no.jac || echo "nothing written"
  nothing written

Before a Case is written it is run once on the version whose result it pins, and it is not
written if it would not pass there. The review below runs with a larger `--max-events`, and
each execution asks the model 1201 times, more than one execution of a Case may; in the second
pair the entry makes 1000 choices of its own, which a Case answers as calls.

  $ version long-old.jac <<'EOF'
  > spin(n) = if eq(n, 0) then 0 else match lookup("x") { | _ -> spin(sub(n, 1)) }
  > charge(key) = match spin(1200) { | _ -> match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" } }
  > EOF
  $ version long-new.jac <<'EOF'
  > spin(n) = if eq(n, 0) then 0 else match lookup("x") { | _ -> spin(sub(n, 1)) }
  > charge(key) = match spin(1200) { | _ -> match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "lost" } }
  > EOF
  $ two long-old.jac long-new.jac --max-events 2000 --report long.txt | grep "^witness\|^exit"
  exit:1
  $ W=$(grep -m1 "^witness" long.txt | sed 's/witness old=\([0-9]*\) new=\([0-9]*\).*/\1:\2/')
  $ two long-old.jac long-new.jac --replay long.txt --case 0 --witness "$W" | tail -2
  reproduced: both versions made the recorded choices and gave the recorded traces
  exit:0
  $ two long-old.jac long-new.jac --replay long.txt --case 0 --witness "$W" --expect new -o no.jac
  error[E1019]: A behavior review case cannot be exported
    Cause: run on the new version, whose result it pins, the Case would fail (one execution of a Case may ask its model 1000 things and record 128 MiB, and this run had the report's fuel): error[E0905]: An exploration stopped at its execution limit.
             Cause: explore stopped after 0 executions, before every outcome was explored: one execution made more than 1000 calls to the model
             Next step: Explore a smaller tree: fewer outcomes, fewer calls to the model, or a narrower input.
    Next step: Export a case that replays, ran to a result in the new version, and whose result the policy compares in full; pin other cases by hand.
  exit:3
  $ test -e no.jac || echo "nothing written"
  nothing written

  $ version own-old.jac <<'EOF'
  > fill(n) = if eq(n, 0) then 0 else match explore.branch("c", [1]) { | _ -> fill(sub(n, 1)) }
  > charge(key) = match fill(1000) { | _ -> match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" } }
  > EOF
  $ version own-new.jac <<'EOF'
  > fill(n) = if eq(n, 0) then 0 else match explore.branch("c", [1]) { | _ -> fill(sub(n, 1)) }
  > charge(key) = match fill(1000) { | _ -> match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "lost" } }
  > EOF
  $ two own-old.jac own-new.jac --report own.txt | grep "^exit"
  exit:1
  $ W=$(grep -m1 "^witness" own.txt | sed 's/witness old=\([0-9]*\) new=\([0-9]*\).*/\1:\2/')
  $ two own-old.jac own-new.jac --replay own.txt --case 0 --witness "$W" --expect new -o no.jac
  error[E1019]: A behavior review case cannot be exported
    Cause: run on the new version, whose result it pins, the Case would fail (one execution of a Case may ask its model 1000 things and record 128 MiB, and this run had the report's fuel): error[E0905]: An exploration stopped at its execution limit.
             Cause: explore stopped after 0 executions, before every outcome was explored: one execution made more than 1000 calls to the model
             Next step: Explore a smaller tree: fewer outcomes, fewer calls to the model, or a narrower input.
    Next step: Export a case that replays, ran to a result in the new version, and whose result the policy compares in full; pin other cases by hand.
  exit:3
  $ test -e no.jac || echo "nothing written"
  nothing written

The last check is `jacquard test` itself, run on the text before it is written: here the entry
runs an exploration of its own that stops at its limit, which fails any test that contains it.

  $ version capped-old.jac <<'EOF'
  > inner() = explore.up-to(1, fn () -> explore.branch("i", [1, 2]))
  > probe() = explore.traced(fn (e) -> e(), fn () -> inner())
  > charge(key) = match probe() { | _ -> match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" } }
  > EOF
  $ version capped-new.jac <<'EOF'
  > inner() = explore.up-to(1, fn () -> explore.branch("i", [1, 2]))
  > probe() = explore.traced(fn (e) -> e(), fn () -> inner())
  > charge(key) = match probe() { | _ -> match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "lost" } }
  > EOF
  $ two capped-old.jac capped-new.jac --report capped.txt | grep "^exit"
  exit:1
  $ two capped-old.jac capped-new.jac --replay capped.txt --case 0 --witness 2:2 | tail -2
  reproduced: both versions made the recorded choices and gave the recorded traces
  exit:0
  $ two capped-old.jac capped-new.jac --replay capped.txt --case 0 --witness 2:2 --expect new -o no.jac
  error[E1019]: A behavior review case cannot be exported
    Cause: the exported Case does not pass when `jacquard test` runs it with "capped-new.jac" and "cases.jac", the version whose result it pins
    Next step: Pin this case by hand: `jacquard test` cannot run the exported Case on that version (a version file it cannot load, or an exploration inside the entry that stops at a limit).
  exit:3
  $ test -e no.jac || echo "nothing written"
  nothing written

Nor can a file name put a declaration into the exported file: the header quotes it on one line,
and the check asks about the Case by the name export gave it.

  $ printf 'keys = ["a"]\n' > "$(printf 'c\nfoo : Test\nfoo = Case("x", fn () -> check.true(True, "x"))\n-- .jac')"
  $ jacquard review branches --old capped-old.jac --new capped-new.jac --cases "$(printf 'c\nfoo : Test\nfoo = Case("x", fn () -> check.true(True, "x"))\n-- .jac')" --entry charge --model keyed --domain keys --report named.txt > /dev/null; echo "exit:$?"
  exit:1
  $ jacquard review branches --old capped-old.jac --new capped-new.jac --cases "$(printf 'c\nfoo : Test\nfoo = Case("x", fn () -> check.true(True, "x"))\n-- .jac')" --entry charge --model keyed --domain keys --replay named.txt --case 0 --witness 2:2 --expect new -o named.jac > named.out 2>&1; echo "exit:$?"
  exit:3
  $ head -1 named.out
  error[E1019]: A behavior review case cannot be exported
  $ test -e named.jac || echo "nothing written"
  nothing written
  $ two old.jac new.jac --replay differ.txt --case 0 --witness 2:2 --expect new -o quoted.jac
  exit:0
  $ grep "^-- Run" quoted.jac
  -- Run: jacquard test <the version> "cases.jac" <this file>

A side that returned no value has nothing to pin. With equal answers the calls can still differ.

  $ version crash.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> text.from-int(div(1, 0)) }
  > EOF
  $ two old.jac crash.jac --report crash.txt | grep "witness\|^exit"
    witness differ kind=failure: old execution 2, new execution 2, share 1/4
    witness differ kind=failure: old execution 2, new execution 2, share 1/4
  exit:1
  $ W=$(grep -m1 "^witness" crash.txt | sed 's/witness old=\([0-9]*\) new=\([0-9]*\).*/\1:\2/')
  $ two old.jac crash.jac --replay crash.txt --case 0 --witness "$W" --expect new -o no.jac
  error[E1019]: A behavior review case cannot be exported
    Cause: the new version did not return a value in this condition: only a result that was observed is pinned
    Next step: Export a case that replays, ran to a result in the new version, and whose result the policy compares in full; pin other cases by hand.
  exit:3
  $ version chatty.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> match lookup(key) { | _ -> "unknown" } }
  > EOF
  $ two old.jac chatty.jac --report chatty.txt | grep "witness\|^exit"
    witness differ kind=effect: old execution 2, new execution 2, share 1/4
    witness differ kind=effect: old execution 2, new execution 2, share 1/4
  exit:1
  $ W=$(grep -m1 "^witness" chatty.txt | sed 's/witness old=\([0-9]*\) new=\([0-9]*\).*/\1:\2/')
  $ two old.jac chatty.jac --replay chatty.txt --case 0 --witness "$W" --expect new -o extra.jac
  exit:0
  $ jacquard test --strict --no-cache chatty.jac cases.jac extra.jac > new.out
  $ jacquard test --strict --no-cache old.jac cases.jac extra.jac > old.out
  [1]
  $ grep 'modeled calls' old.out
    - the modeled calls or their arguments changed

A changed argument at a single shared choice is itself an effect difference.
Both versions return the same answer. The test must detect either direction.

  $ echo 'keyed(body) = service(fn (key) -> "submit", [Done, Refused], body)' > flat.jac
  $ MODEL=flat.jac version before.jac <<'JAC'
  > charge(key) = { let _ = pay(key); "done" }
  > JAC
  $ MODEL=flat.jac version after.jac <<'JAC'
  > charge(key) = { let _ = pay(text.join(key, "-other")); "done" }
  > JAC
  $ two before.jac after.jac --report arg-diff.txt | grep "witness\|^exit"
    witness differ kind=effect: old execution 0, new execution 0, share 1/2
    witness differ kind=effect: old execution 0, new execution 0, share 1/2
  exit:1
  $ two before.jac after.jac --replay arg-diff.txt --case 0 --witness 0:0 --expect new -o arg-fixed.jac
  exit:0
  $ jacquard test --strict --no-cache after.jac cases.jac arg-fixed.jac > good.out
  $ jacquard test --strict --no-cache before.jac cases.jac arg-fixed.jac > bad.out
  [1]
  $ grep 'modeled calls' bad.out
    - the modeled calls or their arguments changed
  $ two before.jac after.jac --replay arg-diff.txt --case 0 --witness 0:0 --expect old -o original.jac
  exit:0
  $ jacquard test --strict --no-cache before.jac cases.jac original.jac > good.out
  $ jacquard test --strict --no-cache after.jac cases.jac original.jac > bad.out
  [1]
