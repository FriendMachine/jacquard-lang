# Reproduce Core 0.4

Use a clean checkout of the candidate commit with full history, tags, the
OCaml 5.1.1 switch, Clang and GCC. From the repository root run

```sh
eval "$(opam env)"
JACQUARD_RELEASE_REF=HEAD scripts/release/reproduce-0.4.sh
```

The script records the exact commit and logs in `.scratch/release/0.4/`.
CI divides this work into `core`, `gm12b`, `native-clang` and `native-gcc`.
Each stage verifies the historical publications and the manifest. The core
stage runs the tests, documentation, parser depth, packaging and demos.
See [the release procedure](../../ci-cd.md#release-procedure) before tagging.
Only a successful release branch push run at this commit and base can be
reused. Use the installer from the tag, explicitly setting
`JACQUARD_INSTALL_VERSION=jacquard-core-0.4.0-rc3` for RC3, and run the
walkthrough and site examples against the installed package.
