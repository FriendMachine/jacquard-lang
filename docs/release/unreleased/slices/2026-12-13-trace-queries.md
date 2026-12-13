# `trace.*`: properties over the traces of an exploration

- New prelude functions that ask questions of the traces `explore.traced` returns:
  `trace.at-most`, `trace.each-preceded`, `trace.each-followed`, `trace.separated`,
  `trace.per-key` (one request key at a time), `trace.both`, `trace.all`, and
  `trace.first-failure` / `trace.check` over every execution. Patterns are `OpCalled`,
  `OpCalledWith`, `OpAnswered` and `OpUnanswered`.
- An answer is `TraceHolds`, `TraceFails(why)` or `TraceUnclear(why)`. A question that reads a
  field a hide rule withheld, or a field that is not data, is unclear and does not pass.
- A failing check names the first failing execution's path, the reason and the trace, built
  from what the trace holds: a withheld argument stays `<withheld>`.
- Readers and renderers for one event or trace: `trace.operation`, `trace.argument`,
  `trace.response`, `trace.matches`, `trace.key-of`, `trace.show`, `trace.show-event`,
  `trace.path`, `trace.events`; `trace.count`, `trace.keys` and `trace.for-key`, which are
  `None` when a field they need is not observable; and `trace.certain` with `trace.unclear`,
  the events that certainly match and the events that cannot be told.
- Prelude identity changes (new bindings only).

See `docs/warp-testing.md`, "Asking questions of a trace", and `test/cli/trace-queries.t`.
