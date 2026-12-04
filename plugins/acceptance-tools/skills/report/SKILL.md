---
name: report
description: Use when an acceptance run has finished or stopped and the user wants the PASS/FAIL report against the script's expected results, with evidence. TRIGGERS - test report, acceptance report
allowed-tools: Read, Bash
---

# Report an acceptance run

> **Self-Evolving Skill**: This skill improves through use. If instructions are wrong,
> parameters drifted, or a workaround was needed — fix this file immediately, don't
> defer. Only update for real, reproducible issues.

## Execution

```bash
acceptance-tools report              # the active run
acceptance-tools report <run-folder> # an earlier run
```

It writes `report.md` in the run folder: one row per step with the tag, the script's
`Expected:`, what was observed, the verdict and the evidence file, then an overall line.

Then tell the person:

1. The overall result, and which steps failed, were blocked or were not run.
2. For each failed step, what was expected and what was seen, word for word from the log.
3. The report path and the evidence folder.

## Rules

- **PASS needs evidence.** The overall result is PASS only when every CHECK step was logged
  `pass` with what was observed. Never call a run passed from memory or from a step that was
  not logged.
- Quote observed values as logged; do not tidy them up.
- Say what the report does not prove: anything the script does not check, and anything that
  happened outside the browser (emails, other systems) unless a CHECK step read it.

## Troubleshooting

| Issue | Cause | Solution |
|---|---|---|
| `no active run` | The run was stopped | Pass the run folder printed by `start` or `stop` |
| A step shows `not run` | It was never logged | Log it with what was seen, or report it as not run |

## Post-Execution Reflection

After this skill completes, check before closing:

1. **Did the command succeed?** If not, fix the instruction that caused the failure.
2. **Did parameters or output change?** If the underlying tool drifted, update this file.
3. **Was a workaround needed?** If you improvised, record it so the next invocation
   doesn't need the same improvisation.

Only update if the issue is real and reproducible — not speculative.
