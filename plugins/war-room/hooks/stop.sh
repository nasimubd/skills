#!/usr/bin/env bash
# war-room Stop hook. Runs after every Claude turn, so the first check returns at once
# unless `war-room close` has asked some session for its handoff. Then, and only then,
# the reply is handed to `war-room capture`, which stores it if this session's item is
# the one that was asked. Fails open: always exit 0, never blocks.
input=$(cat 2>/dev/null || true)
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
state=${WAR_ROOM_STATE_DIR:-$HOME/.local/state/war-room}

main() {
  ls "$state/pending/"*.json >/dev/null 2>&1 || return 0     # nothing was requested
  command -v jq >/dev/null 2>&1 || return 0
  local sid cwd msg tp tmp
  sid=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null) || return 0
  cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null) || return 0
  msg=$(printf '%s' "$input" | jq -r '.last_assistant_message // empty' 2>/dev/null) || msg=""
  if [ -z "$msg" ]; then
    # Fallback for builds without last_assistant_message: the last assistant text in the
    # transcript. Its format is internal to Claude Code, so this is best effort only.
    tp=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null) || tp=""
    [ -f "$tp" ] && msg=$(tail -n 50 "$tp" | jq -R 'fromjson? | select(.type == "assistant") | [.message.content[]? | select(.type == "text") | .text] | join("\n")' 2>/dev/null | jq -rs 'map(select(length > 0)) | last // empty' 2>/dev/null)
  fi
  [ -n "$msg" ] || return 0
  tmp=$(mktemp "${TMPDIR:-/tmp}/war-room-capture.XXXXXX") || return 0
  printf '%s' "$msg" >"$tmp"
  bash "$here/scripts/war-room.sh" capture --session "$sid" --cwd "$cwd" --message-file "$tmp" >/dev/null 2>&1 || true
  rm -f "$tmp"
}
main || true
exit 0
