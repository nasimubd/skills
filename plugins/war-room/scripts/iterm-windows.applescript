-- war-room: the fallback layout (one iTerm2 window per lane) through AppleScript, used
-- when the iTerm2 Python API is off. Every value arrives as an argument (argv); nothing
-- is built into AppleScript source, so a name cannot inject code.
-- Ops: version | list | new-window <tag> <line> [profile] | new-tab <windowId> <tag> <line> [profile]
on run argv
	set op to item 1 of argv
	set TABCHAR to character id 9
	set NL to character id 10
	tell application "iTerm2"
		if op is "version" then
			return version
		else if op is "list" then
			-- One line per war-room session: <windowId><TAB><tag>
			set out to ""
			repeat with w in windows
				set wid to (id of w) as text
				repeat with t in tabs of w
					repeat with s in sessions of t
						set v to ""
						try
							tell s to set v to (variable named "user.wr_item")
						end try
						if v is missing value then set v to ""
						if v is not "" then set out to out & wid & TABCHAR & v & NL
					end repeat
				end repeat
			end repeat
			return out
		else if op is "new-window" then
			set prof to ""
			if (count of argv) > 3 then set prof to item 4 of argv
			if prof is "" then
				set w to (create window with default profile)
			else
				set w to (create window with profile prof)
			end if
			tell current session of w
				set variable named "user.wr_item" to (item 2 of argv)
				write text (item 3 of argv)
			end tell
			return (id of w) as text
		else if op is "new-tab" then
			set w to window id ((item 2 of argv) as integer)
			set prof to ""
			if (count of argv) > 4 then set prof to item 5 of argv
			if prof is "" then
				tell w to set t to (create tab with default profile)
			else
				tell w to set t to (create tab with profile prof)
			end if
			tell current session of t
				set variable named "user.wr_item" to (item 3 of argv)
				write text (item 4 of argv)
			end tell
			return "ok"
		end if
	end tell
	error "war-room: unknown op " & op number 2
end run
