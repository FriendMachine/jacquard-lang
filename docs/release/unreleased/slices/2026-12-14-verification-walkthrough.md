# An executable end-to-end verification walkthrough

- `docs/skill/walkthrough.md` follows one small program, a thermostat control step, through the
  whole verification workflow: a generated test scaffold (`jacquard test --scaffold`, and
  `--strict` reporting it unfinished), a real argument and property with the hidden outcomes
  modeled by `explore.branch`, a property over the execution trace (`explore.traced`,
  `trace.each-followed`), the failing execution it finds, a review of the fix against the old
  version with the intended difference declared as an exception (`jacquard review branches`),
  an exported regression (`--replay ... -o regression.jac`), and what a capped exploration and
  a capped review report. It ends with the limits of the model.
- The commands of the page are run by the test suite, from an empty directory, in
  `test/cli/walkthrough.t`.
- `jacquard lookup --example trace` prints the finished trace test as one file; like the other
  example topics it is run by `test/cli/lookup.t`.
- The core guide's topic list and its Warp entry point link to the page; the command reference
  and `docs/README.md` mention it, and `docs/skill/INDEX` lists it.
