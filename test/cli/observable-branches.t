The fixtures of the stateful-review design (`docs/designs/observable-branches.md`, DES.7), run
with what ships today. Every tree size, choice path, terminal value and operation trace the
design's tables use is printed here by `explore.all`; the pairings and verdicts in the design
are derived from these by hand. Nothing in this file is a new feature.

  $ export JACQUARD_PRELUDE=$PWD/../../prelude

One effect, two operations: `pay` asks an outside service to take a payment, and `lookup` asks
whether a payment was applied.

  $ cat > types.jac <<'EOF'
  > type Reply = | Accepted | Rejected | Timeout
  > 
  > type Standing = | Applied | NotApplied
  > 
  > multi effect Pay where {
  >   pay : (Text) -> Reply
  >   lookup : (Text) -> Standing
  > }
  > EOF

The old version reports a timed-out payment as unknown. The new version asks.

  $ cat > old-body.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> "unknown"
  >   }
  > EOF
  $ cat > new-body.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> match lookup(key) {
  >       | Applied -> "paid"
  >       | NotApplied -> "declined"
  >     }
  >   }
  > EOF

Three more versions: one that also changes an unrelated path (a rejected payment becomes
"paid"), one that retries a timed-out payment once, and one that returns early on an empty key.

  $ cat > regress-body.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "paid"
  >     | Timeout -> match lookup(key) {
  >       | Applied -> "paid"
  >       | NotApplied -> "declined"
  >     }
  >   }
  > EOF
  $ cat > retry-body.jac <<'EOF'
  > attempt(key, left) =
  >   match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> if eq(left, 0) then "unknown" else attempt(key, int.sub(left, 1))
  >   }
  > charge(key) = attempt(key, 1)
  > EOF
  $ cat > early-body.jac <<'EOF'
  > charge(key) =
  >   if text.eq?(key, "") then "invalid"
  >   else match pay(key) {
  >     | Accepted -> "paid"
  >     | Rejected -> "declined"
  >     | Timeout -> "unknown"
  >   }
  > EOF

Two payments in one call, in either order, and a version that pays twice.

  $ cat > two-old-body.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > both(a, b) = { let x = charge(a); let y = charge(b); $"{a}:{x} {b}:{y}" }
  > EOF
  $ cat > two-new-body.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > both(a, b) = { let y = charge(b); let x = charge(a); $"{a}:{x} {b}:{y}" }
  > EOF
  $ cat > swap-body.jac <<'EOF'
  > charge(key) = match pay(key) { | Accepted -> "paid" | Rejected -> "declined" | Timeout -> "unknown" }
  > both(a, b) = { let y = charge(b); let x = charge(a); $"{a}:{y} {b}:{x}" }
  > EOF
  $ cat > double-body.jac <<'EOF'
  > charge(key) =
  >   match pay(key) {
  >     | Accepted -> { let again = pay(key); "paid" }
  >     | Rejected -> "declined"
  >     | Timeout -> "unknown"
  >   }
  > EOF

