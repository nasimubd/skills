#!/usr/bin/env bash
# Claude-written summaries (hybrid): open idle sessions write their own, captured by the
# Stop hook; others are summarised from a throwaway fork; the person's words still win.
. "$(dirname "$0")/harness.bash"
a=$(make_repo invoices); b=$(make_repo export); c=$(make_repo nothing-yet)
"$WR" add --lane sup --path "$a" --title "#1093 Wrong totals" >/dev/null
"$WR" add --lane sup --path "$b" --title "#1077 Export fails" >/dev/null
"$WR" add --lane wip --path "$c" --title "Fresh item" >/dev/null
ia=$(id_for "$a"); ib=$(id_for "$b"); ic=$(id_for "$c")
ua=$(session_of "$ia"); ub=$(session_of "$ib")
give_transcript "$ua"; give_transcript "$ub"

# Background path (windows backend: no tab to ask).
: >"$FAKE_LOG"; out=$("$WR" close)
check "summary written for an item with a conversation" test -f "$WAR_ROOM_STATE_DIR/summaries/$ia.json"
check "no summary for an item without one" test ! -f "$WAR_ROOM_STATE_DIR/summaries/$ic.json"
contains "close says which items had no conversation" "$out" "$ic: no Claude conversation yet"
log=$(cat "$FAKE_LOG")
contains "runs on a throwaway fork" "$log" "--resume $ua --fork-session --no-session-persistence"
contains "with no tools and no MCP servers" "$log" '--tools  --strict-mcp-config'
contains "with hooks disabled" "$log" 'disableAllHooks'
contains "with a JSON schema" "$log" '--json-schema'
contains "prompt separated from the tool list by --" "$log" ' -- War Room end-of-shift handoff'
contains "uses the summary model (haiku by default)" "$log" '--model haiku'
check "summary read from the 2.1.x array output" jq -e '.summary | startswith("We are fixing rounding")' "$WAR_ROOM_STATE_DIR/summaries/$ia.json"
check "summary file is private (600)" test "$(stat -f %Lp "$WAR_ROOM_STATE_DIR/summaries/$ia.json")" = 600
check "Claude's next step fills the handoff when the person wrote none" \
  jq -e '.next == "Round once on the invoice total" and .provenance.words == "claude" and .provenance.summary == "background"' "$WAR_ROOM_STATE_DIR/handoffs/$ia.json"
card=$("$WR" brief --format item --item "$ia")
contains "card shows the summary" "$card" "We are fixing rounding on invoices."
contains "card says Claude wrote it and asks for a check" "$card" "Check it before relying on it."

# The person's note wins over Claude.
"$WR" note "$ia" --next "Ask Finance which rounding rule applies" >/dev/null
"$WR" close >/dev/null
check "the person's next step beats Claude's" jq -e '.next == "Ask Finance which rounding rule applies" and .provenance.words == "person"' "$WAR_ROOM_STATE_DIR/handoffs/$ia.json"

# Old-style single object, non-JSON, and a failing Claude are all survivable.
printf '{"type":"result","result":"Sure: {\\"summary\\":\\"Object format works.\\",\\"next_step\\":\\"x\\",\\"waiting_on\\":\\"\\",\\"risk\\":\\"\\"}"}' >"$T_TMP/obj.json"
FAKE_CLAUDE_P_OUT="$T_TMP/obj.json" "$WR" close >/dev/null
check "summary pulled out of a text result" jq -e '.summary == "Object format works."' "$WAR_ROOM_STATE_DIR/summaries/$ia.json"
printf '{"result":"not json at all"}' >"$T_TMP/bad.json"
expect_code 0 "close survives a reply that is not JSON" env FAKE_CLAUDE_P_OUT="$T_TMP/bad.json" "$WR" close
expect_code 0 "close survives Claude failing" env FAKE_CLAUDE_P_FAIL=1 "$WR" close
check "a failed summary keeps the previous one" jq -e '.summary == "Object format works."' "$WAR_ROOM_STATE_DIR/summaries/$ia.json"

# In-session path (tab groups backend): idle sessions in War Room tabs write their own.
export WAR_ROOM_BACKEND=groups
printf '{"rows":[{"tag":"%s","job":"claude"},{"tag":"%s","job":"claude"}]}' "$ia" "$ib" >"$FAKE_TABS"
printf '[{"sessionId":"%s","cwd":"%s","status":"idle","kind":"interactive"},{"sessionId":"%s","cwd":"%s","status":"busy","kind":"interactive"}]' "$ua" "$a" "$ub" "$b" >"$FAKE_CLAUDE_JSON"
rm -f "$WAR_ROOM_STATE_DIR/summaries/$ia.json"
: >"$FAKE_LOG"
out=$(FAKE_REPLY='Here you go:
```json
{"summary":"Invoices round per line. We confirmed it on one invoice.","next_step":"Write the failing test","waiting_on":"Your approval","risk":""}
```' "$WR" close)
contains "the idle session was asked" "$out" "$ia: asked its open Claude session"
lacks "the busy session was not interrupted" "$(cat "$FAKE_LOG")" "sent to $ib"
contains "the request typed is war-room's fixed prompt" "$(cat "$FAKE_LOG")" "sent to $ia: War Room end-of-shift handoff"
check "the in-session reply became the summary" jq -e '.summary == "Invoices round per line. We confirmed it on one invoice." and .source == "in-session"' "$WAR_ROOM_STATE_DIR/summaries/$ia.json"
check "the request was cleared" test ! -f "$WAR_ROOM_STATE_DIR/pending/$ia.json"
contains "the busy one was summarised from a copy" "$out" "$ib: summarised from a copy"

# No reply in time: fall back to a copy.
out=$(WAR_ROOM_SUMMARY_WAIT=1 "$WR" close)
contains "no reply falls back to a copy" "$out" "$ia: no reply in time"
check "no request is left behind" sh -c "! ls '$WAR_ROOM_STATE_DIR/pending/'*.json >/dev/null 2>&1"

# Summaries off: no Claude call at all.
: >"$FAKE_LOG"; "$WR" close --no-summaries >/dev/null
lacks "close --no-summaries calls no model" "$(cat "$FAKE_LOG")" "claude -p"
finish
