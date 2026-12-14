cat > door.jac <<'EOF'
type Reply = | Granted | Denied | Timeout

multi effect Badge where {
  scan : (Text) -> Reply
}

-- A timeout is retried once; a denial is final.
enter(person) =
  match scan(person) {
    | Granted -> True
    | Denied -> False
    | Timeout -> match scan(person) { | Granted -> True | _ -> False }
  }
EOF
jacquard test --scaffold door.jac > door-explore-test.jac
cat door-explore-test.jac
jacquard test --no-cache door.jac door-explore-test.jac
jacquard test --no-cache --strict door.jac door-explore-test.jac
