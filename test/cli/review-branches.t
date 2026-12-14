`jacquard review branches` compares two versions of an entry under one model of what it calls,
condition by condition (REV.5, docs/designs/observable-branches.md). The fixtures are the
design's: a payment whose reply can time out, with or without having been applied.

  $ export JACQUARD_PRELUDE=$PWD/../../prelude NO_COLOR=1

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
  > service(site, body) = (handle body() {
  >   | return v -> fn (applied) -> v
  >   | pay(key) resume k -> fn (applied) -> {
  >       let h = explore.branch(site(key), [Done, Refused, LostBefore, LostAfter])
  >       k(reply-of(h))(if applies?(h) then Cons(key, applied) else applied)
  >     }
  >   | lookup(key) resume k -> fn (applied) ->
  >       k(if list.contains?(applied, key, text.eq) then Applied else NotApplied)(applied)
  > })([])
  > keyed(body) = service(fn (key) -> $"pay:{key}", body)
  > unkeyed(body) = service(fn (key) -> "pay", body)
  > EOF
  $ version() { cat service.jac - > "$1"; }
  $ version old.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ version same.jac <<'EOF'
  > charge(key) = { let reply = pay(key); match reply { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" } }
  > EOF
  $ version new.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> "declined" }
  >   }
  > EOF
  $ version regress.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "paid"
  >     | Timeout -> match lookup(key) { | Applied -> "paid" | NotApplied -> "declined" }
  >   }
  > EOF
  $ cat > cases.jac <<'EOF'
  > keys = ["a", "b"]
  > unknown = "unknown"
  > paid = "paid"
  > declined = "declined"
  > lost-before = LostBefore
  > lost-after = LostAfter
  > EOF
  $ review() { jacquard review branches "$@" > out.txt 2>&1; echo "exit:$?" >> out.txt; }
  $ under() { model=$1; old=$2; new=$3; shift 3; review --old "$old" --new "$new" --cases cases.jac --entry charge --model "$model" --domain keys "$@"; }
  $ branches() { under keyed "$@"; }

Equal behavior
--------------

Two spellings of one behavior agree in every condition the model offers: four per key.

  $ branches old.jac same.jac --report equal.txt
  $ cat out.txt
  branch review: old.jac against same.jac, entry charge under model keyed
  scope: 2 input case(s), every condition the model offers, at most 10000 executions per tree, 1000 calls per execution, 100000 pairs per case, fuel 10000000 per version
  
  case 0 ("a"): complete
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    conditions compared: 4, covered 1
    agree=4 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  
  case 1 ("b"): complete
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    conditions compared: 4, covered 1
    agree=4 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  
  status: exhaustive-complete
  result: within this scope nothing differs: of 8 condition(s) in 2 case(s), 8 agree, 0 are declared exceptions and 0 are excluded by the model
  exit:0

The report is canonical data: the same request gives the same bytes, and a report an earlier
run left at the path is replaced, not appended to or trusted.

  $ cp equal.txt first.txt
  $ echo stale > equal.txt
  $ branches old.jac same.jac --report equal.txt
  $ cmp first.txt equal.txt && echo same
  same
  $ head -3 equal.txt | cut -c1-40
  branch-review-v1
  sources old=ac5e414e9272bbb30d14f491a808
  entry 6
  $ grep -c "^pair " equal.txt
  8
  $ tail -3 equal.txt
  fuel old-used=562 new-used=586
  status exhaustive-complete
  exit 0

An unexpected change
--------------------

