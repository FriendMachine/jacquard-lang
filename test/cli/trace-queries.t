The `trace.*` functions ask questions about the traces `explore.traced` returns. An answer is
`TraceHolds`, `TraceFails(why)` or `TraceUnclear(why)`: a question that needs a field the trace
does not hold is unclear, never passed or failed (TRACE.3, docs/warp-testing.md §6).

  $ export JACQUARD_PRELUDE=$PWD/../../prelude

A payment service whose reply can be lost. It keeps no state, so it can apply one key twice.

  $ cat > lib.jac <<'EOF'
  > type Reply = | Accepted | Rejected | Timeout
  > type Standing = | Applied | NotApplied
  > multi effect Pay where {
  >   pay : (Text, Int) -> Reply
  >   lookup : (Text) -> Standing
  >   cancel : (Text) -> ()
  > }
  > service(body) = handle body() {
  >   | return v -> v
  >   | pay(key, amount) resume k -> k(explore.branch($"pay:{key}", [Accepted, Rejected, Timeout]))
  >   | lookup(key) resume k -> k(explore.branch($"lookup:{key}", [Applied, NotApplied]))
  >   | cancel(key) resume k -> k(())
  > }
  > careful(key, amount) = match pay(key, amount) {
  >   | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> match pay(key, amount) { | Accepted -> "paid" | _ -> { cancel(key); "gave up" } } }
  >   | Accepted -> "paid"
  >   | Rejected -> "refused"
  > }
  > hasty(key, amount) = match pay(key, amount) {
  >   | Timeout -> match pay(key, amount) { | Accepted -> "paid" | _ -> "gave up" }
  >   | Accepted -> "paid"
  >   | Rejected -> "refused"
  > }
  > twice(key, amount) = { let first = pay(key, amount); let second = pay(key, amount); "paid twice" }
  > backwards(key, amount) = match pay(key, amount) { | Timeout -> { cancel(key); match lookup(key) { | _ -> "gave up" } } | _ -> "done" }
  > runs(hidden, body) = explore.traced-up-to(1000, hidden, fn (b) -> service(b), body)
  > keyed = [("pay", 0), ("lookup", 0), ("cancel", 0)]
  > one-accept(trace) = trace.per-key(trace, keyed, fn (events) ->
  >   trace.at-most(events, OpAnswered("pay", "accepted"), 1, "accepted pay"))
  > checked(trace) = trace.per-key(trace, keyed, fn (events) ->
  >   trace.separated(events, OpCalled("pay"), OpCalled("lookup"), "pay again with no lookup between"))
  > looked-first(trace) = trace.each-preceded(trace, OpCalled("cancel"), OpCalled("lookup"), "cancel with no lookup before")
  > cleaned(trace) = trace.each-followed(trace, OpAnswered("pay", "timeout"), OpCalled("cancel"), "timeout never cancelled")
  > say(label, found) = println($"{label}: {match found { | None -> "holds" | Some(message) -> message }}")
  > EOF
  $ run() {
  >   cat lib.jac > all.jac
  >   echo "$1" >> all.jac
  >   jacquard run --allow console all.jac > out.txt 2>&1
  >   status=$?
  >   grep -v '^()$' out.txt | grep -v '^cons(()'
  >   if [ $status -ne 0 ]; then echo "exit:$status"; fi
  > }

One trace
---------

