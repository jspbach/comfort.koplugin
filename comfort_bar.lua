-- Reading bar: tap the top or bottom of the page for icons above and your place in the book below.
-- The row of icons stays on the contents and the list too, so each is one tap from the other.
-- KOReader's own menu is behind "…", and a swipe down from the top still opens it directly.
local K = require("comfort_kit")
local Outline = require("comfort_outline")
local Scrub = require("comfort_scrub")
local Device = require("device")
local Event = require("ui/event")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local ReaderConfig = require("apps/reader/modules/readerconfig")
local ReaderMenu = require("apps/reader/modules/readermenu")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local S = K.S

K.needs("bar", ReaderMenu, "ReaderMenu", "onTapShowMenu", "onShowMenu")
K.needs("bar", ReaderConfig, "ReaderConfig", "onTapShowConfigMenu", "onShowConfigMenu")

local Bar = {}
local HEIGHT, EDGE, CELL, ICON = 62, 10, 66, 29

-- ---- icons -------------------------------------------------------------

-- What each icon opens. Events rather than calls where KOReader has one, so that other plugins can answer too.
local ITEMS = {
    { id = "contents", icon = "contents", name = _("Contents"), open = function(ui) ui.toc:onShowToc() end },
    {
        id = "list",
        icon = "marker",
        name = _("Highlights and bookmarks"),
        open = function(ui) ui.bookmark:onShowBookmark() end,
    },
    {
        id = "search",
        icon = "search",
        name = _("Search the book"),
        open = function(ui) ui.search:onShowFulltextSearchInput() end,
    },
    {
        id = "text",
        name = _("Text and page"),
        open = function(ui)
            ui:handleEvent(
                Event:new(ui.rolling and K.typographer and K.on("type") and "ComfortType" or "ShowConfigMenu")
            )
        end,
    },
    {
        id = "light",
        icon = "light",
        name = _("Light"),
        shown = function() return Device:hasFrontlight() end,
        open = function(ui) ui:handleEvent(Event:new("ShowFlDialog")) end,
    },
}

-- The picture of one item. `lit` = you are on that screen: white on a black tile.
local Face = Widget:extend({ lit = false })
function Face:init()
    if self.item.icon then
        self.picture = K.icon(self.item.icon .. (self.lit and "_lit" or ""), ICON)
    else -- the one icon that is best said in letters, and in the book's own
        self.picture = K.text("Aa", 25, { face = K.book(self.ui, 25), bold = true })
    end
end
function Face:getSize() return Geom:new({ w = self.width, h = S(HEIGHT) }) end
function Face:free() self.picture:free() end
function Face:paintTo(bb, x, y)
    self.dimen = Geom:new({ x = x, y = y, w = self.width, h = S(HEIGHT) })
    if self.lit then
        local w, h = S(52), S(46)
        bb:paintRoundedRect(
            x + math.floor((self.width - w) / 2),
            y + math.floor((S(HEIGHT) - h) / 2),
            w,
            h,
            K.BLACK,
            S(11)
        )
    end
    local size = self.picture:getSize()
    local px, py = x + math.floor((self.width - size.w) / 2), y + math.floor((S(HEIGHT) - size.h) / 2)
    self.picture:paintTo(bb, px, py)
    if self.item.id == "list" then -- the marker writes in the colour you used last
        local highlight = self.ui.highlight
        local color = highlight:getHighlightColor(K.get("last_color") or "yellow")
        local lx, ly, lw, lh = px + S(3), py + size.h - S(7), size.w - 2 * S(3), S(6)
        bb:paintRect(lx, ly, lw, lh, K.BLACK)
        K.fill(bb, lx + S(1), ly + S(1), lw - 2 * S(1), lh - 2 * S(1), color)
    end
end

