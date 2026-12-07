---
name: open
description: Use at the start of a shift to bring the war room back in iTerm2 - a tab group per lane, a tab per item with its handoff, the resume command typed. TRIGGERS - open war room, start of shift
allowed-tools: Bash
---

# Open the war room

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

## Execution

```bash
war-room plan      # what would be created; changes nothing
war-room open      # create only what is missing; safe to run twice
```

With the iTerm2 Python API on, one window holds a Brief tab and one named, coloured tab group
per lane (backlog and low priority start folded). Without it, each lane gets its own window.
Each item's tab opens in its folder, shows its card, and has its resume command typed at the
prompt: **the person presses Enter**. Claude is never started for them, and nothing is ever
closed.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `the iTerm2 Python API did not answer` | API off, or the permission prompt was declined | `war-room health`; re-tick Enable Python API; click Allow |
| Windows instead of tab groups | Python API or environment missing | `war-room setup python` and enable the API |
| Claude asks "trust this folder?" | A repository Claude has not seen before | Answer it once in that tab |
| Resume opens the wrong conversation | The item points at an older session | `war-room list`; start Claude in that folder, `/clear` relinks it |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If the command drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
