--[[
    Bracket.lua - pure logic: which frames form the bracket sequence of a merged HDR DNG,
    which one is its centre frame, and what to do with the DNG.

    No Lightroom import here: this file is exercised by tests/lua/test_hdr_bracket.lua.

    The centre frame is the MEDIAN exposure of the sequence. It is not "the frame at 0 EV":
    a camera exposure compensation shifts the whole sequence.

    Guiding rule: a wrong centre frame is worse than no correction. Whenever the sequence
    cannot be delimited with certainty, the verdict is "skipped".

    frame = { id, time, shutter, aperture, iso, bias, autoBracket,
              originalName, aebValue, aebShotCount }   -- the last three may be nil
    dng   = { isMergedHdr, preservedName, fileName, shutter, bias, time, aperture, iso }
    frame.path, when given, is the file of the frame as it is named today
]]

local Bracket = {}

local SAME_EXPOSURE_EV = 0.15   -- two shutter speeds closer than this are the same exposure
local SYMMETRY_EV = 0.34        -- tolerance on the symmetry of a sequence around its median
local MAX_GAP_SECONDS = 5       -- pause allowed between two frames, on top of the exposure
local ANCHOR_WINDOW_SECONDS = 60
local SERIES_PAUSE_SECONDS = 60 -- report only: frames left over closer than this are one series
local CAPPED_SECONDS = 29.9     -- longest shutter speed outside Bulb mode
local MIN_FRAMES, MAX_FRAMES = 3, 15

function Bracket.evDiff(a, b)
    return math.log(a / b) / math.log(2)
end

local function sameExposure(a, b)
    return math.abs(Bracket.evDiff(a, b)) < SAME_EXPOSURE_EV
end

local function sameSettings(a, b)
    if not (a.aperture and b.aperture and a.iso and b.iso) then
        return false
    end
    return math.abs(a.aperture - b.aperture) <= 0.01 * b.aperture and a.iso == b.iso
end

-- By capture time. Frames of the same time (no sub-seconds) keep the order of their file
-- names, which a camera numbers in shooting order, then their input order: table.sort is not
-- stable, and the shooting order decides what a sequence is.
local function sortedByTime(frames)
    local out, rank = {}, {}
    for i, f in ipairs(frames) do out[i], rank[f] = f, i end
    table.sort(out, function(x, y)
        if x.time ~= y.time then return x.time < y.time end
        local px, py = x.path or x.originalName, y.path or y.originalName
        if px and py and px ~= py then return px < py end
        return rank[x] < rank[y]
    end)
    return out
end

-- File name without its extension, lower case: a frame converted to DNG at import keeps the
-- name of its raw file, not its extension.
local function baseName(name)
    return (name:lower():gsub("%.[^.]*$", ""))
end

-- The sequence around an exposure anchor: as its darkest frame, else as its centre frame (an
-- already corrected DNG carries the centre exposure). Returns the frames, or nil, reason.
local function groupByExposure(frames, index)
    local group, reason = Bracket.findGroup(frames, index, "darkest")
    if group then return group end
    local centred = Bracket.findGroup(frames, index, "centre")
    return centred, not centred and reason or nil
end

-- "<name>-HDR.dng" comes from the sequence holding the file "<name>": any frame of it, so the
-- name tells the sequence, never the place of the frame in it. nil when no frame has that name
-- (renamed since the merge).
local function hintedFrame(frames, dng)
    local name = dng.fileName and dng.fileName:lower()
    local wanted = name and (name:match("^(.*)%-hdr%.dng$") or name:match("^(.*)%-hdr%-%d+%.dng$"))
    if not wanted then return nil end
    for _, f in ipairs(frames) do
        if f.path and baseName(f.path:match("[^/\\]*$")) == wanted then
            return f
        end
    end
    return nil
end

local function contains(group, frame)
    for _, f in ipairs(group) do
        if f == frame then return true end
    end
    return false
end

-- Among the frames carrying the DNG exposure, keeps the one whose sequence holds the hinted
-- frame. A sequence that does not hold it is refused, even when it is the only one.
local function anchorByHint(frames, candidates, hint)
    local found, failure
    for _, i in ipairs(candidates) do
        local group, reason = groupByExposure(frames, i)
        if not group then
            failure = failure or reason
        elseif contains(group, hint) then
            if found then
                return nil, "ambiguous"
            end
            found = i
        end
    end
    if found then
        return found, nil, false
    end
    return nil, failure or "darkest_mismatch"
end

