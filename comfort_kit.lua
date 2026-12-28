-- Shared by every part: settings, safety, and one set of sizes, buttons and cards. No timers anywhere.
-- K.S(n) turns a design unit into pixels; every size in this plugin is written in those units.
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

local K = {}
K.dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")
function K.S(n) return Screen:scaleBySize(n) end
local S = K.S

K.edition = require("comfort_edition")
K.typographer = K.edition.id == "typographer"

K.WHITE, K.BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
K.GREY, K.HAIR =
    Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_DARK_GRAY, Blitbuffer.COLOR_GRAY_B or Blitbuffer.COLOR_LIGHT_GRAY
K.SHADE = Blitbuffer.COLOR_GRAY_E -- behind the current row
K.CELL = 46 -- touch target
K.ICON = 25

-- ---- settings ----------------------------------------------------------
local function settings()
    local t = G_reader_settings:readSetting("comfort")
    return type(t) == "table" and t or {}
end
function K.get(key, default)
    local t = settings()
    if t[key] == nil then
        return default
    end
    return t[key]
end
function K.set(key, value)
    if K.gone then -- uninstalled a moment ago: leave no new trace
        return
    end
    local t = settings()
    t[key] = value
    G_reader_settings:saveSetting("comfort", t)
end

-- ---- safety ------------------------------------------------------------
-- Each part names the KOReader functions it needs. If one is missing, or the part ever errors,
-- it is off until restart and KOReader's own screen is used. K.off[key] holds the reason.
K.off = {}
function K.needs(key, class, class_name, ...)
    for _i, name in ipairs({ ... }) do
        if type(class) ~= "table" or type(class[name]) ~= "function" then
            K.fail(key, "this KOReader has no " .. class_name .. "." .. name)
        end
    end
end
function K.fail(key, err)
    if K.off[key] then
        return
    end
    K.off[key] = tostring(err)
    logger.warn("Comfort:", key, "is off until restart:", err)
end
function K.on(key) return not K.gone and not K.off[key] and K.get(key, true) end
-- Run f; on error switch the part off. Returns ok, results.
function K.try(key, f, ...)
    local res = { pcall(f, ...) }
    if not res[1] then
        K.fail(key, res[2])
    end
    return unpack(res, 1, table.maxn(res))
end
function K.replace(class, method, key, mine)
    local orig = class[method]
    if type(orig) ~= "function" then
        return
    end
    class[method] = function(self, ...)
        if K.on(key) then
            local res = { K.try(key, mine, orig, self, ...) }
            if res[1] then
                return unpack(res, 2, table.maxn(res))
            end
        end
        return orig(self, ...)
    end
end
-- A window that can't draw closes itself instead of taking KOReader down.
function K.safePaint(class, key)
    local paint = class.paintTo
    function class:paintTo(...)
        if self.broken then
            return
        end
        if not K.try(self.part or key, paint, self, ...) then
            self.broken = true
            UIManager:nextTick(function()
                if self.input then
                    pcall(self.input.onCloseKeyboard, self.input)
                end
                UIManager:close(self)
            end)
        end
    end
end

-- ---- fonts -------------------------------------------------------------
function K.ui(size) return Font:getFace("cfont", size) end
function K.book(ui, size)
    local ok, face = pcall(function()
        local cre = require("document/credocument"):engineInit()
        return Font:getFace(cre.getFontFaceFilenameAndFaceIndex(ui.font.font_face, false, false), size)
    end)
    return ok and face or K.ui(size)
end
-- @font-face lines that give an HTML view the book's font, with its real bold and italic, as 'Book'.
function K.fontCss(name)
    local cre, css, seen = require("document/credocument"):engineInit(), {}, {}
    for i = 1, 4 do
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
function K.text(text, size, opt)
    opt = opt or {}
    return TextWidget:new({
        text = text,
        face = opt.face or K.ui(size or 16),
        bold = opt.bold or false,
        fgcolor = opt.color or K.BLACK,
        max_width = opt.max_width,
        auto_para_direction = opt.auto_direction,
    })
