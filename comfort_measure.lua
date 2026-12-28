-- Measures a font by drawing a few letters and looking at the ink, so that every font has numbers, also the ones nobody
-- wrote a card for. Takes a few milliseconds, once per font. The words for the numbers are explained in
-- lessons/typefaces.md.
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local TextWidget = require("ui/widget/textwidget")
local util = require("ffi/util")
local T = require("ffi/util").template
local _ = require("gettext")

local Measure = {}
local SIZE = 60 -- big enough that one pixel is about 1% of the letter size
local SAMPLE = "the quick brown fox jumps over a lazy dog and then rests by the old stone wall"
local kept = {}

-- The ink of a text: { top, bottom, left, right, w = advance, shade(x, y) = 0 white to 1 black }
local function draw(face, text)
    local widget = TextWidget:new({ text = text, face = face, padding = 0 })
    local size = widget:getSize()
    local bb = Blitbuffer.new(size.w + 8, size.h, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    widget:paintTo(bb, 4, 0)
    widget:free()
    local ink = { w = size.w, dark = 0, bb = bb }
    local width, height = bb:getWidth(), bb:getHeight()
    function ink.shade(x, y)
        local inside = x >= 0 and y >= 0 and x < width and y < height
        return inside and 1 - bb:getPixel(x, y):getColor8().a / 255 or 0
    end
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local shade = ink.shade(x, y)
            if shade > 0 then
                ink.dark = ink.dark + shade
                if shade > 0.5 then
                    ink.top, ink.bottom = ink.top or y, y
                    ink.left, ink.right = math.min(ink.left or x, x), math.max(ink.right or x, x)
                end
            end
        end
    end
    return ink
end

-- How thick the stroke is that starts within the first few pixels from x, y in a direction. Grey pixels count in part, so
-- the answer is finer than a pixel.
local function stroke(ink, x, y, dx, dy)
    local sum, inside = 0, false
    for i = 1, SIZE do
        local dark = ink.shade(x, y)
        if inside and dark < 0.1 or not inside and i > 6 then
            break
        end
        inside, sum = inside or dark >= 0.5, sum + dark
        x, y = x + dx, y + dy
    end
    return sum
end

-- A variable font holds many weights and opens at the first, which can be hairline thin. FreeType takes the number of a
-- named weight in the upper half of the face index: find the one called Regular.
function Measure.regular(path, index)
    index = index or 0
    local key = "regular" .. path .. index
    if kept[key] == nil then
        kept[key] = index
        pcall(function()
            local ffi, bit = require("ffi"), require("bit")
            local function face(i) return Font:getFace(path, SIZE, i).ftsize.face end
            for n = 1, tonumber(bit.rshift(tonumber(face(index).style_flags), 16)) do
                local instance = index + bit.lshift(n, 16)
                if ffi.string(face(instance).style_name) == "Regular" then
                    kept[key] = instance
                    break
                end
            end
        end)
    end
    return kept[key]
end

-- Is this a variable font, and how many named weights and widths are in it? Asks FreeType: bit 8 of the face's flags.
function Measure.variable(path, index)
    local ok, yes, named = pcall(function()
        local bit = require("bit")
        local face = Font:getFace(path, SIZE, index or 0).ftsize.face
        return bit.band(tonumber(face.face_flags), 256) ~= 0, bit.rshift(tonumber(face.style_flags), 16)
    end)
    return ok and yes or false, ok and yes and tonumber(named) or 0
end

-- Does the font have these letters? Looks at the first eight that aren't spaces or plain English.
function Measure.covers(path, index, text)
    local ok, yes = pcall(function()
        local size, seen = Font:getFace(path, SIZE, index or 0).ftsize, 0
        local english = not text:find("[\128-\255]")
        for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            if char ~= " " and (#char > 1 or english) then
                if not size:hasGlyph(util.utf8charcode(char)) then
                    return false
                end
                seen = seen + 1
                if seen == 8 then
                    return true
                end
            end
        end
        return seen > 0
    end)
    return ok and yes or false
end

-- All in parts of the letter size: { x, rise, drop, width, thick, thin, dark }, or nothing if the font has no such letters.
function Measure.font(path, index)
    local key = path .. (index or 0)
    if kept[key] ~= nil then
        return kept[key] or nil
    end
    local ok, found = pcall(function()
        local face = Font:getFace(path, SIZE, Measure.regular(path, index))
        local em = face.size
        local x, d, p, o = draw(face, "x"), draw(face, "d"), draw(face, "p"), draw(face, "o")
        local line = draw(face, SAMPLE)
        local height = x.bottom - x.top + 1
        local middle, across = math.floor((o.top + o.bottom) / 2), math.floor((o.left + o.right) / 2)
        local result = {
            x = height / em,
            rise = (x.top - d.top) / em,
            drop = (p.bottom - x.bottom) / em,
            width = line.w / #SAMPLE / em,
            thick = stroke(o, o.left - 2, middle, 1, 0) / em,
            thin = stroke(o, across, o.top - 2, 0, 1) / em,
            dark = line.dark / (line.w * height),
        }
        for _i, ink in ipairs({ x, d, p, o, line }) do
            ink.bb:free()
        end
        return result
    end)
    kept[key] = ok and found or false
    return kept[key] or nil
end

-- The word for a number: below the first limit, between them, above the second.
local function word(value, low, high, small, medium, large)
    return value < low and small or value > high and large or medium
end

-- What a font card shows: { { name, number, word } }.
function Measure.words(m)
    local percent = function(value) return math.floor(value * 100 + 0.5) .. "%" end
    local contrast = m.thin > 0 and m.thick / m.thin or 1
    local reach = (m.rise + m.drop) / m.x
    return {
        { _("x-height"), percent(m.x), word(m.x, 0.44, 0.5, _("low, looks small"), _("medium"), _("tall, looks big")) },
        {
            _("Reach"),
            T(_("%1 of the x-height"), percent(reach)),
            word(reach, 0.9, 1.15, _("compact"), _("medium"), _("flies high and low")),
        },
        {
            _("Width"),
            T(_("%1 a letter"), percent(m.width)),
            word(m.width, 0.41, 0.46, _("narrow"), _("medium"), _("wide")),
        },
        {
            _("Stroke"),
            T(_("%1 thick, %2 thin"), ("%.1f%%"):format(m.thick * 100), ("%.1f%%"):format(m.thin * 100)),
            word(contrast, 1.5, 2.6, _("even"), _("some contrast"), _("sharp contrast")),
        },
        {
            _("Darkness"),
            percent(m.dark),
            word(m.dark, 0.34, 0.38, _("light, can look grey"), _("medium"), _("dark, sturdy")),
        },
    }
end

return Measure
