#!/usr/bin/env bash
# connector-gate.sh — PreToolUse hook on the Microsoft 365 connector's Teams chat-send
# tool (mcp__claude_ai_Microsoft_365__teams_send_chat_message).
#
# The connector posts whatever body it is given, under the user's name. This hook lets
# a send through only when the body is, byte for byte, one that `teams-commander send`
# prepared from a draft that still passes `verify`, to the chat recorded for that
# contact, once. The decision lives in `teams.sh hook-pre`, next to the rest of the
# gate, so the two cannot drift apart.
#
# The hook only ever denies. When the send is allowed it prints nothing, and the
# normal permission flow still applies: it never approves a send on the user's behalf.
#
# Escape: `teams-commander send <draft> <contact> --override "<reason, 10+ chars>"`
# prepares a body without the evidence check and records the reason in the ledger.
# (A marker inside the body would reach the recipient, so the escape lives here.)
#
# Fail-open: a hook that cannot read its input or run the gate allows the call rather
# than breaking the connector for everything else.

set -uo pipefail

src="${BASH_SOURCE[0]}"
while [[ -L "$src" ]]; do
  dir="$(cd "$(dirname "$src")" && pwd)"
  src="$(readlink "$src")"
  [[ "$src" == /* ]] || src="$dir/$src"
done
root="$(cd "$(dirname "$src")/.." && pwd)"

command -v jq >/dev/null 2>&1 || exit 0
input="$(cat)" || exit 0
jq -e . >/dev/null 2>&1 <<<"$input" || exit 0
out="$(bash "$root/scripts/teams.sh" hook-pre <<<"$input" 2>/dev/null)" || exit 0
[[ -n "$out" ]] && printf '%s\n' "$out"
exit 0
