Names and types that agents most often get wrong in verification tasks (DX.11). The mistakes
below are answered with names actually in scope, and the fixes these messages offer are checked
at the end of this file.

  $ export JACQUARD_PRELUDE=../../prelude

An Int comparison without its `?` and a bare `not` are idioms whose prelude function takes the
same arguments, so the next step is that function. Another language's prefix is listed first,
without that claim. A name that lacks only its `?` is pointed at the marked name; whether that
name fits is not known to the resolver, as the user's `ready?` shows.

  $ cat > lt.jac <<'EOF'
  > smaller(a, b) = if int.lt(a, b) then a else b
  > EOF
  $ jacquard check lt.jac
  lt.jac:1:20-26: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `int.lt` is in scope; nearby names are `int.lt?`, `int.eq`, `int.gt?`.
    Next step: Write `int.lt?`.
  [1]
  $ cat > not.jac <<'EOF'
  > flip(a) = not(a)
  > EOF
  $ jacquard check not.jac
  not.jac:1:11-14: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `not` is in scope; nearby names are `bool.not`, `net`, `now`.
    Next step: Write `bool.not`.
  [1]
  $ cat > string.jac <<'EOF'
  > greet(name) = string.concat("hello ", name)
  > EOF
  $ jacquard check string.jac
  string.jac:1:15-28: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `string.concat` is in scope; nearby names are `text.concat`.
    Next step: Correct the reference to an in-scope name or declaration.
    Contrast: mistaken: the unknown name `string.concat`; intended: the in-scope name `text.concat`
  [1]
  $ cat > le.jac <<'EOF'
  > at-most(a, b) = int.le?(a, b)
  > EOF
  $ jacquard check le.jac
  le.jac:1:17-24: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `int.le?` is in scope; nearby names are `int.lte?`, `int.lt?`, `int.eq`.
    Next step: Write `int.lte?`.
  [1]

  $ cat > twin.jac <<'EOF'
  > blank(t) = text.empty(t)
  > EOF
  $ jacquard check twin.jac
  twin.jac:1:12-22: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `text.empty` is in scope; nearby names are `text.empty?`, `set.empty`.
    Next step: `text.empty?` is in scope: the `?` is part of its name. Write it if that is the definition meant.
  [1]
  $ cat > ready.jac <<'EOF'
  > ready? = true
  > go(x) = if ready() then x else 0
  > EOF
  $ jacquard check ready.jac
  ready.jac:2:12-17: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `ready` is in scope; nearby names are `ready?`, `read`, `real`.
    Next step: `ready?` is in scope: the `?` is part of its name. Write it if that is the definition meant.
  [1]

A name that is merely similar is listed, nearest first, and the next step does not pick one.
Neither does it when the respelled name could be a dictionary or the function: both are listed.

  $ cat > near.jac <<'EOF'
  > size(t) = text.lenght(t)
  > EOF
  $ jacquard check near.jac
  near.jac:1:11-22: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `text.lenght` is in scope; nearby names are `text.length`.
    Next step: Correct the reference to an in-scope name or declaration.
    Contrast: mistaken: the unknown name `text.lenght`; intended: the in-scope name `text.length`
  [1]
  $ cat > stringeq.jac <<'EOF'
  > same(a, b) = string.eq(a, b)
  > EOF
  $ jacquard check stringeq.jac
  stringeq.jac:1:14-23: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `string.eq` is in scope; nearby names are `text.eq?`, `text.eq`.
    Next step: Correct the reference to an in-scope name or declaration.
  [1]

A guessed name under a prefix that has nothing like it: the names with that last part under
other prefixes are listed. (The prelude has no equality function for lists.)

  $ cat > listeq.jac <<'EOF'
  > same(a, b) = list.eq?(a, b)
  > EOF
  $ jacquard check listeq.jac
  listeq.jac:1:14-22: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `list.eq?` is in scope; under other prefixes there are `code.eq?`, `text.eq?`.
    Next step: Correct the reference to an in-scope name or declaration.
  [1]

