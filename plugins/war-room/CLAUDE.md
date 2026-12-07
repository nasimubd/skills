# war-room — maintainer notes

**Hub**: [Root CLAUDE.md](../../CLAUDE.md) | **Sibling**: [plugins/CLAUDE.md](../CLAUDE.md)

Invariants and decisions that aren't obvious from the code. The design, the research behind it
and the concept-to-component map are in [references/design.md](./references/design.md).

## The shape

A crash-only reconciler with no daemon. `lib/core.sh` owns an append-only journal
(`~/.local/state/war-room/journal.jsonl`); `lib/observe.sh` reads git, `claude agents --json`
and transcript ages; `lib/commands.sh` folds the journal, writes handoffs at `close`, and builds
the brief with `scripts/brief.jq`, a pure function. `lib/terminal.sh` ensures the iTerm2 layout
through one of two backends: tab groups (`scripts/iterm-groups.py`, Python API) or one window
per lane (`scripts/iterm-windows.applescript`). `lib/summaries.sh` gets Claude to write the
plain-English handoffs. Two hooks: SessionStart (link + context) and Stop (capture on request).

## Invariants (do not weaken)

- **Order is journal position, never the clock.** Two same-second bugs (a note, then a summary,
  in the same second as the previous close) shipped in the proof of concept and are regression
  tests. Freshness checks compare `seq`, not timestamps.
- **The only text typed into a tab is `war-room enter <validated id>`**, behind `print -z` in
  zsh. Folders go in as the tab's starting directory (groups backend) or a `printf %q`-quoted
  `cd` (windows backend). Titles, session ids and summaries never reach a terminal as input.
- **Validation uses spelled-out character sets, never `[a-z]` ranges** (locale-dependent on
  macOS). Refuse rather than escape: paths with spaces or non-ASCII letters are refused.
- **Claude is never started for the person.** `open` types the resume command; the person
  presses Enter. A busy session is never interrupted at `close`; only idle ones are asked.
- **Summaries from copies are forked, never saved, and run with no tools, no MCP servers and
  hooks disabled**, from the item's folder. `--` must precede the prompt: `--tools` is variadic
  and swallowed the prompt in the proof of concept.
- **The person's words beat Claude's.** A note written during the shift wins over the summary.
- **Hooks never block.** Both always exit 0 and fail open, so no escape marker exists (the
  repository rule for one applies to hooks that can deny). Stop returns at once unless a
  handoff was requested; SessionStart is silent outside an item's folder.
- **Nothing is ever closed or deleted**: not tabs, windows, worktrees nor sessions. `done` only
  removes an item from the war room.
- **bash 3.2.** No associative arrays, no `mapfile`, no `${x,,}`. `with_timeout` backgrounds the
  command, so its stdin is `/dev/null`: pass input as a file (a pipe into it arrives empty).

## Things that look wrong but are deliberate

- **`claude agents --json` is filtered to six fields.** It has no published schema; keeping only
  what is used means a new field never breaks us and a missing one shows as `broken` in health.
- **The -p output is accepted as an array or an object.** Claude Code 2.1.x prints an array of
  messages with the summary in the last `"result"` entry's `structured_output`; older builds
  printed one object.
- **SessionStart re-links an item only after `/clear`, or when the item has no saved
  conversation yet.** Otherwise a headless `claude -p` or a resumed old conversation in the same
  folder would take the item over.
- **`setup python` is not run automatically, and the Python API is ticked by hand.** Writing the
  `EnableAPIServer` preference does not start the API in a running iTerm2; clicking the box does.
- **Transcripts are checked for existence and age only, never read**, except the Stop hook's
  best-effort fallback when a build lacks `last_assistant_message`.
- **The windows backend cannot ask open sessions for their handoff** (no per-tab API), so every
  item with a conversation is summarised from a copy there.

## Not covered

Asana or any tracker link beyond a stored URL; restoring tab order inside a group after the
person rearranges it; panes. Terminals other than iTerm2 are not supported.
