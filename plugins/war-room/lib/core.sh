#!/usr/bin/env bash
# war-room core: paths, settings, validation, the journal, atomic writes, timeouts.
# Sourced by scripts/war-room.sh. bash 3.2 (macOS /bin/bash): no associative arrays,
# no mapfile, no ${x,,}, and no [a-z] ranges in validation (locale-dependent on macOS).

WR_CONFIG_DIR="${WAR_ROOM_CONFIG_DIR:-$HOME/.config/war-room}"
WR_STATE_DIR="${WAR_ROOM_STATE_DIR:-$HOME/.local/state/war-room}"
WR_DATA_DIR="${WAR_ROOM_DATA_DIR:-$HOME/.local/share/war-room}"
WR_CONFIG="$WR_CONFIG_DIR/config.json"
WR_JOURNAL="$WR_STATE_DIR/journal.jsonl"
WR_LOCK="$WR_STATE_DIR/journal.lock"
WR_HANDOFF_DIR="$WR_STATE_DIR/handoffs"
WR_SUMMARY_DIR="$WR_STATE_DIR/summaries"
WR_PENDING_DIR="$WR_STATE_DIR/pending"
WR_SNAPSHOT="$WR_STATE_DIR/snapshot.json"
WR_PROJECTS_DIR="${WAR_ROOM_PROJECTS_DIR:-$HOME/.claude/projects}"
WR_CLAUDE_SETTINGS="${WAR_ROOM_CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
WR_CLAUDE="${WAR_ROOM_CLAUDE:-claude}"
WR_OSASCRIPT="${WAR_ROOM_OSASCRIPT:-osascript}"
WR_PROFILE_DIR="${WAR_ROOM_PROFILE_DIR:-$HOME/Library/Application Support/iTerm2/DynamicProfiles}"
WR_PROFILE_FILE="$WR_PROFILE_DIR/war-room.json"
WR_LANES="live sup wip bl low"

die() { local code=$1; shift; printf 'war-room: %s\n' "$*" >&2; exit "$code"; }

# Settings: ~/.config/war-room/config.json, then environment overrides, then defaults.
setting() { # setting KEY DEFAULT
  local v=""
  [ -f "$WR_CONFIG" ] && v=$(jq -r --arg k "$1" '.[$k] // empty | tostring' "$WR_CONFIG" 2>/dev/null || true)
  printf '%s' "${v:-$2}"
}
wip_limit() { local v; v=${WAR_ROOM_WIP_LIMIT:-$(setting wip_limit 5)}; [[ $v =~ ^[0123456789]+$ ]] || v=5; echo "$v"; }
summaries_on() { [ "${WAR_ROOM_SUMMARIES:-$(setting summaries on)}" = on ]; }
summary_model() { local m; m=${WAR_ROOM_SUMMARY_MODEL:-$(setting summary_model haiku)}; valid_word "$m" || m=haiku; echo "$m"; }
summary_wait() { local v; v=${WAR_ROOM_SUMMARY_WAIT:-$(setting summary_wait_seconds 150)}; [[ $v =~ ^[0123456789]+$ ]] || v=150; echo "$v"; }
wr_python() { echo "${WAR_ROOM_PYTHON:-$(setting python "$WR_DATA_DIR/venv/bin/python")}"; }

ensure_state() {
  ( umask 077; mkdir -p "$WR_STATE_DIR" "$WR_HANDOFF_DIR" "$WR_SUMMARY_DIR" "$WR_PENDING_DIR" )
  chmod 700 "$WR_STATE_DIR" "$WR_HANDOFF_DIR" "$WR_SUMMARY_DIR" "$WR_PENDING_DIR"
}

now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }
rand_hex() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }

# ---------------------------------------------------------------------------
# Validation. Every value that can reach a shell, AppleScript, a tab or a file
# name passes one of these first. Refusing is safer than escaping. Character
# sets are spelled out: [a-z] ranges are locale-dependent on macOS.
# ---------------------------------------------------------------------------
WR_HEX='0123456789abcdef'
WR_LOW='abcdefghijklmnopqrstuvwxyz'
WR_UP='ABCDEFGHIJKLMNOPQRSTUVWXYZ'
WR_DIG='0123456789'
re_item="^wr-[$WR_HEX]{8}\$"
re_uuid="^[$WR_HEX]{8}-[$WR_HEX]{4}-[$WR_HEX]{4}-[$WR_HEX]{4}-[$WR_HEX]{12}\$"
re_path="^/[$WR_UP$WR_LOW$WR_DIG._/@+,=-]+\$"
re_date="^[$WR_DIG]{4}-[$WR_DIG]{2}-[$WR_DIG]{2}\$"
re_slug="^[$WR_LOW$WR_DIG][$WR_LOW$WR_DIG-]{0,40}\$"
re_sha="^[$WR_HEX]{4,40}\$"
re_word="^[$WR_UP$WR_LOW$WR_DIG._-]{1,64}\$"
re_url="^https://[$WR_UP$WR_LOW$WR_DIG./?=_%:#&~+-]+\$"

