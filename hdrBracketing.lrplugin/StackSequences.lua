--[[
    StackSequences.lua - menu command "Stack bracket sequences".

    Finds every bracket sequence that is not stacked yet in the folders shown, and stacks
    each one with its centre frame (median exposure) on top.

    The SDK cannot stack: for each sequence the command selects the frames, the centre frame
    being the active photo, then sends Lightroom its Ctrl+G (Cmd+G) shortcut. The selection is
    checked before the shortcut, the stack after it, and the command stops at the first one
    that did not go as expected: a keystroke landing in the wrong place must not be repeated.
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

-- Waits for the stack to form. Returns the last outcome seen (see Sequences.outcome).
local function waitForStack(sequence)
    local waited, outcome = 0, "none"
    while waited < STACK_TIMEOUT_SECONDS do
        LrTasks.sleep(0.25)
        waited = waited + 0.25
        outcome = Sequences.outcome(sequence)
        if outcome == "stacked" then
            return outcome
        end
    end
    return outcome
end

-- Stacks the sequences one by one. Returns { stacked, cancelled, failure }: failure, when a
-- sequence did not go as expected (nothing else is sent after it), is { name, kind, top,
-- refusal }: name of its centre frame, kind "selection" (Lightroom did not select it whole,
-- no shortcut sent), "top" (stacked, another photo on top) or "stack" (no stack formed),
-- top the file name of the photo expected on top, refusal the macOS permission refused.
local function stackAll(sequences, progress)
    local result = { stacked = 0, cancelled = false }
    for i, sequence in ipairs(sequences) do
        if progress:isCanceled() then
            result.cancelled = true
            break
        end
        progress:setPortionComplete(i - 1, #sequences)
        progress:setCaption(LrPathUtils.leafName(sequence.centre.path))

        local name = LrPathUtils.leafName(sequence.centre.path)
        local top = LrPathUtils.leafName(Sequences.top(sequence).path)
        Sequences.select(sequence)
        LrTasks.sleep(SELECT_SETTLE_SECONDS)
        if not Sequences.isSelected(sequence) then
            result.failure = { name = name, kind = "selection", top = top }
            log:info("stack: stopped at " .. name .. ", Lightroom did not select the whole sequence")
            break
        end
        local sent, why, output = Keys.sendStack()
        local outcome = sent and waitForStack(sequence) or "none"
        if outcome ~= "stacked" then
            result.failure = { name = name, kind = (outcome == "top") and "top" or "stack", top = top,
                refusal = (why == "automation" or why == "accessibility" or why == "blocked") and why or nil }
            log:info(string.format("stack: stopped at %s (key sent: %s, outcome: %s, reason: %s, output: %s)",
                name, tostring(sent), outcome, tostring(why), tostring(output)))
            break
        end
        result.stacked = result.stacked + 1
    end
    return result
end

local function addFailureLines(lines, result)
    local failure = result.failure
    if result.cancelled then
        lines[#lines + 1] = ""
        lines[#lines + 1] = LOC "$$$/HdrBracketing/Stack/Cancelled=Cancelled: the remaining sequences were not stacked."
    end
    if not failure then
        return
    end
    lines[#lines + 1] = ""
    if failure.refusal == "automation" then
        lines[#lines + 1] = LOC "$$$/HdrBracketing/Stack/MacAutomation=macOS did not let Lightroom control System Events, so no shortcut was sent. Open System Settings > Privacy & Security > Automation, turn on System Events under Adobe Lightroom Classic, then run the command again."
    elseif failure.refusal == "accessibility" then
        lines[#lines + 1] = LOC "$$$/HdrBracketing/Stack/MacAccessibility=macOS did not let Lightroom type the stacking shortcut. Open System Settings > Privacy & Security > Accessibility, turn on Adobe Lightroom Classic (add it with + if it is not listed), then run the command again. If it still fails, restart Lightroom."
    elseif failure.refusal == "blocked" then
        lines[#lines + 1] = LOC "$$$/HdrBracketing/Stack/WinBlocked=Windows did not let the plug-in type the stacking shortcut: PowerShell is restricted on this computer. Stack with \"Select next bracket sequence\" and the Lightroom shortcut instead."
    elseif failure.kind == "selection" then
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Stack/NotSelected=Stopped at ^1: Lightroom did not select all the photos of the sequence, so no shortcut was sent. A filter may hide some of them, a stack may be collapsed (Photo > Stacking > Expand All Stacks), or subfolders may be hidden (Library > Show Photos in Subfolders). Then run the command again.", failure.name)
    elseif failure.kind == "top" then
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Stack/NotOnTop=Stopped at ^1: the stack formed, but ^2 is not on top. Select it, use Photo > Stacking > Move to Top of Stack, then run the command again.", failure.name, failure.top)
    else
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Stack/Stopped=Stopped at ^1: the stack did not form. Lightroom may have lost the keyboard focus. Check that photo, then run the command again.", failure.name)
    end
end

-- Lines about what could not be looked at: folders ExifTool could not read, merged HDRs
-- matching no sequence. Their names go to the log.
local function problemLines(problems)
    local lines = {}
    for _, p in ipairs(problems.exiftool) do
        log:info("stack: ExifTool could not read " .. p.folder .. ": " .. p.output)
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Stack/ExifFailed=ExifTool could not read the photos of ^1: ^2", p.folder, p.output)
    end
    if #problems.orphans > 0 then
        for _, path in ipairs(problems.orphans) do log:info("stack: merged HDR without a sequence: " .. path) end
        lines[#lines + 1] = LOC("$$$/HdrBracketing/Stack/Orphans=Merged HDRs that match no sequence, left out of the stacks: ^1 (names in HdrBracketing.log).", #problems.orphans)
    end
    return lines
end

local function append(lines, more)
    if #more > 0 then
        lines[#lines + 1] = ""
        for _, line in ipairs(more) do lines[#lines + 1] = line end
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
    local result = stackAll(chosen, progress)
    progress:done()
    log:info(string.format("stack: %d of %d series stacked anyway", result.stacked, #chosen))
    local lines = { LOC("$$$/HdrBracketing/Stack/Done=Stacked: ^1 of ^2", result.stacked, #chosen) }
    addFailureLines(lines, result)
    LrDialogs.message(TITLE, table.concat(lines, "\n"), result.failure and "warning" or "info")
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

    local exe, tempProblem = ExifTool.locate(LrPrefs.prefsForPlugin().exiftoolPath)
    if not exe then
        LrDialogs.message(TITLE,
            ExifTool.missingMessage(tempProblem),
            "warning")
        return
    end

    local progress = LrProgressScope { title = TITLE, functionContext = context }
    progress:setCaption(LOC "$$$/HdrBracketing/Stack/Searching=Looking for bracket sequences...")
    local sequences, leftOver, leftList, problems = Sequences.find(folders, exe)
    log:info(string.format("stack: %d sequence(s), %d frame(s) left over", #sequences, leftOver))
    local leftLines = Sequences.leftOverLines(leftList, log)
    local troubles = problemLines(problems)

    if #sequences == 0 then
        progress:done()
        local lines = {
            LOC("$$$/HdrBracketing/Stack/None=No bracket sequence to stack. Bracketed frames left alone: ^1", leftOver),
        }
        append(lines, troubles)
        append(lines, leftLines)
        LrDialogs.message(TITLE, table.concat(lines, "\n"), (#troubles > 0) and "warning" or "info")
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

    local result = stackAll(sequences, progress)
    progress:done()

    local lines = {
        LOC("$$$/HdrBracketing/Stack/Done=Stacked: ^1 of ^2", result.stacked, #sequences),
        LOC("$$$/HdrBracketing/Stack/LeftOver=Bracketed frames left alone: ^1", leftOver),
    }
    addFailureLines(lines, result)
    append(lines, troubles)
    append(lines, leftLines)
    LrDialogs.message(TITLE, table.concat(lines, "\n"),
        (result.failure or #troubles > 0) and "warning" or "info")
    if not (result.failure or result.cancelled) then offerForced(leftList, context) end
end)
