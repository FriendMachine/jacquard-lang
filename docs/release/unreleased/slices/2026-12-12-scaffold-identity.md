# `jacquard test --scaffold` chooses entry points by checked identity

`jacquard test --scaffold FILE.jac` now reads each function's checked type and effects instead
of the text of its printed signature.

- A FILE effect spelled like a prelude effect (`Check`) no longer makes functions that use the
  prelude one look explored.
- A name defined more than once gets one decision, for the definition the name is bound to.
- Files that were refused are now accepted: an operation whose result type FILE declares again
  later (its outcome list becomes a TODO when the constructor names were taken), and a function
  that performs an effect FILE declares again later (it gets a comment).
- Every effect that is not explored is named with its reason, in the scaffold or, when none can
  be explored, in the E1017 refusal.
- The scaffold's local names avoid FILE's constructors, so `V` or `Runs` no longer raise W1201;
  field accessors are not treated as entry points; a scaffold without a Case says so; a directory
  argument is refused with E1017 where it crashed.
