# acceptance-tools

Run a written acceptance test in your real browser with Claude in Chrome: Claude fills and reads, you press every control that saves, a hook enforces it, and each step ends in a PASS/FAIL report with evidence.

## Why

Testing a change in a production app often has to happen in the real app, signed in as you.
Letting an assistant click through it is fast, but one wrong click can save, send or publish
something. This plugin splits the work: Claude enters the test data, reads every screen and
compares it with the expected result, and **you** press each control that changes anything.
A `PreToolUse` hook enforces the split, so it does not depend on Claude following
instructions.

## Skills

| Skill | What it does |
|---|---|
| `/acceptance-tools:run` | Checks the test script, arms the write gate, walks the steps in your browser, logs what each step showed |
| `/acceptance-tools:report` | Writes the PASS/FAIL report: each step against its expected result, with the evidence |

## How a run works

1. A test script tags every step `[READ]`, `[FILL]`, `[WRITE]` or `[CHECK]`
   ([format](./references/script-format.md), [template](./templates/script.md)).
2. `acceptance-tools check` refuses a script with untagged steps, WRITE or CHECK steps without
   an expected result, or a FILL step that presses a guarded control.
3. `acceptance-tools start` arms the gate for the run (12 hours at most).
4. Claude fills and reads. At each WRITE step it asks you to press the control and waits.
5. `acceptance-tools report` writes the report; `acceptance-tools stop` disarms the gate.

## Tiers

| Tier | Mode | Who presses a WRITE control |
|---|---|---|
| 1 (default) | A | You, every time |
| 2 | B | Claude, after you say go for that step (only when you ask for it) |

## What the gate denies during a run

- A click, key press, typing or form fill with no action summary.
- One whose summary names a guarded control: the WRITE steps' controls, plus Save, Publish,
  Delete, Remove, Share, Submit, Send, Settings and Approve.
- Return, Enter or Escape, navigation to a host the script does not list, back and forward
  in history, page JavaScript and uploads.

It judges the action summary and the host, not the pixel under the cursor, so the skill makes
Claude find each control by its label first.

## Requirements

- Claude in Chrome connected to the session (`/chrome`).
- `jq` and `bash`.

Runs, logs and screenshots stay in `~/.local/state/acceptance-tools/runs/`. Use test data.
