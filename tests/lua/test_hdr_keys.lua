--[[
    Tests for the pure parts of Keys.lua, HDR Bracketing plugin (issue #36).
    Run from the repository root:
        luajit tests/lua/test_hdr_keys.lua
    Lightroom's import is stubbed; sendStack is not exercised here.
]]

import = function() return {} end

local Keys = dofile("hdrBracketing.lrplugin/Keys.lua")

local failures, total = 0, 0
local function check(name, got, expected)
    total = total + 1
    if got ~= expected then
        failures = failures + 1
        print(string.format("FAIL %s: expected %s, got %s", name, tostring(expected), tostring(got)))
    end
end

local function parse(text)
    local ok, reason = Keys.parseMacOutput(text)
    return tostring(ok) .. "/" .. tostring(reason)
end

check("ok", parse("ok\n"), "true/nil")
check("ok with spaces", parse("  ok  \r\n"), "true/nil")
check("no lightroom", parse("nolr\n"), "false/no_lightroom")
check("automation denied", parse("error -1743\n"), "false/automation")
check("assistive access", parse("error -1719\n"), "false/accessibility")
check("ax api disabled", parse("error -25211\n"), "false/accessibility")
check("keystrokes refused", parse("error 1002\n"), "false/accessibility")
check("other error", parse("error -600\n"), "false/failed")
check("empty", parse(""), "false/failed")
check("nil", parse(nil), "false/failed")
check("compile error", parse("StackShortcut.applescript: execution error: x (-2741)\n"), "false/failed")
check("verdict after noise", parse("some warning\nerror -1743\n"), "false/automation")

check("label mac", Keys.shortcutLabel(true), "Cmd+G")
check("label windows", Keys.shortcutLabel(false), "Ctrl+G")

check("unsupported off Lightroom", Keys.isSupported(), false)

-- macOS: paths go to the shell in single quotes, where $ and backquotes stay as they are.
check("quote plain", Keys.shellQuote("/Users/a/HDR.lrplugin/x.applescript"), "'/Users/a/HDR.lrplugin/x.applescript'")
check("quote dollar and backquote", Keys.shellQuote("/a/$HOME/`x`"), "'/a/$HOME/`x`'")
check("quote single quote", Keys.shellQuote("/a/it's"), "'/a/it'\\''s'")

-- Windows: what the PowerShell exit code means.
check("windows ok", Keys.windowsReason(0), nil)
check("windows no window", Keys.windowsReason(3), "failed")
check("windows PowerShell restricted", Keys.windowsReason(4), "blocked")
check("windows other", Keys.windowsReason(1), "failed")

print(string.format("%d/%d passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
