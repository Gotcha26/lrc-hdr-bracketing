--[[
    Sequences.lua - finds the bracket sequences that are not stacked yet in the folders
    shown in the Library, for the two stacking commands.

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

-- Raw photos of a folder that are not in a stack yet: { photo, path } each.
local function unstackedRaws(catalog, folder)
    local photos = folder:getPhotos(false)
    local list = {}
    if #photos == 0 then
        return list
    end
    local meta = catalog:batchGetRawMetadata(photos,
        { "path", "fileFormat", "isVirtualCopy", "isInStackInFolder" })
    for _, photo in ipairs(photos) do
        local m = meta[photo]
        if m and m.path and not m.isVirtualCopy and not m.isInStackInFolder
            and (m.fileFormat == "RAW" or m.fileFormat == "DNG") then
            list[#list + 1] = { photo = photo, path = m.path }
        end
    end
    return list
end

-- Returns sequences, leftOver for the given folders.
-- Each sequence is { frames, centre } as in Bracket.findSequences; frame.id is the LrPhoto.
-- progress(done, total) is called between folders when given.
function Sequences.find(folders, exe, progress)
    local catalog = LrApplication.activeCatalog()
    local sequences, leftOver = {}, 0
    for index, folder in ipairs(folders) do
        if progress then progress(index - 1, #folders) end
        local raws = unstackedRaws(catalog, folder)
        if #raws >= 3 then
            local paths = {}
            for i, r in ipairs(raws) do paths[i] = r.path end
            local _, output = ExifTool.run(exe, ExifTool.buildReadArgs(paths))
            local records = ExifTool.parseTable(output)
            local frames = {}
            for _, r in ipairs(raws) do
                local record = records[LrPathUtils.leafName(r.path):lower()]
                -- A merged HDR is not a source frame.
                if record and not record.isMergedHdr and record.shutter and record.time then
                    record.id = r.photo
                    record.path = r.path
                    frames[#frames + 1] = record
                end
            end
            local found, left = Bracket.findSequences(frames)
            for _, s in ipairs(found) do sequences[#sequences + 1] = s end
            leftOver = leftOver + left
        end
    end
    return sequences, leftOver
end

-- Selects the frames of a sequence, its centre frame being the active photo: stacking the
-- selection then puts the centre frame on top.
function Sequences.select(sequence)
    local others = {}
    for _, f in ipairs(sequence.frames) do
        if f ~= sequence.centre then others[#others + 1] = f.id end
    end
    LrApplication.activeCatalog():setSelectedPhotos(sequence.centre.id, others)
end

-- Is the sequence now one stack with its centre frame on top?
function Sequences.isStacked(sequence)
    local ok, result = LrTasks.pcall(function()
        local centre = sequence.centre.id
        if not centre:getRawMetadata("isInStackInFolder") then
            return false
        end
        local members = centre:getRawMetadata("stackInFolderMembers") or {}
        return centre:getRawMetadata("stackPositionInFolder") == 1 and #members == #sequence.frames
    end)
    return ok and result
end

return Sequences
