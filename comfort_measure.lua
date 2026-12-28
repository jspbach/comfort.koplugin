-- Measures a font by drawing a few letters and looking at the ink, so that every font has numbers, also the ones nobody
-- wrote a card for. Takes a few milliseconds, once per font. The words for the numbers are explained in
-- lessons/typefaces.md.
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local TextWidget = require("ui/widget/textwidget")
local util = require("ffi/util")
local T = require("ffi/util").template
local _ = require("gettext")

---What was measured in a font. Everything but `dark` is a part of the letter size: 0.5 is half of it.
---
---    top of d    -----------------|---------
---                                 |            rise
---    top of x    ---\ /-----/---\|---|---\--
---                    X      |    |   |    |    x
---    foot of x   ---/ \-----\---/|---|---/--
---                                     |        drop
---    foot of p   ---------------------|-----
---
---@class FontMeasures
---@field x number
---@field rise number
---@field drop number
---@field width number  the average width of a letter in a sentence, spaces included
---@field thick number  the stroke at the side of an o
---@field thin number   the stroke at the top of an o
---@field dark number   how much of a line, as high as an x, is ink: 0 none, 1 all black

---Some text drawn as black on white, with the box around its ink. The box is nil if there is none.
---@class Ink
---@field w number      pixels, how far the text moves the next letter
---@field dark number   all ink together, in black pixels; a grey one counts in part
---@field top? number   the first and last row, and the first and last column, with a pixel that is more black than white
---@field bottom? number
---@field left? number
---@field right? number
---@field shade fun(x: number, y: number): number  how dark a pixel is: 0 white, 1 black; 0 outside the picture
---@field bb BlitBuffer  the picture; whoever asked for it must free it

---@class Measure
local Measure = {}
local SIZE = 60 -- units, big enough that one pixel is about 1% of the letter size
local SAMPLE = "the quick brown fox jumps over a lazy dog and then rests by the old stone wall"
local kept = {} -- answers by font, until KOReader restarts; false: it can't be measured