end

-- ---- book helpers ------------------------------------------------------
-- The first number from 1 to n for which test(number) is true, or n + 1. The answers must run false, false, true,
-- true: then halving finds it in about log2(n) questions. Everything in a book is in page order, so this is how
-- the plugin finds "the one at or after this page" everywhere.
function K.firstWhere(n, test)
    local low, high = 1, n + 1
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

-- Where the reader left colour: { page, slot, color } in page order, each colour once per page.
function K.marks(ui)
    local marks, seen = {}, {}
    for _i, a in ipairs(ui.annotation.annotations) do
        local slot = a.drawer and (a.color or ui.view.highlight.saved_color) or a.comfort_color or "none"
        local page = ui.bookmark:getBookmarkPageNumber(a)
        if page and not seen[page .. slot] then
            seen[page .. slot] = true
            local color = slot ~= "none" and ui.highlight:getHighlightColor(slot) or K.BLACK
            marks[#marks + 1] = { page = page, slot = slot, color = color }
        end
    end
    table.sort(marks, function(a, b) return a.page < b.page end)
    return marks
end
function K.marksWithin(marks, first, last)
    local found = {}
    for i = K.firstWhere(#marks, function(n) return marks[n].page >= first end), #marks do
        if marks[i].page > last then
            break
        end
        found[#found + 1] = marks[i]
    end
    return found
end
-- The page number a reader expects: the printed one if the book has it and KOReader shows it.
function K.pageLabel(ui, page)
    local ok, label = pcall(function()
        local printed = ui.pagemap and ui.pagemap:wantsPageLabels() -- only then is the exact place needed: it is slow
        return ui.annotation:getPageRef(printed and ui.document:getPageXPointer(page) or page, page)
    end)
    return tostring(ok and label or page)
end
function K.pageText(ui, page) return T(_("Page %1"), K.pageLabel(ui, page)) end
-- Every touch zone registered so far. A zone listed in `overrides` gives way to the new one.
function K.allZones(ui)
    local ids = {}
    for id in pairs(ui._zones or {}) do
        ids[#ids + 1] = id
    end
    return ids
end
function K.kind(a) return not a.drawer and "bookmark" or a.note and "note" or "highlight" end

-- ---- small parts -------------------------------------------------------
function K.gap(w) return HorizontalSpan:new({ width = S(w) }) end
function K.vgap(h) return VerticalSpan:new({ width = S(h) }) end
function K.hline(w, color)
    return LineWidget:new({ background = color or K.HAIR, dimen = Geom:new({ w = w, h = S(1) }) })
end
function K.box(w, h, child) return CenterContainer:new({ dimen = Geom:new({ w = w, h = h }), child }) end
function K.vline(h)
    return K.box(
        S(17),
        S(K.CELL),
        LineWidget:new({ background = K.HAIR, dimen = Geom:new({ w = S(1), h = S(h or 26) }) })
    )
end
function K.icon(name, size)
    return ImageWidget:new({
        file = K.dir .. "/icons/" .. name .. ".svg",
        width = S(size or K.ICON),
        height = S(size or K.ICON),
        alpha = true,
        is_icon = true,
    })
end

-- Paint a rectangle in a grey or in a real colour.
function K.fill(bb, x, y, w, h, color)
    if Blitbuffer.isColor8(color) then
        bb:paintRect(x, y, w, h, color)
    else
        bb:paintRectRGB32(x, y, w, h, color)
    end
end

-- Say what something is and what it does, in a card beside it. The words come from comfort_help.lua unless given.
function K.explain(name, help, dimen)
    help = help or require("comfort_help")[name]
    if not help then
        return
    end
    K.try("help", function()
        local face, card = K.ui(15), nil
        local text =
            VerticalGroup:new({ align = "left", K.vgap(8), K.text(name, 17, { bold = true, max_width = S(290) }) })
        table.insert(text, K.vgap(3))
        table.insert(text, TextBoxWidget:new({ text = help, face = face, width = S(290), line_height = 0.3 }))
        table.insert(text, K.vgap(9))
        local frame = K.card(text, { pad = 14 })
        local x, y = K.near(frame, { dimen })
        card = K.Float:new({ name = "comfort_help", part = "help", frame = frame, x = x, y = y, on_tap = true })
        UIManager:show(card)
    end)
end

-- Anything tappable. Holding it explains it (`hint` = its name), unless it has a hold action of its own.
local Tap = InputContainer:extend({ callback = nil, hold_callback = nil, hint = nil, help = nil })
function Tap:init()
    self.dimen = Geom:new(self[1]:getSize())
    local range = function() return self.dimen end
    self.ges_events = {
        TapIt = { GestureRange:new({ ges = "tap", range = range }) },
        HoldIt = { GestureRange:new({ ges = "hold", range = range }) },
        HoldRel = { GestureRange:new({ ges = "hold_release", range = range }) },
    }
end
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
function Tap:onHoldIt()
    if self.hold_callback then
        self.hold_callback()
    elseif self.hint then
        K.explain(self.hint, self.help, self.dimen)
    end
    return true
end
function Tap:onHoldRel() return true end
K.Tap = Tap

function K.iconButton(name, hint, callback, opt)
    opt = opt or {}
    return Tap:new({
        callback = callback,
        hold_callback = opt.hold,
        hint = hint,
        help = opt.help,
        K.box(S(opt.w or K.CELL), S(opt.h or K.CELL), K.icon(name, opt.size)),
    })
end
function K.textButton(text, callback, opt) -- filled = the one main action on a screen
    opt = opt or {}
    return Tap:new({
        callback = callback,
        hold_callback = opt.hold,
        hint = opt.hint or text,
        help = opt.help,
        FrameContainer:new({
            background = opt.filled and K.BLACK or K.WHITE,
            color = opt.border or K.BLACK,
            bordersize = opt.plain and 0 or S(1),
            radius = S(18),
            margin = 0,
            padding = 0,
            padding_left = S(opt.pad or 14),
            padding_right = S(opt.pad or 14),
            padding_top = S(opt.vpad or 7),
            padding_bottom = S(opt.vpad or 7),
            K.text(text, opt.size or 15, {
                bold = opt.bold ~= false,
                color = opt.filled and K.WHITE or opt.color or K.BLACK,
                max_width = opt.max_width,
            }),
        }),
    })
end

-- Highlight colour dot; ring marks the current one.
local Dot = Widget:extend({ color = "yellow", ring = false, size = 26 })
function Dot:getSize() return Geom:new({ w = S(K.CELL), h = S(K.CELL) }) end
function Dot:paintTo(bb, x, y)
    self.dimen = Geom:new({ x = x, y = y, w = S(K.CELL), h = S(K.CELL) })
    local function disc(d, c)
        local px, py = x + math.floor((S(K.CELL) - d) / 2), y + math.floor((S(K.CELL) - d) / 2)
        if Blitbuffer.isColor8(c) then
            bb:paintRoundedRect(px, py, d, d, c, math.floor(d / 2))
        else
            bb:paintRoundedRectRGB32(px, py, d, d, c, math.floor(d / 2))
        end
    end
    local d = S(self.size)
    if self.ring then
        disc(d + S(12), K.BLACK)
        disc(d + S(8), K.WHITE)
    end
    disc(d + S(2), K.BLACK)
    local color = self.code and Blitbuffer.colorFromString(self.code)
        or self.color == "none" and K.BLACK
        or self.hl:getHighlightColor(self.color)
    disc(d, color or K.HAIR)
end
-- One line of a screen: something at the left, at the right and in the middle, each optional.
function K.line(w, h, left, right, middle)
    local dimen = Geom:new({ w = w, h = S(h) })
    local line = OverlapGroup:new({ dimen = dimen, LeftContainer:new({ dimen = dimen:copy(), left or K.gap(0) }) })
    if right then
        table.insert(line, RightContainer:new({ dimen = dimen:copy(), right }))
    end
    if middle then
        table.insert(line, K.box(w, S(h), middle))
    end
    return line
end

-- The bottom line of a list: arrows only where there is something to go to.
K.FOOT = 52
function K.pager(w, first, last, total, on_prev, on_next, label)
    local text = first == last and T(_("%1 of %2"), first, total) or T(_("%1–%2 of %3"), first, last, total)
    if label then
        text = label .. "  ·  " .. text
    end
    return K.line(
        w,
        K.FOOT,
        HorizontalGroup:new({
            K.gap(12),
            first > 1 and K.iconButton("prev", _("Earlier"), on_prev, { w = 90 }) or K.gap(90),
        }),
        HorizontalGroup:new({
            last < total and K.iconButton("next", _("Next"), on_next, { w = 90 }) or K.gap(90),
            K.gap(12),
        }),
        total > 0 and K.text(text, 15, { color = K.GREY, max_width = w - 2 * S(102) }) or nil
    )
end

-- A white page that covers the screen.
function K.fullPage(dimen, parts)
    parts.align = "left"
    return FrameContainer:new({
        background = K.WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        width = dimen.w,
        height = dimen.h,
        VerticalGroup:new(parts),
    })
end

-- Ask for one line of text. on_done(text) may return false to keep the box open.
function K.ask(title, value, action, on_done, hint)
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

-- A small round spot of colour, just to look at.
local Spot = Widget:extend({ size = 11 })
function Spot:getSize() return Geom:new({ w = S(self.size), h = S(self.size) }) end
function Spot:paintTo(bb, x, y)
    local d = S(self.size)
    bb:paintRoundedRect(x, y, d, d, K.BLACK, math.floor(d / 2))
    local inner, at = d - 2 * S(1), S(1)
    if Blitbuffer.isColor8(self.color) then
        bb:paintRoundedRect(x + at, y + at, inner, inner, self.color, math.floor(inner / 2))
    else
        bb:paintRoundedRectRGB32(x + at, y + at, inner, inner, self.color, math.floor(inner / 2))
    end
end
function K.spot(color, size) return Spot:new({ color = color, size = size }) end

-- A menu of plain lines in a card: rows = { { text, callback, enabled, help } }.
function K.menuCard(rows, width, close)
    local w, group = S(width or 210), VerticalGroup:new({ align = "left" })
    for _i, row in ipairs(rows) do
        if #group > 0 then
            table.insert(group, K.hline(w))
        end
        local enabled = row[3] ~= false
        local text = K.text(row[1], 16, { color = enabled and K.BLACK or K.GREY, max_width = w - S(24) })
        table.insert(
            group,
            K.Tap:new({
                hint = row[1],
                help = row[4],
                callback = enabled and function()
                    close()
                    row[2]()
                end or nil,
                K.line(w, 44, HorizontalGroup:new({ K.gap(12), text })),
            })
        )
    end
    return K.card(group, { pad = 4 })
end

-- A highlight colour. `help` = what tapping it does. label = { w, text } puts a number beside it.
-- Without a callback it is just a picture.
function K.dot(hl, slot, ring, callback, help, label)
    local dot = Dot:new({ hl = hl, color = slot, ring = ring })
    if label then
        dot = HorizontalGroup:new({
            align = "center",
            dot,
            LeftContainer:new({
                dimen = Geom:new({ w = label.w, h = S(K.CELL) }),
                K.text(label.text, 14, { bold = ring }),
            }),
        })
    end
    if not callback then
        return dot
    end
    local name = slot == "none" and _("No colour") or require("comfort_palette").name(hl, slot)
    return Tap:new({ callback = callback, hint = name, help = help, dot })
end
-- A dot for a colour code that is not a slot yet.
function K.swatch(code, ring, callback)
    return Tap:new({
        callback = callback,
        hint = code,
        help = _("Tap to use this shade."),
        Dot:new({ code = code, ring = ring, size = 30 }),
    })
end

function K.card(child, opt)
    opt = opt or {}
    return FrameContainer:new({
        background = K.WHITE,
        color = K.BLACK,
        bordersize = S(1.5),
        radius = S(opt.radius or 14),
        margin = 0,
        padding = 0,
        padding_left = S(opt.pad or 6),
        padding_right = S(opt.pad or 6),
        padding_top = S(opt.vpad or 2),
        padding_bottom = S(opt.vpad or 2),
        child,
    })
end

-- Full-width sheet at the bottom of the screen, rounded at the top.
local Sheet = FrameContainer:extend({ background = K.WHITE, bordersize = 0, margin = 0, padding = 0 })
function Sheet:paintTo(bb, x, y)
    local s, r, b = self:getSize(), S(16), S(1.5)
    if self.from_top then -- rounded at the bottom instead
        bb:paintRoundedRect(x, y, s.w, s.h, K.BLACK, r)
        bb:paintRoundedRect(x, y, s.w, s.h - b, K.WHITE, r)
        bb:paintRect(x, y, s.w, s.h - r, K.WHITE)
        self.dimen = Geom:new({ x = x, y = y, w = s.w, h = s.h })
        self[1]:paintTo(bb, x, y)
        return
    end
    bb:paintRoundedRect(x, y, s.w, s.h, K.BLACK, r)
    bb:paintRect(x, y + r, s.w, s.h - r, K.WHITE)
    bb:paintRoundedRect(x, y + b, s.w, s.h - b, K.WHITE, r)
    bb:paintRect(x, y + s.h - r, s.w, r, K.WHITE)
    self.dimen = Geom:new({ x = x, y = y, w = s.w, h = s.h })
    self[1]:paintTo(bb, x, y)
end
K.Sheet = Sheet

-- A floating window: `frame` at x,y; tapping outside calls on_dismiss. on_tap = tapping inside closes it too.
local Float = InputContainer:extend({ name = "comfort_card", frame = nil, x = 0, y = 0, on_dismiss = nil })
function Float:init()
    local s = self.frame:getSize()
    self.region = Geom:new({ x = self.x, y = self.y, w = s.w, h = s.h })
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
function Float:paintTo(bb) self.frame:paintTo(bb, self.x, self.y) end
function Float:onShow()
    UIManager:setDirty(self, function() return "ui", self.region end)
    return true
end
function Float:onCloseWidget()
    UIManager:setDirty(nil, function() return "ui", self.region end)
end
function Float:onClose()
    UIManager:close(self)
    if self.on_dismiss then
        self.on_dismiss()
    end
    return true
end
function Float:onTapOut(_, ges)
    if self.on_tap or ges.pos:notIntersectWith(self.region) then
        self:onClose()
    end
    return true
end
function Float:onSwipeOut(_, ges)
    if self.on_swipe then
        return self.on_swipe(ges)
    end
    return true
end
K.safePaint(Float, "highlight")
K.Float = Float

-- Put a card next to some text boxes: below if it fits, else above, else at the bottom.
function K.near(frame, boxes)
    local s, W, H, gap = frame:getSize(), Screen:getWidth(), Screen:getHeight(), S(10)
    local x, y = math.floor((W - s.w) / 2), H - s.h - S(24)
    if boxes and #boxes > 0 then
        local top, bottom, l, r = H, 0, W, 0
        for _i, b in ipairs(boxes) do
            top, bottom = math.min(top, b.y), math.max(bottom, b.y + b.h)
            l, r = math.min(l, b.x), math.max(r, b.x + b.w)
        end
        x = math.max(S(12), math.min(W - s.w - S(12), math.floor((l + r - s.w) / 2)))
        if bottom + gap + s.h < H - S(12) then
            y = bottom + gap
        elseif top - gap - s.h > S(8) then
            y = top - gap - s.h
        end
    end
    return x, y
end

return K
