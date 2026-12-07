#!/usr/bin/env bash
# war-room terminal: drives iTerm2. Two backends:
#   groups   one window, one named and coloured tab group per lane (iTerm2 Python API)
#   windows  one window per lane (AppleScript), used when the Python API is unavailable
# Both only create what is missing ("ensure, don't create"), never close anything, and
# only ever type `war-room enter <validated id>` into a tab. Claude is never started:
# the resume command is pushed onto the prompt (zsh `print -z`) and the person presses Enter.

WR_ITERM_APPLESCRIPT="$WR_ROOT/scripts/iterm-windows.applescript"

api_enabled() { [ "$(defaults read com.googlecode.iterm2 EnableAPIServer 2>/dev/null || echo 0)" = 1 ]; }
python_ready() { local py; py=$(wr_python); [ -x "$py" ] && "$py" -I -c 'import iterm2' >/dev/null 2>&1; }

# The backend in use: WAR_ROOM_BACKEND=groups|windows forces one; auto picks groups
# when the Python API is on and the war-room Python environment can import iterm2.
groups_backend() {
  case ${WAR_ROOM_BACKEND:-auto} in
    groups) return 0 ;; windows) return 1 ;;
    *) api_enabled && python_ready ;;
  esac
}

py_run() { # SCRIPT ARGS...  (the war-room Python environment, isolated mode, time-limited)
  local script=$1; shift
  with_timeout 60 "$(wr_python)" -I "$WR_ROOT/scripts/$script" "$@"
}
tab_tags() { py_run iterm-tabs.py list | jq -r '.rows[]?.tag'; }
send_to_tab() { py_run iterm-tabs.py send "$1" "$2" 2>/dev/null | jq -e '.ok == true' >/dev/null 2>&1; }
osa() { with_timeout 20 "$WR_OSASCRIPT" "$WR_ITERM_APPLESCRIPT" "$@"; }

profile_installed() { [ -f "$WR_PROFILE_FILE" ]; }
profile_name() { if profile_installed; then echo "War Room"; fi; }

# The one line typed into a tab. Only the plugin's own path (validated), exported
# state-folder overrides (validated) and an item id (validated) ever appear in it.
tab_line() { # ID  [cd-to-PATH]
  local id=$1 cd_to=${2:-} bin="$WR_ROOT/bin/war-room" envs="" var val
  valid_path "$bin" || return 1
  { [ "$id" = brief ] || valid_item "$id"; } || return 1
  for var in WAR_ROOM_STATE_DIR WAR_ROOM_CONFIG_DIR WAR_ROOM_DATA_DIR; do
    val=${!var:-}
    [ -n "$val" ] || continue
    valid_path "$val" || return 1
    envs="${envs}export $var=$(printf '%q' "$val"); "
  done
  if [ -n "$cd_to" ]; then valid_path "$cd_to" || return 1; envs="cd $(printf '%q' "$cd_to") && ${envs}"; fi
  if [ "$id" != brief ] && [ "${SHELL##*/}" = zsh ]; then
    printf ' %sprint -z -- "$(%s enter %s)"' "$envs" "$(printf '%q' "$bin")" "$id"
  else
    printf ' %s%s enter %s' "$envs" "$(printf '%q' "$bin")" "$id"
  fi
}

# ---------------------------------------------------------------------------
# groups backend
# ---------------------------------------------------------------------------
groups_spec() { # STATE → layout JSON for scripts/iterm-groups.py
  local state=$1 ids id it lane items spec line
  ids=$(printf '%s' "$state" | active_ids)
  spec=$(jq -cn --arg p "$(profile_name)" --arg line "$(tab_line brief)" --arg home "$HOME" \
    '{profile:$p, brief:{tag:"brief", line:$line, title:"Brief", dir:$home}, lanes:[]}')
  for lane in $WR_LANES; do
    items='[]'
    for id in $ids; do
      it=$(printf '%s' "$state" | jq -c --arg id "$id" '.items[$id]')
      [ "$(printf '%s' "$it" | jq -r .lane)" = "$lane" ] || continue
      valid_path "$(printf '%s' "$it" | jq -r .path)" || continue
      line=$(tab_line "$id") || continue
      items=$(jq -c --arg t "$id" --arg l "$line" --argjson it "$it" \
        '. + [{tag:$t, line:$l, title:($it.title | .[0:40]), dir:$it.path}]' <<<"$items")
    done
    spec=$(jq -c --arg l "$lane" --arg label "$(lane_label "$lane")" --arg rgb "$(lane_rgb "$lane")" --argjson items "$items" \
      '.lanes += [{lane:$l, label:$label, rgb:($rgb | split(" ") | map(tonumber)), collapsed:($l == "bl" or $l == "low"), items:$items}]' <<<"$spec")
  done
  printf '%s' "$spec"
}

