-- StackShortcut.applescript - macOS half of Keys.lua.
-- Brings Lightroom Classic to the front, then types Cmd+G ("Group into Stack").
-- Run by osascript from Lightroom. Prints one line that Keys.parseMacOutput reads:
--   ok             the shortcut was sent
--   nolr           no Lightroom Classic process found: nothing was sent
--   error <number> System Events refused (permission) or failed: nothing was sent,
--                  or the key was refused
-- Every error is caught, so the line is always printed.

try
	tell application "System Events"
		set lrProcesses to application processes whose bundle identifier starts with "com.adobe.LightroomClassic"
		if lrProcesses is {} then return "nolr"
		set frontmost of item 1 of lrProcesses to true
	end tell
	delay 0.3
	tell application "System Events" to keystroke "g" using command down
	return "ok"
on error errorMessage number errorNumber
	return "error " & errorNumber
end try
