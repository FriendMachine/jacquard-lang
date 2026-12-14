# Sharper fixes for common prelude name and type mistakes

- E0301 (unknown name), where a value is expected: for a short list of idioms whose prelude
  function takes the same arguments (a bare `not`, `and`, `or`, the Int comparisons such as
  `int.lt`, `list.len`, `text.len`, `list.first`), the next step is that function: "Write
  `int.lt?`." When one name in scope is the unknown name with `?` or `!` added, the next step
  says so (`text.empty` gives "`text.empty?` is in scope: the `?` is part of its name"); the
  resolver does not know that name's type, so it does not say the name fits. Other likely names
  are listed first (another language's prefix such as `string.concat`, idioms with different
  arguments), then similar names, nearest first. A guessed name under a prefix that has nothing
  like it (`list.eq?`) lists the names with that last part under other prefixes.
- E0802 (a dictionary applied as a function): for the Int and Text dictionaries the advice names
  the function for that dictionary (`int.ord` gives the Int comparisons, `text.show` says a Text
  needs no rendering), and no longer suggests functions for other dictionaries.
- E0801: a dictionary passed in the wrong position of a function that takes a dictionary says
  to check the argument order.
- Parser hints: `a!=b` (read as the name `a!` and `=`), `==` at the start of an expression, and
  a signature with its definition on one line (`x : Int = 1`).
- W1201 on a `let` binder (including `let ... = try`) or inside a parameter pattern no longer
  advises writing the constructor there, where a constructor pattern is refused; it says to
  rename the binding or use `match`.

Transcript: `test/cli/prelude-name-hints.t`, which also checks the replacements its messages
offer.
