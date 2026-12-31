--[[
    FixHdrExif.lua - menu command "Fix EXIF of merged HDR photos".

    Lightroom writes into a merged HDR DNG the shutter speed, exposure compensation and
    original file name of the DARKEST frame of the bracket sequence. This command rewrites
    the DNG with the values of the CENTRE frame (median exposure).

    The catalog cannot be edited for these fields, so for each DNG, in this order:
        1. photo:saveMetadata()   so that nothing lives in the catalog only
        2. ExifTool               copies the centre frame fields into the DNG
        3. photo:readMetadata()   the catalog takes the corrected values
    Any other order ends in a "metadata conflict", and Lightroom writes its own capture
    date back at step 1. saveMetadata/readMetadata are undocumented SDK methods.

    When in doubt about the sequence, the DNG is left untouched and listed in the report.
]]

local LrApplication = import "LrApplication"
local LrDate = import "LrDate"
local LrDialogs = import "LrDialogs"
local LrFileUtils = import "LrFileUtils"
local LrFunctionContext = import "LrFunctionContext"
local LrPathUtils = import "LrPathUtils"
local LrPrefs = import "LrPrefs"
local LrProgressScope = import "LrProgressScope"
local LrTasks = import "LrTasks"

local LrLogger = import "LrLogger"

local Bracket = require "Bracket"
local Caption = require "Caption"
local ExifTool = require "ExifTool"

-- Log file: HdrBracketing.log in Lightroom's log folder (LrClassicLogs).
local log = LrLogger("HdrBracketing")
log:enable("logfile")

local CANDIDATE_WINDOW_SECONDS = 120 -- source frames are searched around the DNG capture time
local SAVE_START_TIMEOUT = 15        -- seconds to wait for Lightroom to start writing the file
local SAVE_STABLE_SECONDS = 1        -- the file must stay unchanged this long to be "written"
local POLL_SECONDS = 0.25

local TITLE = LOC "$$$/HdrBracketing/Menu/FixExif=Fix EXIF of merged HDR photos"

local function reasonText(reason, detail)
    local texts = {
        no_sources = LOC "$$$/HdrBracketing/Reason/NoSources=source frames not found in the catalog",
        ambiguous = LOC "$$$/HdrBracketing/Reason/Ambiguous=several sequences are possible",
        shot_count_mismatch = LOC "$$$/HdrBracketing/Reason/ShotCount=incomplete sequence (frame count differs from the camera setting)",
        aeb_mismatch = LOC "$$$/HdrBracketing/Reason/Aeb=the median frame is not the centre frame according to the camera",
        darkest_mismatch = LOC "$$$/HdrBracketing/Reason/Darkest=the DNG EXIF does not match this sequence",
        save_not_confirmed = LOC "$$$/HdrBracketing/Reason/SaveNotConfirmed=Lightroom did not save the metadata to the file in time",
    }
    if reason == "error" then
        return LOC("$$$/HdrBracketing/Reason/Error=ExifTool failed: ^1", detail or "")
    end
    return texts[reason] or tostring(reason)
end

local function modificationDate(path)
    local attributes = LrFileUtils.fileAttributes(path)
    return attributes and attributes.fileModificationDate
end

-- saveMetadata returns before the file is written: wait until the file has changed and
-- then stayed unchanged for a moment. Returns false when the file never changed: the save
-- cannot be told apart from one that has not started yet, and reading the file back then
-- would replace newer develop settings of the catalog with older ones from the file.
local function waitForSave(path, before)
    local waited, changed = 0, false
    while waited < SAVE_START_TIMEOUT do
        if modificationDate(path) ~= before then
            changed = true
            break
        end
        LrTasks.sleep(POLL_SECONDS)
        waited = waited + POLL_SECONDS
    end
    if not changed then
        return false
    end
    local last, stable = modificationDate(path), 0
    while stable < SAVE_STABLE_SECONDS do
        LrTasks.sleep(POLL_SECONDS)
        local now = modificationDate(path)
        if now == last then
            stable = stable + POLL_SECONDS
        else
            last, stable = now, 0
        end
    end
    return true
end

local function hasMethod(photo, name)
    local ok, value = LrTasks.pcall(function() return photo[name] end)
    return ok and type(value) == "function"
