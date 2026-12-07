#!/usr/bin/env bash
# Regression tests for the Microsoft 365 connector route: the HTML rendering, `send`,
# `sent`, the connector-gate hook, the link checks in `verify`, and `report`.
# Auto-discovered by test-marketplace-hook-regression-suite. Nothing reaches Teams or
# GitHub: the hook is fed the JSON Claude Code would send, and `gh` is a stub.
set -euo pipefail

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEAMS="$PLUGIN_ROOT/scripts/teams.sh"
HOOK="$PLUGIN_ROOT/hooks/connector-gate.sh"
TOOL="mcp__claude_ai_Microsoft_365__teams_send_chat_message"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export TEAMS_COMMANDER_STATE_DIR="$WORK/state"
export TEAMS_COMMANDER_CONFIG_DIR="$WORK/config"
export GH_STUB="$WORK/gh"
mkdir -p "$WORK/bin" "$GH_STUB"

# gh stub: repo view, api contents (by ref) and pr list, from files in $GH_STUB.
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
args="$*"
case "$1 $2" in
  "repo view") printf 'o/r\tmain\tPRIVATE\n' ;;
  "pr list") cat "$GH_STUB/prs.json" 2>/dev/null || echo '[]' ;;
  "auth status") exit 0 ;;
  api*)
    ref="${2##*ref=}"
    [[ -f "$GH_STUB/contents-$ref" ]] || exit 1
    read -r sha url <"$GH_STUB/contents-$ref"
    if [[ "$args" == *html_url* ]]; then printf '%s\t%s\n' "$sha" "$url"; else echo "$sha"; fi ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

PASS=0
FAIL=0
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    echo "  ✗ $desc: expected '$expected', got '$actual'"
  fi
}
status_of() { local s=0; "$@" >/dev/null 2>&1 || s=$?; echo "$s"; }
ledger() { echo "$TEAMS_COMMANDER_STATE_DIR/drafts/$1/ledger.json"; }

# The hook's decision for a send tool call: "deny" or "allow".
gate() { # <chatId> <body> [bodyType] [tool] [mentions-json]
  local out
  out="$(jq -n --arg t "${4:-$TOOL}" --arg c "$1" --arg b "$2" --arg bt "${3:-html}" --argjson m "${5:-[]}" \
    '{tool_name: $t, tool_input: ({chatId: $c, body: $b, bodyType: $bt} + (if ($m|length) > 0 then {mentions: $m} else {} end))}' \
    | bash "$HOOK")"
  if [[ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out" 2>/dev/null)" == "deny" ]]; then echo deny; else echo allow; fi
}
reason() { # same arguments as gate; prints the deny reason
  jq -n --arg c "$1" --arg b "$2" --arg t "$TOOL" '{tool_name: $t, tool_input: {chatId: $c, body: $b, bodyType: "html"}}' \
    | bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty'
}

CHAT="19:aaaa_bbbb@unq.gbl.spaces"
bash "$TEAMS" contact add jona jona@example.com --name "Jona" >/dev/null

# --- rendering --------------------------------------------------------------
bash "$TEAMS" new r1 >/dev/null
printf 'Morning Jona, intake 149 is **done** & live <today>.\nSecond line.\n\n- **Status:** passed 12/12\n• Report: [review notes](https://github.com/o/r/blob/main/docs/notes.md)\n* PR https://github.com/o/r/pull/3.\n\n1. Merge it?\n2) Close the task?\n' \
  | bash "$TEAMS" message r1 - >/dev/null 2>&1
assert_eq "html: paragraphs, lists, bold, links, escaping" \
  '<p>Morning Jona, intake 149 is <strong>done</strong> &amp; live &lt;today&gt;.<br>Second line.</p><ul><li><strong>Status:</strong> passed 12/12</li><li>Report: <a href="https://github.com/o/r/blob/main/docs/notes.md">review notes</a></li><li>PR <a href="https://github.com/o/r/pull/3">https://github.com/o/r/pull/3</a>.</li></ul><ol><li>Merge it?</li><li>Close the task?</li></ol>' \
  "$(bash "$TEAMS" html r1)"

