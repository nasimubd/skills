#!/usr/bin/env bash
# teams.sh — evidence-gated Microsoft Teams message drafts.
#
# A draft is a message plus a ledger of the claims it makes. Every factual claim
# carries its evidence (source, exact excerpt, capture time, how to reproduce).
# `verify` refuses a draft while any fact is unverified or stale, and nothing can be
# sent from a message that has not passed `verify` in its current form.
#
# Two ways to send, both behind the same gate:
#   send  (default) renders the message as Teams HTML and records its SHA-256; Claude
#         then posts exactly that body with the Microsoft 365 connector. The
#         connector-gate hook (hook-pre below) refuses any other body, chat or repeat.
#   open  (backup) puts the message on the clipboard and opens the chat in the Teams
#         desktop app (msteams://); the person pastes it and presses Enter.
# This script never posts a message by itself.
#
# USAGE
#   teams.sh new [<draft-id>]
#   teams.sh claim <draft-id> --text T --kind fact|opinion|question
#                  [--source-type T --source S --excerpt E --reproduce R]
#   teams.sh refresh <draft-id> <claim-id> --excerpt E
#   teams.sh drop <draft-id> <claim-id>
#   teams.sh message <draft-id> [<file>|-]
#   teams.sh report <draft-id> <report-file> [--pr]
#   teams.sh show <draft-id>
#   teams.sh verify <draft-id>
#   teams.sh html <draft-id>
#   teams.sh send <draft-id> <contact> [--retry] [--override <reason>]
#   teams.sh sent <draft-id> <message-id>
#   teams.sh link <draft-id> <contact>
#   teams.sh open <draft-id> <contact> [--dry-run]
#   teams.sh contact add <alias> <email[,email...]> [--name N] [--topic T]
#   teams.sh contact chat <alias> <chat-id>
#   teams.sh contact list
#   teams.sh contact tenant <tenant-id>
#   teams.sh style show
#   teams.sh style bold allow|never
#   teams.sh style ban <term> [--use <replacement>]
#   teams.sh style unban <term>
#   teams.sh health
#   teams.sh hook-pre             (PreToolUse gate; reads the hook JSON on stdin)
#
# EXIT CODES
#   0 ok · 1 runtime error · 2 usage error · 3 refused by the evidence gate
#
# ENVIRONMENT
#   TEAMS_COMMANDER_STATE_DIR    drafts (default ~/.local/state/teams-commander)
#   TEAMS_COMMANDER_CONFIG_DIR   contacts and style (default ~/.config/teams-commander)
#   TEAMS_EVIDENCE_MAX_AGE_MIN   evidence older than this is stale (default 360)

set -euo pipefail

readonly SELF="teams.sh"
readonly STATE_DIR="${TEAMS_COMMANDER_STATE_DIR:-$HOME/.local/state/teams-commander}"
readonly CONFIG_DIR="${TEAMS_COMMANDER_CONFIG_DIR:-$HOME/.config/teams-commander}"
readonly CONTACTS="$CONFIG_DIR/contacts.json"
readonly STYLE="$CONFIG_DIR/style.json"
readonly MAX_AGE_MIN="${TEAMS_EVIDENCE_MAX_AGE_MIN:-360}"
# msteams:// opens the desktop app directly, skipping the browser (Microsoft Learn,
# "Configure deep links", protocol handlers). The message is NOT put in the link: tested
# 2026-10-28, Teams doubled it, ignored it when the chat had a saved draft, and dropped
# line breaks (references/deep-link.md). The clipboard carries it instead, exactly once.
readonly LINK_BASE="msteams://teams.microsoft.com/l/chat/0/0"
# The claude.ai Microsoft 365 connector's chat-send tool, as Claude Code names it. The
# hook in hooks/hooks.json matches the same name; change both together.
readonly SEND_TOOL="mcp__claude_ai_Microsoft_365__teams_send_chat_message"

die() { echo "$SELF: $1" >&2; exit "${2:-1}"; }
usage() { die "usage: $1" 2; }
now_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }

draft_dir() {
  [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]] || usage "draft id must match [A-Za-z0-9._-]+"
  printf '%s/drafts/%s' "$STATE_DIR" "$1"
}

ledger_of() {
  local dir
  dir="$(draft_dir "$1")"
  [[ -f "$dir/ledger.json" ]] || die "no draft '$1' (run: $SELF new $1)"
  printf '%s/ledger.json' "$dir"
}

# Rewrite a JSON file through a jq filter, atomically.
jq_update() {
  local file="$1"; shift
  local tmp
  tmp="$(mktemp "$file.XXXXXX")"
  if jq "$@" "$file" >"$tmp"; then mv "$tmp" "$file"; else rm -f "$tmp"; die "could not update $file"; fi
}

sha_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# A change to the message or its claims cancels a prepared send, so the old body can
# no longer pass the connector gate. A send already passed to Teams (used_at set) is
# kept: it is the record that stops the same draft being sent twice.
unprepare() {
  jq_update "$1" 'if (.prepared.used_at // null) == null then .prepared = null else . end'
}

# Evidence must never carry a credential (standing rule: credentials are not
# read, copied or stored). Refuse the common token and password shapes.
refuse_secrets() {
  if grep -Eiq 'bearer [a-z0-9._~+/-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|(password|passwd|pwd|secret|api[_-]?key|token)[[:space:]]*[:=][[:space:]]*[^[:space:]]{6,}|-----BEGIN [A-Z ]*PRIVATE KEY' <<<"$1"; then
    die "evidence looks like it contains a credential; quote the surrounding fact instead" 2
  fi
}

