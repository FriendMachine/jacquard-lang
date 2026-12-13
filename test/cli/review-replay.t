Replay and export from a saved behavior review report (REV.2,
docs/behavior-review.md §8).

  $ export JACQUARD_PRELUDE=$PWD/../../prelude

The scheduling review of review.t, with a Text in the result so the exported
pattern has one.

  $ cat > old.jac <<'JACQUARD'
  > type Worker = | W1 | W2 | W3
  > type State = | Up | Down
  > type Availability = | Availability(w1: State, w2: State, w3: State)
  > type Priority = | High | Low
  > type Assignment = | Dispatch(Worker, Text) | Hold | Queue
  > 
  > up?(a, w) = match w {
  >   | W1 -> match availability.w1(a) { | Up -> True | Down -> False }
  >   | W2 -> match availability.w2(a) { | Up -> True | Down -> False }
  >   | W3 -> match availability.w3(a) { | Up -> True | Down -> False }
  > }
  > 
  > available(a) = list.filter([W1, W2, W3], fn (w) -> up?(a, w))
  > 
  > assign : (Priority, Availability) ->{} Assignment
  > assign(job, a) = match available(a) {
  >   | Nil -> Queue
  >   | Cons(w, _) -> Dispatch(w, "first \"up\"")
  > }
  > JACQUARD
  $ sed 's/^  | Nil -> Queue$/  | Nil -> Queue\n  | Cons(w, Nil) -> match job { | High -> Dispatch(w, "only") | Low -> Hold }/' old.jac > new.jac
  $ cat > cases.jac <<'JACQUARD'
  > priorities = [High, Low]
  > availabilities = [
  >   Availability(Up, Up, Up), Availability(Up, Up, Down),
  >   Availability(Up, Down, Up), Availability(Up, Down, Down),
  >   Availability(Down, Up, Up), Availability(Down, Up, Down),
  >   Availability(Down, Down, Up), Availability(Down, Down, Down)]
  > count-up(job, a) = list.length(available(a))
  > JACQUARD
  $ review() { jacquard review "$@" --old old.jac --new new.jac --cases cases.jac --entry assign --domain priorities --domain availabilities --field count-up; }
  $ review run -o report.txt > report.out; echo "exit=$?"
  exit=1
  $ sed -n 5,5p report.out
    16 run: 10 agree, 6 differ, 0 inconclusive, 0 failed in both, 0 unrun.

Replay reruns one case under both versions. The files and names must make the
report's request; the budget and mode are read from the report. A witness is
reproduced when both observed runs equal the report's bytes.

  $ review replay report.txt --case 3; echo "exit=$?"
  Replay of case 3 (4 of 16) from behavior review 2922719b7d012511e53b459184a30b2b20f58985875c18fa2490699d6431dba9
    arguments: high, availability(up, down, down)
    old: dispatch(w1, "first \"up\"")
    new: dispatch(w1, "only")
    verdict: differ:decision (the report says differ:decision)
  Reproduced: both versions ran as the report records, and both observed runs equal its witness byte for byte.
  exit=0
  $ review replay report.txt --case 0 > agree.out; echo "exit=$?"
  exit=0
  $ sed -n 2,6p agree.out
    arguments: high, availability(up, up, up)
    old: dispatch(w1, "first \"up\"")
    new: dispatch(w1, "first \"up\"")
    verdict: agree (the report says agree)
  Reproduced: both versions ran as the report records.

Replay refuses a case the report does not have, and files that do not make the
report's request: a changed version, a changed policy, a dropped field. The
refusal names the request line, and comes before any field or case runs: a
cases file whose field never returns is refused for its identity, not run.

  $ review replay report.txt --case 16 > step1.out 2>&1; echo "exit=$?"
  exit=3
  $ sed -n 2p step1.out
    Cause: the report declares 16 cases; there is no case 16
  $ cause() { sed -n 2p "$1"; }
  $ sed 's/"only"/"sole"/' new.jac > edited.jac
  $ jacquard review replay report.txt --case 3 --old old.jac --new edited.jac --cases cases.jac --entry assign --domain priorities --domain availabilities --field count-up > edited.out 2>&1; echo "exit=$?"
  exit=3
  $ cause edited.out
    Cause: these files and options do not make the report's request: its `new` line differs (the request pins each source, the entry, domains, fields, handlers, wrap, policy and toolchain by identity)
  $ printf 'jacquard-observation-policy format=1\nresult=ignore field-bytes=4096 interface=none\nunlisted=record arguments=all result=ignore output=compare\noperations=0\n' > blind.policy
  $ review replay report.txt --case 3 --policy blind.policy > policy.out 2>&1; echo "exit=$?"
  exit=3
  $ cause policy.out
    Cause: these files and options do not make the report's request: its `policy` line differs (the request pins each source, the entry, domains, fields, handlers, wrap, policy and toolchain by identity)
  $ jacquard review replay report.txt --case 3 --old old.jac --new new.jac --cases cases.jac --entry assign --domain priorities --domain availabilities > field.out 2>&1; echo "exit=$?"
  exit=3
  $ cause field.out
    Cause: these files and options do not make the report's request: its `old` line differs (the request pins each source, the entry, domains, fields, handlers, wrap, policy and toolchain by identity)
  $ sed 's/^count-up(job, a) = .*/spin(n) = spin(int.add(n, 1))\ncount-up(job, a) = spin(0)/' cases.jac > spin-cases.jac
  $ jacquard review replay report.txt --case 3 --old old.jac --new new.jac --cases spin-cases.jac --entry assign --domain priorities --domain availabilities --field count-up > spin.out 2>&1; echo "exit=$?"
  exit=3
  $ cause spin.out
    Cause: these files and options do not make the report's request: its `old` line differs (the request pins each source, the entry, domains, fields, handlers, wrap, policy and toolchain by identity)
  $ jacquard review replay report.txt --case 3 --old old.jac --new missing.jac --cases cases.jac --entry assign --domain priorities --domain availabilities > missing.out 2>&1; echo "exit=$?"
  exit=124

