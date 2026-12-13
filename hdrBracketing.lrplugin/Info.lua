--[[
    HDR Bracketing - Lightroom Classic plugin.
    Fixes the EXIF of merged HDR DNG files so that they carry the exposure of the centre
    frame of their bracket sequence. Independent from the Piwigo publish service.
]]

return {
    LrSdkVersion = 6.0,
    LrSdkMinimumVersion = 6.0,
    LrToolkitIdentifier = "com.gotcha26.hdrbracketing",
    LrPluginName = LOC "$$$/HdrBracketing/PluginName=HDR Bracketing",
    LrPluginInfoProvider = "PluginInfoProvider.lua",
    LrLibraryMenuItems = {
        {
            title = LOC "$$$/HdrBracketing/Menu/FixExif=Fix EXIF of merged HDR photos",
            file = "FixHdrExif.lua",
        },
    },
    VERSION = { major=0, minor=1, revision=0 },
}
