-- Contents: the book's parts and chapters, how long each is, how far you are, and what you marked in it.
-- Tap a chapter to go there, a part to open or close it; hold either to look at the page first.
local K = require("comfort_kit")
local Outline = require("comfort_outline")
local Scrub = require("comfort_scrub")
local Device = require("device")
local Event = require("ui/event")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local ReaderToc = require("apps/reader/modules/readertoc")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local RightContainer = require("ui/widget/container/rightcontainer")
local Screen = Device.screen
local _ = require("gettext")
local S = K.S

K.needs("toc", ReaderToc, "ReaderToc", "onShowToc", "fillToc")

local SIDE, HEAD, ROW = 28, 64, 42
local INDENT = 16 -- per level
local BAR, NUMBER, PAGE = 56, 34, 46
local MAX_DOTS = 4

local Contents = InputContainer:extend({ name = "comfort_toc", covers_fullscreen = true, first = 1 })

function Contents:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = { Swipe = { GestureRange:new({ ges = "swipe", range = self.dimen }) } }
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
    self.per_screen = math.floor((self.dimen.h - S(HEAD) - S(K.FOOT) - S(4)) / S(ROW))
    self:measure()
    self:openAround(self.here)
    self:collect()
    self:showNode(self.here)
    self:build()
end

-- A bar of full length is a chapter 2.5 times the average, so that one giant doesn't flatten all the others.
function Contents:measure()
    local pages, chapters, self_has_parts = 0, 0, false
    for _, node in ipairs(self.nodes) do
        if node.children == 0 then
            pages, chapters = pages + node.last - node.page + 1, chapters + 1
        else
            self_has_parts = true
        end
    end
    self.full_bar = math.max(1, chapters > 0 and 2.5 * pages / chapters or 1)
    self.has_parts = self_has_parts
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

