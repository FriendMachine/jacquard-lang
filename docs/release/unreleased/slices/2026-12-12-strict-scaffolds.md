# `jacquard test --strict` does not credit unfinished scaffolds

- The prelude gains `scaffold.todo-outcomes`, `scaffold.todo-property` and
  `scaffold.todo-argument`. `jacquard test --scaffold` writes them where it used to write a bare
  `[]`, `True` and default arguments, so a generated scaffold still loads and runs unchanged.
- A test whose definition reaches one of these markers is unfinished. An ordinary run adds a note
  naming the markers; `jacquard test --strict` reports the test `UNFINISHED` and exits 1.
- `--strict` also reports as unfinished a test that made no checks, an exploration that completed
  no execution (each exploration counted on its own), and a run in which no test was discovered
  or every test was skipped or refused.
- A `Prop` none of whose cases makes a check is now reported `WARN ... made no checks`, like a
  `Case`, instead of `PASS`. The Warp cache tag moves to `warp-v8`, so results cached by earlier
  builds are not reused.
- Detection walks stored definitions by identity: it does not read labels or comments, does not
  depend on which paths ran, survives reformatting, and treats cached results like fresh ones.
- The prelude identity changes (three new names), so project pins that include it are refreshed.

- A test that yields no case (an empty `Group`) is now reported `WARN <test>: made no checks`;
  before, it printed nothing.

See `docs/warp-testing.md`, "Unfinished scaffolds and `--strict`".
