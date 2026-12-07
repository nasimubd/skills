#!/usr/bin/env bash
# war-room commands: items, the end-of-shift close, the brief, entering a tab, open/plan.

# The active item whose session id or folder matches (a sub-folder of the item counts).
item_for() { # SESSION CWD → item id or nothing
  fold_state | jq -r --arg s "${1:-}" --arg c "${2:-}" '
    [.items[] | . as $it | select($it.active and (($it.session == $s and $s != "") or ($c != "" and ($it.path == $c or ($c | startswith($it.path + "/"))))))]
    | sort_by(.path | length) | last | .id // empty'
}

# ---------------------------------------------------------------------------
# Items
# ---------------------------------------------------------------------------
cmd_add() {
  local lane="" path="" title="" due="" tracker="" slug="" session="" claude
  while [ $# -gt 0 ]; do
    case $1 in
      --lane) lane=${2:-}; shift 2 ;; --path) path=${2:-}; shift 2 ;; --title) title=${2:-}; shift 2 ;;
      --due) due=${2:-}; shift 2 ;; --tracker) tracker=${2:-}; shift 2 ;; --name) slug=${2:-}; shift 2 ;;
      --session) session=${2:-}; shift 2 ;;
      *) die 2 "add: unknown option $1" ;;
    esac
  done
  [ -n "$path" ] || path=$(pwd -P)
  valid_lane "$lane" || die 2 "add: --lane must be one of: $WR_LANES (live = go-live, sup = support, wip = in progress, bl = backlog, low = low priority)"
  valid_path "$path" || die 2 "add: the folder must be an absolute path of letters, digits and . _ / @ + , = - only"
  [ -d "$path" ] || die 2 "add: $path is not a folder"
  title=$(printf '%s' "$title" | clean_text 80)
  [ -n "$title" ] || die 2 "add: --title is required"
  [ -z "$due" ] || valid_date "$due" || die 2 "add: --due must be YYYY-MM-DD"
  [ -z "$tracker" ] || valid_url "$tracker" || die 2 "add: --tracker must be an https URL"
  [ -n "$slug" ] || slug=$(printf '%s-%s' "$lane" "$title" | LC_ALL=C tr "$WR_UP" "$WR_LOW" | LC_ALL=C tr -cs "$WR_LOW$WR_DIG" '-' | sed 's/^-*//' | cut -c1-40 | sed 's/-*$//')
  valid_slug "$slug" || die 2 "add: could not make a session name from the title; pass --name"
  if fold_state | jq -e --arg p "$path" '.items[] | select(.active and .path == $p)' >/dev/null 2>&1; then
    die 3 "add: $path is already a war-room item (war-room list)"
  fi
  if [ -z "$session" ]; then
    # Carry on the conversation already open in this folder, if there is one.
    claude=$(observe_claude_all)
    session=$(printf '%s' "$claude" | jq -r --arg p "$path" '[.sessions[]? | select(.cwd == $p)] | last | .sessionId // empty')
  fi
  [ -n "$session" ] || session=$(uuidgen | LC_ALL=C tr "$WR_UP" "$WR_LOW")
  valid_uuid "$session" || die 2 "add: --session must be a Claude session id (a UUID)"
  local id; id="wr-$(rand_hex 4)"
  journal_append item.added "$id" "$(jq -cn --arg lane "$lane" --arg path "$path" --arg title "$title" \
    --arg due "$due" --arg tracker "$tracker" --arg slug "$slug" --arg s "$session" \
    '{lane:$lane, path:$path, title:$title, due:(if $due == "" then null else $due end),
      tracker:(if $tracker == "" then null else $tracker end), name:$slug, session:$s}')"
  printf 'added %s  [%s] %s\n  folder:          %s\n  Claude session:  %s\n' "$id" "$(lane_label "$lane")" "$title" "$path" "$session"
}

