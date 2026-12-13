-- Replay one recorded path through a model.
--
-- A model chooses with `explore.branch(site, outcomes)`, and an exploration runs the caller once
-- for every way those choices can go. `along(path, world)` is the same model answering each
-- choice with a recorded outcome instead: `path` lists the choices in the order they were made,
-- each as (site, index of the outcome taken). The caller then runs once, down that path, and
-- nothing else is explored.
--
-- The k-th choice the run meets must be the k-th recorded one. At the first step where it is
-- not, the run stops there and the result says which step and why; a run that ends before the
-- path does says so too. Nothing is skipped and nothing is guessed. A path names an outcome by
-- its position in the model's list: a model that reorders its outcomes is followed by position.
type Along b =
  | Followed(value: b)
  | LeftPath(step: Int, why: Text)

along-pick(items, n) = match items {
  | Nil -> None
  | Cons(x, rest) -> if eq(n, 0) then Some(x) else along-pick(rest, sub(n, 1))
}

along(path, world) = fn (entry) -> (handle world(entry) {
  | return value -> fn (step, rest) -> match rest {
      | Nil -> Followed(value)
      | Cons((site, _), _) -> LeftPath(step, $"the run ended, and the next recorded choice was at {site}")
    }
  | explore.branch(site, outcomes) resume k -> fn (step, rest) -> match rest {
      | Nil -> LeftPath(step, $"the run met choice {site}, and the record has no further choice")
      | Cons((wanted, index), more) ->
          if text.eq?(wanted, site) then
            match along-pick(outcomes, index) {
              | Some(outcome) -> k(outcome)(add(step, 1), more)
              | None -> LeftPath(step, $"choice {site} no longer offers outcome {text.from-int(index)}")
            }
          else LeftPath(step, $"the record chose at {wanted}, and the run met {site}")
    }
})(0, path)

-- "" when the traced replay returned having made exactly the recorded choices, otherwise where
-- it left the path. A run that ends without the world returning (a runtime failure, say) gives
-- no result, so how far it followed the path is not known: that is a problem too.
along-problem(runs) = match runs {
  | Cons(ExploredRun(_, Some(LeftPath(step, why)), _, _), Nil) ->
      $"left the recorded path after {text.from-int(step)} choice(s): {why}"
  | Cons(ExploredRun(_, Some(Followed(_)), _, _), Nil) -> ""
  | Cons(ExploredRun(_, None, _, _), Nil) ->
      "the run failed before the world returned, so the replay cannot tell whether it followed the whole recorded path"
  | _ -> "the replay did not give one run"
}

-- The replayed run, for `trace.check` and the other trace questions. When the run left the
-- recorded path a check fails and no run is handed on, so a property is never judged on a
-- different path.
on-path(runs) =
  if text.eq?(along-problem(runs), "") then runs
  else { check.true(false, along-problem(runs)); Nil }
