-- Only open the native sheet for the requested page. Leave the name and Add
-- button to the user, even when Safari has redirected a signed-out session.
on run argv
	set pageURL to item 1 of argv
	tell application "Safari"
		set newDocument to make new document with properties {URL:pageURL}
		activate
		repeat 40 times
			if URL of newDocument is pageURL and name of newDocument is not "" then exit repeat
			delay 0.25
		end repeat
		if URL of front document is not pageURL then error "Check the page in Safari before using Add to Dock."
	end tell
	tell application "System Events"
		tell process "Safari"
			if not frontmost then error "Safari is no longer active."
			set fileMenu to menu 1 of menu bar item "File" of menu bar 1
			set matches to menu items of fileMenu whose name begins with "Add to Dock"
			if (count matches) is not 1 then error "Choose File > Add to Dock in Safari."
			click item 1 of matches
		end tell
	end tell
end run
