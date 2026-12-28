-- Shared by every part: settings, safety, and one set of sizes, buttons and cards. No timers anywhere.
--
-- Two kinds of length go through this file. A *unit* is a design unit, which Kit.scale turns into pixels for this screen. A *pixel* is
-- used where a size comes from the screen or from a widget. Each function below says which one it wants.
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local T = require("ffi/util").template
local _ = require("gettext")
local logger = require("logger")
local Screen = Device.screen

---A colour of KOReader's screen buffer: a grey (Color8) or a real colour (ColorRGB32).
---@alias Color any

---A touch, as KOReader reports it.
---@class Gesture
---@field ges string            "tap", "hold", "pan", "swipe" and so on
---@field pos Rectangle         where: for a drag, where the finger is now; for a swipe, where it began
---@field relative? { x: number, y: number }  how far a drag has come, in pixels
---@field direction? string     of a drag or a swipe: "north", "east", "northeast" and so on

---A rectangle on the screen, in pixels: KOReader's Geom.
---@class Rectangle
---@field x number
---@field y number
---@field w number
---@field h number

---@class Kit
---@field dir string           the plugin's folder, without a slash at the end
---@field edition table        what comfort_edition.lua says: { id, version, strays }
---@field typographer boolean  true in the Typographer edition
---@field off table<string, string>  the parts that are off until KOReader restarts, each with the reason
---@field gone? boolean        true once Comfort is uninstalled, until KOReader restarts: every part is off and no setting is written
local Kit = {}
-- from the path of this file, "@plugins/comfort.koplugin/src/shared/comfort_kit.lua", what is before "/src": "plugins/comfort.koplugin"
Kit.dir = debug.getinfo(1, "S").source:match("^@(.*)/src/shared/[^/]*$")

---Turns design units into pixels for this screen.
---@param units number
---@return number pixels  a whole number
function Kit.scale(units) return Screen:scaleBySize(units) end
local scale = Kit.scale

Kit.edition = require("src/config/comfort_edition")
Kit.typographer = Kit.edition.id == "typographer"

Kit.WHITE, Kit.BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
-- GREY is for text that matters less, HAIR for thin lines
Kit.GREY, Kit.HAIR =
    Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_DARK_GRAY, Blitbuffer.COLOR_GRAY_B or Blitbuffer.COLOR_LIGHT_GRAY
Kit.SHADE = Blitbuffer.COLOR_GRAY_E -- behind the current row
Kit.CELL = 46 -- units: the side of a touch target
Kit.ICON = 25 -- units: the side of an icon

-- ---- settings ----------------------------------------------------------

---All of Comfort's settings: one table in KOReader's settings, under "comfort".
---@return table  an empty one, not yet stored, if there is none or something else is in its place
local function settings()
    local stored = G_reader_settings:readSetting("comfort")
    return type(stored) == "table" and stored or {}
end

---Reads one of Comfort's settings.
---A table that comes back is the stored one, not a copy. Whoever changes it must hand it to Kit.set. The default is not stored.
---@param key string
---@param default any  what to return if the setting isn't there. A stored `false` counts as there.
---@return any
function Kit.get(key, default)
    local stored = settings()
    if stored[key] == nil then
        return default
    end
    return stored[key]
end

---Stores one of Comfort's settings. Does nothing after an uninstall (`Kit.gone`), so that no new trace is left.
---@param key string
---@param value any  what KOReader can write to a settings file; nil removes the setting
function Kit.set(key, value)
    if Kit.gone then
        return
    end
    local stored = settings()
    stored[key] = value
    G_reader_settings:saveSetting("comfort", stored)
end

-- ============================================================================
-- CORE: When a part is on, and what happens when it fails
--
-- A part is one feature with its own switch: "pin", "toc", "dict". It names the KOReader functions it needs. If one is missing, or if
-- the part ever raises an error, the part is off until KOReader restarts and KOReader's own screen is used instead.
-- To change what turns a part off, or what the reader sees then, start here.
-- ============================================================================

Kit.off = {}

---Turns a part off if this KOReader lacks a function that the part relies on. Call it when the part's file is loaded.
---@param key string         the part
---@param class table        the KOReader module that should have the functions
---@param class_name string  its name, for the reason
---@param ... string         the names of the functions
function Kit.needs(key, class, class_name, ...)
    for _i, name in ipairs({ ... }) do
        if type(class) ~= "table" or type(class[name]) ~= "function" then
            Kit.fail(key, "this KOReader has no " .. class_name .. "." .. name)
        end
    end
end

---Turns a part off until KOReader restarts, and writes the reason to the log. Only the first reason is kept.
---@param key string  the part
---@param err any     the reason: a text or whatever `error` was given
function Kit.fail(key, err)
    if Kit.off[key] then
        return
    end
    Kit.off[key] = tostring(err)
    logger.warn("Comfort:", key, "is off until restart:", err)