# --- send needs a verified draft and a chat id --------------------------------
bash "$TEAMS" new d1 >/dev/null
printf 'Hi Jona, the 12:00 run processed **17,291** matters.\n\n- Nothing failed\n' | bash "$TEAMS" message d1 - >/dev/null
bash "$TEAMS" claim d1 --text "12:00 run processed 17,291 matters" --kind fact \
  --source-type n8n-execution --source "exec 7203" --excerpt "matters: 17291" --reproduce "n8n get execution 7203" >/dev/null
assert_eq "send refuses a draft that never passed verify" "3" "$(status_of bash "$TEAMS" send d1 jona)"
bash "$TEAMS" verify d1 >/dev/null
assert_eq "send refuses a contact without a chat id" "1" "$(status_of bash "$TEAMS" send d1 jona)"
assert_eq "contact chat rejects a malformed id" "2" "$(status_of bash "$TEAMS" contact chat jona not-a-chat)"
assert_eq "contact chat rejects an unknown alias" "1" "$(status_of bash "$TEAMS" contact chat nobody "$CHAT")"
bash "$TEAMS" contact chat jona "$CHAT" >/dev/null
bash "$TEAMS" contact add jona jona@example.com --name "Jona A" >/dev/null
assert_eq "re-adding a contact keeps its chat id" "$CHAT" \
  "$(jq -r '.contacts.jona.chat_id' "$TEAMS_COMMANDER_CONFIG_DIR/contacts.json")"
assert_eq "contact list shows the chat id" "1" "$(bash "$TEAMS" contact list | grep -c "$CHAT")"

args="$(bash "$TEAMS" send d1 jona 2>/dev/null)"
BODY="$(jq -j .body <<<"$args")"
assert_eq "send prints the contact's chat id" "$CHAT" "$(jq -r .chatId <<<"$args")"
assert_eq "send asks for an HTML body" "html" "$(jq -r .bodyType <<<"$args")"
assert_eq "send prints the rendered message" "$(bash "$TEAMS" html d1 | tr -d '\n')" "$BODY"

# --- the gate -------------------------------------------------------------------
assert_eq "gate ignores other tools" "allow" "$(gate "$CHAT" "anything" html Bash)"
assert_eq "gate denies a body nobody prepared" "deny" "$(gate "$CHAT" "<p>hello</p>")"
assert_eq "gate denies a tampered body" "deny" "$(gate "$CHAT" "${BODY/17,291/18,000}")"
assert_eq "gate denies the right body to another chat" "deny" "$(gate "19:other@thread.v2" "$BODY")"
assert_eq "gate denies a plain-text body" "deny" "$(gate "$CHAT" "$BODY" text)"
assert_eq "gate denies @mentions" "deny" "$(gate "$CHAT" "$BODY" html "$TOOL" '[{"id":"x","displayName":"X"}]')"
assert_eq "none of the denials used up the prepared send" "null" "$(jq -r '.prepared.used_at' "$(ledger d1)")"
assert_eq "gate allows the prepared body to its chat" "allow" "$(gate "$CHAT" "$BODY")"
assert_eq "allowing records when it was passed to Teams" "1" "$(jq -r '.prepared.used_at | length > 0 | if . then 1 else 0 end' "$(ledger d1)")"
assert_eq "gate denies the same body a second time" "deny" "$(gate "$CHAT" "$BODY")"
assert_eq "the second denial says to read the chat first" "1" "$(reason "$CHAT" "$BODY" | grep -c 'Read the chat')"

# A passed send survives an edit, so it cannot be prepared again without --retry.
assert_eq "send refuses again without --retry" "3" "$(status_of bash "$TEAMS" send d1 jona)"
args="$(bash "$TEAMS" send d1 jona --retry 2>/dev/null)"
assert_eq "--retry prepares it again" "allow" "$(gate "$CHAT" "$(jq -j .body <<<"$args")")"

