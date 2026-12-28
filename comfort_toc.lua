-- Contents: the book's parts and chapters, how long each is, how far you are, and what you marked in it.
-- One long list that scrolls up and down. Tap a title to go there; tap an arrow to open or close what is inside it;
-- hold a title to look at the page first.
--
-- Built for speed. Rows are not widgets: they are painted straight from texts that are laid out once and kept, and only
-- the rows on screen exist at all. Scrolling repaints the rows and nothing else. See "Contents" in docs/DEVELOPMENT.md.
local K = require("comfort_kit")
local Bar = require("comfort_bar")
local Outline = require("comfort_outline")
local Scrub = require("comfort_scrub")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local ReaderToc = require("apps/reader/modules/readertoc")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = Device.screen
local _ = require("gettext")
local S = K.S

K.needs("toc", ReaderToc, "ReaderToc", "onShowToc", "fillToc")

local SIDE, HEAD, TITLE, ROW = 28, 64, 48, 42
local INDENT = 16 -- per level
local LENGTH, NUMBER, PAGE = 56, 34, 46
local ARROW = 20
local GRIP = 22 -- the touch area of the scroll bar
local MAX_DOTS = 4

local Contents = InputContainer:extend({ name = "comfort_toc", covers_fullscreen = true, first = 1 })

function Contents:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = {}
    for name, ges in pairs({
        Tap = "tap",
        Hold = "hold",
        Swipe = "swipe",
        Pan = "pan",
        PanRelease = "pan_release",
    }) do
        self.ges_events["Toc" .. name] = { GestureRange:new({ ges = ges, range = self.dimen }) }
    end
    if Device:hasKeys() then
        local group = Device.input.group
        self.key_events =
            { Close = { { group.Back } }, NextPage = { { group.PgFwd } }, PrevPage = { { group.PgBack } } }
    end
    self.outline = Outline.of(self.ui)
    self.nodes = self.outline.nodes
    self.marks = K.marks(self.ui)
    self.page = self.ui:getCurrentPage()
    self.here = self.outline:at(self.page)
    self.texts = {}
    self.arrows = { [true] = K.icon("up", ARROW), [false] = K.icon("chevron_down", ARROW) }
    self:frame()
    self:measure()
    self:openAround(self.here)
    self:collect()
    self:showNode(self.here)
    self[2] = self:foot() -- again: it says whether anything is open
end

-- What stays the same while the rows change: the header, the footer, and the room between them.
function Contents:frame()
    for i = 1, 2 do
        if self[i] then
            self[i]:free()
        end
    end
    self[1], self[2] = self:head(), self:foot()
    local top, height = self[1]:getSize().h, self.dimen.h
    self.row_h = S(ROW)
    self.per_screen = math.floor((height - top - S(K.FOOT)) / self.row_h)
    self.rows_region = Geom:new({ x = 0, y = top, w = self.dimen.w, h = height - top - S(K.FOOT) })
end

-- A bar of full length is a chapter 2.5 times the average, so that one giant doesn't flatten all the others.
-- The column for bare numbers is as wide as the longest of them.
function Contents:measure()
    local pages, chapters, longest = 0, 0, ""
    for _i, node in ipairs(self.nodes) do
        if node.children == 0 then
            pages, chapters = pages + node.last - node.page + 1, chapters + 1
            if #node.title > #longest and Outline.isBare(node.title) then
                longest = node.title
            end
        end
    end
    self.full_bar = math.max(1, chapters > 0 and 2.5 * pages / chapters or 1)
    local widest = K.text(longest, 16, { face = K.book(self.ui, 16), bold = true })
    self.column = math.max(S(NUMBER), widest:getSize().w + S(9))
    widest:free()
end

-- A short table of contents starts fully open. A long one shows its outline and the way to where you are.
function Contents:openAround(i)
    self.open = {}
    if #self.nodes <= 2 * self.per_screen then
        self:openAll()
        return
    end
    local node = i and self.nodes[i]
    while node do
        self.open[node.index] = node.children > 0 or nil
        node = self.nodes[node.parent]
    end
end
function Contents:openAll()
    for i, node in ipairs(self.nodes) do
        self.open[i] = node.children > 0 or nil
    end
