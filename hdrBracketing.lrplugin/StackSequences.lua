--[[
    StackSequences.lua - menu command "Stack bracket sequences".

    Finds every bracket sequence that is not stacked yet in the folders shown, and stacks
    each one with its centre frame (median exposure) on top.

    The SDK cannot stack: for each sequence the command selects the frames, the centre frame
    being the active photo, then sends Lightroom its Ctrl+G (Cmd+G) shortcut. The stack is checked
    before going on, and the command stops at the first one that did not form: a keystroke
    landing in the wrong place must not be repeated.
]]

local LrDialogs = import "LrDialogs"
local LrFunctionContext = import "LrFunctionContext"
local LrLogger = import "LrLogger"
local LrPathUtils = import "LrPathUtils"
local LrPrefs = import "LrPrefs"
local LrProgressScope = import "LrProgressScope"
local LrTasks = import "LrTasks"

local ExifTool = require "ExifTool"
local Keys = require "Keys"
local Sequences = require "Sequences"

local log = LrLogger("HdrBracketing")
log:enable("logfile")

local TITLE = LOC "$$$/HdrBracketing/Menu/Stack=Stack bracket sequences"
local SELECT_SETTLE_SECONDS = 0.4 -- lets Lightroom take the new selection before the key
local STACK_TIMEOUT_SECONDS = 4

local function waitUntilStacked(sequence)
    local waited = 0
    while waited < STACK_TIMEOUT_SECONDS do
        LrTasks.sleep(0.25)
        waited = waited + 0.25
        if Sequences.isStacked(sequence) then
            return true
        end
    end
    return false
end

