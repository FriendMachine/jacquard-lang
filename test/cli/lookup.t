`jacquard lookup` answers "what is this name and how do I call it" from the prelude in one call
(DX.10): a checked signature or a declaration, the names under a prefix, or a runnable example.

  $ export JACQUARD_PRELUDE=../../prelude

With no argument it says what it takes and lists the example topics.

  $ jacquard lookup
  jacquard lookup NAME        the signature or declaration of a prelude name
  jacquard lookup PREFIX.     the names under a prefix, with signatures
  jacquard lookup --example   runnable examples by topic:
    explore  test a function on every outcome of an effect (explore.branch, explore.all)
    state    a handler that keeps state between operations, and the prelude's state.run
    trace    a property over the order of operations in every execution (explore.traced, trace.check)
    Save and run one: jacquard lookup --example TOPIC > TOPIC.jac && jacquard test TOPIC.jac

A name: a term's signature; an operation with its effect and mode; a constructor; a type's or an
effect's declaration. A name an example shows in use points at the example.

  $ jacquard lookup int.add
  int.add : (Int, Int) ->{} Int
  $ jacquard lookup explore.all
  explore.all : forall a | e. (() ->{Explore | e} a) ->{| e} List (a, List Text)
  example: jacquard lookup --example explore
  $ jacquard lookup get
  get : forall a. () ->{State} a  (multi operation of effect State)
  example: jacquard lookup --example state
  $ jacquard lookup Some
  Some : forall a. (a) ->{} Option a  (constructor)
  $ jacquard lookup Option
  type Option a = | None | Some a
  10 names under `option.`: jacquard lookup option.
  $ jacquard lookup State
  multi effect State s where {
    get : () -> s
    put : (s) -> ()
  }
  example: jacquard lookup --example state
  5 names under `state.`: jacquard lookup state.

A name bound as more than one kind prints each binding.

  $ jacquard lookup check
  check : (Bool, Text) ->{Check} ()  (multi operation of effect Check)
  multi effect Check a where {
    check : (Bool, Text) -> ()
    fail : (Text) -> a
  }
  8 names under `check.`: jacquard lookup check.

A prefix lists the terms and operations under it. A word that is not itself a name is read as a
prefix, and a long listing is cut and counted.

  $ jacquard lookup explore.
  explore.all : forall a | e. (() ->{Explore | e} a) ->{| e} List (a, List Text)
  explore.branch : (Text, List a) ->{Explore} a  (multi operation of effect Explore)
  explore.default-limit : Int
  explore.traced : forall a b | e e1 e2. ((() ->{| e2} a) ->{Explore | e1} b, () ->{| e2} a) ->{| e} List (ExploredRun a b)
  explore.traced-up-to : forall a b | e e1 e2. (Int, List TraceHide, (() ->{| e2} a) ->{Explore | e1} b, () ->{| e2} a) ->{| e} List (ExploredRun a b)
  explore.up-to : forall a | e. (Int, () ->{Explore | e} a) ->{| e} List (a, List Text)
  example: jacquard lookup --example explore
  example: jacquard lookup --example trace
  $ jacquard lookup scaffold
  scaffold.todo-argument : forall a. (a) ->{} a
  scaffold.todo-outcomes : forall a. () ->{} List a
  scaffold.todo-property : forall a. (a) ->{} Bool
  $ jacquard lookup State.
  state.eval : forall a b | e. (() ->{State | e} a, b) ->{| e} a
  state.get-at : forall a. (StateRef a) ->{StateInstance} a  (multi operation of effect StateInstance)
  state.put-at : forall a. (StateRef a, a) ->{StateInstance} ()  (multi operation of effect StateInstance)
  state.run : forall a b | e. (() ->{State | e} a, b) ->{| e} (a, b)
  state.scoped : forall a b | e. (b, (StateRef b) ->{StateInstance | e} a) ->{| e} a
  example: jacquard lookup --example state
  $ jacquard lookup workspace. > workspace-names.txt
  $ tail -1 workspace-names.txt
  ... and 4 more under `workspace.`; give a longer prefix or a full name

