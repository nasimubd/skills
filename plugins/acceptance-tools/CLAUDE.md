# acceptance-tools: maintainer notes

## Invariants

- **The hook is the enforcement.** `hooks/write-gate.sh` denies guarded browser actions while a
  run is active. The SKILL.md explains the protocol; it does not enforce it. A change that
  moves a rule from the hook into prose is a regression.
- **Mode A has no escape.** The `ACCEPTANCE-WRITE-OK:` marker works only in a mode B run. Mode
  A is tier 1 and the default: the person presses every WRITE control.
- **Fail-open, but only for the hook's own failures.** No jq, unreadable input, no active run or
  a run older than 12 hours allows the call. A run that is active and readable is enforced.
- **Guarded labels are matched case-insensitively as whole words or phrases in the action
  summary.** That still over-blocks on purpose: "Continue Matter Intake" is denied when
  "Continue" is guarded. It no longer matches inside other words: in the first live run
  "approved" was denied because "Approve" is a fixed deny word.
- **Nothing from a run is committed.** Run folders hold screenshots of whatever the app showed,
  under `${ACCEPTANCE_TOOLS_STATE:-${XDG_STATE_HOME:-~/.local/state}/acceptance-tools}`.

## Decisions

- The gate reads `action_summary`, which Claude in Chrome requires on every click, key, typing
  and form fill. It cannot see what is under the cursor; the skill compensates by requiring a
  `find` or `read_page` lookup by label before each click. Documented in the README.
- The 12-hour expiry exists because the hook applies to every session on the machine with the
  plugin enabled; a forgotten run must not block ordinary browsing for long.
- Return and Enter are denied outright: in many forms they submit, and the summary of a key
  press rarely says so. Escape is denied too: in the first live run (Power Apps Studio,
  2026-12-04) it closed a picker and also left the preview for the editor.
- The fixed deny words (Save, Publish, Delete, Remove, Share, Submit, Send, Settings, Approve)
  are guarded in every run, even when no step uses them.

## Looks wrong but is deliberate

- `check` treats a bold label in any WRITE step as guarded in the whole run, so a FILL step
  cannot name it. A FILL click on a same-named control is then denied by the hook: write that
  step as a WRITE.
- No `setup` or `health` skill: the plugin has no configuration or credentials. It needs only
  Claude in Chrome, `jq` and `bash`.

## Tests

`tests/test-check.sh`, `tests/test-write-gate.sh`, `tests/test-report.sh`; each prints
`N passed, M failed` and uses a temporary `ACCEPTANCE_TOOLS_STATE`.