The new version asks after a timeout, so both timed-out conditions now return something else
and make a call the old version did not. One witness is shown per kind of finding.

  $ branches old.jac new.jac --report differ.txt
  $ cat out.txt
  branch review: old.jac against new.jac, entry charge under model keyed
  scope: 2 input case(s), every condition the model offers, at most 10000 executions per tree, 1000 calls per execution, 100000 pairs per case, fuel 10000000 per version
  
  case 0 ("a"): complete
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    conditions compared: 4, covered 1
    agree=2 allowed=0 differ-decision=2 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    witness differ kind=decision: old execution 2, new execution 2, share 1/4
      old: pay:a#1=lost-before | returned "unknown" | pay("a")
      new: pay:a#1=lost-before | returned "declined" | pay("a") ; lookup("a")
  
  case 1 ("b"): complete
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    conditions compared: 4, covered 1
    agree=2 allowed=0 differ-decision=2 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    witness differ kind=decision: old execution 2, new execution 2, share 1/4
      old: pay:b#1=lost-before | returned "unknown" | pay("b")
      new: pay:b#1=lost-before | returned "declined" | pay("b") ; lookup("b")
  
  status: exhaustive-complete
  result: 4 condition(s) differ
  exit:1
  $ grep "^witness\|^status exh\|^exit" differ.txt
  witness old=2 new=2 differ kind=decision
  witness old=2 new=2 differ kind=decision
  status exhaustive-complete
  exit 1

An expected change
------------------

The reviewer declares what the fix is allowed to change: the new version may make `lookup`
calls, and "unknown" may become "paid" or "declined". Every changed condition is then counted
as allowed, each exception reports the pairs that used it, and the exit is 0.

  $ branches old.jac new.jac --allow-insert new:lookup --allow-value unknown:paid --allow-value unknown:declined
  $ cat out.txt
  branch review: old.jac against new.jac, entry charge under model keyed
  scope: 2 input case(s), every condition the model offers, at most 10000 executions per tree, 1000 calls per execution, 100000 pairs per case, fuel 10000000 per version
    allow insert side=new operation=lookup
    allow value old="unknown" new="paid"
    allow value old="unknown" new="declined"
  
  case 0 ("a"): complete
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    conditions compared: 4, covered 1
    agree=2 allowed=2 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    exception 0 used by 2 pair(s): allow insert side=new operation=lookup
    exception 1 used by 1 pair(s): allow value old="unknown" new="paid"
    exception 2 used by 1 pair(s): allow value old="unknown" new="declined"
  
  case 1 ("b"): complete
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    conditions compared: 4, covered 1
    agree=2 allowed=2 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    exception 0 used by 2 pair(s): allow insert side=new operation=lookup
    exception 1 used by 1 pair(s): allow value old="unknown" new="paid"
    exception 2 used by 1 pair(s): allow value old="unknown" new="declined"
  
  status: exhaustive-complete
  result: within this scope nothing differs: of 8 condition(s) in 2 case(s), 4 agree, 4 are declared exceptions and 0 are excluded by the model
  exit:0

An exception can be limited to the conditions that took one outcome of one choice. Limited to
key `a`, the same exceptions leave key `b` as it was.

  $ branches old.jac new.jac --allow-insert new:lookup@lost-after@1@pay:a --allow-value unknown:paid@lost-after@1@pay:a
  $ grep "^case\|agree=\|exception\|^result\|^exit" out.txt
  case 0 ("a"): complete
    agree=2 allowed=1 differ-decision=1 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    exception 0 used by 1 pair(s): allow insert side=new operation=lookup when site="pay:a" occurrence=1 outcome=lost-after
    exception 1 used by 1 pair(s): allow value old="unknown" new="paid" when site="pay:a" occurrence=1 outcome=lost-after
  case 1 ("b"): complete
    agree=2 allowed=0 differ-decision=2 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    exception 0 used by 0 pair(s): allow insert side=new operation=lookup when site="pay:a" occurrence=1 outcome=lost-after
    exception 1 used by 0 pair(s): allow value old="unknown" new="paid" when site="pay:a" occurrence=1 outcome=lost-after
  result: 3 condition(s) differ
  exit:1