-- Index of the frame the DNG points at. Returns index, nil, byName - or nil, reason.
-- By name, the frame is the darkest one (Lightroom keeps its original file name).
-- Without a usable name, it is the single frame carrying the DNG exposure: the darkest
-- one for an untouched DNG, the centre one for a DNG that was already corrected. The name of
-- a merged HDR is not usable: Lightroom sometimes keeps the DNG's own name there.
-- When the frames do carry names and none is the one the DNG keeps, its sources are not
-- among them: falling back on the exposure would pick an identical neighbouring sequence.
function Bracket.findAnchor(frames, dng)
    if dng.preservedName and dng.preservedName ~= ""
        and not Bracket.isMergedHdrName(dng.preservedName) then
        local wanted, named = baseName(dng.preservedName), false
        for i, f in ipairs(frames) do
            if f.originalName and f.originalName ~= "" then
                named = true
                if baseName(f.originalName) == wanted then
                    return i, nil, true
                end
            end
        end
        if named then
            return nil, "no_sources"
        end
    end
    local candidates = {}
    for i, f in ipairs(frames) do
        if f.shutter and dng.shutter and f.time and dng.time
            and sameSettings(f, dng)
            and sameExposure(f.shutter, dng.shutter)
            and math.abs(f.time - dng.time) <= ANCHOR_WINDOW_SECONDS then
            candidates[#candidates + 1] = i
        end
    end
    if #candidates == 0 then
        return nil, "no_sources"
    end
    local hint = hintedFrame(frames, dng)
    if hint then
        return anchorByHint(frames, candidates, hint)
    end
    if #candidates > 1 then
        return nil, "ambiguous"
    end
    return candidates[1], nil, false
end

local function usable(f, reference)
    return f.autoBracket and f.shutter and f.time and sameSettings(f, reference)
end

-- Can `later` directly follow `earlier` in one burst? The pause covers the exposure itself,
-- an in-camera long exposure noise reduction of the same length, and some slack.
local function follows(earlier, later)
    return later.time - earlier.time <= 2 * earlier.shutter + MAX_GAP_SECONDS
end

-- Median frame of a window, by shutter speed.
local function medianOf(frames, first, last)
    local sorted = {}
    for i = first, last do sorted[#sorted + 1] = frames[i] end
    table.sort(sorted, function(x, y) return x.shutter < y.shutter end)
    -- Lower median: a left over series stacked anyway may hold an even number of frames.
    return sorted[math.floor((#sorted + 1) / 2)], sorted
end

local function monotony(frames, first, last)
    local increasing, decreasing = true, true
    for i = first + 1, last do
        if frames[i].shutter <= frames[i - 1].shutter then increasing = false end
        if frames[i].shutter >= frames[i - 1].shutter then decreasing = false end
    end
    return increasing, decreasing
end

local function strictlyMonotonic(frames, first, last)
    local increasing, decreasing = monotony(frames, first, last)
    return increasing or decreasing
end

-- Does the window follow the shooting order the camera records ("0-+", "-0+" or "+0-")?
-- Without it (other makes, or frames that disagree), any of the three orders is accepted.
-- With it, a window cannot start in the middle of a sequence and end in the next one.
local function inCameraOrder(frames, first, last, median)
    local order = frames[first].aebSequence
    if not order then
        return strictlyMonotonic(frames, first, last)
            or (frames[first] == median and strictlyMonotonic(frames, first + 1, last))
    end
    for i = first + 1, last do
        if frames[i].aebSequence ~= order then return false end
    end
    if order == "0-+" then
        return frames[first] == median and (monotony(frames, first + 1, last))
    end
    local increasing, decreasing = monotony(frames, first, last)
    if order == "-0+" then return increasing end
    if order == "+0-" then return decreasing end
    return false
end

-- role: "darkest" (frames[index] must be the darkest of the window)
--    or "centre"  (frames[index] must be its median).
local function validWindow(frames, first, last, index, role, allowCapped)
    local reference = frames[index]
    for i = first, last do
        local f = frames[i]
        if not usable(f, reference) then
            return false
        end
        if i > first and not follows(frames[i - 1], f) then
            return false
        end
        for j = first, i - 1 do
            if sameExposure(f.shutter, frames[j].shutter) then
                return false -- an exposure appears twice: two sequences overlap
            end
        end
    end

    local median, sorted = medianOf(frames, first, last)
    if role == "darkest" and sorted[1] ~= reference then
        return false
    end
    if role == "centre" and median ~= reference then
        return false
    end

    local n = #sorted
    for k = 1, (n - 1) / 2 do
        local low = Bracket.evDiff(sorted[k].shutter, median.shutter)
        local high = Bracket.evDiff(sorted[n + 1 - k].shutter, median.shutter)
        local capped = allowCapped and sorted[n + 1 - k].shutter >= CAPPED_SECONDS and high < -low
        if math.abs(low + high) > SYMMETRY_EV and not capped then
            return false
        end
    end

    -- Known shooting orders: -,0,+ / +,0,- / centre frame first, then the rest in order.
    return inCameraOrder(frames, first, last, median)
end

-- A window is bounded when no frame of the same burst sits right before or after it.
local function bounded(frames, first, last)
    local reference = frames[first]
    local before, after = frames[first - 1], frames[last + 1]
    if before and usable(before, reference) and follows(before, frames[first]) then
        return false
    end
    if after and usable(after, reference) and follows(frames[last], after) then
        return false
    end
    return true
end

local function uniqueWindow(frames, index, size, role, mustBeBounded, allowCapped)
    local n, found = #frames, nil
    for first = math.max(1, index - size + 1), math.min(index, n - size + 1) do
        local last = first + size - 1
        if validWindow(frames, first, last, index, role, allowCapped)
            and (not mustBeBounded or bounded(frames, first, last)) then
            if found then
                return nil, "ambiguous"
            end
            found = first
        end
    end
    return found
end

-- frames must be sorted by time. Returns the frames of the sequence, in shooting order.
-- role says what frames[index] is in the sequence: "darkest" (default) or "centre".
function Bracket.findGroup(frames, index, role)
    role = role or "darkest"
    local sizes, mustBeBounded, failure = {}, true, "no_sources"
    local shotCount = frames[index].aebShotCount

    if shotCount and shotCount % 2 == 1 and shotCount >= MIN_FRAMES and shotCount <= MAX_FRAMES then
        -- The camera says how many frames a sequence has: no smaller sequence is acceptable,
        -- and neighbouring sequences are told apart by the shooting order.
        sizes, mustBeBounded, failure = { shotCount }, false, "shot_count_mismatch"
    else
        -- Without it, only a sequence standing alone in its burst is trusted: a longer burst
        -- may be a sequence with a deleted frame, or two sequences shot back to back.
        for size = math.min(MAX_FRAMES, #frames), MIN_FRAMES, -1 do
            if size % 2 == 1 then sizes[#sizes + 1] = size end
        end
    end

    for _, size in ipairs(sizes) do
        local first, reason = uniqueWindow(frames, index, size, role, mustBeBounded)
        -- The camera gives the sequence length: its +EV frames may have stopped at 30 s.
        if not (first or reason or mustBeBounded) then
            first, reason = uniqueWindow(frames, index, size, role, false, true)
        end
        if reason then
            return nil, reason
        end
        if first then
            local group = {}
            for i = first, first + size - 1 do group[#group + 1] = frames[i] end
            return group
        end
    end
    return nil, failure
end

function Bracket.centre(group)
    return (medianOf(group, 1, #group))
end

-- What the caption says about a sequence: { count, amplitude, asymmetric, duration }.
-- amplitude: the larger of the dark and bright spreads from the centre frame, in EV - the
-- range the photographer asked for, even when the camera capped one side (30 s limit).
-- asymmetric: the two sides differ by more than the symmetry tolerance. duration: seconds
-- from the first frame to the end of the last one, a minimum (in-camera processing after
-- the last frame is not recorded). amplitude or duration is nil when a value is missing.
function Bracket.summary(group, centre)
    local summary = { count = #group, asymmetric = false }
    local dark, bright, measured, timed = 0, 0, centre.shutter ~= nil, true
    for _, f in ipairs(group) do
        if measured and f.shutter then
            local ev = Bracket.evDiff(f.shutter, centre.shutter)
            dark, bright = math.min(dark, ev), math.max(bright, ev)
        else
            measured = false
        end
        if not f.time then timed = false end
    end
    if measured then
        summary.amplitude = math.max(-dark, bright)
        summary.asymmetric = math.abs(-dark - bright) > SYMMETRY_EV
    end
    if timed and #group > 0 then
        local sorted = sortedByTime(group)
        local last = sorted[#sorted]
        if last.shutter then
            summary.duration = last.time - sorted[1].time + last.shutter
        end
    end
    return summary
end

-- A left over series the user may stack anyway: on top, the frame the camera gives as centred
-- (AEB value 0), else the median exposure.
function Bracket.forcedSequence(frames)
    for _, f in ipairs(frames) do
        if f.aebValue and math.abs(f.aebValue) <= 0.01 then
            return { frames = frames, centre = f }
        end
    end
    return { frames = frames, centre = Bracket.centre(frames) }
end

local function knownShotCount(frame)
    local n = frame.aebShotCount
    return n and n % 2 == 1 and n >= MIN_FRAMES and n <= MAX_FRAMES and n or nil
end

-- A window is a trustworthy sequence when its frames agree with what the camera recorded.
local function agreesWithCamera(frames, first, last)
    for i = first, last do
        local count = frames[i].aebShotCount
        if count and count ~= last - first + 1 then
            return false
        end
    end
    local centre = medianOf(frames, first, last)
    return not (centre.aebValue and math.abs(centre.aebValue) > 0.01)
end

-- Why a series of left over frames (shooting order) is not a sequence: the first cause found,
-- from the most basic one. Only explains, never decides what gets stacked.
local function diagnose(series)
    local n, first = #series, series[1]
    local expected
    for _, f in ipairs(series) do expected = expected or knownShotCount(f) end

    for i = 2, n do
        if not sameSettings(series[i], first) then return { reason = "settings" } end
    end
    for i = 2, n do
        if not follows(series[i - 1], series[i]) then return { reason = "gap" } end
    end
    if expected and n ~= expected then
        return { reason = "count", expected = expected }
    end
    for i = 2, n do
        for j = 1, i - 1 do
            if sameExposure(series[i].shutter, series[j].shutter) then return { reason = "repeated" } end
        end
    end
    if n % 2 == 0 or n < MIN_FRAMES or n > MAX_FRAMES then
        return { reason = "count" }
    end

    local centre, sorted = medianOf(series, 1, n)
    if centre.aebValue and math.abs(centre.aebValue) > 0.01 then
        return { reason = "aeb" }
    end
    for k = 1, (n - 1) / 2 do
        local low = Bracket.evDiff(sorted[k].shutter, centre.shutter)
        local high = Bracket.evDiff(sorted[n + 1 - k].shutter, centre.shutter)
        if math.abs(low + high) > SYMMETRY_EV then
            if sorted[n + 1 - k].shutter >= CAPPED_SECONDS and high < -low then
                return { reason = "capped", ev = -low, needed = centre.shutter * 2 ^ -low }
            end
            return { reason = "asymmetric" }
        end
    end
    if not (strictlyMonotonic(series, 1, n)
        or (first == centre and strictlyMonotonic(series, 2, n))) then
        return { reason = "order" }
    end
    return { reason = "uncertain" }
end

-- Groups the left over frames into series and says why each one was left: frames next to each
-- other in the folder and shot less than SERIES_PAUSE_SECONDS apart belong to one series.
local function explain(sorted, isLeft)
    local result, series = {}, {}
    local function close()
        if #series > 0 then
            local entry = diagnose(series)
            entry.frames = series
            result[#result + 1] = entry
            series = {}
        end
    end
    for _, f in ipairs(sorted) do
        if isLeft[f] then
            local previous = series[#series]
            if previous and f.time - previous.time > 2 * previous.shutter + SERIES_PAUSE_SECONDS then
                close()
            end
            series[#series + 1] = f
        elseif f.autoBracket then
            close()
        end
    end
    close()
    return result
end

-- Cuts a set of frames (a whole folder, in any order) into bracket sequences.
-- Returns sequences, leftOver, leftFrames, leftSeries: each sequence is { frames = <shooting
-- order>, centre = frame }, leftOver counts the auto-bracket frames that could not be put in a
-- trustworthy sequence, leftFrames lists them, in shooting order, and leftSeries groups them as
-- { frames, reason, expected, ev, needed } (the last three depend on the reason).
-- Frames that are not auto-bracket shots are simply ignored.
function Bracket.findSequences(frames)
    local sorted = sortedByTime(frames)
    local sequences, leftFrames = {}, {}
    local n, i = #sorted, 1

    local function leave(first, last)
        for k = first, last do leftFrames[#leftFrames + 1] = sorted[k] end
    end

    local function keep(first, last)
        local group = {}
        for k = first, last do group[#group + 1] = sorted[k] end
        sequences[#sequences + 1] = { frames = group, centre = Bracket.centre(group) }
    end

    while i <= n do
        local f = sorted[i]
        if not (f.autoBracket and f.shutter and f.time) then
            i = i + 1
        else
            local size = knownShotCount(f)
            if size then
                -- The camera gives the sequence length: take exactly that many frames from here.
                local last = i + size - 1
                if last <= n and validWindow(sorted, i, last, i, nil) and agreesWithCamera(sorted, i, last) then
                    keep(i, last)
                    i = last + 1
                else
                    leave(i, i)
                    i = i + 1
                end
            else
                -- Without it, only a whole burst that is one valid sequence is trusted.
                local last = i
                while last < n and usable(sorted[last + 1], f) and follows(sorted[last], sorted[last + 1]) do
                    last = last + 1
                end
                local count = last - i + 1
                if count % 2 == 1 and count >= MIN_FRAMES and count <= MAX_FRAMES
                    and validWindow(sorted, i, last, i, nil) and agreesWithCamera(sorted, i, last) then
                    keep(i, last)
                else
                    leave(i, last)
                end
                i = last + 1
            end
        end
    end
    local isLeft = {}
    for _, f in ipairs(leftFrames) do isLeft[f] = true end
    return sequences, #leftFrames, leftFrames, explain(sorted, isLeft)
end

-- Gives each merged HDR DNG to the sequence it was made from: sequence.merged lists them.
-- By the original file name the DNG kept when a frame carries it; otherwise by capture time,
-- only when a single sequence fits. Returns the number of DNGs that found no sequence, and them.
function Bracket.attachMerged(sequences, dngs)
    for _, s in ipairs(sequences) do s.merged = {} end
    local orphans, orphanList = 0, {}
    for _, dng in ipairs(dngs) do
        local target
        if dng.preservedName and dng.preservedName ~= "" then
            local wanted = baseName(dng.preservedName)
            for _, s in ipairs(sequences) do
                for _, f in ipairs(s.frames) do
                    if f.originalName and baseName(f.originalName) == wanted then
                        target = s
                        break
                    end
                end
                if target then break end
            end
        end
        if not target and dng.time then
            -- Lightroom dates the DNG within the burst (its last second, or the centre frame
            -- once corrected).
            local fits = 0
            for _, s in ipairs(sequences) do
                local first, last = s.frames[1], s.frames[#s.frames]
                if sameSettings(dng, first) and dng.time >= first.time - 0.5 and dng.time <= last.time + 1.5 then
                    fits = fits + 1
                    target = s
                end
            end
            if fits ~= 1 then target = nil end
        end
        if target then
            target.merged[#target.merged + 1] = dng
        else
            orphans = orphans + 1
            orphanList[#orphanList + 1] = dng
        end
    end
    return orphans, orphanList
end

-- Whether a file name is the one Lightroom gives to a merged HDR: "<name>-HDR.dng", or
-- "<name>-HDR-2.dng" when the same photo was merged again. Case is ignored.
-- Only used to find the DNGs to fix when nothing is selected: the EXIF (IsMergedHDR) has
-- the last word, the name only spares ExifTool the reading of every other DNG.
function Bracket.isMergedHdrName(name)
    local lower = tostring(name or ""):lower()
    return lower:match("%-hdr%.dng$") ~= nil or lower:match("%-hdr%-%d+%.dng$") ~= nil
end

local function skipped(reason)
    return { status = "skipped", reason = reason }
end

-- What to do with one DNG. opts = { fixDate = boolean }
function Bracket.decide(dng, frames, opts)
    opts = opts or {}
    if not dng.isMergedHdr then
        return skipped("not_merged_hdr")
    end

    local sorted = sortedByTime(frames)
    local index, anchorReason, byName = Bracket.findAnchor(sorted, dng)
    if not index then
        return skipped(anchorReason)
    end

    local group, groupReason = Bracket.findGroup(sorted, index, "darkest")
    if not group and not byName then
        -- Found by exposure only: an already corrected DNG carries its centre frame exposure.
        group = Bracket.findGroup(sorted, index, "centre")
    end
    if not group then
        return skipped(groupReason)
    end

    for _, f in ipairs(group) do
        if f.aebShotCount and f.aebShotCount ~= #group then
            return skipped("shot_count_mismatch")
        end
    end

    local centre, byExposure = medianOf(group, 1, #group)
    local darkest = byExposure[1]
    if centre.aebValue and math.abs(centre.aebValue) > 0.01 then
        return skipped("aeb_mismatch")
    end
    if type(centre.bias) ~= "number" then
        return skipped("no_sources") -- nothing reliable to copy the compensation from
    end

    local shutterIsCentre = dng.shutter and math.abs(Bracket.evDiff(dng.shutter, centre.shutter)) < 0.05
    local biasIsCentre = dng.bias and math.abs(dng.bias - centre.bias) < 0.01
    local dateIsCentre = dng.time and math.abs(dng.time - centre.time) < 0.011

    if shutterIsCentre and biasIsCentre and (dateIsCentre or not opts.fixDate) then
        return { status = "already_correct", centre = centre, group = group }
    end

    if not shutterIsCentre and not (dng.shutter and sameExposure(dng.shutter, darkest.shutter)) then
        return skipped("darkest_mismatch")
    end

    return { status = "fix", centre = centre, group = group }
end

return Bracket