run_groups() { # [--dry-run]  → report JSON
  local state spec specfile out
  state=$(fold_state)
  spec=$(groups_spec "$state")
  ensure_state
  specfile=$(mktemp "$WR_STATE_DIR/.layout.XXXXXX")
  printf '%s' "$spec" >"$specfile"
  if ! out=$(py_run iterm-groups.py "$specfile" "$@"); then
    rm -f "$specfile"; die 1 "open: the iTerm2 Python API did not answer (run: war-room health)"
  fi
  rm -f "$specfile"
  printf '%s' "$out"
}

print_groups_report() {
  jq -r '
    "iTerm2 (tab groups): window \(.window // "(new)") \(if .created_window then "created" else "reused" end)\(if .dry_run then "   [plan only, nothing changed]" else "" end)",
    "  tabs:   \([.tabs[] | select(.action == "created" or .action == "would create")] | length) to open, \([.tabs[] | select(.action == "kept")] | length) already open",
    (.groups[] | "  group:  \(.label)  \(.action), \(.tabs) tab(s)\(if .collapsed then ", folded" else "" end)"),
    (.errors[] | "  FAILED: \(.tag // .lane): \(.error)")'
}

# ---------------------------------------------------------------------------
# windows backend (AppleScript): one window per lane, plus one for the brief
# ---------------------------------------------------------------------------
windows_present() { osa list 2>/dev/null; }   # lines: <windowId><TAB><tag>

windows_plan() { # STATE PRESENT → actions JSON
  local state=$1 present=$2 ids id lane win actions='[]' it
  ids=$(printf '%s' "$state" | active_ids)
  printf '%s\n' "$present" | awk -F'\t' '$2 == "brief" {f=1} END {exit !f}' \
    || actions=$(jq -c '. + [{op:"window", tag:"brief", lane:"brief"}]' <<<"$actions")
  for id in $ids; do
    if printf '%s\n' "$present" | awk -F'\t' -v id="$id" '$2 == id {f=1} END {exit !f}'; then continue; fi
    it=$(printf '%s' "$state" | jq -c --arg id "$id" '.items[$id]')
    lane=$(printf '%s' "$it" | jq -r .lane)
    actions=$(jq -c --arg id "$id" --arg lane "$lane" --arg title "$(printf '%s' "$it" | jq -r .title)" \
      '. + [{op:"tab", tag:$id, lane:$lane, title:$title}]' <<<"$actions")
  done
  printf '%s' "$actions"
}

lane_window() { # STATE PRESENT LANE → window id holding a tab of that lane, if any
  local state=$1 present=$2 lane=$3
  printf '%s\n' "$present" | while IFS="$(printf '\t')" read -r w tag; do
    [ -n "$tag" ] && valid_item "$tag" || continue
    if [ "$(printf '%s' "$state" | jq -r --arg t "$tag" '.items[$t].lane // empty')" = "$lane" ]; then echo "$w"; break; fi
  done
}

run_windows() { # [--dry-run]
  local dry=${1:-} state present actions n ok=0 failed=0 tag lane win line path prof r
  state=$(fold_state)
  present=$(windows_present) || die 1 "open: cannot talk to iTerm2 through AppleScript (is it running?)"
  actions=$(windows_plan "$state" "$present")
  n=$(printf '%s' "$actions" | jq length)
  printf 'iTerm2 (one window per lane): %s change(s)%s\n' "$n" "$( [ -n "$dry" ] && echo '   [plan only, nothing changed]')"
  printf '%s' "$actions" | jq -r '.[] | "  + \(.op)  \(.lane)  \(.tag)  \(.title // "")"'
  [ -z "$dry" ] || return 0
  prof=$(profile_name)
  for tag in $(printf '%s' "$actions" | jq -r '.[].tag'); do
    present=$(windows_present || true)
    if printf '%s\n' "$present" | awk -F'\t' -v t="$tag" '$2 == t {f=1} END {exit !f}'; then continue; fi
    if [ "$tag" = brief ]; then
      line=$(tab_line brief "$HOME") || continue
      if osa new-window "$tag" "$line" "$prof" >/dev/null; then ok=$((ok + 1)); else failed=$((failed + 1)); fi
      continue
    fi
    lane=$(printf '%s' "$state" | jq -r --arg t "$tag" '.items[$t].lane')
    path=$(printf '%s' "$state" | jq -r --arg t "$tag" '.items[$t].path')
    if ! line=$(tab_line "$tag" "$path"); then failed=$((failed + 1)); journal_append action.applied "$tag" '{"op":"tab","result":"refused"}'; continue; fi
    win=$(lane_window "$state" "$present" "$lane")
    if [ -z "$win" ]; then osa new-window "$tag" "$line" "$prof" >/dev/null && r=ok || r=failed
    else osa new-tab "$win" "$tag" "$line" "$prof" >/dev/null && r=ok || r=failed; fi
    if [ "$r" = ok ]; then ok=$((ok + 1)); else failed=$((failed + 1)); fi
    journal_append action.applied "$tag" "$(jq -cn --arg r "$r" '{op:"tab", backend:"windows", result:$r}')"
  done
  printf '  opened %s, failed %s\n' "$ok" "$failed"
  [ "$failed" -eq 0 ]
}