An unrelated name gets no suggestion, and a local binding is never taken for a prelude name: here
`eq` is the caller's own function, and applying it to Text is not an error.

  $ cat > none.jac <<'EOF'
  > go(x) = frobnicate(x)
  > EOF
  $ jacquard check none.jac
  none.jac:1:9-19: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `frobnicate` is in scope.
    Next step: Correct the reference to an in-scope name or declaration.
  [1]
  $ cat > local.jac <<'EOF'
  > go(eq, a) = eq("x", a)
  > EOF
  $ jacquard check local.jac
  ok

`eq` on Text names the Text comparison.

  $ cat > eqtext.jac <<'EOF'
  > is-x(a) = eq("x", a)
  > EOF
  $ jacquard check eqtext.jac
  eqtext.jac:1:14-17: error[E0801]: Types do not agree
    Cause: argument: expected int, got text (type mismatch)
    Next step: `eq` compares Int values; compare Text with `text.eq?(a, b)`
  [1]

A dictionary applied as if it were the function: the advice names the function for that
dictionary. A dictionary with no such function gets no advice, and neither does a local binding
that shadows the prelude's name.

  $ cat > ord.jac <<'EOF'
  > before?(a, b) = int.ord(a, b)
  > EOF
  $ jacquard check ord.jac
  ord.jac:1:17-30: error[E0802]: This value is not callable
    Cause: ord int is not a function
    Next step: `int.ord` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function; compare Ints with `int.lt?(a, b)`, `int.lte?(a, b)`, `int.gt?(a, b)` or `int.gte?(a, b)`
  [1]
  $ cat > show.jac <<'EOF'
  > render(t) = text.show(t)
  > EOF
  $ jacquard check show.jac
  show.jac:1:13-25: error[E0802]: This value is not callable
    Cause: show text is not a function
    Next step: `text.show` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function; a Text is already text: use the value itself
  [1]
  $ cat > inteq.jac <<'EOF'
  > same(a, b) = int.eq(a, b)
  > EOF
  $ jacquard check inteq.jac
  inteq.jac:1:14-26: error[E0802]: This value is not callable
    Cause: eq int is not a function
    Next step: `int.eq` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function; compare Ints with `eq(a, b)`
  [1]
  $ cat > texteq.jac <<'EOF'
  > same(a, b) = text.eq(a, b)
  > EOF
  $ jacquard check texteq.jac
  texteq.jac:1:14-27: error[E0802]: This value is not callable
    Cause: eq text is not a function
    Next step: `text.eq` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function; compare Text with `text.eq?(a, b)`
  [1]
  $ cat > textord.jac <<'EOF'
  > before?(a, b) = text.ord(a, b)
  > EOF
  $ jacquard check textord.jac
  textord.jac:1:17-31: error[E0802]: This value is not callable
    Cause: ord text is not a function
    Next step: `text.ord` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function; order Text with `text-compare(a, b)`
  [1]
  $ cat > intshow.jac <<'EOF'
  > render(n) = int.show(n)
  > EOF
  $ jacquard check intshow.jac
  intshow.jac:1:13-24: error[E0802]: This value is not callable
    Cause: show int is not a function
    Next step: `int.show` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function; render an Int with `text.from-int(n)`
  [1]
  $ cat > num.jac <<'EOF'
  > sum(a, b) = int.num(a, b)
  > EOF
  $ jacquard check num.jac
  num.jac:1:13-26: error[E0802]: This value is not callable
    Cause: num int is not a function
    Next step: `int.num` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function; do Int arithmetic with `int.add(a, b)`, `int.sub(a, b)` or `int.mul(a, b)`
  [1]
  $ cat > booleq.jac <<'EOF'
  > same(a, b) = bool.eq(a, b)
  > EOF
  $ jacquard check booleq.jac
  booleq.jac:1:14-27: error[E0802]: This value is not callable
    Cause: eq bool is not a function
    Next step: `bool.eq` is a dictionary that generic functions take as an argument (for example `list.contains?(xs, x, int.eq)` or `list.sort(xs, int.ord)`), not a function
  [1]

