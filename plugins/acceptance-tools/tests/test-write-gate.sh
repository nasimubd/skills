#!/usr/bin/env bash
# Regression tests for hooks/write-gate.sh. Auto-discovered by the regression suite.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/hooks/write-gate.sh"
CLI="$ROOT/bin/acceptance-tools"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export ACCEPTANCE_TOOLS_STATE="$TMP/state"
PASS=0
FAIL=0

decision() {
  local out
  out="$(printf '%s' "$1" | bash "$HOOK")"
  if [[ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out" 2>/dev/null)" == "deny" ]]; then echo deny; else echo allow; fi
}
expect() {
  local want="$1" desc="$2" json="$3" got
  got="$(decision "$json")"
  if [[ "$got" == "$want" ]]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "  ✗ $desc: expected $want, got $got"; fi
}
click() { jq -cn --arg s "$1" '{tool_name: "mcp__claude-in-chrome__computer", tool_input: {action: "left_click", coordinate: [10, 10], tabId: 1, action_summary: $s}}'; }
nav() { jq -cn --arg u "$1" '{tool_name: "mcp__claude-in-chrome__navigate", tool_input: {url: $u, tabId: 1}}'; }

script() {
  cat >"$TMP/s.md" <<EOF
Allowed hosts: make.powerapps.com, contoso.sharepoint.com
Mode: $1
Also guarded: Fee (\$) Review
## Steps
1. [FILL] In **Client Name**, enter \`TEST - A\`.
2. [WRITE] Press **Run Conflict Check**. Expected: the check starts.
3. [WRITE] Press **Continue**. Expected: next screen.
EOF
}

# No run: everything is allowed.
expect allow "no active run" "$(click "Presses Continue")"

script A
bash "$CLI" start "$TMP/s.md" >/dev/null

expect allow "FILL click with a summary" "$(click "Focuses the Client Name text box")"
expect deny "click without a summary" '{"tool_name":"mcp__claude-in-chrome__computer","tool_input":{"action":"left_click","coordinate":[1,1],"tabId":1}}'
expect deny "click naming a WRITE control" "$(click "Presses the Run Conflict Check button")"
expect deny "guarded match ignores case" "$(click "presses CONTINUE")"
expect deny "click naming a fixed deny word" "$(click "Opens the Publish menu")"
expect allow "a deny word inside another word is not a match" "$(click "Types the approved test name into Adverse Party Name")"
expect allow "Submit inside Submitted is not a match" "$(click "Scrolls the Submitted panel")"
expect deny "a guarded phrase with punctuation" "$(click "Presses Approve & Create in TimeSolv")"
expect deny "a guarded word followed by more words" "$(click "Presses Continue Matter Intake")"
expect deny "a guarded word at the end" "$(click "Presses Run Conflict Check")"
expect deny "a label with regex characters matches literally" "$(click "Presses Fee (\$) Review")"
expect allow "regex characters are not treated as a pattern" "$(click "Presses Fee  Review")"
expect deny "mode A refuses the escape" "$(click "Presses Continue ACCEPTANCE-WRITE-OK: the person said go for step 3")"
expect allow "screenshot needs nothing" '{"tool_name":"mcp__claude-in-chrome__computer","tool_input":{"action":"screenshot","tabId":1}}'
expect allow "typing with a summary" '{"tool_name":"mcp__claude-in-chrome__computer","tool_input":{"action":"type","text":"TEST - A","tabId":1,"action_summary":"Types the client name"}}'
expect deny "pressing Return" '{"tool_name":"mcp__claude-in-chrome__computer","tool_input":{"action":"key","text":"Return","tabId":1,"action_summary":"Presses a key"}}'
expect deny "pressing Escape" '{"tool_name":"mcp__claude-in-chrome__computer","tool_input":{"action":"key","text":"Escape","tabId":1,"action_summary":"Closes the picker"}}'
expect deny "pressing Esc in a sequence" '{"tool_name":"mcp__claude-in-chrome__computer","tool_input":{"action":"key","text":"Tab Esc","tabId":1,"action_summary":"Moves on"}}'
expect allow "pressing Tab" '{"tool_name":"mcp__claude-in-chrome__computer","tool_input":{"action":"key","text":"Tab","tabId":1,"action_summary":"Moves to the next field"}}'
expect deny "form fill naming a guarded control" '{"tool_name":"mcp__claude-in-chrome__form_input","tool_input":{"ref":"r1","value":true,"tabId":1,"action_summary":"Ticks Submit"}}'
expect allow "form fill of a field" '{"tool_name":"mcp__claude-in-chrome__form_input","tool_input":{"ref":"r1","value":"FL","tabId":1,"action_summary":"Sets State to FL"}}'
expect allow "allowed host" "$(nav "https://make.powerapps.com/e/x")"
expect allow "sub-domain of an allowed host" "$(nav "https://apps.contoso.sharepoint.com/sites/x")"
expect deny "host not allowed" "$(nav "https://evil.example.com/")"
expect deny "look-alike host" "$(nav "https://make.powerapps.com.evil.example/")"
expect deny "history back" "$(nav "back")"
expect deny "page JavaScript" '{"tool_name":"mcp__claude-in-chrome__javascript_tool","tool_input":{"action":"javascript_exec","text":"1","tabId":1}}'
expect deny "upload" '{"tool_name":"mcp__claude-in-chrome__file_upload","tool_input":{"tabId":1}}'
expect allow "reading the page" '{"tool_name":"mcp__claude-in-chrome__get_page_text","tool_input":{"tabId":1}}'
expect allow "other tools" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
expect deny "batch with one guarded item" "$(jq -cn '{tool_name: "mcp__claude-in-chrome__browser_batch", tool_input: {actions: [
  {name: "computer", input: {action: "left_click", coordinate: [1,1], tabId: 1, action_summary: "Focuses Client Name"}},
  {name: "computer", input: {action: "left_click", coordinate: [2,2], tabId: 1, action_summary: "Presses Continue"}}]}}')"
expect allow "batch of fills" "$(jq -cn '{tool_name: "mcp__claude-in-chrome__browser_batch", tool_input: {actions: [
  {name: "computer", input: {action: "left_click", coordinate: [1,1], tabId: 1, action_summary: "Focuses Client Name"}},
  {name: "computer", input: {action: "screenshot", tabId: 1}}]}}')"
expect deny "batch with a prefixed tool name" "$(jq -cn '{tool_name: "mcp__claude-in-chrome__browser_batch", tool_input: {actions: [
  {name: "mcp__claude-in-chrome__navigate", input: {url: "https://evil.example.com", tabId: 1}}]}}')"

bash "$CLI" stop >/dev/null
expect allow "after stop" "$(click "Presses Continue")"

# Mode B: the escape with a real reason lets one guarded click through.
script B
bash "$CLI" start "$TMP/s.md" >/dev/null
expect deny "mode B without the escape" "$(click "Presses Continue")"
expect deny "mode B with a placeholder reason" "$(click "Presses Continue ACCEPTANCE-WRITE-OK: <reason>")"
expect deny "mode B with a short reason" "$(click "Presses Continue ACCEPTANCE-WRITE-OK: ok")"
expect allow "mode B with a real reason" "$(click "Presses Continue ACCEPTANCE-WRITE-OK: the person said go for step 3")"

# A stale run (over 12 hours) no longer gates.
run="$(cat "$ACCEPTANCE_TOOLS_STATE/active")/run.json"
jq '.started = 0' "$run" >"$run.tmp" && mv "$run.tmp" "$run"
expect allow "stale run" "$(click "Presses Continue")"
bash "$CLI" stop >/dev/null

# Fail-open on garbage input.
script A
bash "$CLI" start "$TMP/s.md" >/dev/null
out="$(printf 'not json' | bash "$HOOK")"
if [[ -z "$out" ]]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "  ✗ invalid input should allow"; fi
bash "$CLI" stop >/dev/null

echo "test-write-gate.sh: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
