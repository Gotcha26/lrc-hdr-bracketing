--[[
    HDR Bracketing - Lightroom Classic plugin.
    Fixes the EXIF of merged HDR DNG files so that they carry the exposure of the centre
    frame of their bracket sequence, and stacks bracket sequences with that frame on top.
    Independent from the Piwigo publish service.
]]

return {
    LrSdkVersion = 6.0,
    LrSdkMinimumVersion = 6.0,
    LrToolkitIdentifier = "com.gotcha26.hdrbracketing",
    LrPluginName = LOC "$$$/HdrBracketing/PluginName=HDR Bracketing",
    LrPluginInfoProvider = "PluginInfoProvider.lua",
    LrLibraryMenuItems = {
        -- Order of the workflow: stack first, merge by hand, then fix the merged DNG.
        {
            title = LOC "$$$/HdrBracketing/Menu/Stack=Stack bracket sequences",
            file = "StackSequences.lua",
        },
        {
            title = LOC "$$$/HdrBracketing/Menu/FixExif=Fix EXIF of merged HDR photos",
            file = "FixHdrExif.lua",
        },
        {
            title = LOC "$$$/HdrBracketing/Menu/SelectNext=Select next bracket sequence",
            file = "SelectNextSequence.lua",
        },
    },
    -- 0.0.0 marks a development build; release.yml injects the release tag version.
    VERSION = { major=0, minor=0, revision=0 },
}
