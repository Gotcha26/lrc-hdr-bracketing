--[[
    Bracket.lua - pure logic: which frames form the bracket sequence of a merged HDR DNG,
    which one is its centre frame, and what to do with the DNG.

    No Lightroom import here: this file is exercised by tests/lua/test_hdr_bracket.lua.

    The centre frame is the MEDIAN exposure of the sequence. It is not "the frame at 0 EV":
    a camera exposure compensation shifts the whole sequence.

    frame = { id, time, shutter, aperture, iso, bias, autoBracket,
              originalName, aebValue, aebShotCount }   -- the last three may be nil
    dng   = { isMergedHdr, preservedName, shutter, bias, time, aperture, iso }
]]

local Bracket = {}

local SAME_EXPOSURE_EV = 0.15   -- two shutter speeds closer than this are the same exposure
local SYMMETRY_EV = 0.34        -- tolerance on the symmetry of a sequence around its median
local MAX_GAP_SECONDS = 5       -- pause allowed between two frames, on top of the exposure time
local ANCHOR_WINDOW_SECONDS = 60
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

local function sortedByTime(frames)
    local out = {}
    for i, f in ipairs(frames) do out[i] = f end
    table.sort(out, function(x, y) return x.time < y.time end)
    return out
end

-- Index of the darkest frame Lightroom took the DNG metadata from.
function Bracket.findAnchor(frames, dng)
    if dng.preservedName and dng.preservedName ~= "" then
        local wanted = dng.preservedName:lower()
        for i, f in ipairs(frames) do
            if f.originalName and f.originalName:lower() == wanted then
                return i
            end
        end
    end
    -- No usable name: a single frame with the DNG exposure, shot around the DNG time.
    local found
    for i, f in ipairs(frames) do
        if f.shutter and dng.shutter and f.time and dng.time
            and sameSettings(f, dng)
            and sameExposure(f.shutter, dng.shutter)
            and math.abs(f.time - dng.time) <= ANCHOR_WINDOW_SECONDS then
            if found then
                return nil, "ambiguous"
            end
            found = i
        end
    end
    if found then
        return found
    end
    return nil, "no_sources"
end

-- Median frame of a window, by shutter speed.
local function medianOf(frames, first, last)
    local sorted = {}
    for i = first, last do sorted[#sorted + 1] = frames[i] end
    table.sort(sorted, function(x, y) return x.shutter < y.shutter end)
    return sorted[(#sorted + 1) / 2], sorted
end

local function validWindow(frames, first, last, anchorIndex)
    local anchor = frames[anchorIndex]
    local increasing, decreasing = true, true
    for i = first, last do
        local f = frames[i]
        if not (f.autoBracket and f.shutter and f.time and sameSettings(f, anchor)) then
            return false
        end
        if f.shutter < anchor.shutter and not sameExposure(f.shutter, anchor.shutter) then
            return false -- the anchor must be the darkest frame
        end
        if i > first then
            local prev = frames[i - 1]
            if f.time - prev.time > prev.shutter + MAX_GAP_SECONDS then
                return false
            end
            if f.shutter <= prev.shutter then increasing = false end
            if f.shutter >= prev.shutter then decreasing = false end
        end
        for j = first, i - 1 do
            if sameExposure(f.shutter, frames[j].shutter) then
                return false -- an exposure appears twice: two sequences overlap
            end
        end
    end

    local median, sorted = medianOf(frames, first, last)
    local n = #sorted
    for k = 1, (n - 1) / 2 do
        local low = Bracket.evDiff(sorted[k].shutter, median.shutter)
        local high = Bracket.evDiff(sorted[n + 1 - k].shutter, median.shutter)
        if math.abs(low + high) > SYMMETRY_EV then
            return false
        end
    end

    -- Known shooting orders: -,0,+ / +,0,- / centre frame first.
    return increasing or decreasing or frames[first] == median
end

-- frames must be sorted by time. Returns the frames of the sequence, in shooting order.
function Bracket.findGroup(frames, anchorIndex)
    local n = #frames
    for size = math.min(MAX_FRAMES, n), MIN_FRAMES, -1 do
        if size % 2 == 1 then
            local found
            for first = math.max(1, anchorIndex - size + 1), math.min(anchorIndex, n - size + 1) do
                if validWindow(frames, first, first + size - 1, anchorIndex) then
                    if found then
                        return nil, "ambiguous"
                    end
                    found = first
                end
            end
            if found then
                local group = {}
                for i = found, found + size - 1 do group[#group + 1] = frames[i] end
                return group
            end
        end
    end
    return nil, "no_sources"
end

function Bracket.centre(group)
    return (medianOf(group, 1, #group))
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
    local anchorIndex, anchorReason = Bracket.findAnchor(sorted, dng)
    if not anchorIndex then
        return skipped(anchorReason)
    end

    local group, groupReason = Bracket.findGroup(sorted, anchorIndex)
    if not group then
        return skipped(groupReason)
    end

    for _, f in ipairs(group) do
        if f.aebShotCount and f.aebShotCount ~= #group then
            return skipped("shot_count_mismatch")
        end
    end

    local centre = Bracket.centre(group)
    if centre.aebValue and math.abs(centre.aebValue) > 0.01 then
        return skipped("aeb_mismatch")
    end

    local anchor = sorted[anchorIndex]
    local shutterIsCentre = dng.shutter and math.abs(Bracket.evDiff(dng.shutter, centre.shutter)) < 0.05
    local biasIsCentre = dng.bias and centre.bias and math.abs(dng.bias - centre.bias) < 0.01
    local dateIsCentre = dng.time and math.abs(dng.time - centre.time) < 0.011

    if shutterIsCentre and biasIsCentre and (dateIsCentre or not opts.fixDate) then
        return { status = "already_correct", centre = centre }
    end

    if not shutterIsCentre and not (dng.shutter and sameExposure(dng.shutter, anchor.shutter)) then
        return skipped("darkest_mismatch")
    end

    return { status = "fix", centre = centre }
end

return Bracket
