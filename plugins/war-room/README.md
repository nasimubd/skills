# war-room

Turn iTerm2 into a war room for parallel Claude Code work: one tab group per lane, a plain-English handoff for every item at the end of a shift, and one click to bring it all back.

You run many pieces of work at once: support tickets, go-lives, ongoing work, backlog. Each
lives in its own folder with its own Claude conversation. At the end of a shift everything
gets closed; at the next one, often after a weekend, you rebuild it from memory. war-room
makes the computer remember instead.

## How a day looks

1. **End of shift: `war-room close`.** For every item it records the facts (branch,
   uncommitted files, Claude session state), and Claude writes a short plain-English summary:
   where it stands, the next step, what it is waiting on. An open conversation writes its own;
   the rest are summarised from a throwaway copy that is never saved. You correct any line with
   `war-room note`; your words always win.
2. **Computer off.** Nothing runs in the background and nothing needs a clean shutdown. The
   handoffs stay in a private folder on your Mac and outlive Claude's own 30-day history.
3. **Next shift: one click, `war-room open`.** One iTerm2 window with a Brief tab and a named,
   coloured **tab group per lane**. Three support tickets are three tabs in the SUPPORT group;
   backlog and low priority start folded. Each tab opens in its folder, shows its card, and has
   the command that continues its Claude conversation typed at the prompt. **You press Enter.**
   Clicking twice never duplicates anything, and nothing is ever closed for you.

```
  War Room   Monday 7 December, 08:16
  Your last shift ended Friday at 18:02.

  Needs you first
    1  Billing export — goes live in 2 days.
    2  #1042 Login times out on mobile — waiting for the customer to send the logs.
    3  #1093 Wrong totals on invoice — waiting on your approval of the failing test.

  GO-LIVE  1  ·  fixed date
    Billing export · due Wed 9 Dec  —  Run the export dry run on the staging copy, …
  SUPPORT  3  ·  expedite
    #1042 Login times out on mobile  —  waiting for the customer to send the logs
    …
```

## Lanes

| Lane | Code | Meaning |
|---|---|---|
| GO-LIVE | `live` | fixed date; shown first so urgent tickets cannot quietly push deadlines aside |
| SUPPORT | `sup` | expedite |
| IN PROGRESS | `wip` | active work; the brief warns above your work-in-progress limit (5) |
| BACKLOG | `bl` | queued; one line each, folded in the tab bar |
| LOW PRIORITY | `low` | when there is time; one line each, folded |

Colours are the colour-blind-safe Okabe-Ito palette, and every group, tab and line also names
its lane in words.

## Commands

| Command | What it does |
|---|---|
| `war-room add --lane sup --title "…" [--path DIR] [--due YYYY-MM-DD]` | Put a folder and its Claude conversation in the war room |
| `war-room note [ID\|here] --next "…" [--waiting "…"] [--risk "…"]` | Record or correct an item's next step |
| `war-room move ID LANE` · `war-room done ID` · `war-room list` | Manage items |
| `war-room close [--no-summaries]` | End the shift |
| `war-room brief` | Where everything stands (read-only) |
| `war-room plan` · `war-room open` | What would open, then open it |
| `war-room setup [step]` · `war-room health` | Set up and check |

Skills: `/war-room:setup`, `/war-room:health`, `/war-room:items`, `/war-room:note`,
`/war-room:close`, `/war-room:open`, `/war-room:brief`.

## Setup

Run `/war-room:setup` (or `war-room setup` to see what is missing). Each step asks first:

- `war-room setup python` puts the `iterm2` Python package in a private environment
  (`~/.local/share/war-room/venv`), and you tick **iTerm2 > Settings > General > Magic >
  Enable Python API**. Together they give tab groups. Without them, each lane gets its own
  window instead.
- `war-room setup profile` adds a readable "War Room" iTerm2 profile (SF Mono 15, extra line
  spacing); `war-room setup font` copies SF Mono out of Terminal.app if iTerm2 cannot see it.
- `war-room setup shim` writes `~/.local/bin/war-room`, so an iTerm2 key binding or Raycast
  can run `war-room open` with one keystroke.

Requires macOS, iTerm2 3.7 or later (tab groups), Claude Code with `claude agents`, and `jq`.

## What it never does

- Start Claude or run anything in your projects by itself: it types the command, you press Enter.
- Interrupt a busy Claude session: only idle ones are asked for a handoff.
- Change an original conversation: summaries from copies are forked and never saved.
- Send anything anywhere except to Claude, which you already use. No tracker posts.
- Write inside your project folders or into git, or close and delete tabs, worktrees or sessions.

Files live in `~/.config/war-room/` (settings) and `~/.local/state/war-room/` (journal,
handoffs and summaries; private, mode 700). Summaries can contain what your conversations
contain: treat that folder like your Claude history.
