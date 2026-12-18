# Core 0.4 promotion criteria

Test count: `1335`

Cram count: `111`

RC1 requires the release branch push evidence to succeed on the exact
candidate. Promote that same commit after verifying the candidate archives,
installed CLI and examples. Wait for the final binary workflow and recheck
the public install before switching the website. If the source changes,
repeat evidence for the new commit. The Git tags and CI artifacts record
which promotions actually occurred.