Two models of the service. The eager model chooses the hidden outcome of a payment when `pay`
is called (a timeout may or may not have applied it) and answers `lookup` from its state. The
lazy model chooses only the reply at `pay`, and decides whether a timed-out payment was applied
the first time `lookup` asks. Both record the operations they answer, in order, by hand: that
record is what the design's observation boundary would produce.

  $ cat > model.jac <<'EOF'
  > type Hidden = | Done | Refused | LostBefore | LostAfter
  > 
  > reply-of(h) = match h { | Done -> Accepted | Refused -> Rejected | LostBefore -> Timeout | LostAfter -> Timeout }
  > applies?(h) = match h { | Done -> True | LostAfter -> True | Refused -> False | LostBefore -> False }
  > show-reply(r) = match r { | Accepted -> "Accepted" | Rejected -> "Rejected" | Timeout -> "Timeout" }
  > show-standing(s) = match s { | Applied -> "Applied" | NotApplied -> "NotApplied" }
  > standing-of(known, key) = match known {
  >   | Nil -> None
  >   | Cons((k, s), rest) -> if text.eq?(k, key) then Some(s) else standing-of(rest, key)
  > }
  > 
  > -- Eager model: the hidden outcome of a payment is one choice, made when `pay` is called.
  > -- `site(key)` names the choice. State is the list of keys whose payment was applied.
  > eager-world(site, body) = (handle body() {
  >   | return v -> fn (applied) -> (v, applied, [])
  >   | pay(key) resume k -> fn (applied) -> {
  >       let h = explore.branch(site(key), [Done, Refused, LostBefore, LostAfter])
  >       let applied2 = if applies?(h) then Cons(key, applied) else applied
  >       match k(reply-of(h))(applied2) { | (v, a, t) -> (v, a, Cons($"pay({key})={show-reply(reply-of(h))}", t)) }
  >     }
  >   | lookup(key) resume k -> fn (applied) -> {
  >       let s = if list.contains?(applied, key, text.eq) then Applied else NotApplied
  >       match k(s)(applied) { | (v, a, t) -> (v, a, Cons($"lookup({key})={show-standing(s)}", t)) }
  >     }
  > })([])
  > 
  > -- Lazy model: `pay` chooses only the reply; whether a timed-out payment was applied is
  > -- chosen the first time `lookup` asks, then remembered.
  > lazy-world(body) = (handle body() {
  >   | return v -> fn (known) -> (v, [])
  >   | pay(key) resume k -> fn (known) -> {
  >       let r = explore.branch($"pay:{key}", [Accepted, Rejected, Timeout])
  >       let known2 = match r { | Accepted -> Cons((key, Applied), known) | Rejected -> Cons((key, NotApplied), known) | Timeout -> known }
  >       match k(r)(known2) { | (v, t) -> (v, Cons($"pay({key})={show-reply(r)}", t)) }
  >     }
  >   | lookup(key) resume k -> fn (known) ->
  >       match standing-of(known, key) {
  >         | Some(s) -> match k(s)(known) { | (v, t) -> (v, Cons($"lookup({key})={show-standing(s)}", t)) }
  >         | None -> {
  >             let s = explore.branch($"settled:{key}", [Applied, NotApplied])
  >             match k(s)(Cons((key, s), known)) { | (v, t) -> (v, Cons($"lookup({key})={show-standing(s)}", t)) }
  >           }
  >       }
  > })([])
  > 
  > keyed(key) = $"pay:{key}"
  > unkeyed(key) = "pay"
  > 
  > show-eager(runs) = list.map(runs, fn (r) -> match r { | ((v, a, t), path) ->
  >   println($"{text.join-list(path, ",")} | {v} | applied={text.join-list(list.reverse(a), ",")} | {text.join-list(t, " ; ")}") })
  > show-lazy(runs) = list.map(runs, fn (r) -> match r { | ((v, t), path) ->
  >   println($"{text.join-list(path, ",")} | {v} | {text.join-list(t, " ; ")}") })
  > EOF

  $ show() {
  >   cat types.jac "$1" model.jac > all.jac
  >   echo "$2" >> all.jac
  >   jacquard run --allow console all.jac > out.txt 2>&1
  >   status=$?
  >   grep -v '^cons\|^nil' out.txt
  >   [ $status -eq 0 ] || echo "exit:$status"
  > }

Fixture A. Old and new under the eager model: four executions each, one per hidden outcome.

  $ show old-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> charge("k1"))))'
  pay:k1=0 | paid | applied=k1 | pay(k1)=Accepted
  pay:k1=1 | declined | applied= | pay(k1)=Rejected
  pay:k1=2 | unknown | applied= | pay(k1)=Timeout
  pay:k1=3 | unknown | applied=k1 | pay(k1)=Timeout
  $ show new-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> charge("k1"))))'
  pay:k1=0 | paid | applied=k1 | pay(k1)=Accepted
  pay:k1=1 | declined | applied= | pay(k1)=Rejected
  pay:k1=2 | declined | applied= | pay(k1)=Timeout ; lookup(k1)=NotApplied
  pay:k1=3 | paid | applied=k1 | pay(k1)=Timeout ; lookup(k1)=Applied

