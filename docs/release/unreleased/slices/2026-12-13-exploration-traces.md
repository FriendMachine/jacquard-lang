# `explore.traced` records what each explored execution asked its model

- New prelude functions `explore.traced(world, body)` and
  `explore.traced-up-to(limit, hidden, world, body)`. They explore like `explore.all` and return
  one `ExploredRun(ended, result, choices, trace)` per execution: how it ended (`RunReturned(value)`,
  `RunStopped`, `RunFailed(code)`, `RunExcluded`), what the world itself returned (where a model
  that threads state leaves its final state), its choices with their occurrence numbers, and
  the operations of the call under test that the model answered, in order, with the response
  each got.
- A runtime failure ends only the execution it happens in. A value that is not data is recorded
  as a marker; `HideArgument` and `HideResponse` keep a named field out of the result.
- Stopping at a limit (executions, 1,000 calls in one execution, 128 MiB of recorded data, weighed at 64 bytes per value node plus text and constructor names) is
  E0905, as for `explore.all`.
- New check E0839: the world of a traced exploration must handle the body's effects itself.
- New library module `Branch_trace`: the same exploration for tools, with capped trees that keep
  their finished executions, a pluggable chooser, and a deterministic `exploration-trace-v1`
  serialization under an observation policy.
- `explore.all`, `explore.up-to`, `explore.branch`, their path labels and every existing
  identity are unchanged. Prelude identity changes (new bindings only).

See `docs/warp-testing.md`, "Traces: what the model was asked", and
`test/cli/exploration-traces.t`.
