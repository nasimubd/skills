# war-room design

Loaded on demand. The research behind this design covered Claude Code's own primitives,
terminal orchestration on macOS, thirty agent-session managers, state and persistence
patterns, the human factors of handoffs and task resumption, agent context engineering, and
security and testing. This file keeps what the design depends on.

## Data model

| File (in `~/.local/state/war-room/`, mode 700) | Holds | Written by |
|---|---|---|
| `journal.jsonl` (600) | append-only events: `item.added`, `item.lane`, `item.session`, `item.done`, `note.recorded`, `summary.written`, `shift.closed`, `action.applied` | every command, under `lockf` |
| `handoffs/<id>.json` (600) | facts at the last close + whose words count (`provenance.words`: person, claude, carried) | `close` |
| `summaries/<id>.json` (600) | Claude's latest plain-English summary, `source`: in-session or background | `close`, Stop hook |
| `pending/<id>.json` | a handoff request waiting for the session's reply | `close`; removed by the Stop hook |
| `snapshot.json` | the active items at the last close | `close` |

An item has a permanent id `wr-<8 hex>`; its folder, lane, title and session are changeable
links. Each event has an id, so a duplicated line folds once; a torn last line is skipped.

## Flows

- **close**: observe → hybrid summaries → per item, pick the words (person's note this shift >
  Claude's fresh summary > last time's, marked carried) → write handoff → `shift.closed`.
- **open**: fold → layout spec → backend ensures window, tabs, groups; re-checks before each
  step; one failure does not stop the rest; every action is journaled.
- **During the shift**: SessionStart links sessions and adds the handoff as context; Stop
  captures a requested reply; `note`, `add`, `move`, `done` append to the journal.

## Concepts adopted, and where they live

| Concept | Source | Here |
|---|---|---|
| Append-only log, fold to state | event sourcing | `journal_append`, `fold_state` |
| Plan before apply | Terraform | `war-room plan` |
| Ensure, don't create | Kubernetes reconciliation, idempotency | both terminal backends |
| Crash-only software | Candea & Fox 2003 | no shutdown path; restore re-derives from records |
| Three-state health | operations practice | `health`: ok / broken / not configured |
| Structured handoff | I-PASS, control-room shift turnover | next step, waiting on, risk; facts kept apart from words |
| Ready-to-resume note | Leroy & Glomb 2018 | the one-minute `note`, the card's "Next step" |
| Classes of service, WIP limit | Kanban | the five lanes, go-live first, the WIP warning |
| Situation awareness levels | Endsley | the card: where it stands, what it means, what's next |
| Least privilege for an LLM step | OWASP LLM / agentic guidance | forked, unsaved, tool-less, hook-less summaries |

Rejected: a background daemon, process checkpointing (nothing survives a reboot anyway), a
sync layer or CRDTs, SQLite for v1 (JSONL folds 20,000 events in about 0.1 s), automatic tracker
writes, and starting Claude automatically.

## Measured on the build machine (macOS 15, Claude Code 2.1.337, iTerm2 3.7.9)

- `claude --session-id <uuid>` saves the conversation under that uuid, and `claude agents --json`
  reports the same id; `--resume <uuid> --fork-session --no-session-persistence` left the
  original transcript byte-for-byte unchanged.
- The structured summary takes three turns (a StructuredOutput tool call), so no `--max-turns 1`.
- Writing `EnableAPIServer` does not start the Python API in a running iTerm2.
- iTerm2 screen reads contain NUL bytes for empty cells.
- A brand-new git repository asks "trust this folder?" once, even under a trusted parent.
