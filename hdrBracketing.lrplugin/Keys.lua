--[[
    Keys.lua - sends Lightroom its own "Group into Stack" shortcut (Ctrl+G, Cmd+G on macOS).

    The SDK cannot stack photos, so the only way is to drive the interface. A shortcut is
    used rather than a menu name: menu names change with the interface language.

    Windows: PowerShell. macOS: osascript runs StackShortcut.applescript, which goes through
    System Events. macOS asks the user, the first time, to let Lightroom control System Events
    (Automation) and to type keys (Accessibility); a refusal is reported, not retried.

    shortcutLabel and parseMacOutput are pure and covered by tests/lua/test_hdr_keys.lua.
]]

local LrFileUtils = import "LrFileUtils"
local LrPathUtils = import "LrPathUtils"
local LrTasks = import "LrTasks"

local Keys = {}

-- Brings the Lightroom window to the front by process id, then types Ctrl+G.
-- Exit code 3 when the window could not be activated, 4 when PowerShell may not use COM or
-- .NET (a computer locked down by its administrator): the key is then not sent.
-- The key goes through .NET SendKeys: WScript.Shell.SendKeys is known to toggle Num Lock
-- off and on around every call, which keyboard software reports to the user each time.
local WINDOWS_STACK = 'powershell -NoProfile -WindowStyle Hidden -Command "'
    .. "try { $w = New-Object -ComObject WScript.Shell; "
    .. "Add-Type -AssemblyName System.Windows.Forms } catch { exit 4 }; "
    .. "$p = (Get-Process Lightroom | Select-Object -First 1).Id; "
    .. "if (-not $w.AppActivate($p)) { exit 3 }; "
    .. "Start-Sleep -Milliseconds 300; "
    .. "[System.Windows.Forms.SendKeys]::SendWait('^g'); exit 0"
    .. '"'

-- Exit code of the Windows command -> nil when the key was sent, else "blocked" (PowerShell
-- restricted) or "failed".
function Keys.windowsReason(exitCode)
    if exitCode == 0 then return nil end
    if exitCode == 4 then return "blocked" end
    return "failed"
end

-- A path for the macOS shell, in single quotes: nothing in it is expanded.
function Keys.shellQuote(text)
    return "'" .. tostring(text):gsub("'", "'\\''") .. "'"
end

-- Apple event error numbers that mean "the user has not allowed it".
local AUTOMATION_DENIED = {
    [-1743] = true, -- errAEEventNotPermitted: Lightroom may not control System Events
}
local ACCESSIBILITY_DENIED = {
    [-1719] = true, -- "is not allowed assistive access"
    [-25211] = true, -- kAXErrorAPIDisabled
    [1002] = true, -- "osascript is not allowed to send keystrokes"
}

function Keys.isSupported()
    return WIN_ENV == true or MAC_ENV == true
end

-- The shortcut as the user types it, for messages.
function Keys.shortcutLabel(isMac)
    if isMac == nil then isMac = MAC_ENV == true end
    return isMac and "Cmd+G" or "Ctrl+G"
end

-- Output of StackShortcut.applescript -> true, or false and a reason:
-- "automation", "accessibility", "no_lightroom" or "failed".
-- The script prints its verdict last: anything osascript wrote before it is ignored.
function Keys.parseMacOutput(text)
    local line = ""
    for each in tostring(text or ""):gmatch("[^\r\n]+") do
        local trimmed = each:match("^%s*(.-)%s*$")
        if trimmed ~= "" then line = trimmed end
    end
    if line == "ok" then
        return true
    end
    if line == "nolr" then
        return false, "no_lightroom"
    end
    local number = tonumber(line:match("^error (%-?%d+)$"))
    if number and AUTOMATION_DENIED[number] then
        return false, "automation"
    end
    if number and ACCESSIBILITY_DENIED[number] then
        return false, "accessibility"
    end
    return false, "failed"
end

local function sendMac()
    local script = LrPathUtils.child(_PLUGIN.path, "StackShortcut.applescript")
    local outPath = LrPathUtils.child(LrPathUtils.getStandardFilePath("temp"),
        string.format("hdrbracketing-keys-%d.out", os.time()))
    LrTasks.execute(string.format("/usr/bin/osascript %s > %s 2>&1",
        Keys.shellQuote(script), Keys.shellQuote(outPath)))
    local output = ""
    local f = io.open(outPath, "rb")
    if f then
        output = f:read("*a") or ""
        f:close()
    end
    LrFileUtils.delete(outPath)
    local ok, reason = Keys.parseMacOutput(output)
    return ok, reason, output
end

-- Must be called from an async task.
-- Returns true when the shortcut was sent, else false, a reason ("unsupported", "failed",
-- "blocked", "automation", "accessibility", "no_lightroom") and, on macOS, the raw osascript
-- output.
function Keys.sendStack()
    if WIN_ENV then
        local reason = Keys.windowsReason(LrTasks.execute(WINDOWS_STACK))
        if not reason then return true end
        return false, reason
    end
    if MAC_ENV then
        return sendMac()
    end
    return false, "unsupported"
end

return Keys
