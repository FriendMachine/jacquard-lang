# Review output sized for review

Measured on the 144 change packets of the ReviewBench v1 corpus, the three review commands
(`check --print-sigs` as a before/after diff, `diff`, `check --manifest`) printed a mean of
16,596 characters per packet on the previous build, most of it the same lint warnings repeated
by each command, and about 2,800 with this change and `--quiet-lint` (about 2,600 with
`diff --compact` as well; largest packet 143,285 before, about 13,400 after).

- `jacquard diff FILE_A FILE_B` counts each file's surface lint warnings on one line of standard
  error instead of printing them; `--lint` prints them.
- A changed term whose inferred signature differs has an `inferred` line showing it before and
  after, so an effect an unannotated term gains through a callee is visible in the diff itself.
  When the two signatures print alike and name different effects, the line shows the effects'
  identities.
- `jacquard diff FILE_A FILE_B --compact` does not list a term that differs only in the identity
  of definitions it references, when each of those is the two files' own definition of one name
  and kind, with no second name for the same body, and the term's inferred signature is the
  same on both sides (effects compared by identity): a closing `re-hashed` line counts and
  names such terms. The default lists every changed definition. When either file does not
  check, nothing is collapsed and standard error says which file.
- `jacquard check --quiet-lint` counts lint warnings on one line of standard error; errors,
  signatures and the manifest verdict are printed as before.
- With `--diagnostic-format json-v1`, neither command prints a count line: the warnings are
  printed as diagnostics.
- Store/store comparison is unchanged. `--paths` lists every changed definition as before; for
  two source files it also counts the lint warnings.

Transcript: `test/cli/diff-compact.t`. See `docs/surface-syntax.md` and
`docs/effect-review.md`.
