# teams-commander — maintainer notes

**Hub**: [Root CLAUDE.md](../../CLAUDE.md) | **Sibling**: [plugins/CLAUDE.md](../CLAUDE.md)

Invariants and decisions that aren't obvious from reading the code.

## Decisions (2026-10-28, user-approved)

- A plugin, not an MCP server: MCP tool schemas cost context on every turn.
- Sending was **tier 1 only** at first: the chat opens in the Teams app, the message is
  on the clipboard, and the user pastes it and presses Enter. The claude.ai Microsoft 365
  connector could not send then (`Missing scope 'ChatMessage.Send'`, six attempts in
  October 2026), and the Azure CLI Graph token has no `Chat.*` scopes. Superseded on
  2026-12-07, below.
- Category `productivity`, the existing category for messaging plugins; no new
  category was added.
- Every factual claim needs evidence the user can see (the user's rule, quoted in
  `references/evidence.md`).

## Connector sending is the default (2026-12-07, user-approved)

`get_granted_scopes` now lists `ChatMessage.Send` and `Chat.Create`, so **tier 2 is built
and is the default**: `send` prepares the exact HTML body, Claude posts it with
`teams_send_chat_message`, reads it back, and `sent` records the message id. Tier 1
(`open`) stays as the backup. Power Automate (tier 3) stays documented, not built.
Details and the connector's documented behaviour: `references/connector-send.md`.

The same request set the drafting rules now in `references/style.md`: no hype, bullet
points, bold on what needs highlighting, a clean message, a greeting only when the
conversation calls for one, and a natural, polite, casual-professional tone. Hype is
blocked with the existing `style ban` list, not new code (user's choice). The approved
words: excited, thrilled, amazing, awesome, incredible, huge, massive, game-changer,
seamless, seamlessly, robust, powerful, cutting-edge, world-class, best-in-class,
revolutionary. `!` and emoji are not checked (also the user's choice).

Reports are **linked from GitHub**: `report` finds whether the file is merged, in an open
PR or not on GitHub, records the link as evidence when it is ready, and otherwise exits 3
so the skill asks the user whether to open or merge the PR.

## One message command (2026-10-28, user decision)

`draft`, `reply` and `send` were merged into one skill, `message`, which picks the action
from the request; `setup` and `health` stay separate, as the repository convention requires
for service-backed plugins. The user found five commands too complex to use.

## Reading is deferred (2026-10-28)

Reading stays on the claude.ai Microsoft 365 connector for now (user decision). A
direct Microsoft Graph reader (delegated `Chat.Read`, which Microsoft's permissions
reference lists as "AdminConsentRequired: No"; refresh token in the Keychain; compact
text output) was built and tested offline, then kept out of this release. Its first
live sign-in returned `AADSTS65004: User declined to consent to access the app`, so
whether the tenant allows self-consent is still unknown. Classify sign-in failures by
the AADSTS code, never by wording: a first version matched the word "consent" and
misreported that decline as "admin approval needed".

## The gate is in code, on both routes

1. `teams-commander` (`bin/`, dispatching to `scripts/teams.sh`) stores a SHA-256 of the
   message when `verify` passes. `send`, `link` and `open` refuse if the stored hash is
   missing, differs from the current message, or any fact has gone unverified or stale
   since. Status is **derived** every time from the evidence and the clock, never
   stored, so it cannot be set by hand.
2. `hooks/connector-gate.sh` (calling `teams.sh hook-pre`) denies every
   `teams_send_chat_message` call whose body is not, byte for byte, one `send` prepared
   from a draft that still passes the check above, to that contact's chat, once. It
   prints nothing to allow, so the normal permission prompt still applies: it can refuse
   a send, never approve one. Escape: `send --override "<reason>"`, kept in the ledger.
3. `hooks/evidence-gate.sh` denies any Bash command that launches a Teams chat link
   (`open`, `osascript`, `xdg-open`, `webbrowser`) unless it carries
   `TEAMS-SEND-OK: <10+ char reason>`. The sanctioned path, `teams-commander open`, passes
   because the URL is built inside the script and never appears on the command line.

Both hooks fail open on input they cannot read, so they can never block all Bash or
connector use. Removing a hook leaves its route bypassable: the script alone can be
skipped by calling the connector, or building the URL, by hand.

## Things that look wrong but are deliberate

- **The send fingerprint is of the HTML, not the message.** The hook only sees the tool
  call's `body`, so that is what must match. `render_html` is deterministic and writes
  no trailing newline; changing it changes every fingerprint, which is fine because
  `send` re-renders each time.
- **A used send survives an edit.** `unprepare` clears a prepared send on any change,
  except one already passed to Teams (`used_at`): that record is what stops a draft
  going out twice. Preparing it again needs `send --retry`, after reading the chat.
- **`verify` refuses any document name without a link** (`report.md`, `notes.pdf`), not
  only local paths. The recipient cannot open either. False positives are cheap: link the
  file, or rephrase.
- **No PostToolUse hook records the message id.** The shape of `tool_response` for
  connector tools is not documented, so `sent` is an explicit step after the read-back;
  the `used_at` check already blocks a second send without it.
- **The link carries no `message=`; the clipboard is the only copy** (live tests,
  2026-10-28, `references/deep-link.md`). With the text in the link as well as on the
  clipboard the user got two copies; Teams also doubled link text on its own, ignored it
  when the chat had a saved draft, and dropped line breaks. Do not add `message=` back.
- **`msteams://teams.microsoft.com/...`, not `https://`.** Microsoft's "Configure deep
  links" page documents `msteams://` as opening the desktop client directly, skipping the
  browser's chooser page. It needs the desktop app, which `health` checks.
- **Trailing newlines are stripped from the clipboard** but kept in the stored message.
- **Stale after 6 hours** (`TEAMS_EVIDENCE_MAX_AGE_MIN=360`): long enough for one
  working session, short enough that "the run finished cleanly" is re-checked the next
  morning.
- **`refuse_secrets` rejects some harmless text** that looks like `token=abcdef`.
  False positives are cheap (rephrase the excerpt); a stored credential is not.

## Style settings are enforced by `verify`, not only written down

`style.json` (`bold`, `banned`) lives in the config dir with the contacts, never in the
repository: the rules are one person's and may name internal terms. `style_problems` is
the single check. `verify` refuses on it (exit 3), `require_verified` repeats it so a rule
added after `verify` still blocks `open`, and `message` prints it as a non-blocking
`style:` warning. Absent file means defaults (bold allowed, nothing banned), and
`style show` never creates it. Banned terms match **whole words, case-insensitively**, so
`POC` does not flag "pocket"; a `style.json` that is not valid JSON **fails closed**: `verify` and `open` refuse with
"style file ... is not valid JSON" and `health` fails, because silently falling back to the
defaults would switch the user's rules off without telling them. Fix or delete the file;
drafting and `message` itself are never blocked by it.

The two rules come from what the user actually asked for (the history shows one "no
bold" and one "do not use POC, name the application"), not from a guessed list. Add a
rule type only when a real correction needs it.

## Tests

`tests/test-teams.sh` (drafting CLI, `open`/`pbcopy` stubbed),
`tests/test-evidence-gate.sh` (Bash hook decisions) and `tests/test-connector-send.sh`
(rendering, `send`/`sent`, the connector hook fed the JSON Claude Code sends, the link
checks, and `report` against a stub `gh`). All are auto-discovered by
`mise run test-marketplace-hook-regression-suite`.
