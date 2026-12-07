#!/usr/bin/env bash
# Items: names and folders that could inject commands are refused before they reach a
# terminal; add, move, done and list behave; add continues the conversation already open.
. "$(dirname "$0")/harness.bash"
repo=$(make_repo okrepo)

expect_code 2 "unknown lane refused" "$WR" add --lane urgent --path "$repo" --title t
expect_code 2 "relative path refused" "$WR" add --lane wip --path okrepo --title t
expect_code 2 "path with ; refused" "$WR" add --lane wip --path "$repo;touch /tmp/x" --title t
expect_code 2 "path with \$( refused" "$WR" add --lane wip --path "$repo\$(id)" --title t
expect_code 2 "path with a space refused" "$WR" add --lane wip --path "$repo x" --title t
expect_code 2 "path with newline refused" "$WR" add --lane wip --path "$repo
id" --title t
expect_code 2 "path with .. refused" "$WR" add --lane wip --path "$repo/../okrepo" --title t
expect_code 2 "path with a non-ASCII letter refused" "$WR" add --lane wip --path "${repo}é" --title t
expect_code 2 "session name with ; refused" "$WR" add --lane wip --path "$repo" --title t --name "x; rm -rf ~"
expect_code 2 "uppercase session name refused" "$WR" add --lane wip --path "$repo" --title t --name "Sup-X"
expect_code 2 "bad due date refused" "$WR" add --lane live --path "$repo" --title t --due "next friday"
expect_code 2 "non-https tracker refused" "$WR" add --lane wip --path "$repo" --title t --tracker "javascript:alert(1)"
expect_code 2 "bad session id refused" "$WR" add --lane wip --path "$repo" --title t --session "not-a-uuid"
expect_code 2 "missing title refused" "$WR" add --lane wip --path "$repo"
expect_code 0 "valid item accepted" "$WR" add --lane wip --path "$repo" --title "Fix the \$(touch $T_TMP/pwned) bug"
expect_code 3 "same folder twice refused (gate)" "$WR" add --lane sup --path "$repo" --title again

contains "title kept as plain text" "$("$WR" list)" '$(touch'
check "title was never executed" test ! -e "$T_TMP/pwned"
r2=$(make_repo esc)
"$WR" add --lane bl --path "$r2" --title "$(printf 'Line one\nLine two \033[31mred')" >/dev/null
lacks "control characters stripped from the title" "$("$WR" list)" $'\033'

# The session name is derived from lane and title, ASCII only.
r3=$(make_repo named)
"$WR" add --lane sup --path "$r3" --title "#1042 Login Times Out" >/dev/null
check "derived session name is lowercase kebab-case" sh -c "jq -R 'fromjson?' '$WAR_ROOM_STATE_DIR/journal.jsonl' | jq -se 'map(select(.type == \"item.added\"))[-1].data.name == \"sup-1042-login-times-out\"'"

# add continues the Claude conversation already open in that folder.
r4=$(make_repo open-session)
printf '[{"sessionId":"11111111-2222-3333-4444-555555555555","cwd":"%s","name":"x","status":"idle","kind":"interactive"}]' "$r4" >"$FAKE_CLAUDE_JSON"
"$WR" add --lane wip --path "$r4" --title "Ongoing" >/dev/null
i4=$(id_for "$r4")
check "add links the conversation open in the folder" test "$(session_of "$i4")" = 11111111-2222-3333-4444-555555555555
echo '[]' >"$FAKE_CLAUDE_JSON"

# move, done, list, and add from the current folder
id=$(id_for "$repo")
expect_code 0 "move to backlog" "$WR" move "$id" bl
contains "list shows the new lane" "$("$WR" list)" "$id  active  bl"
expect_code 2 "move to an unknown lane refused" "$WR" move "$id" someday
expect_code 0 "done" "$WR" "done" "$id"
contains "done items are listed as done" "$("$WR" list)" "$id  done"
r5=$(make_repo here)
( cd "$r5" && "$WR" add --lane low --title "From this folder" >/dev/null )
check "add without --path uses the current folder" test -n "$(id_for "$r5")"
expect_code 2 "unknown command is a usage error" "$WR" frobnicate
finish
