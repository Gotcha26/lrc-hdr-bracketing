--[[
    Tests for the bracket grouping logic of the HDR Bracketing plugin (issue #30).
    Run from the repository root:
        luajit tests/lua/test_hdr_bracket.lua
    Bracket.lua is pure Lua: no Lightroom stub is needed.
    The sequences below are real measurements (Canon EOS-1D X, 7 frames).
]]

local Bracket = dofile("hdrBracketing.lrplugin/Bracket.lua")

local failures, total = 0, 0
local function check(name, got, expected)
    total = total + 1
    if got ~= expected then
        failures = failures + 1
        print(string.format("FAIL %s: expected %s, got %s", name, tostring(expected), tostring(got)))
    end
end

-- Sequence builders -------------------------------------------------------

local function sequence(spec)
    local frames = {}
    for i = 1, #spec.times do
        frames[i] = {
            id = i,
            time = spec.times[i],
            shutter = spec.shutters[i],
            aperture = spec.aperture,
            iso = spec.iso,
            bias = spec.biases[i],
            autoBracket = true,
            originalName = string.format("783_%04d.CR2", spec.firstNumber + i - 1),
            aebValue = (spec.aebValues or spec.biases)[i],
            aebShotCount = 7,
        }
    end
    local dng = {
        isMergedHdr = true,
        preservedName = spec.dng.preservedName,
        shutter = spec.dng.shutter,
        bias = spec.dng.bias,
        time = spec.dng.time,
        aperture = spec.aperture,
        iso = spec.iso,
    }
    return { frames = frames, dng = dng }
end

local function reversed(list)
    local out = {}
    for i = #list, 1, -1 do
        out[#out + 1] = list[i]
    end
    return out
end

local B_SHUTTERS = { 0.005, 0.008, 0.0125, 0.02, 0.03333333333, 0.05, 0.07692307692 }
local B_BIASES = { -2, -1.3333, -0.6667, 0, 0.6667, 1.3333, 2 }

-- 0,-,+ : centre frame first
local A = sequence({
    aperture = 4.5, iso = 200, firstNumber = 8240,
    times = { 37.84, 38.09, 38.43, 38.77, 39.12, 39.46, 39.81 },
    shutters = { 0.0015625, 0.0002, 0.0004, 0.0008, 0.003125, 0.00625, 0.0125 },
    biases = { 0, -3, -2, -1, 1, 2, 3 },
    dng = { preservedName = "783_8241.CR2", shutter = 0.0002, bias = -3, time = 39.121 },
})
-- -,0,+ : centre frame in the middle, darkest first
local B = sequence({
    aperture = 8, iso = 2000, firstNumber = 8310,
    times = { 55.09, 55.19, 55.29, 55.40, 55.51, 55.64, 55.78 },
    shutters = B_SHUTTERS, biases = B_BIASES,
    dng = { preservedName = "783_8310.CR2", shutter = 0.005, bias = -2, time = 55.091 },
})
-- +,0,- : centre frame in the middle, darkest last
local C = sequence({
    aperture = 8, iso = 2000, firstNumber = 8317,
    times = { 19.11, 19.28, 19.42, 19.55, 19.66, 19.77, 19.87 },
    shutters = reversed(B_SHUTTERS), biases = reversed(B_BIASES),
    dng = { preservedName = "783_8323.CR2", shutter = 0.005, bias = -2, time = 19.871 },
})
-- 0,-,+ with a +1 camera compensation: the centre frame is not at 0 EV
local D = sequence({
    aperture = 8, iso = 8000, firstNumber = 8334,
    times = { 16.28, 16.39, 16.50, 16.60, 16.71, 16.84, 16.98 },
    shutters = { 0.02, 0.005, 0.008, 0.0125, 0.03333333333, 0.05, 0.07692307692 },
    biases = { 1, -1, -0.3333, 0.3333, 1.6667, 2.3333, 3 },
    aebValues = { 0, -2, -1.3333, -0.6667, 0.6667, 1.3333, 2 },
    dng = { preservedName = "783_8335.CR2", shutter = 0.005, bias = -1, time = 16.391 },
})

-- Helpers: every helper copies the sequence before changing it --------------

local function copy(seq)
    local frames = {}
    for i, f in ipairs(seq.frames) do
        local c = {}
        for k, v in pairs(f) do c[k] = v end
        frames[i] = c
    end
    local dng = {}
    for k, v in pairs(seq.dng) do dng[k] = v end
    return { frames = frames, dng = dng }
end

local function withDng(seq, fields)
    local s = copy(seq)
    for k, v in pairs(fields) do s.dng[k] = v end
    return s
end

local function withFrame(seq, index, fields)
    local s = copy(seq)
    for k, v in pairs(fields) do s.frames[index][k] = v end
    return s
end

local function without(seq, index)
    local s = copy(seq)
    table.remove(s.frames, index)
    return s
end

local function shifted(seq, dt, prefix)
    local s = copy(seq)
    for _, f in ipairs(s.frames) do
        f.time = f.time + dt
        f.originalName = f.originalName:gsub("^783_", prefix)
    end
    s.dng.time = s.dng.time + dt
    s.dng.preservedName = s.dng.preservedName:gsub("^783_", prefix)
    return s
end

-- All frames of both sequences, DNG of the first one.
local function concatDng(x, y)
    local s = copy(x)
    for _, f in ipairs(copy(y).frames) do
        s.frames[#s.frames + 1] = f
    end
    return s
end
local concat = concatDng

local function shuffled(seq)
    local s = copy(seq)
    local order = { 4, 7, 1, 6, 2, 5, 3 }
    local frames = {}
    for i, from in ipairs(order) do frames[i] = s.frames[from] end
    s.frames = frames
    return s
end

local function stripCanon(seq)
    local s = copy(seq)
    for _, f in ipairs(s.frames) do
        f.aebValue = nil
        f.aebShotCount = nil
    end
    return s
end

local function stripNames(seq)
    local s = copy(seq)
    for _, f in ipairs(s.frames) do f.originalName = nil end
    return s
end

local function decide(seq, opts)
    return Bracket.decide(seq.dng, seq.frames, opts or { fixDate = true })
end

local function centreField(verdict, field)
    return verdict.centre and verdict.centre[field] or ("no centre: " .. tostring(verdict.reason))
end

-- Tests -------------------------------------------------------------------

-- centre is the median exposure, whatever the order or the camera compensation
check("A centre", centreField(decide(A), "originalName"), "783_8240.CR2")
check("B centre", centreField(decide(B), "originalName"), "783_8313.CR2")
check("C centre", centreField(decide(C), "originalName"), "783_8320.CR2")
check("D centre", centreField(decide(D), "originalName"), "783_8334.CR2")
check("D centre bias is the camera compensation, not 0", centreField(decide(D), "bias"), 1)
check("A status", decide(A).status, "fix")

-- anchor is found by the preserved file name
check("A anchor", (Bracket.findAnchor(A.frames, A.dng)), 2)
check("C anchor", (Bracket.findAnchor(C.frames, C.dng)), 7)

-- frames given unsorted still work
check("unsorted", centreField(decide(shuffled(B)), "originalName"), "783_8313.CR2")

-- already_correct: DNG carries the centre values
check("already_correct",
    decide(withDng(A, { shutter = 0.0015625, bias = 0, time = 37.84 })).status, "already_correct")
-- date ignored when fixDate is false
check("already_correct without date",
    decide(withDng(A, { shutter = 0.0015625, bias = 0 }), { fixDate = false }).status, "already_correct")
check("date still wrong",
    decide(withDng(A, { shutter = 0.0015625, bias = 0 }), { fixDate = true }).status, "fix")

-- skipped verdicts
check("not_merged_hdr", decide(withDng(A, { isMergedHdr = false })).reason, "not_merged_hdr")
check("no_sources", Bracket.decide(A.dng, {}, { fixDate = true }).reason, "no_sources")
check("missing_frame", decide(without(A, 5)).reason, "shot_count_mismatch")
check("aeb_mismatch", decide(withFrame(A, 1, { aebValue = 1 })).reason, "aeb_mismatch")
check("darkest_mismatch", decide(withDng(A, { shutter = 0.0004 })).reason, "darkest_mismatch")
check("not auto bracket", decide(withFrame(A, 4, { autoBracket = false })).status, "skipped")

-- back_to_back: sequence A, then the same sequence again 3 s later with other names
check("back_to_back first",
    centreField(decide(concat(A, shifted(A, 3.0, "784_"))), "originalName"), "783_8240.CR2")
check("back_to_back second",
    centreField(decide(concatDng(shifted(A, 3.0, "784_"), A)), "originalName"), "784_8240.CR2")

-- without Canon fields the generic rules are enough
check("no canon fields", centreField(decide(stripCanon(B)), "originalName"), "783_8313.CR2")
-- fallback anchor when original names are unavailable
check("no names", centreField(decide(stripNames(A)), "time"), 37.84)

-- Findings of the branch review ---------------------------------------------

-- A deleted frame must never be "fixed" from a smaller sub-sequence, Canon fields or not.
check("deleted frame, no canon fields (-,0,+)", decide(stripCanon(without(B, 5))).status, "skipped")
check("deleted frame, no canon fields (+,0,-)", decide(stripCanon(without(C, 3))).status, "skipped")
check("deleted frame, no canon fields (0,-,+)", decide(stripCanon(without(A, 5))).status, "skipped")

-- Long exposures with in-camera noise reduction: the pause after a frame is as long as the frame.
local longExposure = stripCanon(sequence({
    aperture = 11, iso = 100, firstNumber = 9000,
    times = { 0, 2, 5, 10, 19, 36, 69 },
    shutters = { 0.5, 1, 2, 4, 8, 16, 32 },
    biases = { -3, -2, -1, 0, 1, 2, 3 },
    dng = { preservedName = "783_9000.CR2", shutter = 0.5, bias = -3, time = 69 },
}))
check("long exposure with noise reduction", centreField(decide(longExposure), "shutter"), 4)

-- Two identical sequences shot back to back, for the two "centre in the middle" orders.
check("back_to_back -,0,+ first",
    centreField(decide(concat(B, shifted(B, 3.0, "784_"))), "originalName"), "783_8313.CR2")
check("back_to_back -,0,+ second",
    centreField(decide(concatDng(shifted(B, 3.0, "784_"), B)), "originalName"), "784_8313.CR2")
check("back_to_back +,0,- first",
    centreField(decide(concat(C, shifted(C, 3.0, "784_"))), "originalName"), "783_8320.CR2")
check("back_to_back +,0,- second",
    centreField(decide(concatDng(shifted(C, 3.0, "784_"), C)), "originalName"), "784_8320.CR2")

-- Without the camera frame count, back-to-back sequences cannot be told apart: leave untouched.
check("back_to_back without canon fields",
    decide(stripCanon(concat(B, shifted(B, 3.0, "784_")))).status, "skipped")

-- Running again on a corrected DNG, when original names are unavailable.
local correctedB = { shutter = 0.02, bias = 0, time = 55.40 }
check("rerun without names", decide(stripNames(withDng(B, correctedB))).status, "already_correct")
check("rerun without names nor canon fields",
    decide(stripCanon(stripNames(withDng(B, correctedB)))).status, "already_correct")
check("rerun without names, date still wrong",
    centreField(decide(stripNames(withDng(B, { shutter = 0.02, bias = 0 }))), "time"), 55.40)

-- A centre frame without exposure compensation must not be compared blindly.
check("centre without bias", decide(withFrame(stripCanon(B), 4, { bias = false })).status, "skipped")

-- findSequences: cut a whole folder into bracket sequences (issue #31) -----------

local function framesOf(...)
    local out = {}
    for _, seq in ipairs({ ... }) do
        for _, f in ipairs(copy(seq).frames) do out[#out + 1] = f end
    end
    return out
end

local function centres(sequences)
    local names = {}
    for i, s in ipairs(sequences) do names[i] = s.centre.originalName end
    return table.concat(names, " ")
end

local single = { frames = { {
    id = "single", time = 10, shutter = 0.3, aperture = 4.5, iso = 200, bias = 0,
    autoBracket = false, originalName = "783_8192.CR2", aebShotCount = 7,
} }, dng = {} }

-- A lone photo, sequence A, the same sequence again 3 s later, then sequence B at another aperture.
local folder = framesOf(single, A, shifted(A, 3.0, "784_"), shifted(B, 0, "783_"))
local found, leftOver = Bracket.findSequences(folder)
check("folder: three sequences", #found, 3)
check("folder: centres", centres(found), "783_8240.CR2 784_8240.CR2 783_8313.CR2")
check("folder: sequence size", #found[1].frames, 7)
check("folder: frames kept in shooting order", found[3].frames[1].originalName, "783_8310.CR2")
check("folder: the lone photo is not counted as left over", leftOver, 0)

-- Input order does not matter.
check("unsorted folder", centres((Bracket.findSequences(shuffled(B).frames))), "783_8313.CR2")

-- A sequence with a deleted frame is left alone, its neighbours are still found.
local broken = framesOf(without(A, 5), shifted(A, 3.0, "784_"))
local foundBroken, leftBroken = Bracket.findSequences(broken)
check("deleted frame: only the complete sequence", centres(foundBroken), "784_8240.CR2")
check("deleted frame: its frames are left over", leftBroken, 6)

-- Without the camera frame count: a sequence alone in its burst is trusted...
check("no canon fields, alone", centres((Bracket.findSequences(stripCanon(C).frames))), "783_8320.CR2")
-- ...but two sequences back to back are not.
local glued = stripCanon(concat(B, shifted(B, 3.0, "784_"))).frames
local foundGlued, leftGlued = Bracket.findSequences(glued)
check("no canon fields, back to back: nothing", #foundGlued, 0)
check("no canon fields, back to back: all left over", leftGlued, 14)

-- The camera says the median frame is not the centre: do not trust the sequence.
check("aeb mismatch", #(Bracket.findSequences(withFrame(A, 1, { aebValue = 1 }).frames)), 0)
check("empty folder", #(Bracket.findSequences({})), 0)

-- attachMerged: a merged HDR DNG joins the stack of its own sequence (issue #31) ---

local function mergedOf(seq, id, fields)
    local d = copy(seq).dng
    d.id = id
    for k, v in pairs(fields or {}) do d[k] = v end
    return d
end

local function twoSequences()
    return (Bracket.findSequences(framesOf(A, shifted(A, 3.0, "784_"))))
end

-- By the original file name kept in the DNG.
local seqs = twoSequences()
local orphans = Bracket.attachMerged(seqs, { mergedOf(shifted(A, 3.0, "784_"), "dng2"), mergedOf(A, "dng1") })
check("attach by name: first sequence", seqs[1].merged[1] and seqs[1].merged[1].id, "dng1")
check("attach by name: second sequence", seqs[2].merged[1] and seqs[2].merged[1].id, "dng2")
check("attach by name: no orphan", orphans, 0)

-- Two merges of the same sequence both join it.
seqs = twoSequences()
Bracket.attachMerged(seqs, { mergedOf(A, "first"), mergedOf(A, "second") })
check("two merges of one sequence", #seqs[1].merged, 2)
check("the other sequence gets none", #seqs[2].merged, 0)

-- Without usable names: by capture time, for an untouched DNG and for a corrected one.
seqs = (Bracket.findSequences(stripNames(B).frames))
Bracket.attachMerged(seqs, { mergedOf(B, "untouched") })
check("attach by time, untouched DNG", seqs[1].merged[1] and seqs[1].merged[1].id, "untouched")
seqs = (Bracket.findSequences(stripNames(B).frames))
Bracket.attachMerged(seqs, { mergedOf(B, "corrected", { shutter = 0.02, bias = 0, time = 55.40 }) })
check("attach by time, corrected DNG", seqs[1].merged[1] and seqs[1].merged[1].id, "corrected")

-- A DNG from elsewhere stays out.
seqs = (Bracket.findSequences(copy(B).frames))
orphans = Bracket.attachMerged(seqs, {
    mergedOf(A, "other sequence"),
    mergedOf(B, "other aperture", { preservedName = "999_0001.CR2", aperture = 2.8 }),
    mergedOf(B, "another day", { preservedName = "999_0002.CR2", time = 900 }),
})
check("foreign DNGs are not attached", #seqs[1].merged, 0)
check("foreign DNGs are counted", orphans, 3)
check("foreign DNGs are listed", #select(2, Bracket.attachMerged(seqs, { mergedOf(B, "x", { preservedName = "999_0003.CR2", time = 901 }) })), 1)

-- Without names, a DNG that fits two back-to-back sequences is not guessed.
seqs = (Bracket.findSequences(framesOf(stripNames(A), stripNames(shifted(A, 3.0, "784_")))))
orphans = Bracket.attachMerged(seqs, { mergedOf(A, "between", { preservedName = "", time = 40.5 }) })
check("ambiguous by time: not attached", #seqs[1].merged + #seqs[2].merged, 0)
check("ambiguous by time: counted", orphans, 1)

-- The frames left over are listed, for the report.
local _, leftCount, leftList = Bracket.findSequences(broken)
check("left frames: listed", #leftList, leftCount)
check("left frames: shooting order", leftList[1].time <= leftList[#leftList].time, true)

-- Why the frames were left over, one entry per series, for the report ----------------

local function seriesOf(frames)
    local _, _, _, series = Bracket.findSequences(frames)
    return series or {}
end

local function reasonsOf(frames)
    local out = {}
    for i, s in ipairs(seriesOf(frames)) do out[i] = s.reason .. ":" .. #s.frames end
    return table.concat(out, " ")
end

-- Real sequence of 2026-12-15 (order 0, -, +): the +2 EV frame needed 40 s, the camera stops at 30 s.
local function capped(longest)
    local shutters = { 10, 2.5, 4, 6, 15, 25, longest }
    local times = { 0, 10.95, 13.8, 18.12, 24.68, 41.46, 67.25 }
    local aeb = { 0, -2, -1.3333, -0.6667, 0.6667, 1.3333, 2 }
    local frames = {}
    for i = 1, 7 do
        frames[i] = { id = i, time = times[i], shutter = shutters[i], aperture = 9, iso = 100,
            autoBracket = true, aebValue = aeb[i], aebShotCount = 7 }
    end
    return frames
end

check("why: capped at 30 s", reasonsOf(capped(30)), "capped:7")
local cappedSeries = seriesOf(capped(30))[1] or {}
check("why: capped, EV asked", cappedSeries.ev and math.floor(cappedSeries.ev * 10 + 0.5) / 10, 2)
check("why: capped, seconds needed", cappedSeries.needed and math.floor(cappedSeries.needed + 0.5), 40)
check("why: asymmetric below the cap", reasonsOf(capped(20)), "asymmetric:7")

check("why: nothing left, no series", reasonsOf(copy(B).frames), "")
check("why: deleted frame", reasonsOf(without(A, 5).frames), "count:6")
check("why: deleted frame, frames expected", (seriesOf(without(A, 5).frames)[1] or {}).expected, 7)
check("why: aperture changed", reasonsOf(withFrame(A, 4, { aperture = 8 }).frames), "settings:7")
check("why: ISO changed", reasonsOf(withFrame(A, 4, { iso = 400 }).frames), "settings:7")
local paused = copy(A)
for i = 5, 7 do paused.frames[i].time = paused.frames[i].time + 20 end
check("why: pause too long", reasonsOf(paused.frames), "gap:7")
check("why: same exposure twice", reasonsOf(withFrame(A, 4, { shutter = 0.0004 }).frames), "repeated:7")
check("why: centre not at 0 EV", reasonsOf(withFrame(A, 1, { aebValue = 1 }).frames), "aeb:7")
local swapped = copy(A)
swapped.frames[3].shutter, swapped.frames[4].shutter = swapped.frames[4].shutter, swapped.frames[3].shutter
check("why: unknown shooting order", reasonsOf(swapped.frames), "order:7")
check("why: series far apart stay apart",
    reasonsOf(framesOf(without(A, 5), shifted(without(A, 5), 600, "784_"))), "count:6 count:6")
check("why: a kept sequence separates two series",
    reasonsOf(framesOf(without(A, 5), shifted(A, 3.0, "784_"), shifted(without(A, 5), 6.0, "785_"))),
    "count:6 count:6")
check("why: no canon fields, two sequences glued",
    reasonsOf(stripCanon(concat(B, shifted(B, 3.0, "784_"))).frames), "repeated:14")

-- The EXIF correction accepts a series whose only fault is the 30 s limit ------------

local function cappedDng(fields)
    local dng = { isMergedHdr = true, preservedName = "cap_2.CR2", shutter = 2.5, bias = -2,
        time = 67.25, aperture = 9, iso = 100 }
    for k, v in pairs(fields or {}) do dng[k] = v end
    return dng
end

local function cappedShoot(longest, start, prefix)
    local frames = capped(longest)
    local biases = { 0, -2, -1.3333, -0.6667, 0.6667, 1.3333, 2 }
    for i, f in ipairs(frames) do
        f.bias = biases[i]
        f.time = f.time + (start or 0)
        f.originalName = string.format("%s_%d.CR2", prefix or "cap", i)
    end
    return frames
end

local verdict = Bracket.decide(cappedDng(), cappedShoot(30), { fixDate = true })
check("capped fix: status", verdict.status, "fix")
check("capped fix: centre frame", verdict.centre and verdict.centre.originalName, "cap_1.CR2")
check("capped fix: rerun on the corrected DNG",
    Bracket.decide(cappedDng({ shutter = 10, bias = 0, time = 0 }), cappedShoot(30), { fixDate = true }).status,
    "already_correct")
check("capped fix: same asymmetry below the limit is refused",
    Bracket.decide(cappedDng(), cappedShoot(20), { fixDate = true }).status, "skipped")
local noCount = cappedShoot(30)
for _, f in ipairs(noCount) do f.aebShotCount = nil end
check("capped fix: needs the camera frame count",
    Bracket.decide(cappedDng(), noCount, { fixDate = true }).status, "skipped")
local missing = cappedShoot(30)
table.remove(missing, 4)
check("capped fix: a missing frame is still refused",
    Bracket.decide(cappedDng(), missing, { fixDate = true }).status, "skipped")
check("capped fix: stacking still asks", #(Bracket.findSequences(cappedShoot(30))), 0)

-- Real sequence of 2026-12-15, Canon in Manual mode with AEB (7 frames, order 0, -, +): the
-- frames are read as bracket shots from Canon:BracketMode (see test_hdr_exiftool.lua).
-- A single 5 s shot comes 54 s before it.
local manual = {}
local manualSpec = {
    { "783_8449.CR2", 5,      0, 82.54, nil, false },
    { "783_8450.CR2", 0.5,    0, 136.60, 0,  true },
    { "783_8451.CR2", 1 / 15, -3, 137.20, -3, true },
    { "783_8452.CR2", 1 / 8,  -2, 137.35, -2, true },
    { "783_8453.CR2", 1 / 4,  -1, 137.55, -1, true },
    { "783_8454.CR2", 1,      1, 137.89, 1,  true },
    { "783_8455.CR2", 2,      2, 139.10, 2,  true },
    { "783_8456.CR2", 4,      3, 141.35, 3,  true },
}
for i, s in ipairs(manualSpec) do
    manual[i] = { id = s[1], originalName = s[1], shutter = s[2], bias = s[3], time = s[4],
        aebValue = s[5], autoBracket = s[6], aebShotCount = 7, aperture = 8, iso = 100 }
end
local manualDng = { isMergedHdr = true, preservedName = "783_8451.CR2", shutter = 1 / 15, bias = -3,
    time = 141.35, aperture = 8, iso = 100 }
local manualVerdict = Bracket.decide(manualDng, manual, { fixDate = true })
check("manual mode: fixed", manualVerdict.status, "fix")
check("manual mode: centre frame", manualVerdict.centre and manualVerdict.centre.originalName, "783_8450.CR2")
local manualFound, manualLeft = Bracket.findSequences(manual)
check("manual mode: stacked", centres(manualFound), "783_8450.CR2")
check("manual mode: single shot not left over", manualLeft, 0)

-- Caption summary: frame count, range, duration of the sequence of a merged HDR -------------
local function summaryOf(seq)
    local v = decide(seq)
    return v.group and Bracket.summary(v.group, v.centre) or {}
end
-- round(x, 3): nearest third; round(x, 100): nearest hundredth (division keeps exact literals)
local function round(x, perUnit) return x and math.floor(x * perUnit + 0.5) / perUnit end

check("summary A: count", summaryOf(A).count, 7)
check("summary A: amplitude", round(summaryOf(A).amplitude, 3), 3)
check("summary A: symmetric", summaryOf(A).asymmetric, false)
check("summary A: duration", round(summaryOf(A).duration, 100), 1.98)
check("summary B: amplitude", round(summaryOf(B).amplitude, 3), 2)
check("summary B: 1/13 s is not an asymmetry", summaryOf(B).asymmetric, false)
check("summary D: shifted sequence", round(summaryOf(D).amplitude, 3), 2)
check("summary long exposure: duration", round(summaryOf(longExposure).duration, 1), 101)
check("summary already_correct carries the group",
    #(decide(withDng(A, { shutter = 0.0015625, bias = 0, time = 37.84 })).group or {}), 7)

local cappedVerdict = Bracket.decide(cappedDng(), cappedShoot(30), { fixDate = true })
local cappedSummary = cappedVerdict.group and Bracket.summary(cappedVerdict.group, cappedVerdict.centre) or {}
check("summary capped: intended amplitude", round(cappedSummary.amplitude, 3), 2)
check("summary capped: asymmetric", cappedSummary.asymmetric, true)
check("summary capped: duration", round(cappedSummary.duration, 100), 97.25)

local noTime = copy(A)
noTime.frames[3].time = nil
check("summary: a missing time drops the duration",
    Bracket.summary(noTime.frames, noTime.frames[1]).duration, nil)
local noShutter = copy(A)
noShutter.frames[5].shutter = nil
check("summary: a missing shutter drops the amplitude",
    Bracket.summary(noShutter.frames, noShutter.frames[1]).amplitude, nil)

-- Sources deleted, an identical sequence 30 s later: the DNG names a frame that is not there,
-- the neighbour must not lend it its date (issue #8, point 1).
local orphanDng = { frames = shifted(A, 30, "784_").frames, dng = copy(A).dng }
check("named sources gone: no fallback on the neighbour", decide(orphanDng).reason, "no_sources")
check("named sources gone: no anchor", (Bracket.findAnchor(orphanDng.frames, orphanDng.dng)), nil)
-- Frames converted to DNG at import keep their name, not their extension.
local renamedIndex, _, renamedByName =
    Bracket.findAnchor(withFrame(A, 2, { originalName = "783_8241.dng" }).frames, A.dng)
check("anchor by name, other extension", renamedIndex, 2)
check("anchor by name, other extension: found by name", renamedByName, true)
-- Names unknown on some frames only: the fallback still holds when none of them is named.
check("no names on the frames: fallback kept", (Bracket.findAnchor(stripNames(A).frames, A.dng)), 2)

-- Lightroom may keep the name of the HDR itself instead of the one of the darkest frame (seen
-- with 16.1, source sidecar without PreservedFileName): it names no source, so it is ignored.
for _, own in ipairs({ "20130303_173345-HDR.dng", "20130303_173345-HDR-2.dng" }) do
    local selfNamed = copy(A)
    selfNamed.dng.preservedName = own
    local index, reason, byName = Bracket.findAnchor(selfNamed.frames, selfNamed.dng)
    check("own name " .. own .. ": anchor by exposure", index, 2)
    check("own name " .. own .. ": no reason", reason, nil)
    check("own name " .. own .. ": not found by name", byName, false)
    check("own name " .. own .. ": fixed", decide(selfNamed).status, "fix")
end

-- No usable preserved name: "<name>-HDR.dng" still tells which sequence the DNG comes from, the
-- one holding the file "<name>" (any frame of it, not only the darkest or the centre one).
local function onDisk(seq, dt, prefix)
    local s = shifted(seq, dt, "783_")
    for i, f in ipairs(s.frames) do f.path = string.format("E:\\Lavoir\\%s-%d.CR2", prefix, i) end
    return s
end
local first, second = onDisk(A, 0, "one"), onDisk(A, 30, "two")
local function twins(fileName, fields)
    local s = concat(first, second)
    s.dng.preservedName, s.dng.fileName = fileName, fileName
    for k, v in pairs(fields or {}) do s.dng[k] = v end
    return s
end
local function groupPath(verdict)
    return verdict.centre and verdict.centre.path or ("skipped: " .. tostring(verdict.reason))
end
check("twins without a hint", decide(twins("other-HDR.dng")).reason, "ambiguous")
check("twins, hint in the first", groupPath(decide(twins("one-1-HDR.dng"))), "E:\\Lavoir\\one-1.CR2")
check("twins, hint in the second", groupPath(decide(twins("two-5-HDR.dng"))), "E:\\Lavoir\\two-1.CR2")
check("hint: merged again, other case", groupPath(decide(twins("TWO-5-hdr-2.DNG"))), "E:\\Lavoir\\two-1.CR2")
check("hint on an already corrected DNG",
    decide(twins("two-5-HDR.dng", { shutter = 0.0015625, bias = 0, time = 67.84 })).status, "already_correct")
-- The hinted sequence lost its darkest frame: the twin must not lend its values.
local broken = twins("one-1-HDR.dng")
table.remove(broken.frames, 2)
check("hinted sequence incomplete: twin refused", decide(broken).reason, "darkest_mismatch")
-- No file of that name (renamed since the merge): exposure and time alone, as before.
local renamed = onDisk(A, 0, "one")
renamed.dng.preservedName, renamed.dng.fileName = "gone-HDR.dng", "gone-HDR.dng"
check("hint without a file: exposure as before", decide(renamed).status, "fix")
-- A real preserved name is stronger than the file name of the DNG.
local named = concat(first, onDisk(shifted(A, 30, "784_"), 0, "two"))
named.dng.fileName = "two-1-HDR.dng"
check("preserved name wins over the file name", groupPath(decide(named)), "E:\\Lavoir\\one-1.CR2")

-- Five frames at 1 EV steps, then two brighter frames, without the camera frame count
-- (issue #8, point 4). Symmetry around the median already refuses every pair except +3, +4,
-- and that one is a regular 7-frame sequence in every EXIF field: a regular-step rule would
-- not catch it. Only the camera frame count tells it apart.
local function fivePlusTwo(extra)
    local evs = { -2, -1, 0, 1, 2, extra[1], extra[2] }
    local frames = {}
    for i, ev in ipairs(evs) do
        frames[i] = { id = i, time = i * 0.2, shutter = 0.01 * 2 ^ ev, aperture = 8, iso = 100,
            bias = ev, autoBracket = true }
    end
    local dng = { isMergedHdr = true, shutter = frames[1].shutter, bias = -2, time = 2,
        aperture = 8, iso = 100 }
    return Bracket.decide(dng, frames, { fixDate = true }).status, #(Bracket.findSequences(frames))
end
check("five plus two at +2.5, +3: refused", (fivePlusTwo({ 2.5, 3 })), "skipped")
check("five plus two at +4, +6: refused", (fivePlusTwo({ 4, 6 })), "skipped")
check("five plus two at +4, +6: not stacked", select(2, fivePlusTwo({ 4, 6 })), 0)

-- Stacking review: Canon, 3 shots, order 0,-,+, the first frame of sequence A deleted. The
-- window {A+, B0, B-} reads as a "+,0,-" sequence; the camera says it shoots 0,-,+.
local function aebFrame(id, time, shutter, aeb, order)
    return { id = id, time = time, shutter = shutter, aperture = 8, iso = 100, bias = aeb,
        autoBracket = true, aebValue = aeb, aebShotCount = 3, aebSequence = order }
end
local function neighbours(order)
    return {
        aebFrame("A-", 1.0, 1 / 240, -2, order), aebFrame("A+", 1.3, 1 / 15, 2, order),
        aebFrame("B0", 4.0, 1 / 60, 0, order), aebFrame("B-", 4.2, 1 / 240, -2, order),
        aebFrame("B+", 4.5, 1 / 15, 2, order),
    }
end
local function idsOf(sequences)
    local out = {}
    for _, s in ipairs(sequences) do
        local ids = {}
        for _, f in ipairs(s.frames) do ids[#ids + 1] = f.id end
        out[#out + 1] = table.concat(ids, ",")
    end
    return table.concat(out, " ")
end
check("camera order: no stack across two sequences, B found",
    idsOf((Bracket.findSequences(neighbours("0-+")))), "B0,B-,B+")
local bOnly = neighbours("0-+")
table.remove(bOnly, 1)
table.remove(bOnly, 1)
check("camera order: an intact sequence is still found", idsOf((Bracket.findSequences(bOnly))), "B0,B-,B+")
check("camera order: a +,0,- camera keeps its order",
    idsOf((Bracket.findSequences({ aebFrame("X+", 1, 1 / 15, 2, "+0-"), aebFrame("X0", 1.2, 1 / 60, 0, "+0-"),
        aebFrame("X-", 1.4, 1 / 240, -2, "+0-") }))), "X+,X0,X-")
-- The EXIF fix shares the windows: from B0 as centre, only B's own window is left.
local groupB = Bracket.findGroup(neighbours("0-+"), 3, "centre")
check("camera order: the fix finds B alone", groupB and idsOf({ { frames = groupB } }), "B0,B-,B+")

-- A merged DNG made from frames converted to DNG at import keeps the raw file name.
local converted = copy(B)
for _, f in ipairs(converted.frames) do f.originalName = f.originalName:gsub("%.CR2$", ".dng") end
local convertedSeqs = Bracket.findSequences(converted.frames)
Bracket.attachMerged(convertedSeqs, { { id = "dngB", preservedName = "783_8310.CR2", time = 9999 } })
check("attach by name, other extension", convertedSeqs[1] and #convertedSeqs[1].merged, 1)

-- Frames with the same capture time (no sub-seconds) keep their file order, whatever the input order.
local sameSecond = {}
for i, shutter in ipairs({ 0.005, 0.02, 0.08 }) do
    sameSecond[i] = { id = i, time = 10, shutter = shutter, aperture = 8, iso = 100, bias = 0,
        autoBracket = true, path = string.format("D:/p/IMG_%04d.CR2", i) }
end
local stableOrder = true
for _, order in ipairs({ { 3, 1, 2 }, { 2, 3, 1 }, { 3, 2, 1 }, { 1, 3, 2 } }) do
    local input = {}
    for k, i in ipairs(order) do input[k] = sameSecond[i] end
    local found = Bracket.findSequences(input)
    if idsOf(found) ~= "1,2,3" then stableOrder = false end
end
check("same capture time: file order", stableOrder, true)

-- Names of merged HDR files, used to find them when nothing is selected.
check("name: -HDR.dng", Bracket.isMergedHdrName("783_0412-HDR.dng"), true)
check("name: case ignored", Bracket.isMergedHdrName("783_0412-hdr.DNG"), true)
check("name: merged again", Bracket.isMergedHdrName("783_0412-HDR-2.dng"), true)
check("name: plain DNG", Bracket.isMergedHdrName("783_0412.dng"), false)
check("name: panorama", Bracket.isMergedHdrName("783_0412-Pano.dng"), false)
check("name: HDR panorama", Bracket.isMergedHdrName("783_0412-HDR-Pano.dng"), false)
check("name: not a DNG", Bracket.isMergedHdrName("783_0412-HDR.tif"), false)
check("name: HDR inside the name only", Bracket.isMergedHdrName("HDR-783_0412.dng"), false)
check("name: nil", Bracket.isMergedHdrName(nil), false)

print(string.format("%d/%d passed", total - failures, total))
if failures > 0 then os.exit(1) end
