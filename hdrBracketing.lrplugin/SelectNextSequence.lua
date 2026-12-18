--[[
    SelectNextSequence.lua - menu command "Select next bracket sequence".

    The safe, manual counterpart of "Stack bracket sequences": it selects the first bracket
    sequence that is not stacked yet in the folders shown, its centre frame (median exposure)
    being the active photo. The user then stacks it with the Lightroom shortcut, which puts
    the active photo on top. Nothing is sent to Lightroom, so it works on every system.
]]

local LrDialogs = import "LrDialogs"
local LrFunctionContext = import "LrFunctionContext"
local LrLogger = import "LrLogger"
local LrPrefs = import "LrPrefs"

local ExifTool = require "ExifTool"
local Keys = require "Keys"
local Sequences = require "Sequences"

local log = LrLogger("HdrBracketing")
log:enable("logfile")

local TITLE = LOC "$$$/HdrBracketing/Menu/SelectNext=Select next bracket sequence"

LrFunctionContext.postAsyncTaskWithContext("HdrBracketing.SelectNextSequence", function(context)
    LrDialogs.attachErrorDialogToFunctionContext(context)

    local folders, reason = Sequences.activeFolders()
    if not folders then
        LrDialogs.message(TITLE, (reason == "not_library")
            and LOC "$$$/HdrBracketing/Stack/NotLibrary=Stacking works in the Library module only."
            or LOC "$$$/HdrBracketing/Stack/NotFolder=Stacks belong to a folder: show one or more folders in the Library, not a collection.",
            "info")
        return
    end

    local exe, tempProblem = ExifTool.locate(LrPrefs.prefsForPlugin().exiftoolPath)
    if not exe then
        LrDialogs.message(TITLE,
            ExifTool.missingMessage(tempProblem),
            "warning")
        return
    end

    local sequences, leftOver, leftList, problems = Sequences.find(folders, exe)
    if #sequences == 0 then
        local lines = {
            LOC("$$$/HdrBracketing/Stack/None=No bracket sequence to stack. Bracketed frames left alone: ^1", leftOver),
        }
        local more = {}
        for _, p in ipairs(problems.exiftool) do
            log:info("select: ExifTool could not read " .. p.folder .. ": " .. p.output)
            more[#more + 1] = LOC("$$$/HdrBracketing/Stack/ExifFailed=ExifTool could not read the photos of ^1: ^2", p.folder, p.output)
        end
        for _, line in ipairs(Sequences.leftOverLines(leftList, log)) do more[#more + 1] = line end
        if #more > 0 then
            lines[#lines + 1] = ""
            for _, line in ipairs(more) do lines[#lines + 1] = line end
        end
        LrDialogs.message(TITLE, table.concat(lines, "\n"), (#problems.exiftool > 0) and "warning" or "info")
        return
    end

    Sequences.select(sequences[1])
    if not Sequences.isSelected(sequences[1]) then
        LrDialogs.message(TITLE,
            LOC "$$$/HdrBracketing/Select/Partial=Lightroom did not select all the photos of the sequence: a filter may hide some of them, a stack may be collapsed (Photo > Stacking > Expand All Stacks), or subfolders may be hidden (Library > Show Photos in Subfolders). Do not stack this selection.",
            "warning")
        return
    end
    LrDialogs.showBezel(LOC("$$$/HdrBracketing/Stack/Selected=Sequence selected, ^1 left: stack it with ^2",
        #sequences - 1, Keys.shortcutLabel()))
end)
