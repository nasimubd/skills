#!/usr/bin/env bash
# Opening: plan first, then ensure-not-create. Fallback windows per lane and tab groups.
# Only the plugin's own command and a validated item id are ever typed into a tab.
. "$(dirname "$0")/harness.bash"
a=$(make_repo login); b=$(make_repo export); c=$(make_repo search); d=$(make_repo darkmode)
"$WR" add --lane sup --path "$a" --title "#1042 Login timeout" >/dev/null
"$WR" add --lane sup --path "$b" --title "#1077 Export fails" >/dev/null
"$WR" add --lane wip --path "$c" --title "Search filters" >/dev/null
"$WR" add --lane bl --path "$d" --title "Dark mode" >/dev/null
ia=$(id_for "$a"); ib=$(id_for "$b"); ic=$(id_for "$c"); id=$(id_for "$d")
ua=$(session_of "$ia")

# --- fallback: one window per lane ------------------------------------------------------
plan=$("$WR" plan)
contains "plan proposes the brief window" "$plan" "+ window  brief"
contains "plan proposes each tab" "$plan" "+ tab  sup  $ib"
check "plan changes nothing" test ! -s "$FAKE_ITERM_STATE"

"$WR" open >/dev/null
check "a brief window plus one window per lane (sup, wip, bl)" test "$(grep -c '\[new-window\]' "$FAKE_LOG")" = 4
check "the second support ticket joins the support window" test "$(grep -c '\[new-tab\]' "$FAKE_LOG")" = 1
sup_w=$(awk -F'\t' -v t="$ia" '$2 == t {print $1}' "$FAKE_ITERM_STATE")
check "both support tickets share one window" test "$(awk -F'\t' -v t="$ib" '$2 == t {print $1}' "$FAKE_ITERM_STATE")" = "$sup_w"
log=$(cat "$FAKE_LOG")
contains "the folder is shell-quoted" "$log" "cd $(printf '%q' "$a") &&"
contains "the tab runs war-room enter with the item id" "$log" "enter $ia)\""
contains "the resume command is pushed onto the prompt (zsh)" "$log" 'print -z -- "$('
lacks "titles never reach the terminal" "$log" "Login timeout"
lacks "the session id never reaches the terminal" "$log" "$ua"

: >"$FAKE_LOG"; "$WR" open >/dev/null
check "second click creates nothing" test "$(grep -c 'new-' "$FAKE_LOG")" = 0

: >"$FAKE_ITERM_STATE"; rm -f "$FAKE_ITERM_STATE.n"
expect_code 1 "open reports a failed tab" env FAKE_OSA_FAIL_TAG="$ib" "$WR" open
check "the other tabs were still created" test "$(grep -c 'wr-' "$FAKE_ITERM_STATE")" = 3
contains "the failure is journaled" "$(cat "$WAR_ROOM_STATE_DIR/journal.jsonl")" '"result":"failed"'

# Non-zsh shells get the command shown, not typed.
: >"$FAKE_ITERM_STATE"; : >"$FAKE_LOG"
SHELL=/bin/bash "$WR" open >/dev/null
lacks "no print -z for other shells" "$(cat "$FAKE_LOG")" "print -z"

# --- tab groups (Python API) ------------------------------------------------------------
export WAR_ROOM_BACKEND=groups
: >"$FAKE_LOG"
out=$("$WR" plan)
contains "groups plan is a plan" "$out" "plan only, nothing changed"
"$WR" open >/dev/null
L="$FAKE_LOG.layout"
check "one group per lane with items, in lane order" jq -e '[.lanes[] | select(.items | length > 0) | .lane] == ["sup","wip","bl"]' "$L"
check "support holds both tickets" jq -e '[.lanes[] | select(.lane == "sup") | .items[].tag] | length == 2' "$L"
check "backlog and low priority start folded" jq -e '[.lanes[] | select(.collapsed) | .lane] == ["bl","low"]' "$L"
check "each tab opens in its folder (not typed)" jq -e --arg a "$a" '[.lanes[].items[] | select(.dir == $a)] | length == 1' "$L"
check "typed lines carry no folder" jq -e --arg a "$a" '[.lanes[].items[].line | select(contains($a))] | length == 0' "$L"
check "typed lines are war-room enter + item id" jq -e '[.lanes[].items[] | . as $i | ($i.line | contains("enter " + $i.tag))] | all' "$L"
check "lane colours are the Okabe-Ito palette" jq -e '[.lanes[] | select(.lane == "sup") | .rgb] == [[213,94,0]]' "$L"
check "titles travel as data for the tab title" jq -e '[.lanes[].items[].title] | index("#1042 Login timeout") != null' "$L"
check "the Brief tab comes first" jq -e '.brief.tag == "brief" and (.brief.line | contains("enter brief"))' "$L"
check "no profile named until it is installed" jq -e '.profile == ""' "$L"
"$WR" setup profile >/dev/null; "$WR" open >/dev/null
check "the War Room profile is used once installed" jq -e '.profile == "War Room"' "$L"
finish
