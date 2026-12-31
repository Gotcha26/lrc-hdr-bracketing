--[[
    Tests for finding the log file of the plug-in. Run from the repository root:
        luajit tests/lua/test_hdr_logfile.lua
    LogFile.lua is pure Lua: the folders of the machine and the file test are given to it.
]]

local LogFile = dofile("hdrBracketing.lrplugin/LogFile.lua")

local failures, total = 0, 0
local function check(name, got, expected)
    total = total + 1
    if got ~= expected then
        failures = failures + 1
        print(string.format("FAIL %s: expected %q, got %q", name, tostring(expected), tostring(got)))
    end
end

local function join(parent, child) return parent .. "/" .. child end

local WIN = "H/AppData/Local/Adobe/Lightroom/Logs/LrClassicLogs"
local MAC = "H/Library/Logs/Adobe/Lightroom/LrClassicLogs"
local OLD = "D/LrClassicLogs"

local function find(isWindows, present)
    local set = {}
    for _, path in ipairs(present) do set[path] = true end
    return LogFile.find {
        home = "H", documents = "D", isWindows = isWindows, join = join,
        exists = function(path) return set[path] or false end,
    }
end

check("Windows, log file", find(true, { WIN, WIN .. "/HdrBracketing.log" }), WIN .. "/HdrBracketing.log")
check("macOS, log file", find(false, { MAC, MAC .. "/HdrBracketing.log" }), MAC .. "/HdrBracketing.log")
check("before Lightroom 14", find(true, { OLD, OLD .. "/HdrBracketing.log" }), OLD .. "/HdrBracketing.log")
check("no log yet: the folder", find(true, { WIN }), WIN)
check("a log file wins over an empty newer folder",
    find(true, { WIN, OLD, OLD .. "/HdrBracketing.log" }), OLD .. "/HdrBracketing.log")
check("nothing there", find(true, {}), nil)
check("folders looked at, for the message", table.concat(LogFile.folders {
    home = "H", documents = "D", isWindows = false, join = join,
}, ";"), MAC .. ";" .. OLD)

print(string.format("%d/%d passed", total - failures, total))
if failures > 0 then os.exit(1) end
