#!/usr/bin/env bash
# `war-room enter` (what a tab runs), setup steps, health's three states, the manifest.
. "$(dirname "$0")/harness.bash"
a=$(make_repo login)
"$WR" add --lane sup --path "$a" --title "#1042 Login timeout" >/dev/null
ia=$(id_for "$a"); ua=$(session_of "$ia")

out=$("$WR" enter "$ia" 2>"$T_TMP/card.txt")
check "enter prints a new conversation's command when none is saved" test "$out" = "claude --session-id $ua --name sup-1042-login-timeout"
contains "enter writes the card to the terminal, not to stdout" "$(cat "$T_TMP/card.txt")" "#1042 Login timeout"
give_transcript "$ua"
check "enter resumes by id once a conversation is saved" test "$("$WR" enter "$ia" 2>/dev/null)" = "claude --resume $ua"
contains "the brief tab gets the brief" "$("$WR" enter brief 2>&1)" "Needs you first"
expect_code 2 "enter refuses a bad id" "$WR" enter "wr-xyz"
expect_code 2 "enter refuses an unknown item" "$WR" enter "wr-00000000"

# setup: status changes nothing; each step is idempotent and private where it should be.
before=$(find "$T_TMP" -newer "$WAR_ROOM_STATE_DIR/journal.jsonl" -type f | wc -l)
contains "setup lists the steps" "$("$WR" setup)" "war-room setup python"
check "setup status changes nothing" test "$(find "$T_TMP" -newer "$WAR_ROOM_STATE_DIR/journal.jsonl" -type f | wc -l)" = "$before"
"$WR" setup config >/dev/null
check "config written, private" test "$(stat -f %Lp "$WAR_ROOM_CONFIG_DIR/config.json")" = 600
check "config has the defaults" jq -e '.wip_limit == 5 and .summaries == "on" and .summary_model == "haiku"' "$WAR_ROOM_CONFIG_DIR/config.json"
jq '.wip_limit = 3' "$WAR_ROOM_CONFIG_DIR/config.json" >"$T_TMP/c" && mv "$T_TMP/c" "$WAR_ROOM_CONFIG_DIR/config.json"
contains "setup config leaves an existing file alone" "$("$WR" setup config)" "unchanged"
contains "settings are read from the config" "$("$WR" brief)" "your limit is 3"
"$WR" setup profile >/dev/null
check "profile installed" jq -e '.Profiles[0].Name == "War Room" and .Profiles[0]["Normal Font"] == "SFMono-Regular 15"' "$WAR_ROOM_PROFILE_DIR/war-room.json"
contains "profile install is idempotent" "$("$WR" setup profile)" "unchanged"
"$WR" setup shim >/dev/null
check "shim is executable" test -x "$WAR_ROOM_SHIM_DIR/war-room"
contains "shim runs the plugin" "$(HOME="$T_TMP" "$WAR_ROOM_SHIM_DIR/war-room" --help)" "turn iTerm2 into a war room"
mkdir -p "$T_TMP/fontsrc"; : >"$T_TMP/fontsrc/SF-Mono-Regular.otf"; : >"$T_TMP/fontsrc/Other.otf"
out=$(WAR_ROOM_FONT_SOURCE="$T_TMP/fontsrc" "$WR" setup font)
case $out in
  *unchanged*) pass ;;   # SF Mono is already usable on this machine
  *) check "only SF Mono files are copied" test -f "$WAR_ROOM_FONT_DIR/SF-Mono-Regular.otf" -a ! -f "$WAR_ROOM_FONT_DIR/Other.otf" ;;
esac
expect_code 2 "unknown setup step is a usage error" "$WR" setup everything

# health: three states, exit 1 only when broken.
echo '[{"sessionId":"x","cwd":"/a","name":"n","status":"idle","kind":"interactive"}]' >"$FAKE_CLAUDE_JSON"
h=$("$WR" health 2>&1 || true)
contains "health: Claude contract ok" "$h" "expected fields present"
contains "health: a missing part is 'not configured', not a failure" "$(WAR_ROOM_PROFILE_DIR="$T_TMP/none" "$WR" health 2>&1 || true)" "not configured  War Room profile"
expect_code 0 "health exits 0 with nothing broken" "$WR" health
echo '[{"id":"x","dir":"/a"}]' >"$FAKE_CLAUDE_JSON"
contains "health: a changed shape is reported broken" "$("$WR" health 2>&1 || true)" "changed shape"
expect_code 1 "health exits 1 when broken" "$WR" health
contains "the brief degrades instead of failing" "$("$WR" brief)" "Claude sessions: broken"
echo '[]' >"$FAKE_CLAUDE_JSON"

# Manifest and scripts.
check "plugin.json has no version key" jq -e 'has("version") | not' "$T_ROOT/plugin.json"
check "profile JSON is valid" jq -e '.Profiles | length == 1' "$T_ROOT/profiles/war-room.json"
check "Python scripts compile" /usr/bin/python3 -I -c "import ast, sys; [ast.parse(open(p).read()) for p in sys.argv[1:]]" "$T_ROOT/scripts/iterm-groups.py" "$T_ROOT/scripts/iterm-tabs.py"
check "AppleScript compiles" osacompile -o "$T_TMP/x.scpt" "$T_ROOT/scripts/iterm-windows.applescript"
check "bin/war-room is executable" test -x "$T_ROOT/bin/war-room"
finish