A dictionary in the wrong argument position of a function that takes one. For `list.map`,
which takes none, the order is not blamed.

  $ cat > order.jac <<'EOF'
  > sorted(xs) = list.sort(int.ord, xs)
  > EOF
  $ jacquard check order.jac
  order.jac:1:24-31: error[E0801]: Types do not agree
    Cause: argument: expected list a, got ord int (type mismatch)
    Next step: this argument is a dictionary (ord int) where the function takes list a; a dictionary goes in the position the signature gives a dictionary type, so check the order of the arguments
  [1]
  $ cat > nodict.jac <<'EOF'
  > shown(xs) = list.map(xs, int.show)
  > EOF
  $ jacquard check nodict.jac
  nodict.jac:1:26-34: error[E0801]: Types do not agree
    Cause: argument: expected (b) ->{e} a, got show int (type mismatch)
    Next step: the expected side comes from the surrounding context; make both sides agree
  [1]

`a!=b` is read as the name `a!` and then `=`; `==` at the start of an expression has its own
hint; and a signature with its definition on one line says how to write the two.

  $ cat > bang.jac <<'EOF'
  > differ(a, b) = if a!=b then 1 else 2
  > EOF
  $ jacquard check bang.jac
  bang.jac:1:19-21: error[E0301]: This reference names something that is not in scope.
    Cause: No name named `a!` is in scope; nearby names are `a`, `add`, `ask`.
    Next step: Correct the reference to an in-scope name or declaration.
  bang.jac:1:21-22: error[E1220]: Surface syntax is invalid
    Cause: unclosed `if`: expected `then` after the condition, found `=` (there is no `!=` operator, and `a!` was read as one name: write `bool.not(eq(a, b))` for Ints, with `text.eq?` for Text) The `if` expression opened at bang.jac:1:16-18.
    Next step: Correct the syntax at this location and parse the file again.
  bang.jac:1:21-22: error[E1220]: Surface syntax is invalid
    Cause: expected an expression, found `=` (there is no `!=` operator, and `a!` was read as one name: write `bool.not(eq(a, b))` for Ints, with `text.eq?` for Text)
    Next step: Correct the syntax at this location and parse the file again.
  bang.jac:1:22-23: error[E1220]: Surface syntax is invalid
    Cause: unclosed `if`: expected `else` after the then branch, found ident(b) The `if` expression opened at bang.jac:1:16-18.
    Next step: Correct the syntax at this location and parse the file again.
  bang.jac:1:24-28: error[E1220]: Surface syntax is invalid
    Cause: top-level items require a newline or `;`, found keyword(then)
    Next step: Correct the syntax at this location and parse the file again.
  [1]
  $ cat > top.jac <<'EOF'
  > x == 1
  > EOF
  $ jacquard check top.jac
  top.jac:1:4-5: error[E1220]: Surface syntax is invalid
    Cause: expected an expression, found `=` (there is no `==` operator: to compare, write `eq(a, b)` for Ints and `text.eq?(a, b)` for Text)
    Next step: Correct the syntax at this location and parse the file again.
  top.jac:1:6-7: error[E1220]: Surface syntax is invalid
    Cause: top-level items require a newline or `;`, found int(1)
    Next step: Correct the syntax at this location and parse the file again.
  [1]
  $ cat > oneline.jac <<'EOF'
  > x : Int = 1
  > EOF
  $ jacquard check oneline.jac
  oneline.jac:1:1-8: error[E1235]: A surface declaration is missing its required file context.
    Cause: a signature must be immediately followed by a definition of the same name
    Next step: Lower the complete ordered top-level file instead of this isolated declaration.
  oneline.jac:1:9-10: error[E1220]: Surface syntax is invalid
    Cause: top-level items require a newline or `;`, found = (a signature and its definition are separate lines: `x : ...` and then `x = ...`)
    Next step: Correct the syntax at this location and parse the file again.
  oneline.jac:2:1-1: error[E1224]: A signature is detached from its definition
    Cause: signature for `x` has no following definition
    Next step: Place the matching definition immediately after its signature.
  [1]

