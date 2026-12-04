#!/usr/bin/env bash
# write-gate.sh — PreToolUse hook on the Claude in Chrome tools.
#
# While an acceptance run is active (armed by `acceptance-tools start`, at most 12 hours old), it
# denies the browser actions that could save, run, send, publish or delete something on Claude's
# own initiative:
#   - a click, key press, typing or form fill without an action_summary;
#   - one whose action_summary names a guarded control (the bold labels of the script's WRITE
#     steps, plus Save, Publish, Delete, Remove, Share, Submit, Send, Settings, Approve);
#   - pressing Return, Enter or Escape;
#   - navigating to a host the script does not allow, or back and forward in history;
#   - running page JavaScript, and uploading files or images.
# Each item of a browser_batch is judged the same way.
#
# Escape: in a mode B run only, `ACCEPTANCE-WRITE-OK: <reason of at least ten characters>` in the
# action_summary lets one guarded click through, after the person said go for that step. Mode A
# has no escape: the person presses every guarded control.
#
# Fail-open: no active run, a stale run, no jq or unreadable input allows the call.

set -uo pipefail

input="$(cat)" || exit 0
command -v jq >/dev/null 2>&1 || exit 0

state="${ACCEPTANCE_TOOLS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/acceptance-tools}"
[[ -f "$state/active" ]] || exit 0
run="$(cat "$state/active" 2>/dev/null)/run.json"
[[ -f "$run" ]] || exit 0
started="$(jq -r '.started // 0' "$run" 2>/dev/null)" || exit 0
now="$(date -u +%s)"
[[ "$started" =~ ^[0-9]+$ ]] || exit 0
(( now - started <= 43200 )) || exit 0
mode="$(jq -r '.mode // "A"' "$run" 2>/dev/null)" || exit 0

tool="$(jq -r '.tool_name // empty' <<<"$input" 2>/dev/null)" || exit 0
[[ "$tool" == mcp__claude-in-chrome__* ]] || exit 0

# Prints a reason when one browser action must be denied, nothing when it may run.
judge() {
  local name="$1" item="$2" action summary url host text
  case "$name" in
    javascript_tool) echo "page JavaScript can change data, so it is off during an acceptance run"; return ;;
    file_upload|upload_image) echo "uploads are off during an acceptance run"; return ;;
    navigate)
      url="$(jq -r '.url // empty' <<<"$item")"
      if [[ "$url" == back || "$url" == forward ]]; then echo "back and forward can leave the app or re-run a screen; use the app's own buttons"; return; fi
      host="$(sed -E 's#^[a-zA-Z]+://##; s#[/?#:].*$##' <<<"$url" | tr 'A-Z' 'a-z')"
      if ! jq -e --arg h "$host" '.hosts | map(ascii_downcase) | any(. as $a | $h == $a or ($h | endswith("." + $a)))' "$run" >/dev/null 2>&1; then
        echo "the host '$host' is not in the run's allowed hosts ($(jq -r '.hosts | join(", ")' "$run"))"
      fi
      return ;;
    computer)
      action="$(jq -r '.action // empty' <<<"$item")"
      case "$action" in left_click|right_click|double_click|triple_click|left_click_drag|key|type) ;; *) return ;; esac
      if [[ "$action" == key ]]; then
        text="$(jq -r '.text // empty' <<<"$item" | tr 'A-Z' 'a-z')"
        if grep -Eq '(^|[ +])(return|enter|kp_enter)($| )' <<<"$text"; then echo "Return or Enter can submit a form; the person presses it"; return; fi
        if grep -Eq '(^|[ +])(escape|esc)($| )' <<<"$text"; then echo "Escape can leave a preview for its editor (Power Apps Studio does); close a popup by choosing an option, or ask the person"; return; fi
      fi ;;
    form_input) ;;
    *) return ;;
  esac
  summary="$(jq -r '.action_summary // empty' <<<"$item")"
  if [[ -z "${summary// /}" ]]; then echo "every click, key, typing and form fill needs an action_summary that names the control it acts on"; return; fi
  local lower label hit=""
  lower="$(tr 'A-Z' 'a-z' <<<"$summary")"
  while IFS= read -r label; do
    [[ -n "$label" ]] || continue
    # Whole words only: "Approve" matches "presses Approve" but not "approved"; "Continue" still matches
    # "Continue Matter Intake". Regex characters in a label are escaped first.
    pattern="$(tr 'A-Z' 'a-z' <<<"$label" | sed 's/[][\.*^$/+?(){}|]/\\&/g')"
    if grep -Eq -- "(^|[^[:alnum:]_])${pattern}($|[^[:alnum:]_])" <<<"$lower"; then hit="$label"; break; fi
  done < <(jq -r '.guarded[]' "$run" 2>/dev/null)
  [[ -n "$hit" ]] || return
  if [[ "$mode" == B ]] && grep -Eq 'ACCEPTANCE-WRITE-OK:[[:space:]]*[^<[:space:]][^[:cntrl:]]{9,}' <<<"$summary"; then return; fi
  if [[ "$mode" == B ]]; then
    echo "'$hit' is a guarded control. In mode B press it only after the person said go for this step, with 'ACCEPTANCE-WRITE-OK: <reason>' in the action_summary"
  else
    echo "'$hit' is a guarded control and this run is mode A: ask the person to press it, then wait for them"
  fi
}

reason=""
if [[ "$tool" == mcp__claude-in-chrome__browser_batch ]]; then
  count="$(jq -r '.tool_input.actions | length' <<<"$input" 2>/dev/null)" || exit 0
  [[ "$count" =~ ^[0-9]+$ ]] || exit 0
  for ((i = 0; i < count; i++)); do
    name="$(jq -r --argjson i "$i" '.tool_input.actions[$i].name // empty' <<<"$input" | sed 's/^mcp__claude-in-chrome__//')"
    item="$(jq -c --argjson i "$i" '.tool_input.actions[$i].input // {}' <<<"$input")"
    r="$(judge "$name" "$item")"
    if [[ -n "$r" ]]; then reason="batch item $((i + 1)) ($name): $r"; break; fi
  done
else
  reason="$(judge "${tool#mcp__claude-in-chrome__}" "$(jq -c '.tool_input // {}' <<<"$input")")"
fi

[[ -n "$reason" ]] || exit 0
msg="Blocked by acceptance-tools (run $(jq -r '.id' "$run"), mode $mode): $reason. Do not reword the action to get past this gate. If the person wants to end the run, they or you run 'acceptance-tools stop'."
jq -n --arg r "$msg" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
exit 0
