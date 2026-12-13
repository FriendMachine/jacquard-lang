# Replay and export from a saved behavior review report

- `jacquard review replay REPORT --case N` reruns one case of a saved report under both
  versions. The report is read strictly, and the files, names and policy given must make the
  report's request line for line, or the replay is refused (E1018) naming the line. The budget
  and sampling mode are read from the report. Exit 0 means both versions ran as the report
  records; for a witness, both observed runs equal the report's bytes.
- `jacquard review export REPORT --case N -o FILE` writes a hermetic Warp `Case` that pins the
  case to the new version's result, with the old result in a comment. Cases that were not
  reproduced, did not run to a result, differ only in observed operations, or whose result the
  policy hides are refused (E1019).
- `Behavior_review` exposes the strict report reader and the request comparison for reuse.

See `docs/behavior-review.md` §8.
