-- topic: state
-- summary: a handler that keeps state between operations, and the prelude's state.run
-- names: state state.run state.eval get put
-- run: jacquard test state.jac
multi effect Counter where {
  tick : () -> Int
}

-- The code under test asks for two numbers.
two-labels() = {
  let a = tick()
  let b = tick()
  [a, b]
}

-- A handler with state: every clause returns a function of the current
-- count, and the handled body is applied to the starting count. `tick`
-- answers with the count and continues with the count plus one. The effect
-- is `multi` because each clause's function captures the continuation `k`
-- (a `once` continuation may not be captured: E0817).
counting(body, start) = {
  let run =
    handle body() {
      | return v -> fn (count) -> (v, count)
      | tick() resume k -> fn (count) -> k(count)(int.add(count, 1))
    }
  run(start)
}

counts-up : Test
counts-up =
  Case("tick counts up from the start", fn () ->
    match counting(two-labels, 7) {
      | (labels, next) -> {
          check.eq(labels, [7, 8], eq.for-list(int.eq), show.for-list(int.show), "labels")
          check.eq(next, 9, int.eq, int.show, "count after the run")
        }
    })

-- The prelude's State effect does the same threading for you. Its
-- operations are the bare names `get` and `put`; state.run returns
-- (result, final state) and state.eval returns only the result.
bump() = {
  let n = get()
  put(int.add(n, 1))
  n
}

prelude-state : Test
prelude-state =
  Case("state.run threads the state", fn () ->
    match state.run(fn () -> [bump(), bump()], 7) {
      | (labels, next) -> {
          check.eq(labels, [7, 8], eq.for-list(int.eq), show.for-list(int.show), "labels")
          check.eq(next, 9, int.eq, int.show, "final state")
        }
    })
