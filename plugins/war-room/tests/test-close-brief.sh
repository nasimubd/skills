#!/usr/bin/env bash
# End of shift writes a handoff per item from facts plus whose words count; the brief
# reads them back in plain words, wrapped to the window.
. "$(dirname "$0")/harness.bash"
export WAR_ROOM_SUMMARIES=off
a=$(make_repo api); b=$(make_repo web)
"$WR" add --lane live --path "$a" --title "Billing export" --due 2027-03-09 >/dev/null
"$WR" add --lane low --path "$b" --title "Readme cleanup" >/dev/null
ia=$(id_for "$a"); ib=$(id_for "$b")
"$WR" note "$ia" --next "Run the dry run on the staging copy" --risk "Finance sign-off may slip" >/dev/null
echo change >"$a/file.txt"

out=$("$WR" close)
contains "close names the item with no next step" "$out" "$ib"
check "a handoff for each item" test -f "$WAR_ROOM_STATE_DIR/handoffs/$ia.json" -a -f "$WAR_ROOM_STATE_DIR/handoffs/$ib.json"
check "handoff file is private (600)" test "$(stat -f %Lp "$WAR_ROOM_STATE_DIR/handoffs/$ia.json")" = 600
check "handoff records git facts" jq -e '.git.dirty == 1 and .git.state == "ok"' "$WAR_ROOM_STATE_DIR/handoffs/$ia.json"
check "handoff says the person wrote the words" jq -e '.provenance.words == "person"' "$WAR_ROOM_STATE_DIR/handoffs/$ia.json"
check "snapshot written" jq -e '.items | length == 2' "$WAR_ROOM_STATE_DIR/snapshot.json"

commit_in "$a" "Add export dry-run flag"
brief=$("$WR" brief)
contains "brief shows the lane" "$brief" "GO-LIVE"
contains "brief shows the next step" "$brief" "Run the dry run on the staging copy"
contains "brief flags the missing next step in plain words" "$brief" "— no next step yet"
card=$("$WR" brief --format item --item "$ia")
contains "card shows what happened since" "$card" "1 new commit since you left"
contains "card shows the risk" "$card" "Finance sign-off may slip"
contains "card says there is no summary yet" "$card" "No summary yet"

w=$(COLUMNS=100 "$WR" brief | jq -R length | sort -n | tail -1)
check "brief lines wrap to the text column (longest $w)" test "$w" -le 92
w=$(COLUMNS=100 "$WR" brief --format item --item "$ia" | jq -R length | sort -n | tail -1)
check "card lines wrap to the text column (longest $w)" test "$w" -le 92

"$WR" close >/dev/null
check "next step carried over when nothing new was written" \
  jq -e '.carried_from != null and .next == "Run the dry run on the staging copy"' "$WAR_ROOM_STATE_DIR/handoffs/$ia.json"

# Regression: a note in the same second as the previous close still counts (journal order, not clock).
"$WR" close >/dev/null; "$WR" note "$ib" --next "Same-second note" >/dev/null; "$WR" close >/dev/null
check "note right after a close is used" jq -e '.next == "Same-second note" and .carried_from == null' "$WAR_ROOM_STATE_DIR/handoffs/$ib.json"

# Over the WIP limit, the brief says so.
for n in 1 2 3 4 5; do r=$(make_repo wip$n); "$WR" add --lane wip --path "$r" --title "Work $n" >/dev/null; done
contains "WIP limit warning" "$("$WR" brief)" "your limit is 5. Park one"
WAR_ROOM_WIP_LIMIT=9 "$WR" brief | grep -q "your limit is 9" && pass || fail "WIP limit from settings"

# An empty war room closes cleanly.
WAR_ROOM_STATE_DIR="$T_TMP/empty" "$WR" close | grep -q "No items" && pass || fail "empty close is friendly"
finish
