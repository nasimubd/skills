---
name: items
description: Use when the user wants to put work in the war room, move it to another lane, or mark it done - one item per folder and Claude conversation. TRIGGERS - add to war room, move lane, war room done
allowed-tools: Bash
---

# Manage war-room items

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

An item is one piece of work: a folder (usually a git worktree), its Claude conversation,
a lane and a title. Lanes: `live` go-live (fixed date), `sup` support (expedite), `wip` in
progress, `bl` backlog, `low` low priority. A lane can hold any number of items.

## Execution

```bash
war-room add --lane sup --title "#1042 Login times out on mobile"          # this folder
war-room add --lane live --title "Billing export" --due 2027-01-15 --path /abs/worktree
war-room move wr-1a2b3c4d wip
war-room done wr-1a2b3c4d          # leaves the war room; its tab is never closed for you
war-room list
```

`add` uses the current folder unless `--path` is given, and continues the Claude
conversation already open in that folder when there is one. Confirm the lane and title
with the person before adding. Folders must be absolute paths of letters, digits and
`. _ / @ + , = -`; anything else is refused rather than escaped.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `already a war-room item` (exit 3) | The folder is registered | `war-room list`, then `move` it instead |
| Folder refused | Spaces or other characters in the path | Use a worktree path without them |
| `could not make a session name` | The title has no letters or digits | Pass `--name sup-short-name` |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If the command drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
