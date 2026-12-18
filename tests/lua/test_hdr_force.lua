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

local ROOT, SUB = "D:/photos", "D:/photos/sub"

-- hidden: photos a Library filter hides (Lightroom cannot select them). exifBroken: ExifTool
-- fails. keepOldTop: grouping photos of which one already tops a stack keeps that top.
-- cancelAfter: the progress is cancelled once this many shortcuts were sent.
local photos, records, selection, hidden, exifBroken, keepOldTop, cancelAfter, keysRefused

local function leaf(path) return path:match("[^/\\]+$") end
local function parent(path) return path:match("^(.*)[/\\][^/\\]+$") end

local function addPhoto(record, dir)
    local id = #photos + 1
    local name = string.format("IMG_%04d.CR2", id)
    local photo = { localIdentifier = id, path = (dir or ROOT) .. "/" .. name }
    function photo:getRawMetadata(key)
        if key == "isInStackInFolder" then return self.stack ~= nil end
        if key == "stackInFolderMembers" then return self.stack end
        if key == "stackPositionInFolder" then return self.position end
        if key == "isVirtualCopy" then return self.master ~= nil end
        if key == "masterPhoto" then return self.master end
    end
    photos[id] = photo
    if record then records[name:lower()] = record end
    return photo
end

-- Grouping photos takes them out of the stacks they were in.
local function stack(members)
    local top = members[1]
    if keepOldTop then
        for _, photo in ipairs(members) do
            if photo.stack and photo.position == 1 then top = photo break end
        end
    end
    local ordered = { top }
    for _, photo in ipairs(members) do
        if photo ~= top then ordered[#ordered + 1] = photo end
    end
    for _, photo in ipairs(ordered) do
        local old = photo.stack
        if old then
            for i = #old, 1, -1 do
                if old[i] == photo then table.remove(old, i) end
            end
            for i, other in ipairs(old) do other.position = i end
            if #old == 1 then old[1].stack, old[1].position = nil, nil end
        end
    end
    for i, photo in ipairs(ordered) do
        photo.stack, photo.position = ordered, i
    end
end

-- A virtual copy: Lightroom stacks it under its master.
local function virtualCopy(master)
    local copy = addPhoto(nil)
    copy.path, copy.master = master.path, master
    if master.stack then
        local members = master.stack
        members[#members + 1] = copy
        copy.stack, copy.position = members, #members
    else
        local members = { master, copy }
        master.stack, master.position = members, 1
        copy.stack, copy.position = members, 2
    end
    return copy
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

-- A complete 3-frame sequence, order 0,-,+: the first frame is the centre one.
local function regularSeries(start, dir)
    local added = {}
    for i, shot in ipairs({ { 1 / 60, 0 }, { 1 / 240, -2 }, { 1 / 15, 2 } }) do
        added[i] = addPhoto({ time = start + 0.3 * (i - 1), shutter = shot[1], aperture = 8, iso = 100,
            autoBracket = true, aebValue = shot[2], aebShotCount = 3, aebSequence = "0-+" }, dir)
    end
    return added
end

local function reset()
    photos, records, selection, hidden = {}, {}, nil, {}
    exifBroken, keepOldTop, cancelAfter, keysRefused = false, false, nil, nil
end
reset()

local catalog = {}
function catalog:batchGetRawMetadata(list)
    local out = {}
    for _, photo in ipairs(list) do
        out[photo] = { path = photo.path, fileFormat = "RAW", isVirtualCopy = photo.master ~= nil,
            masterPhoto = photo.master, isInStackInFolder = photo.stack ~= nil,
            stackInFolderMembers = photo.stack, stackPositionInFolder = photo.position }
    end
    return out
end
function catalog:batchGetFormattedMetadata() return {} end
function catalog:setSelectedPhotos(active, others)
    selection = {}
    for _, photo in ipairs({ active, unpack(others) }) do
        if not hidden[photo] then selection[#selection + 1] = photo end
    end
end
-- Lightroom may hand back other Lua objects for the same photos: only localIdentifier holds.
local function alias(photo) return photo and { localIdentifier = photo.localIdentifier } end
function catalog:getTargetPhoto() return alias(selection and selection[1]) end
function catalog:getTargetPhotos()
    local out = {}
    for i, photo in ipairs(selection or {}) do out[i] = alias(photo) end
    return out
end

-- A folder shows its own photos, and those of its subfolders when asked.
local function folderAt(path)
    local f = {}
    function f:type() return "LrFolder" end
    function f:getPhotos(withSubfolders)
        local out = {}
        for _, photo in ipairs(photos) do
            local dir = parent(photo.path)
            if dir == path or (withSubfolders and dir:sub(1, #path + 1) == path .. "/") then
                out[#out + 1] = photo
            end
        end
        return out
    end
    return f
end
local folder, subfolder = folderAt(ROOT), folderAt(SUB)
local activeSources = { folder }
function catalog:getActiveSources() return activeSources end

-- Lightroom stubs ---------------------------------------------------------

local dialogs = { answers = {}, confirms = {}, messages = {} }
local keysSent = 0

local scope = {}
function scope:setCaption() end
function scope:setPortionComplete() end
function scope:isCanceled() return cancelAfter ~= nil and keysSent >= cancelAfter end
function scope:done() end

local stubs = {
    LrApplication = { activeCatalog = function() return catalog end },
    LrApplicationView = { getCurrentModuleName = function() return "library" end },
    LrPathUtils = { leafName = leaf, parent = parent },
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
    run = function()
        if exifBroken then return 1, "Error: cannot read the files" end
        return 0, ""
    end,
    parseTable = function()
        local out = {}
        if exifBroken then return out end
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
        if keysRefused then return false, keysRefused end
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

-- Findings of the stacking review -------------------------------------------

local function lastMessage() return dialogs.messages[#dialogs.messages] or "" end
local function says(text) return lastMessage():find(text, 1, true) ~= nil end

-- Photos of subfolders, as Lightroom shows them by default.
reset()
regularSeries(0, SUB)
check("subfolder: sequence found", #find(), 1)
activeSources = { folder, subfolder }
check("folder and subfolder shown: found once", #find(), 1)
activeSources = { folder }

-- A folder with only two frames left still reports them.
reset()
local pair = regularSeries(0)
table.remove(photos, 3)
pair[3] = nil
sequences, leftOver, leftList = find()
check("two frames alone: counted", leftOver, 2)
check("two frames alone: listed", #leftList, 1)

-- ExifTool failing is not "nothing to stack".
reset()
regularSeries(0)
exifBroken = true
local _, _, _, problems = find()
check("exiftool failure: reported by find", problems and #problems.exiftool, 1)
command({ "ok" })
check("exiftool failure: in the report", says("ExifTool"), true)

-- A virtual copy stacked under its master does not make the sequence someone else's stack.
reset()
local withCopy = regularSeries(0)
virtualCopy(withCopy[2])
sequences, leftOver, leftList = find()
check("virtual copy: still to stack", #sequences, 1)
check("virtual copy: not reported", #leftList, 0)
command({ "ok" })
check("virtual copy: stacked", says("1 of 1"), true)
check("virtual copy: no stop", says("Stopped"), false)

-- A copy made after stacking keeps the sequence done.
reset()
local done = regularSeries(0)
stack(done)
virtualCopy(done[1])
sequences, leftOver, leftList = find()
check("copy after stacking: nothing to do", #sequences, 0)
check("copy after stacking: nothing reported", #leftList, 0)

-- A merged DNG added to a stack whose top Lightroom keeps.
reset()
local framesFirst = regularSeries(0)
stack(framesFirst)
local lateDng = addPhoto({ isMergedHdr = true, time = 0.6, shutter = 1 / 240, aperture = 8, iso = 100 })
keepOldTop = true
command({ "ok" })
check("old top kept: said so", says("not on top"), true)
check("old top kept: names the DNG", says(leaf(lateDng.path)), true)
sequences, leftOver, leftList = find()
check("old top kept: listed afterwards", leftList[1] and leftList[1].reason, "top")
check("old top kept: not stacked again", #sequences, 0)

-- Photos a filter hides: no shortcut is sent.
reset()
local filtered = regularSeries(0)
hidden[filtered[3]] = true
command({ "ok" })
check("hidden photo: no shortcut", keysSent, 0)
check("hidden photo: said so", says("did not select"), true)

-- Cancelling stops, says so, and asks nothing more.
reset()
regularSeries(0)
regularSeries(100)
cappedSeries(1000)
cancelAfter = 1
command({ "ok", "ok" })
check("cancel: one stacked", keysSent, 1)
check("cancel: said so", says("Cancelled"), true)
check("cancel: no stack-anyway question", #dialogs.confirms, 1)

-- A merged HDR that matches no sequence is named, not dropped silently.
reset()
regularSeries(0)
addPhoto({ isMergedHdr = true, preservedName = "OTHER_0001.CR2", time = 900, shutter = 1 / 240,
    aperture = 8, iso = 100 })
_, _, _, problems = find()
check("orphan merged HDR: reported by find", problems and #problems.orphans, 1)
command({ "ok" })
check("orphan merged HDR: in the report", says("match no sequence"), true)

-- PowerShell restricted on Windows: said so, not "the keyboard focus".
reset()
regularSeries(0)
keysRefused = "blocked"
command({ "ok" })
check("PowerShell restricted: said so", says("PowerShell is restricted"), true)
check("PowerShell restricted: not the focus", says("keyboard focus"), false)

-- Every text of the command has its French translation.
local french = assert(io.open("hdrBracketing.lrplugin/TranslatedStrings_fr.txt", "rb")):read("*a")
for key in assert(io.open("hdrBracketing.lrplugin/StackSequences.lua", "rb")):read("*a"):gmatch("(%$%$%$/[%w/]+)=") do
    check("french " .. key, french:find('"' .. key .. "=", 1, true) ~= nil, true)
end

print(string.format("%d/%d passed", total - failures, total))
if failures > 0 then os.exit(1) end
