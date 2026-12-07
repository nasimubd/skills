# Teams message style

Rules the user has set for messages drafted on their behalf, with where each came
from. Add to this file when the user corrects a draft; keep the date and the reason.

Personal rules that must hold every time (bold off, banned words, hype words) are not
kept here: they are set with `teams-commander style` and enforced by `verify`. This file
is the general convention.

| Rule | Why / provenance |
|---|---|
| It is a **Teams chat message, never an email**: no subject line, no "Re:", no sign-off block, no long sections | User, 2026-10-23: "Whenever you are writing a message, it is for Teams, not for emailing." |
| **A greeting only when it fits.** In an ongoing conversation (an exchange earlier the same day, a quick follow-up) skip it and start with the point. First message of the day or a new topic: one short greeting in the recipient's register. Never the same opener out of habit | User, 2026-12-07: "the greetings should not be like same ... in some cases we don't need greetings ... It should adopt whether the greeting is needed or it is not needed" |
| **Natural tone**: polite and professional, in a casual voice, as one colleague to another | User, 2026-12-07: "the tone has to be natural, right, and polite and professional. Professional in a casual tone." |
| **No hype**: plain verbs, no superlatives, no exclamation marks, no emoji. The hype words are banned in the local style settings, so `verify` refuses them | User, 2026-12-07: "it should not use hype"; the word list was approved the same day |
| **Bullet points**: one fact per bullet. Lines starting `- ` become real bullets when the message is sent through the connector | User, 2026-12-07: "it should use bullet point"; 2026-12-04: "instead of using hyphen, use bullet point" |
| **Bold what the reader must act on or check**: the status, a decision, a number, a deadline. Two or three per message; bold everywhere is bold nowhere | User, 2026-12-07: "highlight the points that need to be highlighted"; 2026-11-10: "highlight the points in **bold**" |
| **Short and to the point.** A few bullets and the ask | Repeated user requests ("make it short", "to the point") across October 2026 sessions |
| **Reports are linked from GitHub**, never attached or named by a local path. Merged: link to it. In an open PR or not on GitHub: ask the user whether to open or merge the PR first (`teams-commander report`) | User, 2026-12-07: "whenever we are sending a report it should open a PR and include the link of the report from the GitHub"; same request 2026-11-10 and 2026-12-01 |
| **Clean**: no `>` quote bar, no headings, no tables; only paragraphs, bullets, numbered questions, bold and links, which is what `send` renders | User, 2026-12-07: "the message has to be clean"; screenshot 2026-10-28: "do not use this when you are drafting the replies" (the quote bar) |
| **No extra information** the recipient did not need for the decision | User, 2026-10-27: "I don't want you to include any extra information" |
| **The user decides releases and go-lives**; a message asks for approval, it never announces a decision the user has not made | User, 2026-10-27: "I am the one who is going to decide on the release" |
| **End-of-day report**: at most two sentences, with the numbers before and after | User, 2026-10-21 |
| **Never include credentials**, and never quote a message that contained one | Standing rule, 2026-10-21 |
| **Recommendations are worded as recommendations** ("I'd suggest…"), never as facts | Evidence rule, 2026-10-28 |

## Shape

```
[greeting, only if it fits] <one line: what this is and where it stands>.

- <fact the recipient needs, with the **key value** in bold>
- <fact the recipient needs>

<the ask, as a question>
```

Two examples of the same update. First message of the day:

```
Morning Jona, intake 149 is **live**.

- 12:00 UTC run: 17,291 matters, no failures
- Review notes: [intake-149 review](https://github.com/<owner>/<repo>/blob/main/docs/intake-149.md)

OK to close the task **today**?
```

A follow-up an hour after you last spoke:

```
The 13:00 run is also clean: **17,302** matters, no failures. OK to close the task?
```

Use the recipient's first name as they write it. Times carry a timezone (UTC, or MYT
when the recipient works in it).
