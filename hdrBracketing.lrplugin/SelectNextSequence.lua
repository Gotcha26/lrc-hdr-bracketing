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

    local exe = ExifTool.locate(LrPrefs.prefsForPlugin().exiftoolPath)
    if not exe then
        LrDialogs.message(TITLE,
            LOC "$$$/HdrBracketing/Message/NoExifTool=ExifTool was not found. Install it, or set its path in the Plug-in Manager (HDR Bracketing settings).",
            "warning")
        return
    end

    local sequences, leftOver, leftList = Sequences.find(folders, exe)
    if #sequences == 0 then
        local lines = {
            LOC("$$$/HdrBracketing/Stack/None=No bracket sequence to stack. Bracketed frames left alone: ^1", leftOver),
        }
        local leftLines = Sequences.leftOverLines(leftList, log)
        if #leftLines > 0 then
            lines[#lines + 1] = ""
            for _, line in ipairs(leftLines) do lines[#lines + 1] = line end
        end
        LrDialogs.message(TITLE, table.concat(lines, "\n"), "info")
        return
    end

    Sequences.select(sequences[1])
    LrDialogs.showBezel(LOC("$$$/HdrBracketing/Stack/Selected=Sequence selected, ^1 left: stack it with ^2",
        #sequences - 1, Keys.shortcutLabel()))
end)
