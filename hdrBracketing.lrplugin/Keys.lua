--[[
    Keys.lua - sends Lightroom its own "Group into Stack" shortcut (Ctrl+G).

    The SDK cannot stack photos, so the only way is to drive the interface. A shortcut is
    used rather than a menu name: menu names change with the interface language.
    Windows only for now; on other systems the caller falls back to the manual command.
]]

local LrTasks = import "LrTasks"

local Keys = {}

-- Brings the Lightroom window to the front by process id, then types Ctrl+G.
-- Exit code 3 when the window could not be activated: the key is then not sent.
-- The key goes through .NET SendKeys: WScript.Shell.SendKeys is known to toggle Num Lock
-- off and on around every call, which keyboard software reports to the user each time.
local WINDOWS_STACK = 'powershell -NoProfile -WindowStyle Hidden -Command "'
    .. "$w = New-Object -ComObject WScript.Shell; "
    .. "$p = (Get-Process Lightroom | Select-Object -First 1).Id; "
    .. "if (-not $w.AppActivate($p)) { exit 3 }; "
    .. "Start-Sleep -Milliseconds 300; "
    .. "Add-Type -AssemblyName System.Windows.Forms; "
    .. "[System.Windows.Forms.SendKeys]::SendWait('^g'); exit 0"
    .. '"'

function Keys.isSupported()
    return WIN_ENV == true
end

-- Must be called from an async task. Returns true when the shortcut was sent.
function Keys.sendStack()
    if not Keys.isSupported() then
        return false
    end
    return LrTasks.execute(WINDOWS_STACK) == 0
end

return Keys