-- Turn to the screen that shows an entry, or the closed part around it.
function Contents:showNode(i)
    local row = i and K.firstWhere(#self.rows, function(n) return self.rows[n] > i end) - 1 or 1
    row = math.max(1, row)
    self.first = row - (row - 1) % self.per_screen
end

function Contents:lengthBar(node)
    local pages = node.last - node.page + 1
    local width = math.max(S(3), math.floor(math.min(1, pages / self.full_bar) * S(BAR)))
    local read = math.max(0, math.min(1, (self.page - node.page) / pages))
    local black = math.floor(width * read)
    local bar = HorizontalGroup:new({ align = "center" })
    for _, part in ipairs({ { black, K.BLACK }, { width - black, K.HAIR } }) do
        if part[1] > 0 then
            table.insert(bar, LineWidget:new({ background = part[2], dimen = Geom:new({ w = part[1], h = S(5) }) }))
        end
    end
    return LeftContainer:new({ dimen = Geom:new({ w = S(BAR), h = S(ROW) }), bar })
end

-- One small dot per colour used in these pages. Parts show theirs only while closed.
function Contents:dots(node)
    local group, seen, count = HorizontalGroup:new({ align = "center" }), {}, 0
    for _, mark in ipairs(K.marksWithin(self.marks, node.page, node.last)) do
        if not seen[mark.slot] and count < MAX_DOTS then
            seen[mark.slot], count = true, count + 1
            table.insert(group, K.gap(3))
            table.insert(group, K.spot(mark.color, 11))
        end
    end
    table.insert(group, K.gap(10))
    return group
end

function Contents:row(i)
    local node, W = self.nodes[i], self.dimen.w
    local is_part, is_open = node.children > 0, self.open[i]
    local inside = self.here and self.here >= i and self.here < node.stop
    local current = i == self.here or (inside and is_part and not is_open)
    local indent = self.query and 0 or S(INDENT) * math.min(4, node.level - 1)
    local right = HorizontalGroup:new({ align = "center" })
    if self.query then -- out of its place, so say where it belongs
        table.insert(right, K.text(self.outline:pathTo(i), 13, { color = K.GREY, max_width = S(170) }))
        table.insert(right, K.gap(4))
    elseif not (is_part and is_open) then
        table.insert(right, self:dots(node))
        if not is_part then
            table.insert(right, self:lengthBar(node))
        end
    end
    local color = current and K.BLACK or K.GREY
    local mark = is_part and not self.query and K.icon(is_open and "up" or "chevron_down", 20)
        or K.text(K.pageLabel(self.ui, node.page), 14, { bold = current, color = color })
    table.insert(right, RightContainer:new({ dimen = Geom:new({ w = S(PAGE), h = S(ROW) }), mark }))
    local room = W - 2 * S(SIDE) - indent - right:getSize().w - S(6)
    local title = node.title ~= "" and node.title or "–"
    local opening = self.outline:opening(self.ui, i)
    local text
    if is_part then
        text = K.text(title, 16, { bold = true, max_width = room })
    elseif opening then -- the number in its own column, so that the words line up
        local face = K.book(self.ui, 18)
        local number = K.text(title, 16, { face = K.book(self.ui, 16), bold = current })
        local column = math.max(self.column, number:getSize().w + S(8))
        text = HorizontalGroup:new({
            align = "center",
            LeftContainer:new({ dimen = Geom:new({ w = column, h = S(ROW) }), number }),
            K.text(opening, 18, { face = face, bold = current, max_width = room - column }),
        })
    else
        text = K.text(title, 18, { face = K.book(self.ui, 18), bold = current, max_width = room })
    end
    local line = K.line(
        W,
        ROW,
        HorizontalGroup:new({ align = "center", HorizontalSpan:new({ width = S(SIDE) + indent }), text }),
        HorizontalGroup:new({ align = "center", right, K.gap(SIDE) })
    )
    return K.Tap:new({
        callback = function()
            if is_part and not self.query then
                self:toggle(i)
            else
                self:go(node)
            end
        end,
        hold_callback = function()
            UIManager:close(self)
            Scrub.show(self.ui, nil, node.page)
        end,
        FrameContainer:new({
            background = current and K.SHADE or K.WHITE,
            bordersize = 0,
            padding = 0,
            margin = 0,
            line,
        }),
    })
end

function Contents:build()
    if self[1] then
        self[1]:free()
    end
    local W = self.dimen.w
    local props = self.ui.doc_props or {}
    local name = self.query and "“" .. self.query .. "”" or props.display_title or _("Contents")
    local head = K.line(
        W,
        HEAD,
        HorizontalGroup:new({
            K.gap(SIDE),
            K.text(name, 23, { face = K.book(self.ui, 23), bold = true, max_width = W - S(SIDE + 4 * K.CELL + 20) }),
        }),
        HorizontalGroup:new({
            K.iconButton("search", _("Find a chapter"), function() self:ask() end, { size = 22 }),
            K.iconButton("page", _("Look around the book"), function()
                UIManager:close(self)
                Scrub.show(self.ui)
            end, { size = 23 }),
            K.iconButton("more", _("KOReader's own contents"), function() self:stock() end, { size = 22 }),
            K.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }),
            K.gap(14),
        })
    )
    local body = VerticalGroup:new({ align = "left" })
    self.last = math.min(#self.rows, self.first + self.per_screen - 1)
    self.column = S(NUMBER) -- as wide as the widest chapter number on this screen
    for n = self.first, self.last do
        local i = self.rows[n]
        if self.outline:opening(self.ui, i) then
            local number = K.text(self.nodes[i].title, 16, { face = K.book(self.ui, 16), bold = true })
            self.column = math.max(self.column, number:getSize().w + S(9))
            number:free()
        end
    end
    for n = self.first, self.last do
        table.insert(body, self:row(self.rows[n]))
    end
    local used = (self.last - self.first + 1) * S(ROW)
    if #self.rows == 0 then
        used = S(120)
        local empty = self.query and _("No chapter matches.") or _("This book has no contents.")
        table.insert(body, K.box(W, used, K.text(empty, 16, { color = K.GREY })))
    end

    local left
    if self.query then
        left = K.textButton(_("Show all"), function() self:search(nil) end, { plain = true, bold = false })
    elseif self.has_parts then
        local any_open = next(self.open) ~= nil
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
    local pages = math.ceil(#self.rows / self.per_screen)
    local middle = HorizontalGroup:new({ align = "center" })
    if pages > 1 then
        local at = math.floor((self.first - 1) / self.per_screen) + 1
        table.insert(middle, at > 1 and K.iconButton("prev", nil, function() self:onPrevPage() end) or K.gap(K.CELL))
        table.insert(middle, K.text(at .. " / " .. pages, 15, { color = K.GREY }))
        table.insert(
            middle,
            at < pages and K.iconButton("next", nil, function() self:onNextPage() end) or K.gap(K.CELL)
        )
    end
    local you = K.textButton(K.pageText(self.ui, self.page), function()
        self:openAround(self.here)
        self:collect()
        self:showNode(self.here)
        self:refresh()
    end, { plain = true, bold = false })
    local foot = K.line(
        W,
        K.FOOT,
        left and HorizontalGroup:new({ K.gap(SIDE - 14), left }),
        self.here and not self.query and HorizontalGroup:new({ you, K.gap(SIDE - 14) }) or nil,
        middle
    )
    self[1] = K.fullPage(self.dimen, {
        head,
        HorizontalGroup:new({
            K.gap(SIDE),
            LineWidget:new({ background = K.BLACK, dimen = Geom:new({ w = W - 2 * S(SIDE), h = S(1.5) }) }),
        }),
        K.vgap(2),
        body,
        VerticalSpan:new({ width = math.max(0, self.dimen.h - S(HEAD) - S(1.5) - S(2) - S(K.FOOT) - used) }),
        foot,
    })
end

function Contents:refresh()
    self:build()
    UIManager:setDirty(self, "ui")
    return true
end
function Contents:toggle(i)
    self.open[i] = not self.open[i] or nil
    self:collect()
    self:refresh()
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
function Contents:onNextPage()
    if self.last < #self.rows then
        self.first = self.last + 1
        self:refresh()
    end
    return true
end
function Contents:onPrevPage()
    if self.first > 1 then
        self.first = math.max(1, self.first - self.per_screen)
        self:refresh()
    end
    return true
end
function Contents:onSwipe(_, ges)
    if ges.direction == "west" or ges.direction == "north" then
        return self:onNextPage()
    elseif ges.direction == "east" or ges.direction == "south" then
        return self:onPrevPage()
    end
    return true
end
function Contents:onClose()
    UIManager:close(self)
    return true
end
function Contents:paintTo(bb, x, y) InputContainer.paintTo(self, bb, x, y) end
K.safePaint(Contents, "toc")
function Contents:onShow() UIManager:setDirty(self, "ui") end
function Contents:onCloseWidget() UIManager:setDirty(nil, "ui") end

K.replace(ReaderToc, "onShowToc", "toc", function(original, toc)
    if toc.comfort_stock or toc.search_string then
        return original(toc)
    end
    UIManager:show(Contents:new({ ui = toc.ui }))
    return true
end)
