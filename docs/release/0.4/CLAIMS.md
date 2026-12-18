# Claims and evidence

| Claim | Reproduction | Boundary |
| --- | --- | --- |
| Compare versions under modeled choices | `test/cli/review-branches.t`, `test/test_branch_review.ml` | A comparison can be inconclusive. Agreement depends on the policy, model and inputs. |
| Replay a witness and save a test | `test/cli/branch-replay.t`, `test/cli/walkthrough.t` | One execution. Arguments are checked when visible in full. Final host state is outside the test. |
| Refuse partial or abandoned verification | `test/cli/test-strict.t`, `test/cli/test-report.t` | Strict checks cannot evaluate assertion quality. |
| Preserve published identities and evidence | `scripts/release/check-frozen-releases.sh`, corpus goldens | Project identities and prelude contents can change at upgrade. |

The [0.3 claims](../0.3/CLAIMS.md) document the previous release.
See [limits](LIMITS.md) for scope and [upgrade notes](UPGRADE.md) for changed behavior.
