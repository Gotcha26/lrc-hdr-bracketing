--[[
    PluginInfoProvider.lua - what the Plug-in Manager shows:
    an "About" section (what the plug-in does, version, links, credits), then the settings:
    where ExifTool is, and whether the capture date is fixed too.

    Preferences (LrPrefs.prefsForPlugin):
        exiftoolPath  string, "" means "find it on the system"
        fixDate       boolean, nil reads as true
]]

local LrColor = import "LrColor"
local LrDialogs = import "LrDialogs"
local LrFileUtils = import "LrFileUtils"
local LrHttp = import "LrHttp"
local LrPathUtils = import "LrPathUtils"
local LrPrefs = import "LrPrefs"
local LrShell = import "LrShell"
local LrTasks = import "LrTasks"
local LrView = import "LrView"

local ExifTool = require "ExifTool"
local LogFile = require "LogFile"

local PROJECT_URL = "https://github.com/Gotcha26/lrc-hdr-bracketing"
local GUIDE_URL = PROJECT_URL .. "/blob/main/docs/mode-emploi.md"
local ISSUES_URL = PROJECT_URL .. "/issues"
local AUTHOR_SITE = "https://julien-moreau.fr"
local AUTHOR_MAIL = "contact@julien-moreau.fr"
local EXIFTOOL_URL = "https://exiftool.org/"

-- The Plug-in Manager does not grow with its content: long texts get a fixed width (pixels)
-- and height_in_lines = -1 so that they wrap instead of being clipped.
local TEXT_WIDTH = 520

-- The version written in Info.lua: 0.0.0 in the repository, the release tag in a release
-- (release.yml injects it). Read from the file so that it is written in one place only.
local function pluginVersion()
    local ok, text = LrTasks.pcall(function()
        return LrFileUtils.readFile(LrPathUtils.child(_PLUGIN.path, "Info.lua"))
    end)
    local major, minor, revision = (ok and text or ""):match("major=(%d+), minor=(%d+), revision=(%d+)")
    if not major then
        return nil
    end
    if major == "0" and minor == "0" and revision == "0" then
        return LOC "$$$/HdrBracketing/About/DevVersion=development version"
    end
    return string.format("%s.%s.%s", major, minor, revision)
end

local function link(f, title, url)
    return f:static_text {
        title = title,
        text_color = LrColor(0.1, 0.3, 0.8),
        mouse_down = function() LrHttp.openUrlInBrowser(url) end,
    }
end

local function aboutSection(f)
    local version = pluginVersion()
    local share = LrView.share
    local function paragraph(text)
        return f:static_text { title = text, width = TEXT_WIDTH, height_in_lines = -1 }
    end
    local function command(name, text)
        return f:row {
            f:static_text { title = "•", width = 12 },
            f:static_text {
                title = name .. " – " .. text,
                width = TEXT_WIDTH - 20,
                height_in_lines = -1,
            },
        }
    end

    return {
        title = LOC "$$$/HdrBracketing/About/Title=About",
        synopsis = LOC "$$$/HdrBracketing/PluginName=HDR Bracketing" .. (version and ("  •  " .. version) or ""),
        spacing = f:control_spacing(),

        f:row {
            f:static_text {
                title = LOC "$$$/HdrBracketing/PluginName=HDR Bracketing",
                font = "<system/bold>",
            },
            f:static_text {
                title = version or "",
                font = "<system/small>",
                text_color = LrColor(0.5, 0.5, 0.5),
            },
        },

        paragraph(LOC "$$$/HdrBracketing/About/Intro=Lightroom gives a merged HDR the shutter speed and exposure compensation of the DARKEST frame of the bracket sequence. This plug-in gives it back those of the centre frame (median exposure), and stacks the sequences with that frame on top."),

        f:static_text {
            title = LOC "$$$/HdrBracketing/About/Commands=Three commands, in Library > Plug-in Extras > HDR Bracketing:",
            width = TEXT_WIDTH,
            height_in_lines = -1,
        },
        command(LOC "$$$/HdrBracketing/Menu/Stack=Stack bracket sequences",
            LOC "$$$/HdrBracketing/About/StackText=stacks every sequence of the folders shown, centre frame on top."),
        command(LOC "$$$/HdrBracketing/Menu/FixExif=Fix EXIF of merged HDR photos",
            LOC "$$$/HdrBracketing/About/FixText=copies the exposure (and the date) of the centre frame into the merged DNGs, and adds the frame count, range and duration of the sequence to their caption. With no DNG selected, it finds the -HDR.dng files shown by itself."),
        command(LOC "$$$/HdrBracketing/Menu/SelectNext=Select next bracket sequence",
            LOC "$$$/HdrBracketing/About/SelectText=selects the next sequence to stack by hand, centre frame active."),

        paragraph(LOC "$$$/HdrBracketing/About/Rule=When a sequence cannot be told with certainty, nothing is changed and the report says why. ExifTool is required (see Settings below)."),

        f:row {
            spacing = f:control_spacing(),
            f:push_button {
                title = LOC "$$$/HdrBracketing/About/Guide=User guide...",
                action = function() LrHttp.openUrlInBrowser(GUIDE_URL) end,
            },
            f:push_button {
                title = LOC "$$$/HdrBracketing/About/Project=Project page...",
                action = function() LrHttp.openUrlInBrowser(PROJECT_URL) end,
            },
            f:push_button {
                title = LOC "$$$/HdrBracketing/About/Issue=Report a problem...",
                action = function() LrHttp.openUrlInBrowser(ISSUES_URL) end,
            },
        },

        f:separator { fill_horizontal = 1 },

        f:row {
            spacing = f:control_spacing(),
            f:static_text {
                title = LOC "$$$/HdrBracketing/About/Developer=Developer:",
                alignment = "right",
                width = share "hdrBracketingCredit",
            },
            f:static_text { title = "Julien Moreau (Gotcha)" },
            link(f, AUTHOR_MAIL, "mailto:" .. AUTHOR_MAIL),
            link(f, AUTHOR_SITE, AUTHOR_SITE),
        },
        f:row {
            spacing = f:control_spacing(),
            f:static_text {
                title = LOC "$$$/HdrBracketing/About/Thanks=Thanks to:",
                alignment = "right",
                width = share "hdrBracketingCredit",
            },
            f:static_text { title = LOC "$$$/HdrBracketing/About/ExifToolCredit=ExifTool, by Phil Harvey" },
            link(f, EXIFTOOL_URL, EXIFTOOL_URL),
        },
        f:row {
            spacing = f:control_spacing(),
            f:static_text {
                title = LOC "$$$/HdrBracketing/About/License=License:",
                alignment = "right",
                width = share "hdrBracketingCredit",
            },
            f:static_text { title = "GPL v3" },
        },
    }