Exceptions do not hide a change they do not name: a version that also turns a declined payment
into "paid" still differs.

  $ branches old.jac regress.jac --allow-insert new:lookup --allow-value unknown:paid --allow-value unknown:declined
  $ grep "agree=\|witness\|old:\|new:\|^result\|^exit" out.txt
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    agree=1 allowed=2 differ-decision=1 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    witness differ kind=decision: old execution 1, new execution 1, share 1/4
      old: pay:a#1=refused | returned "declined" | pay("a")
      new: pay:a#1=refused | returned "paid" | pay("a")
    old: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    new: executions=4 returned=4 stopped=0 failed=0 excluded=0 complete
    agree=1 allowed=2 differ-decision=1 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    witness differ kind=decision: old execution 1, new execution 1, share 1/4
      old: pay:b#1=refused | returned "declined" | pay("b")
      new: pay:b#1=refused | returned "paid" | pay("b")
  result: 2 condition(s) differ
  exit:1

Incompatible entries
--------------------

Entries with different contracts are refused before anything runs; an adapter with the old
contract can stand in for the new entry.

  $ version wide.jac <<'EOF'
  > charge(key, note) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > narrow(key) = charge(key, "none")
  > EOF
  $ branches old.jac wide.jac
  $ grep -v "^    " out.txt
  error[E1011]: The two versions' entry contracts differ
    Cause: the old entry has signature (#ca456459bd7fbe8c9694388e1246c4333221817248d24707f05b7423828516e3) ->{#0b900fb2ba8f757b0653c70b78b6fddde35ea704113148344a01157e010fbb3d} #ca456459bd7fbe8c9694388e1246c4333221817248d24707f05b7423828516e3 labels positional; the new entry has forall a. (#ca456459bd7fbe8c9694388e1246c4333221817248d24707f05b7423828516e3, a) ->{#0b900fb2ba8f757b0653c70b78b6fddde35ea704113148344a01157e010fbb3d} #ca456459bd7fbe8c9694388e1246c4333221817248d24707f05b7423828516e3 labels positional
    Next step: Compare entries with one signature and call labels, or name an --adapter.
  exit:3
  $ branches old.jac wide.jac --adapter narrow
  $ grep "^branch\|^result\|^exit" out.txt
  branch review: old.jac against wide.jac, entry charge (new: adapter narrow) under model keyed
  result: within this scope nothing differs: of 8 condition(s) in 2 case(s), 8 agree, 0 are declared exceptions and 0 are excluded by the model
  exit:0
  $ version count.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> 1 | Rejected -> 0 | Timeout -> 0 }
  > EOF
  $ branches old.jac count.jac
  $ grep -v "^    " out.txt
  error[E1011]: The two versions' entry contracts differ
    Cause: the old entry has signature (#ca456459bd7fbe8c9694388e1246c4333221817248d24707f05b7423828516e3) ->{#0b900fb2ba8f757b0653c70b78b6fddde35ea704113148344a01157e010fbb3d} #ca456459bd7fbe8c9694388e1246c4333221817248d24707f05b7423828516e3 labels positional; the new entry has (#ca456459bd7fbe8c9694388e1246c4333221817248d24707f05b7423828516e3) ->{#0b900fb2ba8f757b0653c70b78b6fddde35ea704113148344a01157e010fbb3d} #907085f5670ab5835e5356feb10ae729496e3816b863ddbb21cfe289e7d34f0d labels positional
    Next step: Compare entries with one signature and call labels, or name an --adapter.
  exit:3

Limits
------

A tree that reaches a limit keeps the executions it finished, the case is incomplete, the
uncovered share is reported for each side, and the exit is 2 when nothing differs.

  $ branches old.jac same.jac --max-executions 3
  $ grep -v "^$" out.txt
  branch review: old.jac against same.jac, entry charge under model keyed
  scope: 2 input case(s), every condition the model offers, at most 3 executions per tree, 1000 calls per execution, 100000 pairs per case, fuel 10000000 per version
  case 0 ("a"): incomplete
    old: executions=3 returned=3 stopped=0 failed=0 excluded=0 capped=executions
    new: executions=3 returned=3 stopped=0 failed=0 excluded=0 capped=executions
    conditions compared: 3, covered 3/4 unexplored side=old share=1/4 unexplored side=new share=1/4
    agree=3 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  case 1 ("b"): incomplete
    old: executions=3 returned=3 stopped=0 failed=0 excluded=0 capped=executions
    new: executions=3 returned=3 stopped=0 failed=0 excluded=0 capped=executions
    conditions compared: 3, covered 3/4 unexplored side=old share=1/4 unexplored side=new share=1/4
    agree=3 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  status: exhaustive-incomplete
  result: no difference found, but the review is not conclusive: 0 condition(s) failed, unmatched or inconclusive, 2 case(s) not complete, 0 not run
  exit:2

Each version has one fuel budget for all its cases. When it runs out the case in hand is
incomplete and the cases after it are not run; the report is still written.

  $ branches old.jac same.jac --fuel 200 --report spent.txt
  $ grep "^case\|old:\|new:\|^status\|^result\|^exit" out.txt
  case 0 ("a"): incomplete
    old: executions=2 returned=2 stopped=0 failed=0 excluded=0 capped=fuel
    new: executions=2 returned=2 stopped=0 failed=0 excluded=0 capped=fuel
  case 1 ("b"): not run, a version's fuel was spent
  status: exhaustive-incomplete
  result: no difference found, but the review is not conclusive: 0 condition(s) failed, unmatched or inconclusive, 1 case(s) not complete, 1 not run
  exit:2
  $ grep "^case\|^status [eu]\|^fuel\|^exit" spent.txt
  cases 2
  case 0
  case 1
  status unrun
  fuel old-used=200 new-used=200
  status exhaustive-incomplete
  exit 2

A difference found before a limit stands: the exit is 1.

  $ branches old.jac new.jac --max-executions 3
  $ grep "^case\|^result\|^exit" out.txt
  case 0 ("a"): incomplete
  case 1 ("b"): incomplete
  result: 2 condition(s) differ; also 0 failed, unmatched or inconclusive, 2 case(s) not complete, 0 not run
  exit:1

The pair limit keeps the first pairs.

  $ branches old.jac same.jac --max-pairs 2
  $ grep "^case\|conditions\|^result\|^exit" out.txt
  case 0 ("a"): incomplete
    conditions compared: 2, covered 1/2 unexplored side=pairs share=1/2
  case 1 ("b"): incomplete
    conditions compared: 2, covered 1/2 unexplored side=pairs share=1/2
  result: no difference found, but the review is not conclusive: 0 condition(s) failed, unmatched or inconclusive, 2 case(s) not complete, 0 not run
  exit:2

Unmatched conditions
--------------------

Two payments in one call, made in the other order by the new version. With a choice site that
does not name the key, the two versions' choices cannot be told apart: every pair is unmatched
and the exit is 2. With keyed sites the conditions match and the order of the calls differs;
correlating `pay` by its key compares the order inside each key only.

  $ version two-old.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > both(a, b) = { let x = charge(a); let y = charge(b); $"{a}:{x} {b}:{y}" }
  > EOF
  $ version two-new.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > both(a, b) = { let y = charge(b); let x = charge(a); $"{a}:{x} {b}:{y}" }
  > EOF
  $ printf 'first = ["a"]\nsecond = ["b"]\n' > two-cases.jac
  $ two() { review --old two-old.jac --new two-new.jac --cases two-cases.jac --entry both --domain first --domain second "$@"; grep "^case\|conditions\|agree=\|^  correlate\|^result\|^exit" out.txt; }
  $ two --model unkeyed
  case 0 ("a", "b"): complete
    conditions compared: 16, covered 1
    agree=0 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=16 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  result: no difference found, but the review is not conclusive: 16 condition(s) failed, unmatched or inconclusive, 0 case(s) not complete, 0 not run
  exit:2
  $ two --model keyed
  case 0 ("a", "b"): complete
    conditions compared: 16, covered 1
    agree=0 allowed=0 differ-decision=0 differ-effect=16 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  result: 16 condition(s) differ
  exit:1
  $ two --model keyed --correlate pay:0
    correlate operation=pay argument=0
  case 0 ("a", "b"): complete
    conditions compared: 16, covered 1
    agree=16 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  result: within this scope nothing differs: of 16 condition(s) in 1 case(s), 16 agree, 0 are declared exceptions and 0 are excluded by the model
  exit:0

Sampling
--------

  $ branches old.jac same.jac --sample 3 --seed 7
  $ grep "^scope\|^case\|conditions\|^status\|^result\|^exit" out.txt
  scope: 2 input case(s), 3 sampled condition(s) per case (seed 7), at most 10000 executions per tree, 1000 calls per execution, 100000 pairs per case, fuel 10000000 per version
  case 0 ("a"): sampled
    conditions compared: 3, covered none
  case 1 ("b"): sampled
    conditions compared: 3, covered none
  status: sampled
  result: within this scope nothing differs: of 6 condition(s) in 2 case(s), 6 agree, 0 are declared exceptions and 0 are excluded by the model; the conditions were sampled, so others were not looked at
  exit:0
  $ branches old.jac new.jac --sample 3 --seed 7
  $ cp out.txt one.txt
  $ branches old.jac new.jac --sample 3 --seed 7
  $ cmp one.txt out.txt && echo same
  same

What the policy hides
---------------------

A policy that records no operation keeps every argument and response out of the output and
the report. The comparison itself still reads them: with a changed argument the two versions
no longer ask the model the same question, so their conditions are unmatched and the exit is 2,
though the report does not show the argument. The input values, the choice sites and the
outcomes are the reviewer's own and are written.

  $ version tag-old.jac <<'EOF'
  > charge(key) = match pay($"secret-{key}") { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ version tag-new.jac <<'EOF'
  > charge(key) = match pay($"secret-{key}-2") { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ printf 'jacquard-observation-policy format=1\nresult=compare field-bytes=4096 interface=none\nunlisted=ignore\noperations=0\n' > blind.policy
  $ under unkeyed tag-old.jac tag-old.jac --report shown.txt
  $ cp out.txt shown.out
  $ grep -c "secret-" shown.txt shown.out
  shown.txt:16
  shown.out:0
  $ under unkeyed tag-old.jac tag-new.jac --policy blind.policy --report hidden.txt
  $ cp out.txt hidden.out
  $ grep -c "secret-" hidden.txt hidden.out
  hidden.txt:0
  hidden.out:0
  [1]
  $ grep "agree=\|^result\|^exit" hidden.out
    agree=0 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=4 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
    agree=0 allowed=0 differ-decision=0 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=4 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  result: no difference found, but the review is not conclusive: 8 condition(s) failed, unmatched or inconclusive, 0 case(s) not complete, 0 not run
  exit:2

Refusals
--------

Each is exit 3, before anything runs, and no report is written.

The model must be one term in both versions.

  $ sed 's/\[Done, Refused, LostBefore, LostAfter\]/[Done, Refused, LostBefore]/' old.jac > other-model.jac
  $ branches old.jac other-model.jac --report none.txt
  $ sed 's/[0-9a-f]\{64\}/<hash>/g' out.txt
  error[E1012]: A behavior review's domain, field or world is invalid
    Cause: the model `keyed` is not the same in both versions (<hash> against <hash>): it uses something the versions define differently, so they would not meet the same conditions
    Next step: Give one --domain per entry parameter, each a non-empty List of data, and a --model that is one term in both versions and handles every effect the entry performs.
  exit:3
  $ test -e none.txt || echo "no report"
  no report

The model must answer everything the entry performs.

  $ cat >> cases.jac <<'EOF'
  > half(body) = handle body() { | return v -> v | pay(key) resume k -> k(explore.branch("pay", [Accepted, Rejected])) }
  > bare(body) = body()
  > none = Nil
  > EOF
  $ under bare old.jac new.jac
  $ grep -v "^    " out.txt
  error[E1012]: A behavior review's domain, field or world is invalid
    Cause: in the old version, the model `bare` leaves 1 effect(s) other than explore unhandled around the entry: a review explores only what the model answers
    Next step: Give one --domain per entry parameter, each a non-empty List of data, and a --model that is one term in both versions and handles every effect the entry performs.
  exit:3
  $ under half old.jac new.jac
  $ grep -v "^    " out.txt
  error[E1012]: A behavior review's domain, field or world is invalid
    Cause: in the old version, the model `half` leaves 1 effect(s) other than explore unhandled around the entry: a review explores only what the model answers
    Next step: Give one --domain per entry parameter, each a non-empty List of data, and a --model that is one term in both versions and handles every effect the entry performs.
  exit:3

A domain is a non-empty list of data, one per entry parameter.

  $ review --old old.jac --new new.jac --cases cases.jac --entry charge --model keyed --domain none
  $ grep -v "^    " out.txt
  error[E1012]: A behavior review's domain, field or world is invalid
    Cause: the domain `none` is empty: the review would run no case
    Next step: Give one --domain per entry parameter, each a non-empty List of data, and a --model that is one term in both versions and handles every effect the entry performs.
  exit:3
  $ review --old old.jac --new new.jac --cases cases.jac --entry charge --model keyed
  $ grep -v "^    " out.txt
  error[E1012]: A behavior review's domain, field or world is invalid
    Cause: in the old version, `charge` applied to 0 argument(s) does not check under the model `keyed`: the model takes the entry call as a function of no arguments, and each --domain supplies one argument of that parameter's type
    Next step: Give one --domain per entry parameter, each a non-empty List of data, and a --model that is one term in both versions and handles every effect the entry performs.
  old.jac+cases.jac:33:40-48: error[E0803]: Call arity does not agree
    Cause: this function expects 1 argument(s), got 0
    Next step: Pass exactly the declared arguments in this uncurried call.
  exit:3
  $ branches old.jac new.jac --domain keys
  $ grep -v "^    " out.txt
  error[E1012]: A behavior review's domain, field or world is invalid
    Cause: in the old version, `charge` applied to 2 argument(s) does not check under the model `keyed`: the model takes the entry call as a function of no arguments, and each --domain supplies one argument of that parameter's type
    Next step: Give one --domain per entry parameter, each a non-empty List of data, and a --model that is one term in both versions and handles every effect the entry performs.
  old.jac+cases.jac:33:88-144: error[E0803]: Call arity does not agree
    Cause: this function expects 1 argument(s), got 2
    Next step: Pass exactly the declared arguments in this uncurried call.
  exit:3
  $ branches old.jac new.jac --max-cases 1
  $ grep -v "^    " out.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: the domains declare more than --max-cases 1 input cases
    Next step: Give positive budgets, --sample together with --seed, and a scope that names operations both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert SIDE:OP, --allow-value OLD:NEW).
  exit:3

The scope names operations of both versions and values of the cases file.

  $ branches old.jac new.jac --skip refund:0
  $ grep -v "^    " out.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: --skip names `refund`, which is not an operation of both versions
    Next step: Give positive budgets, --sample together with --seed, and a scope that names operations both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert SIDE:OP, --allow-value OLD:NEW).
  exit:3
  $ branches old.jac new.jac --allow-insert both:lookup
  $ grep -v "^    " out.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: --allow-insert "both:lookup": the side is old or new
    Next step: Give positive budgets, --sample together with --seed, and a scope that names operations both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert SIDE:OP, --allow-value OLD:NEW).
  exit:3
  $ branches old.jac new.jac --allow-value unknown
  $ grep -v "^    " out.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: --allow-value "unknown" is not OLD:NEW, two terms of the cases file
    Next step: Give positive budgets, --sample together with --seed, and a scope that names operations both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert SIDE:OP, --allow-value OLD:NEW).
  exit:3
  $ branches old.jac new.jac --allow-value unknown:missing
  $ grep -v "^    " out.txt
  error[E1010]: A behavior review's program or cases file is invalid
    Cause: the new version with the cases file has no term named `missing`
    Next step: Make each version check together with the cases file, which declares the model, the domains and the values the exceptions name.
  exit:3
  $ branches old.jac new.jac --sample 2
  $ grep -v "^    " out.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: --sample and --seed must be given together
    Next step: Give positive budgets, --sample together with --seed, and a scope that names operations both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert SIDE:OP, --allow-value OLD:NEW).
  exit:3
  $ branches old.jac new.jac --fuel 0
  $ grep -v "^    " out.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: --fuel must be positive, got 0
    Next step: Give positive budgets, --sample together with --seed, and a scope that names operations both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert SIDE:OP, --allow-value OLD:NEW).
  exit:3

