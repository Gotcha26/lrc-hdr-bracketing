--[[
    Tests for the caption of a merged HDR: wording and merge with the user's own caption.
    Run from the repository root:
        luajit tests/lua/test_hdr_caption.lua
    Caption.lua is pure Lua: no Lightroom stub is needed. The templates below are the French
    translations of TranslatedStrings_fr.txt.
]]

local Caption = dofile("hdrBracketing.lrplugin/Caption.lua")

local failures, total = 0, 0
local function check(name, got, expected)
    total = total + 1
    if got ~= expected then
        failures = failures + 1
        print(string.format("FAIL %s: expected %q, got %q", name, tostring(expected), tostring(got)))
    end
end

local FR = {
    lead = "Fusion HDR de ^1 vues", amplitude = "amplitude de +/- ^1 IL",
    duration = "en ^1 environ", underOneSecond = "en moins d'une seconde",
    seconds = "^1 s", minutes = "^1 min", minutesSeconds = "^1 min ^2 s",
}
local S = "Fusion HDR de 7 vues, amplitude de +/- 3 IL, en 2 s environ."

-- Wording -----------------------------------------------------------------------------
check("amplitude whole", Caption.amplitudeText(2.966), "3")
check("amplitude thirds", Caption.amplitudeText(1.3333), "1 1/3")
check("amplitude two thirds", Caption.amplitudeText(0.6667), "2/3")
check("amplitude 2 2/3", Caption.amplitudeText(2.6667), "2 2/3")
check("duration under a second", Caption.durationText(0.77, FR), "en moins d'une seconde")
check("duration just under a second is not rounded up", Caption.durationText(0.6, FR), "en moins d'une seconde")
check("duration seconds", Caption.durationText(1.98, FR), "en 2 s environ")
check("duration minutes", Caption.durationText(97.25, FR), "en 1 min 37 s environ")
check("duration round minutes", Caption.durationText(120.2, FR), "en 2 min environ")
check("sentence full",
    Caption.sentence({ count = 7, amplitude = 2.966, asymmetric = false, duration = 1.98 }, FR), S)
check("sentence asymmetric",
    Caption.sentence({ count = 7, amplitude = 2, asymmetric = true, duration = 97.25 }, FR),
    "Fusion HDR de 7 vues, amplitude de +/- 2 IL*, en 1 min 37 s environ.")
check("sentence without amplitude nor duration",
    Caption.sentence({ count = 5, asymmetric = false }, FR), "Fusion HDR de 5 vues.")
check("sentence: a % in a template is kept",
    Caption.sentence({ count = 3, asymmetric = false }, { lead = "^1 vues à 100 %" }), "3 vues à 100 %.")
check("marker", Caption.marker(FR), "Fusion HDR de ")

-- Merge with the existing caption --------------------------------------------------------
local M = "Fusion HDR de "
check("merge empty", Caption.merge("", S, M), S)
check("merge nil", Caption.merge(nil, S, M), S)
check("merge appends", Caption.merge("Le pont au matin", S, M), "Le pont au matin\n" .. S)
check("merge replaces its own line",
    Caption.merge("Le pont au matin\nFusion HDR de 5 vues.", S, M), "Le pont au matin\n" .. S)
check("merge is idempotent", Caption.merge(Caption.merge("Le pont", S, M), S, M), "Le pont\n" .. S)
check("merge keeps CRLF", Caption.merge("Ligne 1\r\nLigne 2\r\n\r\n", S, M), "Ligne 1\r\nLigne 2\r\n" .. S)
check("merge only its own lines",
    Caption.merge("Fusion HDR de 7 vues.\nUn HDR réussi", S, M), "Un HDR réussi\n" .. S)
check("merge keeps blank lines inside the user's text",
    Caption.merge("Paragraphe 1\n\nParagraphe 2", S, M), "Paragraphe 1\n\nParagraphe 2\n" .. S)
check("merge with mixed line separators replaces its own line",
    Caption.merge("a\r\nb\nFusion HDR de 5 vues.", S, M), "a\r\nb\r\n" .. S)
check("merge with an empty marker removes nothing", Caption.merge("Le pont", S, ""), "Le pont\n" .. S)

print(string.format("%d/%d passed", total - failures, total))
if failures > 0 then os.exit(1) end
