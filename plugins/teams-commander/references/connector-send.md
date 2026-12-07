# Sending through the Microsoft 365 connector

## Tiers

| Tier | Method | Who presses Send | Status |
|---|---|---|---|
| 1 | Chat opened in the Teams app, message on the clipboard (`open`) | The user | Built, backup ([deep-link.md](./deep-link.md)) |
| **2** | claude.ai Microsoft 365 connector, `teams_send_chat_message` (`send`), gated by a hook | Claude, after the user says send | **Built, default** (2026-12-07) |
| 3 | Power Automate "Post message in a chat" as the user | A flow | Not built |

## Why tier 2 became possible

- October 2026: the connector refused to send, `Missing scope 'ChatMessage.Send'`
  (six attempts), so the plugin shipped tier 1 only.
- 2026-12-07: `get_granted_scopes` lists `ChatMessage.Send`, `Chat.Create`, `Chat.Read`
  and `ChatMessage.Read` for the signed-in account. The user chose the connector as the
  default route, with tier 1 kept as the backup.

## The tool

From the connector's own description of `teams_send_chat_message` (read 2026-12-07):

- "Post a new message in an existing Teams chat (1:1, group, or meeting chat) as the
  signed-in user. The chat must already exist; this tool cannot create new chats (use
  teams_create_chat)."
- `bodyType` `html` "is sanitized against a narrow allowlist (headings, paragraphs,
  links, lists, basic formatting, tables, pre) before posting; tags outside the
  allowlist, including `<img>`, `<style>`, `<span>`, and all scripts/iframes/event
  handlers, are stripped." Images cannot be sent: say "screenshot in my next message"
  and let the user paste it, never "attached".
- Chat ids: 1:1 `19:...@unq.gbl.spaces`, group and meeting `19:...@thread.v2`, the
  user's own notes chat `48:notes`. `teams_list_chats` lists them.
- It returns the new message id and a `teams:///` resource URI that `read_resource`
  reads back. Sends are rate-limited per user.

## What `send` renders

`teams-commander send` turns the stored message into this HTML subset, and nothing else
(`teams-commander html <draft>` prints it without preparing a send):

| In the message | In Teams |
|---|---|
| Lines separated by a blank line | Paragraphs (`<p>`); lines inside one are joined with `<br>` |
| `- `, `* ` or `• ` at the start of a line | A bulleted list (`<ul><li>`) |
| `1. ` or `1) ` at the start of a line | A numbered list (`<ol><li>`) |
| `**text**` | Bold (`<strong>`) |
| `[text](https://…)` and bare `https://…` | Links (`<a href>`) |
| `&`, `<`, `>` | Escaped, so they show as typed |

A URL inside bold text is not made a link; put the link outside the bold.

## The gate

`send` refuses a draft that has not passed `verify` in its current form (the same
`require_verified` check `open` uses), renders the HTML, and records in the ledger the
contact, its chat id, the SHA-256 of the HTML and of the message. It prints the exact
tool arguments.

`hooks/connector-gate.sh` runs before every `teams_send_chat_message` call and denies it
unless all of these hold:

- the body's SHA-256 matches a prepared draft (so the body was not retyped or edited);
- `bodyType` is `html` and there are no `mentions`;
- the chat id is the one recorded for that contact;
- the draft has not been sent, and this prepared send has not been used already;
- the message has not changed since `send`, and its evidence is still current.

When all hold it prints nothing and records `used_at`: the call then goes through the
normal permission flow. The hook only ever denies; it never approves a send.

- **Once per prepare.** A used send can be prepared again only with `send --retry`,
  after reading the chat and finding the message is not there. `sent <draft> <id>`
  records the Teams message id after the read-back, and closes the draft for good.
- **Escape.** `send --override "<reason, 10+ characters>"` prepares a body without the
  evidence check and keeps the reason in the ledger. A marker in the body, as the Bash
  hook uses, would reach the recipient, so the escape lives in the command.
- **Fail-open.** If the hook cannot read its input or run the gate, it allows the call,
  like every hook in this repository. The check itself never fails open: a body it cannot
  match is denied.

The hook matches the tool by its full name. If the connector is renamed, change the
matcher in `hooks/hooks.json` and `SEND_TOOL` in `scripts/teams.sh` together.

## Live checks (2026-12-07)

| Check | Result |
|---|---|
| Claude Code runs the hook on the connector tool | A headless session (`claude -p --plugin-dir plugins/teams-commander`, Claude Code 2.1.337) called `teams_send_chat_message` with an unprepared body to `48:notes`. The call returned `PreToolUse:mcp__claude_ai_Microsoft_365__teams_send_chat_message hook error: Blocked by teams-commander: this message is not a prepared, evidence-checked draft, ...`, not "Message posted". |
| A prepared send passes and posts | `send` → gate printed nothing and set `used_at` → the connector returned `Message posted to chat.` with id `1796656208557` in `48:notes`. |
| Formatting survives | `read_resource` on the returned URI showed `<p>`, `<ul><li>`, `<strong>`, `<a href>` and `<ol><li>` exactly as sent; Teams only added newlines between blocks. `<br>` (two lines in one paragraph) was not part of this test. |
| No second send | After `sent`, the gate denied the same body ("already sent") and `send --retry` exited 3. |

- `48:notes` works as the user's own notes chat even though `teams_list_chats` does not
  list it. A `oneOnOne` chat whose only listed member is the user is **not** necessarily
  a self-chat: one such chat here had a second account's id in its chat id. Use
  `48:notes` for test sends.
- `chat_message_search` did not return the message sent to `48:notes` minutes later, so
  it cannot confirm what is or is not in that chat; read messages by their URI instead.
