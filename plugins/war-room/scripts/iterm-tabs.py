"""war-room: read or type into individual War Room tabs through the iTerm2 Python API.

  iterm-tabs.py list               -> {"rows": [{"tag": ..., "job": ...}]} for every War Room tab
  iterm-tabs.py send TAG FILE      -> type the text in FILE into that tab, then press Return
  iterm-tabs.py screen TAG [N]     -> {"lines": [...]}: the last N non-empty lines of that tab

Only tabs carrying the session variable user.wr_item are touched. `send` is used for one
thing: the fixed end-of-shift handoff request written by war-room itself.
"""
import asyncio
import json
import re
import sys

import iterm2

TAG_RE = re.compile(r"^(brief|wr-[0123456789abcdef]{8})$")
OP = sys.argv[1] if len(sys.argv) > 1 else ""
RESULT = {}


async def find(app, wanted=None):
    out = []
    for window in app.terminal_windows:
        for tab in window.tabs:
            for session in tab.sessions:
                try:
                    tag = await session.async_get_variable("user.wr_item")
                except Exception:
                    tag = None
                if isinstance(tag, str) and TAG_RE.match(tag) and (wanted is None or tag == wanted):
                    out.append((tag, session))
    return out


async def main(connection):
    app = await iterm2.async_get_app(connection)
    if OP == "list":
        rows = []
        for tag, session in await find(app):
            rows.append({"tag": tag, "job": (await session.async_get_variable("jobName")) or ""})
        RESULT["rows"] = rows
        return
    tag = sys.argv[2] if len(sys.argv) > 2 else ""
    if not TAG_RE.match(tag):
        RESULT["error"] = "not an item id"
        return
    hits = await find(app, tag)
    if not hits:
        RESULT["error"] = "tab not found"
        return
    session = hits[0][1]
    if OP == "send":
        with open(sys.argv[3]) as fh:
            text = fh.read().replace("\r", " ").replace("\n", " ").strip()
        await session.async_send_text(text, suppress_broadcast=True)
        await asyncio.sleep(0.4)
        await session.async_send_text("\r", suppress_broadcast=True)
        RESULT["ok"] = True
    elif OP == "screen":
        n = int(sys.argv[3]) if len(sys.argv) > 3 else 40
        contents = await session.async_get_screen_contents()
        lines = [contents.line(i).string.replace("\x00", " ").rstrip() for i in range(contents.number_of_lines)]
        RESULT["lines"] = [line for line in lines if line.strip()][-n:]
    else:
        RESULT["error"] = "unknown op"


iterm2.run_until_complete(main, retry=False)
print(json.dumps(RESULT))
