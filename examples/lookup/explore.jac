-- topic: explore
-- summary: test a function on every outcome of an effect (explore.branch, explore.all)
-- names: explore explore.branch explore.all
-- run: jacquard test explore.jac
type Reply = | Granted | Denied | Timeout

multi effect Badge where {
  scan : (Text) -> Reply
}

-- The function under test: a timeout is retried once; a denial is final.
enter(person) =
  match scan(person) {
    | Granted -> True
    | Denied -> False
    | Timeout -> match scan(person) { | Granted -> True | _ -> False }
  }

-- A model of the reader: each scan may give any reply. The Text names the
-- choice; the list holds the outcomes to try. The effect must be `multi`,
-- because the continuation `k` is resumed once per outcome.
any-reply(body) =
  handle body() {
    | return v -> v
    | scan(_) resume k -> k(explore.branch("scan", [Granted, Denied, Timeout]))
  }

-- One (value, path) pair per execution. A path lists the choices made as
-- "site=index", counting outcomes from 0: ["scan=2", "scan=0"] is a timeout
-- followed by a grant.
runs() = explore.all(fn () -> any-reply(fn () -> enter("ada")))

-- The property: entry needs a granted scan, and there are two scans at most.
sound?((entered, path)) =
  bool.and(
    bool.or(bool.not(entered), list.contains?(path, "scan=0", text.eq)),
    int.lt?(list.length(path), 3))

enter-on-every-reply : Test
enter-on-every-reply =
  Case("enter on every reply", fn () ->
    check.true(list.all?(runs(), sound?), "granted scan, two scans at most"))

five-executions : Test
five-executions =
  Case("the model has five executions", fn () ->
    check.eq(list.length(runs()), 5, int.eq, int.show, "executions"))
