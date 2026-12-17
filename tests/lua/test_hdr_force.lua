--[[
    Tests for "stack it anyway": the series left alone that can still be stacked, and the
    stacking command offering it.
    Run from the repository root:
        luajit tests/lua/test_hdr_force.lua
    Lightroom, ExifTool and the keyboard are stubbed.
]]

package.path = "hdrBracketing.lrplugin/?.lua;" .. package.path

local failures, total = 0, 0
local function check(name, got, expected)
    total = total + 1
    if got ~= expected then
        failures = failures + 1
        print(string.format("FAIL %s: expected %s, got %s", name, tostring(expected), tostring(got)))
    end
end

-- A fake catalog of one folder -------------------------------------------

local photos, records, selection = {}, {}, nil

local function leaf(path) return path:match("[^/\\]+$") end

local function addPhoto(record)
    local id = #photos + 1
    local name = string.format("IMG_%04d.CR2", id)
    local photo = { localIdentifier = id, path = "D:/photos/" .. name }
    function photo:getRawMetadata(key)
        if key == "isInStackInFolder" then return self.stack ~= nil end
        if key == "stackInFolderMembers" then return self.stack end
        if key == "stackPositionInFolder" then return self.position end
    end
    photos[id] = photo
    records[name:lower()] = record
    return photo
end

local function stack(members)
    for i, photo in ipairs(members) do
        photo.stack, photo.position = members, i
    end
end

-- The series of 2026-12-15: 10 s at the centre, the +2 EV frame stopped at 30 s.
local function cappedSeries(start)
    local shutters = { 10, 2.5, 4, 6, 15, 25, 30 }
    local times = { 0, 10.95, 13.8, 18.12, 24.68, 41.46, 67.25 }
    local aeb = { 0, -2, -1.3333, -0.6667, 0.6667, 1.3333, 2 }
    local added = {}
    for i = 1, 7 do
        added[i] = addPhoto({ time = start + times[i], shutter = shutters[i], aperture = 9,
            iso = 100, autoBracket = true, aebValue = aeb[i], aebShotCount = 7 })
    end
    return added
end

local function reset()
    photos, records, selection = {}, {}, nil
end

local catalog = {}
function catalog:batchGetRawMetadata(list)
    local out = {}
    for _, photo in ipairs(list) do
        out[photo] = { path = photo.path, fileFormat = "RAW", isVirtualCopy = false,
            isInStackInFolder = photo.stack ~= nil, stackInFolderMembers = photo.stack }
    end
    return out
end
function catalog:batchGetFormattedMetadata() return {} end
function catalog:setSelectedPhotos(active, others) selection = { active, unpack(others) } end

local folder = {}
function folder:type() return "LrFolder" end
function folder:getPhotos() return photos end
function catalog:getActiveSources() return { folder } end

-- Lightroom stubs ---------------------------------------------------------

local dialogs = { answers = {}, confirms = {}, messages = {} }
local keysSent = 0

local scope = {}
function scope:setCaption() end
function scope:setPortionComplete() end
function scope:isCanceled() return false end
function scope:done() end