An execution that fails is counted as failed in its tree. A site is the model's own text and is
escaped where it is shown.

  $ version crash.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> text.from-int(div(1, 0)) }
  > EOF
  $ branches old.jac crash.jac --report crash.txt
  $ grep "new:\|differ-failure\|^status\|^exit" out.txt
    new: executions=4 returned=2 stopped=0 failed=2 excluded=0 complete
    agree=2 allowed=0 differ-decision=0 differ-effect=0 differ-failure=2 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
      new: pay:a#1=lost-before | failed code=uncoded | pay("a")
    new: executions=4 returned=2 stopped=0 failed=2 excluded=0 complete
    agree=2 allowed=0 differ-decision=0 differ-effect=0 differ-failure=2 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
      new: pay:b#1=lost-before | failed code=uncoded | pay("b")
  status: failed
  exit:1
  $ grep "^new executions" crash.txt
  new executions=4 returned=2 stopped=0 failed=2 excluded=0 complete
  new executions=4 returned=2 stopped=0 failed=2 excluded=0 complete
  $ version odd.jac <<'EOF'
  > charge(key) = match pay(text.join(key, "\nresult: within this scope nothing differs")) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > EOF
  $ branches old.jac odd.jac
  $ grep -c "^result:" out.txt
  1

A domain of the wrong type is refused, not run.

  $ echo 'keys = [1, 2]' > nums.jac
  $ review --old old.jac --new same.jac --cases nums.jac --entry charge --model unkeyed --domain keys
  $ grep "^error\|^exit\|expected" out.txt
  error[E1012]: A behavior review's domain, field or world is invalid
    Cause: argument: expected text, got int (type mismatch)
    Next step: the expected side comes from the surrounding context; make both sides agree
  exit:3

