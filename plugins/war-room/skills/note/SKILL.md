---
name: note
description: Use when the user wants to record or correct an item's next step, what it waits on, or its risk. The person's words always win over Claude's summary. TRIGGERS - war room note, next step
allowed-tools: Bash
---

# Write a note on an item

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

## Execution

```bash
war-room note here --next "Reproduce with the customer's logs" --waiting "The customer's logs"
war-room note wr-1a2b3c4d --risk "Sign-off may slip past the go-live date"
```

`here` means the item whose folder you are in. A note written during a shift is used at
the next `war-room close` instead of Claude's summary for those fields. Write the person's
words, not your own paraphrase; ask if they are unclear.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `no war-room item here` | The current folder is not an item | Pass the id from `war-room list` |
| `give at least one of` | No field given | Add `--next`, `--waiting` or `--risk` |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If the command drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
