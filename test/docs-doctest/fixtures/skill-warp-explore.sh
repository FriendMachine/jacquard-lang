cat > door.jac <<'EOF'
type Reply = | Granted | Denied | Timeout

multi effect Badge where {
  scan : (Text) -> Reply
}

-- A timeout is retried once; a denial is final.
enter(person) =
  match scan(person) {
    | Granted -> True
    | Denied -> False
    | Timeout -> match scan(person) { | Granted -> True | _ -> False }
  }
EOF
cat > door-test.jac <<'EOF'
badge-world(body) =
  handle body() {
    | return v -> v
    | scan(_) resume k -> k(explore.branch("scan", [Granted, Denied, Timeout]))
  }

-- A reader that never times out: a Timeout prunes its execution.
steady-world(body) =
  handle body() {
    | return v -> v
    | scan(_) resume k ->
        match explore.branch("scan", [Granted, Denied, Timeout]) {
          | Timeout -> explore.branch("pruned", [])
          | reply -> k(reply)
        }
  }

door-runs() = explore.all(fn () -> badge-world(fn () -> enter("ada")))

-- Entry needs a granted scan (outcome 0), and two scans at most.
sound?((entered, path)) =
  bool.and(
    bool.or(bool.not(entered), list.contains?(path, "scan=0", text.eq)),
    int.lt?(list.length(path), 3))

enter-explored : Test
enter-explored =
  Case("enter on every reply", fn () ->
    check.true(list.all?(door-runs(), sound?), "granted scan, two scans at most"))

steady-explored : Test
steady-explored =
  Case("enter with no timeouts", fn () -> {
    let runs = explore.all(fn () -> steady-world(fn () -> enter("ada")))
    check.eq(list.length(runs), 2, int.eq, int.show, "granted and denied only")
  })

-- Deliberately false: after a timeout, a failed retry keeps the door shut.
locked-out?((entered, path)) =
  bool.and(bool.not(entered), list.contains?(path, "scan=2", text.eq))

never-locked-out : Test
never-locked-out =
  Case("a timeout never locks anyone out", fn () ->
    check.eq(
      list.map(list.filter(door-runs(), locked-out?), fn ((_, path)) -> path),
      [],
      eq.for-list(eq.for-list(text.eq)),
      show.for-list(show.for-list(text.show)),
      "paths that time out and stay shut"))
EOF
jacquard test --no-cache door.jac door-test.jac