# The derived status of every claim, as a JSON array. Status is never stored:
# it is recomputed from the evidence and the clock each time it is asked for.
claims_with_status() {
  jq --argjson max "$MAX_AGE_MIN" --argjson now "$(date -u +%s)" '
    .claims | map(. + {status: (
      if .kind != "fact" then .kind
      elif ((.source // "") == "" or (.excerpt // "") == "" or (.source_type // "") == "") then "unverified"
      elif ($now - (.captured_at | fromdateiso8601)) > ($max * 60) then "stale"
      else "verified" end)})' "$1"
}

# Style settings live in $STYLE (machine-specific, never committed). Absent means
# the defaults: bold allowed, no banned terms. Reading never creates the file.
style_valid() { [[ ! -f "$STYLE" ]] || jq -e 'type == "object"' "$STYLE" >/dev/null 2>&1; }

style_json() {
  style_valid || die "style file $STYLE is not valid JSON; fix or delete it (defaults apply without it)"
  if [[ -f "$STYLE" ]]; then jq -c '{bold: (.bold // "allow"), banned: (.banned // {})}' "$STYLE"
  else echo '{"bold":"allow","banned":{}}'; fi
}

# One line per style violation in a message file; no output means it complies.
# Case-insensitive whole-word match for banned terms; bold means **text**.
style_problems() {
  local file="$1" cfg term use
  [[ -s "$file" ]] || return 0
  # Fail closed: a style file the user wrote but that cannot be read must not
  # silently switch their rules off.
  if ! style_valid; then
    echo "style file $STYLE is not valid JSON; fix or delete it"
    return 0
  fi
  cfg="$(style_json)"
  if [[ "$(jq -r .bold <<<"$cfg")" == "never" ]] && grep -Eq '\*\*[^*]+\*\*' "$file"; then
    echo "bold is off (style bold never): remove the ** markers"
  fi
  while IFS=$'\t' read -r term use; do
    [[ -z "$term" ]] && continue
    if grep -Fiwq -e "$term" "$file"; then
      echo "banned term '$term'${use:+: use '$use' instead}"
    fi
  done < <(jq -r '.banned | to_entries[] | [.key, .value] | @tsv' <<<"$cfg")
  return 0
}

readonly LOCAL_PATH_RE='(file://|~/|/Users/|/home/|/private/|/tmp/|/var/folders/)[^[:space:])>]*'

# One line per file the recipient could not open: a local path, or a document named
# without a link. Reports are linked on GitHub instead (`report`). Links are removed
# before the check, so a file named inside a link is fine.
link_problems() {
  local file="$1" text
  [[ -s "$file" ]] || return 0
  text="$(sed -E 's/\[[^]]*\]\([^)]*\)//g; s#https?://[^[:space:]]+##g' "$file")"
  { grep -Eo "$LOCAL_PATH_RE" <<<"$text" || true; } | sort -u \
    | sed 's/^/local path /; s/$/: the recipient cannot open it; link it on GitHub/'
  text="$(sed -E "s#$LOCAL_PATH_RE##g" <<<"$text")"
  { grep -Eo '[[:alnum:]_./-]*[[:alnum:]_-]\.(md|pdf|docx|xlsx|csv|html)([^[:alnum:]_]|$)' <<<"$text" || true; } \
    | sed -E 's/[^[:alnum:]_]$//' | sort -u \
    | sed "s/^/file /; s/\$/ is named without a link; link it on GitHub ($SELF report)/"
  return 0
}

# One line per GitHub link in the message that has no evidence it opens: a verified
# claim of source type github whose source is exactly that link (`report` records one).
github_link_problems() {
  local ledger="$1" file="$2" url known
  [[ -s "$file" ]] || return 0
  known="$(claims_with_status "$ledger" \
    | jq -r '.[] | select(.source_type == "github" and .status == "verified") | .source')"
  while IFS= read -r url; do
    [[ -z "$url" ]] && continue
    grep -Fxq -- "$url" <<<"$known" \
      || echo "link $url has no evidence that it opens ($SELF report <draft-id> <file>, or a github claim)"
  done < <({ grep -Eo 'https://github\.com/[^][:space:]<>()"]+' "$file" || true; } | sed -E 's/[.,;:!?]+$//' | sort -u)
  return 0
}

# The message as Teams chat HTML, on stdout without a trailing newline. A narrow,
# predictable subset the connector's sanitizer keeps: paragraphs (lines joined with
# <br>), "- " / "* " / "• " lines as a bulleted list, "1. " / "1) " lines as a numbered
# list, **bold**, [text](https://...) and bare https:// links. Everything else is
# escaped text. The send gate hashes this exact output.
render_html() {
  jq -Rsj '
    def esc: gsub("&"; "&amp;") | gsub("<"; "&lt;") | gsub(">"; "&gt;");
    def inline: esc
      | gsub("\\*\\*(?<t>[^*]+)\\*\\*"; "<strong>\(.t)</strong>")
      | gsub("\\[(?<t>[^\\]]+)\\]\\((?<u>https?://[^)\\s\"]+)\\)"; "<a href=\"\(.u)\">\(.t)</a>")
      | gsub("(?<![\">])(?<u>https?://[^\\s<\"]*[^\\s<\".,;:!?)])"; "<a href=\"\(.u)\">\(.u)</a>");
    def kind: if test("^\\s*$") then "blank"
      elif test("^\\s*[-*•]\\s+") then "ul"
      elif test("^\\s*[0-9]+[.)]\\s+") then "ol"
      else "p" end;
    def item: sub("^\\s*([-*•]|[0-9]+[.)])\\s+"; "") | inline;
    def flush:
      if .cur == "ul" then .out += "<ul>" + (.items | map("<li>" + item + "</li>") | join("")) + "</ul>"
      elif .cur == "ol" then .out += "<ol>" + (.items | map("<li>" + item + "</li>") | join("")) + "</ol>"
      elif .cur == "p" then .out += "<p>" + (.items | map(inline) | join("<br>")) + "</p>"
      else . end;
    gsub("\r"; "") | sub("\\s+$"; "") | split("\n")
    | reduce .[] as $l ({out: "", cur: null, items: []};
        ($l | kind) as $k
        | if $k == .cur and $k != "blank" then .items += [$l]
          else flush | .cur = $k | .items = [$l] end)
    | flush | .out' "$1"
}

cmd_new() {
  local id="${1:-$(date -u +%Y%m%d-%H%M%S)}" dir
  dir="$(draft_dir "$id")"
  [[ -e "$dir" ]] && die "draft '$id' already exists"
  mkdir -p "$dir"
  jq -n --arg id "$id" --arg at "$(now_iso)" \
    '{id: $id, created_at: $at, next: 1, claims: [], verified: null, prepared: null, sent: [], opened: []}' >"$dir/ledger.json"
  echo "$id"
}

cmd_claim() {
  local id="${1:-}"; shift || true
  [[ -n "$id" ]] || usage "$SELF claim <draft-id> --text T --kind fact|opinion|question [...]"
  local text="" kind="" stype="" source="" excerpt="" reproduce=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --text) text="$2"; shift 2 ;;
      --kind) kind="$2"; shift 2 ;;
      --source-type) stype="$2"; shift 2 ;;
      --source) source="$2"; shift 2 ;;
      --excerpt) excerpt="$2"; shift 2 ;;
      --reproduce) reproduce="$2"; shift 2 ;;
      *) usage "unknown option '$1'" ;;
    esac
  done
  [[ -n "$text" ]] || usage "--text is required"
  [[ "$kind" =~ ^(fact|opinion|question)$ ]] || usage "--kind must be fact, opinion or question"
  refuse_secrets "$excerpt"
  local ledger
  ledger="$(ledger_of "$id")"
  jq_update "$ledger" --arg text "$text" --arg kind "$kind" --arg st "$stype" --arg src "$source" \
    --arg ex "$excerpt" --arg rep "$reproduce" --arg at "$(now_iso)" '
    .claims += [{id: ("C" + (.next | tostring)), text: $text, kind: $kind, source_type: $st,
                 source: $src, excerpt: $ex, reproduce: $rep, captured_at: $at}]
    | .next += 1 | .verified = null'
  unprepare "$ledger"
  jq -r '.claims[-1].id' "$ledger"
}