Reading a single trace: the operation, an argument by position, the response. Field texts are
spelled as `debug.inspect` spells the value, so the text `k` is `"k"` with its quotes.

  $ cat > one.jac <<'EOF'
  > first() = match runs([], fn () -> careful("k", 5)) { | Cons(run, _) -> trace.events(run) | Nil -> [] }
  > last-of(found) = match list.reverse(found) { | Cons(run, _) -> [run] | Nil -> [] }
  > last-events() = match last-of(runs([], fn () -> careful("k", 5))) { | Cons(run, _) -> trace.events(run) | Nil -> [] }
  > field(f) = match f { | FieldShown(text) -> $"shown {text}" | FieldWithheld -> "withheld" | FieldOpaque(marker) -> $"not data {marker}" | FieldMissing -> "missing" }
  > counted(c) = match c { | Some(n) -> text.from-int(n) | None -> "cannot tell" }
  > hidden-events() = match runs([HideArgument("pay", 0)], fn () -> { let a = pay("k", 1); let b = pay("k", 1); "x" }) { | Cons(run, _) -> trace.events(run) | Nil -> [] }
  > answer(a) = match a { | TraceHolds -> "holds" | TraceFails(why) -> $"fails: {why}" | TraceUnclear(why) -> $"unclear: {why}" }
  > EOF
  $ cat one.jac >> lib.jac
  $ run 'println(trace.show(first()))'
  pay("k", 5) = accepted
  $ run 'println(text.join-list(list.map(last-of(runs([], fn () -> careful("k", 5))), trace.path), ""))'
  pay:k=2,lookup:k=1,pay:k=2
  $ run 'println(trace.show(last-events()))'
  pay("k", 5) = timeout ; lookup("k") = not-applied ; pay("k", 5) = timeout ; cancel("k") = ()
  $ run 'list.map(last-events(), fn (e) -> println($"{trace.operation(e)} | {field(trace.argument(e, 0))} | {field(trace.argument(e, 1))} | {field(trace.response(e))}"))'
  pay | shown "k" | shown 5 | shown timeout
  lookup | shown "k" | missing | shown not-applied
  pay | shown "k" | shown 5 | shown timeout
  cancel | shown "k" | missing | shown ()

Counting and selecting. A pattern names an operation, and optionally one argument or the
response.

  $ run 'println(counted(trace.count(last-events(), OpCalled("pay"))))'
  2
  $ run 'println(counted(trace.count(last-events(), OpAnswered("pay", "timeout"))))'
  2
  $ run 'println(counted(trace.count(last-events(), OpCalledWith("pay", 1, "5"))))'
  2
  $ run 'println(counted(trace.count(last-events(), OpCalledWith("pay", 1, "6"))))'
  0
  $ run 'println(trace.show(trace.certain(last-events(), OpCalled("lookup"))))'
  lookup("k") = not-applied
  $ run 'println(answer(trace.occurs(last-events(), OpCalled("cancel"), "cancel")))'
  holds
  $ run 'println(answer(trace.occurs(last-events(), OpCalledWith("pay", 1, "6"), "pay of 6")))'
  fails: pay of 6: never happened

These readers say when they cannot tell. With the key of `pay` withheld, no event certainly
pays `"k"`, and none certainly does not: the count is `None`, `trace.occurs` is unclear, and the
keys and one key's events are `None`. `trace.certain` and `trace.unclear` split the events.

  $ run 'println(trace.show(hidden-events()))'
  pay(<withheld>, 1) = accepted ; pay(<withheld>, 1) = accepted
  $ run 'println(counted(trace.count(hidden-events(), OpCalledWith("pay", 0, "\"k\""))))'
  cannot tell
  $ run 'println(counted(trace.count(hidden-events(), OpCalled("pay"))))'
  2
  $ run 'println(answer(trace.occurs(hidden-events(), OpCalledWith("pay", 0, "\"k\""), "pay of k")))'
  unclear: argument 0 of pay is withheld
  $ run 'println(match trace.keys(hidden-events(), keyed) { | Some(keys) -> text.join-list(keys, ",") | None -> "cannot tell" })'
  cannot tell
  $ run 'println(match trace.for-key(hidden-events(), keyed, "\"k\"") { | Some(events) -> trace.show(events) | None -> "cannot tell" })'
  cannot tell
  $ run 'println(text.from-int(list.length(trace.certain(hidden-events(), OpCalledWith("pay", 0, "\"k\"")))))'
  0
  $ run 'println(text.from-int(list.length(trace.unclear(hidden-events(), OpCalledWith("pay", 0, "\"k\"")))))'
  2

