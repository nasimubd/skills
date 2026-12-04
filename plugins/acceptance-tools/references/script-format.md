# Test script format

A test script is a Markdown file. `acceptance-tools check` reads three things from it.

## Header lines

```
Allowed hosts: make.powerapps.com, apps.powerapps.com, contoso.sharepoint.com
Mode: A
```

- `Allowed hosts:` the only hosts the browser may navigate to during the run. A sub-domain of a
  listed host is allowed.
- `Mode:` `A` (the person presses every WRITE control) or `B` (Claude presses it after the
  person's go). Use A unless the person asks for B.
- `Also guarded:` optional, comma-separated. Controls no step presses but that must never be
  pressed during the run, for example a **Back** button whose screen deletes a saved record.

## Steps

Under `## Steps`, numbered 1, 2, 3 … across the whole section (`###` sub-headings may group
them). Each step starts with one tag:

| Tag | Meaning | Needs |
|---|---|---|
| `[READ]` | Look only: a screenshot or the page text | — |
| `[FILL]` | Enter data, choose an option, or press a control whose code saves nothing | Must not name a guarded control in bold |
| `[WRITE]` | Press a control that saves, runs, sends, publishes or deletes, or one you cannot rule out | The control in bold, and `Expected:` |
| `[CHECK]` | Compare what is shown with what should be shown | `Expected:` |

Indented lines after a step (tables of test data, for example) belong to it.

## Guarded controls

The bold labels in WRITE steps, the `Also guarded:` labels, plus Save, Publish, Delete, Remove, Share, Submit, Send,
Settings and Approve. During a run the hook denies any click or fill whose action summary
names one of them. A label used in a WRITE step is guarded everywhere in the run, so a FILL
step that needs a same-named control must be a WRITE step instead.

## Example

```markdown
# Test the clearance capture

Allowed hosts: make.powerapps.com, contoso.sharepoint.com
Mode: A

## Steps

1. [FILL] In **Client Name**, enter `TEST - Example`.
2. [WRITE] Press **Continue**. Expected: the conflict check screen opens.
3. [CHECK] Open the new row in the list. Expected: `Status` = `Pending`.
```
