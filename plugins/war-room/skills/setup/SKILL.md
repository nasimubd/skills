---
name: setup
description: Use when setting up war-room or when health reports something missing - settings, the iTerm2 Python package, the profile, SF Mono, the shell command. Asks first. TRIGGERS - war room setup
allowed-tools: Bash
---

# Set up war-room

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

Every step changes something on the person's Mac, so **ask before each one** and run only
the steps they approve. Each step is idempotent and prints what it changed.

## Execution

```bash
war-room setup            # what is done and what is missing; changes nothing
```

Then, one at a time and only with the person's approval:

| Step | Command | What it changes |
|---|---|---|
| Settings | `war-room setup config` | writes `~/.config/war-room/config.json` (WIP limit 5, summaries on, model haiku) |
| Tab groups | `war-room setup python` | a private Python environment in `~/.local/share/war-room/venv` with the `iterm2` package (downloaded from PyPI) |
| Python API | by hand | iTerm2 > Settings > General > Magic > **Enable Python API**. Clicking the box starts it; writing the preference does not. Never turn on "Allow all apps to connect". |
| Readable profile | `war-room setup profile` | adds the "War Room" iTerm2 profile (SF Mono 15, extra line spacing); the person's own profiles are untouched |
| Font | `war-room setup font` | copies the SF Mono files that ship inside Terminal.app into `~/Library/Fonts` |
| One click | `war-room setup shim` | writes `~/.local/bin/war-room`, so `war-room open` works from any shell, an iTerm2 key binding or Raycast |

Finish with `war-room health` and report each line that is not `ok`.

For the one click, suggest an iTerm2 key binding (Settings > Keys > Key Bindings > + >
"Send Text" `war-room open\n`), which needs no extra permission.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| Python API still off after the setting | The running iTerm2 starts it only when the box is clicked | Untick and tick "Enable Python API" again |
| A permission dialog from iTerm2 on first open | iTerm2 asks before a script may use the API | Click Allow; it is asked once per script runner |
| `setup font` cannot find the fonts | Terminal.app moved or the macOS version differs | Pick another font in the War Room profile (Menlo is built in) |
| `war-room: command not found` in a shell | `~/.local/bin` is not on PATH | Add `export PATH="$HOME/.local/bin:$PATH"` to `~/.zshrc` |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If a step drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
