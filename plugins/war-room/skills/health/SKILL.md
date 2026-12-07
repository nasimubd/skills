---
name: health
description: Use when war-room misbehaves or after setup. Checks jq, lockf, the Claude session list, iTerm2 and its Python API, the profile, the font and the state folder. TRIGGERS - war room health
allowed-tools: Bash
---

# Check war-room health

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

## Execution

```bash
war-room health
```

One line per check, each `ok`, `broken` or `not configured`. "Not configured" is a third
state, not a pass and not a failure: report it with the setup step that fixes it. Exit 0
unless something is `broken`. Changes nothing.

The check that matters most is `claude agents --json`: it is the only supported way to read
session state, and a `broken` line there means Claude Code changed its output. The brief
still works, without live session status.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `claude agents --json` broken | Claude Code changed the JSON or the command timed out | Check `claude agents --json` by hand; update `lib/observe.sh` if the shape changed |
| iTerm2 not reachable | iTerm2 is not running | Start iTerm2 |
| layout says "one window per lane" | Python API off or the Python environment missing | `war-room setup python`, then enable the API in iTerm2 settings |
| state folder not 700 | Permissions changed by hand or by a sync tool | `chmod 700 ~/.local/state/war-room` |
| unreadable journal lines | A write was cut off (crash, full disk) | Harmless: those lines are skipped; the rest is intact |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If a check drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
