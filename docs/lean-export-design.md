# Jacquard → Lean 4 Export Design (Tiers 1–3)

## 1. Purpose & Motivation

Jacquard is a small effect-typed language designed for running, reviewing, and simulating programs written by agents and reviewed by humans. Lean 4 is a dependently typed proof assistant with exact mathematical arithmetic (`Int`, `Rat`, `Real`) and theorem proving.

Using Jacquard as an **authoring and fast-falsification layer** in front of Lean 4 unlocks a two-stage assurance workflow—especially well suited to financial and prediction-market contract formalization (e.g., comparing Kalshi vs. Polymarket GPU contract terms):

1. **Author & review in Jacquard:** Agents write compact, effect-disciplined contract specs (`(State) ->{oracle, clock} Payout`). Effect rows make external dependencies auditable on line 1, and `HASH_V0` gives each canonical contract a content-addressed identity independent of formatting or renames.
2. **Falsify cheaply with Warp:** Before spending effort proving cross-platform equivalence or dominance in Lean, run the exact same Jacquard contract under Warp's exhaustive finite-world exploration to surface divergence/basis worlds (timezone cutoffs, oracle outages, void vs. 50/50 split rules).
3. **Export to Lean 4 and prove universally:** Export the checked, canonical Jacquard definitions to clean, idiomatic Lean 4—tagged with their `HASH_V0` identities—to prove universal properties (no-arbitrage dominance, exact basis characterization, rational/continuous pricing bounds).

---

## 2. Architecture Overview

The exporter consumes **checked, resolved Kernel declarations** from `Store.t` + `Check.ctx` (so both `.jac` surface syntax and `.jqd` bootstrap syntax are supported identically).

```
  .jac / .jqd source
        │
        ▼
  Surface / Reader → Resolve → Check (Store.t + Check.ctx)
                                     │
                                     ▼
                         Dependency closure & SCC sort
                                     │
                                     ▼
                         Fragment eligibility check
                      (refuse unsupported forms cleanly)
                                     │
                                     ▼
                         Lean 4 Emitter (Lean_export)
                                     │
                                     ▼
               Standalone .lean module (prelude + defs + hashes)
                                     │
                                     ▼
                     lean / lake build + user theorems
```

Key design principles:
- **Syntactic/semantic fragment gating:** Just as the native C backend (`src/native/compile.ml`) refuses unsupported forms with explicit diagnostics, the Lean exporter rejects out-of-fragment constructs with actionable errors rather than emitting unsound or unprovable Lean.
- **Idiomatic Lean output:** Generated Lean must be pleasant to state and prove theorems over—plain `inductive`, `structure`, `def`, `match`, and `Int`/`Rat`, avoiding CPS/bitvector soup in Tier 1.
- **Traceable identity:** Every emitted Lean declaration records its canonical Jacquard `HASH_V0` in a doc comment so Lean proofs can be pinned and cached against exact contract versions.

---

## 3. Tiered Roadmap

### Tier 1: Contract-Fragment Exporter (Pure + Reader Effects + Finite `dist`)

**Target scope:** Total pure functions, algebraic data types, reader/query effects, and finite discrete probability (`dist`). This is the sweet spot for contract terms, payout schedules, and cross-platform comparison.

**Estimated size:** ~600–1,000 LOC OCaml + ~150 LOC embedded Lean 4 prelude.

#### Supported Kernel Forms
| Jacquard Form | Lean 4 Lowering | Notes |
|---|---|---|
| `DefType(name, vars, cons)` | `inductive Name (a : Type) ... where \| con : ...` | 1-to-1; field labels emitted as doc comments/names |
| `DefTerm(group)` | `def` (single) or `mutual ... end` (SCC) | Explicit polymorphic `{a : Type}` + checked types |
| `DefEffect(name, vars, ops)` | `structure NameEff` of handler functions | Allowed for reader/query effects + `dist` |
| `Lit(Int n)` | `Int` literal | Mathematical `Int` semantics (see §4) |
| `Lit(Real r)` | `JReal` (exact `Rat` in Tier 1) | Exact rational semantics (see §4) |
| `Lit(Text s)` | `String` literal | Escaped UTF-8 string |
| `Var` / `Ref` | Sanitized Lean identifier | Deterministic collision-free mapping |
| `Lam(params, body)` | `fun p1 p2 => body` | Uncurried or curried matching `App` |
| `App(fn, args)` | `fn arg1 arg2` | Builtin dispatch for `int.*`, `real.*`, `dist` ops |
| `Let(false, pat, v, b)` | `let pat := v; b` | Destructuring `let` supported in Lean 4 |
| `Let(true, ...)` | Local recursive helper / refused if non-structural | Top-level `DefTerm` preferred for recursion |
| `Match(scrut, arms)` | `match scrut with \| p => e` | Exhaustive by Jacquard's checker |
| `Tuple(items)` | `()` / `(a, b, ...)` | Right-nested Lean `Prod` |
| `Ann(e, ty)` | `(e : Ty)` | Preserved where helpful |
| `Handle` (limited) | Direct handler record application or `dist` interpreter | Arbitrary `multi` handlers refused in Tier 1 |