A call the model never answered matches `OpUnanswered`, and its response is missing.

  $ run 'list.map(explore.traced(fn (b) -> handle b() { | return v -> v | pay(key, amount) resume k -> "dropped" | lookup(key) resume k -> k(Applied) | cancel(key) resume k -> k(()) }, fn () -> careful("k", 5)), fn (r) -> println($"{trace.show(trace.events(r))} | unanswered {counted(trace.count(trace.events(r), OpUnanswered("pay")))} | {field(match trace.events(r) { | Cons(e, _) -> trace.response(e) | Nil -> FieldMissing })}"))'
  pay("k", 5) (not answered) | unanswered 1 | missing

`trace.matches` gives the reason an event does not match. A withheld field is not compared: the
event neither matches nor fails to match, it is unclear, and a property that depends on it says so.

  $ run 'println(answer(trace.matches(TraceEvent("pay", ["<withheld>", "5"], Some("accepted")), OpCalledWith("pay", 0, "\"k\""))))'
  unclear: argument 0 of pay is withheld
  $ run 'println(answer(trace.matches(TraceEvent("pay", ["\"k\"", "5"], Some("<withheld>")), OpAnswered("pay", "accepted"))))'
  unclear: the response of pay is withheld
  $ run 'println(answer(trace.matches(TraceEvent("pay", ["<closure>", "5"], Some("accepted")), OpCalledWith("pay", 0, "\"k\""))))'
  unclear: argument 0 of pay is not data (<closure>)
  $ run 'println(answer(trace.matches(TraceEvent("pay", ["\"k\""], Some("accepted")), OpCalledWith("pay", 1, "5"))))'
  fails: argument 1 of pay is absent
  $ run 'println(answer(trace.matches(TraceEvent("pay", ["\"a<b\"", "5"], Some("accepted")), OpCalledWith("pay", 0, "\"a<b\""))))'
  holds
  $ run 'println(answer(trace.matches(TraceEvent("lookup", ["\"k\""], Some("applied")), OpCalled("pay"))))'
  fails: the operation is lookup
  $ run 'println(answer(trace.at-most([TraceEvent("pay", ["\"k\"", "5"], Some("<withheld>"))], OpAnswered("pay", "accepted"), 0, "accepted pay")))'
  unclear: the response of pay is withheld

A field is data when no marker stands outside its quoted texts, so a `<` inside a text is only a
character, in a compound value too; a value holding a marker anywhere is not compared.

  $ run 'println(answer(trace.matches(TraceEvent("pay", ["some(\"a<b\")", "5"], Some("accepted")), OpCalledWith("pay", 0, "some(\"a<b\")"))))'
  holds
  $ run 'println(answer(trace.matches(TraceEvent("pay", ["(\"x\", <closure>)", "5"], Some("accepted")), OpCalledWith("pay", 0, "(\"x\", 1)"))))'
  unclear: argument 0 of pay is not data (("x", <closure>))
  $ run 'println(field(trace.field("(\"a<b\", 1)")))'
  shown ("a<b", 1)
  $ run 'println(field(trace.field("some(<secret>)")))'
  not data some(<secret>)

The other single-event and selecting functions, called directly.

  $ run 'println(trace.show-event(TraceEvent("pay", ["\"k\"", "<withheld>"], None)))'
  pay("k", <withheld>) (not answered)
  $ run 'println(trace.show(trace.unclear([TraceEvent("pay", ["\"k\"", "5"], Some("<withheld>")), TraceEvent("pay", ["\"k\"", "5"], Some("accepted"))], OpAnswered("pay", "accepted"))))'
  pay("k", 5) = <withheld>
  $ run 'println(match trace.for-key(last-events(), keyed, "\"k\"") { | Some(events) -> trace.show(events) | None -> "cannot tell" })'
  pay("k", 5) = timeout ; lookup("k") = not-applied ; pay("k", 5) = timeout ; cancel("k") = ()
  $ run 'println(match trace.key-of(TraceEvent("pay", ["\"k\"", "5"], None), keyed) { | Some(f) -> field(f) | None -> "not a keyed operation" })'
  shown "k"
  $ run 'println(match trace.key-of(TraceEvent("audit", ["\"k\""], None), keyed) { | Some(f) -> field(f) | None -> "not a keyed operation" })'
  not a keyed operation

