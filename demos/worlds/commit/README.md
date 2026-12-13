# A commit whose reply can be lost

`model.jac` is a small stateful model of one situation that many programs meet: you ask a
remote service to apply a change, and the reply may never arrive. It is an example to copy
and adapt, not part of the standard library. Nothing in it names a payment, an order or any
other business rule.

```sh
sh demos/worlds/commit/run.sh
```

## What the caller sees

| operation | result |
|---|---|
| `submit(key, payload)` | `Accepted`, `Rejected`, or `TimedOut`. A timeout does not say whether the change was applied |
| `status(key)` | `Applied` or `NotApplied` |
| `undo(key)` | `Undone`, or `NothingToUndo` when the key has no applied change |

Run a caller in every world the model allows:

```jacquard
explore.all(fn () -> commit-world(Deduplicated, fn () -> place("k", "p")))
```

Each execution's result is `Run(value, ledger)`, paired by `explore.all` with its path: the
caller's value and what the service holds at the end. `applications(ledger, key)`, `applied?(ledger, key)` and `keys(ledger)` read the ledger.

## What the model chooses

Each `submit` makes one choice. Its site names the key and what the service knows about it, so
a site offers the same outcomes wherever it appears, in any caller, and its occurrence number
counts the attempts made in that state:

| site | when | outcomes |
|---|---|---|
| `submit:<key>` | the key is new, or every earlier attempt was lost before it applied | all four |
| `submit-applied:<key>` | applied and not closed, under `Deduplicated` | `Done`, `LostAfter` |
| `submit-duplicate:<key>` | applied and not closed, under `Permitted` | all four |
| `submit-closed:<key>` | refused or withdrawn, whether or not an application remains | `Refused`, `LostBefore` |

That is what lets two versions of a caller be compared under this model: a choice they both
reach has the same name and the same outcomes in both.

| hidden outcome | caller sees | change applied |
|---|---|---|
| `Done` | `Accepted` | yes |
| `Refused` | `Rejected` | no |
| `LostBefore` | `TimedOut` | no |
| `LostAfter` | `TimedOut` | yes |

`commit-world(duplicates, body)` takes one setting:

- `Deduplicated`: the service recognises a key whose change is applied. A later `submit` with
  that key is confirmed (`Done`) or its reply is lost (`LostAfter`), and nothing is applied
  again. (Once the change is withdrawn the key is closed, as below.)
- `Permitted`: the service does not recognise the key, and a later `submit` can apply the
  change a second time. Use it to show that a caller relies on de-duplication.

## Assumptions

- A key that was refused, or whose change was withdrawn, is closed: every later `submit` with
  it is `Refused` or its reply is lost, and no later attempt applies it. (Under `Permitted` a
  key can be refused after an earlier attempt applied it; that earlier application stays.)
- `status` and `undo` always answer, and `status` tells the truth. Two reads with no call
  between them agree.
- `undo` withdraws the most recent application of the key and closes the key. `undo` of a key
  with no applied change answers `NothingToUndo` and changes nothing: an open key stays open (a
  later `submit` can still apply it) and a closed key stays closed. Under
  `Permitted`, a change applied twice is still applied once after one `undo`.
- Keys are independent. The payload is stored and never inspected.
- One caller at a time: the model has no concurrent callers and no time. A timeout is an
  outcome, not a duration.

## What the model cannot do

- Report `Accepted` for an attempt that applied nothing new and whose key is not applied, or
  apply anything in an attempt it reports as `Rejected`. Under `Deduplicated`, a key that was
  ever rejected is not applied.
- Apply a change the caller did not submit, or apply it under another key.
- Lose an applied change by itself: only `undo` removes one.
- Under `Deduplicated`, apply one key twice.
- Share state between explored executions: each starts from an empty ledger.

If your service can do one of these, change the model; a test that passes under this one says
nothing about it.

## Two callers

`clients.jac` has two callers that share only the model:

- `place(key, payload)` submits once and, on a timeout, asks `status`.
- `enrol(key, payload, left)` retries a timeout with the same key up to `left` more times and
  calls `undo` when it gives up.

`tests.jac` checks the model through them. Every expected list in it was enumerated by hand
from the tables above: both timeout outcomes, stable reads, separate ledgers per execution,
independent keys, a final rejection, retry exhaustion, compensation, and the one execution
that ends with a retried change applied twice under a service without de-duplication.

Sizes, counted as lines that are neither blank nor comments (`test/cli/commit-model.t` keeps
them current):

| file | lines |
|---|---|
| `model.jac` (the reusable part) | 54 |
| `clients.jac` (two callers) | 14 |
| `tests.jac` | 77 |