end

local function refreshStatus(propertyTable, prefs)
    propertyTable.exiftoolStatus = LOC "$$$/HdrBracketing/Settings/Checking=Checking..."
    LrTasks.startAsyncTask(function()
        local exe, tempProblem = ExifTool.locate(prefs.exiftoolPath)
        if exe then
            propertyTable.exiftoolStatus = LOC("$$$/HdrBracketing/Settings/Found=ExifTool found: ^1", exe)
        elseif tempProblem then
            -- Short: the status field is 28 characters wide. The commands give the full message.
            propertyTable.exiftoolStatus = LOC "$$$/HdrBracketing/Settings/TempNotWritable=Temp folder not writable"
        else
            propertyTable.exiftoolStatus = LOC "$$$/HdrBracketing/Settings/NotFound=ExifTool not found"
        end
    end)
end

-- Shows the log file in Explorer or the Finder.
local function showLog()
    local system = {
        home = LrPathUtils.getStandardFilePath("home"),
        documents = LrPathUtils.getStandardFilePath("documents"),
        isWindows = WIN_ENV,
        join = LrPathUtils.child,
        exists = LrFileUtils.exists,
    }
    local path = LogFile.find(system)
    if path then
        LrShell.revealInShell(path)
    else
        LrDialogs.message(LOC "$$$/HdrBracketing/Settings/NoLog=No Lightroom log folder found",
            table.concat(LogFile.folders(system), "\n"), "info")
    end
end

local function sectionsForTopOfDialog(f, propertyTable)
    local prefs = LrPrefs.prefsForPlugin()
    if prefs.exiftoolPath == nil then prefs.exiftoolPath = "" end
    if prefs.fixDate == nil then prefs.fixDate = true end

    refreshStatus(propertyTable, prefs)
    local bind = LrView.bind

    return {
        aboutSection(f),
        {
            title = LOC "$$$/HdrBracketing/Settings/Title=Settings",
            bind_to_object = prefs,

            f:row {
                f:static_text {
                    title = LOC "$$$/HdrBracketing/Settings/ExifToolPath=ExifTool path:",
                    alignment = "right",
                    width = LrView.share "hdrBracketingLabel",
                },
                f:edit_field {
                    value = bind "exiftoolPath",
                    width_in_chars = 28,
                    immediate = false,
                },
                f:push_button {
                    title = LOC "$$$/HdrBracketing/Settings/Browse=Browse...",
                    action = function()
                        local chosen = LrDialogs.runOpenPanel {
                            title = LOC "$$$/HdrBracketing/Settings/BrowseTitle=Locate ExifTool",
                            canChooseFiles = true,
                            canChooseDirectories = false,
                            allowsMultipleSelection = false,
                        }
                        if chosen and chosen[1] then
                            prefs.exiftoolPath = chosen[1]
                            refreshStatus(propertyTable, prefs)
                        end
                    end,
                },
            },
            f:row {
                f:static_text { title = "", width = LrView.share "hdrBracketingLabel" },
                f:static_text {
                    bind_to_object = propertyTable,
                    title = bind "exiftoolStatus",
                    width_in_chars = 28,
                },
                f:push_button {
                    title = LOC "$$$/HdrBracketing/Settings/Check=Check",
                    action = function()
                        refreshStatus(propertyTable, prefs)
                    end,
                },
            },
            f:row {
                f:static_text { title = "", width = LrView.share "hdrBracketingLabel" },
                f:static_text {
                    title = LOC "$$$/HdrBracketing/Settings/ExifToolHint=Leave the path empty to use the ExifTool installed on the system.",
                },
            },
            f:row {
                f:static_text { title = "", width = LrView.share "hdrBracketingLabel" },
                f:checkbox {
                    title = LOC "$$$/HdrBracketing/Settings/FixDate=Also fix the capture date",
                    value = bind "fixDate",
                },
            },
            f:row {
                f:static_text {
                    title = LOC "$$$/HdrBracketing/Settings/Log=Log file:",
                    alignment = "right",
                    width = LrView.share "hdrBracketingLabel",
                },
                f:push_button {
                    title = LOC "$$$/HdrBracketing/Settings/ShowLog=Show log file",
                    action = showLog,
                },
            },
        },
    }
end

return {
    sectionsForTopOfDialog = sectionsForTopOfDialog,
}
