# Example: a reusable model of a commit whose reply can be lost

- New example `demos/worlds/commit/`: `model.jac` models `submit`, `status` and `undo` for a
  remote change that can be accepted, rejected, or time out before or after it is applied, with
  idempotency keys and a setting for services that do not de-duplicate.
- State is local to each explored execution. The README lists the model's assumptions and what
  it cannot do.
- Two unrelated callers (`clients.jac`) use the same model; `tests.jac` checks it against
  hand-enumerated trees, including the execution that ends with a retried change applied twice.
- Example only: no prelude or CLI change.

Evidence: `test/cli/commit-model.t`.
