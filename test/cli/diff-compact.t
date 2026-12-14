`jacquard diff` of two source files is sized for review (DX.6): the inputs' surface lint
warnings are counted, and a definition whose inferred signature changed says so. With
`--compact`, a term that differs only because something it references changed identity is
counted on one line. The default lists every changed definition.

  $ export JACQUARD_PRELUDE=../../prelude

  $ cat > before.jac <<'EOF'
  > type Work = | Job | Other
  > leaf(n) = int.add(n, 1)
  > mid(n) = leaf(n)
  > top(n) = mid(n)
  > other(job) = match job { | (job, n) -> n }
  > EOF

A rename is a rename: nothing else is reported.

  $ sed 's/^other/another/' before.jac > renamed.jac
  $ jacquard diff before.jac renamed.jac
  renamed  other -> another
  before.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check before.jac` prints every warning)
  renamed.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check renamed.jac` prints every warning)

A change to one body. `mid` and `top` are the same text and have the same inferred signature;
only the identity of what they reference changed, and that change is itself in the report (`leaf`
is listed, `mid` is counted), so `--compact` counts them on one line. The default lists them
in full.

  $ sed 's/int.add(n, 1)/int.add(n, 2)/' before.jac > body.jac
  $ jacquard diff before.jac body.jac --compact
  changed  leaf
    body       1  ->  2
    dependents: mid
  re-hashed  2 definitions differ only in the identity of a definition referenced, with the same inferred signature: mid, top
  before.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check before.jac` prints every warning)
  body.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check body.jac` prints every warning)
  $ jacquard diff before.jac body.jac
  changed  leaf
    body       1  ->  2
    dependents: mid
  changed  mid
    body       leaf#712ee0b8367e  ->  leaf#6c0e7ca4150e
    dependents: top
  changed  top
    body       mid#2c229d51d74a  ->  mid#d3c313c853f1
  before.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check before.jac` prints every warning)
  body.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check body.jac` prints every warning)

A change that widens authority. `leaf` now prints; `mid` and `top` are again the same text, but
each one's inferred signature gained the effect, so `--compact` collapses none of them: here each
definition whose authority changed is listed with its signature before and after.

  $ cat > widened.jac <<'EOF'
  > type Work = | Job | Other
  > leaf(n) = {
  >   print("leaf")
  >   int.add(n, 1)
  > }
  > mid(n) = leaf(n)
  > top(n) = mid(n)
  > other(job) = match job { | (job, n) -> n }
  > EOF
  $ jacquard diff before.jac widened.jac --compact
  changed  leaf
    inferred   (Int) ->{} Int  ->  (Int) ->{Console} Int
    body
      - add(n, 1)
      + {
          `op:print`("leaf")
          add(n, 1)
        }
    dependents: mid
  changed  mid
    inferred   (Int) ->{} Int  ->  (Int) ->{Console} Int
    body       leaf#712ee0b8367e  ->  leaf#ebb9c26a0304
    dependents: top
  changed  top
    inferred   (Int) ->{} Int  ->  (Int) ->{Console} Int
    body       mid#2c229d51d74a  ->  mid#de5491f3dc5c
  before.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check before.jac` prints every warning)
  widened.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check widened.jac` prints every warning)

`--lint` prints the inputs' surface lint warnings in place of the count.

  $ jacquard diff before.jac body.jac --lint
  before.jac:5:29-32: warning[W1201]: Lowercase pattern binds instead of matching a constructor
    Cause: Binding pattern `job` binds a new name; it does not match the in-scope constructor `Job`, which differs only in case.
    Next step: Write `Job` to match the constructor, or rename the binding if it is meant to bind.
    Contrast: mistaken: `job` matches the constructor `Job`; intended: A lowercase pattern always binds a new name
  body.jac:5:29-32: warning[W1201]: Lowercase pattern binds instead of matching a constructor
    Cause: Binding pattern `job` binds a new name; it does not match the in-scope constructor `Job`, which differs only in case.
    Next step: Write `Job` to match the constructor, or rename the binding if it is meant to bind.
    Contrast: mistaken: `job` matches the constructor `Job`; intended: A lowercase pattern always binds a new name
  changed  leaf
    body       1  ->  2
    dependents: mid
  changed  mid
    body       leaf#712ee0b8367e  ->  leaf#6c0e7ca4150e
    dependents: top
  changed  top
    body       mid#2c229d51d74a  ->  mid#d3c313c853f1