A report is read strictly: a changed count, a report cut inside a witness, a
block length no file could hold and trailing bytes are refused. No report bytes
are echoed: a request line renamed in the report is not named in the refusal.

  $ sed 's/^counts cases=16 agree=10/counts cases=16 agree=9/' report.txt > counts.txt
  $ review replay counts.txt --case 3 > counts.out 2>&1; echo "exit=$?"
  exit=3
  $ cause counts.out
    Cause: the report is not behavior-review-report format 1: the counts line
  $ head -c $(( $(grep -b '^new bytes=' report.txt | head -1 | cut -d: -f1) + 30 )) report.txt > cut.txt
  $ review replay cut.txt --case 3 > cut.out 2>&1; echo "exit=$?"
  exit=3
  $ cause cut.out
    Cause: the report is not behavior-review-report format 1: a witness's new run
  $ printf 'jacquard-behavior-review-report format=1\nrequest bytes=4611686018427387903\nx\n' > huge.txt
  $ review replay huge.txt --case 3 > huge.out 2>&1; echo "exit=$?"
  exit=3
  $ cause huge.out
    Cause: the report is not behavior-review-report format 1: the request block
  $ sed 's/^policy /POLICY /' report.txt > renamed.txt
  $ review replay renamed.txt --case 3 > renamed.out 2>&1; echo "exit=$?"
  exit=3
  $ grep -c POLICY renamed.out
  0
  [1]
  $ cause renamed.out
    Cause: these files and options do not make the report's request: its `policy` line differs (the request pins each source, the entry, domains, fields, handlers, wrap, policy and toolchain by identity)
  $ { cat report.txt; echo extra; } > trailing.txt
  $ review replay trailing.txt --case 3 > trailing.out 2>&1; echo "exit=$?"
  exit=3
  $ cause trailing.out
    Cause: the report is not behavior-review-report format 1: the claims line is missing, or bytes follow it

A witness whose recorded run was altered is read (it is well formed) and not
reproduced.

  $ sed 's/"only"/"sole"/' report.txt > altered.txt
  $ cmp -s report.txt altered.txt; echo "same=$?"
  same=1
  $ review replay altered.txt --case 3 > altered.out 2>&1; echo "exit=$?"
  exit=1
  $ tail -1 altered.out
  Not reproduced: the new version's observed run differs from the report's witness.

A case the report did not run cannot be replayed from it.

  $ review run --max-cases 10 -o bounded.txt > /dev/null; echo "exit=$?"
  exit=1
  $ review replay bounded.txt --case 12 > unrun.out 2>&1; echo "exit=$?"
  exit=3
  $ cause unrun.out
    Cause: the report did not run case 12 (it is unrun there), so there is nothing to reproduce

Export writes a hermetic Case that pins the new version's result, with the old
result in a comment. It passes on the new version and fails on the old one.

  $ review export report.txt --case 3 -o pinned.jac; echo "exit=$?"
  exit=0
  $ cat pinned.jac
  -- Regression case exported by `jacquard review export`.
  -- From case 3 (4 of 16) of behavior review 2922719b7d012511e53b459184a30b2b20f58985875c18fa2490699d6431dba9.
  -- It pins the new version's result. The old version returned: dispatch(w1, "first \"up\"")
  -- Run: jacquard test new.jac cases.jac <this file>
  review-case3 : Test
  review-case3 = Case("assign: review case 3", fn () -> {
    let returned = assign(High, Availability(Up, Down, Down))
    check.true(match returned { | Dispatch(W1, "only") -> True | _ -> False }, "assign returned something else in review case 3")
  })
  $ jacquard test --cache-dir cache new.jac cases.jac pinned.jac; echo "exit=$?"
  PASS review-case3/assign: review case 3 (1 check)
  1 passed, 0 failed, 0 skipped, 0 refused
  cache: 0 hit, 1 ran
  exit=0
  $ jacquard test --no-cache old.jac cases.jac pinned.jac > on-old.out; echo "exit=$?"
  exit=1
  $ sed -n 1p on-old.out
  FAIL review-case3/assign: review case 3

