-- Shared look: one set of sizes, one kind of button, one kind of card. No timers anywhere.
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local logger = require("logger")
local Screen = Device.screen

local K = {}
K.dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")
function K.S(n) return Screen:scaleBySize(n) end
local S = K.S

K.WHITE, K.BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
K.GREY, K.HAIR = Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_DARK_GRAY, Blitbuffer.COLOR_GRAY_B or Blitbuffer.COLOR_LIGHT_GRAY
K.CELL = 46 -- touch target
K.ICON = 25

-- ---- settings ----------------------------------------------------------
function K.get(key, default)
    local t = G_reader_settings:readSetting("comfort") or {}
    if t[key] == nil then return default end
    return t[key]
end
function K.set(key, value)
    local t = G_reader_settings:readSetting("comfort") or {}
    t[key] = value
    G_reader_settings:saveSetting("comfort", t)
end

-- ---- safety ------------------------------------------------------------
-- Each part names the KOReader functions it needs. If one is missing, or the part ever errors,
-- it is off until restart and KOReader's own screen is used. K.off[key] holds the reason.
K.off = {}
function K.needs(key, class, class_name, ...)
    for _, name in ipairs({ ... }) do
        if type(class) ~= "table" or type(class[name]) ~= "function" then
            K.fail(key, "this KOReader has no " .. class_name .. "." .. name)
        end
    end
end
function K.fail(key, err)
    if K.off[key] then return end
    K.off[key] = tostring(err)
    logger.warn("Comfort:", key, "is off until restart:", err)
end
function K.on(key) return not K.off[key] and K.get(key, true) end
-- Run f; on error switch the part off. Returns ok, results.
function K.try(key, f, ...)
    local res = { pcall(f, ...) }
    if not res[1] then K.fail(key, res[2]) end
    return unpack(res, 1, table.maxn(res))
end
function K.replace(class, method, key, mine)
    local orig = class[method]
    if type(orig) ~= "function" then return end
    class[method] = function(self, ...)
        if K.on(key) then
            local res = { K.try(key, mine, orig, self, ...) }
            if res[1] then return unpack(res, 2, table.maxn(res)) end
        end
        return orig(self, ...)
    end
end
-- A window that can't draw closes itself instead of taking KOReader down.
function K.safePaint(class, key)
    local paint = class.paintTo
    function class:paintTo(...)
        if self.broken then return end
        if not K.try(self.part or key, paint, self, ...) then
            self.broken = true
            UIManager:nextTick(function() if self.input then pcall(self.input.onCloseKeyboard, self.input) end UIManager:close(self) end)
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
function K.text(text, size, opt)
    opt = opt or {}
    return TextWidget:new{ text = text, face = opt.face or K.ui(size or 16), bold = opt.bold or false,
        fgcolor = opt.color or K.BLACK, max_width = opt.max_width }
end

-- ---- small parts -------------------------------------------------------
function K.gap(w) return HorizontalSpan:new{ width = S(w) } end
function K.vgap(h) return VerticalSpan:new{ width = S(h) } end
function K.hline(w, color) return LineWidget:new{ background = color or K.HAIR, dimen = Geom:new{ w = w, h = S(1) } } end
function K.box(w, h, child) return CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, child } end
function K.vline(h) return K.box(S(17), S(K.CELL), LineWidget:new{ background = K.HAIR, dimen = Geom:new{ w = S(1), h = S(h or 26) } }) end
function K.icon(name, size)
    return ImageWidget:new{ file = K.dir .. "/icons/" .. name .. ".svg", width = S(size or K.ICON), height = S(size or K.ICON), alpha = true, is_icon = true }
end

-- Anything tappable. Hold shows `hint` when there is no hold action, so icons are never a riddle.
local Tap = InputContainer:extend{ callback = nil, hold_callback = nil, hint = nil }
function Tap:init()
    self.dimen = Geom:new(self[1]:getSize())
    local range = function() return self.dimen end
    self.ges_events = {
        TapIt = { GestureRange:new{ ges = "tap", range = range } },
        HoldIt = { GestureRange:new{ ges = "hold", range = range } },
        HoldRel = { GestureRange:new{ ges = "hold_release", range = range } },
    }