local stubs = {
    LrApplication = { activeCatalog = function() return catalog end },
    LrApplicationView = { getCurrentModuleName = function() return "library" end },
    LrPathUtils = { leafName = leaf },
    LrTasks = { pcall = pcall, sleep = function() end },
    LrPrefs = { prefsForPlugin = function() return {} end },
    LrProgressScope = function() return scope end,
    LrLogger = function() return { enable = function() end, info = function() end } end,
    LrFunctionContext = { postAsyncTaskWithContext = function(_, task) task({}) end },
    LrDialogs = {
        attachErrorDialogToFunctionContext = function() end,
        message = function(_, text) dialogs.messages[#dialogs.messages + 1] = text end,
        confirm = function(_, text)
            dialogs.confirms[#dialogs.confirms + 1] = text
            return table.remove(dialogs.answers, 1) or "cancel"
        end,
    },
}
_G.import = function(name) return stubs[name] or {} end
_G.LOC = function(text, ...)
    local args = { ... }
    local default = text:match("=(.*)$") or text
    return (default:gsub("%^(%d)", function(n) return tostring(args[tonumber(n)]) end))
end

package.loaded.ExifTool = {
    locate = function() return "exiftool" end,
    buildReadArgs = function() return {} end,
    run = function() return 0, "" end,
    parseTable = function()
        local out = {}
        for name, record in pairs(records) do
            local copy = {}
            for k, v in pairs(record) do copy[k] = v end
            out[name] = copy
        end
        return out
    end,
}
package.loaded.Keys = {
    isSupported = function() return true end,
    sendStack = function()
        keysSent = keysSent + 1
        stack(selection)
        return true
    end,
}

local Sequences = require "Sequences"

local function find()
    return Sequences.find({ folder }, "exiftool")
end

-- Which series can be stacked anyway ---------------------------------------

reset()
local series = cappedSeries(0)
local sequences, leftOver, leftList = find()
check("capped: not a sequence", #sequences, 0)
check("capped: left over", leftOver, 7)
local forced = leftList[1].sequence
check("capped: can be stacked anyway", forced and #forced.frames, 7)
check("capped: the 10 s frame on top", forced and Sequences.top(forced).id, series[1])

stack(series)
sequences, leftOver, leftList = find()
check("stacked anyway: no longer reported", #leftList, 0)
check("stacked anyway: no longer counted", leftOver, 0)

reset()
series = cappedSeries(0)
local other = addPhoto({ time = 900, shutter = 1, aperture = 9, iso = 100, autoBracket = false })
stack({ series[1], other })
sequences, leftOver, leftList = find()
check("stacked with another photo: reported", #leftList, 1)
check("stacked with another photo: never forced", leftList[1].sequence, nil)

reset()
addPhoto({ time = 0, shutter = 1, aperture = 9, iso = 100, autoBracket = true })
addPhoto({ time = 500, shutter = 1, aperture = 9, iso = 100, autoBracket = false })
addPhoto({ time = 900, shutter = 1, aperture = 9, iso = 100, autoBracket = false })
sequences, leftOver, leftList = find()
check("lone frame: reported", #leftList, 1)
check("lone frame: nothing to stack", leftList[1].sequence, nil)

-- An even number of frames, without a 0 EV value: the lower median goes on top.
reset()
local even = {}
for i, shutter in ipairs({ 1, 0.25, 4, 0.5 }) do
    even[i] = addPhoto({ time = i, shutter = shutter, aperture = 9, iso = 100, autoBracket = true })
end
sequences, leftOver, leftList = find()
check("even series: top frame", leftList[1].sequence and Sequences.top(leftList[1].sequence).id, even[4])

-- A merged HDR made from the series joins its stack.
reset()
series = cappedSeries(0)
local dng = addPhoto({ isMergedHdr = true, time = 67, shutter = 2.5, aperture = 9, iso = 100 })
sequences, leftOver, leftList = find()
check("merged HDR: on top of the forced stack",
    leftList[1].sequence and Sequences.top(leftList[1].sequence).id, dng)

-- The stacking command ------------------------------------------------------

local function command(answers)
    dialogs = { answers = answers, confirms = {}, messages = {} }
    keysSent = 0
    package.loaded.StackSequences = nil
    require "StackSequences"
end

reset()
series = cappedSeries(0)
command({ "ok" })
check("offer: report first", #dialogs.messages >= 1, true)
check("offer: one question", #dialogs.confirms, 1)
check("offer: names the series", (dialogs.confirms[1] or ""):find("IMG_0001.CR2", 1, true) ~= nil, true)
check("offer accepted: stacked", series[1].stack and #series[1].stack, 7)
check("offer accepted: centre on top", series[1].position, 1)
check("offer accepted: final report", (dialogs.messages[#dialogs.messages] or ""):find("1 of 1", 1, true) ~= nil, true)

reset()
series = cappedSeries(0)
command({ "cancel" })
check("offer refused: nothing sent", keysSent, 0)

reset()
cappedSeries(0)
local second = cappedSeries(1000)
command({ "other", "ok" })
check("two series: one question each", #dialogs.confirms, 2)
check("two series: only the accepted one", keysSent, 1)
check("two series: the second one", second[1].stack and #second[1].stack, 7)

reset()
cappedSeries(0)
cappedSeries(1000)
command({ "cancel" })
check("cancel stops the questions", #dialogs.confirms, 1)

-- Every text of the command has its French translation.
local french = assert(io.open("hdrBracketing.lrplugin/TranslatedStrings_fr.txt", "rb")):read("*a")
for key in assert(io.open("hdrBracketing.lrplugin/StackSequences.lua", "rb")):read("*a"):gmatch("(%$%$%$/[%w/]+)=") do
    check("french " .. key, french:find('"' .. key .. "=", 1, true) ~= nil, true)
end

print(string.format("%d/%d passed", total - failures, total))
if failures > 0 then os.exit(1) end