Combining answers: a failure wins, then an unclear answer; no answers at all hold.

  $ run 'println(answer(trace.both(TraceUnclear("u"), TraceFails("f"))))'
  fails: f
  $ run 'println(answer(trace.both(TraceFails("f"), TraceUnclear("u"))))'
  fails: f
  $ run 'println(answer(trace.both(TraceUnclear("u"), TraceHolds)))'
  unclear: u
  $ run 'println(answer(trace.both(TraceHolds, TraceHolds)))'
  holds
  $ run 'println(answer(trace.all([TraceHolds, TraceUnclear("u"), TraceFails("f"), TraceUnclear("v")])))'
  fails: f
  $ run 'println(answer(trace.all([])))'
  holds

Properties over every execution
-------------------------------

`trace.first-failure` returns the first execution whose trace does not hold, with its path, the
reason and the trace. The careful caller looks up a payment before paying again; the hasty one
does not; `twice` can be accepted twice.

  $ run 'say("careful, one accepted pay per key", trace.first-failure(runs([], fn () -> careful("k", 5)), one-accept))'
  careful, one accepted pay per key: holds
  $ run 'say("careful, lookup before paying again", trace.first-failure(runs([], fn () -> careful("k", 5)), checked))'
  careful, lookup before paying again: holds
  $ run 'say("hasty, lookup before paying again", trace.first-failure(runs([], fn () -> hasty("k", 5)), checked))'
  hasty, lookup before paying again: on path [pay:k=2,pay:k=0]: key "k": pay again with no lookup between: pay("k", 5) = accepted; trace: pay("k", 5) = timeout ; pay("k", 5) = accepted
  $ run 'say("twice, one accepted pay per key", trace.first-failure(runs([], fn () -> twice("k", 5)), one-accept))'
  twice, one accepted pay per key: on path [pay:k=0,pay:k=0]: key "k": accepted pay: 2 times, at most 1 allowed; trace: pay("k", 5) = accepted ; pay("k", 5) = accepted

Order. `backwards` cancels before it looks the payment up, though it does cancel after every
timeout; the hasty caller never cancels.

  $ run 'say("careful, lookup before cancel", trace.first-failure(runs([], fn () -> careful("k", 5)), looked-first))'
  careful, lookup before cancel: holds
  $ run 'say("backwards, lookup before cancel", trace.first-failure(runs([], fn () -> backwards("k", 5)), looked-first))'
  backwards, lookup before cancel: on path [pay:k=2,lookup:k=0]: cancel with no lookup before: cancel("k") = (); trace: pay("k", 5) = timeout ; cancel("k") = () ; lookup("k") = applied
  $ run 'say("backwards, cancel after a timeout", trace.first-failure(runs([], fn () -> backwards("k", 5)), cleaned))'
  backwards, cancel after a timeout: holds
  $ run 'say("hasty, cancel after a timeout", trace.first-failure(runs([], fn () -> hasty("k", 5)), cleaned))'
  hasty, cancel after a timeout: on path [pay:k=2,pay:k=0]: timeout never cancelled: pay("k", 5) = timeout; trace: pay("k", 5) = timeout ; pay("k", 5) = accepted

Executions that did not return
------------------------------

