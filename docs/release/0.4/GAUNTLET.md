# Adversarial coverage

The [reproduction script](../../../scripts/release/reproduce-0.4.sh) names
the CLI gauntlet and demo set. Release evidence also exercises malformed
historical manifests, deep parser inputs, native memory and leak checks,
interpreter differentials, seeded fuzzing and the 50,000-case forwarding
grid. These finite inputs cannot establish general soundness.

The new transcripts include conflicting sites, hidden arguments, mixed
pass and refusal, abandoned and externally resumed explorations, and
a call change with an unchanged result. See [claims](CLAIMS.md).