An unknown name exits 1 and prints the nearest names with their signatures: another language's
prefix, a missing `?`, an operation written under its effect's prefix, a name under the wrong
prefix.

  $ jacquard lookup string.concat
  no prelude name `string.concat`; the nearest names are:
  text.concat : (Text, Text) ->{} Text
  [1]
  $ jacquard lookup int.lt
  no prelude name `int.lt`; the nearest names are:
  int.lt? : (Int, Int) ->{} Bool
  int.eq : Eq Int
  int.gt? : (Int, Int) ->{} Bool
  lt : (Int, Int) ->{} Bool
  [1]
  $ jacquard lookup state.get
  no prelude name `state.get`; the nearest names are:
  get : forall a. () ->{State} a  (multi operation of effect State)
  map.get : forall a b. (`type:map.t` b a, b) ->{} Option a
  mnode.get : forall a b c | e. ((b, c) ->{| e} Ordering, MapNode c a, b) ->{| e} Option a
  net.get : (Text) ->{Net} Text
  [1]
  $ jacquard lookup list.eq?
  no prelude name `list.eq?`; the nearest names are:
  code.eq? : (Code, Code) ->{} Bool
  text.eq? : (Text, Text) ->{} Bool
  [1]
  $ jacquard lookup no-such-thing-at-all
  no prelude name `no-such-thing-at-all`, and nothing close to it; `jacquard lookup PREFIX.` lists the names under a prefix
  [1]
  $ jacquard lookup zzz.
  no prelude name `zzz.`, and nothing close to it; `jacquard lookup PREFIX.` lists the names under a prefix
  [1]

Example topics, and an unknown topic.

  $ jacquard lookup --example
  Save and run one: jacquard lookup --example TOPIC > TOPIC.jac && jacquard test TOPIC.jac
  explore  test a function on every outcome of an effect (explore.branch, explore.all)
  state    a handler that keeps state between operations, and the prelude's state.run
  trace    a property over the order of operations in every execution (explore.traced, trace.check)
  $ jacquard lookup --example no-such-topic
  no example for `no-such-topic`; the topics are: explore, state, trace
  [1]

An example is a complete file. Each topic listed is saved and run here, from this empty
directory, so an example that stops passing fails this test.

  $ jacquard lookup --example 2> /dev/null > topics.txt
  $ while read topic summary; do
  >   jacquard lookup --example "$topic" > "$topic.jac" || echo "no example for $topic"
  >   echo "-- $topic"
  >   jacquard test --no-cache "$topic.jac" || echo "example $topic failed"
  > done < topics.txt
  -- explore
  PASS enter-on-every-reply/enter on every reply (1 check, 5 executions explored, complete)
  PASS five-executions/the model has five executions (1 check, 5 executions explored, complete)
  2 passed, 0 failed, 0 skipped, 0 refused
  -- state
  PASS counts-up/tick counts up from the start (2 checks)
  PASS prelude-state/state.run threads the state (2 checks)
  2 passed, 0 failed, 0 skipped, 0 refused
  -- trace
  PASS fail-safe-explored/the heater is switched off after a lost signal (1 check, 5 executions explored, complete)
  1 passed, 0 failed, 0 skipped, 0 refused

`--example=TOPIC` is the same, and the file starts with the command that runs it.

  $ jacquard lookup --example=state > again.jac
  $ cmp again.jac state.jac
  $ head -4 again.jac
  -- topic: state
  -- summary: a handler that keeps state between operations, and the prelude's state.run
  -- names: state state.run state.eval get put
  -- run: jacquard test state.jac

It is listed in the top-level help.

  $ jacquard --help=plain > help.txt
  $ grep -c '^       lookup ' help.txt
  1