end

---Whether a part may run: not uninstalled, not failed, and not switched off by the reader. A part is on unless the reader says no.
---@param key string  the part
---@return boolean
function Kit.on(key) return not Kit.gone and not Kit.off[key] and Kit.get(key, true) end

---Calls a function so that an error in it can't reach KOReader. An error turns the part off.
---It doesn't ask Kit.on first: that is up to the caller.
---@param key string  the part
---@param f function
---@param ... any     its arguments
---@return boolean ok  false after an error
---@return any ...     what the function returned, or the error. A nil at the very end is dropped.
function Kit.try(key, f, ...)
    local results = { pcall(f, ...) }
    if not results[1] then
        Kit.fail(key, results[2])
    end
    return unpack(results, 1, table.maxn(results))
end

---Puts a function of ours in the place of one of KOReader's. KOReader's own runs instead when the part is off, and also when ours
---raises an error, even if ours had done half its work by then.
---Does nothing if KOReader has no such function; name it in Kit.needs too, so that the reader learns why the part is off.
---@param class table   the KOReader module
---@param method string  the name of the function in it
---@param key string     the part
---@param mine fun(original: function, self: table, ...): any  gets KOReader's function first, then what KOReader passes. Its results
---                      go back to KOReader; a nil at the very end is dropped.
function Kit.replace(class, method, key, mine)
    local original = class[method]
    if type(original) ~= "function" then
        return
    end
    class[method] = function(self, ...)
        if Kit.on(key) then
            local results = { Kit.try(key, mine, original, self, ...) }
            if results[1] then
                return unpack(results, 2, table.maxn(results))
            end
        end
        return original(self, ...)
    end
end

---Makes a window that can't draw close itself instead of taking KOReader down. Call it once, after the class has its `paintTo`.
---The window's own fields decide the rest: `part` is the part to turn off if it isn't `key`, and the keyboard of `input` is closed too.
---After a failure the window has `broken` set and draws nothing more.
---@param class table  the window's class
---@param key string   the part it belongs to
function Kit.safePaint(class, key)
    local paint = class.paintTo
    function class:paintTo(...)
        if self.broken then
            return
        end
        if not Kit.try(self.part or key, paint, self, ...) then
            self.broken = true
            UIManager:nextTick(function() -- not now: KOReader is still going through its windows to draw them
                if self.input then
                    pcall(self.input.onCloseKeyboard, self.input)
                end
                UIManager:close(self)
            end)
        end
    end
end

-- ---- fonts -------------------------------------------------------------

---KOReader's own font, for everything that isn't text from the book.
---@param size number  units
---@return table face  for a text widget
function Kit.ui(size) return Font:getFace("cfont", size) end

---The font of the open book, for text that comes from it.
---@param ui ReaderUI
---@param size number  units
---@return table face  for a text widget; KOReader's own font if the book has none (a PDF) or it can't be opened
function Kit.book(ui, size)
    local ok, face = pcall(function()
        local cre = require("document/credocument"):engineInit()
        return Font:getFace(cre.getFontFaceFilenameAndFaceIndex(ui.font.font_face, false, false), size)
    end)
    return ok and face or Kit.ui(size)
end

---The CSS that gives an HTML view a font under the name 'Book', with its real bold and italic.
---Not protected: an error in the book's engine reaches the caller.
---@param name string  the font's name as KOReader lists it, for example "Noto Serif"
---@return string css  @font-face lines. A style that the font has no file for is left out.
function Kit.fontCss(name)
    local cre, css, seen = require("document/credocument"):engineInit(), {}, {}
    for i = 1, 4 do -- regular, italic, bold, bold italic
        local bold, italic = i >= 3, i % 2 == 0
        local path = cre.getFontFaceFilenameAndFaceIndex(name, bold, italic)
        if path and not seen[path] then
            seen[path] = true
            css[#css + 1] = ("@font-face{font-family:'Book';src:url('%s')%s%s}"):format(
                path,
                bold and ";font-weight:bold" or "",
                italic and ";font-style:italic" or ""
            )
        end
    end
    return table.concat(css, "\n") .. "\n"
end

---@class TextOptions
---@field face? table       a font from Kit.book; its size counts, not `size`
---@field bold? boolean
---@field color? Color      black if missing
---@field max_width? number  pixels; a longer text ends in "…"
---@field auto_direction? boolean  lets the text itself decide whether it runs from right to left

---One line of text.
---@param text string
---@param size? number  units, 16 if missing
---@param opt? TextOptions
---@return Widget
function Kit.text(text, size, opt)
    opt = opt or {}
    return TextWidget:new({
        text = text,
        face = opt.face or Kit.ui(size or 16),
        bold = opt.bold or false,
        fgcolor = opt.color or Kit.BLACK,
        max_width = opt.max_width,
        auto_para_direction = opt.auto_direction,
    })