end
function Tap:onTapIt()
    if self.callback then
        local ok, err = pcall(self.callback)
        if not ok then
            logger.warn("Comfort: button failed:", err)
            UIManager:show(require("ui/widget/notification"):new{ text = "Comfort: that button failed (see crash.log)" })
        end
    end
    return true
end
function Tap:onHoldIt()
    if self.hold_callback then self.hold_callback()
    elseif self.hint then UIManager:show(require("ui/widget/notification"):new{ text = self.hint }) end
    return true
end
function Tap:onHoldRel() return true end
K.Tap = Tap

function K.iconButton(name, hint, callback, opt)
    opt = opt or {}
    return Tap:new{ callback = callback, hold_callback = opt.hold, hint = hint, K.box(S(opt.w or K.CELL), S(opt.h or K.CELL), K.icon(name, opt.size)) }
end
function K.textButton(text, callback, opt) -- filled = the one main action on a screen
    opt = opt or {}
    return Tap:new{ callback = callback, FrameContainer:new{
        background = opt.filled and K.BLACK or K.WHITE, color = opt.border or K.BLACK, bordersize = opt.plain and 0 or S(1),
        radius = S(18), margin = 0, padding = 0, padding_left = S(opt.pad or 14), padding_right = S(opt.pad or 14),
        padding_top = S(opt.vpad or 7), padding_bottom = S(opt.vpad or 7),
        K.text(text, opt.size or 15, { bold = opt.bold ~= false, color = opt.filled and K.WHITE or opt.color or K.BLACK }),
    } }
end

-- Highlight colour dot; ring marks the current one.
local Dot = Widget:extend{ color = "yellow", ring = false, size = 26 }
function Dot:getSize() return Geom:new{ w = S(K.CELL), h = S(K.CELL) } end
function Dot:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = S(K.CELL), h = S(K.CELL) }
    local function disc(d, c)
        local px, py = x + math.floor((S(K.CELL) - d) / 2), y + math.floor((S(K.CELL) - d) / 2)
        if Blitbuffer.isColor8(c) then bb:paintRoundedRect(px, py, d, d, c, math.floor(d / 2))
        else bb:paintRoundedRectRGB32(px, py, d, d, c, math.floor(d / 2)) end
    end
    local d = S(self.size)
    if self.ring then disc(d + S(12), K.BLACK) disc(d + S(8), K.WHITE) end
    disc(d + S(2), K.BLACK)
    disc(d, self.hl:getHighlightColor(self.color) or K.HAIR)
end
function K.dot(hl, color, ring, callback)
    local name = color
    for _, c in ipairs(hl.highlight_colors or {}) do if c[2] == color then name = c[1] end end
    local custom = hl.custom_colors and hl.custom_colors[color]
    if custom and custom.name then name = custom.name end
    return Tap:new{ callback = callback, hint = name, Dot:new{ hl = hl, color = color, ring = ring } }
end

-- ---- palette: edit here ------------------------------------------------
-- slot = KOReader's colour id (what is saved with each highlight), in the order shown on the bars.
-- name = what KOReader calls it. code = its colour; leave out to keep KOReader's own.
K.palette = {
    { slot = "yellow", name = "Reaction" },                 -- #FFFF33
    { slot = "orange", name = "Plot" },                     -- #FF8800
    { slot = "purple", name = "Feeling", code = "#FF70B8" }, -- rose
    { slot = "cyan",   name = "Core" },                     -- #00FFEE
    { slot = "green",  name = "Motif" },                    -- #00AA66
    { slot = "gray",   name = "Craft" },                    -- follows "Gray highlight opacity"
}
K.colors = {}
for i, p in ipairs(K.palette) do K.colors[i] = p.slot end