Fixture B. The same two versions under the lazy model: three executions against four. The old
version never asks `settled:k1`, so its one timeout execution stands for both answers.

  $ show old-body.jac 'show-lazy(explore.all(fn () -> lazy-world(fn () -> charge("k1"))))'
  pay:k1=0 | paid | pay(k1)=Accepted
  pay:k1=1 | declined | pay(k1)=Rejected
  pay:k1=2 | unknown | pay(k1)=Timeout
  $ show new-body.jac 'show-lazy(explore.all(fn () -> lazy-world(fn () -> charge("k1"))))'
  pay:k1=0 | paid | pay(k1)=Accepted
  pay:k1=1 | declined | pay(k1)=Rejected
  pay:k1=2,settled:k1=0 | paid | pay(k1)=Timeout ; lookup(k1)=Applied
  pay:k1=2,settled:k1=1 | declined | pay(k1)=Timeout ; lookup(k1)=NotApplied

Fixture C. The version with an unrelated edit, under the eager model.

  $ show regress-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> charge("k1"))))'
  pay:k1=0 | paid | applied=k1 | pay(k1)=Accepted
  pay:k1=1 | paid | applied= | pay(k1)=Rejected
  pay:k1=2 | declined | applied= | pay(k1)=Timeout ; lookup(k1)=NotApplied
  pay:k1=3 | paid | applied=k1 | pay(k1)=Timeout ; lookup(k1)=Applied

Fixture D. Two payments with an unkeyed choice site: both versions print the same sixteen path
labels, but the same label is a different condition in each (`pay=0,pay=1` rejects b in the
old version and a in the new one).

  $ show two-old-body.jac 'show-eager(explore.all(fn () -> eager-world(unkeyed, fn () -> both("a", "b"))))'
  pay=0,pay=0 | a:paid b:paid | applied=a,b | pay(a)=Accepted ; pay(b)=Accepted
  pay=0,pay=1 | a:paid b:declined | applied=a | pay(a)=Accepted ; pay(b)=Rejected
  pay=0,pay=2 | a:paid b:unknown | applied=a | pay(a)=Accepted ; pay(b)=Timeout
  pay=0,pay=3 | a:paid b:unknown | applied=a,b | pay(a)=Accepted ; pay(b)=Timeout
  pay=1,pay=0 | a:declined b:paid | applied=b | pay(a)=Rejected ; pay(b)=Accepted
  pay=1,pay=1 | a:declined b:declined | applied= | pay(a)=Rejected ; pay(b)=Rejected
  pay=1,pay=2 | a:declined b:unknown | applied= | pay(a)=Rejected ; pay(b)=Timeout
  pay=1,pay=3 | a:declined b:unknown | applied=b | pay(a)=Rejected ; pay(b)=Timeout
  pay=2,pay=0 | a:unknown b:paid | applied=b | pay(a)=Timeout ; pay(b)=Accepted
  pay=2,pay=1 | a:unknown b:declined | applied= | pay(a)=Timeout ; pay(b)=Rejected
  pay=2,pay=2 | a:unknown b:unknown | applied= | pay(a)=Timeout ; pay(b)=Timeout
  pay=2,pay=3 | a:unknown b:unknown | applied=b | pay(a)=Timeout ; pay(b)=Timeout
  pay=3,pay=0 | a:unknown b:paid | applied=a,b | pay(a)=Timeout ; pay(b)=Accepted
  pay=3,pay=1 | a:unknown b:declined | applied=a | pay(a)=Timeout ; pay(b)=Rejected
  pay=3,pay=2 | a:unknown b:unknown | applied=a | pay(a)=Timeout ; pay(b)=Timeout
  pay=3,pay=3 | a:unknown b:unknown | applied=a,b | pay(a)=Timeout ; pay(b)=Timeout
  $ show two-new-body.jac 'show-eager(explore.all(fn () -> eager-world(unkeyed, fn () -> both("a", "b"))))'
  pay=0,pay=0 | a:paid b:paid | applied=b,a | pay(b)=Accepted ; pay(a)=Accepted
  pay=0,pay=1 | a:declined b:paid | applied=b | pay(b)=Accepted ; pay(a)=Rejected
  pay=0,pay=2 | a:unknown b:paid | applied=b | pay(b)=Accepted ; pay(a)=Timeout
  pay=0,pay=3 | a:unknown b:paid | applied=b,a | pay(b)=Accepted ; pay(a)=Timeout
  pay=1,pay=0 | a:paid b:declined | applied=a | pay(b)=Rejected ; pay(a)=Accepted
  pay=1,pay=1 | a:declined b:declined | applied= | pay(b)=Rejected ; pay(a)=Rejected
  pay=1,pay=2 | a:unknown b:declined | applied= | pay(b)=Rejected ; pay(a)=Timeout
  pay=1,pay=3 | a:unknown b:declined | applied=a | pay(b)=Rejected ; pay(a)=Timeout
  pay=2,pay=0 | a:paid b:unknown | applied=a | pay(b)=Timeout ; pay(a)=Accepted
  pay=2,pay=1 | a:declined b:unknown | applied= | pay(b)=Timeout ; pay(a)=Rejected
  pay=2,pay=2 | a:unknown b:unknown | applied= | pay(b)=Timeout ; pay(a)=Timeout
  pay=2,pay=3 | a:unknown b:unknown | applied=a | pay(b)=Timeout ; pay(a)=Timeout
  pay=3,pay=0 | a:paid b:unknown | applied=b,a | pay(b)=Timeout ; pay(a)=Accepted
  pay=3,pay=1 | a:declined b:unknown | applied=b | pay(b)=Timeout ; pay(a)=Rejected
  pay=3,pay=2 | a:unknown b:unknown | applied=b | pay(b)=Timeout ; pay(a)=Timeout
  pay=3,pay=3 | a:unknown b:unknown | applied=b,a | pay(b)=Timeout ; pay(a)=Timeout

