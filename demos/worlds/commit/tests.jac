-- Tests of the model itself, through its two callers, three small probes and one bare `submit`. Every expected
-- list below was enumerated by hand from the rules in model.jac.
line(run) = match run { | (Run(value, book), path) ->
  $"{text.join-list(path, ",")} | {value} | applied={text.join-list(keys(book), ",")}" }
lines(duplicates, body) = text.join-list(list.map(explore.all(fn () -> commit-world(duplicates, body)), line), "\n")
books(duplicates, body) = list.map(explore.all(fn () -> commit-world(duplicates, body)), fn (run) -> match run { | (Run(value, book), path) -> book })
values(duplicates, body) = list.map(explore.all(fn () -> commit-world(duplicates, body)), fn (run) -> match run { | (Run(value, book), path) -> value })
same-lines(got, want, label) = check.eq(got, text.join-list(want, "\n"), text.eq, text.show, label)

-- probes: read twice after a timeout; submit again after a rejection; two keys in one call
read-twice(key) = match submit(key, "p") {
  | TimedOut -> { let first = status(key); let second = status(key); match (first, second) { | (Applied, Applied) -> "stable" | (NotApplied, NotApplied) -> "stable" | _ -> "changed" } }
  | _ -> "stable"
}
insist(key) = match submit(key, "p") { | Rejected -> match submit(key, "p") { | Accepted -> "accepted later" | Rejected -> "still rejected" | TimedOut -> "no answer" } | _ -> "not rejected" }
count-applied(all, key) = list.length(list.filter(all, fn (book) -> applied?(book, key)))
pair(a, b) = { let x = place(a, "p"); let y = place(b, "q"); $"{a}:{x} {b}:{y}" }

one-caller : Test
one-caller = Case("submit once, ask after a timeout: four executions", fn () ->
  same-lines(lines(Deduplicated, fn () -> place("k", "p")), [
    "submit:k=0 | placed | applied=k",
    "submit:k=1 | refused | applied=",
    "submit:k=2 | not placed | applied=",
    "submit:k=3 | placed | applied=k"
  ], "place"))

other-caller : Test
other-caller = Case("retry once with the same key, undo on giving up: eight executions", fn () ->
  same-lines(lines(Deduplicated, fn () -> enrol("k", "p", 1)), [
    "submit:k=0 | enrolled | applied=k",
    "submit:k=1 | refused | applied=",
    "submit:k=2,submit:k=0 | enrolled | applied=k",
    "submit:k=2,submit:k=1 | refused | applied=",
    "submit:k=2,submit:k=2 | gave up | applied=",
    "submit:k=2,submit:k=3 | withdrawn | applied=",
    "submit:k=3,submit-applied:k=0 | enrolled | applied=k",
    "submit:k=3,submit-applied:k=1 | withdrawn | applied="
  ], "enrol"))

timeouts : Test
timeouts = Case("a timeout hides both outcomes", fn () -> {
  let after = list.filter(explore.all(fn () -> commit-world(Deduplicated, fn () -> submit("k", "p"))), fn (run) -> match run { | (Run(TimedOut, book), path) -> True | _ -> False })
  check.eq(text.join-list(list.map(after, fn (run) -> match run { | (Run(reply, book), path) -> text.from-int(applications(book, "k")) }), ","), "0,1", text.eq, text.show, "one timeout without the change and one with it")
})

stable-reads : Test
stable-reads = Case("two reads after a timeout agree", fn () ->
  check.true(list.all?(values(Deduplicated, fn () -> read-twice("k")), fn (v) -> text.eq?(v, "stable")), "stable"))

rejection-is-final : Test
rejection-is-final = Case("a rejected key is never accepted later", fn () ->
  check.eq(lines(Deduplicated, fn () -> insist("k")), text.join-list([
    "submit:k=0 | not rejected | applied=k",
    "submit:k=1,submit-closed:k=0 | still rejected | applied=",
    "submit:k=1,submit-closed:k=1 | no answer | applied=",
    "submit:k=2 | not rejected | applied=",
    "submit:k=3 | not rejected | applied=k"
  ], "\n"), text.eq, text.show, "insist"))

pair-books() = books(Deduplicated, fn () -> pair("a", "b"))
distinct-keys : Test
distinct-keys = Group("two keys are independent", [
  Case("sixteen executions", fn () -> check.eq(list.length(pair-books()), 16, int.eq, int.show, "executions")),
  Case("half apply a", fn () -> check.eq(count-applied(pair-books(), "a"), 8, int.eq, int.show, "a")),
  Case("half apply b", fn () -> check.eq(count-applied(pair-books(), "b"), 8, int.eq, int.show, "b"))
])

isolation : Test
isolation = Case("executions do not share a ledger", fn () ->
  -- without de-duplication a shared ledger would show the first execution's change in the last
  check.eq(text.join-list(list.map(books(Permitted, fn () -> place("k", "p")), fn (book) -> text.from-int(applications(book, "k"))), ","), "1,0,0,1", text.eq, text.show, "applications per execution"))

at-most-once : Test
at-most-once = Case("with de-duplication no key is applied twice, by either caller", fn () ->
  check.true(
    list.all?(list.append(books(Deduplicated, fn () -> place("k", "p")), books(Deduplicated, fn () -> enrol("k", "p", 2))),
      fn (book) -> lt(applications(book, "k"), 2)),
    "at most one application"))

compensation : Test
compensation = Case("with de-duplication a withdrawn change is not applied", fn () ->
  check.true(
    list.all?(explore.all(fn () -> commit-world(Deduplicated, fn () -> enrol("k", "p", 2))),
      fn (run) -> match run { | (Run(value, book), path) -> if text.eq?(value, "withdrawn") then eq(applications(book, "k"), 0) else True }),
    "withdrawn means not applied"))

duplicates : Test
duplicates = Case("a service that does not de-duplicate applies a retried change twice", fn () ->
  same-lines(text.join-list(list.filter(text.split(lines(Permitted, fn () -> enrol("k", "p", 1)), "\n"), fn (l) -> text.contains?(l, "k,k")), "\n"), [
    "submit:k=3,submit-duplicate:k=0 | enrolled | applied=k,k"
  ], "the one execution with two applications"))
