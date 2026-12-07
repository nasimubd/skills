#!/usr/bin/env bash
# war-room summaries: Claude writes a plain-English handoff for each item at the end
# of a shift (hybrid). An open, idle session in a War Room tab is asked to write its
# own; anything else with a saved conversation is summarised from a throwaway fork
# that is never saved, has no tools, no MCP servers and no hooks.

SUMMARY_PROMPT='War Room end-of-shift handoff. Write for a non-technical reader, addressed as "you", who comes back to this after a weekend. Reply with ONLY one JSON object and nothing else, no code fence: {"summary": "at most 3 short plain-English sentences (under 70 words): what this work is, what has been done, and where it stands now", "next_step": "the single next action, under 20 words", "waiting_on": "who or what this is waiting for, under 12 words, or an empty string", "risk": "the main risk, under 20 words, or an empty string"}. Use only facts from this conversation and say so if something is unknown. Do not use any tools.'
SUMMARY_SCHEMA='{"type":"object","properties":{"summary":{"type":"string"},"next_step":{"type":"string"},"waiting_on":{"type":"string"},"risk":{"type":"string"}},"required":["summary","next_step","waiting_on","risk"],"additionalProperties":false}'

# write_summary ID SOURCE MODEL SESSION  (JSON object on stdin). Text is treated as
# data: control characters are replaced and every field is capped.
write_summary() {
  local id=$1 source=$2 model=$3 session=$4 obj
  obj=$(cat)
  printf '%s' "$obj" | jq -e 'type == "object" and (.summary | type) == "string" and (.summary | length) > 0' >/dev/null 2>&1 || return 1
  ensure_state
  jq -cn --argjson o "$obj" --arg id "$id" --arg src "$source" --arg model "$model" --arg s "$session" --arg now "$(now_utc)" '
    def clean($n): (. // "" | tostring | explode | map(if . < 32 or . == 127 then 32 else . end) | implode | .[0:$n]);
    {v:1, item:$id, summary:($o.summary | clean(700)), next_step:($o.next_step | clean(300)),
     waiting_on:($o.waiting_on | clean(300)), risk:($o.risk | clean(300)),
     source:$src, model:$model, session:$s, created_at:$now}' | atomic_write_json "$WR_SUMMARY_DIR/$id.json"
  journal_append summary.written "$id" "$(jq -cn --arg src "$source" '{source:$src}')"
}

# The first {...} object in a model reply; tolerates code fences and chatter around it.
extract_json() {
  awk 'BEGIN { RS = "\001" } { s = index($0, "{"); e = 0
       for (i = length($0); i > 0; i--) if (substr($0, i, 1) == "}") { e = i; break }
       if (s > 0 && e > s) print substr($0, s, e - s + 1) }' | jq -c 'select(type == "object")' 2>/dev/null
}

summarize_background() { # ID PATH UUID
  local id=$1 path=$2 uuid=$3 out obj model
  model=$(summary_model)
  # `--` ends the variadic --tools list; without it the prompt is read as a tool name.
  out=$(cd "$path" && with_timeout 240 "$WR_CLAUDE" -p --resume "$uuid" --fork-session --no-session-persistence \
        --model "$model" --tools "" --strict-mcp-config --settings '{"disableAllHooks":true}' \
        --output-format json --json-schema "$SUMMARY_SCHEMA" -- "$SUMMARY_PROMPT" 2>/dev/null) || return 1
  # Claude Code 2.1.x prints an array of messages; older builds print one result object.
  out=$(printf '%s' "$out" | jq -c 'if type == "array" then (map(select(.type == "result")) | last // {}) else . end' 2>/dev/null) || return 1
  obj=$(printf '%s' "$out" | jq -c 'if (.structured_output | type) == "object" then .structured_output else empty end' 2>/dev/null)
  [ -n "$obj" ] || obj=$(printf '%s' "$out" | jq -r '.result // empty' 2>/dev/null | extract_json)
  [ -n "$obj" ] || return 1
  printf '%s' "$obj" | write_summary "$id" background "$model" "$uuid"
}