With the request key in the site, the conditions are named the same way in both versions.

  $ show two-old-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> both("a", "b"))))'
  pay:a=0,pay:b=0 | a:paid b:paid | applied=a,b | pay(a)=Accepted ; pay(b)=Accepted
  pay:a=0,pay:b=1 | a:paid b:declined | applied=a | pay(a)=Accepted ; pay(b)=Rejected
  pay:a=0,pay:b=2 | a:paid b:unknown | applied=a | pay(a)=Accepted ; pay(b)=Timeout
  pay:a=0,pay:b=3 | a:paid b:unknown | applied=a,b | pay(a)=Accepted ; pay(b)=Timeout
  pay:a=1,pay:b=0 | a:declined b:paid | applied=b | pay(a)=Rejected ; pay(b)=Accepted
  pay:a=1,pay:b=1 | a:declined b:declined | applied= | pay(a)=Rejected ; pay(b)=Rejected
  pay:a=1,pay:b=2 | a:declined b:unknown | applied= | pay(a)=Rejected ; pay(b)=Timeout
  pay:a=1,pay:b=3 | a:declined b:unknown | applied=b | pay(a)=Rejected ; pay(b)=Timeout
  pay:a=2,pay:b=0 | a:unknown b:paid | applied=b | pay(a)=Timeout ; pay(b)=Accepted
  pay:a=2,pay:b=1 | a:unknown b:declined | applied= | pay(a)=Timeout ; pay(b)=Rejected
  pay:a=2,pay:b=2 | a:unknown b:unknown | applied= | pay(a)=Timeout ; pay(b)=Timeout
  pay:a=2,pay:b=3 | a:unknown b:unknown | applied=b | pay(a)=Timeout ; pay(b)=Timeout
  pay:a=3,pay:b=0 | a:unknown b:paid | applied=a,b | pay(a)=Timeout ; pay(b)=Accepted
  pay:a=3,pay:b=1 | a:unknown b:declined | applied=a | pay(a)=Timeout ; pay(b)=Rejected
  pay:a=3,pay:b=2 | a:unknown b:unknown | applied=a | pay(a)=Timeout ; pay(b)=Timeout
  pay:a=3,pay:b=3 | a:unknown b:unknown | applied=a,b | pay(a)=Timeout ; pay(b)=Timeout
  $ show two-new-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> both("a", "b"))))'
  pay:b=0,pay:a=0 | a:paid b:paid | applied=b,a | pay(b)=Accepted ; pay(a)=Accepted
  pay:b=0,pay:a=1 | a:declined b:paid | applied=b | pay(b)=Accepted ; pay(a)=Rejected
  pay:b=0,pay:a=2 | a:unknown b:paid | applied=b | pay(b)=Accepted ; pay(a)=Timeout
  pay:b=0,pay:a=3 | a:unknown b:paid | applied=b,a | pay(b)=Accepted ; pay(a)=Timeout
  pay:b=1,pay:a=0 | a:paid b:declined | applied=a | pay(b)=Rejected ; pay(a)=Accepted
  pay:b=1,pay:a=1 | a:declined b:declined | applied= | pay(b)=Rejected ; pay(a)=Rejected
  pay:b=1,pay:a=2 | a:unknown b:declined | applied= | pay(b)=Rejected ; pay(a)=Timeout
  pay:b=1,pay:a=3 | a:unknown b:declined | applied=a | pay(b)=Rejected ; pay(a)=Timeout
  pay:b=2,pay:a=0 | a:paid b:unknown | applied=a | pay(b)=Timeout ; pay(a)=Accepted
  pay:b=2,pay:a=1 | a:declined b:unknown | applied= | pay(b)=Timeout ; pay(a)=Rejected
  pay:b=2,pay:a=2 | a:unknown b:unknown | applied= | pay(b)=Timeout ; pay(a)=Timeout
  pay:b=2,pay:a=3 | a:unknown b:unknown | applied=a | pay(b)=Timeout ; pay(a)=Timeout
  pay:b=3,pay:a=0 | a:paid b:unknown | applied=b,a | pay(b)=Timeout ; pay(a)=Accepted
  pay:b=3,pay:a=1 | a:declined b:unknown | applied=b | pay(b)=Timeout ; pay(a)=Rejected
  pay:b=3,pay:a=2 | a:unknown b:unknown | applied=b | pay(b)=Timeout ; pay(a)=Timeout
  pay:b=3,pay:a=3 | a:unknown b:unknown | applied=b,a | pay(b)=Timeout ; pay(a)=Timeout