The exported case is cached like any test, keyed by what it calls: a second run
is a hit, and an edit to the entry runs it again.

  $ jacquard test --cache-dir cache new.jac cases.jac pinned.jac > step2.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step2.out
  cache: 1 hit, 0 ran
  $ jacquard test --cache-dir cache edited.jac cases.jac pinned.jac > step3.out 2>&1; echo "exit=$?"
  exit=1
  $ tail -1 step3.out
  cache: 0 hit, 1 ran

An agreeing case exports as unchanged-behaviour coverage and passes on both.

  $ review export report.txt --case 0 -o kept.jac; echo "exit=$?"
  exit=0
  $ sed -n 3p kept.jac
  -- It pins the new version's result. The old version returns the same: this case guards behaviour the change kept.
  $ jacquard test --no-cache new.jac cases.jac kept.jac > step4.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step4.out
  1 passed, 0 failed, 0 skipped, 0 refused
  $ jacquard test --no-cache old.jac cases.jac kept.jac > step5.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step5.out
  1 passed, 0 failed, 0 skipped, 0 refused

A report whose policy hides results has nothing to pin, so no hidden value
reaches an export or its comment.

  $ review run --policy blind.policy -o blind.txt > /dev/null; echo "exit=$?"
  exit=0
  $ review export blind.txt --case 3 --policy blind.policy -o hidden.jac > hidden.out 2>&1; echo "exit=$?"
  exit=3
  $ cause hidden.out
    Cause: the policy does not record the new version's result in full (results are ignored, or the field limit cut it), so there is nothing to pin
  $ test -e hidden.jac; echo "written=$?"
  written=1

A result the field limit cut is inconclusive in the review, and is not exported either.

  $ printf 'jacquard-observation-policy format=1\nresult=compare field-bytes=4 interface=none\nunlisted=record arguments=all result=ignore output=compare\noperations=0\n' > short.policy
  $ review run --policy short.policy -o short.txt > /dev/null; echo "exit=$?"
  exit=1
  $ review export short.txt --case 0 --policy short.policy -o short.jac > short.out 2>&1; echo "exit=$?"
  exit=3
  $ cause short.out
    Cause: case 0 is inconclusive; nothing certain can be pinned

Cases that differ only in observed operations, and reviews whose world is a
root model, are not exported; a wrapped world is.

  $ cat > notify-old.jac <<'JACQUARD'
  > once effect Notify where {
  >   notify : (Text) -> ()
  > }
  > 
  > route : (Int) ->{Notify} Int
  > route(n) = {
  >   notify("routed")
  >   n
  > }
  > JACQUARD
  $ sed 's/notify("routed")/notify("queued")/' notify-old.jac > notify-new.jac
  $ printf 'sizes = [1, 2]\nack(t) = ()\nquiet(thunk) = handle thunk() { | return v -> v | notify(t) resume k -> k(()) }\n' > notify-cases.jac
  $ notify() { jacquard review "$@" --old notify-old.jac --new notify-new.jac --cases notify-cases.jac --entry route --domain sizes; }
  $ notify run --handle notify=ack -o effects.txt > /dev/null; echo "exit=$?"
  exit=1
  $ notify replay effects.txt --case 0 --handle notify=ack > step6.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step6.out
  Reproduced: both versions ran as the report records, and both observed runs equal its witness byte for byte.
  $ notify export effects.txt --case 0 --handle notify=ack -o effect.jac > effect.out 2>&1; echo "exit=$?"
  exit=3
  $ cause effect.out
    Cause: case 0 differs only in its observed operations; a Case that pins its result would pass on both versions
  $ notify replay effects.txt --case 0 > nomodel.out 2>&1; echo "exit=$?"
  exit=3
  $ cause nomodel.out
    Cause: missing world configuration: the old case performs effect `Notify`, and not every one of its operations is --handle'd
  $ notify run --wrap quiet -o wrapped.txt > /dev/null; echo "exit=$?"
  exit=0
  $ notify export wrapped.txt --case 1 --wrap quiet -o wrapped.jac; echo "exit=$?"
  exit=0
  $ sed -n 7p wrapped.jac
    let returned = quiet(fn () -> route(2))
  $ jacquard test --no-cache notify-new.jac notify-cases.jac wrapped.jac > step7.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step7.out
  1 passed, 0 failed, 0 skipped, 0 refused

The exported case calls the wrap, so an edit to the cases file runs it again.

  $ jacquard test --cache-dir wcache notify-new.jac notify-cases.jac wrapped.jac > step8.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step8.out
  cache: 0 hit, 1 ran
  $ jacquard test --cache-dir wcache notify-new.jac notify-cases.jac wrapped.jac > step9.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step9.out
  cache: 1 hit, 0 ran
  $ sed 's/k(())/{ let unit = (); k(unit) }/' notify-cases.jac > notify-edited.jac
  $ jacquard test --cache-dir wcache notify-new.jac notify-edited.jac wrapped.jac > step10.out 2>&1; echo "exit=$?"
  exit=0
  $ tail -1 step10.out
  cache: 0 hit, 1 ran


