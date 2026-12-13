--[[
    PluginInfoProvider.lua - settings shown in the Plug-in Manager:
    where ExifTool is, and whether the capture date is fixed too.

    Preferences (LrPrefs.prefsForPlugin):
        exiftoolPath  string, "" means "find it on the system"
        fixDate       boolean, nil reads as true
]]

local LrDialogs = import "LrDialogs"
local LrPrefs = import "LrPrefs"
local LrTasks = import "LrTasks"
local LrView = import "LrView"

local ExifTool = require "ExifTool"

local function refreshStatus(propertyTable, prefs)
    propertyTable.exiftoolStatus = LOC "$$$/HdrBracketing/Settings/Checking=Checking..."
    LrTasks.startAsyncTask(function()
        local exe = ExifTool.locate(prefs.exiftoolPath)
        if exe then
            propertyTable.exiftoolStatus = LOC("$$$/HdrBracketing/Settings/Found=ExifTool found: ^1", exe)
        else
            propertyTable.exiftoolStatus = LOC "$$$/HdrBracketing/Settings/NotFound=ExifTool not found"
        end
    end)
end

local function sectionsForTopOfDialog(f, propertyTable)
    local prefs = LrPrefs.prefsForPlugin()
    if prefs.exiftoolPath == nil then prefs.exiftoolPath = "" end
    if prefs.fixDate == nil then prefs.fixDate = true end

    refreshStatus(propertyTable, prefs)
    local bind = LrView.bind

    return {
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
                    width_in_chars = 40,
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
                    bind_to_object = propertyTable,
                    title = bind "exiftoolStatus",
                    width_in_chars = 50,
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
        },
    }
end

return {
    sectionsForTopOfDialog = sectionsForTopOfDialog,
}
