# Agent guide: scaffold and exploration testing, command coverage

- `docs/skill/warp.md` gains a worked exploration test: `jacquard test --scaffold` on a small
  source file, the generated test file and its `--strict` verdict, then a separate finished test
  file with a real property, a model that prunes, and a deliberately false property whose failure
  lists the offending paths. Both command blocks run under the documentation doctest
  (`mode=commands`, fixtures `skill-warp-scaffold` and `skill-warp-explore`), which compares
  their standard output with the recorded `.stdout` fixtures; the output shown in the page is a
  copy of those.
- `docs/SKILL.md` gives the type of `explore.branch` (`(Text, List a) ->{Explore} a`), the
  `List (a, List Text)` result of `explore.all` with its `site=index` paths, pruning, and how a
  test file sees the program's definitions (`jac test PROGRAM.jac TESTS.jac`, program first),
  and links the worked example.
- The guide shows a kind-tagged name, `` `op:ask`(...) ``, for an operation whose name is also a
  constructor's (W0301, then E0802), with a doctested example (`skill-kind-tag`); the compact
  grammar in `docs/skill/code-and-grammar.md` lists the escaped-name kinds.
- The guide names the `dist`, `eval` and `infer` root grants and where each is needed, notes
  that a function type in an effect operation's result also writes `->{}`, and lists
  `jac model eval|explain`, `jac test --scaffold|--strict|--report` and the `jac project fmt`,
  `hash`, `interface` and `bundle` subcommands in `docs/skill/commands.md`.
- The `skill/warp.md` topic hint now matches the page (posterior checks are in
  `docs/warp-testing.md` section 8), and the frontmatter and body describe the topic pages'
  location the same way (`skill/` beside `SKILL.md`, `docs/skill/` in the repository).
- `docs/README.md` lines are wrapped to 80 columns, and `docs/release/unreleased/SLICES.md` no
  longer states W1201 on parameters without DOC.5's later exemption of bare-name parameters.

Evidence: the docs doctest (`test/docs-doctest`).
