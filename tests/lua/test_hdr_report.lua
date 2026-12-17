--[[
    Tests for the lines of the stacking report naming the frames left alone.
    Run from the repository root:
        luajit tests/lua/test_hdr_report.lua
    Lightroom is stubbed: LOC returns the English default with its arguments filled in.
]]

_G.import = function(name)
    if name == "LrPathUtils" then
        return { leafName = function(path) return path:match("[^/\\]+$") end }
    end
    return {}
end

_G.LOC = function(text, ...)
    local args = { ... }
    local default = text:match("=(.*)$") or text
    return (default:gsub("%^(%d)", function(n) return tostring(args[tonumber(n)]) end))
end

package.path = "hdrBracketing.lrplugin/?.lua;" .. package.path
local Sequences = require "Sequences"

local failures, total = 0, 0
local function check(name, got, expected)
    total = total + 1
    if got ~= expected then
        failures = failures + 1
        print(string.format("FAIL %s: expected %s, got %s", name, tostring(expected), tostring(got)))
    end
end

local function paths(first, last)
    local out = {}
    for i = first, last do out[#out + 1] = string.format("D:/photos/IMG_%04d.CR2", i) end
    return out
end

local function lineFor(item)
    return Sequences.leftOverLines({ item })[1]
end

check("capped series", lineFor({ paths = paths(138, 144), reason = "capped", ev = 2.0000001, needed = 40.3 }),
    "IMG_0138.CR2 to IMG_0144.CR2 (7 frames): exposures not symmetric, shutter speed capped at 30 s (+2 EV needed about 40 s)")
check("single frame", lineFor({ paths = paths(1, 1), reason = "foreign" }),
    "IMG_0001.CR2: already stacked with other photos")
check("frame count", lineFor({ paths = paths(1, 6), reason = "count", expected = 7 }),
    "IMG_0001.CR2 to IMG_0006.CR2 (6 frames): 6 frame(s), the camera is set to 7")
check("frame count unknown", lineFor({ paths = paths(1, 4), reason = "count" }),
    "IMG_0001.CR2 to IMG_0004.CR2 (4 frames): 4 frame(s), not a complete sequence")

local texts = {
    asymmetric = "exposures not symmetric around the middle one",
    repeated = "the same exposure appears twice",
    gap = "pause too long between two frames",
    settings = "aperture or ISO changed during the series",
    aeb = "the middle exposure is not at 0 EV",
    order = "unknown shooting order",
    uncertain = "no complete, certain sequence",
}
for reason, text in pairs(texts) do
    check(reason, lineFor({ paths = paths(1, 1), reason = reason }), "IMG_0001.CR2: " .. text)
end

-- At most 12 lines in the dialog, every file name in the log.
local many, logged = {}, {}
for i = 1, 15 do many[i] = { paths = paths(i * 10, i * 10 + 2), reason = "gap" } end
local lines = Sequences.leftOverLines(many, { info = function(_, message) logged[#logged + 1] = message end })
check("lines capped", #lines, 13)
check("lines: rest counted", lines[13],
    "... and 3 more: see HdrBracketing.log in the Lightroom logs folder (LrClassicLogs).")
check("log: every series", #logged, 15)
check("log: every file name", logged[1]:find("IMG_0011.CR2", 1, true) ~= nil, true)
check("nothing left, no line", #Sequences.leftOverLines({}), 0)

-- Every text of the report has its French translation.
local french = assert(io.open("hdrBracketing.lrplugin/TranslatedStrings_fr.txt", "rb")):read("*a")
for key in assert(io.open("hdrBracketing.lrplugin/Sequences.lua", "rb")):read("*a"):gmatch("(%$%$%$/[%w/]+)=") do
    check("french " .. key, french:find('"' .. key .. "=", 1, true) ~= nil, true)
end

print(string.format("%d/%d passed", total - failures, total))
if failures > 0 then os.exit(1) end
