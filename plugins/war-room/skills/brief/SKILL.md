---
name: brief
description: Use when the user asks where things stand, what needs them first, or what changed while away. Reads the war room and changes nothing. TRIGGERS - war room brief, what needs me
allowed-tools: Bash
---

# Read the brief

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

## Execution

```bash
war-room brief                                   # one screen: needs you first, then each lane
war-room brief --format item --item wr-1a2b3c4d  # one item's full card
```

Read-only. "Needs you first" lists deadlines within three days, anything waiting, items
without a next step, folder problems, Claude conversations close to deletion
(`cleanupPeriodDays`), and sessions waiting for an answer. Summaries marked as written by
Claude are drafts: say so when relaying them.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `Claude sessions: broken` | `claude agents --json` failed or changed | The brief works without live status; run `war-room health` |
| An item shows "folder problem" | The worktree moved or was removed | `war-room done <id>`, or re-add it at the new path |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If the command drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
