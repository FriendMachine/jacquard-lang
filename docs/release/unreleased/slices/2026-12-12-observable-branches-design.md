`docs/designs/observable-branches.md` (DES.7) specifies how two versions are compared
under one stateful, branching world model: an opt-in observation boundary at the
model, conditions named by choice identity `(site, occurrence)` instead of path
position, pairing by compatibility with an exact covered share, verdicts for agreeing,
differing, allowed, unmatched, excluded, failed and inconclusive pairs, limits and
capped trees, witness order and replay inputs. It changes no behavior.
Evidence: `test/cli/observable-branches.t` runs the design's six fixtures with what
ships (tree sizes, choice paths, values and operation traces) and shows that
`review run --wrap` reports agreement for a version that pays twice. Left for later:
the tracing, comparison, command and replay work the design lists in its last section.
