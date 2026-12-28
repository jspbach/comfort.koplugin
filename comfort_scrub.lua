-- Scrubber: look around the book without losing your place.
-- One large page with its neighbours, or a grid; below them a bar cut into chapters.
--
-- Page pictures come from KOReader's own thumbnail service (ReaderThumbnail): it draws them in a
-- separate process and caches them. While you drag, only the sheet is redrawn; pictures are asked
-- for when the finger lifts. The book underneath never moves until you choose a page.
local K = require("comfort_kit")
local Outline = require("comfort_outline")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local ReaderThumbnail = require("apps/reader/modules/readerthumbnail")
local ReaderToc = require("apps/reader/modules/readertoc")
local RightContainer = require("ui/widget/container/rightcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local S = K.S

K.needs("scrub", ReaderThumbnail, "ReaderThumbnail", "getPageThumbnail", "cancelPageThumbnailRequests")
K.needs("scrub", ReaderToc, "ReaderToc", "getTocTicksFlattened", "getNextChapter", "getPreviousChapter")

local MAX_SEGMENTS = 150 -- with more chapters than this the bar shows one part of the book instead
local MIN_SEGMENTS = 3 -- but never a part with fewer chapters than this
local SIDE = 28
local BACKDROP = Blitbuffer.COLOR_GRAY_E

-- ---- chapters ----------------------------------------------------------

local function startsWithin(ticks, first, last)
    local starts = { first }
    for i = K.firstWhere(#ticks, function(n) return ticks[n] > first end), #ticks do
        if ticks[i] > last then
            break
        end
        starts[#starts + 1] = ticks[i]
    end
    return starts
end

-- What the bar covers: the whole book, or the part around `page` if the whole has too many chapters to see.
local function rangeFor(ui, page, total)
    local outline = Outline.of(ui)
    local ticks = ui.toc:getTocTicksFlattened()
    local range = { first = 1, last = total, whole = true }
    range.starts = startsWithin(ticks, 1, total)
    local level = 1
    while #range.starts > MAX_SEGMENTS do
        local section = outline:sectionAt(page, level)
        if not section then
            break
        end
        local starts = startsWithin(ticks, section.page, section.last)
        if #starts >= MIN_SEGMENTS then
            range = { first = section.page, last = section.last, title = section.title, starts = starts, level = level }
        end
        level = level + 1
    end
    return range
end

-- ---- bar ---------------------------------------------------------------

-- `starts` cut the bar into segments; read ones are black. `marks` = { { page, color } }.
local Bar = Widget:extend({ width = 0, height = 0, thick = 8, first = 1, last = 1, page = 1 })
function Bar:getSize() return Geom:new({ w = self.width, h = self.height }) end
function Bar:xOf(page) return math.floor((page - self.first) / math.max(1, self.last - self.first + 1) * self.width) end
function Bar:pageAt(x)
    local ratio = math.max(0, math.min(1, (x - self.dimen.x) / self.width))
    return math.min(self.last, self.first + math.floor(ratio * (self.last - self.first + 1)))
end
function Bar:paintTo(bb, x, y)
    self.dimen = Geom:new({ x = x, y = y, w = self.width, h = self.height })
    local crowded = self.width / #self.starts < S(10) -- wide gaps would look like a barcode
    local thick, gap = S(self.thick), crowded and 1 or S(2)
    local top = y + math.floor((self.height - thick) / 2)
    local now = self:xOf(self.page)
    for i, start in ipairs(self.starts) do
        local from = self:xOf(start)
        local to = self.starts[i + 1] and self:xOf(self.starts[i + 1]) - gap or self.width
        if to > from then
            K.fill(bb, x + from, top, to - from, thick, K.HAIR)
            if now > from then
                K.fill(bb, x + from, top, math.min(now, to) - from, thick, K.BLACK)
            end
        end
    end
    if not self.marks then -- the thin whole-book strip stops here
        return
    end

    for _i, mark in ipairs(self.marks) do
        local mx = x + self:xOf(mark.page) - S(3)
        K.fill(bb, mx, y + S(2), S(7), S(12), K.BLACK)
        K.fill(bb, mx + S(1), y + S(3), S(5), S(10), mark.color)
    end
    K.fill(bb, x + now - S(4), top - S(7), S(9), thick + S(14), K.WHITE)
    K.fill(bb, x + now - S(2), top - S(5), S(5), thick + S(10), K.BLACK)
    if self.origin and self.origin ~= self.page and self.origin >= self.first and self.origin <= self.last then
        local ox, oy = x + self:xOf(self.origin), top + thick + S(3)
        for i = 0, S(7) do
            K.fill(bb, ox - math.floor(i / 2), oy + i, i + 1, 1, K.BLACK)
        end
    end
end

-- ---- window ------------------------------------------------------------

local Scrub = InputContainer:extend({ name = "comfort_scrub", covers_fullscreen = true })

function Scrub:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.total = self.ui.document:getPageCount()
    self.origin = self.ui:getCurrentPage()
    self.page = self.page or self.origin
    self.grid = K.get("scrub_grid", false)
    self.tiles = {}
    self.batch = "comfort_scrub_" .. tostring(self)
    self.marks = K.marks(self.ui)
    self.ges_events = {}
    for name, ges in pairs({
        Tap = "tap",
        Pan = "pan",
        PanRelease = "pan_release",
        Swipe = "swipe",
        Hold = "hold",
        HoldPan = "hold_pan",
        HoldRelease = "hold_release",
    }) do
        self.ges_events["Scrub" .. name] = { GestureRange:new({ ges = ges, range = self.dimen }) }
    end
    if Device:hasKeys() then
        local group = Device.input.group
        self.key_events =
            { Close = { { group.Back } }, NextPage = { { group.PgFwd } }, PrevPage = { { group.PgBack } } }
    end
    self:layout()
    if not self.dragging then
        self:requestTiles()
    end
end

function Scrub:sheet()
    local W = self.dimen.w
    local w = W - 2 * S(SIDE)
    local range = self.range
    if not range or self.page < range.first or self.page > range.last then
        range = rangeFor(self.ui, self.page, self.total)
        range.marks = K.marksWithin(self.marks, range.first, range.last)
        self.range = range
    end
    local function line(h, left, right)
        return OverlapGroup:new({
            dimen = Geom:new({ w = w, h = S(h) }),
            LeftContainer:new({ dimen = Geom:new({ w = w, h = S(h) }), left }),
            RightContainer:new({ dimen = Geom:new({ w = w, h = S(h) }), right }),
        })
    end

    local title = Outline.of(self.ui):titleAt(self.page)
    local place = T(_("Page %1 of %2"), K.pageLabel(self.ui, self.page), K.pageLabel(self.ui, self.total))
    local tools = HorizontalGroup:new({
        align = "center",
        K.iconButton(
            self.grid and "page" or "grid",
            self.grid and _("One large page") or _("Several pages"),
            function() self:toggleGrid() end
        ),
        K.iconButton("contents", _("Contents"), function()
            self:close()
            self.ui.toc:onShowToc()
        end),
        K.iconButton("close", _("Back to your page"), function() self:close() end),
    })
    local text_w = w - tools:getSize().w - S(8)
    local head = line(
        58,
        VerticalGroup:new({
            align = "left",
            K.text(
                title ~= "" and title or _("No chapter"),
                20,
                { face = K.book(self.ui, 20), bold = true, max_width = text_w }
            ),
            K.text(place, 14, { color = K.GREY, max_width = text_w }),
        }),
        tools
    )

    local old = self.bar -- keep its place on screen: a drag may ask before the next repaint
    self.bar = Bar:new({
        dimen = old and old.dimen or Geom:new({ x = S(SIDE), y = -1, w = w, h = 0 }), -- not painted yet: x is known
        width = w,
        height = S(46),
        first = range.first,
        last = range.last,
        starts = range.starts,
        page = self.page,
        origin = self.origin,
        marks = range.marks,
    })
    local rows = VerticalGroup:new({ align = "center", K.vgap(8), head })
    local old_strip = self.strip
    self.strip = nil
    if not range.whole then
        table.insert(
            rows,
            line(
                22,
                K.text(range.title or "", 14, { bold = true, max_width = w * 0.65 }),
                K.text(
                    T(_("%1 of the book"), math.floor(self.page / self.total * 100 + 0.5) .. "%"),
                    14,
                    { color = K.GREY }
                )
            )
        )
    end
    table.insert(rows, self.bar)
    if not range.whole then
        self.strip = Bar:new({
            dimen = old_strip and old_strip.dimen,
            width = w,
            height = S(24),
            thick = 5,
            first = 1,
            last = self.total,
            starts = self:partStarts(range.level),
            page = self.page,
        })
        table.insert(rows, self.strip)
    end

    local moved = self.page ~= self.origin
    local middle = HorizontalGroup:new({ align = "center" })
    if moved then
        table.insert(
            middle,
            K.textButton(
                T(_("Back to %1"), K.pageLabel(self.ui, self.origin)),
                function() self:close() end,
                { size = 16, vpad = 9, hint = _("Stay") }
            )
        )
        table.insert(middle, K.gap(8))
        table.insert(
            middle,
            K.textButton(
                T(_("Go to %1"), K.pageLabel(self.ui, self.page)),
                function() self:go(self.page) end,
                { filled = true, size = 16, vpad = 9, hint = _("Go") }
            )
        )
    else
        table.insert(middle, K.text(_("You are here"), 15, { color = K.GREY }))
    end
    local step = self.grid and self.per_grid or 1
    local function arrows(...)
        local group = HorizontalGroup:new({ align = "center" })
        for _i, b in ipairs({ ... }) do
            table.insert(
                group,
                K.iconButton(
                    b[1],
                    b[2],
                    function() self:move(b[3]()) end,
                    { hold = b[4] and function() self:move(b[4]) end }
                )
            )
        end
        return group
    end
    local buttons = line(
        60,
        arrows({
            "chapter_prev",
            _("Previous chapter"),
            function() return self.ui.toc:getPreviousChapter(self.page) or 1 end,
        }, { "prev", _("Earlier"), function() return self.page - step end, self.page - 10 * step }),
        arrows({ "next", _("Next"), function() return self.page + step end, self.page + 10 * step }, {
            "chapter_next",
            _("Next chapter"),
            function() return self.ui.toc:getNextChapter(self.page) or self.total end,
        })
    )
    table.insert(buttons, K.box(w, S(60), middle))
    table.insert(rows, buttons)
    table.insert(rows, K.vgap(4))
    return K.Sheet:new({ K.box(W, rows:getSize().h, rows) })
end

-- Cuts of the thin strip: every section as large as the one on the main bar.
function Scrub:partStarts(level)
    self.parts = self.parts or {}
    if not self.parts[level] then
        local starts = { 1 }
        for _i, entry in ipairs(Outline.of(self.ui).nodes) do
            if entry.level <= level and entry.page > starts[#starts] then
                starts[#starts + 1] = entry.page
            end
        end
        self.parts[level] = starts
    end
    return self.parts[level]
end

-- Work out the sheet and where each page picture goes: self.cards = { { page, x, y, w, h } }.
function Scrub:layout()
    if self.sheet_widget then
        self.sheet_widget:free()
    end
    self.sheet_widget = self:sheet()
    self[1] = self.sheet_widget
    local W, H = self.dimen.w, self.dimen.h
    local sheet_h = self.sheet_widget:getSize().h
    self.sheet_region = Geom:new({ x = 0, y = H - sheet_h, w = W, h = sheet_h })
    local room, gap = H - sheet_h, S(16)
    self.cards = {}
    if self.grid then
        local label = S(26)
        local cols = W > H and 5 or 3
        local w = math.floor((W - (cols + 1) * gap) / cols)
        local h = math.floor(w * H / W)
        local rows = math.max(1, math.floor((room - gap) / (h + label)))
        if h + label + gap > room then -- landscape: one row, as tall as fits
            h = room - label - gap
            w = math.floor(h * W / H)
            cols = math.max(1, math.floor((W - gap) / (w + gap)))
        end
        self.per_grid = cols * rows
        local first = self.page - (self.page - 1) % self.per_grid
        local left = math.floor((W - cols * w - (cols - 1) * gap) / 2)
        local top = math.floor((room - rows * (h + label)) / 2) + S(4)
        for i = 0, self.per_grid - 1 do
            if first + i <= self.total then
                self.cards[#self.cards + 1] = {
                    page = first + i,
                    w = w,
                    h = h,
                    label = label,
                    x = left + (i % cols) * (w + gap),
                    y = top + math.floor(i / cols) * (h + label),
                }
            end
        end
    else
        local h = room - 2 * S(20)
        local w = math.floor(h * W / H)
        local x = math.floor((W - w) / 2)
        for i = -1, 1 do
            local page = self.page + i
            if page >= 1 and page <= self.total then
                self.cards[#self.cards + 1] = { page = page, w = w, h = h, x = x + i * (w + gap), y = S(20) }
            end
        end
    end
end

-- ---- pictures ----------------------------------------------------------

function Scrub:requestTiles()
    local thumbnail = self.ui.thumbnail
    thumbnail:cancelPageThumbnailRequests(self.batch)
    local wanted, kept = {}, {}
    for _i, card in ipairs(self.cards) do
        wanted[#wanted + 1] = card.page
    end
    table.sort(wanted, function(a, b) return math.abs(a - self.page) < math.abs(b - self.page) end)
    local w, h = self.cards[1].w, self.cards[1].h
    local size = w .. "x" .. h
    if not self.grid then -- have the next swipe ready
        wanted[#wanted + 1] = self.page + 2
        wanted[#wanted + 1] = self.page - 2
    end
    for _i, page in ipairs(wanted) do
        if page >= 1 and page <= self.total then
            kept[page] = self.tiles_size == size and self.tiles[page] or nil
        end
    end
    self.tiles, self.tiles_size = kept, size
    for _i, page in ipairs(wanted) do
        if page >= 1 and page <= self.total and not kept[page] then
            thumbnail:getPageThumbnail(page, w, h, self.batch, function(tile, _batch, delayed)
                if not tile or self.closed or self.tiles_size ~= size then
                    return
                end
                self.tiles[page] = tile
                if not delayed then
                    return
                end
                for _i, card in ipairs(self.cards) do
                    if card.page == page then
                        UIManager:setDirty(
                            self,
                            "ui",
                            Geom:new({ x = math.max(0, card.x), y = card.y, w = card.w, h = card.h })
                        )
                    end
                end
            end)
        end
    end
end

function Scrub:paintCard(bb, x, y, card)
    local px, py, line = x + card.x, y + card.y, S(1.5)
    local current = self.grid and card.page == self.page
    if current then
        line = S(3)
    end
    -- a neighbour hangs over the screen edge: paint only the part that shows
    local left, right = math.max(px, x), math.min(px + card.w, x + self.dimen.w)
    if right <= left then
        return
    end
    bb:paintRect(left, py, right - left, card.h, K.WHITE)
    local tile = self.tiles[card.page]
    if tile and tile.bb then
        local tx, ty =
            px + math.floor((card.w - tile.bb:getWidth()) / 2), py + math.floor((card.h - tile.bb:getHeight()) / 2)
        local from = math.max(0, x - tx)
        local w = math.min(tile.bb:getWidth() - from, x + self.dimen.w - (tx + from))
        if w > 0 then
            bb:blitFrom(tile.bb, tx + from, ty, from, 0, w, tile.bb:getHeight())
        end
    else
        local number = K.text(K.pageLabel(self.ui, card.page), self.grid and 20 or 34, { color = K.GREY })
        local size = number:getSize()
        local nx = px + math.floor((card.w - size.w) / 2)
        if nx >= x and nx + size.w <= x + self.dimen.w then
            number:paintTo(bb, nx, py + math.floor((card.h - size.h) / 2))
        end
        number:free()
    end
    bb:paintRect(left, py, right - left, line, K.BLACK)
    bb:paintRect(left, py + card.h - line, right - left, line, K.BLACK)
    if px >= x then
        bb:paintRect(px, py, line, card.h, K.BLACK)
    end
    if px + card.w <= x + self.dimen.w then
        bb:paintRect(px + card.w - line, py, line, card.h, K.BLACK)
    end
    if card.label then
        local here = card.page == self.origin
        local label = K.text(
            here and T(_("%1, you are here"), K.pageLabel(self.ui, card.page)) or K.pageLabel(self.ui, card.page),
            14,
            { bold = current, max_width = card.w }
        )
        label:paintTo(bb, px + math.floor((card.w - label:getSize().w) / 2), py + card.h + S(3))
        label:free()
    end
end

function Scrub:paintTo(bb, x, y)
    local room = self.dimen.h - self.sheet_region.h
    bb:paintRect(x, y, self.dimen.w, room + S(16), BACKDROP) -- S(16): behind the sheet's round corners
    if not self.dragging then
        for _i, card in ipairs(self.cards) do
            self:paintCard(bb, x, y, card)
        end
    elseif self.big then
        self.big:free()
    end
    if self.dragging then -- the number is what you steer by
        self.big = K.text(K.pageLabel(self.ui, self.page), 64, { bold = true })
        local size = self.big:getSize()
        self.big:paintTo(bb, x + math.floor((self.dimen.w - size.w) / 2), y + math.floor((room - size.h) / 2))
    end
    self.sheet_widget:paintTo(bb, x, y + room)
end
K.safePaint(Scrub, "scrub")

-- ---- moving ------------------------------------------------------------

function Scrub:move(page, dragging)
    page = math.max(1, math.min(self.total, page))
    if page == self.page and dragging == self.dragging then
        return
    end
    local was = self.dragging
    self.page, self.dragging = page, dragging
    self:layout()
    if dragging then
        self.ui.thumbnail:cancelPageThumbnailRequests(self.batch)
        UIManager:setDirty(self, was and "fast" or "ui")
    else
        self:requestTiles()
        UIManager:setDirty(self, "ui")
    end
end

function Scrub:toggleGrid()
    self.grid = not self.grid
    K.set("scrub_grid", self.grid)
    self:layout()
    self:requestTiles()
    UIManager:setDirty(self, "ui")
end

function Scrub:go(page)
    self:close()
    if page == self.origin then
        return
    end
    self.ui.link:addCurrentLocationToStack() -- this is also what shows the return button
    self.ui:handleEvent(Event:new("GotoPage", page))
end

function Scrub:barUnder(pos)
    for _i, bar in ipairs({ self.bar, self.strip }) do
        if bar.dimen and pos.y >= bar.dimen.y and pos.y < bar.dimen.y + bar.dimen.h then
            return bar
        end
    end
end

function Scrub:onScrubTap(_, ges)
    local bar = self:barUnder(ges.pos)
    if bar then
        self:move(bar:pageAt(ges.pos.x))
        return true
    end
    for _i, card in ipairs(self.cards) do
        if
            ges.pos.x >= card.x
            and ges.pos.x < card.x + card.w
            and ges.pos.y >= card.y
            and ges.pos.y < card.y + card.h + (card.label or 0)
        then
            if self.grid or card.page == self.page then
                self:go(card.page)
            else
                self:move(card.page)
            end
            return true
        end
    end
    return true
end
function Scrub:onScrubPan(_, ges)
    if self.opening then
        return true
    end
    if self.drag_bar == nil then -- decided by where the drag starts
        local bar = self:barUnder(ges.pos)
        self.drag_bar = bar and (bar == self.strip and "strip" or "bar") or false
    end
    if self.drag_bar then
        self:move(self[self.drag_bar]:pageAt(ges.pos.x), true)
    end
    return true
end
-- A finger that rests on the bar and lifts again wants to know; one that moves on is dragging.
function Scrub:onScrubHold(_, ges)
    self.held = self:barUnder(ges.pos)
    return true
end
function Scrub:onScrubHoldPan(_, ges)
    self.held = nil
    return self:onScrubPan(nil, ges)
end
function Scrub:onScrubPanRelease()
    self.opening = nil
    self.drag_bar = nil
    if self.dragging then
        self:move(self.page, nil)
    end
    return true
end
function Scrub:onScrubHoldRelease()
    if self.held then
        K.explain(_("Chapter bar"), nil, self.held.dimen)
    end
    self.held = nil
    return self:onScrubPanRelease()
end
function Scrub:onScrubSwipe(_, ges)
    if self.opening then
        self.opening = nil
        return true
    end
    local bar = self.drag_bar and self[self.drag_bar] or self:barUnder(ges.pos)
    self.drag_bar = nil
    if bar then -- a quick flick along the bar ends as a swipe
        self:move(bar:pageAt((ges.end_pos or ges.pos).x), nil)
        return true
    end
    if ges.direction == "south" then
        return self:onClose()
    end
    if ges.direction == "north" then -- up, and up again: the contents
        self:close()
        self.ui.toc:onShowToc()
        return true
    end
    if ges.direction == "west" then
        self:onNextPage()
    elseif ges.direction == "east" then
        self:onPrevPage()
    end
    return true
end
function Scrub:onNextPage()
    self:move(self.page + (self.grid and self.per_grid or 1))
    return true
end
function Scrub:onPrevPage()
    self:move(self.page - (self.grid and self.per_grid or 1))
    return true
end
function Scrub:onClose()
    self:close()
    return true
end
function Scrub:close() UIManager:close(self) end
function Scrub:onShow()
    UIManager:setDirty(self, "ui")
    return true
end
function Scrub:onCloseWidget()
    self.closed = true
    self.ui.thumbnail:cancelPageThumbnailRequests(self.batch)
    if self.ui.thumbnail.tidyCache then
        self.ui.thumbnail:tidyCache()
    end
    UIManager:setDirty(nil, "ui")
end

-- ---- opening it --------------------------------------------------------

-- The reading bar shows the same bar of chapters.
local M = { Bar = Bar, rangeFor = rangeFor, SIDE = SIDE }
-- opt.page = where to start looking, if not at the open page
-- opt.opening = the finger that opened it is still on the screen; ignore it until it lifts
-- opt.dragging = that finger is on the bar and goes on dragging
function M.show(ui, opt)
    if not K.on("scrub") then
        return
    end
    opt = opt or {}
    K.try(
        "scrub",
        function()
            UIManager:show(Scrub:new({
                ui = ui,
                page = opt.page,
                opening = opt.opening,
                dragging = opt.dragging,
                drag_bar = opt.dragging and "bar" or nil,
            }))
        end
    )
end

-- Swipe up from the bottom edge. Tapping there still opens KOReader's bottom menu, and the outer
-- edges are left to KOReader's brightness swipes. KOReader reacts to the slow version of the same
-- movement ("pan") too, so both have to be taken over.
function M.setup(ui)
    local zones = {}
    for _i, ges in ipairs({ "swipe", "pan" }) do
        zones[#zones + 1] = {
            id = "comfort_scrub_" .. ges,
            ges = ges,
            overrides = K.allZones(ui),
            screen_zone = { ratio_x = 0.15, ratio_y = 0.86, ratio_w = 0.7, ratio_h = 0.14 },
            handler = function(event)
                if event.direction ~= "north" or not K.on("scrub") or not K.get("scrub_swipe", true) then
                    return
                end
                M.show(ui, { opening = ges == "pan" })
                return true
            end,
        }
    end
    ui:registerTouchZones(zones)
end

return M
