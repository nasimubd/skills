---
name: run
description: Use when the user wants Claude to run a written acceptance test in their browser, filling and reading while they press every control that saves. TRIGGERS - acceptance test, test it in my browser
allowed-tools: Read, Bash, Write
---

# Run an acceptance test in the person's browser

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

Claude fills fields, reads screens and compares what it sees with the script. The person
presses every control that saves, runs, sends, publishes or deletes. The `write-gate` hook
enforces that while a run is active; this file is not the enforcement.

## Tiers

| Tier | Mode | Who presses a WRITE control |
|---|---|---|
| 1 (default) | `Mode: A` | The person, every time. Claude asks and waits. |
| 2 | `Mode: B` | Claude, only after the person says go for that step, with `ACCEPTANCE-WRITE-OK: <reason>` in the action summary. Only when the person asks for it. |

## Execution

1. **Get a script.** Write or receive a test script in the format of
   [references/script-format.md](../../references/script-format.md) (template:
   `templates/script.md`). Base its labels on the app's own definition; a click-path guide that
   passed `click-path-guides lint` is a good start. Tag every step. A control is WRITE when its
   code saves, runs, sends, publishes or deletes, or when you cannot tell. Read the app's code
   for navigation side effects too (an `OnVisible` that removes a record makes the button that
   goes there a WRITE). A button whose text is a formula (`Switch`, `If`) shows several labels:
   list every one in `Also guarded:`, not only the default.
   Find out who each WRITE step notifies (emails, tasks) and pick test data that reaches no real
   person, or one the person approved.
2. **Check it** and fix every finding:

   ```bash
   acceptance-tools check <script.md>
   ```

3. **Show the person** the WRITE steps and the guarded labels the check printed, and confirm
   the mode. Then arm the gate:

   ```bash
   acceptance-tools start <script.md>
   ```

4. **Open the browser.** Load the Chrome tools in one ToolSearch call, then call
   `tabs_context_mcp`. Work only in a tab of the session's group, on an allowed host. If the
   person already opened the app in their own tab, ask them to move that tab into the Claude
   tab group, or open the app in a new tab. If the screen is an editor rather than the running
   app (Power Apps Studio, for example), ask the person to start the preview; never click the
   editor's command bar.
5. **Walk the steps in order**, one at a time:
   - **READ**: take a screenshot or read the page text.
   - **FILL**: find the control by its label (`find` or `read_page`, or a screenshot when the
     app runs in a frame those tools cannot read), then click, type or `form_input`. Every action
     carries an accurate `action_summary` that names the control. Close a dropdown by choosing
     an option, never with Escape.
   - **WRITE**: say "Step N is yours: press **<label>**", and wait until the person says it is
     done. Then take a screenshot and compare with its `Expected:`; log it.
   - **CHECK**: read the values (page text, `zoom`, a list or record page on an allowed host),
     compare them with `Expected:` word for word, save a screenshot with `save_to_disk`, and log:

   ```bash
   acceptance-tools log <step> <pass|fail|blocked|done|skipped> "<what you saw>" --evidence <path>
   ```

6. **Stop and ask** when a screen is not the one the script expects, a red error banner
   appears, a control is not found after two tries, the hook denies an action, or a value does
   not match. Log the step as `fail` or `blocked` with what you saw. Never reword an action
   summary to get past the hook, and never retry a denied action another way.
7. **Finish**: write the report with the `report` skill, then disarm the gate and close the
   tabs you opened:

   ```bash
   acceptance-tools report
   acceptance-tools stop
   ```

## Rules

- Only the steps in the script. No other page, record or setting, even to "check quickly".
- Typing into a field saves nothing; pressing the control that submits it does. When unsure
  whether a control saves, treat it as WRITE and ask the person.
- Test data only. Screenshots stay in the run folder under `~/.local/state/acceptance-tools`;
  never copy them into a repository.
- What the gate cannot see: it judges the action summary and the host, not the pixel under the
  cursor. A wrong summary defeats it, so find the control by label before every click.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `no active run` | `start` was not run, or `stop` already ran | Run `acceptance-tools start <script.md>` |
| The hook denies a FILL click | The summary names a guarded word (for example "Continue") | Describe the control you click by its own label; if it really is the guarded control, it is a WRITE step |
| The hook denies navigation | The host is not in `Allowed hosts:` | Add it to the script only if the person agrees, then restart the run |
| `a run is already active` | An earlier run was not stopped | `acceptance-tools status`, then `acceptance-tools stop` |
| Chrome tools missing | Claude in Chrome is not connected | Ask the person to run `/chrome` |
| `find` returns nothing in a Power Apps canvas | The app runs in a frame the accessibility tree does not reach | Take a screenshot, locate the control by its visible label, and click its coordinates with an accurate summary |
| A Power Apps picker shows no matches while typing | Typing collapses the classic combo box panel | Open the list with its chevron and choose the name from the list |
| The preview turned into the editor | Escape (or a click outside the canvas) left Studio's preview | Stop; ask the person to start the preview again. The hook now denies Escape |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If the underlying tool drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
