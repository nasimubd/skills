---
name: close
description: Use at the end of a shift. Claude writes a plain-English handoff for every war-room item, then the shift closes so the next one starts from it. TRIGGERS - end of shift, shift handoff
allowed-tools: Bash
---

# Close the shift

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

## Execution

```bash
war-room close
```

For each item it records the facts (branch, uncommitted files, Claude session state) and a
plain-English summary written by Claude:

- an **open, idle** Claude session in a War Room tab is asked to write its own handoff; its
  reply is captured by the plugin's Stop hook. A busy session is never interrupted.
- any other item with a saved conversation is summarised from a **throwaway copy**: forked,
  never saved, no tools, no MCP servers, no hooks. The original conversation is untouched.
- an item with no conversation gets facts only.

Then show the person the brief (`war-room brief`) and ask whether any line is wrong; record
corrections with `war-room note` and run `war-room close` again. The person's words win.
`war-room close --no-summaries` skips Claude entirely.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `no reply in time, summarising from a copy` | The open session did not answer within `summary_wait_seconds` | Fine: the copy is used; raise the wait in config if it happens often |
| `summary failed; keeping the previous one` | Claude was unreachable or returned no JSON | Run `war-room close` again later; facts are saved regardless |
| `No next step yet for` | Neither the person nor Claude gave one | `war-room note <id> --next "..."` |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If the command drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