resolve_item() { # ID-or-"here"
  local id=${1:-}
  if [ "$id" = here ] || [ -z "$id" ]; then id=$(item_for "" "$(pwd -P)"); fi
  valid_item "$id" || die 2 "no war-room item here; pass an id like wr-1a2b3c4d (war-room list)"
  [ -n "$(item_json "$id")" ] || die 2 "no such item: $id"
  echo "$id"
}

cmd_note() {
  local id next="" blocked="" risk=""
  id=$(resolve_item "${1:-}"); [ $# -gt 0 ] && shift
  while [ $# -gt 0 ]; do
    case $1 in
      --next) next=${2:-}; shift 2 ;; --blocked|--waiting) blocked=${2:-}; shift 2 ;; --risk) risk=${2:-}; shift 2 ;;
      *) die 2 "note: unknown option $1" ;;
    esac
  done
  next=$(printf '%s' "$next" | clean_text 300); blocked=$(printf '%s' "$blocked" | clean_text 300); risk=$(printf '%s' "$risk" | clean_text 300)
  [ -n "$next$blocked$risk" ] || die 2 "note: give at least one of --next, --waiting, --risk"
  journal_append note.recorded "$id" "$(jq -cn --arg n "$next" --arg b "$blocked" --arg r "$risk" '{next:$n, blocked:$b, risk:$r, source:"person"}')"
  echo "noted for $id"
}

cmd_move() {
  local id lane
  id=$(resolve_item "${1:-}"); lane=${2:-}
  valid_lane "$lane" || die 2 "move: lane must be one of: $WR_LANES"
  journal_append item.lane "$id" "$(jq -cn --arg l "$lane" '{lane:$l}')"
  echo "$id moved to $(lane_label "$lane")"
}

cmd_done() {
  local id; id=$(resolve_item "${1:-}")
  journal_append item.done "$id" '{}'
  echo "$id is done and leaves the war room (its tab is not closed; close it when you like)"
}

cmd_list() {
  fold_state | jq -r '.items | to_entries | map(.value)
    | sort_by(({"live":1,"sup":2,"wip":3,"bl":4,"low":5}[.lane] // 9), .added) | .[]
    | "\(.id)  \(if .active then "active" else "done  " end)  \(.lane)\t\(.title)\t\(.path)"'
}

# ---------------------------------------------------------------------------
# The brief
# ---------------------------------------------------------------------------
assemble() { # [--item ID | --session UUID --cwd PATH]
  local only="" sid="" cwd="" state claude retention ids id it path uuid git tr ho sm head since items='[]'
  while [ $# -gt 0 ]; do
    case $1 in --item) only=$2; shift 2 ;; --session) sid=$2; shift 2 ;; --cwd) cwd=$2; shift 2 ;; *) die 2 "assemble: $1" ;; esac
  done
  if [ -n "$sid$cwd" ]; then only=$(item_for "$sid" "$cwd"); [ -n "$only" ] || only="wr-none"; fi
  state=$(fold_state); claude=$(observe_claude_all); retention=$(retention_days)
  ids=$(printf '%s' "$state" | active_ids)
  for id in $ids; do
    valid_item "$id" || continue
    if [ -n "$only" ] && [ "$id" != "$only" ]; then continue; fi
    it=$(printf '%s' "$state" | jq -c --arg id "$id" '.items[$id]')
    path=$(printf '%s' "$it" | jq -r .path); uuid=$(printf '%s' "$it" | jq -r .session)
    valid_path "$path" || continue
    git=$(observe_git "$path"); tr=$(transcript_info "$uuid")
    ho=null; [ -f "$WR_HANDOFF_DIR/$id.json" ] && ho=$(jq -c . "$WR_HANDOFF_DIR/$id.json" 2>/dev/null || echo null)
    sm=null; [ -f "$WR_SUMMARY_DIR/$id.json" ] && sm=$(jq -c . "$WR_SUMMARY_DIR/$id.json" 2>/dev/null || echo null)
    head=$(printf '%s' "$ho" | jq -r '.git.head // empty')
    since=$(changes_since "$path" "$head")
    items=$(jq -c --argjson it "$it" --argjson git "$git" --argjson tr "$tr" --argjson ho "$ho" --argjson sm "$sm" \
      --argjson since "$since" --argjson s "$(session_for "$claude" "$uuid" "$path")" \
      '. + [$it + {handoff:$ho, summary:$sm, since:$since, live:{git:$git, transcript:$tr, session:$s}}]' <<<"$items")
  done
  jq -cn --argjson items "$items" --argjson state "$state" --arg cs "$(printf '%s' "$claude" | jq -r .state)" \
    --argjson r "$retention" --argjson w "$(wip_limit)" \
    '{last_close:$state.last_close, claude_state:$cs, retention_days:$r, wip_limit:$w, items:$items}'
}

