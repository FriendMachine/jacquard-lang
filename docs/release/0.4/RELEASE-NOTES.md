# Jacquard Core 0.4.0

**What changed when the code changed?** Run two implementations against the
same modeled failures, inspect a counterexample and save it as a test.
The [thermostat walkthrough](https://github.com/FriendMachine/jacquard-lang/blob/f626a2f45e236a995e35026c26c9bfcde0a1f3f3/docs/skill/walkthrough.md)
starts with a heater left on after a sensor stops responding.

- Compare checked entries over declared inputs with `jac review run`. Use
  `jac review branches` for models with multiple possible outcomes.
- Inspect effects with `explore.traced` and trace queries. Replay a witness
  and choose which behavior to keep. When the complete call sequence is
  visible, branch regressions check ordered operation names and arguments
  even if both versions return the same value.
- Start a test with `jac test --scaffold`, use `--strict` to reject
  unfinished verification and save evidence with `--report FILE`.
- Look up prelude signatures and examples with `jac lookup`. Inspect
  recorded executions and explain changes to model inputs.
- A discarded resumption in an ordinary handler no longer crashes the
  checker. The checker also catches unhandled effects inside spawned tasks.

Review covers only the inputs, outcomes and bounds in the model. A passing
test cannot establish that the model or assertions are adequate. This
research prototype makes no claim about human review time or cost savings.

## Install

Download the archive and matching SHA-256 file for your platform below.
Linux x86-64 requires glibc 2.38 or newer. macOS arm64 and x86-64 are
also available. The installer checks the archive and tries the executable
before replacing an existing installation.

For the stable release, run

```sh
curl -fsSL https://raw.githubusercontent.com/FriendMachine/jacquard-lang/jacquard-core-0.4.0/scripts/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
jac --version
```

For a release candidate, use its tag in the URL and set
`JACQUARD_INSTALL_VERSION` to that same tag on the installer process.
Both candidate and final packages print `0.4.0`.

## Upgrade

Review and regenerate project pins and bundles. The Core version is part of
their context identity. Test reports use version 2, and older cached verdicts
are ignored. Keep host SDKs on their specified Core version. See
`docs/release/0.4/UPGRADE.md` and `docs/release/0.4/LIMITS.md` at this tag.