-- The row of icons, `current` lit. leave(going) closes the window it is on; going = another screen follows.
-- Returns nothing if the part is off, so that a screen can use its own header.
function Bar.icons(ui, current, leave)
    if not K.on("bar") then
        return
    end
    local ok, row = K.try("bar", function()
        local W = Screen:getWidth()
        local right = {}
        for _i, item in ipairs(ITEMS) do
            if not item.shown or item.shown() then
                right[#right + 1] = item
            end
        end
        -- as wide as looks good, narrower where seven don't fit
        local width = math.min(S(CELL), math.floor((W - 2 * S(EDGE)) / (#right + 2)))
        local group = HorizontalGroup:new({ align = "center" })
        for _i, item in ipairs(right) do
            local lit = item.id == current
            table.insert(
                group,
                K.Tap:new({
                    hint = item.name,
                    help = lit and _("You are here. Tap to go back to your page.") or nil,
                    callback = function()
                        leave(not lit)
                        if not lit then
                            item.open(ui)
                        end
                    end,
                    Face:new({ ui = ui, item = item, lit = lit, width = width }),
                })
            )
        end
        local size = { w = width / S(1), h = HEIGHT, size = ICON - 2 }
        table.insert(
            group,
            current and K.iconButton("close", _("Back to your page"), function() leave(false) end, size)
                or K.iconButton("more", _("KOReader's menu"), function()
                    leave(true)
                    ui.menu:onShowMenu()
                end, size)
        )
        table.insert(group, K.gap(EDGE))
        local library = K.iconButton("library", _("Library"), function()
            leave(true)
            UIManager:nextTick(function() ui:handleEvent(Event:new("Home")) end)
        end, size)
        return VerticalGroup:new({
            align = "left",
            K.line(W, HEIGHT, HorizontalGroup:new({ K.gap(EDGE), library }), group),
            LineWidget:new({ background = K.BLACK, dimen = Geom:new({ w = W, h = S(1.5) }) }),
        })
    end)
    return ok and row or nil
end

-- ---- your place --------------------------------------------------------

-- "IX  It was past one o'clock…" and how much of it is left; the chapters of the book; the page.
local function place(ui)
    local W = Screen:getWidth()
    local w = W - 2 * S(Scrub.SIDE)
    local page, total = ui:getCurrentPage(), ui.document:getPageCount()
    local outline = Outline.of(ui)
    local i = outline:at(page)
    local node = i and outline.nodes[i]
    local left = (node and node.last or total) - page
    local note = left == 0 and (node and _("Last page of the chapter") or _("Last page"))
        or left == 1 and _("1 page left")
        or T(_("%1 pages left"), left)
    local right = K.text(note, 15, { color = K.GREY })
    local title = node and node.title ~= "" and node.title or (ui.doc_props or {}).display_title or ""
    local opening = node and outline:opening(ui, i)
    title = K.text(opening and title .. "   " .. opening or title, 20, {
        face = K.book(ui, 20),
        bold = true,
        max_width = w - right:getSize().w - S(16),
    })

    local range = Scrub.rangeFor(ui, page, total)
    local bar = Scrub.Bar:new({
        width = w,
        height = S(K.CELL),
        first = range.first,
        last = range.last,
        starts = range.starts,
        page = page,
        marks = K.marksWithin(K.marks(ui), range.first, range.last),
    })
    local where = T(_("Page %1 of %2"), K.pageLabel(ui, page), K.pageLabel(ui, total))
    local percent = math.floor(page / total * 100 + 0.5) .. "%"
    local foot = K.line(
        w,
        24,
        K.text(where .. "  ·  " .. percent, 14, { color = K.GREY }),
        range.title and K.text(range.title, 14, { color = K.GREY, max_width = math.floor(w * 0.5) })
    )
    local rows = VerticalGroup:new({ align = "left", K.vgap(12), K.line(w, 30, title, right), bar, foot, K.vgap(12) })
    local group = VerticalGroup:new({
        align = "left",
        LineWidget:new({ background = K.BLACK, dimen = Geom:new({ w = W, h = S(1.5) }) }),
        K.box(W, rows:getSize().h, rows),
    })
    return group, bar
end

-- ---- window ------------------------------------------------------------

local Window = InputContainer:extend({ name = "comfort_bar" })

local function white(child)
    return FrameContainer:new({ background = K.WHITE, bordersize = 0, padding = 0, margin = 0, child })
end

function Window:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = {}
    for name, ges in pairs({
        Tap = "tap",
        Swipe = "swipe",
        Pan = "pan",
        Hold = "hold",
        HoldPan = "hold_pan",
        HoldRelease = "hold_release",
    }) do
        self.ges_events["Bar" .. name] = { GestureRange:new({ ges = ges, range = self.dimen }) }
    end
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    local icons = Bar.icons(self.ui, nil, function() self:onClose() end)
    if not icons then
        error("no icons: " .. tostring(K.off.bar))
    end
    local below
    below, self.bar = place(self.ui)
    self.top, self.bottom = white(icons), white(below)
    self[1], self[2] = self.top, self.bottom
    local above, under = self.top:getSize(), self.bottom:getSize()
    self.top_region = Geom:new({ x = 0, y = 0, w = above.w, h = above.h })
    self.bottom_region = Geom:new({ x = 0, y = self.dimen.h - under.h, w = under.w, h = under.h })
end
function Window:paintTo(bb, x, y)
    self.top:paintTo(bb, x, y)
    self.bottom:paintTo(bb, x, y + self.bottom_region.y)
end
K.safePaint(Window, "bar")

-- Only the two strips are redrawn: the page between them never flickers.
function Window:refresh(widget)
    UIManager:setDirty(widget, "ui", self.top_region)
    UIManager:setDirty(widget, "ui", self.bottom_region)
end
function Window:onShow()
    self:refresh(self)
    return true
end
function Window:onCloseWidget() self:refresh(nil) end
function Window:onClose()
    UIManager:close(self)
    return true
end

function Window:onBar(pos)
    local d = self.bar.dimen
    return d and pos.y >= d.y and pos.y < d.y + d.h
end
-- The bar only leads to the scrubber, at the page you touched. The book doesn't move.
function Window:look(pos, dragging)
    local page = self.bar:pageAt(pos.x)
    self:onClose()
    Scrub.show(self.ui, { page = page, dragging = dragging })
    return true
end
function Window:onBarTap(_, ges)
    if self:onBar(ges.pos) then
        return self:look(ges.pos)
    end
    if ges.pos:notIntersectWith(self.top_region) and ges.pos:notIntersectWith(self.bottom_region) then
        return self:onClose()
    end
    return true
end
function Window:onBarPan(_, ges)
    if self:onBar(ges.pos) then
        return self:look(ges.pos, true)
    end
    return true
end
Window.onBarHoldPan = Window.onBarPan
function Window:onBarSwipe(_, ges)
    if self:onBar(ges.pos) and (ges.direction == "west" or ges.direction == "east") then
        return self:look(ges.end_pos or ges.pos)
    end
    self:onClose()
    if ges.direction == "north" then
        Scrub.show(self.ui)
    end
    return true
end
function Window:onBarHold(_, ges)
    self.held = self:onBar(ges.pos)
    return true
end
function Window:onBarHoldRelease()
    if self.held then
        K.explain(_("Chapter bar"), nil, self.bar.dimen)
    end
    self.held = nil
    return true
end

-- ---- opening it --------------------------------------------------------

function Bar.show(ui)
    UIManager:show(Window:new({ ui = ui }))
    return true
end

-- Both of KOReader's tap areas lead here. Whoever set KOReader to open its menus by swipe only keeps that.
for _i, pair in ipairs({ { ReaderMenu, "onTapShowMenu" }, { ReaderConfig, "onTapShowConfigMenu" } }) do
    K.replace(pair[1], pair[2], "bar", function(original, module, ...)
        if module.activation_menu == "swipe" then
            return original(module, ...)
        end
        return Bar.show(module.ui)
    end)
end

return Bar
