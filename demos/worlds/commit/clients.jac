-- Two callers of the commit model. They share only the model's effect and reply types; the
-- names are placeholders for whatever a real program commits.

-- Caller 1: submit once; on a timeout, ask.
place(key, payload) =
  match submit(key, payload) {
    | Accepted -> "placed"
    | Rejected -> "refused"
    | TimedOut -> match status(key) { | Applied -> "placed" | NotApplied -> "not placed" }
  }

-- Caller 2: retry a timeout with the same key, at most `left` more times; give up by undoing.
enrol(key, payload, left) =
  match submit(key, payload) {
    | Accepted -> "enrolled"
    | Rejected -> "refused"
    | TimedOut ->
        if eq(left, 0) then match undo(key) { | Undone -> "withdrawn" | NothingToUndo -> "gave up" }
        else enrol(key, payload, sub(left, 1))
  }