end

-- ---- book helpers ------------------------------------------------------

---The first number for which a question is answered with yes. It halves the range each time, so it asks about log2(count) questions.
---Everything in a book is in page order, so this is how the plugin finds "the first one at or after this page" everywhere.
---The answers must run no, no, yes, yes: once yes, always yes. Otherwise the result means nothing.
---@param count number  how many there are; the numbers go from 1 to count
---@param test fun(number: number): boolean
---@return number  count + 1 if the answer is always no
function Kit.firstWhere(count, test)
    local low, high = 1, count + 1
    while low < high do
        local middle = math.floor((low + high) / 2)
        if test(middle) then
            high = middle
        else
            low = middle + 1
        end
    end
    return low
end

---A colour that the reader left on a page, with a highlight or a bookmark.
---@class Mark
---@field page number
---@field slot string  KOReader's id of the colour, or "none" for a bookmark without one
---@field color Color  what to paint; black for "none"

---Where the reader left colour in the open book.
---@param ui ReaderUI
---@return Mark[]  in page order, each colour once per page
function Kit.marks(ui)
    local marks, seen = {}, {}
    for _i, annotation in ipairs(ui.annotation.annotations) do
        -- only highlights have a `drawer`; one without a colour of its own is drawn in KOReader's default colour
        local slot = annotation.drawer and (annotation.color or ui.view.highlight.saved_color)
            or annotation.comfort_color
            or "none"
        local page = ui.bookmark:getBookmarkPageNumber(annotation)
        if page and not seen[page .. slot] then
            seen[page .. slot] = true
            local color = slot ~= "none" and ui.highlight:getHighlightColor(slot) or Kit.BLACK
            marks[#marks + 1] = { page = page, slot = slot, color = color }
        end
    end
    table.sort(marks, function(one, other) return one.page < other.page end)
    return marks
end

---The marks on a range of pages, for example a chapter.
---@param marks Mark[]  in page order, as Kit.marks returns them
---@param first number  the first page that counts
---@param last number   the last page that counts
---@return Mark[]       a new list, empty if there are none
function Kit.marksWithin(marks, first, last)
    local found = {}
    for i = Kit.firstWhere(#marks, function(index) return marks[index].page >= first end), #marks do
        if marks[i].page > last then
            break
        end
        found[#found + 1] = marks[i]
    end
    return found
end

---The page number a reader expects: the printed one if the book has it and KOReader shows it.
---@param ui ReaderUI
---@param page number  the page as KOReader counts
---@return string      the page as KOReader counts if the printed one can't be found
function Kit.pageLabel(ui, page)
    local ok, label = pcall(function()
        local printed = ui.pagemap and ui.pagemap:wantsPageLabels() -- only then is the exact place needed: it is slow
        return ui.annotation:getPageRef(printed and ui.document:getPageXPointer(page) or page, page)
    end)
    return tostring(ok and label or page)
end

---"Page 48", with the number from Kit.pageLabel.
---@param ui ReaderUI
---@param page number  the page as KOReader counts
---@return string
function Kit.pageText(ui, page) return T(_("Page %1"), Kit.pageLabel(ui, page)) end

---Every touch zone registered so far. A new zone that names them all in its `overrides` is asked before any of them.
---Call it when the new zone is made: zones registered later are not in the list.
---@param ui ReaderUI
---@return string[] ids  in no order
function Kit.allZones(ui)
    local ids = {}
    for id in pairs(ui._zones or {}) do
        ids[#ids + 1] = id
    end
    return ids
end

---What an annotation is. A note is a highlight with words of the reader's own.
---@param annotation table  one of KOReader's
---@return "bookmark"|"note"|"highlight"
function Kit.kind(annotation) return not annotation.drawer and "bookmark" or annotation.note and "note" or "highlight" end

-- ---- small parts -------------------------------------------------------

---An empty space from side to side, between things in a row.
---@param width number  units
---@return Widget
function Kit.gap(width) return HorizontalSpan:new({ width = scale(width) }) end

---An empty space from top to bottom, between things in a column.
---@param height number  units
---@return Widget
function Kit.vgap(height) return VerticalSpan:new({ width = scale(height) }) end

---A thin line from side to side.
---@param width number  pixels
---@param color? Color  light grey if missing
---@return Widget
function Kit.hline(width, color)
    return LineWidget:new({ background = color or Kit.HAIR, dimen = Geom:new({ w = width, h = scale(1) }) })
end

---A box of a fixed size with something in its middle.
---@param w number  pixels
---@param h number  pixels
---@param child Widget
---@return Widget
function Kit.box(w, h, child) return CenterContainer:new({ dimen = Geom:new({ w = w, h = h }), child }) end

---A thin upright line between the buttons of a row, with some space on both sides. It is as high as a button.
---@param height? number  units, how long the line itself is; 26 if missing
---@return Widget
function Kit.vline(height)
    return Kit.box(
        scale(17),
        scale(Kit.CELL),
        LineWidget:new({ background = Kit.HAIR, dimen = Geom:new({ w = scale(1), h = scale(height or 26) }) })
    )
end

---One of the pictures in icons/.
---@param name string   the file's name without ".svg"
---@param size? number  units, its side; Kit.ICON if missing
---@return Widget
function Kit.icon(name, size)
    return ImageWidget:new({
        file = Kit.dir .. "/src/icons/" .. name .. ".svg",
        width = scale(size or Kit.ICON),
        height = scale(size or Kit.ICON),
        alpha = true,
        is_icon = true,
    })
end

---Paints a rectangle in a grey or in a real colour. KOReader has a function for each.
---@param bb BlitBuffer  what to draw on
---@param x number       pixels, like the other three
---@param y number
---@param w number
---@param h number
---@param color Color
function Kit.fill(bb, x, y, w, h, color)
    if Blitbuffer.isColor8(color) then
        bb:paintRect(x, y, w, h, color)
    else
        bb:paintRectRGB32(x, y, w, h, color)
    end
end

---Paints a filled circle in a grey or in a real colour.
---@param bb BlitBuffer  what to draw on
---@param left number    pixels, like the other two
---@param top number
---@param diameter number
---@param color Color
local function paintDisc(bb, left, top, diameter, color)
    local radius = math.floor(diameter / 2)
    if Blitbuffer.isColor8(color) then
        bb:paintRoundedRect(left, top, diameter, diameter, color, radius)
    else
        bb:paintRoundedRectRGB32(left, top, diameter, diameter, color, radius)
    end
end

---Says what something is and what it does, in a card beside it. This is what a long press on a button shows.
---Does nothing if there are no words for it.
---@param name string       the button's name, already translated
---@param help? string      the words; if missing, those in comfort_help.lua under that name
---@param dimen? Rectangle  what the card explains; without it the card goes to the bottom of the screen
function Kit.explain(name, help, dimen)
    help = help or require("src/config/comfort_help")[name]
    if not help then
        return
    end
    Kit.try("help", function()
        local face, card = Kit.ui(15), nil
        local text = VerticalGroup:new({
            align = "left",
            Kit.vgap(8),
            Kit.text(name, 17, { bold = true, max_width = scale(290) }),
        })
        table.insert(text, Kit.vgap(3))
        table.insert(text, TextBoxWidget:new({ text = help, face = face, width = scale(290), line_height = 0.3 }))
        table.insert(text, Kit.vgap(9))
        local frame = Kit.card(text, { pad = 14 })
        local x, y = Kit.near(frame, { dimen })
        card = Kit.Float:new({ name = "comfort_help", part = "help", frame = frame, x = x, y = y, on_tap = true })
        UIManager:show(card)
    end)
end

---Anything that can be tapped. A long press explains it, unless it has an action of its own for that.
---@class Tap
---@field [1] Widget              what is seen; its size is the touch target
---@field callback? function      what a tap does. If it fails, a message says so and the part stays on.
---@field hold_callback? function  what a long press does instead of explaining
---@field hint? string            the button's name, translated. Without it a long press does nothing.
---@field help? string            what it does; if missing, the words in comfort_help.lua under that name
---@field dimen Rectangle         where it is; KOReader fills in the place when it draws it
local Tap = InputContainer:extend({ callback = nil, hold_callback = nil, hint = nil, help = nil })

---Gives it the size of what is in it, and listens for taps and long presses there.
function Tap:init()
    self.dimen = Geom:new(self[1]:getSize())
    local range = function() return self.dimen end
    self.ges_events = {
        TapIt = { GestureRange:new({ ges = "tap", range = range }) },
        HoldIt = { GestureRange:new({ ges = "hold", range = range }) },
        HoldRel = { GestureRange:new({ ges = "hold_release", range = range }) },
    }
end

---Runs the button's action. An error in it is caught here.
---@return boolean  true: nothing under the button gets the tap
function Tap:onTapIt()
    if self.callback then
        local ok, err = pcall(self.callback)
        if not ok then
            logger.warn("Comfort: button failed:", err)
            UIManager:show(
                require("ui/widget/notification"):new({ text = "Comfort: that button failed (see crash.log)" })
            )
        end
    end
    return true
end

---Runs the button's action for a long press, or explains the button.
---@return boolean  true: nothing under the button gets the long press
function Tap:onHoldIt()
    if self.hold_callback then
        self.hold_callback()
    elseif self.hint then
        Kit.explain(self.hint, self.help, self.dimen)
    end
    return true
end

---Keeps the end of a long press from reaching what is under the button.
---@return boolean
function Tap:onHoldRel() return true end
Kit.Tap = Tap

---@class IconButtonOptions
---@field w? number       units, the width of the touch target; Kit.CELL if missing
---@field h? number       units, its height; Kit.CELL if missing
---@field size? number    units, the side of the icon; Kit.ICON if missing
---@field hold? function  see Tap.hold_callback
---@field help? string    see Tap.help

---A button with an icon.
---@param name string        the icon's file in icons/, without ".svg"
---@param hint string        the button's name, translated
---@param callback function  what a tap does
---@param opt? IconButtonOptions
---@return Tap
function Kit.iconButton(name, hint, callback, opt)
    opt = opt or {}
    return Tap:new({
        callback = callback,
        hold_callback = opt.hold,
        hint = hint,
        help = opt.help,
        Kit.box(scale(opt.w or Kit.CELL), scale(opt.h or Kit.CELL), Kit.icon(name, opt.size)),
    })
end

---@class TextButtonOptions
---@field filled? boolean   white on black: the one main action of a screen
---@field plain? boolean    without a border
---@field border? Color     the border's colour; black if missing
---@field color? Color      the text's colour; black if missing, and always white when filled
---@field bold? boolean     bold unless this is false
---@field size? number      units, the text's size; 15 if missing
---@field pad? number       units, the space left and right of the text; 14 if missing
---@field vpad? number      units, the space above and below it; 7 if missing
---@field max_width? number  pixels, for the text without the space around it
---@field hint? string      the button's name if it isn't the text itself
---@field hold? function    see Tap.hold_callback
---@field help? string      see Tap.help

---A button with a word or two, and round ends.
---@param text string
---@param callback? function  what a tap does
---@param opt? TextButtonOptions
---@return Tap
function Kit.textButton(text, callback, opt)
    opt = opt or {}
    return Tap:new({
        callback = callback,
        hold_callback = opt.hold,
        hint = opt.hint or text,
        help = opt.help,
        FrameContainer:new({
            background = opt.filled and Kit.BLACK or Kit.WHITE,
            color = opt.border or Kit.BLACK,
            bordersize = opt.plain and 0 or scale(1),
            radius = scale(18),
            margin = 0,
            padding = 0,
            padding_left = scale(opt.pad or 14),
            padding_right = scale(opt.pad or 14),
            padding_top = scale(opt.vpad or 7),
            padding_bottom = scale(opt.vpad or 7),
            Kit.text(text, opt.size or 15, {
                bold = opt.bold ~= false,
                color = opt.filled and Kit.WHITE or opt.color or Kit.BLACK,
                max_width = opt.max_width,
            }),
        }),
    })
end

---A highlight colour as a round spot in the middle of a touch target. Kit.dot and Kit.swatch make it.
---@class Dot
---@field color string    KOReader's id of the colour, or "none", which is black
---@field code? string    a colour code such as "#FF70B8", used instead of `color`
---@field ring boolean    whether it is the current one
---@field size number     units, the diameter of the colour
---@field highlight_module table  KOReader's ReaderHighlight, which knows the colours; not needed with `code`
local Dot = Widget:extend({ color = "yellow", ring = false, size = 26 })

---The size of the touch target, not of the spot.
---@return Rectangle
function Dot:getSize() return Geom:new({ w = scale(Kit.CELL), h = scale(Kit.CELL) }) end

---Draws the spot as circles on top of each other, the largest first, all around the same centre:
---
---    ring: black, then white      only on the current colour
---    edge: black, one unit wide
---    the colour itself
---
---@param bb BlitBuffer  what to draw on
---@param x number       the left edge of the touch target
---@param y number       its top edge
function Dot:paintTo(bb, x, y)
    local cell = scale(Kit.CELL)
    self.dimen = Geom:new({ x = x, y = y, w = cell, h = cell })
    local function centredDisc(diameter, color)
        local inset = math.floor((cell - diameter) / 2) -- from the edge of the touch target to the circle
        paintDisc(bb, x + inset, y + inset, diameter, color)
    end
    local diameter = scale(self.size)
    if self.ring then
        centredDisc(diameter + scale(12), Kit.BLACK)
        centredDisc(diameter + scale(8), Kit.WHITE)
    end
    centredDisc(diameter + scale(2), Kit.BLACK)
    local color = self.code and Blitbuffer.colorFromString(self.code)
        or self.color == "none" and Kit.BLACK
        or self.highlight_module:getHighlightColor(self.color)
    centredDisc(diameter, color or Kit.HAIR)
end

---One line of a screen, with something at its left end, at its right end and in the middle.
---They are drawn over each other, so the caller has to make sure that they fit side by side.
---@param w number  pixels
---@param h number  units
---@param left? Widget
---@param right? Widget
---@param middle? Widget
---@return Widget
function Kit.line(w, h, left, right, middle)
    local dimen = Geom:new({ w = w, h = scale(h) })
    local line = OverlapGroup:new({ dimen = dimen, LeftContainer:new({ dimen = dimen:copy(), left or Kit.gap(0) }) })
    if right then
        table.insert(line, RightContainer:new({ dimen = dimen:copy(), right }))
    end
    if middle then
        table.insert(line, Kit.box(w, scale(h), middle))
    end
    return line
end

Kit.FOOT = 52 -- units: the height of a list's bottom line

---The bottom line of a list: "‹   21–40 of 312   ›". An arrow is there only if there is something to go to.
---@param w number            pixels
---@param first number        the first item on the screen
---@param last number         the last one
---@param total number        how many there are; with 0 there is no text
---@param on_prev function    shows the screen before
---@param on_next function    shows the next one
---@param label? string|false  what the list is about, put before the numbers
---@return Widget
function Kit.pager(w, first, last, total, on_prev, on_next, label)
    local text = first == last and T(_("%1 of %2"), first, total) or T(_("%1–%2 of %3"), first, last, total)
    if label then
        text = label .. "  ·  " .. text
    end
    return Kit.line(
        w,
        Kit.FOOT,
        HorizontalGroup:new({
            Kit.gap(12),
            first > 1 and Kit.iconButton("prev", _("Earlier"), on_prev, { w = 90 }) or Kit.gap(90),
        }),
        HorizontalGroup:new({
            last < total and Kit.iconButton("next", _("Next"), on_next, { w = 90 }) or Kit.gap(90),
            Kit.gap(12),
        }),
        total > 0 and Kit.text(text, 15, { color = Kit.GREY, max_width = w - 2 * scale(102) }) or nil -- 102 = arrow + gap
    )
end

---A white page with parts from top to bottom.
---@param dimen Rectangle  how large; a window passes its own, which is the whole screen
---@param parts Widget[]   becomes the page's column: don't use the table for anything else
---@return Widget
function Kit.fullPage(dimen, parts)
    parts.align = "left"
    return FrameContainer:new({
        background = Kit.WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        width = dimen.w,
        height = dimen.h,
        VerticalGroup:new(parts),
    })
end

---Asks for one line of text, with the keyboard open.
---@param title string   the question
---@param value? string  what is in the box at first
---@param action string  the word on the button that accepts
---@param on_done fun(text: string): boolean?  gets the text without spaces around it; it can be empty. Returning false keeps the box
---                      open, for a text that can't be used.
---@param hint? string   grey words in the empty box
function Kit.ask(title, value, action, on_done, hint)
    local box
    box = require("ui/widget/inputdialog"):new({
        title = title,
        input = value or "",
        input_hint = hint,
        buttons = {
            {
                { text = _("Cancel"), id = "close", callback = function() UIManager:close(box) end },
                {
                    text = action,
                    is_enter_default = true,
                    callback = function()
                        -- without spaces before and after: "  blue " gives "blue"
                        local text = box:getInputText():gsub("^%s+", ""):gsub("%s+$", "")
                        if on_done(text) ~= false then
                            UIManager:close(box)
                        end
                    end,
                },
            },
        },
    })
    UIManager:show(box)
    box:onShowKeyboard()
end

---A small round spot of colour with a black edge, just to look at.
---@class Spot
---@field color Color
---@field size number  units, the diameter with its edge
local Spot = Widget:extend({ size = 11 })

---The size of the spot.
---@return Rectangle
function Spot:getSize() return Geom:new({ w = scale(self.size), h = scale(self.size) }) end

---Draws the spot: a black circle, and the colour on top of it, smaller by the edge on every side.
---@param bb BlitBuffer  what to draw on
---@param x number
---@param y number
function Spot:paintTo(bb, x, y)
    local diameter, edge = scale(self.size), scale(1)
    paintDisc(bb, x, y, diameter, Kit.BLACK)
    paintDisc(bb, x + edge, y + edge, diameter - 2 * edge, self.color)
end

---A small round spot of colour, just to look at.
---@param color Color
---@param size? number  units, 11 if missing
---@return Widget
function Kit.spot(color, size) return Spot:new({ color = color, size = size }) end

---@class MenuRow
---@field [1] string     the text
---@field [2]? function  what a tap does, after the menu is closed
---@field [3]? boolean   false: grey, and a tap does nothing
---@field [4]? string    what a long press says; if missing, the words in comfort_help.lua under the text

---A menu of plain lines in a card. The caller puts it in a Kit.Float.
---@param rows MenuRow[]
---@param width? number   units, 210 if missing
---@param close function  closes the menu; called before the action of a row
---@return Widget
function Kit.menuCard(rows, width, close)
    local w, group = scale(width or 210), VerticalGroup:new({ align = "left" })
    for _i, row in ipairs(rows) do
        if #group > 0 then
            table.insert(group, Kit.hline(w))
        end
        local enabled = row[3] ~= false
        local text = Kit.text(row[1], 16, { color = enabled and Kit.BLACK or Kit.GREY, max_width = w - scale(24) })
        table.insert(
            group,
            Kit.Tap:new({
                hint = row[1],
                help = row[4],
                callback = enabled and function()
                    close()
                    row[2]()
                end or nil,
                Kit.line(w, 44, HorizontalGroup:new({ Kit.gap(12), text })),
            })
        )
    end
    return Kit.card(group, { pad = 4 })
end

---A highlight colour as a round spot. A long press says the colour's name.
---@param highlight_module table  KOReader's ReaderHighlight of the open book (`ui.highlight`)
---@param slot string             KOReader's id of the colour, or "none"
---@param ring? boolean           whether to mark it as the current one
---@param callback? function      what a tap does; without it, the result is only a picture
---@param help? string            what a tap does, in words, for the long press
---@param label? { w: number, text: string }  a number beside the spot, and the pixels it gets
---@return Widget  a Tap if there is a callback; its [1] is then the spot, whose `ring` and `color` may be changed later
function Kit.dot(highlight_module, slot, ring, callback, help, label)
    local dot = Dot:new({ highlight_module = highlight_module, color = slot, ring = ring })
    if label then
        dot = HorizontalGroup:new({
            align = "center",
            dot,
            LeftContainer:new({
                dimen = Geom:new({ w = label.w, h = scale(Kit.CELL) }),
                Kit.text(label.text, 14, { bold = ring }),
            }),
        })
    end
    if not callback then
        return dot
    end
    local name = slot == "none" and _("No colour")
        or require("src/modules/marks/comfort_palette").name(highlight_module, slot)
    return Tap:new({ callback = callback, hint = name, help = help, dot })
end

---A colour that can be chosen but isn't one of KOReader's yet, as a larger round spot.
---@param code string        such as "#FF70B8"
---@param ring boolean       whether it is the current one
---@param callback function  what a tap does
---@return Tap
function Kit.swatch(code, ring, callback)
    return Tap:new({
        callback = callback,
        hint = code,
        help = _("Tap to use this shade."),
        Dot:new({ code = code, ring = ring, size = 30 }),
    })
end

---@class CardOptions
---@field radius? number  units, how round the corners are; 14 if missing
---@field pad? number     units, the space left and right; 6 if missing
---@field vpad? number    units, the space above and below; 2 if missing

---A white card with a black edge and round corners.
---@param child Widget
---@param opt? CardOptions
---@return Widget
function Kit.card(child, opt)
    opt = opt or {}
    return FrameContainer:new({
        background = Kit.WHITE,
        color = Kit.BLACK,
        bordersize = scale(1.5),
        radius = scale(opt.radius or 14),
        margin = 0,
        padding = 0,
        padding_left = scale(opt.pad or 6),
        padding_right = scale(opt.pad or 6),
        padding_top = scale(opt.vpad or 2),
        padding_bottom = scale(opt.vpad or 2),
        child,
    })
end

---A sheet as wide as what is in it, hanging on an edge of the screen. It has round corners and a black line on the side away from
---that edge.
---@class Sheet
---@field [1] Widget           what is on it; it also gives the sheet its size
---@field from_top? boolean    it hangs on the top edge; otherwise on the bottom one
---@field dimen Rectangle      where it is, known once it is drawn
local Sheet = FrameContainer:extend({ background = Kit.WHITE, bordersize = 0, margin = 0, padding = 0 })

---Draws the sheet. A line that follows round corners is made of two shapes: a black one, and a white one that leaves only the line
---of it. Then white covers the corners and the line where the sheet meets the edge of the screen.
---
---    ╭──────────────╮  line        │              │
---    │              │              │              │  covered in white
---    │              │  covered     ╰──────────────╯  line
---      at the bottom                  from_top
---
---@param bb BlitBuffer  what to draw on
---@param x number
---@param y number
function Sheet:paintTo(bb, x, y)
    local size, corner, line = self:getSize(), scale(16), scale(1.5)
    bb:paintRoundedRect(x, y, size.w, size.h, Kit.BLACK, corner)
    if self.from_top then
        bb:paintRoundedRect(x, y, size.w, size.h - line, Kit.WHITE, corner)
        bb:paintRect(x, y, size.w, size.h - corner, Kit.WHITE) -- all but the bottom corners
    else
        bb:paintRect(x, y + corner, size.w, size.h - corner, Kit.WHITE) -- all but the top corners
        bb:paintRoundedRect(x, y + line, size.w, size.h - line, Kit.WHITE, corner)
        bb:paintRect(x, y + size.h - corner, size.w, corner, Kit.WHITE) -- the bottom corners
    end
    self.dimen = Geom:new({ x = x, y = y, w = size.w, h = size.h })
    self[1]:paintTo(bb, x, y)
end
Kit.Sheet = Sheet

---A small window over the page. A tap outside it closes it, and so does the Back key. The page below gets no taps while it is open.
---Pass the first four fields to `Kit.Float:new`, show it with UIManager:show, and close it with UIManager:close.
---@class Float
---@field frame Widget          what is seen, mostly a Kit.card
---@field x number              pixels, its left edge; Kit.near finds a good place
---@field y number              pixels, its top edge
---@field name? string          the window's name, by which tests find it
---@field part? string          the part to turn off if it can't be drawn; "highlight" if missing
---@field on_tap? boolean       a tap inside closes it too, unless a button takes the tap
---@field on_dismiss? function  called after the reader closed it, but not after UIManager:close
---@field on_swipe? fun(gesture: table): boolean?  gets swipes anywhere on the screen; without it they are ignored
---@field region Rectangle      where the frame is; other code reads it to place things or to refresh the screen
local Float = InputContainer:extend({ name = "comfort_card", frame = nil, x = 0, y = 0, on_dismiss = nil })

---Works out where the window is, and listens for taps, swipes and the Back key on the whole screen.
function Float:init()
    local size = self.frame:getSize()
    self.region = Geom:new({ x = self.x, y = self.y, w = size.w, h = size.h })
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self[1] = self.frame
    self.ges_events = {
        TapOut = { GestureRange:new({ ges = "tap", range = self.dimen }) },
        SwipeOut = { GestureRange:new({ ges = "swipe", range = self.dimen }) },
    }
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
end

---Draws the frame at its own place, whatever place KOReader gives the window.
---@param bb BlitBuffer  what to draw on
function Float:paintTo(bb) self.frame:paintTo(bb, self.x, self.y) end

---Refreshes only the part of the screen that the frame covers.
---@return boolean
function Float:onShow()
    UIManager:setDirty(self, function() return "ui", self.region end)
    return true
end

---Refreshes the part of the screen that the frame covered. KOReader calls it whenever the window closes.
function Float:onCloseWidget()
    UIManager:setDirty(nil, function() return "ui", self.region end)
end

---Closes the window because the reader wants to, and tells whoever opened it.
---@return boolean
function Float:onClose()
    UIManager:close(self)
    if self.on_dismiss then
        self.on_dismiss()
    end
    return true
end

---Closes the window after a tap outside it, or anywhere if `on_tap` is set. Buttons inside have had their turn before this.
---@param _ any        not used
---@param gesture table  KOReader's gesture; `pos` is where
---@return boolean     true: the page below doesn't get the tap
function Float:onTapOut(_, gesture)
    if self.on_tap or gesture.pos:notIntersectWith(self.region) then
        self:onClose()
    end
    return true
end

---Passes a swipe to `on_swipe`, or ignores it.
---@param _ any          not used
---@param gesture table  KOReader's gesture
---@return boolean?
function Float:onSwipeOut(_, gesture)
    if self.on_swipe then
        return self.on_swipe(gesture)
    end
    return true
end
Kit.safePaint(Float, "highlight")
Kit.Float = Float

-- ============================================================================
-- CORE: Where a card goes
--
-- A card should not cover the words it is about. It goes below them if it fits there, else above them, else to the bottom of the screen.
-- From side to side it is centred on the words, as far as the screen allows. To change where cards appear, start here.
-- ============================================================================

---Finds the place for a card next to something on the page, such as the lines of a highlight.
---@param frame Widget         the card
---@param boxes? Rectangle[]   what it is about; without any, the card goes to the bottom, in the middle
---@return number x, number y  pixels, the card's top left corner
function Kit.near(frame, boxes)
    local size, gap = frame:getSize(), scale(10)
    local screen_width, screen_height = Screen:getWidth(), Screen:getHeight()
    -- the place for a card that fits nowhere else
    local x, y = math.floor((screen_width - size.w) / 2), screen_height - size.h - scale(24)
    if boxes and #boxes > 0 then
        -- the rectangle around all the boxes
        local top, bottom, left, right = screen_height, 0, screen_width, 0
        for _i, box in ipairs(boxes) do
            top, bottom = math.min(top, box.y), math.max(bottom, box.y + box.h)
            left, right = math.min(left, box.x), math.max(right, box.x + box.w)
        end
        -- centred on it, but never closer to the sides of the screen than this margin
        local side_margin = scale(12)
        local centred_x = math.floor((left + right - size.w) / 2)
        x = math.max(side_margin, math.min(screen_width - size.w - side_margin, centred_x))
        local y_below, y_above = bottom + gap, top - gap - size.h
        if y_below + size.h < screen_height - scale(12) then
            y = y_below
        elseif y_above > scale(8) then
            y = y_above
        end
    end
    return x, y
end

return Kit