#### Refused in Tier 1 (with explicit diagnostics)
- `Quote`, `Unquote`, dynamic `Eval`, `code.*` reflection builtins.
- `Async`, `Task`, `Channel`, structured concurrency, host I/O (`net`, `fs`, `console`, `rand`).
- Arbitrary `multi` continuation handlers (other than the built-in `dist` effect).
- `debug.inspect`, `secret` primitives.
- Unchecked non-terminating general recursion (Lean's termination checker acts as the final gate; Tier 1 does not silently emit `partial def`).

#### Effect Lowering in Tier 1
1. **Pure functions (`row = ∅`):** Lower directly to plain Lean functions `A → B`.
2. **Reader/query effects (e.g., `effect oracle { price : () -> real }`, `effect clock { now : () -> int }`):**
   - Each `DefEffect E` lowers to a Lean `structure E_Eff` whose fields are the effect operations (`price : Unit → JReal`, `now : Unit → Int`).
   - Any function whose checked effect row includes `E` receives an explicit `(eff_E : E_Eff)` parameter, threaded automatically to callees whose rows include `E`.
   - Performing `E.op(args)` lowers directly to `eff_E.op args`.
   - Handling `E` with a tail-resumptive handler (where every clause ends in `resume(expr)`) lowers directly to constructing an `E_Eff` record and passing it to the body!
3. **Finite discrete probability (`dist`):**
   - `distribution α` lowers to an inductive type (`bernoulli`, `categorical`, `uniformInt`).
   - Any function whose effect row includes `dist` returns `JDist α := List (JReal × α)` (exact rational weight + outcome).
   - `dist.sample d` binds over `JDist.support d`; `dist.observe d x` multiplies the path weight by `JDist.pmf d x`.
   - Exact inference (`enum`) lowers to normalizing/aggregating `JDist α` in Lean, enabling `#eval` and exact rational proofs over payout expectations and probabilities.

---

### Tier 2: General Effect Handlers & Partial Recursion

**Target scope:** Full algebraic effect handlers (including arbitrary `Once` abort/state handlers and user-defined `Multi` branching handlers) plus general recursion.

**Estimated size:** ~2,000–3,500 LOC OCaml + ~500 LOC Lean effect library.

**Key additions over Tier 1:**
- **Free monad / indexed effect tree (`Eff ρ α`):**
  - Operations construct `Eff.op (e : Op) (k : Ret e → Eff ρ α)`.
  - `Handle` lowers to structural catamorphism over `Eff`.
  - Enables user-defined `multi` search/backtracking handlers and aborting `once` handlers (e.g., `fail`/`exception`, `state`).
- **General recursion:**
  - Opt-in `--allow-partial` flag emitting `partial def` (executable, not provable), or `--fuel` mode emitting `Nat`-indexed step functions `f (fuel : Nat) : Option α` (provable via fuel-monotonicity lemmas).
- **Trade-off:** Generated Lean is significantly heavier to prove theorems about than Tier 1's direct-style output. Tier 2 should remain opt-in per-function so pure/reader/dist code stays in Tier 1's clean direct style.

---

### Tier 3: Formally Verified Translation (Semantic Equivalence)

**Target scope:** Machine-checked guarantee that the Lean embedding agrees with Jacquard's operational semantics.

**Estimated size:** Multi-month research effort.

**Key components:**
- Formalize Jacquard's 27-form kernel big-step/small-step operational semantics (`eval.ml`) in Lean 4.
- Either:
  1. **Verified compiler:** Prove a simulation theorem `eval_jac e v → denote_lean (compile e) = v` for the Tier 1/2 fragment, or
  2. **Translation validation:** Emit per-program proof obligations/certificates checked by Lean alongside the exported definitions, including explicit overflow-freedom obligations bridging 63-bit wrapping `int` to mathematical `Int`.

---

## 4. Numeric & Semantic Boundaries (Honest Contract)

Tier 1 intentionally chooses **mathematical semantics** over hardware bit-exactness:

| Jacquard Type | Jacquard Runtime | Tier 1 Lean Target | Semantic Boundary |
|---|---|---|---|
| `int` | 63-bit wrapping signed integer | `Int` (unbounded) | Exact when no 63-bit overflow occurs; overflow is not modeled |
| `real` | IEEE-754 binary64 `float` | `JReal` (exact rational `num / den` with `den > 0`) | Exact rational arithmetic for decimal literals & `dist` weights; avoids `Float` non-associativity in proofs |
| `text` | UTF-8 without normalization | `String` | Direct match |
| `bool` | `true` / `false` ADT | `Bool` (or exported `JBool`) | Direct match |

All exported `.lean` files include a header comment documenting this semantic boundary.

---

## 5. CLI & Verification Plan (Tier 1)

### CLI Interface
```bash
jac export-lean <file.jac|file.jqd> [-o <out.lean>] [--module <Name>] [--entry <name>]
```
- Parses, resolves, and type/effect-checks the input file through the standard pipeline.
- Computes the reachable dependency closure (starting from `--entry` or all user-defined declarations in the file).
- Validates Tier 1 eligibility and emits a self-contained `.lean` file (stdout by default, or `-o <path>`).

### Verification Strategy
1. **OCaml unit tests (`test/test_lean_export.ml`):**
   - Pure functions, ADTs, pattern matching, tuples, polymorphism, mutual recursion.
   - Reader effects + tail-resumptive handlers.
   - `dist` models (`bernoulli`, `categorical`, `uniform-int`, `sample`, `observe`).
   - Refusal diagnostics for unsupported constructs (`quote`, `async`, non-tail-resumptive `multi` handlers).
   - `HASH_V0` traceability and deterministic identifier sanitization.
2. **End-to-end Lean 4 typecheck & proof tests:**
   - Export real Jacquard programs (including a **Kalshi vs. Polymarket GPU contract** example with `oracle`/`clock` reader effects and a `dist` price model).
   - Compile and verify the generated `.lean` files with `lean` (v4.36.0), including `#eval` checks matching `jac run` and actual Lean `theorem` proofs of payout dominance and basis-world characterization.
3. **Standard repo gate:**
   - `dune build @all`, `dune runtest`, `dune fmt`, and clean `git diff --exit-code`.
