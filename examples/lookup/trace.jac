-- topic: trace
-- summary: a property over the order of operations in every execution (explore.traced, trace.check)
-- names: trace explore.traced trace.check trace.each-followed
-- run: jacquard test trace.jac
-- The guide's verification walkthrough (docs/skill/walkthrough.md) builds this
-- test step by step, starting from a version of `step` that fails it.
multi effect Plant where {
  read : (Text) -> Option Int
  heater-on : (Text) -> ()
  heater-off : (Text) -> ()
}

cold?(t) = int.lt?(t, 20)

-- One control step of a thermostat: switch the heater on when the room is
-- cold, then confirm with a second reading. Without a reading the heater
-- must end up off.
step(room) =
  match read(room) {
    | None -> { heater-off(room); "off" }
    | Some(t) ->
        if cold?(t) then {
          heater-on(room)
          match read(room) {
            | Some(t2) ->
                if cold?(t2) then "heating" else { heater-off(room); "off" }
            | None -> { heater-off(room); "off" }
          }
        } else { heater-off(room); "off" }
  }

-- The model: a reading is a cold room, a warm room, or no signal. The heater
-- operations do nothing here; the trace records that they were called.
plant-world(body) =
  handle body() {
    | return v -> v
    | read(_) resume k -> k(explore.branch("read", [Some(16), Some(23), None]))
    | heater-on(_) resume k -> k(())
    | heater-off(_) resume k -> k(())
  }

-- The property is about what the code did, not what it returned: in every
-- execution, a reading answered `none` is followed later by a heater-off
-- call. `jacquard lookup trace.` lists the other queries.
fail-safe(trace) =
  trace.each-followed(trace, OpAnswered("read", "none"), OpCalled("heater-off"),
    "no signal and the heater is not switched off")

-- explore.traced takes the model and the code under test separately, so the
-- trace holds the operations the code performed. A failure names the path
-- of the execution that broke the property, such as [read=0,read=2].
fail-safe-explored : Test
fail-safe-explored =
  Case("the heater is switched off after a lost signal", fn () ->
    trace.check(explore.traced(plant-world, fn () -> step("hall")),
      "fail safe", fail-safe))
