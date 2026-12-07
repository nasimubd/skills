#!/usr/bin/env bash
# war-room: the plugin's command. bin/war-room execs this file.
# Exit codes: 0 ok, 1 runtime error, 2 usage, 3 gate refused.
set -euo pipefail

WR_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
export WR_ROOT
for f in core observe terminal summaries commands setup; do
  # shellcheck source=/dev/null
  . "$WR_ROOT/lib/$f.sh"
done

usage() {
  cat <<'EOF'
war-room: turn iTerm2 into a war room for your Claude Code work.

Items (one folder + one Claude conversation each)
  war-room add --lane live|sup|wip|bl|low --title TEXT [--path DIR] [--due YYYY-MM-DD] [--tracker URL]
  war-room note [ID|here] --next TEXT [--waiting TEXT] [--risk TEXT]
  war-room move ID LANE        war-room done ID        war-room list

The shift
  war-room close               end of shift: Claude writes a plain-English handoff per item
  war-room brief               where everything stands      war-room brief --format item --item ID
  war-room plan                what `open` would create (changes nothing)
  war-room open                open the war room in iTerm2 (safe to run twice)

Setup and checks
  war-room setup [config|python|profile|font|shim]       war-room health
  war-room scan DIR            read-only survey of the git checkouts in DIR
EOF
}

cmd=${1:-}
[ $# -gt 0 ] && shift
case $cmd in
  add) cmd_add "$@" ;;
  note) cmd_note "$@" ;;
  move) cmd_move "$@" ;;
  done) cmd_done "$@" ;;
  list) cmd_list ;;
  close) cmd_close "$@" ;;
  brief) cmd_brief "$@" ;;
  plan) cmd_plan ;;
  open) cmd_open ;;
  enter) cmd_enter "$@" ;;
  capture) cmd_capture "$@" ;;
  link) cmd_link "$@" ;;
  setup) cmd_setup "$@" ;;
  health) cmd_health ;;
  scan) cmd_scan "$@" ;;
  -h|--help|help|"") usage ;;
  *) usage >&2; exit 2 ;;
esac