-- Give KOReader the same names and colours, so highlights on the page match the dots.
function K.applyPalette(hl)
    if hl.custom_colors then -- newer KOReader: fill empty slots, never overwrite a choice made there
        for _, p in ipairs(K.palette) do
            if not hl.custom_colors[p.slot] then hl.custom_colors[p.slot] = { name = p.name, code = p.code } end
        end
        G_reader_settings:saveSetting("highlight_custom_colors", hl.custom_colors)
        return
    end
    for _, p in ipairs(K.palette) do -- up to 2026.07: no such setting, set them directly
        if p.code then Blitbuffer.HIGHLIGHT_COLORS[p.slot] = p.code end
        for _, c in ipairs(hl.highlight_colors) do if c[2] == p.slot then c[1] = p.name end end
    end
end

function K.card(child, opt)
    opt = opt or {}
    return FrameContainer:new{ background = K.WHITE, color = K.BLACK, bordersize = S(1.5), radius = S(opt.radius or 14), margin = 0,
        padding = 0, padding_left = S(opt.pad or 6), padding_right = S(opt.pad or 6), padding_top = S(opt.vpad or 2), padding_bottom = S(opt.vpad or 2), child }
end

-- Full-width sheet at the bottom of the screen, rounded at the top.
local Sheet = FrameContainer:extend{ background = K.WHITE, bordersize = 0, margin = 0, padding = 0 }
function Sheet:paintTo(bb, x, y)
    local s, r, b = self:getSize(), S(16), S(1.5)
    bb:paintRoundedRect(x, y, s.w, s.h, K.BLACK, r)
    bb:paintRect(x, y + r, s.w, s.h - r, K.WHITE)
    bb:paintRoundedRect(x, y + b, s.w, s.h - b, K.WHITE, r)
    bb:paintRect(x, y + s.h - r, s.w, r, K.WHITE)
    self.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h }
    self[1]:paintTo(bb, x, y)
end
K.Sheet = Sheet

-- A floating window: `frame` at x,y; tapping outside calls on_dismiss.
local Float = InputContainer:extend{ name = "comfort_card", frame = nil, x = 0, y = 0, on_dismiss = nil }
function Float:init()
    local s = self.frame:getSize()
    self.region = Geom:new{ x = self.x, y = self.y, w = s.w, h = s.h }
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self[1] = self.frame
    self.ges_events = { TapOut = { GestureRange:new{ ges = "tap", range = self.dimen } }, SwipeOut = { GestureRange:new{ ges = "swipe", range = self.dimen } } }
    if Device:hasKeys() then self.key_events = { Close = { { Device.input.group.Back } } } end
end
function Float:paintTo(bb) self.frame:paintTo(bb, self.x, self.y) end
function Float:onShow() UIManager:setDirty(self, function() return "ui", self.region end) return true end
function Float:onCloseWidget() UIManager:setDirty(nil, function() return "ui", self.region end) end
function Float:onClose() UIManager:close(self) if self.on_dismiss then self.on_dismiss() end return true end
function Float:onTapOut(_, ges) if ges.pos:notIntersectWith(self.region) then self:onClose() end return true end
function Float:onSwipeOut(_, ges) if self.on_swipe then return self.on_swipe(ges) end return true end
K.safePaint(Float, "highlight")
K.Float = Float

-- Put a card next to some text boxes: below if it fits, else above, else at the bottom.
function K.near(frame, boxes)
    local s, W, H, gap = frame:getSize(), Screen:getWidth(), Screen:getHeight(), S(10)
    local x, y = math.floor((W - s.w) / 2), H - s.h - S(24)
    if boxes and #boxes > 0 then
        local top, bottom, l, r = H, 0, W, 0
        for _, b in ipairs(boxes) do
            top, bottom = math.min(top, b.y), math.max(bottom, b.y + b.h)
            l, r = math.min(l, b.x), math.max(r, b.x + b.w)
        end
        x = math.max(S(12), math.min(W - s.w - S(12), math.floor((l + r - s.w) / 2)))
        if bottom + gap + s.h < H - S(12) then y = bottom + gap elseif top - gap - s.h > S(8) then y = top - gap - s.h end
    end
    return x, y
end

return K
