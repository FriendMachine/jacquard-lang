# Replaying one path through a model

`along.jac` turns a model that chooses with `explore.branch` into the same model answering
each choice with a recorded outcome. Use it to rerun one failing path of an exploring test, and
nothing else, as often as you like.

An exploring check that fails names its path:

```
FAIL bad/the hasty caller looks up before paying again (5 executions explored, complete)
  - lookup before paying again: on path [pay:k=2,pay:k=0]: ...
```

Each label is `site=index`. Write the path as a list and replay it under the same model:

```
replayed = Case("hasty, replayed down the failing path", fn () ->
  trace.check(
    on-path(explore.traced(along([("pay:k", 2), ("pay:k", 0)], fn (b) -> service(b)),
                           fn () -> hasty("k", 5))),
    "lookup before paying again", checked))
```

Run it with `jacquard test` together with your own sources and `along.jac`. It makes those two
choices in that order, runs the caller once, and asks the same property of that one run. It
needs no network, no report and no seed.

What it does when the code or the model has changed:

- The k-th choice the run meets must be the k-th recorded one. If the run meets another choice,
  meets one the record does not have, ends early, or the choice no longer offers that outcome,
  the replay stops at that step and `on-path` fails with the step and the reason; it hands
  on no run, so a property is never judged on a path other than the recorded one.
- A run that fails before the world returns gives no result, so the replay cannot tell
  whether it made every recorded choice: `on-path` fails with that reason and hands on no run.
  To study such a run, read what `explore.traced(along(path, world), body)` returns directly.
- A path names an outcome by its position in the model's list. A model that reorders its
  outcomes is followed by position; the Case that `review branches --replay` exports also
  pins each outcome's value.
- A corrected caller usually asks the model different questions, so it leaves the buggy
  path: that is the replay telling you the counterexample no longer applies. The lasting
  regression for a failed property is the exploring test itself, which asks the property of
  every path. Keep the replay for as long as you are working on that one failure.

The choices are answered by `along`, so the replayed run lists no choices of its own
(`trace.path` is empty); the path is the list you passed. A choice the caller makes itself,
outside the model, is answered by `along` as well and so appears in the replayed trace as an
`explore.branch` event, which the explored run did not have: a property that names
`explore.branch` can answer differently there.

`jacquard review branches --replay ... --expect SIDE -o FILE` writes a self-contained Case of
the same kind for a witness of a branch review (docs/behavior-review.md).