A version that charges b first and labels each result with the other key. Under the unkeyed site
its sixteen values equal the old version's label for label, and with the key hidden so would its
traces; under the keyed site the same condition gives a different value (`pay:a=1,pay:b=0` is
`a:declined b:paid` in the old version above).

  $ show swap-body.jac 'show-eager(explore.all(fn () -> eager-world(unkeyed, fn () -> both("a", "b"))))'
  pay=0,pay=0 | a:paid b:paid | applied=b,a | pay(b)=Accepted ; pay(a)=Accepted
  pay=0,pay=1 | a:paid b:declined | applied=b | pay(b)=Accepted ; pay(a)=Rejected
  pay=0,pay=2 | a:paid b:unknown | applied=b | pay(b)=Accepted ; pay(a)=Timeout
  pay=0,pay=3 | a:paid b:unknown | applied=b,a | pay(b)=Accepted ; pay(a)=Timeout
  pay=1,pay=0 | a:declined b:paid | applied=a | pay(b)=Rejected ; pay(a)=Accepted
  pay=1,pay=1 | a:declined b:declined | applied= | pay(b)=Rejected ; pay(a)=Rejected
  pay=1,pay=2 | a:declined b:unknown | applied= | pay(b)=Rejected ; pay(a)=Timeout
  pay=1,pay=3 | a:declined b:unknown | applied=a | pay(b)=Rejected ; pay(a)=Timeout
  pay=2,pay=0 | a:unknown b:paid | applied=a | pay(b)=Timeout ; pay(a)=Accepted
  pay=2,pay=1 | a:unknown b:declined | applied= | pay(b)=Timeout ; pay(a)=Rejected
  pay=2,pay=2 | a:unknown b:unknown | applied= | pay(b)=Timeout ; pay(a)=Timeout
  pay=2,pay=3 | a:unknown b:unknown | applied=a | pay(b)=Timeout ; pay(a)=Timeout
  pay=3,pay=0 | a:unknown b:paid | applied=b,a | pay(b)=Timeout ; pay(a)=Accepted
  pay=3,pay=1 | a:unknown b:declined | applied=b | pay(b)=Timeout ; pay(a)=Rejected
  pay=3,pay=2 | a:unknown b:unknown | applied=b | pay(b)=Timeout ; pay(a)=Timeout
  pay=3,pay=3 | a:unknown b:unknown | applied=b,a | pay(b)=Timeout ; pay(a)=Timeout
  $ show swap-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> both("a", "b"))))' > swap-keyed.txt
  $ grep -c . swap-keyed.txt
  16
  $ grep 'pay:b=0,pay:a=1 ' swap-keyed.txt
  pay:b=0,pay:a=1 | a:paid b:declined | applied=b | pay(b)=Accepted ; pay(a)=Rejected

