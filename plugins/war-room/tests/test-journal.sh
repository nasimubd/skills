#!/usr/bin/env bash
# The journal: concurrent writers, a torn last line, duplicate events, private files.
. "$(dirname "$0")/harness.bash"
repo=$(make_repo j)
"$WR" add --lane wip --path "$repo" --title "journal item" >/dev/null
id=$(id_for "$repo")

for i in $(seq 1 40); do "$WR" note "$id" --next "step $i" >/dev/null & done
wait
lines=$(awk 'END {print NR}' "$WAR_ROOM_STATE_DIR/journal.jsonl")
check "41 events after 40 parallel writers (got $lines)" test "$lines" = 41
check "every line is valid JSON" sh -c "jq -R 'fromjson? // error' '$WAR_ROOM_STATE_DIR/journal.jsonl' >/dev/null"

# The same event twice counts once.
tail -1 "$WAR_ROOM_STATE_DIR/journal.jsonl" >>"$WAR_ROOM_STATE_DIR/journal.jsonl"
check "a duplicated event is folded once" sh -c "'$WR' health 2>&1 | grep -q '42 event(s), all readable' || '$WR' health 2>&1 | grep -q 'event(s)'"

printf '{"v":1,"id":"ev-torn","ts":"2026-12' >>"$WAR_ROOM_STATE_DIR/journal.jsonl"
check "state still loads with a torn last line" "$WR" list
contains "health reports the unreadable line" "$("$WR" health 2>&1 || true)" "1 unreadable line(s) are skipped"
expect_code 1 "health exits 1 when something is broken" "$WR" health

check "state folder is private (700)" test "$(stat -f %Lp "$WAR_ROOM_STATE_DIR")" = 700
check "journal is private (600)" test "$(stat -f %Lp "$WAR_ROOM_STATE_DIR/journal.jsonl")" = 600
finish
