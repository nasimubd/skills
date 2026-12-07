#!/usr/bin/env bash
# war-room SessionStart hook. Runs for every Claude Code session, so it is cheap and
# silent outside a war-room item's folder. Inside one it (1) links the session to the
# item, so `war-room open` resumes the newest conversation, and (2) adds the item's
# handoff as context, labelled as notes. Fails open: any problem means no output and
# exit 0, never a blocked session.
input=$(cat 2>/dev/null || true)
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
state=${WAR_ROOM_STATE_DIR:-$HOME/.local/state/war-room}

main() {
  [ -s "$state/journal.jsonl" ] || return 0            # no war room on this machine
  command -v jq >/dev/null 2>&1 || return 0
  local sid cwd src ctx
  sid=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null) || return 0
  cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null) || return 0
  src=$(printf '%s' "$input" | jq -r '.source // empty' 2>/dev/null) || src=""
  [ -n "$sid" ] && [ -n "$cwd" ] || return 0
  bash "$here/scripts/war-room.sh" link "$sid" "$cwd" "$src" >/dev/null 2>&1 || true
  ctx=$(bash "$here/scripts/war-room.sh" brief --format context --session "$sid" --cwd "$cwd" 2>/dev/null) || return 0
  [ -n "$ctx" ] || return 0
  jq -cn --arg c "$ctx" '{hookSpecificOutput:{hookEventName:"SessionStart", additionalContext:$c}}'
}
main || true
exit 0