-- Stacks the sequences one by one. Returns stacked, failure (name of the first photo whose
-- stack did not form, after which nothing else is sent), refusal (macOS permission).
local function stackAll(sequences, progress)
    local stacked, failure, refusal = 0, nil, nil
    for i, sequence in ipairs(sequences) do
        if progress:isCanceled() then break end
        progress:setPortionComplete(i - 1, #sequences)
        progress:setCaption(LrPathUtils.leafName(sequence.centre.path))

        Sequences.select(sequence)
        LrTasks.sleep(SELECT_SETTLE_SECONDS)
        local sent, why, output = Keys.sendStack()
        if not (sent and waitUntilStacked(sequence)) then
            failure = LrPathUtils.leafName(sequence.centre.path)
            log:info(string.format("stack: stopped at %s (key sent: %s, reason: %s, output: %s)",
                failure, tostring(sent), tostring(why), tostring(output)))
            if why == "automation" or why == "accessibility" then
                refusal = why
            end
            break
        end
        stacked = stacked + 1
    end
    return stacked, failure, refusal
end

local function addFailureLines(lines, failure, refusal)
    if refusal == "automation" then
        lines[#lines + 1] = ""
        lines[#lines + 1] = LOC "$$$/HdrBracketing/Stack/MacAutomation=macOS did not let Lightroom control System Events, so no shortcut was sent. Open System Settings > Privacy & Security > Automation, turn on System Events under Adobe Lightroom Classic, then run the command again."
    elseif refusal == "accessibility" then
        lines[#lines + 1] = ""
        lines[#lines + 1] = LOC "$$$/HdrBracketing/Stack/MacAccessibility=macOS did not let Lightroom type the stacking shortcut. Open System Settings > Privacy & Security > Accessibility, turn on Adobe Lightroom Classic (add it with + if it is not listed), then run the command again. If it still fails, restart Lightroom."
    elseif failure then
        lines[#lines + 1] = ""
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Stack/Stopped=Stopped at ^1: the stack did not form. Lightroom may have lost the keyboard focus. Check that photo, then run the command again.", failure)
    end
end

-- After the report: offers to stack the series left alone anyway, one question each. All the
-- questions come first, so that the keyboard is only driven once they are answered.
local function offerForced(leftList, context)
    local offered = {}
    for _, item in ipairs(leftList) do
        if item.sequence then offered[#offered + 1] = item end
    end

    local chosen = {}
    for i, item in ipairs(offered) do
        local answer = LrDialogs.confirm(TITLE,
            table.concat({
                LOC "$$$/HdrBracketing/Stack/Force=Stack this series anyway?",
                (Sequences.leftLine(item)),
                LOC "$$$/HdrBracketing/Stack/ForceHint=Do not touch the keyboard or the mouse until the report appears.",
            }, "\n\n"),
            LOC "$$$/HdrBracketing/Stack/ForceGo=Stack anyway",
            LOC "$$$/HdrBracketing/Stack/ForceStop=Close",
            i < #offered and LOC "$$$/HdrBracketing/Stack/ForceSkip=Next series" or nil)
        if answer == "ok" then
            chosen[#chosen + 1] = item.sequence
        elseif answer ~= "other" then
            break
        end
    end
    if #chosen == 0 then return end

    local progress = LrProgressScope { title = TITLE, functionContext = context }
    local stacked, failure, refusal = stackAll(chosen, progress)
    progress:done()
    log:info(string.format("stack: %d of %d series stacked anyway", stacked, #chosen))
    local lines = { LOC("$$$/HdrBracketing/Stack/Done=Stacked: ^1 of ^2", stacked, #chosen) }
    addFailureLines(lines, failure, refusal)
    LrDialogs.message(TITLE, table.concat(lines, "\n"), failure and "warning" or "info")
end

LrFunctionContext.postAsyncTaskWithContext("HdrBracketing.StackSequences", function(context)
    LrDialogs.attachErrorDialogToFunctionContext(context)

    if not Keys.isSupported() then
        LrDialogs.message(TITLE,
            LOC "$$$/HdrBracketing/Stack/NotSupported=Automatic stacking is only available on Windows and macOS. Use \"Select next bracket sequence\", then stack with the Lightroom shortcut.",
            "info")
        return
    end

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

    local progress = LrProgressScope { title = TITLE, functionContext = context }
    progress:setCaption(LOC "$$$/HdrBracketing/Stack/Searching=Looking for bracket sequences...")
    local sequences, leftOver, leftList = Sequences.find(folders, exe)
    log:info(string.format("stack: %d sequence(s), %d frame(s) left over", #sequences, leftOver))
    local leftLines = Sequences.leftOverLines(leftList, log)

    if #sequences == 0 then
        progress:done()
        local lines = {
            LOC("$$$/HdrBracketing/Stack/None=No bracket sequence to stack. Bracketed frames left alone: ^1", leftOver),
        }
        if #leftLines > 0 then
            lines[#lines + 1] = ""
            for _, line in ipairs(leftLines) do lines[#lines + 1] = line end
        end
        LrDialogs.message(TITLE, table.concat(lines, "\n"), "info")
        offerForced(leftList, context)
        return
    end

    local go = LrDialogs.confirm(TITLE,
        LOC("$$$/HdrBracketing/Stack/Confirm=^1 bracket sequence(s) found. Lightroom will be driven with its stacking shortcut: do not touch the keyboard or the mouse until the report appears.", #sequences),
        LOC "$$$/HdrBracketing/Stack/Go=Stack")
    if go ~= "ok" then
        progress:done()
        return
    end

    local stacked, failure, refusal = stackAll(sequences, progress)
    progress:done()

    local lines = {
        LOC("$$$/HdrBracketing/Stack/Done=Stacked: ^1 of ^2", stacked, #sequences),
        LOC("$$$/HdrBracketing/Stack/LeftOver=Bracketed frames left alone: ^1", leftOver),
    }
    addFailureLines(lines, failure, refusal)
    if #leftLines > 0 then
        lines[#lines + 1] = ""
        for _, line in ipairs(leftLines) do lines[#lines + 1] = line end
    end
    LrDialogs.message(TITLE, table.concat(lines, "\n"), failure and "warning" or "info")
    if not failure then offerForced(leftList, context) end
end)
