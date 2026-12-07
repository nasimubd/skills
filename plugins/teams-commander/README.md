# teams-commander

Draft Microsoft Teams messages where every factual claim is backed by evidence you can see, then send them through the Microsoft 365 connector once you approve.

Category: `productivity` · Keywords: developer productivity, Teams, messaging

## Why

A message you send under your name has to be true. This plugin makes the drafting
session prove each factual sentence (the command output, file line, execution, Teams
message or task it came from) and shows you that evidence before anything reaches
Teams. Unchecked claims block the send.

## Skills

| Command | What it does |
|---|---|
| `/teams-commander:message` | One command for the message: **draft** it (evidence shown for every fact, report linked from GitHub), **reply** to a chat, or **send** it through the Microsoft 365 connector once you say so |
| `/teams-commander:setup` | Adds contacts (alias → work email → Teams chat id) and optional style rules (bold off, banned and hype words) to local files that are never committed |
| `/teams-commander:health` | Checks the dependencies and local configuration |

## How messages read

Short Teams chat messages, not emails: a greeting only when the conversation calls for
one, bullet points, bold on the few things you need the reader to check, no hype, and a
polite, casual, professional tone. A report goes in as a GitHub link; if it is not on
GitHub yet, you are asked whether to open or merge the pull request first. The full
rules, with where each came from, are in [references/style.md](./references/style.md).

## How sending works

`send` renders the checked message as Teams formatting (real bullets, bold, links) and
Claude posts it with the claude.ai Microsoft 365 connector, then reads it back from the
chat. A hook lets the connector post only that exact message, to that contact's chat,
once, and only while its evidence is current. It never approves a send for you: you
say "send" for each draft. Details: [references/connector-send.md](./references/connector-send.md).

If the connector is unavailable, `open` is the backup: it opens the chat in the Teams
desktop app with the message on your clipboard, and you press ⌘V and Enter
([references/deep-link.md](./references/deep-link.md)).

## How reading works

Chats are read through the claude.ai Microsoft 365 connector, read-only. A direct
Microsoft Graph reader (no MCP) is planned and kept out of this release.

## Install

```
/plugin marketplace add nasimubd/skills
/plugin install teams-commander@skills
```

Then run `/teams-commander:setup` and `/teams-commander:health`.

## Requirements

The claude.ai Microsoft 365 connector (granting `ChatMessage.Send` and `Chat.Read`),
`jq`, `gh` (report links) and macOS `shasum`. The backup route also needs `pbcopy`,
`open` and the Microsoft Teams desktop app.

## Local files

| Path | Contents |
|---|---|
| `~/.config/teams-commander/contacts.json` | Contacts, their Teams chat ids, and an optional tenant id |
| `~/.config/teams-commander/style.json` | Optional style rules: `bold` (`allow` or `never`) and banned words with a preferred replacement |
| `~/.local/state/teams-commander/drafts/<id>/` | Each draft's message, evidence ledger and the HTML that was sent |
