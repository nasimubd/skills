"""war-room: ensure the War Room layout in iTerm2 through its Python API.

  iterm-groups.py LAYOUT.json [--dry-run]

Ensures, never re-creates:
  - one war-room window, found by the session variable user.wr_item == "brief";
  - one tab per item, found by user.wr_item == <item id>, opened in the item's folder;
    only missing tabs are created;
  - one named, coloured tab group per lane holding exactly that lane's tabs; a group
    that already matches is left alone, including whether the person folded it.
Nothing is ever closed. Prints a JSON report; with --dry-run nothing changes.

The typed line for each tab arrives already validated by the Bash side; this file
never builds a command. Folders are set as the tab's starting directory, not typed.
"""
import json
import re
import sys

import iterm2

TAG_RE = re.compile(r"^(brief|wr-[0123456789abcdef]{8})$")
DRY = "--dry-run" in sys.argv
with open(sys.argv[1]) as fh:
    SPEC = json.load(fh)
PROFILE = SPEC.get("profile") or None
REPORT = {"dry_run": DRY, "window": None, "created_window": False, "tabs": [], "groups": [], "errors": []}


def in_folder(path):
    custom = iterm2.LocalWriteOnlyProfile()
    custom.set_initial_directory_mode(iterm2.InitialWorkingDirectory.INITIAL_WORKING_DIRECTORY_CUSTOM)
    custom.set_custom_directory(path)
    return custom


async def tagged(app):
    """tag -> (window, tab, session) for every war-room session."""
    found = {}
    for window in app.terminal_windows:
        for tab in window.tabs:
            for session in tab.sessions:
                try:
                    tag = await session.async_get_variable("user.wr_item")
                except Exception:  # a session that refuses variable reads is not ours
                    tag = None
                if isinstance(tag, str) and TAG_RE.match(tag):
                    found[tag] = (window, tab, session)
    return found


async def main(connection):
    app = await iterm2.async_get_app(connection)
    found = await tagged(app)

    if "brief" in found:
        window = found["brief"][0]
    elif DRY:
        window = None
        REPORT["created_window"] = True
    else:
        brief = SPEC["brief"]
        window = await iterm2.Window.async_create(connection, profile=PROFILE, profile_customizations=in_folder(brief["dir"]))
        session = window.current_tab.current_session
        await session.async_set_variable("user.wr_item", "brief")
        await window.current_tab.async_set_title(brief.get("title", "Brief"))
        await session.async_send_text(brief["line"] + "\n", suppress_broadcast=True)
        REPORT["created_window"] = True
    REPORT["window"] = window.window_id if window else None

    for lane in SPEC["lanes"]:
        for item in lane["items"]:
            tag = item["tag"]
            if not TAG_RE.match(tag):
                REPORT["errors"].append({"tag": tag, "error": "refused: not an item id"})
                continue
            if tag in found:
                if not DRY and item.get("title"):
                    await found[tag][1].async_set_title(item["title"])
                REPORT["tabs"].append({"tag": tag, "action": "kept"})
                continue
            if DRY:
                REPORT["tabs"].append({"tag": tag, "action": "would create"})
                continue
            try:
                tab = await window.async_create_tab(profile=PROFILE, profile_customizations=in_folder(item["dir"]))
                session = tab.current_session
                await session.async_set_variable("user.wr_item", tag)
                if item.get("title"):
                    await tab.async_set_title(item["title"])
                await session.async_send_text(item["line"] + "\n", suppress_broadcast=True)
                REPORT["tabs"].append({"tag": tag, "action": "created"})
            except Exception as exc:  # one failure must not stop the rest
                REPORT["errors"].append({"tag": tag, "error": str(exc)[:200]})

    if DRY or window is None:
        for lane in SPEC["lanes"]:
            if lane["items"]:
                REPORT["groups"].append({"lane": lane["lane"], "label": lane["label"], "action": "would ensure", "tabs": len(lane["items"])})
        return

    app = await iterm2.async_get_app(connection)
    found = await tagged(app)
    window = app.get_window_by_id(REPORT["window"])
    for lane in SPEC["lanes"]:
        tags = [i["tag"] for i in lane["items"] if i["tag"] in found and found[i["tag"]][0].window_id == window.window_id]
        if not tags:
            continue
        tabs = [found[t][1] for t in tags]
        current = tabs[0].tab_group
        same = len({t.tab_group.group_id if t.tab_group else None for t in tabs}) == 1
        members = [t for t in window.tabs if t.tab_group and current and t.tab_group.group_id == current.group_id]
        if same and current is not None and current.name == lane["label"] and len(members) == len(tabs):
            REPORT["groups"].append({"lane": lane["lane"], "label": lane["label"], "action": "kept", "tabs": len(tabs)})
            continue
        try:
            group = await window.async_create_tab_group(lane["label"], tabs, iterm2.Color(*lane["rgb"]))
            if lane.get("collapsed"):
                await group.async_set_collapsed(True)
            REPORT["groups"].append({"lane": lane["lane"], "label": lane["label"], "action": "created", "tabs": len(tabs), "collapsed": bool(lane.get("collapsed"))})
        except Exception as exc:
            REPORT["errors"].append({"lane": lane["lane"], "error": str(exc)[:200]})

    await window.async_activate()


iterm2.run_until_complete(main, retry=False)
print(json.dumps(REPORT))