W1201 on a `let` binder or inside a parameter pattern does not advise writing the constructor
there: these positions refuse a constructor pattern, as the second file shows for `let`.

  $ cat > binder.jac <<'EOF'
  > type Work = | Job | Other
  > first(x) = {
  >   let job = x
  >   job
  > }
  > second(pairs) = list.map(pairs, fn ((job, n)) -> n)
  > third(x) = match x { | (job, n) -> n }
  > fourth(r) = {
  >   let job = try r
  >   Ok(job)
  > }
  > EOF
  $ jacquard check binder.jac
  binder.jac:3:7-10: warning[W1201]: Lowercase pattern binds instead of matching a constructor
    Cause: Binding pattern `job` binds a new name; it does not match the in-scope constructor `Job`, which differs only in case.
    Next step: Rename the binding if it is meant to bind. To test for `Job`, use `match`: a `let` or a parameter does not choose between constructors.
    Contrast: mistaken: `job` matches the constructor `Job`; intended: A lowercase pattern always binds a new name
  binder.jac:6:38-41: warning[W1201]: Lowercase pattern binds instead of matching a constructor
    Cause: Binding pattern `job` binds a new name; it does not match the in-scope constructor `Job`, which differs only in case.
    Next step: Rename the binding if it is meant to bind. To test for `Job`, use `match`: a `let` or a parameter does not choose between constructors.
    Contrast: mistaken: `job` matches the constructor `Job`; intended: A lowercase pattern always binds a new name
  binder.jac:7:25-28: warning[W1201]: Lowercase pattern binds instead of matching a constructor
    Cause: Binding pattern `job` binds a new name; it does not match the in-scope constructor `Job`, which differs only in case.
    Next step: Write `Job` to match the constructor, or rename the binding if it is meant to bind.
    Contrast: mistaken: `job` matches the constructor `Job`; intended: A lowercase pattern always binds a new name
  binder.jac:9:7-10: warning[W1201]: Lowercase pattern binds instead of matching a constructor
    Cause: Binding pattern `job` binds a new name; it does not match the in-scope constructor `Job`, which differs only in case.
    Next step: Rename the binding if it is meant to bind. To test for `Job`, use `match`: a `let` or a parameter does not choose between constructors.
    Contrast: mistaken: `job` matches the constructor `Job`; intended: A lowercase pattern always binds a new name
  ok
  $ cat > refused.jac <<'EOF'
  > type Work = | Job | Other
  > first(x) = {
  >   let Job = x
  >   1
  > }
  > EOF
  $ jacquard check refused.jac
  refused.jac:3:7-10: error[E0206]: A let binder uses a refutable pattern.
    Cause: `let` binders must be irrefutable patterns
    Next step: Use an irrefutable variable, wildcard, tuple, or as-pattern binder.
  [1]

The replacements offered above check.

  $ cat > fixes.jac <<'EOF'
  > smaller(a, b) = if int.lt?(a, b) then a else b
  > flip(a) = bool.not(a)
  > greet(name) = text.concat("hello ", name)
  > at-most(a, b) = int.lte?(a, b)
  > size(t) = text.length(t)
  > is-x(a) = text.eq?("x", a)
  > before?(a, b) = bool.or(int.lt?(a, b), bool.or(int.gt?(a, b), int.gte?(a, b)))
  > render(t) = text.concat(t, "")
  > same-int(a, b) = eq(a, b)
  > text-before(a, b) = text-compare(a, b)
  > render-int(n) = text.from-int(n)
  > sum(a, b) = int.mul(int.sub(int.add(a, b), 1), 1)
  > has?(xs, x) = list.contains?(xs, x, int.eq)
  > sorted(xs) = list.sort(xs, int.ord)
  > differ(a, b) = if bool.not(eq(a, b)) then 1 else 2
  > differ-text(a, b) = bool.not(text.eq?(a, b))
  > x : Int
  > x = 1
  > EOF
  $ jacquard check fixes.jac --print-sigs
  smaller : (Int, Int) ->{} Int
  flip : (Bool) ->{} Bool
  greet : (Text) ->{} Text
  at-most : (Int, Int) ->{} Bool
  size : (Text) ->{} Int
  is-x : (Text) ->{} Bool
  before? : (Int, Int) ->{} Bool
  render : (Text) ->{} Text
  same-int : (Int, Int) ->{} Bool
  text-before : (Text, Text) ->{} Ordering
  render-int : (Int) ->{} Text
  sum : (Int, Int) ->{} Int
  has? : (List Int, Int) ->{} Bool
  sorted : (List Int) ->{} List Int
  differ : (Int, Int) ->{} Int
  differ-text : (Text, Text) ->{} Bool
  x : Int
