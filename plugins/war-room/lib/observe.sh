#!/usr/bin/env bash
# war-room observers: read-only views of git, Claude sessions and saved conversations.
# Each returns JSON with state ok | broken | not_configured, so one failing source
# degrades the brief instead of breaking it.

observe_git() { # PATH
  local p=$1 branch head dirty last_ts last_subj ahead=null behind=null counts
  if [ ! -d "$p" ]; then jq -cn '{state:"broken", reason:"folder is missing"}'; return; fi
  if ! git -C "$p" rev-parse --git-dir >/dev/null 2>&1; then jq -cn '{state:"broken", reason:"not a git checkout"}'; return; fi
  branch=$(git -C "$p" symbolic-ref --short -q HEAD 2>/dev/null || echo "(detached)")
  head=$(git -C "$p" rev-parse --short HEAD 2>/dev/null || echo "")
  dirty=$(git -C "$p" --no-optional-locks status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  last_ts=$(git -C "$p" log -1 --format=%ct 2>/dev/null || echo "")
  [[ $last_ts =~ ^[0123456789]+$ ]] || last_ts=null
  last_subj=$(git -C "$p" log -1 --format=%s 2>/dev/null | clean_text 100 || echo "")
  if counts=$(git -C "$p" rev-list --left-right --count '@{u}...HEAD' 2>/dev/null); then
    behind=$(printf '%s' "$counts" | awk '{print $1}'); ahead=$(printf '%s' "$counts" | awk '{print $2}')
  fi
  jq -cn --arg b "$branch" --arg h "$head" --argjson d "${dirty:-0}" --argjson lt "$last_ts" \
    --arg ls "$last_subj" --argjson a "$ahead" --argjson bh "$behind" \
    '{state:"ok", branch:$b, head:$h, dirty:$d, last_commit_epoch:$lt, last_commit:$ls, ahead:$a, behind:$bh}'
}

changes_since() { # PATH HANDOFF-HEAD
  local p=$1 h=$2 n subj
  if [ -z "$h" ] || [ ! -d "$p" ] || ! [[ $h =~ $re_sha ]]; then echo null; return; fi
  if ! n=$(git -C "$p" rev-list --count "$h..HEAD" 2>/dev/null); then
    echo '{"error":"the handoff commit is no longer in history"}'; return
  fi
  subj=$(git -C "$p" log --format=%s -3 "$h..HEAD" 2>/dev/null | while IFS= read -r l; do printf '%s\n' "$l" | clean_text 80; done)
  jq -cn --argjson n "$n" --arg s "$subj" '{new_commits:$n, recent:($s | split("\n") | map(select(length > 0)))}'
}

# `claude agents --json` is the only supported machine-readable view of sessions.
# Keep only the fields depended on, so a new field never breaks this and a
# missing one is reported as a changed shape.
observe_claude_all() {
  if [ "${WR_SKIP_CLAUDE:-0}" = 1 ]; then echo '{"state":"skipped","sessions":[]}'; return; fi
  if ! command -v "$WR_CLAUDE" >/dev/null 2>&1; then
    echo '{"state":"not_configured","reason":"claude CLI not found","sessions":[]}'; return
  fi
  local out
  if out=$(with_timeout 15 "$WR_CLAUDE" agents --json --all 2>/dev/null) \
     && printf '%s' "$out" | jq -e 'type == "array" and all(.[]; has("sessionId") and has("cwd"))' >/dev/null 2>&1; then
    printf '%s' "$out" | jq -c '{state:"ok", sessions:[.[] | {sessionId, name, cwd, status, state, kind}]}'
  else
    echo '{"state":"broken","reason":"claude agents --json failed, timed out or changed shape","sessions":[]}'
  fi
}

session_for() { # CLAUDE-JSON UUID PATH → the matching session entry or null
  printf '%s' "$1" | jq -c --arg u "$2" --arg p "$3" '[.sessions[]? | select(.sessionId == $u or .cwd == $p)] | first // null'
}

retention_days() {
  local d
  d=$(jq -r '.cleanupPeriodDays // 30' "$WR_CLAUDE_SETTINGS" 2>/dev/null || echo 30)
  [[ $d =~ ^[0123456789]+$ ]] || d=30
  echo "$d"
}

# Does a saved conversation exist for this session id, and how old is it?
# Looks at the file's existence and age only; never reads what is in it.
transcript_info() { # UUID
  local u=$1 f m now
  valid_uuid "$u" || { echo '{"exists":false}'; return; }
  f=$(find "$WR_PROJECTS_DIR" -maxdepth 2 -name "$u.jsonl" -print 2>/dev/null | head -1 || true)
  if [ -z "$f" ]; then echo '{"exists":false}'; return; fi
  m=$(stat -f %m "$f"); now=$(date +%s)
  jq -cn --argjson d $(( (now - m) / 86400 )) '{exists:true, age_days:$d}'
}
