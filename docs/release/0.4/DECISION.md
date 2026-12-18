# Core 0.4 promotion criteria

Test count: `1335`

Cram count: `111`

RC1 passed release evidence but stopped before publication when Homebrew
failed while installing auxiliary tools on the Intel Mac runner. RC2
fixed that build with a checksum-pinned opam binary. Its downloaded Linux
executable required glibc 2.42, above the documented 2.38 minimum.

RC3 builds on Ubuntu 24.04 and checks the glibc symbol versions in the
packaged executable before upload. It requires fresh release branch evidence
on the exact candidate. Promote that commit after verifying the archives,
installed CLI and examples. Wait for the final binary workflow and recheck
the public install before switching the website. If the source changes,
repeat evidence for the new commit. The Git tags and CI artifacts record
which promotions actually occurred.