# Confirming the send closes the draft for good.
assert_eq "sent needs a numeric message id" "2" "$(status_of bash "$TEAMS" sent d1 abc)"
bash "$TEAMS" sent d1 1796386981014 >/dev/null
assert_eq "sent is idempotent" "1" "$(bash "$TEAMS" sent d1 1796386981014 >/dev/null; jq '.sent | length' "$(ledger d1)")"
assert_eq "show reports the sent message" "1" "$(bash "$TEAMS" show d1 | grep -c 'Sent: .* to jona, Teams message 1796386981014')"
assert_eq "send refuses a draft that was sent" "3" "$(status_of bash "$TEAMS" send d1 jona --retry)"
assert_eq "gate denies a draft that was sent" "deny" "$(gate "$CHAT" "$BODY")"

# Editing after send-prepare cancels it; stale evidence after prepare is caught.
bash "$TEAMS" new d2 >/dev/null
printf 'Hi Jona, the run is clean.\n' | bash "$TEAMS" message d2 - >/dev/null
bash "$TEAMS" claim d2 --text "run is clean" --kind fact --source-type command --source "x" --excerpt "ok" >/dev/null
bash "$TEAMS" verify d2 >/dev/null
B2="$(bash "$TEAMS" send d2 jona 2>/dev/null | jq -j .body)"
printf 'Hi Jona, the run is clean (edited).\n' | bash "$TEAMS" message d2 - >/dev/null
assert_eq "an edit cancels the prepared send" "deny" "$(gate "$CHAT" "$B2")"
bash "$TEAMS" verify d2 >/dev/null
B2="$(bash "$TEAMS" send d2 jona 2>/dev/null | jq -j .body)"
jq '.claims[0].captured_at = "2020-01-01T00:00:00Z"' "$(ledger d2)" >"$WORK/l" && mv "$WORK/l" "$(ledger d2)"
assert_eq "evidence gone stale after prepare is denied" "deny" "$(gate "$CHAT" "$B2")"
assert_eq "the stale denial says why" "1" "$(reason "$CHAT" "$B2" | grep -c 'stale')"

# The override: a written reason, recorded, instead of the evidence check.
bash "$TEAMS" new d3 >/dev/null
printf 'Thanks Jona.\n' | bash "$TEAMS" message d3 - >/dev/null
assert_eq "override needs a real reason" "2" "$(status_of bash "$TEAMS" send d3 jona --override short)"
assert_eq "override with a placeholder is refused" "2" "$(status_of bash "$TEAMS" send d3 jona --override "<reason here>")"
B3="$(bash "$TEAMS" send d3 jona --override "user asked to send a plain thank-you" 2>/dev/null | jq -j .body)"
assert_eq "an overridden draft passes the gate" "allow" "$(gate "$CHAT" "$B3")"
assert_eq "the override reason is in the ledger" "user asked to send a plain thank-you" "$(jq -r '.prepared.override' "$(ledger d3)")"

# The wrapper fails open on input it cannot read.
assert_eq "garbage input is allowed" "" "$(printf 'not json' | bash "$HOOK")"

# --- link checks in verify ----------------------------------------------------
bash "$TEAMS" new k1 >/dev/null
bash "$TEAMS" claim k1 --text "Is it ready?" --kind question >/dev/null
printf 'Details: /Users/someone/repo/docs/report.md\n' | bash "$TEAMS" message k1 - >/dev/null 2>&1
assert_eq "a local path is refused" "3" "$(status_of bash "$TEAMS" verify k1)"
assert_eq "storing it warns on stderr" "1" \
  "$(printf 'see ~/notes/plan.md\n' | bash "$TEAMS" message k1 - 2>&1 >/dev/null | grep -c 'link: local path ~/notes/plan.md')"
