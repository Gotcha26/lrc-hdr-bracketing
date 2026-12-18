--[[
    Tests for the pure parts of ExifTool.lua, HDR Bracketing plugin (issue #30).
    Run from the repository root:
        luajit tests/lua/test_hdr_exiftool.lua
    Lightroom's import is stubbed; locate() and run() are only exercised for an unwritable
    temporary folder.
]]

import = function() return {} end

local ExifTool = dofile("hdrBracketing.lrplugin/ExifTool.lua")

local failures, total = 0, 0
local function check(name, got, expected)
    total = total + 1
    if got ~= expected then
        failures = failures + 1
        print(string.format("FAIL %s: expected %s, got %s", name, tostring(expected), tostring(got)))
    end
end

-- Real output of ExifTool 13.33 for buildReadArgs, tab separated. The last column
-- (CanonCustom:AEBSequence) was added afterwards, with the value the design notes record.
local sample = table.concat({
    "20261213-213216-0000001-HDR.dng\t0.005\t8\t8000\t-1\t2026:12:13 21:32:16.391\t2\t-\t-\tTrue\t783_8335.CR2\t-\t-",
    "20261213-213216-0000001.CR2\t0.02\t8\t8000\t1\t2026:12:13 21:32:16.28\t2\t0\t7 shots\t-\t-\t1\t0,-,+",
    "20261213-213216-0000005.CR2\t0.03333333333\t8\t8000\t1.666666667\t2026:12:13 21:32:16.71\t2\t0.666666666666667\t7 shots\t-\t-\t1\t0,-,+",
    -- Real frames of 2026-12-15, Canon in Manual mode: ExposureMode 1, BracketMode 1 (AEB) or 0.
    "20261215-155037-0000111.CR2\t0.06666666667\t8\t100\t-3\t2026:12:15 15:50:37.2\t1\t-3\t7 shots\t-\t-\t1\t0,-,+",
    "20261215-154942-0000109.CR2\t5\t8\t100\t0\t2026:12:15 15:49:42.54\t1\t0\t7 shots\t-\t-\t0\t0,-,+",
}, "\r\n") .. "\r\n"

local t = ExifTool.parseTable(sample)
local dng = t["20261213-213216-0000001-hdr.dng"] or {}
check("dng shutter", dng.shutter, 0.005)
check("dng bias", dng.bias, -1)
check("dng merged", dng.isMergedHdr, true)
check("dng preserved", dng.preservedName, "783_8335.CR2")
check("dng aebValue absent", dng.aebValue, nil)
check("dng aebShotCount absent", dng.aebShotCount, nil)
local cr2 = t["20261213-213216-0000001.cr2"] or {}
check("cr2 autoBracket", cr2.autoBracket, true)
check("cr2 aebShotCount", cr2.aebShotCount, 7)
check("cr2 aebValue", cr2.aebValue, 0)
check("cr2 not merged", cr2.isMergedHdr, false)
check("cr2 preserved absent", cr2.preservedName, nil)
check("cr2 aperture", cr2.aperture, 8)
check("cr2 iso", cr2.iso, 8000)
check("manual mode, AEB on: bracket shot", (t["20261215-155037-0000111.cr2"] or {}).autoBracket, true)
check("manual mode, AEB off: single shot", (t["20261215-154942-0000109.cr2"] or {}).autoBracket, false)
check("cr2 shooting order", cr2.aebSequence, "0-+")
check("dng shooting order absent", dng.aebSequence, nil)
local orders = ExifTool.parseTable((sample:gsub("\t0,%-,%+", "\t+,0,-")))
check("shooting order +,0,-", (orders["20261213-213216-0000001.cr2"] or {}).aebSequence, "+0-")
-- Text after the order (as in "-,0,+/Enabled") does not stop it from being read.
local older = ExifTool.parseTable((sample:gsub("\t0,%-,%+", "\t-,0,+/Enabled")))
check("shooting order with auto cancel", (older["20261213-213216-0000001.cr2"] or {}).aebSequence, "-0+")

-- parseTime: sub-seconds of any length, differences are exact
local a = ExifTool.parseTime("2026:12:13 21:32:16.28")
local b = ExifTool.parseTime("2026:12:13 21:32:16.391")
check("time diff", math.abs((b - a) - 0.111) < 1e-6, true)
check("day rollover",
    ExifTool.parseTime("2026:12:14 00:00:01") - ExifTool.parseTime("2026:12:13 23:59:59"), 2)
check("no sub-seconds", ExifTool.parseTime("2026:12:13 21:32:16") ~= nil, true)
check("missing time", ExifTool.parseTime("-"), nil)
local other = ExifTool.parseTable((sample:gsub("\t2\t0\t7 shots\t%-\t%-\t1\t", "\t0\t0\t7 shots\t-\t-\t0\t")))
check("ExposureMode other than 2", (other["20261213-213216-0000001.cr2"] or {}).autoBracket, false)

-- read args: charset first, one path per line, paths untouched (accents and spaces kept)
local r = ExifTool.buildReadArgs({ "D:\\Mes images\\La Garde Adhémar\\a.CR2" })
check("read charset", r[1] .. " " .. r[2], "-charset filename=utf8")
check("read last line is the path", r[#r], "D:\\Mes images\\La Garde Adhémar\\a.CR2")

-- write args
local w = table.concat(ExifTool.buildWriteArgs("C:\\p\\centre.CR2", "C:\\p\\x-HDR.dng", true), "\n")
check("write has overwrite_original", w:find("-overwrite_original", 1, true) ~= nil, true)
check("write copies date", w:find("-ExifIFD:DateTimeOriginal", 1, true) ~= nil, true)
check("write target is last", w:match("[^\n]+$"), "C:\\p\\x-HDR.dng")
local w2 = table.concat(ExifTool.buildWriteArgs("C:\\p\\centre.CR2", "C:\\p\\x-HDR.dng", false), "\n")
check("no date when fixDate is false", w2:find("DateTimeOriginal", 1, true), nil)
check("refuses a non-DNG target", (pcall(ExifTool.buildWriteArgs, "C:\\p\\a.CR2", "C:\\p\\b.CR2", true)), false)
check("accepts upper-case extension", (pcall(ExifTool.buildWriteArgs, "C:\\p\\a.CR2", "C:\\p\\b.DNG", true)), true)

-- Write and check in one run: the write first, then a read of the DNG alone.
local wc = ExifTool.buildWriteAndCheckArgs("C:\\p\\centre.CR2", "C:\\p\\x-HDR.dng", true)
local wcText = table.concat(wc, "\n")
local executeAt = 0
for i, line in ipairs(wc) do if line == "-execute" then executeAt = i end end
check("write and check: one -execute", select(2, wcText:gsub("\n%-execute\n", "")), 1)
check("write and check: write before -execute", wcText:find("-overwrite_original", 1, true) < wcText:find("-execute", 1, true), true)
check("write and check: charset again after -execute", wc[executeAt + 1], "-charset")
check("write and check: read is tab separated", wcText:find("\n-T\n", 1, true) ~= nil, true)
check("write and check: DNG read last", wc[#wc], "C:\\p\\x-HDR.dng")
check("write and check: refuses a non-DNG target", (pcall(ExifTool.buildWriteAndCheckArgs, "C:\\p\\a.CR2", "C:\\p\\b.CR2", true)), false)
-- Real output of ExifTool 13.33 for such a run: the write summary does not look like a record.
local wcOut = "    1 image files updated\r\nx-HDR.dng\t0.003125\t8\t100\t-3\t2026:12:13 15:51:57.72\t2\t-\t-\tTrue\t783_8297.CR2\t-\t-\r\n"
local wcRecords = ExifTool.parseTable(wcOut)
check("write and check: DNG record parsed", (wcRecords["x-hdr.dng"] or {}).bias, -3)
local count = 0
for _ in pairs(wcRecords) do count = count + 1 end
check("write and check: summary line ignored", count, 1)

-- The Windows download is named "exiftool(-k).exe": it waits for a key press and would hang Lightroom.
check("blocking build", ExifTool.isBlockingBuild("C:\\Tools\\exiftool(-k).exe"), true)
check("regular build", ExifTool.isBlockingBuild("C:\\Tools\\exiftool.exe"), false)

-- A temporary folder where the argument file cannot be written is not "ExifTool not found"
-- (issue #8, point 3: an accent in a Windows user name may break io.open).
local unwritable = "Z:/no/such/folder/Téléchargé"
local stubbed = {
    LrPathUtils = {
        getStandardFilePath = function() return unwritable end,
        child = function(dir, name) return dir .. "/" .. name end,
    },
    LrFileUtils = { exists = function() return false end, delete = function() end },
    LrTasks = { execute = function() error("ExifTool must not be started") end },
}
_G.import = function(name) return stubbed[name] or {} end
local LiveExifTool = dofile("hdrBracketing.lrplugin/ExifTool.lua")
local exe, tempProblem = LiveExifTool.locate("")
check("unwritable temp: no ExifTool path", exe, nil)
check("unwritable temp: the folder is named", tempProblem, unwritable)
_G.LOC = function(text, ...)
    local args = { ... }
    local default = text:match("=(.*)$") or text
    return (default:gsub("%^(%d)", function(n) return tostring(args[tonumber(n)]) end))
end
check("unwritable temp: message names the folder",
    LiveExifTool.missingMessage(tempProblem):find(unwritable, 1, true) ~= nil, true)
check("not found: usual message",
    LiveExifTool.missingMessage(nil):find("not found", 1, true) ~= nil, true)

-- Every text of ExifTool.lua, of the EXIF fix and of the settings has its French translation.
local french = assert(io.open("hdrBracketing.lrplugin/TranslatedStrings_fr.txt", "rb")):read("*a")
for _, file in ipairs({ "ExifTool.lua", "FixHdrExif.lua", "PluginInfoProvider.lua" }) do
    local source = assert(io.open("hdrBracketing.lrplugin/" .. file, "rb")):read("*a")
    for key in source:gmatch("(%$%$%$/[%w/]+)=") do
        check("french " .. key, french:find('"' .. key .. "=", 1, true) ~= nil, true)
    end
end

print(string.format("%d/%d passed", total - failures, total))
if failures > 0 then os.exit(1) end
