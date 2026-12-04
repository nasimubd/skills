#!/usr/bin/env bash
# Regression tests for `acceptance-tools check`. Auto-discovered by the regression suite.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI="$ROOT/bin/acceptance-tools"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); echo "  ✗ $1"; }

# expect <exit code> <description> <grep pattern or ""> ; script body on stdin
expect() {
  local want="$1" desc="$2" pattern="$3" got out
  cat >"$TMP/s.md"
  set +e; out="$(bash "$CLI" check "$TMP/s.md" 2>&1)"; got=$?; set -e
  if [[ "$got" != "$want" ]]; then bad "$desc: exit $got, expected $want"$'\n'"$out"; return; fi
  if [[ -n "$pattern" ]] && ! grep -q -- "$pattern" <<<"$out"; then bad "$desc: output lacks '$pattern'"$'\n'"$out"; return; fi
  ok
}

expect 0 "valid script" "4 step(s): 1 READ, 1 FILL, 1 WRITE, 1 CHECK" <<'EOF'
# Test
Allowed hosts: example.com, apps.example.org
Mode: A

## Steps

1. [READ] Look at the form.
2. [FILL] In **Name**, enter `TEST - A`.
   | Field | Value |
   |---|---|
3. [WRITE] Press **Continue**. Expected: the next screen opens.
### Part two
4. [CHECK] Read the row. Expected: `Status` = `Pending`.
EOF

expect 0 "guarded labels are printed" "Guarded during a run: Save, Publish, Delete, Remove, Share, Submit, Send, Settings, Approve, Continue" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [WRITE] Press **Continue**. Expected: next.
EOF

expect 0 "Also guarded labels are added" "Approve, Back, Start Over, Continue" <<'EOF'
Allowed hosts: example.com
Mode: A
Also guarded: Back, Start Over
## Steps
1. [WRITE] Press **Continue**. Expected: next.
EOF

expect 3 "FILL names an Also guarded label" "guarded control \*\*Back\*\*" <<'EOF'
Allowed hosts: example.com
Mode: A
Also guarded: Back
## Steps
1. [FILL] Press **Back**.
EOF

expect 0 "bold screens in Expected are not guarded" "Approve, Continue$" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [READ] The screen shows **DETAILS**.
2. [WRITE] Press **Continue**. Expected: **DETAILS** opens.
EOF

expect 3 "WRITE with its control only in Expected" "must name the control" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [WRITE] Press the button. Expected: **DETAILS** opens.
EOF

expect 3 "missing hosts" "missing 'Allowed hosts:'" <<'EOF'
Mode: A
## Steps
1. [READ] Look.
EOF

expect 3 "invalid mode" "invalid 'Mode:'" <<'EOF'
Allowed hosts: example.com
Mode: C
## Steps
1. [READ] Look.
EOF

expect 3 "untagged step" "starts without a tag" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. Look at it.
EOF

expect 3 "WRITE without Expected" "needs 'Expected:'" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [WRITE] Press **Continue**.
EOF

expect 3 "CHECK without Expected" "needs 'Expected:'" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [CHECK] Read the row.
EOF

expect 3 "WRITE without a bold control" "must name the control" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [WRITE] Press the button. Expected: saved.
EOF

expect 3 "FILL names a guarded control" "guarded control \*\*Continue\*\*" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [FILL] Enter the name, then press **Continue**.
2. [WRITE] Press **Continue**. Expected: next.
EOF

expect 3 "FILL names a fixed deny word" "guarded control \*\*Save\*\*" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [FILL] Press **Save**.
EOF

expect 3 "numbering gap" "numbering should be 2" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [READ] Look.
3. [READ] Look again.
EOF

expect 3 "no steps" "no numbered steps" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
EOF

expect 0 "numbered lines outside Steps are ignored" "1 step(s)" <<'EOF'
Allowed hosts: example.com
Mode: B
## Prerequisites
1. Not a step.
## Steps
1. [READ] Look.
EOF

set +e; bash "$CLI" check "$TMP/missing.md" >/dev/null 2>&1; rc=$?; set -e
[[ $rc -eq 1 ]] && ok || bad "missing file should exit 1, got $rc"
set +e; bash "$CLI" check >/dev/null 2>&1; rc=$?; set -e
[[ $rc -eq 2 ]] && ok || bad "no argument should exit 2, got $rc"

echo "test-check.sh: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
