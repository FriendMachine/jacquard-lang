# Jacquard Core 0.4 evidence

Release base `60b0c4151ea60373b831294ec22a6c89065d3473`.
The source inventory at the cut, measured with `scripts/release/inventory.sh`, is

- Alcotest/QCheck cases: `1335`
- Cram transcript files: `111`

The [change log](SLICES.md) covers work since 0.3.0. The SHA-256
[manifest](MANIFEST.sha256) covers additions and modifications from the
release base except itself, including [removed paths](REMOVED.txt).
The 0.3 host kit's vectors are unchanged. Its Core version field is now 0.4.0.

See [reproduction](REPRO.md) for the four stages. Workflow artifacts record
the actual commit, command transcripts and outcomes. This inventory records
what the suite contains. The artifacts establish which stages completed.
The published archives include the executable, alias, prelude, demos,
native runtime and licensing files for each [supported target](LIMITS.md).