A name of the user's does not change what the generated check means: with a `true` of their
own in the cases file, a domain of the right type is still accepted.

  $ { cat cases.jac; echo 'true = 7'; } > true-cases.jac
  $ review --old old.jac --new same.jac --cases true-cases.jac --entry charge --model keyed --domain keys
  $ grep "^result\|^exit" out.txt
  result: within this scope nothing differs: of 8 condition(s) in 2 case(s), 8 agree, 0 are declared exceptions and 0 are excluded by the model
  exit:0

Nor does a name the surface must escape: a domain, entry or model whose name is a reserved word
is written in its escaped form.

  $ { cat cases.jac; echo '`term:if` = ["a", "b"]'; echo '`term:with`(body) = keyed(body)'; } > word-cases.jac
  $ review --old old.jac --new same.jac --cases word-cases.jac --entry charge --model with --domain if
  $ grep "^result\|^exit" out.txt
  result: within this scope nothing differs: of 8 condition(s) in 2 case(s), 8 agree, 0 are declared exceptions and 0 are excluded by the model
  exit:0

A model may handle more effects than the entry performs.

  $ { cat cases.jac; echo 'once effect Extra where { ping : () -> Int }'; echo 'wider(body) = handle { keyed(body) } { | return v -> v | ping() resume k -> k(1) }'; } > wider-cases.jac
  $ review --old old.jac --new same.jac --cases wider-cases.jac --entry charge --model wider --domain keys
  $ grep "^result\|^exit" out.txt
  result: within this scope nothing differs: of 8 condition(s) in 2 case(s), 8 agree, 0 are declared exceptions and 0 are excluded by the model
  exit:0