end

local function lower(text) return Utf8Proc.lowercase(Utf8Proc.normalize_NFC(text)) end

-- self.rows = the entries to show, by index. A closed part is stepped over in one go, whatever it holds.
function Contents:collect()
    local rows, i, query = {}, 1, self.query and lower(self.query)
    while self.nodes[i] do
        local node = self.nodes[i]
        if query then
            local text = node.title .. " " .. (self.outline:opening(self.ui, i) or "")
            if lower(text):find(query, 1, true) then
                rows[#rows + 1] = i
            end
            i = i + 1
        else
            rows[#rows + 1] = i
            i = (node.children == 0 or self.open[i]) and i + 1 or node.stop
        end
    end
    self.rows = rows
end

-- ---- rows ----------------------------------------------------------------

function Contents:clamp(first) return math.max(1, math.min(first, #self.rows - self.per_screen + 1)) end

-- Scroll to an entry, or to the closed part around it, with some of what comes before it in view.
function Contents:showNode(i)
    local row = i and K.firstWhere(#self.rows, function(n) return self.rows[n] > i end) - 1 or 1
    self.first = self:clamp(row - math.floor(self.per_screen / 3))
end

-- The colours used in these pages, each once.
function Contents:colors(node)
    if not node.comfort_colors or node.comfort_marks ~= self.marks then
        local found, seen = {}, {}
        for _i, mark in ipairs(K.marksWithin(self.marks, node.page, node.last)) do
            if not seen[mark.slot] and #found < MAX_DOTS then
                seen[mark.slot] = true
                found[#found + 1] = K.spot(mark.color, 11)
            end
        end
        node.comfort_colors, node.comfort_marks = found, self.marks
    end
    return node.comfort_colors
end

-- The texts of a row, laid out the first time it is seen: { title, opening?, label }. A row looks different while it is
-- the current one, or a search result, so each look is kept by itself.
function Contents:textsOf(i, current, room)
    local kept = self.texts[i]
    if kept and kept.current == current and kept.query == self.query and kept.room == room then
        return kept
    end
    local node, ui = self.nodes[i], self.ui
    local unread = node.opening == nil
    if kept then
        self:drop(i)
    end
    kept = { current = current, query = self.query, room = room }
    local title = node.title ~= "" and node.title or "–"
    if node.children > 0 then
        kept.title = K.text(title, 16, { bold = true, max_width = room })
    else
        local opening = not (self.hurry and unread) and self.outline:opening(ui, i)
        local size = (opening or Outline.isBare(node.title)) and 16 or 18
        kept.title = K.text(title, size, { face = K.book(ui, size), bold = current, max_width = room })
        if opening then -- the number in its own column, so that the words line up
            local column = math.max(self.column, kept.title:getSize().w + S(8))
            local face = K.book(ui, 18)
            kept.opening = K.text(opening, 18, { face = face, bold = current, max_width = room - column })
            kept.column = column
        end
    end
    local label = self.query and self.outline:pathTo(i) or K.pageLabel(ui, node.page)
    local look = { bold = current, color = current and K.BLACK or K.GREY, max_width = self.query and S(170) }
    kept.label = K.text(label, self.query and 13 or 14, look)
    if not (self.hurry and unread) then
        self.texts[i] = kept
    end
    return kept
end
function Contents:drop(i)
    for _i, name in ipairs({ "title", "opening", "label" }) do
        if self.texts[i][name] then
            self.texts[i][name]:free()
        end
    end
    self.texts[i] = nil
end

function Contents:paintRow(bb, i, y)
    local node, W, h = self.nodes[i], self.dimen.w, self.row_h
    local is_part, is_open = node.children > 0 and not self.query, self.open[i] or false
    local inside = self.here and self.here >= i and self.here < node.stop
    local current = i == self.here or (inside and is_part and not is_open) or false
    if current then
        bb:paintRect(0, y, W, h, K.SHADE)
    end
    local function put(widget, x) widget:paintTo(bb, x, y + math.floor((h - widget:getSize().h) / 2)) end

    -- from the right edge inwards: page, length, colours
    local right = W - S(SIDE)
    local left = S(SIDE) + (self.query and 0 or S(INDENT) * math.min(4, node.level - 1))
    local edge = right - S(self.query and 176 or PAGE)
    if not self.query and not is_open then
        if not is_part then
            edge = edge - S(LENGTH)
            local pages = node.last - node.page + 1
            local width = math.max(S(3), math.floor(math.min(1, pages / self.full_bar) * S(LENGTH)))
            local read = math.floor(width * math.max(0, math.min(1, (self.page - node.page) / pages)))
            local top = y + math.floor((h - S(5)) / 2)
            bb:paintRect(edge + read, top, width - read, S(5), K.HAIR)
            bb:paintRect(edge, top, read, S(5), K.BLACK)
        end
        edge = edge - S(10)
        local colors = self:colors(node)
        for n = #colors, 1, -1 do
            edge = edge - S(11)
            put(colors[n], edge)
            edge = edge - S(3)
        end
    end

    local room = edge - S(6) - left - (is_part and S(ARROW + 8) or 0)
    local texts = self:textsOf(i, current, room)
    put(texts.title, left)
    if texts.opening then
        put(texts.opening, left + texts.column)
    end
    if is_part then -- the arrow follows the name; from there to the right is its touch area
        texts.arrow = left + texts.title:getSize().w + S(8)
        put(self.arrows[is_open], texts.arrow)
    end
    put(texts.label, right - texts.label:getSize().w)
end

function Contents:paintRows(bb)
    local region = self.rows_region
    bb:paintRect(region.x, region.y, region.w, region.h, K.WHITE)
    self.last = math.min(#self.rows, self.first + self.per_screen - 1)
    for n = self.first, self.last do
        self:paintRow(bb, self.rows[n], region.y + (n - self.first) * self.row_h)
    end
    if #self.rows == 0 then
        local empty = K.text(self.query and _("No chapter matches.") or _("This book has no contents."), 16)
        empty:paintTo(bb, math.floor((region.w - empty:getSize().w) / 2), region.y + S(50))
        empty:free()
    end
    if #self.rows > self.per_screen then -- the scroll bar: there is more, and this is where you are in it
        local track, x = self.per_screen * self.row_h, region.w - S(12)
        local thumb = math.max(S(36), math.floor(track * self.per_screen / #self.rows))
        local at = math.floor((track - thumb) * (self.first - 1) / (#self.rows - self.per_screen))
        bb:paintRect(x + S(2), region.y, S(1), track, K.HAIR)
        bb:paintRoundedRect(x, region.y + at, S(5), thumb, K.BLACK, S(2))
    end
end

-- ---- header and footer ---------------------------------------------------

-- With the reading bar: its icons, then the title. Without it, one line that holds both.
function Contents:head()
    local W = self.dimen.w
    local icons = Bar.icons(self.ui, "contents", function() self:onClose() end)
    local props = self.ui.doc_props or {}
    local name = self.query and "“" .. self.query .. "”" or props.display_title or _("Contents")
    local tools = HorizontalGroup:new({ align = "center" })
    if icons then
        if not self.query and #self.nodes > 0 then
            local find = _("Find a chapter")
            table.insert(tools, K.textButton(find, function() self:ask() end, { bold = false, size = 14, vpad = 6 }))
        end
    else
        table.insert(tools, K.iconButton("search", _("Find a chapter"), function() self:ask() end, { size = 22 }))
        table.insert(
            tools,
            K.iconButton("page", _("Look around the book"), function()
                UIManager:close(self)
                Scrub.show(self.ui)
            end, { size = 23 })
        )
    end
    table.insert(tools, K.iconButton("more", _("KOReader's own contents"), function() self:stock() end, { size = 22 }))
    if not icons then
        table.insert(tools, K.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }))
    end
    table.insert(tools, K.gap(14))
    local size = icons and 21 or 23
    local line = K.line(
        W,
        icons and TITLE or HEAD,
        HorizontalGroup:new({
            K.gap(SIDE),
            K.text(name, size, {
                face = K.book(self.ui, size),
                bold = true,
                max_width = W - S(SIDE + 10) - tools:getSize().w,
            }),
        }),
        tools
    )
    if icons then
        return VerticalGroup:new({ align = "left", icons, line })
    end
    local rule = LineWidget:new({ background = K.BLACK, dimen = Geom:new({ w = W - 2 * S(SIDE), h = S(1.5) }) })
    return VerticalGroup:new({ align = "left", line, HorizontalGroup:new({ K.gap(SIDE), rule }), K.vgap(2) })
end

function Contents:foot()
    local left
    if self.query then
        left = K.textButton(_("Show all"), function() self:search(nil) end, { plain = true, bold = false })
    elseif self:hasParts() then
        local any_open = next(self.open or {}) ~= nil
        left = K.textButton(any_open and _("Close all") or _("Open all"), function()
            self.open = {}
            if not any_open then
                self:openAll()
            end
            self:collect()
            self:showNode(self.here)
            self:refresh()
        end, { plain = true, bold = false })
    end
    local you = K.textButton(K.pageText(self.ui, self.page), function()
        self:openAround(self.here)
        self:collect()
        self:showNode(self.here)
        self:refresh()
    end, { plain = true, bold = false, hint = _("Your page") })
    return K.line(
        self.dimen.w,
        K.FOOT,
        left and HorizontalGroup:new({ K.gap(SIDE - 14), left }),
        self.here and not self.query and HorizontalGroup:new({ you, K.gap(SIDE - 14) }) or nil
    )
end
function Contents:hasParts()
    for _i, node in ipairs(self.nodes) do
        if node.children > 0 then
            return true
        end
    end
end

-- ---- drawing --------------------------------------------------------------

function Contents:paintTo(bb)
    if not self.drag then
        UIManager:nextTick(self.readAhead, self)
    end
    if self.rows_only then
        self.rows_only = nil
        return self:paintRows(bb)
    end
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, K.WHITE)
    self[1]:paintTo(bb, 0, 0)
    self:paintRows(bb)
    self[2]:paintTo(bb, 0, self.dimen.h - S(K.FOOT))
end
K.safePaint(Contents, "toc")

function Contents:refresh() -- everything: the header or footer changed too
    self:frame()
    self.rows_only = nil
    UIManager:setDirty(self, "ui")
    return true
end
-- Only the rows, from row `n` on. `mode` "fast" while a finger moves: black and white, but at once.
function Contents:refreshRows(mode, n)
    local region = self.rows_region
    local skip = n and (n - self.first) * self.row_h or 0
    self.rows_only = true
    UIManager:setDirty(self, mode or "ui", Geom:new({ x = 0, y = region.y + skip, w = region.w, h = region.h - skip }))
    return true
end

-- While you look at one screen, read how the chapters of the next begin: that is most of what a flick would wait for.
function Contents:readAhead()
    if self.closed or self.drag then
        return
    end
    for n = self.last + 1, math.min(#self.rows, self.last + self.per_screen - 1) do
        self.outline:opening(self.ui, self.rows[n])
    end
end

-- ---- moving ---------------------------------------------------------------

function Contents:scrollTo(first, mode)
    first = self:clamp(first)
    if first ~= self.first or (self.mode and not mode) then
        self.first, self.mode = first, mode
        self:refreshRows(mode)
    end
    return true
end
function Contents:onNextPage() return self:scrollTo(self.first + self.per_screen - 1) end
function Contents:onPrevPage() return self:scrollTo(self.first - self.per_screen + 1) end

function Contents:rowAt(pos)
    local region = self.rows_region
    if pos.y >= region.y and pos.y < region.y + region.h then
        return self.rows[self.first + math.floor((pos.y - region.y) / self.row_h)]
    end
end
function Contents:onGrip(pos)
    local region = self.rows_region
    return #self.rows > self.per_screen
        and pos.x >= region.w - S(GRIP)
        and pos.y >= region.y
        and pos.y < region.y + region.h
end
-- The row that belongs in the middle when the scroll bar is touched at this height.
function Contents:firstAt(pos)
    local region = self.rows_region
    local ratio = (pos.y - region.y) / (self.per_screen * self.row_h)
    return math.floor(ratio * #self.rows - self.per_screen / 2 + 0.5) + 1
end

function Contents:onArrow(i, pos)
    local arrow = not self.query and self.texts[i] and self.texts[i].arrow
    return arrow and pos.x >= arrow - S(6)
end

function Contents:onTocTap(_, ges)
    if self:onGrip(ges.pos) then
        return self:scrollTo(self:firstAt(ges.pos))
    end
    local i = self:rowAt(ges.pos)
    if i and self:onArrow(i, ges.pos) then
        self:toggle(i)
    elseif i then
        self:go(self.nodes[i])
    end
    return true
end
function Contents:onTocHold(_, ges)
    local i = self:rowAt(ges.pos)
    if i and self:onArrow(i, ges.pos) then
        K.explain(_("Arrow"), nil, Geom:new({ x = ges.pos.x, y = ges.pos.y, w = 1, h = S(20) }))
    elseif i then
        UIManager:close(self)
        Scrub.show(self.ui, { page = self.nodes[i].page })
    end
    return true
end
-- The rows follow the finger; on the scroll bar, the bar does.
function Contents:onTocPan(_, ges)
    local moved = ges.relative or { x = 0, y = 0 }
    if not self.drag then
        local from = { x = ges.pos.x - moved.x, y = ges.pos.y - moved.y }
        self.drag = { first = self.first, grip = self:onGrip(from) }
    end
    self.hurry = self.drag.grip -- flying past: don't stop to read how chapters begin
    if self.drag.grip then
        return self:scrollTo(self:firstAt(ges.pos), "fast")
    end
    return self:scrollTo(self.drag.first - math.floor(moved.y / self.row_h + 0.5), "fast")
end
function Contents:onTocPanRelease()
    self.drag, self.hurry = nil, nil
    if self.mode then
        self:scrollTo(self.first) -- once more, in full quality
    end
    return true
end
function Contents:onTocSwipe(_, ges)
    local drag = self.drag
    self.drag, self.hurry = nil, nil
    if drag and drag.grip then
        return self:scrollTo(self:firstAt(ges.end_pos or ges.pos))
    end
    local from = drag and drag.first or self.first
    if ges.direction == "north" then
        return self:scrollTo(from + self.per_screen - 1)
    elseif ges.direction == "south" then
        return self:scrollTo(from - self.per_screen + 1)
    end
    return self:onTocPanRelease()
end

-- Open or close what is inside an entry. Its row stays where it is; only what is below it changes.
function Contents:toggle(i)
    local had_open = next(self.open) ~= nil
    self.open[i] = not self.open[i] or nil
    local first = self.first
    self:collect()
    self.first = self:clamp(first)
    if had_open ~= (next(self.open) ~= nil) then -- "Close all" becomes "Open all"
        return self:refresh()
    end
    local row = K.firstWhere(#self.rows, function(n) return self.rows[n] >= i end)
    return self:refreshRows("ui", self.first == first and row or nil)
end
function Contents:go(node)
    UIManager:close(self)
    self.ui.link:addCurrentLocationToStack()
    if node.xpointer then
        self.ui:handleEvent(Event:new("GotoXPointer", node.xpointer, node.xpointer))
    else
        self.ui:handleEvent(Event:new("GotoPage", node.page))
    end
end
function Contents:search(text)
    self.query = text
    self:collect()
    self:showNode(not text and self.here or nil)
    self:refresh()
end
function Contents:ask()
    K.ask(_("Find a chapter"), self.query, _("Find"), function(text) self:search(text ~= "" and text or nil) end)
end
function Contents:stock()
    UIManager:close(self)
    self.ui.toc.comfort_stock = true
    self.ui.toc:onShowToc()
    self.ui.toc.comfort_stock = nil
end
function Contents:onClose()
    UIManager:close(self)
    return true
end
function Contents:onShow() UIManager:setDirty(self, "ui") end
function Contents:onCloseWidget()
    self.closed = true
    for i in pairs(self.texts) do
        self:drop(i)
    end
    UIManager:setDirty(nil, "ui")
end

K.replace(ReaderToc, "onShowToc", "toc", function(original, toc)
    if toc.comfort_stock or toc.search_string then
        return original(toc)
    end
    UIManager:show(Contents:new({ ui = toc.ui }))
    return true
end)