cmd_refresh() {
  local id="${1:-}" cid="${2:-}"
  [[ -n "$id" && -n "$cid" && "${3:-}" == "--excerpt" && -n "${4:-}" ]] \
    || usage "$SELF refresh <draft-id> <claim-id> --excerpt E"
  refuse_secrets "$4"
  local ledger
  ledger="$(ledger_of "$id")"
  jq -e --arg c "$cid" 'any(.claims[]; .id == $c)' "$ledger" >/dev/null || die "no claim '$cid' in '$id'"
  jq_update "$ledger" --arg c "$cid" --arg ex "$4" --arg at "$(now_iso)" \
    '(.claims[] | select(.id == $c)) |= (.excerpt = $ex | .captured_at = $at) | .verified = null'
  unprepare "$ledger"
  echo "$cid refreshed"
}

cmd_drop() {
  local id="${1:-}" cid="${2:-}"
  [[ -n "$id" && -n "$cid" ]] || usage "$SELF drop <draft-id> <claim-id>"
  local ledger
  ledger="$(ledger_of "$id")"
  jq -e --arg c "$cid" 'any(.claims[]; .id == $c)' "$ledger" >/dev/null || die "no claim '$cid' in '$id'"
  jq_update "$ledger" --arg c "$cid" '.claims |= map(select(.id != $c)) | .verified = null'
  unprepare "$ledger"
  echo "$cid dropped"
}

cmd_message() {
  local id="${1:-}" src="${2:--}"
  [[ -n "$id" ]] || usage "$SELF message <draft-id> [<file>|-]"
  local ledger dir
  ledger="$(ledger_of "$id")"
  dir="$(dirname "$ledger")"
  if [[ "$src" == "-" ]]; then cat >"$dir/message.txt"; else cp "$src" "$dir/message.txt"; fi
  [[ -s "$dir/message.txt" ]] || die "message is empty"
  jq_update "$ledger" '.verified = null'
  unprepare "$ledger"
  echo "message stored ($(wc -c <"$dir/message.txt" | tr -d ' ') bytes)"
  style_problems "$dir/message.txt" | sed 's/^/  style: /' >&2
  link_problems "$dir/message.txt" | sed 's/^/  link: /' >&2
}