end

-- Every photo of the folders and collections shown, stacked ones included: a merged DNG
-- often sits inside a collapsed stack, below its centre frame, and the filmstrip (what
-- getTargetPhotos returns without a selection) only holds the top of each collapsed stack.
-- Sources without photos of their own ("All Photographs"...) fall back to the filmstrip.
local function photosShown(catalog)
    local photos, fallback = {}, false
    for _, source in ipairs(catalog:getActiveSources() or {}) do
        local ok, list = LrTasks.pcall(function()
            if type(source) == "table" and type(source.type) == "function" then
                local kind = source:type()
                if kind == "LrFolder" then return source:getPhotos(false) end
                if kind == "LrCollection" then return source:getPhotos() end
            end
            return nil
        end)
        if ok and type(list) == "table" then
            for _, photo in ipairs(list) do photos[#photos + 1] = photo end
        else
            fallback = true
        end
    end
    if fallback or #photos == 0 then
        for _, photo in ipairs(catalog:getMultipleSelectedOrAllPhotos()) do photos[#photos + 1] = photo end
    end
    return photos
end

-- Unique DNG files among some photos (virtual copies share their master's file), only those
-- named like a merged HDR when byName is set.
local function dngsOf(catalog, photos, byName)
    if #photos == 0 then
        return {}
    end
    local meta = catalog:batchGetRawMetadata(photos, { "path", "fileFormat", "isVirtualCopy", "masterPhoto" })
    local seen, dngs = {}, {}
    for _, photo in ipairs(photos) do
        local m = meta[photo]
        if m and m.fileFormat == "DNG" and m.path and not seen[m.path]
            and (not byName or Bracket.isMergedHdrName(LrPathUtils.leafName(m.path))) then
            -- Metadata is saved to and read from the file by the master photo, not by a copy.
            local master = (m.isVirtualCopy and m.masterPhoto) or photo
            seen[m.path] = true
            dngs[#dngs + 1] = { photo = master, path = m.path }
        end
    end
    return dngs
end

-- DNG files to fix, and whether they were searched for. The DNGs of the selection are taken
-- as they are. When nothing is selected, or the selection holds no DNG (only the frames of
-- a stack, for instance), the merged HDRs shown are picked by their file name ("-HDR.dng").
local function targetDngs(catalog)
    local active = catalog:getTargetPhoto()
    local targets = catalog:getTargetPhotos()
    local dngs = active and dngsOf(catalog, targets, false) or {}
    log:info(string.format("fix: active photo %s, %d target photo(s), %d DNG among them",
        active and "set" or "none", #targets, #dngs))
    if #dngs > 0 then
        return dngs, false
    end
    local shown = photosShown(catalog)
    dngs = dngsOf(catalog, shown, true)
    log:info(string.format("fix: searched %d photo(s) shown, %d named like a merged HDR", #shown, #dngs))
    return dngs, true
end

-- What is needed to pick candidates among some photos.
local function describe(catalog, photos)
    local list = {}
    if not photos or #photos == 0 then
        return list
    end
    local meta = catalog:batchGetRawMetadata(photos,
        { "path", "fileFormat", "dateTimeOriginal", "isVirtualCopy" })
    for _, photo in ipairs(photos) do
        local m = meta[photo]
        -- Source frames are raw files, possibly converted to DNG.
        if m and m.path and not m.isVirtualCopy
            and (m.fileFormat == "RAW" or m.fileFormat == "DNG") then
            list[#list + 1] = { photo = photo, path = m.path, time = m.dateTimeOriginal }
        end
    end
    return list
end

-- A catalog search only returns the top photo of a collapsed stack, and the source frames
-- usually sit below the merged DNG in such a stack: add the members of every stack met.
local function withStackMembers(catalog, photos)
    local out, seen = {}, {}
    local function add(photo)
        if not seen[photo] then
            seen[photo] = true
            out[#out + 1] = photo
        end
    end
    if #photos == 0 then
        return out
    end
    local meta = catalog:batchGetRawMetadata(photos, { "isInStackInFolder", "stackInFolderMembers" })
    for _, photo in ipairs(photos) do
        add(photo)
        local m = meta[photo]
        if m and m.isInStackInFolder and type(m.stackInFolderMembers) == "table" then
            for _, member in ipairs(m.stackInFolderMembers) do add(member) end
        end
    end
    return out
end

-- Photos of the DNG folder, cached per folder.
local function folderPhotos(catalog, folderPath, cache)
    local key = "folder:" .. folderPath
    if not cache[key] then
        local ok, photos = LrTasks.pcall(function()
            local folder = catalog:getFolderByPath(folderPath)
            return folder and folder:getPhotos(false)
        end)
        cache[key] = describe(catalog, withStackMembers(catalog, (ok and photos) or {}))
        log:info(string.format("folder %s: ok=%s, %d usable photo(s)%s", folderPath, tostring(ok),
            #cache[key], ok and "" or (", error: " .. tostring(photos))))
    end
    return cache[key]
end

-- Photos of the whole catalog shot around a capture time (the day before to the day after),
-- cached per period. The source frames are not always in the folder of the merged DNG.
local function catalogPhotosAround(catalog, time, cache)
    local from = LrDate.timeToUserFormat(time - 86400, "%Y-%m-%d")
    local to = LrDate.timeToUserFormat(time + 86400, "%Y-%m-%d")
    local key = "period:" .. from .. ":" .. to
    if not cache[key] then
        local ok, photos = LrTasks.pcall(function()
            return catalog:findPhotos {
                searchDesc = { criteria = "captureTime", operation = "in", value = from, value2 = to },
            }
        end)
        local found = (ok and type(photos) == "table") and photos or {}
        local expanded = withStackMembers(catalog, found)
        cache[key] = describe(catalog, expanded)
        log:info(string.format("catalog %s..%s: ok=%s, %d found, %d with stack members, %d usable photo(s)%s",
            from, to, tostring(ok), #found, #expanded, #cache[key],
            ok and "" or (", error: " .. tostring(photos))))
    end
    return cache[key]
end

local function originalName(photo)
    local ok, name = LrTasks.pcall(function()
        return photo:getFormattedMetadata("preservedFileName")
    end)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    return nil
end

-- ExifTool records, kept per path for the whole run: neighbouring DNGs share most of their
-- candidate frames, which would otherwise be read again for every DNG (issue #35). Only the
-- files not read yet go to ExifTool; a file without a record is asked again next time.
-- Returns { [lower-case file name] = record } for the given paths (one file per name), and
-- the ExifTool output ("" when everything was known).
local function readRecords(exe, paths, cache)
    cache.records = cache.records or {}
    local known, missing = cache.records, {}
    for _, path in ipairs(paths) do
        if not known[path] then missing[#missing + 1] = path end
    end
    local output = ""
    if #missing > 0 then
        _, output = ExifTool.run(exe, ExifTool.buildReadArgs(missing))
        local parsed = ExifTool.parseTable(output)
        for _, path in ipairs(missing) do
            known[path] = parsed[LrPathUtils.leafName(path):lower()]
        end
    end
    local records = {}
    for _, path in ipairs(paths) do
        if known[path] then records[LrPathUtils.leafName(path):lower()] = known[path] end
    end
    return records, output, #missing
end

-- Templates of the caption sentence, ^1 and ^2 left in place for Caption to fill. They are
-- passed to LOC as their own arguments: what LOC does with a ^1 it has no argument for is
-- not documented, and LOC substitutes in one pass, so the "^1" put back stays as it is.
local function captionWords()
    return {
        lead = LOC("$$$/HdrBracketing/Caption/Lead=HDR merge of ^1 frames", "^1"),
        amplitude = LOC("$$$/HdrBracketing/Caption/Amplitude=range of +/- ^1 EV", "^1"),
        duration = LOC("$$$/HdrBracketing/Caption/Duration=shot in about ^1", "^1"),
        underOneSecond = LOC "$$$/HdrBracketing/Caption/UnderOneSecond=shot in under a second",
        seconds = LOC("$$$/HdrBracketing/Caption/Seconds=^1 s", "^1"),
        minutes = LOC("$$$/HdrBracketing/Caption/Minutes=^1 min", "^1"),
        minutesSeconds = LOC("$$$/HdrBracketing/Caption/MinutesSeconds=^1 min ^2 s", "^1", "^2"),
    }
end

-- Adds the frame count, range and duration of the sequence to the caption of the DNG, after
-- the user's own text. Called before saveMetadata: Lightroom then writes the caption into the
-- file itself, ExifTool leaves it alone and readMetadata brings it back unchanged. Written
-- after readMetadata, it could be overwritten by the delayed catalog update. Returns true
-- when the caption changed; a failure is logged and never stops the EXIF correction.
local function writeCaption(catalog, photo, verdict)
    local ok, result = LrTasks.pcall(function()
        local words = captionWords()
        local sentence = Caption.sentence(Bracket.summary(verdict.group, verdict.centre), words)
        local existing = photo:getFormattedMetadata("caption") or ""
        local caption = Caption.merge(existing, sentence, Caption.marker(words))
        if caption == existing then
            log:info("    caption unchanged: " .. sentence)
            return false
        end
        -- With a timeout, a write access not granted in time is not an error: the function is
        -- not run and the status is "aborted".
        local status = catalog:withWriteAccessDo(TITLE, function()
            photo:setRawMetadata("caption", caption)
        end, { timeout = 10 })
        if status ~= "executed" then
            log:info("    caption not written: write access " .. tostring(status))
            return false
        end
        log:info("    caption: " .. sentence)
        return true
    end)
    if not ok then
        log:info("    caption not written: " .. tostring(result))
        return false
    end
    return result
end

local function firstLine(text)
    return ((text or ""):match("[^\r\n]+") or ""):sub(1, 200)
end

-- Handles one DNG. Returns status ("fixed", "already_correct", "skipped", "error"), reason, detail,
-- and whether the caption of the DNG was written.
local function processDng(catalog, exe, fixDate, dng, cache)
    local dngTime = dng.photo:getRawMetadata("dateTimeOriginal")
    -- ExifTool results are matched by file name: one file per name, the DNG itself first.
    local candidates, paths = {}, { dng.path }
    local seenName = { [LrPathUtils.leafName(dng.path):lower()] = true }
    local function consider(list)
        for _, c in ipairs(list) do
            local name = LrPathUtils.leafName(c.path):lower()
            if not seenName[name] and c.time and dngTime
                and math.abs(c.time - dngTime) <= CANDIDATE_WINDOW_SECONDS then
                seenName[name] = true
                candidates[#candidates + 1] = c
                paths[#paths + 1] = c.path
            end
        end
    end
    -- The DNG folder first: when a frame exists twice in the catalog, the neighbour wins.
    consider(folderPhotos(catalog, LrPathUtils.parent(dng.path), cache))
    if dngTime then
        consider(catalogPhotosAround(catalog, dngTime, cache))
    end

    local started = LrDate.currentTime()
    local records, output, readCount = readRecords(exe, paths, cache)
    local dngRecord = records[LrPathUtils.leafName(dng.path):lower()]
    if not dngRecord then
        return "error", "error", firstLine(output)
    end
    local function elapsed()
        local now = LrDate.currentTime()
        local seconds = now - started
        started = now
        return seconds
    end
    local timing = string.format("read %d of %d file(s) %.2fs", readCount, #paths, elapsed())

    local frames, seenFrame = {}, {}
    for _, c in ipairs(candidates) do
        local record = records[LrPathUtils.leafName(c.path):lower()]
        -- Another merge of the same sequence is not a source frame, and a frame present
        -- twice in the catalog (a copy in another folder) counts once.
        local key = record and record.shutter and record.time
            and string.format("%.3f|%.6g", record.time, record.shutter)
        if key and not record.isMergedHdr and not seenFrame[key] then
            seenFrame[key] = true
            -- A copy: the record itself stays in the cache, shared with the next DNGs.
            local frame = {}
            for k, v in pairs(record) do frame[k] = v end
            frame.id = c.photo
            frame.path = c.path
            frame.originalName = originalName(c.photo)
            frames[#frames + 1] = frame
        end
    end

    dngRecord.fileName = LrPathUtils.leafName(dng.path)
    local verdict = Bracket.decide(dngRecord, frames, { fixDate = fixDate })
    log:info(string.format("%s: dngTime=%s, %d candidate(s), %d frame(s), preserved=%s, shutter=%s -> %s %s",
        LrPathUtils.leafName(dng.path), tostring(dngTime), #candidates, #frames,
        tostring(dngRecord.preservedName), tostring(dngRecord.shutter),
        verdict.status, tostring(verdict.reason or "")))
    for _, f in ipairs(frames) do
        log:info(string.format("    frame %s shutter=%s bias=%s time=%s autoBracket=%s original=%s",
            LrPathUtils.leafName(f.path), tostring(f.shutter), tostring(f.bias), tostring(f.time),
            tostring(f.autoBracket), tostring(f.originalName)))
    end
    if verdict.status ~= "fix" then
        log:info("    timing: " .. timing)
    end
    if verdict.reason == "not_merged_hdr" then
        return "ignored" -- an ordinary DNG in the selection is not a problem to report
    end
    local captioned = false
    if verdict.status == "fix" or verdict.status == "already_correct" then
        captioned = writeCaption(catalog, dng.photo, verdict)
        -- Kept apart from the save: waiting for catalog write access would blur its timing.
        timing = timing .. string.format(", caption %.2fs", elapsed())
    end
    if verdict.status ~= "fix" then
        return verdict.status, verdict.reason, nil, captioned
    end
    local centre = verdict.centre

    -- 1. Lightroom saves what it knows into the file.
    local before = modificationDate(dng.path)
    local saved, saveError = LrTasks.pcall(function() dng.photo:saveMetadata() end)
    if not saved then
        return "error", "error", tostring(saveError), captioned
    end
    local confirmed = waitForSave(dng.path, before)
    timing = timing .. string.format(", save %.2fs", elapsed())
    if not confirmed then
        log:info("    timing: " .. timing)
        return "skipped", "save_not_confirmed", nil, captioned
    end

    -- 2. ExifTool copies the centre frame values into the DNG and reads them back, in one run.
    -- The file has changed: what the cache held about it is no longer true.
    cache.records[dng.path] = nil
    local beforeWrite = modificationDate(dng.path)
    local exitCode, writeOutput = ExifTool.run(exe, ExifTool.buildWriteAndCheckArgs(centre.path, dng.path, fixDate))
    timing = timing .. string.format(", write+check %.2fs", elapsed())
    -- With -overwrite_original, a write that fails leaves the file as it was. Exit code 0 means
    -- the write went through even when the check below fails.
    local written = exitCode == 0 or modificationDate(dng.path) ~= beforeWrite
    local failure
    if exitCode ~= 0 then
        failure = firstLine(writeOutput)
    else
        local check = ExifTool.parseTable(writeOutput)[LrPathUtils.leafName(dng.path):lower()]
        if check and check.shutter and check.bias
            and math.abs(Bracket.evDiff(check.shutter, centre.shutter)) < 0.05
            and math.abs(check.bias - centre.bias) < 0.01 then
            cache.records[dng.path] = check
        else
            failure = LOC "$$$/HdrBracketing/Error/NotWritten=the values read back from the file are not the expected ones"
        end
    end
    if failure and not written then
        log:info("    timing: " .. timing)
        return "error", "error", failure, captioned
    end

    -- 3. The catalog takes the values of the file (Lightroom asks for confirmation). Also done
    -- when the check failed: the file has changed, and a catalog left behind it would show the
    -- DNG as "metadata changed on disk".
    local read, readError = LrTasks.pcall(function() dng.photo:readMetadata() end)
    log:info("    timing: " .. timing .. string.format(", readMetadata %.2fs", elapsed()))
    local notReadBack = LOC "$$$/HdrBracketing/Error/NotReadBack=Lightroom could not read its metadata back: use Metadata > Read Metadata from File"
    if failure then
        log:info("    file changed despite the failure, read back: " .. tostring(read))
        return "error", "error", failure .. " ("
            .. LOC "$$$/HdrBracketing/Error/ChangedAnyway=the file was changed anyway" .. ", "
            .. (read and LOC "$$$/HdrBracketing/Error/ReadBack=Lightroom read its metadata back" or notReadBack)
            .. ")", captioned
    end
    if not read then
        return "error", "error", tostring(readError) .. " (" .. notReadBack .. ")", captioned
    end
    return "fixed", nil, nil, captioned
end

local function report(results)
    local counts = { fixed = 0, already_correct = 0, skipped = 0, error = 0, ignored = 0 }
    local details, captioned = {}, 0
    for _, r in ipairs(results) do
        counts[r.status] = (counts[r.status] or 0) + 1
        if r.captioned then captioned = captioned + 1 end
        if r.status == "skipped" or r.status == "error" then
            details[#details + 1] = LrPathUtils.leafName(r.path) .. " : " .. reasonText(r.reason, r.detail)
        end
    end
    local lines = {
        LOC("$$$/HdrBracketing/Report/Fixed=Fixed: ^1", counts.fixed),
        LOC("$$$/HdrBracketing/Report/AlreadyCorrect=Already correct: ^1", counts.already_correct),
        LOC("$$$/HdrBracketing/Report/Skipped=Left untouched: ^1", counts.skipped + counts.error),
    }
    if captioned > 0 then
        table.insert(lines, 3, LOC("$$$/HdrBracketing/Report/Captioned=Captions written: ^1", captioned))
    end
    if counts.ignored > 0 then
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Report/Ignored=Ignored, not HDR merges: ^1", counts.ignored)
    end
    if #details > 0 then
        lines[#lines + 1] = ""
        for _, d in ipairs(details) do lines[#lines + 1] = d end
        lines[#lines + 1] = ""
        lines[#lines + 1] = LOC "$$$/HdrBracketing/Report/SeeLog=The frames examined for each DNG are listed in HdrBracketing.log, in the Lightroom logs folder (LrClassicLogs)."
    end
    LrDialogs.message(TITLE, table.concat(lines, "\n"), (counts.error > 0) and "warning" or "info")
end

LrFunctionContext.postAsyncTaskWithContext("HdrBracketing.FixHdrExif", function(context)
    LrDialogs.attachErrorDialogToFunctionContext(context)

    local catalog = LrApplication.activeCatalog()
    local prefs = LrPrefs.prefsForPlugin()
    local fixDate = prefs.fixDate ~= false

    local dngs, searched = targetDngs(catalog)
    if #dngs == 0 then
        LrDialogs.message(TITLE,
            LOC "$$$/HdrBracketing/Message/NoHdrFound=No DNG in the selection, and no merged HDR (file name ending in -HDR.dng) in the folders shown. Select the DNGs to fix, or show the folder that holds them.",
            "info")
        return
    end

    local exe, tempProblem = ExifTool.locate(prefs.exiftoolPath)
    if not exe then
        LrDialogs.message(TITLE,
            ExifTool.missingMessage(tempProblem),
            "warning")
        return
    end

    if not (hasMethod(dngs[1].photo, "saveMetadata") and hasMethod(dngs[1].photo, "readMetadata")) then
        LrDialogs.message(TITLE,
            LOC "$$$/HdrBracketing/Message/NoMethods=This version of Lightroom does not let a plug-in save or read metadata, so nothing was changed. Without these two steps the correction would create a metadata conflict.",
            "warning")
        return
    end

    -- The user did not point at these files: say what was found before writing to them.
    if searched then
        local go = LrDialogs.confirm(TITLE,
            LOC("$$$/HdrBracketing/Message/FoundHdr=No DNG in the selection: ^1 merged HDR (file name ending in -HDR.dng) found in the folders shown, stacks included. Fix them?", #dngs),
            LOC "$$$/HdrBracketing/Message/FixGo=Fix")
        if go ~= "ok" then
            return
        end
    end

    if not prefs.readHintShown then
        LrDialogs.message(TITLE,
            LOC "$$$/HdrBracketing/Message/ReadHint=Lightroom will ask to confirm reading the metadata from each corrected file. Tick its \"Don't show again\" box to avoid one confirmation per photo.",
            "info")
        prefs.readHintShown = true
    end

    local progress = LrProgressScope { title = TITLE, functionContext = context }
    local results, cache = {}, {}
    for i, dng in ipairs(dngs) do
        if progress:isCanceled() then break end
        progress:setPortionComplete(i - 1, #dngs)
        progress:setCaption(LrPathUtils.leafName(dng.path))
        local status, reason, detail, captioned = processDng(catalog, exe, fixDate, dng, cache)
        results[#results + 1] = { path = dng.path, status = status, reason = reason, detail = detail,
            captioned = captioned }
    end
    progress:done()

    report(results)
end)
