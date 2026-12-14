# `jacquard lookup`: signatures and runnable examples from the CLI

`jacquard lookup` answers "what is this name and how do I call it" from the prelude, without
reading the guide or dumping the prelude:

- `jacquard lookup NAME` prints a term's checked signature, an operation with its effect and
  mode, a constructor, or the declaration of a type or an effect. A PascalCase type,
  constructor or effect name is accepted as written. A name bound as more than one kind prints
  each binding.
- `jacquard lookup PREFIX.` lists the terms and operations under a prefix with their
  signatures (at most 40, then a count). A word that is not itself a name is read as a prefix.
- An unknown name exits 1 and prints the nearest names with their signatures: the names the
  unknown-name diagnostic (E0301) would offer, and the bare last part of a dotted name
  (`state.get` finds the operation `get`).
- `jacquard lookup --example` lists example topics; `jacquard lookup --example TOPIC` prints a
  complete file to save and run. The first topics are `explore` (test a function on every
  outcome of an effect) and `state` (a handler that keeps state, and `state.run`). The examples
  are the files under `examples/lookup/`, embedded in the binary at build time, and each one is
  run by the test suite. A name an example shows in use points at it.

The command reads only the prelude (`--prelude`, `$JACQUARD_PRELUDE` or `./prelude`); for the
signatures of your own file use `jacquard check FILE --print-sigs`.

Transcript: `test/cli/lookup.t`.
