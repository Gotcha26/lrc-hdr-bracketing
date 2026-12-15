--[[
    Sequences.lua - finds the bracket sequences that still have to be stacked in the folders
    shown in the Library, for the two stacking commands. A merged HDR DNG belongs to the
    stack of its sequence.

    Stacks belong to a folder: the commands only work when the Library shows folders, and a
    sequence never spans two folders.
]]

local LrApplication = import "LrApplication"
local LrApplicationView = import "LrApplicationView"
local LrPathUtils = import "LrPathUtils"
local LrTasks = import "LrTasks"

local Bracket = require "Bracket"
local ExifTool = require "ExifTool"

local Sequences = {}

-- Folders currently shown, or nil with a reason: "not_library" or "not_folder".
function Sequences.activeFolders()
    local ok, module = LrTasks.pcall(LrApplicationView.getCurrentModuleName)
    if ok and module ~= "library" then
        return nil, "not_library"
    end
    local sources = LrApplication.activeCatalog():getActiveSources()
    local folders = {}
    for _, source in ipairs(sources or {}) do
        local isFolder = type(source) == "table" and type(source.type) == "function"
            and source:type() == "LrFolder"
        if not isFolder then
            return nil, "not_folder"
        end
        folders[#folders + 1] = source
    end
    if #folders == 0 then
        return nil, "not_folder"
    end
    return folders
end

-- Raw photos of a folder: { photo, path, stack } each, stack being the members of the stack
-- the photo is in (nil when it is not stacked).
local function rawsOf(catalog, folder)
    local photos = folder:getPhotos(false)
    local list = {}
    if #photos == 0 then
        return list
    end
    local meta = catalog:batchGetRawMetadata(photos,
        { "path", "fileFormat", "isVirtualCopy", "isInStackInFolder", "stackInFolderMembers" })
    for _, photo in ipairs(photos) do
        local m = meta[photo]
        if m and m.path and not m.isVirtualCopy
            and (m.fileFormat == "RAW" or m.fileFormat == "DNG") then
            list[#list + 1] = {
                photo = photo,
                path = m.path,
                stack = m.isInStackInFolder and m.stackInFolderMembers or nil,
            }
        end
    end
    return list
end

-- What to do with a sequence, given the stacks its photos are already in:
-- Photos are compared by their catalog identifier, not as Lua objects.
--   "done"    all its photos already form one stack;
--   "foreign" one of them is stacked with photos that are not part of the sequence: that
--             stack is the user's, the sequence is left alone;
--   "todo"    otherwise (nothing stacked, or stacks holding only photos of the sequence,
--             for instance the frames stacked without their merged DNG).
local function stackState(sequence, stackOf)
    local inSequence, count = {}, 0
    for _, f in ipairs(sequence.frames) do inSequence[f.id.localIdentifier] = true; count = count + 1 end
    for _, d in ipairs(sequence.merged or {}) do inSequence[d.id.localIdentifier] = true; count = count + 1 end

    local complete = true
    for photo in pairs(inSequence) do
        local stack = stackOf[photo]
        if not stack then
            complete = false
        else
            for _, member in ipairs(stack) do
                if not inSequence[member.localIdentifier] then
                    return "foreign"
                end
            end
            if #stack ~= count then complete = false end
        end
    end
    return complete and "done" or "todo"
end

-- Returns sequences, leftOver, leftList for the given folders.
-- Each sequence is { frames, centre } as in Bracket.findSequences; frame.id is the LrPhoto.
-- leftList holds one { path, reason } per bracketed frame left alone, reason being
-- "uncertain" (no trustworthy sequence) or "foreign" (stacked with other photos).
-- progress(done, total) is called between folders when given.
function Sequences.find(folders, exe, progress)
    local catalog = LrApplication.activeCatalog()
    local sequences, leftOver, leftList = {}, 0, {}
    for index, folder in ipairs(folders) do
        if progress then progress(index - 1, #folders) end
        local raws = rawsOf(catalog, folder)
        if #raws >= 3 then
            local paths, stackOf = {}, {}
            for i, r in ipairs(raws) do
                paths[i] = r.path
                stackOf[r.photo.localIdentifier] = r.stack
            end
            local _, output = ExifTool.run(exe, ExifTool.buildReadArgs(paths))
            local records = ExifTool.parseTable(output)
            local frames, merged, framePhotos = {}, {}, {}
            for _, r in ipairs(raws) do
                local record = records[LrPathUtils.leafName(r.path):lower()]
                if record then
                    record.id = r.photo
                    record.path = r.path
                    if record.isMergedHdr then
                        -- Not a source frame: it joins the stack of its sequence, on top.
                        merged[#merged + 1] = record
                    elseif record.shutter and record.time then
                        frames[#frames + 1] = record
                        framePhotos[#framePhotos + 1] = r.photo
                    end
                end
            end
            if #merged > 0 and #framePhotos > 0 then
                -- A merged DNG keeps the original file name of one of its source frames.
                local ok, names = LrTasks.pcall(function()
                    return catalog:batchGetFormattedMetadata(framePhotos, { "preservedFileName" })
                end)
                if ok and names then
                    for _, f in ipairs(frames) do
                        local name = names[f.id] and names[f.id].preservedFileName
                        if type(name) == "string" and name ~= "" then f.originalName = name end
                    end
                end
            end
            local found, left, leftFrames = Bracket.findSequences(frames)
            for _, f in ipairs(leftFrames) do
                leftList[#leftList + 1] = { path = f.path, reason = "uncertain" }
            end
            Bracket.attachMerged(found, merged)
            for _, s in ipairs(found) do
                local state = stackState(s, stackOf)
                if state == "todo" then
                    sequences[#sequences + 1] = s
                elseif state == "foreign" then
                    left = left + #s.frames
                    for _, f in ipairs(s.frames) do
                        leftList[#leftList + 1] = { path = f.path, reason = "foreign" }
                    end
                end
            end
            leftOver = leftOver + left
        end
    end
    return sequences, leftOver, leftList
end

local REPORT_MAX_LINES = 12

-- Report lines naming the frames left alone (at most REPORT_MAX_LINES), every one of them
-- going to the log. Empty when nothing was left alone.
function Sequences.leftOverLines(leftList, log)
    local reasons = {
        uncertain = LOC "$$$/HdrBracketing/Left/Uncertain=no complete, certain sequence",
        foreign = LOC "$$$/HdrBracketing/Left/Foreign=already stacked with other photos",
    }
    local lines = {}
    for i, item in ipairs(leftList) do
        local line = LrPathUtils.leafName(item.path) .. " : " .. (reasons[item.reason] or item.reason)
        if log then log:info("left alone: " .. line) end
        if i <= REPORT_MAX_LINES then lines[#lines + 1] = line end
    end
    if #leftList > REPORT_MAX_LINES then
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Left/More=... and ^1 more: see HdrBracketing.log in the Lightroom logs folder (LrClassicLogs).",
            #leftList - REPORT_MAX_LINES)
    end
    return lines
end

-- The photo that goes on top of the stack: the merged HDR when the sequence has one (as
-- Lightroom does after a merge), otherwise the centre frame.
function Sequences.top(sequence)
    local merged = sequence.merged and sequence.merged[1]
    return (merged or sequence.centre)
end

local function photosOf(sequence)
    local photos = {}
    for _, f in ipairs(sequence.frames) do photos[#photos + 1] = f.id end
    for _, d in ipairs(sequence.merged or {}) do photos[#photos + 1] = d.id end
    return photos
end

-- Selects the photos of a sequence, the top one being the active photo: stacking the
-- selection puts the active photo on top.
function Sequences.select(sequence)
    local top = Sequences.top(sequence).id
    local others = {}
    for _, photo in ipairs(photosOf(sequence)) do
        if photo ~= top then others[#others + 1] = photo end
    end
    LrApplication.activeCatalog():setSelectedPhotos(top, others)
end

-- Is the sequence now one stack with the expected photo on top?
function Sequences.isStacked(sequence)
    local ok, result = LrTasks.pcall(function()
        local top = Sequences.top(sequence).id
        if not top:getRawMetadata("isInStackInFolder") then
            return false
        end
        local members = top:getRawMetadata("stackInFolderMembers") or {}
        return top:getRawMetadata("stackPositionInFolder") == 1 and #members == #photosOf(sequence)
    end)
    return ok and result
end

return Sequences