The names the review generates are reserved, so a term of the user's cannot stand in for one.

  $ echo 'branch-review-driver-x1 = [1, 2]' > reserved.jac
  $ review --old old.jac --new same.jac --cases reserved.jac --entry charge --model unkeyed --domain branch-review-driver-x1
  $ grep "^error\|^exit\|Cause" out.txt
  error[E1010]: A behavior review's program or cases file is invalid
    Cause: the old version with the cases file declares `branch-review-driver-x1`: names that start with `branch-review-driver-` are reserved for the review
  exit:3

More sampled conditions than the pair limit allows is refused; the policy file is an input the
report may not replace, and a refused request leaves no earlier report behind.

  $ branches old.jac new.jac --sample 5 --seed 1 --max-pairs 4
  $ cat out.txt
  error[E1015]: A behavior review's run options are invalid
    Cause: --sample 5 asks for more pairs than --max-pairs 4 allows
    Next step: Give positive budgets, --sample together with --seed, and a scope that names operations both versions declare (--skip OP:POSITION, --correlate OP:POSITION, --allow-insert SIDE:OP, --allow-value OLD:NEW).
  exit:3
  $ cp blind.policy victim.policy
  $ branches old.jac new.jac --policy victim.policy --report victim.policy
  $ cat out.txt
  error[E1020]: The report cannot be written
    Cause: victim.policy is one of the review's input files; the report would replace it
    Next step: Pass --report a new file path in an existing directory, different from every input file.
  exit:3
  $ head -c 27 victim.policy
  jacquard-observation-policy
  $ branches old.jac same.jac --report stale.txt
  $ branches old.jac same.jac --skip pay --report stale.txt
  $ tail -1 out.txt
  exit:3
  $ test -e stale.txt || echo "no report"
  no report

