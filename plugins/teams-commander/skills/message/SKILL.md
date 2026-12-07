---
name: message
description: Use when the user asks to draft, reply to or send a Teams message. Every fact is evidenced; send posts it through the Microsoft 365 connector. TRIGGERS - draft a message, reply in Teams, send it
allowed-tools: Read, Bash, Grep, Glob
argument-hint: <contact> <what to say> | reply <contact> | send [<draft-id>]
---

# Teams message: draft, reply, send

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

One command for the whole message. Decide from the user's words what they want:

| The user asks to… | Do |
|---|---|
| draft, write or improve a message for someone | **Draft** (steps 0-6) |
| answer, reply to, or read what someone wrote | **Reply** (steps 0-6, answering each question) |
| send it, send the message | **Send** (step 7) |

"Draft and send" in one request means: draft, show it, and send only after the user has
seen the message and its evidence and said to send.

The user sends this message under their own name. A claim that turns out to be untrue
costs them credibility with the recipient, so **nothing goes into the message that you
have not checked in this session.** Recalled memory, earlier chat turns and your own
summaries are leads, not evidence: re-check them at the source.

Every step uses the plugin's `teams-commander` command, on the Bash PATH while the
plugin is enabled. The Microsoft 365 connector tools (`chat_message_search`,
`read_resource`, `teams_list_chats`, `teams_send_chat_message`) load on demand.

## Execution

### 0. Read the chat first (read-only)

Before every draft, read the latest messages between the user and this contact:
`chat_message_search` (filter by sender and `afterDateTime`), then `read_resource` on a
message URI for the full text. Note:

- **When the last exchange was and who wrote last.** This decides the greeting (step 5).
- For a reply, **each question asked**, word for word, with its message id and time.
  Each becomes a claim (`--source-type teams-message --source "<chat> <message id>
  <time>"`); answer in the same order, one or two sentences each.
- **Skip any message that contains a credential** (password, login, token, key). Do not
  open, quote or store it; tell the user one was skipped.

### 1. Work out the ask

The recipient (an alias from `teams-commander contact list`), the purpose (review
request, go-live approval, decisions, access request, end-of-day report, reply,
follow-up) and the one thing the recipient must do. Pick the matching template in
[references/templates.md](../../references/templates.md). If the purpose or the recipient
is unclear, ask before drafting.

### 2. Gather evidence first, then write

Collect evidence read-only for every fact you expect to state: run the command, read the
file, open the execution, read the Teams message. Prefer sources a reviewer can re-run.
What counts is in [references/evidence.md](../../references/evidence.md).

### 3. Record the draft and its claims

```bash
ID="$(teams-commander new)"
teams-commander claim "$ID" --kind fact --text "12:00 UTC run processed 17,291 matters" \
  --source-type n8n-execution --source "execution 7203" \
  --excerpt "matters: 17291, pages: 88, status: success" \
  --reproduce "n8n: get execution 7203"
teams-commander claim "$ID" --kind question --text "OK to close the task?"
teams-commander claim "$ID" --kind opinion --text "Keep Beta separate"
```

- `fact` needs `--source-type`, `--source` and a word-for-word `--excerpt`; without them
  it is **unverified** and blocks sending. `opinion` is worded as a recommendation
  ("I'd suggest…"); `question` is anything you ask. Could not verify it? Drop it or ask.

### 4. Link the report, if there is one

A report or any other document goes in as a **GitHub link**, never a local path or a bare
file name: `verify` refuses both, and a GitHub link without evidence.

```bash
teams-commander report "$ID" <path/to/report.md>
```

| `status:` | Meaning | Do |
|---|---|---|
| `merged` (exit 0) | On the default branch, same content as the file | Use the printed `link:` |
| `in-pr` (exit 3) | In an open PR, not merged | Ask: merge it first (recommended, the link then points at the default branch), or send with the PR link (`report "$ID" <file> --pr`) |
| `outdated`, `not-on-github` (exit 3) | GitHub has an older copy, or none | Ask: open a PR with it, open and merge it, or send without the report |

Open or merge the PR only after the user answers, following that repository's own git
rules, then run `report` again: it records the link as evidence. A `note:` line means the
repository is private; tell the user the recipient needs access.

### 5. Write the message

Follow [references/style.md](../../references/style.md). Run `teams-commander style show`
first: banned words (hype included) and the bold setting are enforced by `verify`.

- **Greeting from step 0.** Same conversation today or a quick follow-up: no greeting,
  start with the point. First message of the day or a new topic: one short greeting in
  the recipient's register. Never the same opener out of habit; no sign-off.
