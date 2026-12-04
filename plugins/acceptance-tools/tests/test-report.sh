#!/usr/bin/env bash
# Regression tests for `acceptance-tools start`, `log`, `report` and `stop`.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI="$ROOT/bin/acceptance-tools"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export ACCEPTANCE_TOOLS_STATE="$TMP/state"
PASS=0
FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "  ✗ $1"; fi; }

cat >"$TMP/s.md" <<'EOF'
Allowed hosts: example.com
Mode: A
## Steps
1. [FILL] In **Name**, enter `TEST - A`.
2. [WRITE] Press **Continue**. Expected: the next screen opens.
3. [CHECK] Read the row. Expected: `Status` = `Pending | Open`.
4. [CHECK] Read the other row. Expected: `Owner` = you.
EOF

set +e; bash "$CLI" log 1 pass "x" >/dev/null 2>&1; rc=$?; set -e
check "log without a run exits 3" '[[ $rc -eq 3 ]]'

out="$(bash "$CLI" start "$TMP/s.md")"
check "start prints the guarded labels" 'grep -q "Guarded: Save, Publish, Delete, Remove, Share, Submit, Send, Settings, Approve, Continue" <<<"$out"'
dir="$(cat "$ACCEPTANCE_TOOLS_STATE/active")"
check "run.json has the hosts" '[[ "$(jq -r ".hosts[0]" "$dir/run.json")" == example.com ]]'
check "the script is copied" '[[ -f "$dir/script.md" ]]'

set +e; bash "$CLI" start "$TMP/s.md" >/dev/null 2>&1; rc=$?; set -e
check "a second start is refused" '[[ $rc -eq 1 ]]'

bash "$CLI" log 1 done "typed" >/dev/null
bash "$CLI" log 2 done "next screen shown" >/dev/null
bash "$CLI" log 3 fail "Status = Open" --evidence "$dir/evidence/3.png" >/dev/null
bash "$CLI" log 3 pass "Status = Pending | Open" --evidence "$dir/evidence/3b.png" >/dev/null
set +e; bash "$CLI" log 4 maybe "x" >/dev/null 2>&1; rc=$?; set -e
check "an unknown verdict is refused" '[[ $rc -eq 1 ]]'

out="$(bash "$CLI" report)"
check "step 4 not run means not passed" 'grep -q "Overall: NOT PASSED (1 of 2 CHECK steps passed, 0 failed, 0 blocked, 1 not run)" <<<"$out"'
check "the last log entry wins" 'grep -q "| 3 | CHECK | .*| Status = Pending \\\\| Open | pass |" "$dir/report.md"'
check "pipes are escaped in the table" 'grep -q "Pending \\\\| Open" "$dir/report.md"'
check "evidence path in the table" 'grep -q "3b.png" "$dir/report.md"'

bash "$CLI" log 4 pass "Owner = you" >/dev/null
out="$(bash "$CLI" report)"
check "all CHECK steps pass means PASS" 'grep -q "Overall: PASS (2 of 2" <<<"$out"'

out="$(bash "$CLI" stop)"
check "stop keeps the run folder" 'grep -q "Run folder kept" <<<"$out" && [[ -d "$dir" ]]'
check "stop removes the active marker" '[[ ! -f "$ACCEPTANCE_TOOLS_STATE/active" ]]'
out="$(bash "$CLI" report "$dir")"
check "report works on a stopped run" 'grep -q "Overall: PASS" <<<"$out"'
out="$(bash "$CLI" status)"
check "status with no run" 'grep -q "No active run" <<<"$out"'

cat >"$TMP/bad.md" <<'EOF'
Mode: A
## Steps
1. Look.
EOF
set +e; bash "$CLI" start "$TMP/bad.md" >/dev/null 2>&1; rc=$?; set -e
check "start refuses a script with findings" '[[ $rc -eq 3 && ! -f "$ACCEPTANCE_TOOLS_STATE/active" ]]'

echo "test-report.sh: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
