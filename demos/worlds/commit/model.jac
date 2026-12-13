-- A model of a remote commit whose reply can be lost. See README.md for what it assumes.
--
-- `submit(key, payload)` asks a service to apply a change. The caller sees `Accepted`, `Rejected`
-- or `TimedOut`, and a timeout does not say whether the change was applied. `status(key)` reads
-- whether the key's change is applied; `undo(key)` withdraws it.
--
-- The model keeps what the service did (the ledger) apart from what it told the caller, and
-- chooses each attempt's hidden outcome with `explore.branch`, so `explore.all` runs a caller in
-- every world the model allows. The ledger is threaded through the handler: every explored
-- execution starts from an empty one and none sees another's.
type Reply = | Accepted | Rejected | TimedOut
type Standing = | Applied | NotApplied
type UndoReply = | Undone | NothingToUndo

multi effect Commit where {
  submit : (Text, Text) -> Reply
  status : (Text) -> Standing
  undo : (Text) -> UndoReply
}

-- What the service did with one attempt, which the caller cannot see.
type Hidden = | Done | Refused | LostBefore | LostAfter

-- Whether a later `submit` with a key that is already applied may apply it again.
type Duplicates = | Deduplicated | Permitted

-- The service's state: the applications that stand, in order, and the keys it has refused or
-- withdrawn.
type Ledger = | Ledger(applied: List((Text, Text)), closed: List(Text))

-- What a run under the model returns: the caller's value and the final ledger.
type Run a = | Run(value: a, ledger: Ledger)

reply-of(hidden) = match hidden { | Done -> Accepted | Refused -> Rejected | LostBefore -> TimedOut | LostAfter -> TimedOut }
applies?(hidden) = match hidden { | Done -> True | LostAfter -> True | Refused -> False | LostBefore -> False }

applications(ledger, key) = match ledger { | Ledger(entries, shut) ->
  list.length(list.filter(entries, fn (entry) -> match entry { | (k, payload) -> text.eq?(k, key) })) }
applied?(ledger, key) = lt(0, applications(ledger, key))
closed?(ledger, key) = match ledger { | Ledger(entries, shut) -> list.contains?(shut, key, text.eq) }
keys(ledger) = match ledger { | Ledger(entries, shut) -> list.map(entries, fn (entry) -> match entry { | (k, payload) -> k }) }

apply(ledger, key, payload) = match ledger { | Ledger(entries, shut) -> Ledger(list.append(entries, [(key, payload)]), shut) }
close(ledger, key) = match ledger { | Ledger(entries, shut) -> Ledger(entries, Cons(key, shut)) }
-- withdraws the most recent application of `key`
withdraw(ledger, key) = match ledger { | Ledger(entries, shut) ->
  Ledger(list.reverse(drop-first(list.reverse(entries), key)), Cons(key, shut)) }
drop-first(entries, key) = match entries {
  | Nil -> Nil
  | Cons((k, payload), rest) -> if text.eq?(k, key) then rest else Cons((k, payload), drop-first(rest, key))
}

-- One attempt. The site names the key and what the service knows about it, so one site always
-- offers the same outcomes, and its occurrence number counts the attempts made in that state:
--   submit:<key>            the key is new, or every earlier attempt was lost before it applied
--   submit-applied:<key>    applied, not closed, and the service recognises it (Deduplicated)
--   submit-duplicate:<key>  applied, not closed, and the service does not recognise it (Permitted)
--   submit-closed:<key>     the key was refused or withdrawn (checked first)
attempt(duplicates, ledger, key) =
  if closed?(ledger, key) then
    -- final: the service refuses, or its answer is lost
    explore.branch($"submit-closed:{key}", [Refused, LostBefore])
  else if applied?(ledger, key) then
    match duplicates {
      -- it confirms without applying again, or the answer is lost
      | Deduplicated -> explore.branch($"submit-applied:{key}", [Done, LostAfter])
      | Permitted -> explore.branch($"submit-duplicate:{key}", [Done, Refused, LostBefore, LostAfter])
    }
  else explore.branch($"submit:{key}", [Done, Refused, LostBefore, LostAfter])

commit-world(duplicates, body) = (handle body() {
  | return value -> fn (book) -> Run(value, book)
  | submit(key, payload) resume k -> fn (ledger) -> {
      let hidden = attempt(duplicates, ledger, key)
      let again = applied?(ledger, key)
      let next =
        if closed?(ledger, key) then ledger
        else match hidden {
          | Refused -> close(ledger, key)
          | LostBefore -> ledger
          | _ -> match (again, duplicates) { | (True, Deduplicated) -> ledger | _ -> apply(ledger, key, payload) }
        }
      k(reply-of(hidden))(next)
    }
  | status(key) resume k -> fn (ledger) -> k(if applied?(ledger, key) then Applied else NotApplied)(ledger)
  | undo(key) resume k -> fn (ledger) ->
      if applied?(ledger, key) then k(Undone)(withdraw(ledger, key)) else k(NothingToUndo)(ledger)
})(Ledger([], []))
