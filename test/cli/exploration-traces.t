`explore.traced(world, body)` explores like `explore.all` and also records, for each execution,
the operations of the entry call that the model answered: their arguments, the response each
one got, and how the execution ended (TRACE.2, docs/warp-testing.md §6).

  $ export JACQUARD_PRELUDE=$PWD/../../prelude

The payment service of `observable-branches.t`: `pay` asks it to take a payment, `lookup` asks
whether one was applied. The eager model chooses the hidden outcome when `pay` is called. This
copy keeps no log of its own.

  $ cat > lib.jac <<'EOF'
  > type Reply = | Accepted | Rejected | Timeout
  > type Standing = | Applied | NotApplied
  > multi effect Pay where {
  >   pay : (Text) -> Reply
  >   lookup : (Text) -> Standing
  > }
  > type Hidden = | Done | Refused | LostBefore | LostAfter
  > reply-of(h) = match h { | Done -> Accepted | Refused -> Rejected | LostBefore -> Timeout | LostAfter -> Timeout }
  > applies?(h) = match h { | Done -> True | LostAfter -> True | Refused -> False | LostBefore -> False }
  > standing-of(known, key) = match known {
  >   | Nil -> None
  >   | Cons((k, s), rest) -> if text.eq?(k, key) then Some(s) else standing-of(rest, key)
  > }
  > eager(site, body) = (handle body() {
  >   | return v -> fn (applied) -> (v, applied)
  >   | pay(key) resume k -> fn (applied) -> {
  >       let h = explore.branch(site(key), [Done, Refused, LostBefore, LostAfter])
  >       k(reply-of(h))(if applies?(h) then Cons(key, applied) else applied)
  >     }
  >   | lookup(key) resume k -> fn (applied) ->
  >       k(if list.contains?(applied, key, text.eq) then Applied else NotApplied)(applied)
  > })([])
  > lazy(body) = (handle body() {
  >   | return v -> fn (known) -> v
  >   | pay(key) resume k -> fn (known) -> {
  >       let r = explore.branch($"pay:{key}", [Accepted, Rejected, Timeout])
  >       k(r)(match r { | Accepted -> Cons((key, Applied), known) | Rejected -> Cons((key, NotApplied), known) | Timeout -> known })
  >     }
  >   | lookup(key) resume k -> fn (known) ->
  >       match standing-of(known, key) {
  >         | Some(s) -> k(s)(known)
  >         | None -> { let s = explore.branch($"settled:{key}", [Applied, NotApplied]); k(s)(Cons((key, s), known)) }
  >       }
  > })([])
  > keyed(key) = $"pay:{key}"
  > unkeyed(key) = "pay"
  > 
  > show-end(e) = match e { | RunReturned(v) -> v | RunStopped -> "(stopped)" | RunFailed(code) -> $"(failed {code})" | RunExcluded -> "(excluded)" }
  > show-event(e) = match e { | TraceEvent(op, args, response) ->
  >   $"{op}({text.join-list(args, ", ")})={match response { | Some(r) -> r | None -> "(abandoned)" }}" }
  > show-choice(c) = match c { | TraceChoice(site, occurrence, index, outcome) -> $"{site}={text.from-int(index)}" }
  > show(runs) = list.map(runs, fn (r) -> match r { | ExploredRun(ended, result, choices, trace) ->
  >   println($"{text.join-list(list.map(choices, show-choice), ",")} | {show-end(ended)} | {text.join-list(list.map(trace, show-event), " ; ")}") })
  > EOF

  $ run() {
  >   cat lib.jac "$1" > all.jac
  >   echo "$2" >> all.jac
  >   jacquard run --allow console all.jac > out.txt 2>&1
  >   status=$?
  >   grep -v '^cons\|^nil' out.txt
  >   [ $status -eq 0 ] || echo "exit:$status"
  > }

  $ cat > old.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ cat > new.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> "declined" }
  >   }
  > EOF
  $ cat > retry.jac <<'EOF'
  > attempt(key, left) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> if eq(left, 0) then "unknown" else attempt(key, sub(left, 1))
  >   }
  > charge(key) = attempt(key, 1)
  > EOF
  $ cat > both.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > both(a, b) = { let y = charge(b); let x = charge(a); $"{a}:{x} {b}:{y}" }
  > EOF
  $ cat > double.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> { let again = pay(key); "paid" }
  >     | Rejected -> "declined"
  >     | Timeout -> "unknown"
  >   }
  > EOF

The trees of the design's fixtures. Each line is one execution: its path with the labels
`explore.all` gives, its value, and its trace. Values are text in the `debug.inspect` spelling.
`observable-branches.t` prints the same executions, values and operations from a log its models
keep by hand; only the spelling of a value differs (`Timeout` there, `timeout` here).

