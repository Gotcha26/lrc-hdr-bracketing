--[[
    LogFile.lua - where HdrBracketing.log is. The SDK does not give Lightroom's log folder,
    so the known ones are looked at.

    No Lightroom import here: this file is exercised by tests/lua/test_hdr_logfile.lua.

    system = { home, documents, isWindows, join(parent, child), exists(path) }
]]

local LogFile = {}

local NAME = "HdrBracketing.log"

-- The log folders, the one of the current Lightroom versions first.
function LogFile.folders(system)
    local function path(base, ...)
        for _, part in ipairs({ ... }) do base = system.join(base, part) end
        return base
    end
    local recent = system.isWindows
        and path(system.home, "AppData", "Local", "Adobe", "Lightroom", "Logs", "LrClassicLogs")
        or path(system.home, "Library", "Logs", "Adobe", "Lightroom", "LrClassicLogs")
    -- Before Lightroom Classic 14.
    return { recent, path(system.documents, "LrClassicLogs") }
end

-- The log file; before anything was logged, its folder; nil when no known folder exists.
function LogFile.find(system)
    local folders = LogFile.folders(system)
    for _, folder in ipairs(folders) do
        local file = system.join(folder, NAME)
        if system.exists(file) then return file end
    end
    for _, folder in ipairs(folders) do
        if system.exists(folder) then return folder end
    end
    return nil
end

return LogFile