The structural report is unchanged: it lists every definition and collapses nothing.

  $ jacquard diff before.jac body.jac --paths
  changed  leaf
    at leaf/defterm[0]/group[0]/binding[2]/lam[1]/app[2]/lit[0]:
      - 1
      + 2
    dependents: mid
  changed  mid
    at mid/defterm[0]/group[0]/binding[2]/lam[1]/app[0]/ref[0]:
      - #712ee0b8367e88fcfd9fd8796715564e2b0371f45885db1305a1363308dfb4c8
      + #6c0e7ca4150eeef2c2d38748494f268a0372851a6ff7ccc0cc16a7a01e78031d
    dependents: top
  changed  top
    at top/defterm[0]/group[0]/binding[2]/lam[1]/app[0]/ref[0]:
      - #2c229d51d74aea24f8499aa25b031d31e9d9b5e927f6eef929cb7d9ee55d9062
      + #d3c313c853f133208643447867539abea08627f14b300d62b02eb873b017bc54
  before.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check before.jac` prints every warning)
  body.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check body.jac` prints every warning)

`jacquard check --quiet-lint` counts the warnings the same way, so a signature listing or a
manifest refusal is not buried in them.

  $ jacquard check widened.jac --print-sigs --quiet-lint
  leaf : (Int) ->{Console} Int
  mid : (Int) ->{Console} Int
  top : (Int) ->{Console} Int
  other : forall a b. ((b, a)) ->{} a
  widened.jac: 2 lint warnings not shown (omit --quiet-lint to print them)
  $ cp widened.jac program.jac
  $ echo 'top(1)' >> program.jac
  $ jacquard check program.jac --manifest fs --quiet-lint
  error[E0814]: The program requires an effect that was not granted
    Cause: This program requires console [world/low] — talk to the process terminal, which is not granted (performed via `print`).
    Next step: grant it with --allow console, or handle the effect in the program
  program.jac: 2 lint warnings not shown (omit --quiet-lint to print them)
  [1]
  $ jacquard check program.jac --manifest fs
  program.jac:8:29-32: warning[W1201]: Lowercase pattern binds instead of matching a constructor
    Cause: Binding pattern `job` binds a new name; it does not match the in-scope constructor `Job`, which differs only in case.
    Next step: Write `Job` to match the constructor, or rename the binding if it is meant to bind.
    Contrast: mistaken: `job` matches the constructor `Job`; intended: A lowercase pattern always binds a new name
  program.jac:8:1-43: warning[W0302]: A public name is bound by more than one declaration.
    Cause: term `other` shares the store name `other` with constructor `Other` at program.jac:1:1-26; the language keeps the kinds apart, but a host that binds the program by name (such as jacquard-host) refuses it
    Next step: Rename one of the declarations.
  error[E0814]: The program requires an effect that was not granted
    Cause: This program requires console [world/low] — talk to the process terminal, which is not granted (performed via `print`).
    Next step: grant it with --allow console, or handle the effect in the program
  [1]