`trace.first-failure` and `trace.check` skip an execution the model excluded, report an
execution that failed at run time as a failure whatever the property (its trace is cut short),
and judge a stopped execution's trace as it stands: its last call is unanswered.

  $ cat > ends.jac <<'EOF'
  > ending(body) = handle body() {
  >   | return v -> Some(v)
  >   | pay(key, amount) resume k -> match explore.branch("how", [1, 2, 3]) {
  >       | 1 -> k(Accepted)
  >       | 2 -> None
  >       | _ -> k(explore.branch("never", list.take([Accepted], 0)))
  >     }
  >   | lookup(key) resume k -> k(Applied)
  >   | cancel(key) resume k -> k(())
  > }
  > answered(trace) = trace.at-most(trace, OpUnanswered("pay"), 0, "pay left unanswered")
  > any(trace) = TraceHolds
  > picky(body) = handle body() {
  >   | return v -> Some(v)
  >   | pay(key, amount) resume k -> match explore.branch("how", [1, 2]) {
  >       | 1 -> k(Accepted)
  >       | _ -> k(explore.branch("never", list.take([Accepted], 0)))
  >     }
  >   | lookup(key) resume k -> k(Applied)
  >   | cancel(key) resume k -> k(())
  > }
  > ends(found) = text.join-list(list.map(found, fn (run) -> match run { | ExploredRun(ended, result, choices, trace) ->
  >   match ended { | RunReturned(v) -> "returned" | RunStopped -> "stopped" | RunFailed(code) -> "failed" | RunExcluded -> "excluded" } }), ",")
  > odd-key() = careful("q\"<", 5)
  > breaks(key) = match pay(key, 5) { | Rejected -> text.from-int(div(1, 0)) | _ -> "fine" }
  > EOF
  $ cat ends.jac >> lib.jac
  $ run 'say("stopped and excluded, any trace", trace.first-failure(explore.traced(ending, fn () -> careful("k", 5)), any))'
  stopped and excluded, any trace: holds
  $ run 'say("stopped, every pay answered", trace.first-failure(explore.traced(ending, fn () -> careful("k", 5)), answered))'
  stopped, every pay answered: on path [how=1]: pay left unanswered: 1 times, at most 0 allowed; trace: pay("k", 5) (not answered)
  $ run 'println(ends(explore.traced(picky, fn () -> careful("k", 5))))'
  returned,excluded
  $ run 'say("excluded is skipped, every pay answered", trace.first-failure(explore.traced(picky, fn () -> careful("k", 5)), answered))'
  excluded is skipped, every pay answered: holds
  $ run 'say("a failing execution, any trace", trace.first-failure(runs([], fn () -> breaks("k")), any))'
  a failing execution, any trace: on path [pay:k=1]: the execution failed with uncoded; trace: pay("k", 5) = rejected

Two requests at once
--------------------

`trace.per-key` splits a trace by the key argument of each listed operation and asks the property
of each key's events. Two keys paid once each hold, though the whole trace has two accepted pays;
a second pay of one key between them fails, and the failure names the key.

  $ run 'say("two keys", trace.first-failure(runs([], fn () -> { let a = pay("a", 1); let b = pay("b", 2); "both" }), one-accept))'
  two keys: holds
  $ run 'say("two keys, whole trace", trace.first-failure(runs([], fn () -> { let a = pay("a", 1); let b = pay("b", 2); "both" }), fn (trace) -> trace.at-most(trace, OpAnswered("pay", "accepted"), 1, "accepted pay")))'
  two keys, whole trace: on path [pay:a=0,pay:b=0]: accepted pay: 2 times, at most 1 allowed; trace: pay("a", 1) = accepted ; pay("b", 2) = accepted
  $ run 'say("a, b, a again", trace.first-failure(runs([], fn () -> { let a = pay("a", 1); let b = pay("b", 2); let again = pay("a", 1); "three" }), one-accept))'
  a, b, a again: on path [pay:a=0,pay:b=0,pay:a=0]: key "a": accepted pay: 2 times, at most 1 allowed; trace: pay("a", 1) = accepted ; pay("b", 2) = accepted ; pay("a", 1) = accepted
  $ run 'say("interleaved careful callers", trace.first-failure(runs([], fn () -> { let a = pay("a", 1); let b = careful("b", 2); match a { | Timeout -> match lookup("a") { | _ -> "looked" } | _ -> "done" } }), checked))'
  interleaved careful callers: holds
  $ run 'println(match trace.keys(last-events(), keyed) { | Some(keys) -> text.join-list(keys, ",") | None -> "cannot tell" })'
  "k"

