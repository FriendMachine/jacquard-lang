multi effect Oracle where {
  ask : (Text) -> Bool
}

answer-yes(body) =
  handle body() {
    | return value -> value
    | ask(question) resume k -> k(True)
  }

agree() = `op:ask`("ship it?")

answer-yes(agree)