valid_item() { [[ ${1:-} =~ $re_item ]]; }
valid_uuid() { [[ ${1:-} =~ $re_uuid ]]; }
valid_path() { [[ ${1:-} =~ $re_path ]] && [[ $1 != *..* ]]; }
valid_slug() { [[ ${1:-} =~ $re_slug ]]; }
valid_word() { [[ ${1:-} =~ $re_word ]]; }
valid_date() { [[ ${1:-} =~ $re_date ]]; }
valid_url() { [[ ${1:-} =~ $re_url ]]; }
valid_lane() { case ${1:-} in live|sup|wip|bl|low) return 0 ;; *) return 1 ;; esac; }

# Strip control characters (newline and ESC included) and cap the length in characters.
clean_text() { LC_ALL=C tr -d '\000-\037\177' | cut -c1-"${1:-200}"; }

lane_label() {
  case $1 in
    live) echo "GO-LIVE" ;; sup) echo "SUPPORT" ;; wip) echo "IN PROGRESS" ;;
    bl) echo "BACKLOG" ;; low) echo "LOW PRIORITY" ;; brief) echo "BRIEF" ;; *) return 1 ;;
  esac
}
# Okabe-Ito colour-blind-safe palette for tab and group colours. The lane is always
# also written in words: colour is never the only signal.
lane_rgb() {
  case $1 in
    sup) echo "213 94 0" ;; live) echo "230 159 0" ;; wip) echo "0 114 178" ;;
    bl) echo "86 180 233" ;; low) echo "153 153 153" ;; *) echo "0 158 115" ;;
  esac
}

# Run a command with a time limit; macOS has no timeout(1). Note: a backgrounded
# command reads /dev/null as stdin, so pass input as a file, never through a pipe.
with_timeout() {
  local secs=$1; shift
  "$@" &
  local pid=$!
  ( sleep "$secs"; kill -TERM "$pid" 2>/dev/null ) >/dev/null 2>&1 &
  local watcher=$! rc=0
  wait "$pid" || rc=$?
  kill "$watcher" 2>/dev/null || true
  wait "$watcher" 2>/dev/null || true
  return "$rc"
}

# ---------------------------------------------------------------------------
# Journal: append-only JSONL of the facts war-room owns. One writer at a time
# (lockf ships with macOS). Readers skip a torn last line with fromjson?.
# Order is the position in the journal, never the clock: two events in the
# same second must still have a defined order.
# ---------------------------------------------------------------------------
journal_append() { # TYPE ITEM DATA-JSON
  local type=$1 item=$2 data=${3:-'{}'} line
  ensure_state
  line=$(jq -cn --arg id "ev-$(rand_hex 6)" --arg ts "$(now_utc)" --arg type "$type" \
    --arg item "$item" --argjson data "$data" \
    '{v:1, id:$id, ts:$ts, type:$type, item:(if $item == "" then null else $item end), data:$data}')
  ( umask 077; lockf -k -t 5 "$WR_LOCK" /bin/sh -c 'printf "%s\n" "$1" >> "$2"' sh "$line" "$WR_JOURNAL" ) \
    || die 1 "could not append to the journal (lock busy for 5s, or disk error)"
}

fold_state() {
  if [ ! -s "$WR_JOURNAL" ]; then
    echo '{"items":{},"notes":{},"last_close":null,"last_close_seq":0,"summary_seq":{},"bad_lines":0}'
    return
  fi
  local total
  total=$(awk 'END {print NR}' "$WR_JOURNAL")
  jq -R 'fromjson?' "$WR_JOURNAL" | jq -s --argjson total "$total" '
    length as $parsed
    | reduce .[] as $e ({items:{}, notes:{}, last_close:null, last_close_seq:0, summary_seq:{}, seen:{}, good:0};
      if .seen[$e.id] then . else (.seen[$e.id] = true | .good += 1 | .good as $seq |
        if   $e.type == "item.added"      then .items[$e.item] = ($e.data + {id:$e.item, active:true, added:$e.ts})
        elif $e.type == "item.lane"       then .items[$e.item].lane = $e.data.lane
        elif $e.type == "item.session"    then .items[$e.item].session = $e.data.session
        elif $e.type == "item.done"       then .items[$e.item].active = false
        elif $e.type == "note.recorded"   then .notes[$e.item] = ($e.data + {ts:$e.ts, seq:$seq})
        elif $e.type == "summary.written" then .summary_seq[$e.item] = $seq
        elif $e.type == "shift.closed"    then .last_close = $e.ts | .last_close_seq = $seq
        else . end) end)
    | .bad_lines = ($total - $parsed) | del(.seen, .good)'
}

# Active item ids, ordered by lane (go-live first) and then by when they were added.
active_ids() {
  jq -r '.items | to_entries | map(.value | select(.active))
    | sort_by(({"live":1,"sup":2,"wip":3,"bl":4,"low":5}[.lane] // 9), .added) | .[].id'
}

item_json() { fold_state | jq -c --arg id "$1" '.items[$id] // empty'; }

atomic_write_json() { # DEST  (JSON on stdin)
  local dest=$1 tmp
  tmp=$(mktemp "$(dirname "$dest")/.tmp.XXXXXX")
  cat >"$tmp"
  if ! jq -e . "$tmp" >/dev/null 2>&1; then rm -f "$tmp"; die 1 "refusing to write invalid JSON to $dest"; fi
  chmod 600 "$tmp"
  mv -f "$tmp" "$dest"
}
