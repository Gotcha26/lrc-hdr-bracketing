--[[
    Caption.lua - the sentence written in the caption of a merged HDR DNG, such as
        "Fusion HDR de 7 vues, amplitude de +/- 3 IL, en 2 s environ."
    and its merge with the caption the user already wrote.

    Pure Lua, no Lightroom import: the templates ("words") come from the caller, translated
    with LOC, and ^1 / ^2 mark where the values go. Covered by tests/lua/test_hdr_caption.lua.

    words = { lead, amplitude, duration, underOneSecond, seconds, minutes, minutesSeconds }
    summary = { count, amplitude, asymmetric, duration }   -- from Bracket.summary
]]

local Caption = {}

-- Replaces ^1 and ^2. A function as replacement: a "%" in a value is not a pattern escape.
local function fill(template, a, b)
    local values = { ["1"] = a, ["2"] = b }
    return (template:gsub("%^([12])", function(n) return tostring(values[n] or "") end))
end

-- Range in EV, rounded to the nearest third: "3", "1 1/3", "2/3".
function Caption.amplitudeText(ev)
    local thirds = math.floor(ev * 3 + 0.5)
    local whole, rest = math.floor(thirds / 3), thirds % 3
    if rest == 0 then
        return tostring(whole)
    end
    local fraction = rest .. "/3"
    return whole == 0 and fraction or (whole .. " " .. fraction)
end

-- Duration rounded to the second; under one second (before rounding), a fixed expression.
function Caption.durationText(seconds, words)
    if seconds < 1 then
        return words.underOneSecond
    end
    local total = math.floor(seconds + 0.5)
    local text
    if total < 60 then
        text = fill(words.seconds, total)
    elseif total % 60 == 0 then
        text = fill(words.minutes, total / 60)
    else
        text = fill(words.minutesSeconds, math.floor(total / 60), total % 60)
    end
    return fill(words.duration, text)
end

function Caption.sentence(summary, words)
    local parts = { fill(words.lead, summary.count) }
    if summary.amplitude then
        parts[#parts + 1] = fill(words.amplitude, Caption.amplitudeText(summary.amplitude))
            .. (summary.asymmetric and "*" or "")
    end
    if summary.duration then
        parts[#parts + 1] = Caption.durationText(summary.duration, words)
    end
    return table.concat(parts, ", ") .. "."
end

-- The start of the sentence, which tells the plugin's line apart from the user's text.
function Caption.marker(words)
    return (words.lead:match("^(.-)%^1")) or words.lead
end

-- The user's caption without the plugin's previous line, then the sentence on a line of its
-- own. Lines are split on any separator (\r\n, \r or \n, even mixed), and joined again with
-- the first one met in the user's text.
function Caption.merge(existing, sentence, marker)
    if not existing or existing == "" then
        return sentence
    end
    local separator = existing:match("\r\n?") or existing:match("\n") or "\n"
    local kept = {}
    local normalised = existing:gsub("\r\n?", "\n")
    for line in (normalised .. "\n"):gmatch("(.-)\n") do
        if marker == "" or line:sub(1, #marker) ~= marker then
            kept[#kept + 1] = line
        end
    end
    while #kept > 0 and kept[#kept]:match("^%s*$") do
        kept[#kept] = nil
    end
    if #kept == 0 then
        return sentence
    end
    return table.concat(kept, separator) .. separator .. sentence
end

return Caption