Fixture A, old and new under the eager model.

  $ run old.jac 'show(explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1")))'
  pay:k1=0 | paid | pay("k1")=accepted
  pay:k1=1 | declined | pay("k1")=rejected
  pay:k1=2 | unknown | pay("k1")=timeout
  pay:k1=3 | unknown | pay("k1")=timeout
  $ run new.jac 'show(explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1")))'
  pay:k1=0 | paid | pay("k1")=accepted
  pay:k1=1 | declined | pay("k1")=rejected
  pay:k1=2 | declined | pay("k1")=timeout ; lookup("k1")=not-applied
  pay:k1=3 | paid | pay("k1")=timeout ; lookup("k1")=applied

Fixture B, the lazy model: three executions against four.

  $ run old.jac 'show(explore.traced(lazy, fn () -> charge("k1")))'
  pay:k1=0 | paid | pay("k1")=accepted
  pay:k1=1 | declined | pay("k1")=rejected
  pay:k1=2 | unknown | pay("k1")=timeout
  $ run new.jac 'show(explore.traced(lazy, fn () -> charge("k1")))'
  pay:k1=0 | paid | pay("k1")=accepted
  pay:k1=1 | declined | pay("k1")=rejected
  pay:k1=2,settled:k1=0 | paid | pay("k1")=timeout ; lookup("k1")=applied
  pay:k1=2,settled:k1=1 | declined | pay("k1")=timeout ; lookup("k1")=not-applied

Fixture E, a retry: the second call of `pay` is a second event and a second occurrence of the
same choice site. Executions that share the first timeout share only that prefix.

  $ run retry.jac 'show(explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1")))'
  pay:k1=0 | paid | pay("k1")=accepted
  pay:k1=1 | declined | pay("k1")=rejected
  pay:k1=2,pay:k1=0 | paid | pay("k1")=timeout ; pay("k1")=accepted
  pay:k1=2,pay:k1=1 | declined | pay("k1")=timeout ; pay("k1")=rejected
  pay:k1=2,pay:k1=2 | unknown | pay("k1")=timeout ; pay("k1")=timeout
  pay:k1=2,pay:k1=3 | unknown | pay("k1")=timeout ; pay("k1")=timeout
  pay:k1=3,pay:k1=0 | paid | pay("k1")=timeout ; pay("k1")=accepted
  pay:k1=3,pay:k1=1 | declined | pay("k1")=timeout ; pay("k1")=rejected
  pay:k1=3,pay:k1=2 | unknown | pay("k1")=timeout ; pay("k1")=timeout
  pay:k1=3,pay:k1=3 | unknown | pay("k1")=timeout ; pay("k1")=timeout