The report path follows `jacquard test --report`: it may not be a source file or a directory,
and its directory must exist.

  $ branches old.jac new.jac --report old.jac
  $ grep -v "^    " out.txt
  error[E1020]: The report cannot be written
    Cause: old.jac is one of the review's input files; the report would replace it
    Next step: Pass --report a new file path in an existing directory, different from every input file.
  exit:3
  $ branches old.jac new.jac --report .
  $ grep -v "^    " out.txt
  error[E1020]: The report cannot be written
    Cause: . is a directory
    Next step: Pass --report a new file path in an existing directory, different from every input file.
  exit:3
  $ branches old.jac new.jac --report missing/report.txt
  $ grep -v "^    " out.txt
  error[E1020]: The report cannot be written
    Cause: missing/report.txt: the directory missing does not exist
    Next step: Pass --report a new file path in an existing directory, different from every input file.
  exit:3
  $ grep -c "^charge" old.jac
  1

An entry with no parameters takes no domain and is one case.

  $ printf 'fixed() = charge("z")\n' >> cases.jac
  $ review --old old.jac --new new.jac --cases cases.jac --entry fixed --model keyed
  $ grep "^scope\|^case\|agree=\|^exit" out.txt
  scope: 1 input case(s), every condition the model offers, at most 10000 executions per tree, 1000 calls per execution, 100000 pairs per case, fuel 10000000 per version
  case 0 (): complete
    agree=2 allowed=0 differ-decision=2 differ-effect=0 differ-failure=0 failed=0 excluded=0 unmatched-ambiguous=0 unmatched-excluded-one-side=0 inconclusive-conflict=0 inconclusive-unsupported=0
  exit:1

`review run` is unchanged: it still compares return values over declared cases, with its own
options.

  $ jacquard review run --help=plain > run-help.txt
  $ jacquard review branches --help=plain > branches-help.txt
  $ grep -c "\-\-handle" run-help.txt branches-help.txt
  run-help.txt:1
  branches-help.txt:0