---Draws some text and looks at every pixel.
---@param face table   KOReader's font at a size
---@param text string
---@return Ink
local function draw(face, text)
    local side_margin = 4 -- pixels: some letters reach out of their own width
    local widget = TextWidget:new({ text = text, face = face, padding = 0 })
    local size = widget:getSize()
    local bb = Blitbuffer.new(size.w + 2 * side_margin, size.h, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    widget:paintTo(bb, side_margin, 0)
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

---How thick a stroke is. Walks from a point in one direction, adds up the ink, and stops behind the stroke. Grey pixels count in part,
---so the answer is finer than a pixel.
---@param ink Ink
---@param x number       where to start: a few pixels before the stroke
---@param y number
---@param step_x number  the direction: 1, 0 goes right, 0, 1 goes down
---@param step_y number
---@return number        pixels; next to nothing if no stroke begins within the first six
local function stroke(ink, x, y, step_x, step_y)
    local sum, inside = 0, false
    for walked = 1, SIZE do
        local dark = ink.shade(x, y)
        if inside and dark < 0.1 or not inside and walked > 6 then
            break
        end
        inside, sum = inside or dark >= 0.5, sum + dark
        x, y = x + step_x, y + step_y
    end
    return sum
end

---Finds the ordinary weight of a font. A variable font holds many weights and opens at the first, which can be hairline thin.
---@param path string    the font's file
---@param index? number  which font in the file, from 0
---@return number index  what to open the file with; the same index if the font has no weight called Regular or can't be opened
function Measure.regular(path, index)
    index = index or 0
    local key = "regular" .. path .. index
    if kept[key] == nil then
        kept[key] = index
        pcall(function()
            local ffi, bit = require("ffi"), require("bit")
            ---FreeType's own data about a font.
            local function face(face_index) return Font:getFace(path, SIZE, face_index).ftsize.face end
            -- FreeType keeps two numbers in one. In `style_flags`, the upper 16 bits say how many named weights there are.
            -- In a face index, they say which of them to open, from 1.
            for weight = 1, tonumber(bit.rshift(tonumber(face(index).style_flags), 16)) do
                local instance = index + bit.lshift(weight, 16)
                if ffi.string(face(instance).style_name) == "Regular" then
                    kept[key] = instance
                    break
                end
            end
        end)
    end
    return kept[key]
end

---Whether a font is variable, and how many named weights and widths are in it.
---@param path string    the font's file
---@param index? number  which font in the file, from 0
---@return boolean variable  false also if the font can't be opened
---@return number named      0 if it isn't variable
function Measure.variable(path, index)
    local ok, yes, named = pcall(function()
        local bit = require("bit")
        local face = Font:getFace(path, SIZE, index or 0).ftsize.face
        -- 256 is FreeType's flag for a variable font; for the second number see Measure.regular
        return bit.band(tonumber(face.face_flags), 256) ~= 0, bit.rshift(tonumber(face.style_flags), 16)
    end)
    return ok and yes or false, ok and yes and tonumber(named) or 0
end

---Whether a font has the letters of a text. Looks at the first eight that count: spaces don't, and in a text with other letters plain
---English ones don't either, since nearly every font has them.
---@param path string    the font's file
---@param index? number  which font in the file, from 0
---@param text string    UTF-8
---@return boolean       false also if the font can't be opened or no letter counts
function Measure.covers(path, index, text)
    local ok, yes = pcall(function()
        local size, seen = Font:getFace(path, SIZE, index or 0).ftsize, 0
        -- any byte above 127: every letter beyond plain English has some. "straße" has, "street" hasn't.
        local english = not text:find("[\128-\255]")
        -- one letter at a time, as UTF-8 stores it: a first byte and all that continue it. "aß" gives "a", then "ß" (two bytes).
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

-- ============================================================================
-- CORE: What is measured in a font
--
-- Four letters and a sentence say it all: x, d and p give the heights, o the strokes, the sentence the width and the darkness.
-- A new number is made here, described in FontMeasures, and gets its word in Measure.words. The numbers of the font cards in lessons/
-- are compared with these, so a change here also changes which cards are near a font.
-- ============================================================================

---Measures a font, at its Regular weight. The first time takes some milliseconds; after that the answer is kept.
---@param path string     the font's file
---@param index? number   which font in the file, from 0
---@return FontMeasures?  nil if the font can't be opened or draws nothing for these letters. The same table each time: don't change it.
function Measure.font(path, index)
    local key = path .. (index or 0)
    if kept[key] ~= nil then
        return kept[key] or nil
    end
    local ok, found = pcall(function()
        local face = Font:getFace(path, SIZE, Measure.regular(path, index))
        local letter_size = face.size -- pixels
        local letter_x, letter_d, letter_p, letter_o =
            draw(face, "x"), draw(face, "d"), draw(face, "p"), draw(face, "o")
        local line = draw(face, SAMPLE)
        local x_height = letter_x.bottom - letter_x.top + 1
        -- the middle of the o. From two pixels outside it, one walk goes right through its left side, one goes down through its top.
        local middle_y = math.floor((letter_o.top + letter_o.bottom) / 2)
        local middle_x = math.floor((letter_o.left + letter_o.right) / 2)
        local side_stroke = stroke(letter_o, letter_o.left - 2, middle_y, 1, 0)
        local top_stroke = stroke(letter_o, middle_x, letter_o.top - 2, 0, 1)
        local result = {
            x = x_height / letter_size,
            rise = (letter_x.top - letter_d.top) / letter_size,
            drop = (letter_p.bottom - letter_x.bottom) / letter_size,
            width = line.w / #SAMPLE / letter_size,
            thick = side_stroke / letter_size,
            thin = top_stroke / letter_size,
            dark = line.dark / (line.w * x_height),
        }
        for _i, ink in ipairs({ letter_x, letter_d, letter_p, letter_o, line }) do
            ink.bb:free()
        end
        return result
    end)
    kept[key] = ok and found or false
    return kept[key] or nil
end

-- ============================================================================
-- CORE: Which word a number gets
--
-- Each number has two limits: below the first it gets the first word, above the second the last, between them the one in the middle.
-- To call a font wide or dark sooner or later, change the limits in Measure.words.
-- ============================================================================

---The word for a number.
local function word(value, low, high, small, medium, large)
    return value < low and small or value > high and large or medium
end

---The measurements in words, as a font's card shows them.
---@param measured FontMeasures
---@return string[][] rows  each { name, number, word }, translated: { "Width", "43% a letter", "medium" }
function Measure.words(measured)
    local percent = function(value) return math.floor(value * 100 + 0.5) .. "%" end
    -- how many times thicker the thick stroke is than the thin one
    local contrast = measured.thin > 0 and measured.thick / measured.thin or 1
    -- how far tall and hanging letters reach beyond the x together, compared with the x
    local reach = (measured.rise + measured.drop) / measured.x
    return {
        {
            _("x-height"),
            percent(measured.x),
            word(measured.x, 0.44, 0.5, _("low, looks small"), _("medium"), _("tall, looks big")),
        },
        {
            _("Reach"),
            T(_("%1 of the x-height"), percent(reach)),
            word(reach, 0.9, 1.15, _("compact"), _("medium"), _("flies high and low")),
        },
        {
            _("Width"),
            T(_("%1 a letter"), percent(measured.width)),
            word(measured.width, 0.41, 0.46, _("narrow"), _("medium"), _("wide")),
        },
        {
            _("Stroke"),
            T(_("%1 thick, %2 thin"), ("%.1f%%"):format(measured.thick * 100), ("%.1f%%"):format(measured.thin * 100)),
            word(contrast, 1.5, 2.6, _("even"), _("some contrast"), _("sharp contrast")),
        },
        {
            _("Darkness"),
            percent(measured.dark),
            word(measured.dark, 0.34, 0.38, _("light, can look grey"), _("medium"), _("dark, sturdy")),
        },
    }
end

return Measure