summarize_all() { # STATE CLAUDE-JSON
  local state=$1 claude=$2 ids id it path uuid status tags="" asked="" answered="" t0 left promptfile
  ensure_state
  ids=$(printf '%s' "$state" | active_ids)
  if groups_backend; then tags=$(tab_tags 2>/dev/null || true); fi
  promptfile=$(mktemp "$WR_STATE_DIR/.prompt.XXXXXX")
  printf '%s' "$SUMMARY_PROMPT" >"$promptfile"
  for id in $ids; do
    valid_item "$id" || continue
    it=$(printf '%s' "$state" | jq -c --arg id "$id" '.items[$id]')
    path=$(printf '%s' "$it" | jq -r .path); uuid=$(printf '%s' "$it" | jq -r .session)
    status=$(session_for "$claude" "$uuid" "$path" | jq -r '.status // empty')
    # Only an idle session in a War Room tab is asked; a busy one is never interrupted.
    if [ "$status" = idle ] && printf '%s\n' "$tags" | grep -qx "$id"; then
      jq -cn --arg id "$id" --arg u "$uuid" --arg now "$(now_utc)" '{item:$id, session:$u, requested_at:$now}' \
        | atomic_write_json "$WR_PENDING_DIR/$id.json"
      if send_to_tab "$id" "$promptfile"; then
        asked="$asked $id"; printf '  %s: asked its open Claude session to write the handoff\n' "$id"
      else rm -f "$WR_PENDING_DIR/$id.json"; fi
    fi
  done
  rm -f "$promptfile"
  if [ -n "$asked" ]; then
    t0=$(date +%s)
    while [ $(( $(date +%s) - t0 )) -lt "$(summary_wait)" ]; do
      left=""; for id in $asked; do [ -f "$WR_PENDING_DIR/$id.json" ] && left="$left $id"; done
      [ -z "$left" ] && break
      sleep 3
    done
    for id in $asked; do
      if [ -f "$WR_PENDING_DIR/$id.json" ]; then
        rm -f "$WR_PENDING_DIR/$id.json"; printf '  %s: no reply in time, summarising from a copy instead\n' "$id"
      else answered="$answered $id"; fi
    done
  fi
  for id in $ids; do
    valid_item "$id" || continue
    case " $answered " in *" $id "*) continue ;; esac
    it=$(printf '%s' "$state" | jq -c --arg id "$id" '.items[$id]')
    path=$(printf '%s' "$it" | jq -r .path); uuid=$(printf '%s' "$it" | jq -r .session)
    valid_path "$path" || continue
    [ "$(transcript_info "$uuid" | jq -r .exists)" = true ] || { printf '  %s: no Claude conversation yet, facts only\n' "$id"; continue; }
    if summarize_background "$id" "$path" "$uuid"; then printf '  %s: summarised from a copy of its conversation\n' "$id"
    else printf '  %s: summary failed; keeping the previous one\n' "$id"; fi
  done
}

# Called by the Stop hook. Stores the reply as the summary, but only when war-room
# asked this item's session for one; every other turn is ignored.
cmd_capture() {
  local sid="" cwd="" file="" id obj
  while [ $# -gt 0 ]; do
    case $1 in
      --session) sid=${2:-}; shift 2 ;; --cwd) cwd=${2:-}; shift 2 ;; --message-file) file=${2:-}; shift 2 ;;
      *) return 2 ;;
    esac
  done
  [ -f "$file" ] || return 2
  id=$(item_for "$sid" "$cwd")
  valid_item "$id" || return 0
  [ -f "$WR_PENDING_DIR/$id.json" ] || return 0
  obj=$(extract_json <"$file")
  [ -n "$obj" ] || return 0
  if printf '%s' "$obj" | write_summary "$id" in-session "session" "$sid"; then rm -f "$WR_PENDING_DIR/$id.json"; fi
}