- **Bullet points** for the facts (`- ` lines become real bullets in Teams); numbered
  lines for questions the recipient answers one by one.
- **Bold** only what the reader must act on or check: the status, a decision, a number, a
  deadline. Two or three per message.
- **No hype**: plain verbs, no superlatives, no exclamation marks, no emoji.
- **Tone**: polite and professional, in a casual voice, as one colleague to another.
  Short, with the ask at the end as a question.

```bash
teams-commander message "$ID" - <<'EOF'
...
EOF
```

### 6. Verify and show the user

```bash
teams-commander verify "$ID"   # exit 3 = refused; fix and re-run
teams-commander show "$ID"
```

Show, in this order: the message as the recipient will see it; the evidence table from
`show`; the report link and its status; anything left out and why; for a reply, each
answer that is your recommendation rather than a checked fact. Never present a draft
`verify` refused. Keep the draft id in your reply so the user can say "send it".

### 7. Send through the Microsoft 365 connector

Only when the user has said to send **this** draft to **this** contact. An approval does
not carry over to a new or edited draft. "Send it" with no id means the draft just shown.

```bash
teams-commander send "<draft-id>" "<contact>"
```

It prints `{chatId, bodyType, body}`. Call `mcp__claude_ai_Microsoft_365__teams_send_chat_message`
with exactly those three values: no edits, no `mentions`. The `connector-gate` hook
refuses any other body or chat, a draft that changed or went stale, and a second send.
Then confirm it arrived:

1. `read_resource` on the `resource` URI the connector returned; check that the text,
   bullets, bold and links came through.
2. `teams-commander sent "<draft-id>" "<message id>"`.
3. Tell the user it was sent, when (UTC), and that you read it back.

If the call failed or its result is unclear, read the chat first; only if the message is
not there, run `send ... --retry`. Never say a message was sent without the read-back.
A contact without a chat id: run the setup skill. No chat exists yet: ask the user before
creating one with `teams_create_chat`.

**Backup:** when the connector is not connected, or the user wants to paste it
themselves, `teams-commander open "<draft-id>" "<contact>"` opens the chat in the Teams
app with the message on the clipboard ([references/deep-link.md](../../references/deep-link.md)).
Tell the user to click the compose box, press ⌘V once (⌘A first if an old draft is
there), check it, then press Enter. Nothing is sent until they do. The tiers, the gate
and the connector's behaviour: [references/connector-send.md](../../references/connector-send.md).

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `verify` exits 3 "unverified" or "stale" | A fact has no evidence, or it is older than 6 h | Gather or re-check it (`refresh`), or drop/rephrase the claim |
| `verify` exits 3 with `style:` lines | The message breaks a rule in `style show` (bold, banned or hype words) | Rewrite the message; change a rule only if the user says so |
| `verify` exits 3 with `link:` lines | A local path, an unlinked file name, or a GitHub link with no evidence | Link the file with `report` (step 4) |
| `claim` exits 2 "credential" | The excerpt looks like a token or password | Quote the fact around it; never store credentials |
| `send` exits 1 "no Teams chat id" | The contact has no chat id | Setup skill: find it with `teams_list_chats`, then `contact chat` |
| Hook: "not a prepared, evidence-checked draft" | The body was retyped or edited after `send` | Pass `body` exactly as `send` printed it |
| Hook or `send`: "already passed to Teams" | That prepared send was used | Read the chat; `send --retry` only if the message is not there |
| `send` exits 3 "already sent" | `sent` recorded it | Make a new draft for a new message |
| Connector `403 Missing scope` | Consent lapsed | `get_granted_scopes`; ask the user to sign in again via `/mcp`; use the backup meanwhile |
| Formatting lost in the read-back | The connector's sanitizer dropped a tag | Compare with `teams-commander html`; record it in `references/connector-send.md` |
| `report` exits 1 "gh ... required" | GitHub CLI missing or signed out | `brew install gh`, then `gh auth login` |
| Search returns a truncated message | Search snippets are cut short | `read_resource` on the message URI |
| `teams-commander: command not found` | Plugin not enabled, or installed mid-session | Enable it, then `/reload-plugins`; until then `bash <repo>/plugins/teams-commander/bin/teams-commander` |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If Teams or the connector drifted, update this
   file and record it, with the date, in `references/connector-send.md` (connector) or
   `references/deep-link.md` (backup route).
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.
4. **Did the user correct the style or a fact?** For a style rule the user states as
   standing (no bold, a word never to use), set it with `teams-commander style` so it is
   enforced; record the general convention in `references/style.md`. A fact correction
   means the evidence step missed something.

Only update if the issue is real and reproducible — not speculative.