A key is compared as its whole rendered text, so a quote or a `<` inside it is only a character.

  $ run 'say("a key with a quote in it", trace.first-failure(runs([], fn () -> odd-key()), one-accept))'
  a key with a quote in it: holds
  $ run 'say("the same, paid twice", trace.first-failure(runs([], fn () -> { let first = pay("q\"<", 5); let second = pay("q\"<", 5); "twice" }), one-accept))'
  the same, paid twice: on path [pay:q"<=0,pay:q"<=0]: key "q\"<": accepted pay: 2 times, at most 1 allowed; trace: pay("q\"<", 5) = accepted ; pay("q\"<", 5) = accepted

Every operation a property mentions must be listed in `keyed`: an operation that is not listed
is left out of each key's events, so here the lookups are not seen. A position the call does
not have gives a key that is not observable.

  $ run 'say("lookup not listed", trace.first-failure(runs([], fn () -> careful("k", 5)), fn (trace) -> trace.per-key(trace, [("pay", 0)], fn (events) -> trace.separated(events, OpCalled("pay"), OpCalled("lookup"), "pay again with no lookup between"))))'
  lookup not listed: on path [pay:k=2,lookup:k=1,pay:k=0]: key "k": pay again with no lookup between: pay("k", 5) = accepted; trace: pay("k", 5) = timeout ; lookup("k") = not-applied ; pay("k", 5) = accepted
  $ run 'say("no such position", trace.first-failure(runs([], fn () -> careful("k", 5)), fn (trace) -> trace.per-key(trace, [("pay", 3)], fn (events) -> TraceHolds)))'
  no such position: on path [pay:k=0]: cannot tell, the key of pay is not observable

Fields the trace does not hold
------------------------------

With the key hidden, events cannot be told apart by key; with the response hidden, nobody can
tell which pay was accepted. Both are reported as unclear with the reason, and neither passes.
A hidden amount does not matter to a property that never reads it.

  $ run 'say("key hidden", trace.first-failure(runs([HideArgument("pay", 0)], fn () -> twice("k", 5)), one-accept))'
  key hidden: on path [pay:k=0,pay:k=0]: cannot tell, the key of pay is not observable
  $ run 'say("response hidden", trace.first-failure(runs([HideResponse("pay")], fn () -> twice("k", 5)), one-accept))'
  response hidden: on path [pay:k=0,pay:k=0]: cannot tell, key "k": the response of pay is withheld
  $ run 'say("amount hidden", trace.first-failure(runs([HideArgument("pay", 1)], fn () -> careful("k", 5)), one-accept))'
  amount hidden: holds

