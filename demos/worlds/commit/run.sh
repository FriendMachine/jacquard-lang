#!/usr/bin/env sh
# Runs the commit model's own tests: the model, its two callers and the checks in tests.jac.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
JACQUARD_DEMO_ROOT=$(CDPATH= cd -- "$here/../.." && pwd)
. "$JACQUARD_DEMO_ROOT/lib/demo-env.sh"

work=$(mktemp -d "$TMPDIR/jacquard-commit.XXXXXX")
trap 'rm -rf "$work"' EXIT
cat "$here/model.jac" "$here/clients.jac" "$here/tests.jac" > "$work/suite.jac"
jacquard_demo test --no-cache "$work/suite.jac"