printf 'Details are in report.md.\n' | bash "$TEAMS" message k1 - >/dev/null 2>&1
assert_eq "a file named without a link is refused" "3" "$(status_of bash "$TEAMS" verify k1)"
assert_eq "the refusal names the file" "1" "$(bash "$TEAMS" verify k1 | grep -c 'file report.md is named without a link')"
printf 'Details are in the [report](https://github.com/o/r/blob/main/report.md).\n' | bash "$TEAMS" message k1 - >/dev/null 2>&1
assert_eq "a GitHub link without evidence is refused" "3" "$(status_of bash "$TEAMS" verify k1)"
bash "$TEAMS" claim k1 --text "report is on main" --kind fact --source-type github \
  --source "https://github.com/o/r/blob/main/report.md" --excerpt "o/r main:report.md blob 1" >/dev/null
assert_eq "a GitHub link with evidence passes" "0" "$(status_of bash "$TEAMS" verify k1)"
printf 'Ordinary text with example.com and version 1.2 passes.\n' | bash "$TEAMS" message k1 - >/dev/null 2>&1
assert_eq "ordinary text is not a file reference" "0" "$(status_of bash "$TEAMS" verify k1)"

# --- report -------------------------------------------------------------------
REPO="$WORK/repo"
mkdir -p "$REPO/docs"
git -C "$REPO" init -q
printf '# Report\n' >"$REPO/docs/report.md"
BLOB="$(git -C "$REPO" hash-object docs/report.md)"
bash "$TEAMS" new p1 >/dev/null
printf 'plain\n' >"$WORK/loose.md"
assert_eq "a report outside git is refused" "3" "$(status_of bash "$TEAMS" report p1 "$WORK/loose.md")"
assert_eq "a report not on GitHub is refused" "3" "$(status_of bash "$TEAMS" report p1 "$REPO/docs/report.md")"
assert_eq "it says the report is not on GitHub" "1" "$(bash "$TEAMS" report p1 "$REPO/docs/report.md" | grep -c 'status: not-on-github')"

echo "0000 https://github.com/o/r/blob/main/docs/report.md" >"$GH_STUB/contents-main"
assert_eq "an older copy on main is refused" "3" "$(status_of bash "$TEAMS" report p1 "$REPO/docs/report.md")"
assert_eq "it says main is outdated" "1" "$(bash "$TEAMS" report p1 "$REPO/docs/report.md" | grep -c 'status: outdated')"

echo '[{"number":7,"url":"https://github.com/o/r/pull/7","headRefName":"docs/report","files":[{"path":"docs/report.md"}]}]' >"$GH_STUB/prs.json"
echo "$BLOB https://github.com/o/r/blob/docs/report/docs/report.md" >"$GH_STUB/contents-docs%2Freport"
assert_eq "a report in an open PR is refused without --pr" "3" "$(status_of bash "$TEAMS" report p1 "$REPO/docs/report.md")"
assert_eq "it names the PR" "1" "$(bash "$TEAMS" report p1 "$REPO/docs/report.md" | grep -c 'pr: https://github.com/o/r/pull/7')"
assert_eq "--pr records the PR link" "0" "$(status_of bash "$TEAMS" report p1 "$REPO/docs/report.md" --pr)"
assert_eq "the PR link is evidence" "https://github.com/o/r/pull/7" \
  "$(jq -r '.claims[] | select(.source_type == "github") | .source' "$(ledger p1)")"

echo "$BLOB https://github.com/o/r/blob/main/docs/report.md" >"$GH_STUB/contents-main"
out="$(bash "$TEAMS" report p1 "$REPO/docs/report.md")"
assert_eq "a merged report is linked from main" "1" "$(grep -c 'link: https://github.com/o/r/blob/main/docs/report.md' <<<"$out")"
assert_eq "a private repository gets an access note" "1" "$(grep -c 'note: o/r is private' <<<"$out")"
assert_eq "the main link replaces the PR evidence" "https://github.com/o/r/blob/main/docs/report.md" \
  "$(jq -r '[.claims[] | select(.source_type == "github") | .source] | join(" ")' "$(ledger p1)")"
printf 'The [report](https://github.com/o/r/blob/main/docs/report.md) is ready.\n' | bash "$TEAMS" message p1 - >/dev/null 2>&1
assert_eq "a message with the recorded link verifies" "0" "$(status_of bash "$TEAMS" verify p1)"

echo "test-connector-send.sh: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