An effect that only shares a name. The old file declares its own `Net`; the new file uses the
prelude's. `g` and `h` are the same text and print the same signature, but the effect they
perform is another definition, so both are listed: `g` because what it references was removed,
not changed, and `h` with the two identities of the effect in its signature.

  $ cat > own-net.jac <<'EOF'
  > effect Net where { once fetch : (Request) -> Response
  >   once ping : () -> Int }
  > g(r) = fetch(r)
  > h(r) = g(r)
  > EOF
  $ cat > prelude-net.jac <<'EOF'
  > g(r) = fetch(r)
  > h(r) = g(r)
  > EOF
  $ jacquard diff own-net.jac prelude-net.jac --compact
  changed  g
    inferred   (Request) ->{Net#109269ed4307} Response  ->  (Request) ->{Net#be1aad7345c6} Response
    body       fetch#da74702801e9  ->  fetch#b75b2bfdb3ce
    dependents: h
  changed  h
    inferred   (Request) ->{Net#109269ed4307} Response  ->  (Request) ->{Net#be1aad7345c6} Response
    body       g#26e3a06619b7  ->  g#94e75bac1c80
  removed  fetch
  removed  net
  removed  ping

A file that does not check has no inferred signatures, so nothing is collapsed and a line of
standard error says why.

  $ cat > unchecked.jac <<'EOF'
  > type Work = | Job | Other
  > leaf(n) = int.add(n, 2)
  > mid(n) = leaf(n)
  > top(n) = mid(n)
  > other(job) = match job { | (job, n) -> n }
  > bad(n) = int.add(n, "one")
  > EOF
  $ jacquard diff before.jac unchecked.jac --compact
  added    bad
  changed  leaf
    body       1  ->  2
    dependents: mid
  changed  mid
    body       leaf#712ee0b8367e  ->  leaf#6c0e7ca4150e
    dependents: top
  changed  top
    body       mid#2c229d51d74a  ->  mid#d3c313c853f1
  before.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check before.jac` prints every warning)
  unchecked.jac: 1 surface lint warning not shown (--lint prints it; `jacquard check unchecked.jac` prints every warning)
  unchecked.jac: does not check (`jacquard check unchecked.jac` says why), so no inferred signature is compared and every changed definition is listed

`--quiet-lint` counts the warnings of a file with a syntax error too; the errors are printed.

  $ cat > damaged.jac <<'EOF'
  > type Work = | Job | Other
  > other(job) = match job { | (job, n) -> n }
  > broken(n) = int.add(n,
  > fine(n) = n
  > EOF
  $ jacquard check damaged.jac --quiet-lint
  damaged.jac:4:1-5: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `fine` is in scope; nearby names are `done`, `int`, `none`.
    Next step: Correct the reference to an in-scope name or declaration.
  damaged.jac:4:9-10: error[E1220]: Surface syntax is invalid
    Cause: expected `,` or `)`, found =
    Next step: Correct the syntax at this location and parse the file again.
  damaged.jac: 1 lint warning not shown (omit --quiet-lint to print it)
  [1]

A name shared by a type and a term. The old file's own `mod` is renamed and the new file's `t`
calls the prelude's `mod`: the type `Mod` also changed, but that is another definition, so `t`
is listed.

  $ cat > own-mod.jac <<'EOF'
  > type Mod = | M1
  > mod(a, b) = int.add(a, b)
  > t(x) = mod(x, 3)
  > u(x) = t(x)
  > EOF
  $ cat > prelude-mod.jac <<'EOF'
  > type Mod = | M1 | M2
  > plus(a, b) = int.add(a, b)
  > t(x) = mod(x, 3)
  > u(x) = t(x)
  > EOF
  $ jacquard diff own-mod.jac prelude-mod.jac --compact 2> /dev/null
  changed  m1
    definition  type Mod = | M1  ->  type Mod = | M1 | M2
  added    m2
  changed  mod
    definition  type Mod = | M1  ->  type Mod = | M1 | M2
  renamed  mod -> plus
  changed  t
    body       mod#4e518109db1a  ->  mod#5ecd4c672827
    dependents: u
  re-hashed  1 definition differs only in the identity of a definition referenced, with the same inferred signature: u

Two names for one body. Identity is by content, so `a` and `c` are one definition in the old
file and a reference to it does not say which name was written; `t`, which now calls `c`, is
listed.

  $ cat > twins.jac <<'EOF'
  > a(n) = int.add(n, 1)
  > c(n) = int.add(n, 1)
  > t(n) = a(n)
  > EOF
  $ cat > twins-apart.jac <<'EOF'
  > a(n) = int.add(n, 2)
  > c(n) = int.add(n, 3)
  > t(n) = c(n)
  > EOF
  $ jacquard diff twins.jac twins-apart.jac --compact
  changed  a
    body       1  ->  2
    dependents: t
  changed  c
    definition  a(n) = add(n, 1)  ->  c(n) = add(n, 3)
    body       1  ->  3
    dependents: t
  changed  t
    body       a  ->  c
