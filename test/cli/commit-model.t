A reusable model of a remote commit whose reply can be lost, and two callers that share it
(WORLD.1, demos/worlds/commit/README.md).

  $ export JACQUARD_PRELUDE=$PWD/../../prelude
  $ cp ../../demos/worlds/commit/*.jac .

The model's own tests, as the launcher runs them.

  $ JACQUARD=jacquard sh ../../demos/worlds/commit/run.sh
  PASS at-most-once/with de-duplication no key is applied twice, by either caller (1 check, 17 executions explored, complete)
  PASS compensation/with de-duplication a withdrawn change is not applied (1 check, 13 executions explored, complete)
  PASS distinct-keys/two keys are independent/sixteen executions (1 check, 16 executions explored, complete)
  PASS distinct-keys/two keys are independent/half apply a (1 check, 16 executions explored, complete)
  PASS distinct-keys/two keys are independent/half apply b (1 check, 16 executions explored, complete)
  PASS duplicates/a service that does not de-duplicate applies a retried change twice (1 check, 10 executions explored, complete)
  PASS isolation/executions do not share a ledger (1 check, 4 executions explored, complete)
  PASS one-caller/submit once, ask after a timeout: four executions (1 check, 4 executions explored, complete)
  PASS other-caller/retry once with the same key, undo on giving up: eight executions (1 check, 8 executions explored, complete)
  PASS rejection-is-final/a rejected key is never accepted later (1 check, 5 executions explored, complete)
  PASS stable-reads/two reads after a timeout agree (1 check, 4 executions explored, complete)
  PASS timeouts/a timeout hides both outcomes (1 check, 4 executions explored, complete)
  12 passed, 0 failed, 0 skipped, 0 refused

The reusable part is counted apart from its callers and its tests: lines that are neither blank
nor comments. The README's table repeats these numbers.

  $ for f in model clients tests; do echo "$f $(grep -vc '^ *$\|^ *--' $f.jac)"; done
  model 54
  clients 14
  tests 77
  $ grep -c '^| `model.jac` (the reusable part) | 54 |$' ../../demos/worlds/commit/README.md
  1
  $ grep -c '^| `clients.jac` (two callers) | 14 |$' ../../demos/worlds/commit/README.md
  1
  $ grep -c '^| `tests.jac` | 77 |$' ../../demos/worlds/commit/README.md
  1

The model names no business rule: it is checked by itself, and its signature says what it
handles and what it leaves.

  $ jacquard check model.jac --print-sigs > sigs.txt
  $ grep '^commit-world\|^attempt' sigs.txt
  attempt : (Duplicates, Ledger, Text) ->{Explore} Hidden
  commit-world : forall a | e. (Duplicates, () ->{Commit | e} a) ->{Explore | e} Run a

The two trees, one line per execution: path, the caller's value, and the keys the service
applied.

  $ cat > show.jac <<'EOF'
  > show(duplicates, body) = list.map(explore.all(fn () -> commit-world(duplicates, body)), fn (run) -> println(line(run)))
  > EOF
  $ tree() {
  >   cat model.jac clients.jac tests.jac show.jac > all.jac
  >   echo "$1" >> all.jac
  >   jacquard run --allow console all.jac > out.txt 2>&1
  >   status=$?
  >   grep -v '^cons\|^nil' out.txt
  >   [ $status -eq 0 ] || echo "exit:$status"
  > }
  $ tree 'show(Deduplicated, fn () -> place("k", "p"))'
  submit:k=0 | placed | applied=k
  submit:k=1 | refused | applied=
  submit:k=2 | not placed | applied=
  submit:k=3 | placed | applied=k
  $ tree 'show(Deduplicated, fn () -> enrol("k", "p", 1))'
  submit:k=0 | enrolled | applied=k
  submit:k=1 | refused | applied=
  submit:k=2,submit:k=0 | enrolled | applied=k
  submit:k=2,submit:k=1 | refused | applied=
  submit:k=2,submit:k=2 | gave up | applied=
  submit:k=2,submit:k=3 | withdrawn | applied=
  submit:k=3,submit-applied:k=0 | enrolled | applied=k
  submit:k=3,submit-applied:k=1 | withdrawn | applied=

Without de-duplication the same caller reaches ten executions, and in one of them the change is
applied twice. In another the caller withdrew one application and the other remains.

  $ tree 'show(Permitted, fn () -> enrol("k", "p", 1))'
  submit:k=0 | enrolled | applied=k
  submit:k=1 | refused | applied=
  submit:k=2,submit:k=0 | enrolled | applied=k
  submit:k=2,submit:k=1 | refused | applied=
  submit:k=2,submit:k=2 | gave up | applied=
  submit:k=2,submit:k=3 | withdrawn | applied=
  submit:k=3,submit-duplicate:k=0 | enrolled | applied=k,k
  submit:k=3,submit-duplicate:k=1 | refused | applied=k
  submit:k=3,submit-duplicate:k=2 | withdrawn | applied=
  submit:k=3,submit-duplicate:k=3 | withdrawn | applied=k

A test that states "applied at most once" fails under that model.

  $ cat > strict.jac <<'EOF'
  > once-only : Test
  > once-only = Case("no key is applied twice", fn () ->
  >   check.true(list.all?(explore.all(fn () -> commit-world(Permitted, fn () -> enrol("k", "p", 1))), fn (run) -> match run { | (Run(value, book), path) -> lt(applications(book, "k"), 2) }), "at most one application"))
  > EOF
  $ cat model.jac clients.jac strict.jac > strict-suite.jac
  $ jacquard test --no-cache strict-suite.jac
  FAIL once-only/no key is applied twice (10 executions explored, complete)
    - at most one application
  0 passed, 1 failed, 0 skipped, 0 refused
  [1]

Retry exhaustion: with no retries left the caller gives up after one timeout. The number of
executions for 0, 1, 2 and 3 retries:

  $ tree 'println(text.join-list(list.map([0, 1, 2, 3], fn (n) -> text.from-int(list.length(explore.all(fn () -> commit-world(Deduplicated, fn () -> enrol("k", "p", n)))))), " "))'
  4 8 13 19
  ()
