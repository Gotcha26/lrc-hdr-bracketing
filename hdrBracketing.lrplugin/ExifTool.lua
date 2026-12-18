--[[
    ExifTool.lua - everything about the external ExifTool program.

    buildReadArgs, parseTable, parseTime, buildWriteArgs and buildWriteAndCheckArgs are pure and covered by
    tests/lua/test_hdr_exiftool.lua. locate and run need Lightroom.

    Every call goes through a UTF-8 argument file (-@) with "-charset filename=utf8":
    photo folders routinely contain accents and spaces, which a command line mangles.
]]

local LrFileUtils = import "LrFileUtils"
local LrPathUtils = import "LrPathUtils"
local LrTasks = import "LrTasks"

local ExifTool = {}

-- Order matters: parseTable reads the columns by position.
local READ_TAGS = {
    "-FileName",
    "-ExposureTime#",
    "-FNumber#",
    "-ISO#",
    "-ExifIFD:ExposureCompensation#",
    "-SubSecDateTimeOriginal",
    "-ExifIFD:ExposureMode#",
    "-Canon:AEBBracketValue#",
    "-CanonCustom:AEBShotCount",
    "-XMP-aux:IsMergedHDR",
    "-XMP-xmpMM:PreservedFileName",
    "-Canon:BracketMode#",
    "-CanonCustom:AEBSequence",
}

-- "0,-,+" (or "0,-,+/..." ) -> "0-+": the shooting order the camera is set to, or nil.
local function shootingOrder(field)
    local a, b, c = (field or ""):match("^([0+-]),([0+-]),([0+-])")
    local order = a and (a .. b .. c)
    if order == "0-+" or order == "-0+" or order == "+0-" then
        return order
    end
    return nil
end

-- A frame is a bracket shot when the EXIF exposure mode says "Auto bracket", or when a Canon
-- says its AEB was on: in Manual mode (M), Canon writes "Manual" as the exposure mode even
-- during an AEB sequence, and only its BracketMode tells the frame apart from a single shot.
local EXPOSURE_MODE_AUTO_BRACKET = 2
local CANON_BRACKET_MODE_AEB = 1