The ordering functions walk the trace and stop at the first event they meet that breaks the rule
or that they cannot judge. `trace.each-followed` walks from the end of the trace and the others
from its start, so in its own case below it meets the unclear event before the timeout that
nothing follows. `trace.at-most` counts first: more certain matches than allowed is a failure even
when another event is unclear.

  $ run 'say("order, response hidden", trace.first-failure(runs([HideResponse("pay")], fn () -> hasty("k", 5)), cleaned))'
  order, response hidden: on path [pay:k=0]: cannot tell, the response of pay is withheld
  $ run 'say("order, the by pattern reads a hidden field", trace.first-failure(runs([HideArgument("lookup", 0)], fn () -> careful("k", 5)), fn (trace) -> trace.separated(trace, OpCalled("pay"), OpCalledWith("lookup", 0, "\"k\""), "pay again with no lookup of k between")))'
  order, the by pattern reads a hidden field: on path [pay:k=2,lookup:k=0]: cannot tell, argument 0 of lookup is withheld
  $ run 'println(answer(trace.each-preceded([TraceEvent("cancel", ["\"k\""], Some("()")), TraceEvent("pay", ["<withheld>"], None)], OpCalled("cancel"), OpCalledWith("pay", 0, "\"k\""), "cancel first")))'
  fails: cancel first: cancel("k") = ()
  $ run 'println(answer(trace.each-preceded([TraceEvent("pay", ["<withheld>"], None), TraceEvent("cancel", ["\"k\""], Some("()"))], OpCalled("cancel"), OpCalledWith("pay", 0, "\"k\""), "cancel first")))'
  unclear: argument 0 of pay is withheld
  $ run 'println(answer(trace.each-followed([TraceEvent("pay", ["\"k\""], Some("timeout")), TraceEvent("pay", ["\"k\""], Some("<withheld>"))], OpAnswered("pay", "timeout"), OpCalled("cancel"), "timeout never cancelled")))'
  unclear: the response of pay is withheld
  $ run 'println(answer(trace.at-most([TraceEvent("pay", ["\"k\""], Some("accepted")), TraceEvent("pay", ["\"k\""], Some("<withheld>")), TraceEvent("pay", ["\"k\""], Some("accepted"))], OpAnswered("pay", "accepted"), 1, "accepted pay")))'
  fails: accepted pay: 2 times, at most 1 allowed

A failure shows the path and the offending operation with what the trace holds, so a hidden
argument stays hidden in the message.

  $ run 'say("amount hidden", trace.first-failure(runs([HideArgument("pay", 1)], fn () -> hasty("k", 31337)), checked))'
  amount hidden: on path [pay:k=2,pay:k=0]: key "k": pay again with no lookup between: pay("k", <withheld>) = accepted; trace: pay("k", <withheld>) = timeout ; pay("k", <withheld>) = accepted
  $ grep -c 31337 out.txt
  0
  [1]

In a test
---------

`trace.check` is a check: it passes when every execution holds, and its failure is the message
above. The runner's report and cache hold no hidden text either.

  $ cat > tests.jac <<'EOF'
  > good : Test
  > good = Case("the careful caller looks up before paying again", fn () ->
  >   trace.check(runs([], fn () -> careful("k", 5)), "lookup before paying again", checked))
  > bad : Test
  > bad = Case("the hasty caller looks up before paying again", fn () ->
  >   trace.check(runs([HideArgument("pay", 1)], fn () -> hasty("k", 31337)), "lookup before paying again", checked))
  > blind : Test
  > blind = Case("one accepted pay per key, key hidden", fn () ->
  >   trace.check(runs([HideArgument("pay", 0)], fn () -> careful("k", 5)), "one accepted pay per key", one-accept))
  > EOF
  $ mkdir suite && cat lib.jac tests.jac > suite/suite.jac
  $ (cd suite && jacquard test --report report.json --cache-dir cache suite.jac)
  FAIL bad/the hasty caller looks up before paying again (5 executions explored, complete)
    - lookup before paying again: on path [pay:k=2,pay:k=0]: key "k": pay again with no lookup between: pay("k", <withheld>) = accepted; trace: pay("k", <withheld>) = timeout ; pay("k", <withheld>) = accepted
  FAIL blind/one accepted pay per key, key hidden (6 executions explored, complete)
    - one accepted pay per key: on path [pay:k=0]: cannot tell, the key of pay is not observable
  PASS good/the careful caller looks up before paying again (1 check, 6 executions explored, complete)
  1 passed, 2 failed, 0 skipped, 0 refused
  cache: 0 hit, 3 ran
  [1]
  $ grep -rc 31337 suite/report.json
  0
  [1]
  $ grep -rl 31337 suite/cache | wc -l
  0