The version that pays twice (the hole of the design's §2) shows both calls.

  $ run double.jac 'show(explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1")))'
  pay:k1=0,pay:k1=0 | paid | pay("k1")=accepted ; pay("k1")=accepted
  pay:k1=0,pay:k1=1 | paid | pay("k1")=accepted ; pay("k1")=rejected
  pay:k1=0,pay:k1=2 | paid | pay("k1")=accepted ; pay("k1")=timeout
  pay:k1=0,pay:k1=3 | paid | pay("k1")=accepted ; pay("k1")=timeout
  pay:k1=1 | declined | pay("k1")=rejected
  pay:k1=2 | unknown | pay("k1")=timeout
  pay:k1=3 | unknown | pay("k1")=timeout

Fixture D with the new version's order, keyed and unkeyed: sixteen executions each.

  $ run both.jac 'show(explore.traced(fn (body) -> eager(keyed, body), fn () -> both("a", "b")))' > keyed.txt
  $ sed -n '1,2p;16p' keyed.txt
  pay:b=0,pay:a=0 | a:paid b:paid | pay("b")=accepted ; pay("a")=accepted
  pay:b=0,pay:a=1 | a:declined b:paid | pay("b")=accepted ; pay("a")=rejected
  pay:b=3,pay:a=3 | a:unknown b:unknown | pay("b")=timeout ; pay("a")=timeout
  $ run both.jac 'show(explore.traced(fn (body) -> eager(unkeyed, body), fn () -> both("a", "b")))' > unkeyed.txt
  $ sed -n '1,2p;16p' unkeyed.txt
  pay=0,pay=0 | a:paid b:paid | pay("b")=accepted ; pay("a")=accepted
  pay=0,pay=1 | a:declined b:paid | pay("b")=accepted ; pay("a")=rejected
  pay=3,pay=3 | a:unknown b:unknown | pay("b")=timeout ; pay("a")=timeout
  $ wc -l < keyed.txt
  16

`explore.all` on the same program is unchanged, and gives the same paths and values.

  $ cat > same.jac <<'EOF'
  > plain() = list.map(explore.all(fn () -> eager(keyed, fn () -> charge("k1"))), fn (r) -> match r { | ((v, state), path) -> $"{text.join-list(path, ",")} | {v}" })
  > traced() = list.map(explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1")), fn (r) -> match r { | ExploredRun(ended, result, choices, trace) -> $"{text.join-list(list.map(choices, show-choice), ",")} | {show-end(ended)}" })
  > EOF
  $ cat new.jac same.jac > new-same.jac
  $ run new-same.jac 'println(if text.eq?(text.join-list(plain(), ";"), text.join-list(traced(), ";")) then "same paths and values" else "different")'
  same paths and values
  ()

Each run also carries what the world itself returned: here the eager model's pair of the value
and the keys it applied, which is where a model that threads state leaves its final state.

  $ cat > result.jac <<'EOF'
  > applied-keys(run) = match run { | ExploredRun(ended, result, choices, trace) -> match result {
  >   | Some((value, keys)) -> $"{value} applied=[{text.join-list(keys, ",")}]"
  >   | None -> "(no result)" } }
  > EOF
  $ cat new.jac result.jac > new-result.jac
  $ run new-result.jac 'list.map(explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1")), fn (r) -> println(applied-keys(r)))'
  paid applied=[k1]
  declined applied=[]
  declined applied=[]
  paid applied=[k1]

What is and is not an event
---------------------------

An operation the program handles itself is not recorded. An operation a model forwards is
recorded once, where the entry call performed it, and what the model performs to answer it is
not: here `lookup` is answered by an inner layer that calls `pay` on the outer one.

  $ cat > layers.jac <<'EOF'
  > multi effect Audit where { audit : (Text) -> () }
  > inner(body) = handle body() {
  >   | return v -> v
  >   | lookup(key) resume k -> k(match pay($"for-{key}") { | Accepted -> Applied | _ -> NotApplied })
  > }
  > outer(body) = handle body() {
  >   | return v -> v
  >   | pay(key) resume k -> k(explore.branch($"pay:{key}", [Accepted, Rejected]))
  >   | lookup(key) resume k -> k(Applied)
  > }
  > program() = {
  >   let own = handle audit("mine") { | return v -> "done" | audit(what) resume k -> k(()) }
  >   let standing = lookup("b")
  >   let reply = pay("a")
  >   own
  > }
  > EOF
  $ run layers.jac 'show(explore.traced(fn (body) -> outer(fn () -> inner(body)), program))'
  pay:for-b=0,pay:a=0 | done | lookup("b")=applied ; pay("a")=accepted
  pay:for-b=0,pay:a=1 | done | lookup("b")=applied ; pay("a")=rejected
  pay:for-b=1,pay:a=0 | done | lookup("b")=not-applied ; pay("a")=accepted
  pay:for-b=1,pay:a=1 | done | lookup("b")=not-applied ; pay("a")=rejected

What the model does around the entry call is not the entry call's: an operation the model
performs before it calls the body or after the body returned is not an event, in any execution,
even when the same handler would take it. A world that calls the body again while answering
gets the events of both calls.

  $ cat > around.jac <<'EOF'
  > multi effect Audit where { audit : (Text) -> Int }
  > counted(body) = handle body() { | return v -> v | audit(what) resume k -> k(7) }
  > branchy(body) = handle body() {
  >   | return v -> v
  >   | pay(key) resume k -> k(explore.branch($"pay:{key}", [Accepted, Rejected]))
  >   | lookup(key) resume k -> k(explore.branch($"lookup:{key}", [Applied, NotApplied]))
  > }
  > short() = match pay("a") { | Accepted -> "ok" | _ -> "no" }
  > after(b) = branchy(fn () -> counted(fn () -> { let r = b(); let n = audit("model-after"); r }))
  > before(b) = branchy(fn () -> counted(fn () -> { let w = explore.branch("w", [1, 2]); let n = audit("model-before"); b() }))
  > again(b) = handle b() { | return v -> v | pay(key) resume k -> k(match b() { | "ok" -> Accepted | _ -> Rejected }) | lookup(key) resume k -> k(Applied) }
  > long() = match pay("a") { | Accepted -> { let s = lookup("after"); "ok" } | _ -> "no" }
  > EOF
  $ run around.jac 'show(explore.traced(after, short))'
  pay:a=0 | ok | pay("a")=accepted
  pay:a=1 | no | pay("a")=rejected
  $ run around.jac 'show(explore.traced(before, short))'
  w=0,pay:a=0 | ok | pay("a")=accepted
  w=0,pay:a=1 | no | pay("a")=rejected
  w=1,pay:a=0 | ok | pay("a")=accepted
  w=1,pay:a=1 | no | pay("a")=rejected
  $ run around.jac 'show(explore.traced(fn (b) -> branchy(fn () -> again(b)), long))'
  pay:a=0,lookup:after=0 | ok | pay("a")=accepted ; pay("a")=accepted ; lookup("after")=applied ; lookup("after")=applied
  pay:a=0,lookup:after=1 | ok | pay("a")=accepted ; pay("a")=accepted ; lookup("after")=not-applied ; lookup("after")=applied
  pay:a=1 | no | pay("a")=rejected ; pay("a")=rejected

A body that makes choices of its own is explored like any other: its `explore.branch` calls
are choices of the execution, asked by no call.

  $ cat > own.jac <<'EOF'
  > chooser() = { let n = explore.branch("own", [1, 2]); match pay("a") { | Accepted -> text.from-int(n) | _ -> "no" } }
  > EOF
  $ cat around.jac own.jac > around-own.jac
  $ run around-own.jac 'show(explore.traced(branchy, chooser))'
  own=0,pay:a=0 | 1 | pay("a")=accepted
  own=0,pay:a=1 | no | pay("a")=rejected
  own=1,pay:a=0 | 2 | pay("a")=accepted
  own=1,pay:a=1 | no | pay("a")=rejected

A call the model never answers is abandoned and its execution stopped; a choice with no outcomes
excludes its execution. Neither has a value.

  $ cat > ends.jac <<'EOF'
  > drop(body) = handle body() {
  >   | return v -> Some(v)
  >   | pay(key) resume k -> match explore.branch("how", [1, 2, 3]) {
  >       | 1 -> k(Accepted)
  >       | 2 -> None
  >       | _ -> k(explore.branch("never", list.take([Accepted], 0)))
  >     }
  >   | lookup(key) resume k -> k(Applied)
  > }
  > charge(key) = match pay(key) { | Accepted -> "paid" | _ -> "other" }
  > EOF
  $ run ends.jac 'show(explore.traced(drop, fn () -> charge("k1")))'
  how=0 | paid | pay("k1")=accepted
  how=1 | (stopped) | pay("k1")=(abandoned)
  how=2 | (excluded) | pay("k1")=(abandoned)

A runtime failure ends its own execution; the others still run. The run carries the failure's
diagnostic code, or `uncoded` for a failure that has none, such as this division by zero.

  $ cat > fails.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> text.from-int(div(1, 0)) | Timeout -> "unknown" }
  > EOF
  $ run fails.jac 'show(explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1")))'
  pay:k1=0 | paid | pay("k1")=accepted
  pay:k1=1 | (failed uncoded) | pay("k1")=rejected
  pay:k1=2 | unknown | pay("k1")=timeout
  pay:k1=3 | unknown | pay("k1")=timeout

`explore.all` on the same program stops at that failure and returns nothing.

  $ cat > fails-plain.jac <<'EOF'
  > plain() = explore.all(fn () -> eager(keyed, fn () -> charge("k1")))
  > EOF
  $ cat fails.jac fails-plain.jac > fails-all.jac
  $ run fails-all.jac 'println(text.from-int(list.length(plain())))'
  error: Arithmetic operation failed
    Cause: arithmetic error: division by zero
    Next step: Correct the arithmetic inputs and run the program again.
  exit:2

A value that is not data is recorded as a marker, never as its contents.

  $ cat > opaque.jac <<'EOF'
  > multi effect Call where { call : ((Int) ->{} Int, Text) -> (Int) ->{} Int }
  > world(body) = handle body() {
  >   | return v -> v
  >   | call(f, label) resume k -> { let n = explore.branch("n", [1, 2]); k(fn (x) -> add(f(x), n)) }
  > }
  > EOF
  $ run opaque.jac 'show(explore.traced(world, fn () -> text.from-int(call(fn (x) -> add(x, 1), "label")(10))))'
  n=0 | 12 | call(<closure>, "label")=<closure>
  n=1 | 13 | call(<closure>, "label")=<closure>

A hidden field is recorded as `<withheld>`. The choice site is the model's own text. A rule
names the operation as the trace does, or qualified by its effect (`Pay` is `pay` there).

  $ run new.jac 'show(explore.traced-up-to(100, [HideArgument("pay", 0), HideResponse("lookup")], fn (body) -> eager(unkeyed, body), fn () -> charge("card-4111")))'
  pay=0 | paid | pay(<withheld>)=accepted
  pay=1 | declined | pay(<withheld>)=rejected
  pay=2 | declined | pay(<withheld>)=timeout ; lookup("card-4111")=<withheld>
  pay=3 | paid | pay(<withheld>)=timeout ; lookup("card-4111")=<withheld>
  $ run new.jac 'show(explore.traced-up-to(100, [HideArgument("pay", 0), HideArgument("lookup", 0), HideResponse("lookup")], fn (body) -> eager(unkeyed, body), fn () -> charge("card-4111")))' > hidden.txt
  $ run new.jac 'show(explore.traced-up-to(100, [HideArgument("pay.pay", 0), HideResponse("pay.lookup")], fn (body) -> eager(unkeyed, body), fn () -> charge("card-4111")))'
  pay=0 | paid | pay(<withheld>)=accepted
  pay=1 | declined | pay(<withheld>)=rejected
  pay=2 | declined | pay(<withheld>)=timeout ; lookup("card-4111")=<withheld>
  pay=3 | paid | pay(<withheld>)=timeout ; lookup("card-4111")=<withheld>
  $ grep -c "4111" hidden.txt
  0
  [1]

The hidden text reaches no file the tools write. A failing test that prints its traces is run
with the result cache and a report, and the same exploration is recorded in an exploration log;
none of the files holds the key.

  $ cat > leaky.jac <<'EOF'
  > hidden-runs() = explore.traced-up-to(100, [HideArgument("pay", 0), HideArgument("lookup", 0)], fn (body) -> eager(unkeyed, body), fn () -> charge("card-4111"))
  > describe(run) = match run { | ExploredRun(ended, result, choices, trace) -> text.join-list(list.map(trace, show-event), " ; ") }
  > leaky : Test
  > leaky = Case("fails and prints its traces", fn () ->
  >   check.eq(text.join-list(list.map(hidden-runs(), describe), " / "), "nothing", text.eq, text.show, "traces"))
  > EOF
  $ mkdir hidden && cat lib.jac new.jac leaky.jac > hidden/suite.jac
  $ (cd hidden && jacquard test --report report.json suite.jac)
  FAIL leaky/fails and prints its traces (4 executions explored, complete)
    - traces: expected nothing, got pay(<withheld>)=accepted / pay(<withheld>)=rejected / pay(<withheld>)=timeout ; lookup(<withheld>)=not-applied / pay(<withheld>)=timeout ; lookup(<withheld>)=applied
  0 passed, 1 failed, 0 skipped, 0 refused
  cache: 0 hit, 1 ran
  [1]
  $ (cd hidden && jacquard test --report report.json suite.jac) > hidden-second.txt
  [1]
  $ tail -1 hidden-second.txt
  cache: 1 hit, 0 ran
  $ grep -v '^leaky\|^  check\|^leaky = ' hidden/suite.jac > hidden/run.jac
  $ echo 'println(text.join-list(list.map(hidden-runs(), describe), " / "))' >> hidden/run.jac
  $ # An unseeded run can put the digits being tested in the log’s seed field.
  $ (cd hidden && jacquard run --allow console --seed 7 --record run.log run.jac > /dev/null)
  $ ls hidden hidden/test-cache | sed 's/^[0-9a-f]\{64\}/<entry>/'
  hidden:
  report.json
  run.jac
  run.log
  suite.jac
  test-cache
  
  hidden/test-cache:
  <entry>.jqd
  $ grep -c "<withheld>" hidden/report.json hidden/run.log
  hidden/report.json:1
  hidden/run.log:1
  $ grep -rl "4111" hidden/report.json hidden/run.log hidden/test-cache
  [1]

A model that answers one call twice in one execution has no single response for it.

  $ cat > twice.jac <<'EOF'
  > two(body) = handle body() { | return v -> [v] | pay(key) resume k -> list.append(k(Accepted), k(Rejected)) | lookup(key) resume k -> k(Applied) }
  > EOF
  $ cat old.jac twice.jac > old-twice.jac
  $ run old-twice.jac 'show(explore.traced(two, fn () -> charge("k1")))'
  error: Runtime value has the wrong type
    Cause: type error: explore.traced: one execution has no single trace: the model answered one call twice, or an exploration the model ran itself (explore.all, explore.traced) continued the body down more than one path; offer the answers as outcomes of one explore.branch
    Next step: Pass a value of the type required by this operation.
  exit:2

The modeled effect must be `multi`, as for `explore.all`: a `once` operation can be resumed in
one execution only, and every later execution that resumes it fails with E0906.

  $ cat > single.jac <<'EOF'
  > effect One where { once one : (Text) -> Int }
  > single-world(body) = handle body() { | return v -> v | one(key) resume k -> k(explore.branch("o", [1, 2, 3])) }
  > EOF
  $ run single.jac 'show(explore.traced(single-world, fn () -> text.from-int(one("a"))))'
  o=0 | 1 | one("a")=1
  o=1 | (failed E0906) | one("a")=(abandoned)
  o=2 | (failed E0906) | one("a")=(abandoned)

A traced exploration inside a traced body keeps to itself: the outer trace has the outer calls
only, and the inner one sees nothing of the outer model's. An inner exploration that stops at
its limit fails the outer execution it ran in, and the outer siblings are unaffected.

  $ cat > nested.jac <<'EOF'
  > multi effect Svc where { query : (Text) -> Int }
  > svc(tag, body) = handle body() { | return v -> v | query(key) resume k -> k(explore.branch($"{tag}:{key}", [1, 2])) }
  > inner(limit) = list.length(explore.traced-up-to(limit, [], fn (b) -> svc("in", b), fn () -> add(query("x"), query("y"))))
  > outer(limit) = explore.traced(fn (b) -> svc("out", b), fn () -> {
  >   let before = query("before")
  >   let found = if eq(before, 1) then inner(limit) else 0
  >   let after = query("after")
  >   $"{text.from-int(before)}+{text.from-int(found)}+{text.from-int(after)}"
  > })
  > EOF
  $ run nested.jac 'show(outer(10))'
  out:before=0,out:after=0 | 1+4+1 | query("before")=1 ; query("after")=1
  out:before=0,out:after=1 | 1+4+2 | query("before")=1 ; query("after")=2
  out:before=1,out:after=0 | 2+0+1 | query("before")=2 ; query("after")=1
  out:before=1,out:after=1 | 2+0+2 | query("before")=2 ; query("after")=2
  $ run nested.jac 'show(outer(3))'
  out:before=0 | (failed E0905) | query("before")=1
  out:before=1,out:after=0 | 2+0+1 | query("before")=2 ; query("after")=1
  out:before=1,out:after=1 | 2+0+2 | query("before")=2 ; query("after")=2

A model may run an exploration of its own while it answers. Resuming the outer call in exactly
one of those executions is that call's answer, and the outer trace continues from there; resuming
it in several gives the call no single response, and the outer exploration is refused. So is an
inner exploration that answers once and then forks a choice the body makes afterwards: the rest
of the body would run once per outcome and add to the one outer trace. That holds when the inner
exploration stops at its limit in the second outcome as well.

  $ cat > inside.jac <<'EOF'
  > two() = match pay("a") { | Accepted -> match pay("b") { | Accepted -> "AA" | _ -> "AR" } | _ -> "R" }
  > through(b) = handle b() { | return v -> v
  >   | pay(key) resume k -> { let inner = explore.traced(fn (b2) -> b2(), fn () -> k(Accepted)); "answered inside" }
  >   | lookup(key) resume k -> k(Applied) }
  > forked(b) = handle b() { | return v -> v
  >   | pay(key) resume k -> { let inner = explore.all(fn () -> k(explore.branch("inner", [Accepted, Rejected]))); "answered twice" }
  >   | lookup(key) resume k -> k(Applied) }
  > inner(b) = handle b() { | return v -> v
  >   | pay(key) resume k -> { let seen = explore.traced(fn (b2) -> b2(), fn () -> k(Accepted)); $"inner saw {text.from-int(list.length(seen))}" }
  >   | lookup(key) resume k -> k(Applied) }
  > choosy() = match pay("a") { | Accepted -> { let n = explore.branch("which", [1, 2]); match lookup($"after-{text.from-int(n)}") { | Applied -> "looked" | _ -> "x" } } | _ -> "R" }
  > straight() = match pay("a") { | Accepted -> match lookup("after") { | Applied -> "looked" | _ -> "x" } | _ -> "R" }
  > limited(b) = handle b() { | return v -> v
  >   | pay(key) resume k -> { let seen = explore.traced-up-to(1, [], fn (b2) -> b2(), fn () -> k(Accepted)); "unreachable" }
  >   | lookup(key) resume k -> k(Applied) }
  > with-result(runs) = list.map(runs, fn (r) -> match r { | ExploredRun(ended, result, choices, trace) ->
  >   println($"{show-end(ended)} | {match result { | Some(x) -> x | None -> "-" }} | {text.join-list(list.map(trace, show-event), " ; ")}") })
  > EOF
  $ run inside.jac 'with-result(explore.traced(through, fn () -> two()))'
  AA | answered inside | pay("a")=accepted ; pay("b")=accepted
  $ run inside.jac 'with-result(explore.traced(forked, fn () -> two()))'
  error: Runtime value has the wrong type
    Cause: type error: explore.traced: one execution has no single trace: the model answered one call twice, or an exploration the model ran itself (explore.all, explore.traced) continued the body down more than one path; offer the answers as outcomes of one explore.branch
    Next step: Pass a value of the type required by this operation.
  exit:2
  $ run inside.jac 'with-result(explore.traced(inner, fn () -> straight()))'
  looked | inner saw 1 | pay("a")=accepted ; lookup("after")=applied
  $ run inside.jac 'with-result(explore.traced(inner, fn () -> choosy()))'
  error: Runtime value has the wrong type
    Cause: type error: explore.traced: one execution has no single trace: the model answered one call twice, or an exploration the model ran itself (explore.all, explore.traced) continued the body down more than one path; offer the answers as outcomes of one explore.branch
    Next step: Pass a value of the type required by this operation.
  exit:2
  $ run inside.jac 'with-result(explore.traced(limited, fn () -> choosy()))'
  error: Runtime value has the wrong type
    Cause: type error: explore.traced: one execution has no single trace: the model answered one call twice, or an exploration the model ran itself (explore.all, explore.traced) continued the body down more than one path; offer the answers as outcomes of one explore.branch
    Next step: Pass a value of the type required by this operation.
  exit:2

Limits
------

An exploration that stops at its limit is a failure, never a shorter list.

  $ run retry.jac 'show(explore.traced-up-to(8, [], fn (body) -> eager(keyed, body), fn () -> charge("k1")))'
  error[E0905]: An exploration stopped at its execution limit.
    Cause: explore stopped after 8 executions, before every outcome was explored: the execution limit was reached
    Next step: Raise the limit with explore.traced-up-to(limit, hidden, world, body), or explore fewer outcomes.
  exit:2
  $ run retry.jac 'println(text.from-int(list.length(explore.traced-up-to(10, [], fn (body) -> eager(keyed, body), fn () -> charge("k1")))))'
  10
  ()

A field is sized before it is recorded. `grow(40, Leaf)` is 41 cells in the program, each `Node`
holding the one below it twice; written out it is 2^41 nodes. The exploration stops at the byte
limit without copying it, where `explore.all` returns.

  $ cat > shared.jac <<'EOF'
  > type Tree = | Leaf | Node(Tree, Tree)
  > multi effect Send where { send : (Tree) -> Int }
  > sink(body) = handle body() { | return v -> v | send(t) resume k -> k(1) }
  > grow(n, t) = if eq(n, 0) then t else grow(sub(n, 1), Node(t, t))
  > println(text.from-int(list.length(explore.all(fn () -> sink(fn () -> send(grow(40, Leaf)))))))
  > println(text.from-int(list.length(explore.traced(sink, fn () -> send(grow(40, Leaf))))))
  > EOF
  $ jacquard run --allow console shared.jac
  1
  ()
  error[E0905]: An exploration stopped at its execution limit.
    Cause: explore stopped after 0 executions, before every outcome was explored: the recorded traces exceed the limit of 134217728 bytes (64 for each node of a recorded value, plus its text and constructor names)
    Next step: Explore a smaller tree: fewer outcomes, fewer calls to the model, or a narrower input.
  [2]

Every outcome a choice offers is recorded, so every one is weighed before it is copied: a
thousand outcomes that are each a long list stop at the limit, where `explore.all` returns.

  $ cat > offers.jac <<'EOF'
  > upto(n, acc) = if eq(n, 0) then acc else upto(sub(n, 1), Cons(n, acc))
  > copies(n, x, acc) = if eq(n, 0) then acc else copies(sub(n, 1), x, Cons(x, acc))
  > plain(body) = body()
  > offer() = list.length(explore.branch("which", copies(1000, upto(40000, Nil), Nil)))
  > println(text.from-int(list.length(explore.all(offer))))
  > println(text.from-int(list.length(explore.traced(plain, offer))))
  > EOF
  $ jacquard run --allow console offers.jac
  1000
  ()
  error[E0905]: An exploration stopped at its execution limit.
    Cause: explore stopped after 0 executions, before every outcome was explored: the recorded traces exceed the limit of 134217728 bytes (64 for each node of a recorded value, plus its text and constructor names)
    Next step: Explore a smaller tree: fewer outcomes, fewer calls to the model, or a narrower input.
  [2]

A quoted code value is recorded as a marker, never as its form.

  $ cat > quoted.jac <<'EOF'
  > multi effect Send where { send : (Code) -> Int }
  > sink(body) = handle body() { | return v -> v | send(c) resume k -> k(1) }
  > show(runs) = match runs { | Cons(ExploredRun(e, r, c, Cons(TraceEvent(op, Cons(argument, _), response), _)), _) -> println($"{op} {argument}") | _ -> println("none") }
  > show(explore.traced(sink, fn () -> send(quote { add(1, 2) })))
  > EOF
  $ jacquard run --allow console quoted.jac
  send <code>
  ()

One execution may make many choices: each adds its own weight and nothing else.

  $ cat > long.jac <<'EOF'
  > plain(body) = body()
  > walk(n, acc) = if eq(n, 0) then acc else walk(sub(n, 1), add(acc, explore.branch("step", [1])))
  > println(text.from-int(list.length(explore.traced(plain, fn () -> walk(100000, 0)))))
  > EOF
  $ jacquard run --allow console long.jac
  1
  ()

Under `--alloc`, what a traced exploration records and returns is charged to the budget.

  $ cat > charged.jac <<'EOF'
  > multi effect Send where { send : (List Int) -> Int }
  > sink(body) = handle body() { | return v -> v | send(t) resume k -> k(1) }
  > upto(n, acc) = if eq(n, 0) then acc else upto(sub(n, 1), Cons(n, acc))
  > repeat(n, xs) = if eq(n, 0) then 0 else { let r = send(xs); repeat(sub(n, 1), xs) }
  > println(text.from-int(list.length(explore.traced(sink, fn () -> repeat(50, upto(2000, Nil))))))
  > EOF
  $ jacquard run --allow console charged.jac
  1
  ()
  $ jacquard run --allow console --alloc 60000 charged.jac > budget.txt 2>&1
  [2]
  $ head -1 budget.txt
  error[E0921]: The allocation budget was exhausted

The same calls explored without a trace fit in that budget.

  $ sed 's/explore.traced(sink, fn () -> repeat(50, upto(2000, Nil)))/explore.all(fn () -> sink(fn () -> repeat(50, upto(2000, Nil))))/' charged.jac > plain.jac
  $ jacquard run --allow console --alloc 60000 plain.jac > plain.txt 2>&1
  $ head -1 plain.txt
  1

One execution may make at most 1,000 calls to the model.

  $ cat > many.jac <<'EOF'
  > loop(n) = if eq(n, 0) then "done" else match pay("k") { | _ -> loop(sub(n, 1)) }
  > always(body) = handle body() { | return v -> v | pay(key) resume k -> k(Accepted) | lookup(key) resume k -> k(Applied) }
  > EOF
  $ run many.jac 'println(text.from-int(list.length(explore.traced(always, fn () -> loop(1000)))))'
  1
  ()
  $ run many.jac 'println(text.from-int(list.length(explore.traced(always, fn () -> loop(1001)))))'
  error[E0905]: An exploration stopped at its execution limit.
    Cause: explore stopped after 0 executions, before every outcome was explored: one execution made more than 1000 calls to the model
    Next step: Explore a smaller tree: fewer outcomes, fewer calls to the model, or a narrower input.
  exit:2

What the world may do
---------------------

The world runs on a fresh continuation: it must handle the body's effects itself. A handler
around the call does not reach it, and that is refused when the program is checked.

  $ run old.jac 'show(explore.traced(fn (body) -> body(), fn () -> charge("k1")))'
  all.jac:45:6-64: error[E0839]: An effect performed in a traced exploration is not handled by its world
    Cause: the world passed to explore.traced performs `pay` (itself, or by calling the body it is given), and no handler inside the world handles it; a traced exploration runs the world on a fresh continuation, so only explore and the root grants reach it, and a handler outside the call never handles its operations
    Next step: Handle the effect inside the world passed to explore.traced.
  exit:1
  $ cat > outside.jac <<'EOF'
  > half(body) = handle body() { | return v -> v | pay(key) resume k -> k(match lookup(key) { | Applied -> Accepted | NotApplied -> Rejected }) }
  > around() = handle explore.traced(half, fn () -> charge("k1")) { | return v -> v | lookup(key) resume k -> k(Applied) | pay(key) resume k -> k(Accepted) }
  > EOF
  $ cat old.jac outside.jac > old-outside.jac
  $ run old-outside.jac 'show(around())' | sed 's/^.*jqd:[0-9:-]*: //'
  error[E0839]: An effect performed in a traced exploration is not handled by its world
    Cause: the world passed to explore.traced performs `pay` (itself, or by calling the body it is given), and no handler inside the world handles it; a traced exploration runs the world on a fresh continuation, so only explore and the root grants reach it, and a handler outside the call never handles its operations
    Next step: Handle the effect inside the world passed to explore.traced.
  exit:1

A granted root effect still reaches the world, once per time the model performs it.

  $ cat > prints.jac <<'EOF'
  > loud(body) = handle body() {
  >   | return v -> v
  >   | pay(key) resume k -> { println($"model asked about {key}"); k(explore.branch("p", [Accepted, Rejected])) }
  >   | lookup(key) resume k -> k(Applied)
  > }
  > EOF
  $ cat old.jac prints.jac > old-prints.jac
  $ run old-prints.jac 'show(explore.traced(loud, fn () -> charge("k1")))'
  model asked about k1
  p=0 | paid | pay("k1")=accepted
  p=1 | declined | pay("k1")=rejected

In a test
---------

The runner counts a traced exploration's executions like any other, and a capped one fails its
test and the run.

  $ cat > tests.jac <<'EOF'
  > runs() = explore.traced(fn (body) -> eager(keyed, body), fn () -> charge("k1"))
  > pays(run) = match run { | ExploredRun(ended, result, choices, trace) -> list.length(list.filter(trace, fn (e) -> match e { | TraceEvent(op, args, response) -> text.eq?(op, "pay") })) }
  > single : Test
  > single = Case("pay is called once in every execution", fn () ->
  >   check.true(list.all?(runs(), fn (run) -> eq(pays(run), 1)), "one pay"))
  > capped : Test
  > capped = Case("capped", fn () ->
  >   check.eq(list.length(explore.traced-up-to(2, [], fn (body) -> eager(keyed, body), fn () -> charge("k1"))), 4, int.eq, int.show, "four"))
  > EOF
  $ cat lib.jac new.jac tests.jac > suite.jac
  $ jacquard test --no-cache suite.jac
  FAIL capped/capped (2 executions explored, capped)
    ! runtime error: E0905: An exploration stopped at its execution limit. (explore stopped after 2 executions, before every outcome was explored: the execution limit was reached)
  PASS single/pay is called once in every execution (1 check, 4 executions explored, complete)
  1 passed, 1 failed, 0 skipped, 0 refused
  FAIL 1 exploration stopped at the execution limit during this run (E0905)
  [1]
  $ jacquard test --no-cache --report report.json suite.jac > /dev/null
  [1]
  $ grep -A3 '"name": "single/' report.json | grep -c '"status": "pass"'
  1
  $ grep -A14 '"name": "single/' report.json | grep -A4 '"exploration"'
        "exploration": {
          "executions": 4,
          "complete": true,
          "counts": "completed-executions",
          "schedules": null,