render() { # MODE COLOR(true|false)  (assembled JSON on stdin)
  local cols
  cols=$( { stty size </dev/tty; } 2>/dev/null | awk '{print $2}' || true)
  [[ ${cols:-} =~ ^[0123456789]+$ ]] || cols=${COLUMNS:-100}
  [[ $cols =~ ^[0123456789]+$ ]] || cols=100
  jq -r --arg mode "$1" --argjson now "$(date +%s)" --argjson color "$2" --argjson width "$cols" -f "$WR_ROOT/scripts/brief.jq"
}
color_for_stdout() { if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then echo true; else echo false; fi; }

cmd_brief() {
  local fmt=text only="" sid="" cwd="" a
  while [ $# -gt 0 ]; do
    case $1 in
      --format) fmt=${2:-}; shift 2 ;; --item) only=${2:-}; shift 2 ;;
      --session) sid=${2:-}; shift 2 ;; --cwd) cwd=${2:-}; shift 2 ;;
      *) die 2 "brief: unknown option $1" ;;
    esac
  done
  case $fmt in
    text) assemble | render text "$(color_for_stdout)" ;;
    item)
      only=$(resolve_item "$only")
      assemble --item "$only" | render item "$(color_for_stdout)" ;;
    context)
      # For the SessionStart hook: one item, plain facts, no Claude CLI call.
      { valid_uuid "$sid" || valid_path "$cwd"; } || return 0
      a=$(WR_SKIP_CLAUDE=1 assemble --session "$sid" --cwd "$cwd")
      [ "$(printf '%s' "$a" | jq '.items | length')" -gt 0 ] || return 0
      printf '%s' "$a" | render context false ;;
    *) die 2 "brief: --format must be text, item or context" ;;
  esac
}

# Runs inside a War Room tab. Writes the card to the terminal and prints the resume
# command on stdout, so the tab's line `print -z -- "$(war-room enter ID)"` puts it at
# the prompt for the person to run.
cmd_enter() {
  local id=${1:-} it lane rgb r g b uuid slug color=false
  if { exec 3>/dev/tty; } 2>/dev/null; then :; else exec 3>&2; fi
  [ -t 3 ] && [ -z "${NO_COLOR:-}" ] && color=true
  if [ "$id" = brief ]; then lane=brief
  else
    valid_item "$id" || die 2 "enter: bad item id"
    it=$(item_json "$id"); [ -n "$it" ] || die 2 "enter: no such item $id"
    lane=$(printf '%s' "$it" | jq -r .lane)
  fi
  rgb=$(lane_rgb "$lane"); r=${rgb%% *}; b=${rgb##* }; g=${rgb#* }; g=${g%% *}
  if [ -t 3 ]; then
    printf '\033[H\033[2J' >&3
    printf '\033]6;1;bg;red;brightness;%s\a\033]6;1;bg;green;brightness;%s\a\033]6;1;bg;blue;brightness;%s\a' "$r" "$g" "$b" >&3
  fi
  if [ "$id" = brief ]; then assemble | render text "$color" >&3; return 0; fi
  if [ "${SHELL##*/}" = zsh ]; then export WR_TYPED=1; else export WR_TYPED=0; fi
  assemble --item "$id" | render item "$color" >&3
  uuid=$(printf '%s' "$it" | jq -r .session); slug=$(printf '%s' "$it" | jq -r .name)
  resume_cmd "$uuid" "$slug"
}

resume_cmd() { # UUID SLUG → the command that continues (or starts) this item's conversation
  valid_uuid "$1" && valid_slug "$2" || return 1
  if [ "$(transcript_info "$1" | jq -r .exists)" = true ]; then printf 'claude --resume %s\n' "$1"
  else printf 'claude --session-id %s --name %s\n' "$1" "$2"; fi
}

# SessionStart hook: keep each item pointing at its conversation. Re-link only when
# the old link can no longer be the one meant: after /clear in that folder, or when a
# session starts there and the item has no saved conversation yet. A headless run or a
# resumed older conversation in the same folder never takes the item over.
cmd_link() { # SESSION CWD SOURCE
  local sid=${1:-} cwd=${2:-} src=${3:-} id cur
  valid_uuid "$sid" || return 0
  id=$(item_for "" "$cwd"); valid_item "$id" || return 0
  cur=$(item_json "$id" | jq -r '.session // empty')
  [ "$cur" = "$sid" ] && return 0
  case $src in
    clear) ;;
    startup) [ "$(transcript_info "$cur" | jq -r .exists)" = false ] || return 0 ;;
    *) return 0 ;;
  esac
  journal_append item.session "$id" "$(jq -cn --arg s "$sid" --arg prev "$cur" --arg src "$src" '{session:$s, previous:$prev, source:$src}')"
}