Fixture E. The retrying version has ten executions. With a limit of eight the exploration is
capped, and today it returns nothing.

  $ show retry-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> charge("k1"))))'
  pay:k1=0 | paid | applied=k1 | pay(k1)=Accepted
  pay:k1=1 | declined | applied= | pay(k1)=Rejected
  pay:k1=2,pay:k1=0 | paid | applied=k1 | pay(k1)=Timeout ; pay(k1)=Accepted
  pay:k1=2,pay:k1=1 | declined | applied= | pay(k1)=Timeout ; pay(k1)=Rejected
  pay:k1=2,pay:k1=2 | unknown | applied= | pay(k1)=Timeout ; pay(k1)=Timeout
  pay:k1=2,pay:k1=3 | unknown | applied=k1 | pay(k1)=Timeout ; pay(k1)=Timeout
  pay:k1=3,pay:k1=0 | paid | applied=k1,k1 | pay(k1)=Timeout ; pay(k1)=Accepted
  pay:k1=3,pay:k1=1 | declined | applied=k1 | pay(k1)=Timeout ; pay(k1)=Rejected
  pay:k1=3,pay:k1=2 | unknown | applied=k1 | pay(k1)=Timeout ; pay(k1)=Timeout
  pay:k1=3,pay:k1=3 | unknown | applied=k1,k1 | pay(k1)=Timeout ; pay(k1)=Timeout
  $ show retry-body.jac 'show-eager(explore.up-to(8, fn () -> eager-world(keyed, fn () -> charge("k1"))))'
  error[E0905]: An exploration stopped at its execution limit.
    Cause: explore stopped after 8 executions, before every outcome was explored
    Next step: Raise the limit with explore.up-to(limit, thunk), or explore fewer outcomes.
  exit:2

Fixture F. An early exit: one execution with no choice at all.

  $ show early-body.jac 'show-eager(explore.all(fn () -> eager-world(keyed, fn () -> charge(""))))'
   | invalid | applied= | 

The gap in what ships. `review run` observes operations at the root only, so operations a
`--wrap` handler answers are not compared: a version that pays twice agrees with one that pays
once.

  $ cat > cases.jac <<'EOF'
  > keys = ["k1"]
  > 
  > always-accepts(body) = handle body() {
  >   | return v -> v
  >   | pay(key) resume k -> k(Accepted)
  >   | lookup(key) resume k -> k(Applied)
  > }
  > EOF
  $ cat types.jac old-body.jac > old.jac
  $ cat types.jac double-body.jac > double.jac
  $ jacquard review run --old old.jac --new double.jac --cases cases.jac --entry charge \
  >   --domain keys --wrap always-accepts -o report.txt > review.out
  $ sed -n '4,7p' review.out
  Status exhaustive-complete, on the 1 declared case.
    1 run: 1 agree, 0 differ, 0 inconclusive, 0 failed in both, 0 unrun.
  
  The versions agree on the 1 declared case.
  $ grep -c 'pay' report.txt
  0
  [1]
