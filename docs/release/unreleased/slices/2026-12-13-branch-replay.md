# Replay a branch-review witness and export it as a regression

- `jacquard review branches ... --replay REPORT --case N --witness OLD:NEW` reruns one witness
  of a saved `--report`: in each version, the one execution that makes the recorded choices in
  the recorded order. The files, names, scope and policy must make the recorded request (E1018
  names the differing line); budgets come from the report. Exit 0 when both traces and the
  verdict are reproduced, 1 when not (the first differing step or trace line is named), 3 when
  refused.
- Adding `--expect old|new -o FILE` writes a self-contained Warp `Case` that makes that side's
  recorded choices and pins the value that side returned. The side is always the reviewer's
  choice. Run on changed code, the Case fails with the first step at which the run leaves the
  recorded choices. Refusals are E1019 and write nothing.
- `demos/worlds/replay/along.jac` replays one failing path of an exploring test by hand; see
  "Replaying one failing path" in `docs/warp-testing.md`.
- `docs/behavior-review.md` §10.1 describes both. `review replay` and `review export` are
  unchanged.