# ---------------------------------------------------------------------------
# End of shift
# ---------------------------------------------------------------------------
cmd_close() {
  local state claude ids id it path uuid git tr note session prev sm fresh ho n=0 missing=""
  [ "${1:-}" = --no-summaries ] && export WAR_ROOM_SUMMARIES=off
  ensure_state
  state=$(fold_state); claude=$(observe_claude_all)
  ids=$(printf '%s' "$state" | active_ids)
  [ -n "$ids" ] || { echo "No items in the war room yet. Add one with: war-room add --lane sup --title \"...\""; return 0; }
  if summaries_on; then
    echo "Writing plain-English summaries with Claude (model $(summary_model) for copies)…"
    summarize_all "$state" "$claude"
    state=$(fold_state)
  fi
  for id in $ids; do
    valid_item "$id" || continue
    it=$(printf '%s' "$state" | jq -c --arg id "$id" '.items[$id]')
    path=$(printf '%s' "$it" | jq -r .path); uuid=$(printf '%s' "$it" | jq -r .session)
    valid_path "$path" || continue
    git=$(observe_git "$path"); tr=$(transcript_info "$uuid")
    note=$(printf '%s' "$state" | jq -c --arg id "$id" '.last_close_seq as $lc | .notes[$id] // null | if . != null and .seq > $lc then . else null end')
    fresh=$(printf '%s' "$state" | jq --arg id "$id" '(.summary_seq[$id] // 0) > .last_close_seq')
    session=$(session_for "$claude" "$uuid" "$path")
    prev=null; [ -f "$WR_HANDOFF_DIR/$id.json" ] && prev=$(jq -c . "$WR_HANDOFF_DIR/$id.json" 2>/dev/null || echo null)
    sm=null; [ -f "$WR_SUMMARY_DIR/$id.json" ] && sm=$(jq -c . "$WR_SUMMARY_DIR/$id.json" 2>/dev/null || echo null)
    # Whose words: the person's note from this shift, else Claude's fresh summary,
    # else whatever was said last time (marked as carried over).
    ho=$(jq -cn --arg id "$id" --arg now "$(now_utc)" --argjson it "$it" --argjson git "$git" --argjson tr "$tr" \
      --argjson note "$note" --argjson prev "$prev" --argjson session "$session" --argjson sm "$sm" --argjson fresh "$fresh" '
      (if $note != null then {next:$note.next, blocked:$note.blocked, risk:$note.risk, carried_from:null, written_at:$note.ts, by:"person"}
       elif $sm != null and $fresh then {next:$sm.next_step, blocked:$sm.waiting_on, risk:$sm.risk, carried_from:null, written_at:$sm.created_at, by:"claude"}
       elif $prev != null and (($prev.next // "") + ($prev.blocked // "") + ($prev.risk // "")) != "" then
            {next:$prev.next, blocked:$prev.blocked, risk:$prev.risk, carried_from:($prev.carried_from // $prev.captured_at), written_at:$prev.written_at, by:($prev.provenance.words // "carried")}
       else {next:"", blocked:"", risk:"", carried_from:null, written_at:null, by:null} end) as $w
      | {v:1, item:$id, captured_at:$now, lane:$it.lane, title:$it.title,
         next:$w.next, blocked:$w.blocked, risk:$w.risk, carried_from:$w.carried_from, written_at:$w.written_at,
         git:$git, session:$session, transcript:$tr,
         provenance:{words:$w.by, summary:($sm.source // null), git:"git CLI", session:"claude agents --json"}}')
    printf '%s' "$ho" | atomic_write_json "$WR_HANDOFF_DIR/$id.json"
    n=$((n + 1))
    [ -n "$(printf '%s' "$ho" | jq -r '.next // ""')" ] || missing="$missing $id"
  done
  fold_state | jq --arg now "$(now_utc)" '{v:1, closed_at:$now, items:(.items | map_values(select(.active)))}' | atomic_write_json "$WR_SNAPSHOT"
  journal_append shift.closed "" "$(jq -cn --argjson n "$n" --arg m "$missing" '{items:$n, missing_next:($m | split(" ") | map(select(length > 0)))}')"
  printf 'Shift closed: a handoff for each of %s item(s) is saved in %s\n' "$n" "$WR_HANDOFF_DIR"
  if [ -n "$missing" ]; then
    printf 'No next step yet for:%s\n  Add one with: war-room note <id> --next "..."  (then war-room close again)\n' "$missing"
  fi
}

# ---------------------------------------------------------------------------
# Opening the war room
# ---------------------------------------------------------------------------
cmd_plan() {
  if groups_backend; then run_groups --dry-run | print_groups_report
  else run_windows --dry-run; fi
}

cmd_open() {
  local out
  [ -n "$(fold_state | active_ids)" ] || { echo "No items in the war room yet. Add one with: war-room add --lane sup --title \"...\""; return 0; }
  if groups_backend; then
    out=$(run_groups)
    printf '%s' "$out" | print_groups_report
    journal_append action.applied "" "$(printf '%s' "$out" | jq -c '{op:"open", backend:"groups", window, created_window, tabs:([.tabs[] | select(.action == "created")] | length), errors:(.errors | length)}')"
    [ "$(printf '%s' "$out" | jq '.errors | length')" = 0 ]
  else
    run_windows
  fi
}

# Read-only survey of the git checkouts directly under a folder: counts and timing only.
cmd_scan() {
  local root=${1:-} d n=0 dirty=0 dirty_items=0 stale=0 start end git c e
  valid_path "$root" && [ -d "$root" ] || die 2 "scan: give an existing absolute folder"
  start=$(date +%s)
  for d in "$root"/*/; do
    d=${d%/}; [ -e "$d/.git" ] || continue
    n=$((n + 1)); git=$(observe_git "$d")
    c=$(printf '%s' "$git" | jq -r '.dirty // 0'); e=$(printf '%s' "$git" | jq -r '.last_commit_epoch // 0')
    if [ "$c" -gt 0 ]; then dirty_items=$((dirty_items + 1)); dirty=$((dirty + c)); fi
    if [ "$e" -gt 0 ] && [ $(( (start - e) / 86400 )) -gt 14 ]; then stale=$((stale + 1)); fi
  done
  end=$(date +%s)
  printf 'examined %s: %s git checkout(s) · %s with uncommitted work (%s files) · %s with no commit for 14+ days · %ss\n' \
    "$root" "$n" "$dirty_items" "$dirty" "$stale" "$((end - start))"
}