cmd_show() {
  local id="${1:-}"
  [[ -n "$id" ]] || usage "$SELF show <draft-id>"
  local ledger dir
  ledger="$(ledger_of "$id")"
  dir="$(dirname "$ledger")"
  echo "## Message"
  echo
  if [[ -s "$dir/message.txt" ]]; then cat "$dir/message.txt"; else echo "(no message stored yet)"; fi
  echo
  echo "## Evidence"
  echo
  echo "| Claim | Status | Statement | Source | Excerpt | Captured (UTC) | Reproduce |"
  echo "|---|---|---|---|---|---|---|"
  claims_with_status "$ledger" | jq -r '
    def cell: tostring | gsub("\\|"; "\\|") | gsub("\n"; " ");
    .[] | "| \(.id) | \(.status) | \(.text|cell) | \((.source_type + " " + .source)|cell) | \(.excerpt|cell) | \(.captured_at) | \(.reproduce|cell) |"'
  echo
  claims_with_status "$ledger" | jq -r '
    "Claims: \(length) · verified \(map(select(.status=="verified"))|length) · stale \(map(select(.status=="stale"))|length) · unverified \(map(select(.status=="unverified"))|length) · opinion \(map(select(.status=="opinion"))|length) · question \(map(select(.status=="question"))|length)"'
  jq -r '
    if (.sent // []) | length > 0 then (.sent[] | "Sent: \(.at) to \(.contact), Teams message \(.message_id)")
    elif .prepared then
      "Prepared to send to \(.prepared.contact) at \(.prepared.at)"
      + (if .prepared.used_at then "; passed to Teams at \(.prepared.used_at), not yet confirmed (sent <draft-id> <message-id>)" else "" end)
      + (if .prepared.override then "; OVERRIDE: \(.prepared.override)" else "" end)
    else empty end' "$ledger"
}

cmd_verify() {
  local id="${1:-}"
  [[ -n "$id" ]] || usage "$SELF verify <draft-id>"
  local ledger dir claims problems=0
  ledger="$(ledger_of "$id")"
  dir="$(dirname "$ledger")"
  claims="$(claims_with_status "$ledger")"
  echo "Examined: message $( [[ -s "$dir/message.txt" ]] && echo present || echo missing), $(jq length <<<"$claims") claim(s)"
  if [[ ! -s "$dir/message.txt" ]]; then echo "  ✗ no message stored"; problems=$((problems + 1)); fi
  if [[ "$(jq length <<<"$claims")" -eq 0 ]]; then
    echo "  ✗ no claims recorded; every message states at least one fact or question"
    problems=$((problems + 1))
  fi
  while IFS=$'\t' read -r cid status text; do
    [[ -z "$cid" ]] && continue
    echo "  ✗ $cid $status: $text"
    problems=$((problems + 1))
  done < <(jq -r '.[] | select(.status == "unverified" or .status == "stale") | [.id, .status, .text] | @tsv' <<<"$claims")
  local sp
  while IFS= read -r sp; do
    [[ -z "$sp" ]] && continue
    echo "  ✗ style: $sp"
    problems=$((problems + 1))
  done < <(style_problems "$dir/message.txt")
  while IFS= read -r sp; do
    [[ -z "$sp" ]] && continue
    echo "  ✗ link: $sp"
    problems=$((problems + 1))
  done < <(link_problems "$dir/message.txt"; github_link_problems "$ledger" "$dir/message.txt")
  if [[ "$problems" -gt 0 ]]; then
    jq_update "$ledger" '.verified = null'
    unprepare "$ledger"
    echo "REFUSED: $problems problem(s). Add evidence, refresh stale evidence, drop/rephrase the claim, fix the style, or link the file on GitHub."
    exit 3
  fi
  jq_update "$ledger" --arg sha "$(sha_of "$dir/message.txt")" --arg at "$(now_iso)" \
    '.verified = {message_sha256: $sha, at: $at}'
  echo "VERIFIED: every fact has current evidence, every file is linked, and the message follows the style settings."
}

# The gate `link` and `open` share: the stored verification must match the
# message as it is now, and the evidence must still be current.
require_verified() {
  local ledger="$1" dir
  dir="$(dirname "$ledger")"
  [[ -s "$dir/message.txt" ]] || die "no message stored" 3
  local want
  want="$(jq -r '.verified.message_sha256 // ""' "$ledger")"
  [[ -n "$want" ]] || die "draft has not passed verify (run: $SELF verify <draft-id>)" 3
  [[ "$want" == "$(sha_of "$dir/message.txt")" ]] || die "message changed after verify; run verify again" 3
  if claims_with_status "$ledger" | jq -e 'any(.[]; .status == "unverified" or .status == "stale")' >/dev/null; then
    die "evidence went stale since verify; refresh it and verify again" 3
  fi
  if [[ -n "$(style_problems "$dir/message.txt")" ]]; then
    die "message breaks the style settings since verify (run: $SELF verify <draft-id>)" 3
  fi
}

contact_json() {
  [[ -f "$CONTACTS" ]] || die "no contacts file at $CONTACTS (run: $SELF contact add ...)"
  jq -e --arg a "$1" '.contacts[$a] // empty' "$CONTACTS" || die "no contact '$1' (run: $SELF contact list)"
}

build_link() {
  local alias="$2" contact tenant
  contact="$(contact_json "$alias")"
  tenant="$(jq -r '.tenant_id // ""' "$CONTACTS")"
  jq -rn --arg base "$LINK_BASE" --arg tenant "$tenant" --argjson c "$contact" '
    [ (if $tenant != "" then "tenantId=" + ($tenant|@uri) else empty end),
      "users=" + ($c.emails | map(@uri) | join(",")),
      (if ($c.topic // "") != "" then "topicName=" + ($c.topic|@uri) else empty end) ]
    | $base + "?" + join("&")'
}

cmd_link() {
  local id="${1:-}" alias="${2:-}"
  [[ -n "$id" && -n "$alias" ]] || usage "$SELF link <draft-id> <contact>"
  local ledger
  ledger="$(ledger_of "$id")"
  require_verified "$ledger"
  build_link "$ledger" "$alias"
}

cmd_open() {
  local id="${1:-}" alias="${2:-}" dry=false
  [[ -n "$id" && -n "$alias" ]] || usage "$SELF open <draft-id> <contact> [--dry-run]"
  [[ "${3:-}" == "--dry-run" ]] && dry=true
  local ledger dir url
  ledger="$(ledger_of "$id")"
  dir="$(dirname "$ledger")"
  require_verified "$ledger"
  url="$(build_link "$ledger" "$alias")"
  # The one copy of the message: the clipboard, without trailing newlines (a paste would
  # otherwise leave an empty line under the text).
  printf '%s' "$(cat "$dir/message.txt")" | pbcopy
  echo "Message copied to the clipboard ($(wc -c <"$dir/message.txt" | tr -d ' ') bytes)."
  if $dry; then
    echo "DRY RUN — not opened: $url"
    return 0
  fi
  open "$url"
  jq_update "$ledger" --arg at "$(now_iso)" --arg c "$alias" --argjson n "${#url}" \
    '.opened += [{at: $at, contact: $c, url_length: $n}]'
  echo "Opened the Teams chat with '$alias'. Click the compose box, press ⌘V once (⌘A first if"
  echo "an old draft is there), check it, then press Enter yourself."
}

cmd_html() {
  local id="${1:-}"
  [[ -n "$id" ]] || usage "$SELF html <draft-id>"
  local dir
  dir="$(dirname "$(ledger_of "$id")")"
  [[ -s "$dir/message.txt" ]] || die "no message stored"
  render_html "$dir/message.txt"
  echo
}

# Prepare one connector send: render the verified message as Teams HTML, record its
# SHA-256 and the contact's chat id, and print the exact tool arguments. The
# connector-gate hook lets through only a body and chat recorded here, once.
cmd_send() {
  local id="${1:-}" alias="${2:-}" override="" retry=false
  [[ -n "$id" && -n "$alias" ]] || usage "$SELF send <draft-id> <contact> [--retry] [--override <reason>]"
  shift 2
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --retry) retry=true; shift ;;
      --override) override="${2:-}"; shift 2 || usage "--override needs a reason" ;;
      *) usage "unknown option '$1'" ;;
    esac
  done
  if [[ -n "$override" ]] && { [[ ${#override} -lt 10 ]] || [[ "$override" == "<"* ]]; }; then
    usage "--override needs a written reason of at least ten characters"
  fi
  local ledger dir chat sha
  ledger="$(ledger_of "$id")"
  dir="$(dirname "$ledger")"
  if jq -e '(.sent // []) | length > 0' "$ledger" >/dev/null; then
    die "draft '$id' was already sent ($(jq -r '.sent[-1] | "\(.at) to \(.contact), message \(.message_id)"' "$ledger")); make a new draft to send again" 3
  fi
  if [[ -n "$(jq -r '.prepared.used_at // ""' "$ledger")" ]] && ! $retry; then
    die "draft '$id' was already passed to Teams at $(jq -r '.prepared.used_at' "$ledger"). Read the chat first; only if the message is not there, run: $SELF send $id $alias --retry" 3
  fi
  if [[ -n "$override" ]]; then
    [[ -s "$dir/message.txt" ]] || die "no message stored" 3
  else
    require_verified "$ledger"
  fi
  chat="$(contact_json "$alias" | jq -r '.chat_id // ""')"
  [[ -n "$chat" ]] || die "contact '$alias' has no Teams chat id yet (setup skill: $SELF contact chat $alias <chat-id>)"
  render_html "$dir/message.txt" >"$dir/body.html"
  sha="$(sha_of "$dir/body.html")"
  jq_update "$ledger" --arg c "$alias" --arg chat "$chat" --arg sha "$sha" \
    --arg msg "$(sha_of "$dir/message.txt")" --arg at "$(now_iso)" --arg o "$override" '
    .prepared = {contact: $c, chat_id: $chat, body_sha256: $sha, message_sha256: $msg,
                 at: $at, used_at: null, override: (if $o == "" then null else $o end)}'
  jq -n --arg chat "$chat" --rawfile body "$dir/body.html" '{chatId: $chat, bodyType: "html", body: $body}'
  echo "Prepared draft '$id' for '$alias'. Call $SEND_TOOL with chatId, bodyType and body exactly as printed, and no mentions." >&2
  if [[ -n "$override" ]]; then echo "OVERRIDE recorded in the ledger: $override" >&2; fi
}

# Record the Teams message id the connector returned, after reading the message back.
cmd_sent() {
  local id="${1:-}" mid="${2:-}"
  [[ -n "$id" && "$mid" =~ ^[0-9]+$ ]] || usage "$SELF sent <draft-id> <message-id>   (the numeric id the connector returned)"
  local ledger
  ledger="$(ledger_of "$id")"
  jq -e '.prepared // empty' "$ledger" >/dev/null || die "draft '$id' was never prepared with '$SELF send'; nothing to record" 3
  if jq -e --arg m "$mid" 'any((.sent // [])[]; .message_id == $m)' "$ledger" >/dev/null; then
    echo "message $mid is already recorded for '$id'"
    return 0
  fi
  jq_update "$ledger" --arg m "$mid" --arg at "$(now_iso)" \
    '.sent = ((.sent // []) + [{at: $at, contact: .prepared.contact, chat_id: .prepared.chat_id, message_id: $m}])'
  echo "recorded: draft '$id' sent to '$(jq -r '.prepared.contact' "$ledger")' as Teams message $mid"
}

hook_deny() {
  jq -n --arg r "Blocked by teams-commander: $1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

# PreToolUse gate for the connector's chat-send tool (hooks/connector-gate.sh runs it).
# Prints a deny decision, or nothing. Printing nothing leaves the normal permission
# flow in charge: this gate can refuse a send but never approves one by itself.
cmd_hook_pre() {
  local input chat sha ledger="" f why id
  input="$(cat)"
  [[ "$(jq -r '.tool_name // ""' <<<"$input")" == "$SEND_TOOL" ]] || return 0
  local how="Prepare it with 'teams-commander send <draft-id> <contact>' and pass its chatId, bodyType and body unchanged."
  [[ "$(jq -r '(.tool_input.mentions // []) | length' <<<"$input")" == "0" ]] \
    || hook_deny "@mentions are not part of a checked draft; send without them. $how"
  [[ "$(jq -r '.tool_input.bodyType // "text"' <<<"$input")" == "html" ]] \
    || hook_deny "the body must be the HTML that 'teams-commander send' printed (bodyType html). $how"
  chat="$(jq -r '.tool_input.chatId // ""' <<<"$input")"
  sha="$(jq -j '.tool_input.body // ""' <<<"$input" | shasum -a 256 | cut -d' ' -f1)"
  if [[ -d "$STATE_DIR/drafts" ]]; then
    while IFS= read -r f; do
      if jq -e --arg s "$sha" '.prepared.body_sha256 == $s' "$f" >/dev/null 2>&1; then ledger="$f"; break; fi
    done < <(grep -lF "$sha" "$STATE_DIR"/drafts/*/ledger.json 2>/dev/null || true)
  fi
  [[ -n "$ledger" ]] || hook_deny "this message is not a prepared, evidence-checked draft, or it was changed after it was prepared. $how"
  id="$(jq -r '.id' "$ledger")"
  [[ "$(jq -r '.prepared.chat_id' "$ledger")" == "$chat" ]] \
    || hook_deny "draft '$id' was prepared for '$(jq -r '.prepared.contact' "$ledger")', whose chat is not '$chat'."
  jq -e '(.sent // []) | length == 0' "$ledger" >/dev/null \
    || hook_deny "draft '$id' was already sent; make a new draft to send again."
  [[ -z "$(jq -r '.prepared.used_at // ""' "$ledger")" ]] \
    || hook_deny "draft '$id' was already passed to Teams at $(jq -r '.prepared.used_at' "$ledger"). Read the chat; only if the message is not there, run 'teams-commander send $id <contact> --retry'."
  [[ -s "$(dirname "$ledger")/message.txt" && "$(jq -r '.prepared.message_sha256' "$ledger")" == "$(sha_of "$(dirname "$ledger")/message.txt")" ]] \
    || hook_deny "draft '$id' changed after it was prepared; verify and prepare it again."
  if [[ -z "$(jq -r '.prepared.override // ""' "$ledger")" ]]; then
    why="$( (require_verified "$ledger") 2>&1 >/dev/null )" || hook_deny "${why#"$SELF: "}"
  fi
  jq_update "$ledger" --arg at "$(now_iso)" '.prepared.used_at = $at'
}

# Replace any earlier GitHub evidence for this report, then record the link.
report_claim() {
  local id="$1" rel="$2" text="$3" url="$4" excerpt="$5" reproduce="$6" ledger
  ledger="$(ledger_of "$id")"
  jq_update "$ledger" --arg p "Report $rel " \
    '.claims |= map(select(.source_type != "github" or (.text | startswith($p) | not)))'
  cmd_claim "$id" --text "$text" --kind fact --source-type github --source "$url" \
    --excerpt "$excerpt" --reproduce "$reproduce" >/dev/null
}

report_access_note() {
  if [[ "$1" != "PUBLIC" ]]; then
    echo "note: $2 is $(tr '[:upper:]' '[:lower:]' <<<"$1"); the recipient needs access to it to open the link"
  fi
}

# Where a report stands on GitHub. When the link is ready (merged on the default
# branch, or an open PR with --pr), record it as evidence and print it. Otherwise
# exit 3 with the state, so the skill can ask the user what to do.
cmd_report() {
  local id="${1:-}" file="${2:-}" allow_pr=false
  [[ -n "$id" && -n "$file" ]] || usage "$SELF report <draft-id> <report-file> [--pr]"
  if [[ "${3:-}" == "--pr" ]]; then allow_pr=true; fi
  ledger_of "$id" >/dev/null
  [[ -f "$file" ]] || die "no file '$file'" 2
  command -v gh >/dev/null || die "gh (GitHub CLI) is required to link a report"
  local dir root rel nwo="" default="" vis="" blob path_uri remote url
  dir="$(cd "$(dirname "$file")" && pwd -P)"
  root="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" \
    || die "'$file' is not in a git repository. Ask the user which repository it belongs in, then open a PR with it" 3
  rel="$dir/$(basename "$file")"
  rel="${rel#"$root"/}"
  IFS=$'\t' read -r nwo default vis < <(cd "$root" && gh repo view --json nameWithOwner,defaultBranchRef,visibility \
    --jq '[.nameWithOwner, .defaultBranchRef.name, .visibility] | @tsv' 2>/dev/null) || true
  [[ -n "$nwo" ]] || die "$root has no GitHub repository that gh can see. Ask the user whether to push it and open a PR" 3
  blob="$(git -C "$root" hash-object -- "$rel")"
  path_uri="$(jq -rn --arg p "$rel" '$p | split("/") | map(@uri) | join("/")')"
  echo "Examined: $nwo ($vis), $rel, local content blob $blob"
  remote="$(gh api "repos/$nwo/contents/$path_uri?ref=$default" --jq '[.sha, .html_url] | @tsv' 2>/dev/null || true)"
  if [[ -n "$remote" && "${remote%%$'\t'*}" == "$blob" ]]; then
    url="${remote#*$'\t'}"
    report_claim "$id" "$rel" "Report $rel is on GitHub ($default)" "$url" \
      "$nwo $default:$rel blob $blob" "gh api repos/$nwo/contents/$path_uri?ref=$default --jq .sha"
    echo "status: merged"
    echo "link: $url"
    report_access_note "$vis" "$nwo"
    return 0
  fi
  local pr num prurl head headsha
  pr="$( (cd "$root" && gh pr list --state open --limit 100 --json number,url,headRefName,files 2>/dev/null) \
    | jq -r --arg p "$rel" 'map(select(any(.files[]?; .path == $p))) | first | select(.) | [.number, .url, .headRefName] | @tsv' 2>/dev/null || true)"
  if [[ -n "$pr" ]]; then
    IFS=$'\t' read -r num prurl head <<<"$pr"
    headsha="$(gh api "repos/$nwo/contents/$path_uri?ref=$(jq -rn --arg h "$head" '$h | @uri')" --jq .sha 2>/dev/null || true)"
    echo "status: in-pr"
    echo "pr: $prurl (#$num, branch $head)"
    if [[ "$headsha" != "$blob" ]]; then
      echo "REFUSED: PR #$num does not have your latest version of $rel. Commit and push it, then run report again."
      exit 3
    fi
    if $allow_pr; then
      report_claim "$id" "$rel" "Report $rel is in open PR #$num" "$prurl" \
        "$nwo PR #$num open, branch $head, $rel blob $blob" "gh pr view $num --repo $nwo --json state,url"
      echo "link: $prurl"
      report_access_note "$vis" "$nwo"
      return 0
    fi
    echo "REFUSED: the report is in PR #$num, which is not merged. Ask the user: merge it first (then run report again), or send with the PR link ($SELF report $id $file --pr)."
    exit 3
  fi
  if [[ -n "$remote" ]]; then
    echo "status: outdated"
    echo "REFUSED: $default has an older version of $rel than your file. Ask the user: open a PR with the update, or open and merge it. Then run report again."
  else
    echo "status: not-on-github"
    echo "REFUSED: $rel is not on GitHub ($default or an open PR). Ask the user: open a PR with it, open and merge it, or send without the report. Then run report again."
  fi
  exit 3
}

cmd_contact() {
  local sub="${1:-}"; shift || true
  mkdir -p "$CONFIG_DIR"
  [[ -f "$CONTACTS" ]] || echo '{"tenant_id": "", "contacts": {}}' >"$CONTACTS"
  case "$sub" in
    add)
      local alias="${1:-}" emails="${2:-}" name="" topic=""
      [[ -n "$alias" && -n "$emails" ]] || usage "$SELF contact add <alias> <email[,email...]> [--name N] [--topic T]"
      shift 2
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --name) name="$2"; shift 2 ;;
          --topic) topic="$2"; shift 2 ;;
          *) usage "unknown option '$1'" ;;
        esac
      done
      [[ "$alias" =~ ^[a-z0-9._-]+$ ]] || usage "alias must be lowercase [a-z0-9._-]"
      local e
      for e in ${emails//,/ }; do
        [[ "$e" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || usage "not an email/UPN: $e"
      done
      jq_update "$CONTACTS" --arg a "$alias" --arg e "$emails" --arg n "$name" --arg t "$topic" \
        '.contacts[$a] = ((.contacts[$a] // {}) + {name: $n, emails: ($e | split(",")), topic: $t})'
      echo "contact '$alias' saved"
      ;;
    chat)
      # 1:1 chats are 19:...@unq.gbl.spaces, group chats 19:...@thread.v2, and the
      # user's own notes chat 48:notes (Microsoft 365 connector, teams_list_chats).
      local alias="${1:-}" chat="${2:-}" re='^(19:[^[:space:]]+|48:notes)$'
      [[ -n "$alias" && "$chat" =~ $re ]] || usage "$SELF contact chat <alias> <chat-id>   (19:... or 48:notes)"
      jq -e --arg a "$alias" '.contacts | has($a)' "$CONTACTS" >/dev/null || die "no contact '$alias' (run: $SELF contact add ...)"
      jq_update "$CONTACTS" --arg a "$alias" --arg c "$chat" '.contacts[$a].chat_id = $c'
      echo "chat id for '$alias' saved"
      ;;
    list)
      jq -r '.contacts | to_entries[] | "\(.key)\t\(.value.name)\t\(.value.emails | join(","))\t\(.value.topic)\t\(.value.chat_id // "(no chat id)")"' "$CONTACTS"
      ;;
    tenant)
      [[ "${1:-}" =~ ^[0-9a-fA-F-]{36}$ ]] || usage "$SELF contact tenant <tenant-guid>"
      jq_update "$CONTACTS" --arg t "$1" '.tenant_id = $t'
      echo "tenant set"
      ;;
    *) usage "$SELF contact add|chat|list|tenant" ;;
  esac
}

cmd_style() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    show)
      echo "Style settings ($( [[ -f "$STYLE" ]] && echo "$STYLE" || echo "defaults; no $STYLE yet" ))"
      style_json | jq -r '"  bold: \(.bold)", (if (.banned | length) == 0 then "  banned terms: none" else "  banned terms:", (.banned | to_entries[] | "    \(.key)\(if .value != "" then " -> use \(.value)" else "" end)") end)'
      ;;
    bold)
      [[ "${1:-}" =~ ^(allow|never)$ ]] || usage "$SELF style bold allow|never"
      mkdir -p "$CONFIG_DIR"; [[ -f "$STYLE" ]] || echo '{}' >"$STYLE"
      jq_update "$STYLE" --arg v "$1" '.bold = $v'
      echo "bold: $1"
      ;;
    ban)
      local term="${1:-}" use=""
      [[ -n "$term" ]] || usage "$SELF style ban <term> [--use <replacement>]"
      shift
      if [[ "${1:-}" == "--use" ]]; then use="${2:-}"; shift 2 || usage "--use needs a replacement"; fi
      [[ $# -eq 0 ]] || usage "unknown option '$1'"
      [[ "$term" != *$'\n'* && "$term" != *$'\t'* && "$use" != *$'\n'* && "$use" != *$'\t'* ]] || usage "term and replacement must be single-line text"
      mkdir -p "$CONFIG_DIR"; [[ -f "$STYLE" ]] || echo '{}' >"$STYLE"
      jq_update "$STYLE" --arg t "$term" --arg u "$use" '.banned = ((.banned // {}) + {($t): $u})'
      echo "banned: $term${use:+ (use '$use')}"
      ;;
    unban)
      [[ -n "${1:-}" ]] || usage "$SELF style unban <term>"
      [[ -f "$STYLE" ]] || die "no style file at $STYLE; nothing to remove"
      jq -e --arg t "$1" '(.banned // {}) | has($t)' "$STYLE" >/dev/null || die "'$1' is not a banned term"
      jq_update "$STYLE" --arg t "$1" '.banned |= del(.[$t])'
      echo "unbanned: $1"
      ;;
    *) usage "$SELF style show|bold|ban|unban" ;;
  esac
}

cmd_health() {
  local fails=0 checked=0
  check() {
    checked=$((checked + 1))
    if eval "$2" >/dev/null 2>&1; then echo "  ✓ $1"; else echo "  ✗ $1 — $3"; fails=$((fails + 1)); fi
  }
  echo "teams-commander health"
  check "jq installed" "command -v jq" "install jq"
  check "shasum installed" "command -v shasum" "macOS ships it; check PATH"
  check "gh installed and signed in (report links)" "gh auth status" "brew install gh, then gh auth login"
  check "pbcopy available (backup send)" "command -v pbcopy" "the backup route hands the message over on the macOS clipboard"
  check "open available (backup send)" "command -v open" "the backup route opens the chat link with macOS open"
  check "Microsoft Teams desktop app installed (backup send)" "open -Ra 'Microsoft Teams'" "msteams:// links need the desktop app"
  check "state dir writable ($STATE_DIR)" "mkdir -p '$STATE_DIR' && test -w '$STATE_DIR'" "check permissions"
  check "contacts file present ($CONTACTS)" "test -f '$CONTACTS'" "run the setup skill"
  check "contacts file is valid JSON with contacts" "jq -e '.contacts | length > 0' '$CONTACTS'" "add a contact"
  check "a contact has a Teams chat id (connector send)" "jq -e 'any(.contacts[]; (.chat_id // \"\") != \"\")' '$CONTACTS'" "setup skill: teams-commander contact chat <alias> <chat-id>"
  check "style file valid JSON, if present ($STYLE)" "test ! -f '$STYLE' || jq -e 'type == \"object\"' '$STYLE'" "fix or delete it; defaults apply without it"
  echo "Checked: $checked · failed: $fails"
  [[ "$fails" -eq 0 ]]
}

main() {
  local cmd="${1:-}"; shift || true
  command -v jq >/dev/null || die "jq is required"
  case "$cmd" in
    new) cmd_new "$@" ;;
    claim) cmd_claim "$@" ;;
    refresh) cmd_refresh "$@" ;;
    drop) cmd_drop "$@" ;;
    message) cmd_message "$@" ;;
    report) cmd_report "$@" ;;
    show) cmd_show "$@" ;;
    verify) cmd_verify "$@" ;;
    html) cmd_html "$@" ;;
    send) cmd_send "$@" ;;
    sent) cmd_sent "$@" ;;
    link) cmd_link "$@" ;;
    open) cmd_open "$@" ;;
    contact) cmd_contact "$@" ;;
    style) cmd_style "$@" ;;
    health) cmd_health ;;
    hook-pre) cmd_hook_pre ;;
    *) usage "$SELF new|claim|refresh|drop|message|report|show|verify|html|send|sent|link|open|contact|style|health (see header)" ;;
  esac
}

main "$@"