function ExifTool.buildReadArgs(paths)
    local lines = { "-charset", "filename=utf8", "-T" }
    for _, tag in ipairs(READ_TAGS) do lines[#lines + 1] = tag end
    for _, path in ipairs(paths) do lines[#lines + 1] = path end
    return lines
end

-- "2026:12:13 21:32:16.391" -> seconds since an arbitrary fixed origin, or nil.
function ExifTool.parseTime(s)
    if type(s) ~= "string" then return nil end
    local y, mo, d, h, mi, sec = s:match("^(%d%d%d%d):(%d%d):(%d%d) (%d%d):(%d%d):(%d%d%.?%d*)")
    if not y then return nil end
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    -- Days from the civil calendar (proleptic Gregorian), independent of the local time zone.
    if mo <= 2 then
        y = y - 1
        mo = mo + 12
    end
    local days = 365 * y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400)
        + math.floor((153 * (mo - 3) + 2) / 5) + d
    return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(sec)
end

local function value(field)
    if field == nil or field == "-" or field == "" then return nil end
    return field
end

-- Output of a buildReadArgs call -> { [lower-case file name] = record }
function ExifTool.parseTable(text)
    local records = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local fields = {}
        for field in (line .. "\t"):gmatch("([^\t]*)\t") do
            fields[#fields + 1] = field
        end
        if #fields >= #READ_TAGS and value(fields[1]) then
            records[fields[1]:lower()] = {
                shutter = tonumber(value(fields[2])),
                aperture = tonumber(value(fields[3])),
                iso = tonumber(value(fields[4])),
                bias = tonumber(value(fields[5])),
                time = ExifTool.parseTime(value(fields[6])),
                autoBracket = tonumber(value(fields[7])) == EXPOSURE_MODE_AUTO_BRACKET
                    or tonumber(value(fields[12])) == CANON_BRACKET_MODE_AEB,
                aebValue = tonumber(value(fields[8])),
                aebShotCount = tonumber((value(fields[9]) or ""):match("^(%d+)")),
                isMergedHdr = (value(fields[10]) or ""):lower() == "true",
                preservedName = value(fields[11]),
                aebSequence = shootingOrder(value(fields[13])),
            }
        end
    end
    return records
end

-- Copies the exposure (and optionally the capture date) of the centre frame into the DNG.
function ExifTool.buildWriteArgs(centrePath, dngPath, fixDate)
    if not tostring(dngPath):lower():match("%.dng$") then
        error("ExifTool.buildWriteArgs: refusing to write to a file that is not a DNG: " .. tostring(dngPath))
    end
    local lines = {
        "-charset", "filename=utf8",
        "-overwrite_original",
        "-tagsFromFile", centrePath,
        "-ExifIFD:ExposureTime",
        "-ExifIFD:ShutterSpeedValue",
        "-ExifIFD:ExposureCompensation",
    }
    if fixDate then
        local dateTags = {
            "-ExifIFD:DateTimeOriginal",
            "-ExifIFD:CreateDate",
            "-ExifIFD:SubSecTimeOriginal",
            "-ExifIFD:SubSecTimeDigitized",
            "-XMP-xmp:CreateDate<SubSecDateTimeOriginal",
        }
        for _, tag in ipairs(dateTags) do lines[#lines + 1] = tag end
    end
    lines[#lines + 1] = dngPath
    return lines
end

-- The write, then a read of the DNG to check it, in one ExifTool run (-execute separates
-- the two commands; the exit code is not 0 when either fails). Saves one start of ExifTool.
function ExifTool.buildWriteAndCheckArgs(centrePath, dngPath, fixDate)
    local lines = ExifTool.buildWriteArgs(centrePath, dngPath, fixDate)
    lines[#lines + 1] = "-execute"
    for _, line in ipairs(ExifTool.buildReadArgs({ dngPath })) do lines[#lines + 1] = line end
    return lines
end

-- Lightroom-only part ---------------------------------------------------------

local tempCounter = 0

local function tempFile(extension)
    tempCounter = tempCounter + 1
    local name = string.format("hdrbracketing-%d-%d.%s", os.time(), tempCounter, extension)
    return LrPathUtils.child(LrPathUtils.getStandardFilePath("temp"), name)
end

local function execute(command)
    if WIN_ENV then
        -- cmd /c strips one pair of outer quotes: wrap the whole line in another pair.
        command = '"' .. command .. '"'
    end
    return LrTasks.execute(command)
end

-- Runs ExifTool with the given argument lines. Returns exitCode, outputText, and the temporary
-- folder when the argument file could not be written there (ExifTool was not started then).
-- Must be called from an async task.
function ExifTool.run(exePath, lines)
    local argsPath, outPath = tempFile("args"), tempFile("out")
    local f = io.open(argsPath, "wb")
    if not f then
        -- Not reproduced: io.open may fail on a folder whose path holds an accent (Windows
        -- user name). Said apart, so that it is not taken for a missing ExifTool.
        return -1, "cannot write " .. argsPath, LrPathUtils.getStandardFilePath("temp")
    end
    f:write(table.concat(lines, "\n"), "\n")
    f:close()

    local exitCode = execute(string.format('"%s" -@ "%s" > "%s" 2>&1', exePath, argsPath, outPath))

    local output = ""
    local out = io.open(outPath, "rb")
    if out then
        output = out:read("*a") or ""
        out:close()
    end
    LrFileUtils.delete(argsPath)
    LrFileUtils.delete(outPath)
    return exitCode, output
end

-- The Windows download is named "exiftool(-k).exe": that name makes ExifTool wait for a key
-- press before exiting, which would hang the task forever.
function ExifTool.isBlockingBuild(path)
    return tostring(path):lower():find("(-k)", 1, true) ~= nil
end

-- Returns a usable ExifTool path: the configured one, else one found on the system - else nil,
-- and the temporary folder when the plugin could not write its argument file there.
-- Must be called from an async task.
function ExifTool.locate(prefPath)
    if prefPath and prefPath ~= "" and not ExifTool.isBlockingBuild(prefPath)
        and LrFileUtils.exists(prefPath) == "file" then
        return prefPath
    end
    local candidates = { "exiftool" }
    if MAC_ENV then
        -- Lightroom does not inherit the shell PATH on macOS.
        candidates[#candidates + 1] = "/usr/local/bin/exiftool" -- official installer, Homebrew on Intel
        candidates[#candidates + 1] = "/opt/homebrew/bin/exiftool" -- Homebrew, Apple silicon
        candidates[#candidates + 1] = "/opt/local/bin/exiftool" -- MacPorts
    end
    for _, candidate in ipairs(candidates) do
        local exitCode, _, tempProblem = ExifTool.run(candidate, { "-ver" })
        if exitCode == 0 then
            return candidate
        end
        if tempProblem then
            return nil, tempProblem -- the same for every candidate: ExifTool cannot be tried
        end
    end
    return nil
end

-- What to tell the user when locate returned nil.
function ExifTool.missingMessage(tempProblem)
    if tempProblem then
        return LOC("$$$/HdrBracketing/Message/TempNotWritable=The plug-in cannot write its working files in the temporary folder ^1, so ExifTool could not be started. An accented letter in this path (Windows user name) may be the cause. Please report it.", tempProblem)
    end
    return LOC "$$$/HdrBracketing/Message/NoExifTool=ExifTool was not found. Install it, or set its path in the Plug-in Manager (HDR Bracketing settings)."
end

return ExifTool
