-- Contents: the book's parts and chapters, how long each is, how far the reader is, and what is marked in it.
--
--   ┌──────────────────────────────────┐
--   │ icons of the reading bar         │   or, if that is off, one line that holds title and buttons
--   │ Title of the book   Find…      … │
--   │ BOOK ONE ∨                    12 │   a closed part: its arrow, and its first page
--   │ BOOK TWO ∧                    96 │   an open part, with its chapters below
--   │   I   Well, Prince…   ● ▬▬▬── 96 │   a chapter: number, first words, colours, length, page
--   │   II  Anna Pávlovna…    ▬─── 104▐│   the scroll bar
--   │ Close all                Page 98 │
--   └──────────────────────────────────┘
--
-- One long list that scrolls up and down. Tap a title to go there; tap an arrow to open or close what is inside it;
-- hold a title to look at the page first.
--
-- Built for speed. Rows are not widgets: they are painted straight from texts that are laid out once and kept, and only
-- the rows on screen exist at all. Scrolling repaints the rows and nothing else. See "Contents" in docs/DEVELOPMENT.md.
local Kit = require("src/shared/comfort_kit")
local Bar = require("src/modules/navigation/comfort_bar")
local Outline = require("src/utils/comfort_outline")
local Scrub = require("src/modules/navigation/comfort_scrub")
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
local scale = Kit.scale

Kit.needs("toc", ReaderToc, "ReaderToc", "onShowToc", "fillToc")

-- Sizes in design units
local SIDE = 28 -- margin left and right
local HEAD = 64 -- height of the header when it is one line
local TITLE = 48 -- height of the title line under the reading bar's icons
local ROW = 42 -- height of a row
local INDENT = 16 -- per level
local LENGTH, NUMBER, PAGE = 56, 34, 46 -- widths of the columns: length of a chapter, its bare number (at least), its page
local PATH = 176 -- width of the column that takes the place of the page in search results: the parts around the chapter
local ARROW = 20
local GRIP = 22 -- the touch area of the scroll bar
local LENGTH_BAR = 5 -- thickness of the bar that shows how long a chapter is
local MAX_DOTS = 4 -- colours shown in a row

---The texts of one row, laid out for one way it can look.
---@class RowTexts
---@field title TextWidget
---@field opening? TextWidget  the first words of a chapter that is called only "X" or "12."
---@field column? number       where they begin, in pixels from the title's left edge
---@field label TextWidget     the page; in search results the parts around the chapter
---@field arrow? number        where the arrow of a part is on the screen, in pixels from the left; set by painting
---@field current boolean      laid out as the row the reader is in
---@field query? string        laid out for this search
---@field room number          laid out for this width in pixels

---The window. Pass only `ui`. An entry of the contents is named by its index in `nodes` everywhere.
---@class Contents
---@field ui ReaderUI
---@field outline Outline
---@field nodes OutlineNode[]       all entries of the contents, in reading order
---@field here? number              the entry that holds the open page
---@field page number               the open page
---@field marks Mark[]              everything the reader marked in the book
---@field open table<number, true>  the parts that are open, by entry. A closed one has no key, so that next() finds an open one
---@field query? string             what the list is searched for; nil = the whole contents
---@field rows number[]             the entries in the list, those out of view too
---@field first number              the row at the top of the screen, an index in `rows`
---@field last number               the row at the bottom, set by painting
---@field per_screen number         how many rows fit
---@field row_h number              height of a row in pixels
---@field rows_region Geom          the room for the rows
---@field texts table<number, RowTexts>  by entry
---@field column number             width of the column for bare numbers, in pixels
---@field full_bar number           how many pages a length bar of full width stands for
---@field drag? { first: number, grip: boolean }  while a finger moves: `first` when it began, and if it began on the scroll bar
---@field hurry? boolean            the scroll bar is being dragged: don't read how chapters begin
---@field mode? string              the kind of refresh the rows were last drawn with, if not the normal one
---@field rows_only? boolean        the next painting is only about the rows
---@field closed? boolean
local Contents = InputContainer:extend({ name = "comfort_toc", covers_fullscreen = true, first = 1 })

---KOReader calls this from new(): lays out the list, scrolled to where the reader is.
function Contents:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = {}
    -- "TocTap" makes KOReader call onTocTap, and so on
    for name, gesture_name in pairs({
        Tap = "tap",
        Hold = "hold",
        Swipe = "swipe",
        Pan = "pan",
        PanRelease = "pan_release",
    }) do
        self.ges_events["Toc" .. name] = { GestureRange:new({ ges = gesture_name, range = self.dimen }) }
    end
    if Device:hasKeys() then
        local group = Device.input.group
        self.key_events =
            { Close = { { group.Back } }, NextPage = { { group.PgFwd } }, PrevPage = { { group.PgBack } } }
    end
    self.outline = Outline.of(self.ui)
    self.nodes = self.outline.nodes
    self.marks = Kit.marks(self.ui)
    self.page = self.ui:getCurrentPage()
    self.here = self.outline:at(self.page)
    self.texts = {}
    self.arrows = { [true] = Kit.icon("up", ARROW), [false] = Kit.icon("chevron_down", ARROW) }
    self:frame()
    self:measure()
    self:openAround(self.here)
    self:collect()
    self:showNode(self.here)
    self[2] = self:foot() -- again: it says whether anything is open
end

---Builds what stays the same while the rows change, the header and the footer, and works out the room between them.
function Contents:frame()
    for i = 1, 2 do
        if self[i] then
            self[i]:free()
        end
    end
    self[1], self[2] = self:head(), self:foot()
    local top, height = self[1]:getSize().h, self.dimen.h
    self.row_h = scale(ROW)
    self.per_screen = math.floor((height - top - scale(Kit.FOOT)) / self.row_h)
    self.rows_region = Geom:new({ x = 0, y = top, w = self.dimen.w, h = height - top - scale(Kit.FOOT) })
end

---Measures the book for two columns of the list. Sets `full_bar`: a bar of full length is a chapter 2.5 times the average, so that
---one giant doesn't flatten all the others. Sets `column`: as wide as the longest bare number.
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
    local widest = Kit.text(longest, 16, { face = Kit.book(self.ui, 16), bold = true })
    self.column = math.max(scale(NUMBER), widest:getSize().w + scale(9))
    widest:free()
end

-- ============================================================================
-- CORE: Which entries are in the list
--
-- A short table of contents starts fully open. A long one shows its outline and the way to where the reader is: openAround().
-- The list then holds every entry that isn't inside a closed part, or everything that matches a search: collect().
-- To change what is open at first, or what a search looks at, start here.
-- ============================================================================

---Opens the parts that lead to an entry and closes all others, or opens everything if that is no more than two screens.
---Call collect() after it.
---@param i? number  the entry; nil if the open page is before the first one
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

---Opens every part. Call collect() after it.
function Contents:openAll()
    for i, node in ipairs(self.nodes) do
        self.open[i] = node.children > 0 or nil
    end
end

---The text in small letters, accents in one form, for comparing.
---@param text string
---@return string
local function lower(text) return Utf8Proc.lowercase(Utf8Proc.normalize_NFC(text)) end

---Works out `rows` from what is open, or from the search. A search looks at titles and, where a title is a bare number, at the first
---words, inside closed parts too.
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
            -- a closed part is stepped over in one go, whatever it holds
            i = (node.children == 0 or self.open[i]) and i + 1 or node.stop
        end
    end
    self.rows = rows
end

-- ---- rows ----------------------------------------------------------------

---The nearest row that can be at the top: the list doesn't scroll past its end.
---@param first number  an index in `rows`, or a number outside it
---@return number
function Contents:clamp(first) return math.max(1, math.min(first, #self.rows - self.per_screen + 1)) end

---Scrolls to an entry, or to the closed part around it, with some of what comes before it in view. Draws nothing.
---@param i? number  the entry; nil = the top of the list
function Contents:showNode(i)
    local row = i and Kit.firstWhere(#self.rows, function(index) return self.rows[index] > i end) - 1 or 1
    self.first = self:clamp(row - math.floor(self.per_screen / 3))
end

---The colours the reader used in the pages of an entry, each once, the first MAX_DOTS of them.
---They are kept in the entry itself, until the window opens again and `marks` is new.
---@param node OutlineNode
---@return Widget[]  small round spots
function Contents:colors(node)
    if not node.comfort_colors or node.comfort_marks ~= self.marks then
        local found, seen = {}, {}
        for _i, mark in ipairs(Kit.marksWithin(self.marks, node.page, node.last)) do
            if not seen[mark.slot] and #found < MAX_DOTS then
                seen[mark.slot] = true
                found[#found + 1] = Kit.spot(mark.color, 11)
            end
        end
        node.comfort_colors, node.comfort_marks = found, self.marks
    end
    return node.comfort_colors
end

---The texts of a row, laid out the first time it is seen. A row looks different while it is the current one, or a search result:
---then the old texts are dropped and new ones made.
---@param i number         the entry
---@param current boolean  the reader is in it
---@param room number      width for title and first words, in pixels
---@return RowTexts
function Contents:textsOf(i, current, room)
    local kept = self.texts[i]
    if kept and kept.current == current and kept.query == self.query and kept.room == room then
        return kept
    end
    local node, ui = self.nodes[i], self.ui
    local unread = node.opening == nil -- false = read, but there was nothing to show
    if kept then
        self:drop(i)
    end
    local texts = { current = current, query = self.query, room = room }

    -- the title; behind a bare number, how the chapter begins
    local title = node.title ~= "" and node.title or "–"
    if node.children > 0 then
        texts.title = Kit.text(title, 16, { bold = true, max_width = room })
    else
        local opening = not (self.hurry and unread) and self.outline:opening(ui, i)
        local size = (opening or Outline.isBare(node.title)) and 16 or 18
        texts.title = Kit.text(title, size, { face = Kit.book(ui, size), bold = current, max_width = room })
        if opening then -- the number in its own column, so that the words line up
            local column = math.max(self.column, texts.title:getSize().w + scale(8))
            local face = Kit.book(ui, 18)
            texts.opening = Kit.text(opening, 18, { face = face, bold = current, max_width = room - column })
            texts.column = column
        end
    end

    -- at the right end: the page, or in search results the parts around the chapter
    local label = self.query and self.outline:pathTo(i) or Kit.pageLabel(ui, node.page)
    local look = { bold = current, color = current and Kit.BLACK or Kit.GREY, max_width = self.query and scale(170) }
    texts.label = Kit.text(label, self.query and 13 or 14, look)

    if not (self.hurry and unread) then -- without its first words it is only good for this moment
        self.texts[i] = texts
    end
    return texts
end

---Frees the kept texts of a row. It must have some.
---@param i number  the entry
function Contents:drop(i)
    for _i, name in ipairs({ "title", "opening", "label" }) do
        if self.texts[i][name] then
            self.texts[i][name]:free()
        end
    end
    self.texts[i] = nil
end

---Draws how long a chapter is, black as far as the reader has come and grey after it.
---@param bb BlitBuffer
---@param node OutlineNode
---@param x number      left end of the bar
---@param row_y number  upper edge of the row
function Contents:paintLength(bb, node, x, row_y)
    local thickness = scale(LENGTH_BAR)
    local pages = node.last - node.page + 1
    local width = math.max(scale(3), math.floor(math.min(1, pages / self.full_bar) * scale(LENGTH)))
    local read_width = math.floor(width * math.max(0, math.min(1, (self.page - node.page) / pages)))
    local top = row_y + math.floor((self.row_h - thickness) / 2)
    bb:paintRect(x + read_width, top, width - read_width, thickness, Kit.HAIR)
    bb:paintRect(x, top, read_width, thickness, Kit.BLACK)
end

---Draws one row. The columns at the right are placed first, from the edge inwards; the title gets the room that is left.
---
---   |SIDE| indent | title  first words  or  title ∨ |  ● ●  | ▬▬▬── |  96 |SIDE|
---                 ^ title_left           columns_left ^
---@param bb BlitBuffer
---@param i number  the entry
---@param y number  upper edge of the row
function Contents:paintRow(bb, i, y)
    local node, screen_width, row_height = self.nodes[i], self.dimen.w, self.row_h
    local is_part, is_open = node.children > 0 and not self.query, self.open[i] or false
    local holds_reader = self.here and self.here >= i and self.here < node.stop
    -- the shaded row: the reader's chapter, or the closed part it is in
    local current = i == self.here or (holds_reader and is_part and not is_open) or false
    if current then
        bb:paintRect(0, y, screen_width, row_height, Kit.SHADE)
    end
    ---Draws something at `x`, in the middle of the row's height.
    local function put(widget, x) widget:paintTo(bb, x, y + math.floor((row_height - widget:getSize().h) / 2)) end

    local right_edge = screen_width - scale(SIDE)
    local title_left = scale(SIDE) + (self.query and 0 or scale(INDENT) * math.min(4, node.level - 1)) -- at most 4 steps

    -- `columns_left` moves left with every column: page, length, colours. An open part has only its page: its chapters show the rest.
    local columns_left = right_edge - scale(self.query and PATH or PAGE)
    if not self.query and not is_open then
        if not is_part then
            columns_left = columns_left - scale(LENGTH)
            self:paintLength(bb, node, columns_left, y)
        end
        columns_left = columns_left - scale(10)
        local colors = self:colors(node)
        for index = #colors, 1, -1 do
            columns_left = columns_left - scale(11) -- the size of a spot
            put(colors[index], columns_left)
            columns_left = columns_left - scale(3)
        end
    end

    local arrow_room = is_part and scale(ARROW + 8) or 0
    local texts = self:textsOf(i, current, columns_left - scale(6) - title_left - arrow_room)
    put(texts.title, title_left)
    if texts.opening then
        put(texts.opening, title_left + texts.column)
    end
    if is_part then -- the arrow follows the name; from there to the right is its touch area
        texts.arrow = title_left + texts.title:getSize().w + scale(8)
        put(self.arrows[is_open], texts.arrow)
    end
    put(texts.label, right_edge - texts.label:getSize().w)
end

---Draws the scroll bar at the right edge: a thin line, and on it a thumb whose length and place say how much of the list is in view.
---The list must be longer than the screen.
---@param bb BlitBuffer
function Contents:paintScrollBar(bb)
    local region = self.rows_region
    local bar_x = region.w - scale(12)
    local track_height = self.per_screen * self.row_h
    local thumb_height = math.max(scale(36), math.floor(track_height * self.per_screen / #self.rows))
    local thumb_top = math.floor((track_height - thumb_height) * (self.first - 1) / (#self.rows - self.per_screen))
    bb:paintRect(bar_x + scale(2), region.y, scale(1), track_height, Kit.HAIR)
    bb:paintRoundedRect(bar_x, region.y + thumb_top, scale(5), thumb_height, Kit.BLACK, scale(2))
end

---Draws the rows on screen and the scroll bar, or a line that says why there are none. Sets `last`.
---@param bb BlitBuffer
function Contents:paintRows(bb)
    local region = self.rows_region
    bb:paintRect(region.x, region.y, region.w, region.h, Kit.WHITE)
    self.last = math.min(#self.rows, self.first + self.per_screen - 1)
    for row = self.first, self.last do
        self:paintRow(bb, self.rows[row], region.y + (row - self.first) * self.row_h)
    end
    if #self.rows == 0 then
        local empty = Kit.text(self.query and _("No chapter matches.") or _("This book has no contents."), 16)
        empty:paintTo(bb, math.floor((region.w - empty:getSize().w) / 2), region.y + scale(50))
        empty:free()
    end
    if #self.rows > self.per_screen then
        self:paintScrollBar(bb)
    end
end

-- ---- header and footer ---------------------------------------------------

---Builds the header. With the reading bar: its icons, then the title. Without it, one line that holds both.
---@return Widget
function Contents:head()
    local screen_width = self.dimen.w
    local icons = Bar.icons(self.ui, "contents", function() self:onClose() end)
    local props = self.ui.doc_props or {}
    local name = self.query and "“" .. self.query .. "”" or props.display_title or _("Contents")
    local tools = HorizontalGroup:new({ align = "center" })
    if icons then
        if not self.query and #self.nodes > 0 then
            local find = _("Find a chapter")
            table.insert(tools, Kit.textButton(find, function() self:ask() end, { bold = false, size = 14, vpad = 6 }))
        end
    else
        table.insert(tools, Kit.iconButton("search", _("Find a chapter"), function() self:ask() end, { size = 22 }))
        table.insert(
            tools,
            Kit.iconButton("page", _("Look around the book"), function()
                UIManager:close(self)
                Scrub.show(self.ui)
            end, { size = 23 })
        )
    end
    table.insert(
        tools,
        Kit.iconButton("more", _("KOReader's own contents"), function() self:stock() end, { size = 22 })
    )
    if not icons then
        table.insert(tools, Kit.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }))
    end
    table.insert(tools, Kit.gap(14))
    local size = icons and 21 or 23
    local line = Kit.line(
        screen_width,
        icons and TITLE or HEAD,
        HorizontalGroup:new({
            Kit.gap(SIDE),
            Kit.text(name, size, {
                face = Kit.book(self.ui, size),
                bold = true,
                max_width = screen_width - scale(SIDE + 10) - tools:getSize().w,
            }),
        }),
        tools
    )
    if icons then
        return VerticalGroup:new({ align = "left", icons, line })
    end
    local rule = LineWidget:new({
        background = Kit.BLACK,
        dimen = Geom:new({ w = screen_width - 2 * scale(SIDE), h = scale(1.5) }),
    })
    return VerticalGroup:new({ align = "left", line, HorizontalGroup:new({ Kit.gap(SIDE), rule }), Kit.vgap(2) })
end

---Builds the footer: at the left "Open all", "Close all" or "Show all", at the right the open page, which leads back to its chapter.
---@return Widget
function Contents:foot()
    local left
    if self.query then
        left = Kit.textButton(_("Show all"), function() self:search(nil) end, { plain = true, bold = false })
    elseif self:hasParts() then
        local any_open = next(self.open or {}) ~= nil
        left = Kit.textButton(any_open and _("Close all") or _("Open all"), function()
            self.open = {}
            if not any_open then
                self:openAll()
            end
            self:collect()
            self:showNode(self.here)
            self:refresh()
        end, { plain = true, bold = false })
    end
    local your_page = Kit.textButton(Kit.pageText(self.ui, self.page), function()
        self:openAround(self.here)
        self:collect()
        self:showNode(self.here)
        self:refresh()
    end, { plain = true, bold = false, hint = _("Your page") })
    return Kit.line(
        self.dimen.w,
        Kit.FOOT,
        left and HorizontalGroup:new({ Kit.gap(SIDE - 14), left }),
        self.here and not self.query and HorizontalGroup:new({ your_page, Kit.gap(SIDE - 14) }) or nil
    )
end

---@return boolean?  true if any entry has others inside it, else nil
function Contents:hasParts()
    for _i, node in ipairs(self.nodes) do
        if node.children > 0 then
            return true
        end
    end
end

-- ---- drawing --------------------------------------------------------------

---KOReader calls this to draw the window. After refreshRows() it draws only the rows; the rest is still on the screen.
---@param bb BlitBuffer
---@return nil
function Contents:paintTo(bb)
    if not self.drag then
        UIManager:nextTick(self.readAhead, self)
    end
    if self.rows_only then
        self.rows_only = nil
        return self:paintRows(bb)
    end
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, Kit.WHITE)
    self[1]:paintTo(bb, 0, 0)
    self:paintRows(bb)
    self[2]:paintTo(bb, 0, self.dimen.h - scale(Kit.FOOT))
end
Kit.safePaint(Contents, "toc")

---Draws everything again: for when the header or footer changed too.
---@return boolean
function Contents:refresh()
    self:frame()
    self.rows_only = nil
    UIManager:setDirty(self, "ui")
    return true
end

---Draws only the rows again.
---@param mode? string  KOReader's kind of refresh; "fast" while a finger moves: black and white, but at once. Normally "ui"
---@param row? number   the first row that changed, an index in `rows` that is on screen; all of them if missing
---@return boolean
function Contents:refreshRows(mode, row)
    local region = self.rows_region
    local unchanged_height = row and (row - self.first) * self.row_h or 0
    self.rows_only = true
    UIManager:setDirty(
        self,
        mode or "ui",
        Geom:new({ x = 0, y = region.y + unchanged_height, w = region.w, h = region.h - unchanged_height })
    )
    return true
end

---Reads how the chapters of the next screen begin, while the reader looks at this one: that is most of what a flick would wait for.
function Contents:readAhead()
    if self.closed or self.drag then
        return
    end
    for row = self.last + 1, math.min(#self.rows, self.last + self.per_screen - 1) do
        self.outline:opening(self.ui, self.rows[row])
    end
end

-- ---- moving ---------------------------------------------------------------

---Scrolls, and draws the rows if anything changes by it.
---@param first number  the row for the top; the nearest possible one is taken
---@param mode? string  "fast" while a finger moves. Without it, rows that were drawn fast are drawn once more in full quality
---@return boolean
function Contents:scrollTo(first, mode)
    first = self:clamp(first)
    if first ~= self.first or (self.mode and not mode) then
        self.first, self.mode = first, mode
        self:refreshRows(mode)
    end
    return true
end

---One screen down, with one row in common. Also for the page buttons of the device.
---@return boolean
function Contents:onNextPage() return self:scrollTo(self.first + self.per_screen - 1) end

---One screen up, with one row in common.
---@return boolean
function Contents:onPrevPage() return self:scrollTo(self.first - self.per_screen + 1) end

---The entry under a touch.
---@param pos Geom
---@return number? i  nil if there is none
function Contents:rowAt(pos)
    local region = self.rows_region
    if pos.y >= region.y and pos.y < region.y + region.h then
        return self.rows[self.first + math.floor((pos.y - region.y) / self.row_h)]
    end
end

---Whether a touch is on the scroll bar.
---@param pos Geom
---@return boolean
function Contents:onGrip(pos)
    local region = self.rows_region
    return #self.rows > self.per_screen
        and pos.x >= region.w - scale(GRIP)
        and pos.y >= region.y
        and pos.y < region.y + region.h
end

---Where to scroll when the scroll bar is touched: the row at that part of the list comes to the middle of the screen.
---@param pos Geom
---@return number first  the row for the top; can be outside the list, scrollTo() sees to that
function Contents:firstAt(pos)
    local region = self.rows_region
    local ratio = (pos.y - region.y) / (self.per_screen * self.row_h)
    return math.floor(ratio * #self.rows - self.per_screen / 2 + 0.5) + 1
end

---Whether a touch in a row is on its arrow, or anywhere to the right of it.
---@param i number  the entry
---@param pos Geom
---@return boolean?  nil or false for a row without an arrow, and in search results
function Contents:onArrow(i, pos)
    local arrow = not self.query and self.texts[i] and self.texts[i].arrow
    return arrow and pos.x >= arrow - scale(6)
end

-- ============================================================================
-- CORE: What taps, holds, drags and swipes do
--
--   tap     on the scroll bar: scroll there. On an arrow: open or close the part. On the rest of a row: go to that place in the book
--   hold    on an arrow: explain it. On the rest of a row: look at the page in the scrubber
--   drag    the rows follow the finger; on the scroll bar, the bar does
--   swipe   up or down: one screen further or back
-- KOReader calls these functions with each touch that no button took. They return true: nothing below the window may react to it.
-- ============================================================================

---@param _args any
---@param gesture Gesture
---@return boolean
function Contents:onTocTap(_args, gesture)
    if self:onGrip(gesture.pos) then
        return self:scrollTo(self:firstAt(gesture.pos))
    end
    local i = self:rowAt(gesture.pos)
    if i and self:onArrow(i, gesture.pos) then
        self:toggle(i)
    elseif i then
        self:go(self.nodes[i])
    end
    return true
end

---@param _args any  not `_`, which is the function that translates
---@param gesture Gesture
---@return boolean
function Contents:onTocHold(_args, gesture)
    local i = self:rowAt(gesture.pos)
    if i and self:onArrow(i, gesture.pos) then
        Kit.explain(_("Arrow"), nil, Geom:new({ x = gesture.pos.x, y = gesture.pos.y, w = 1, h = scale(20) }))
    elseif i then
        UIManager:close(self)
        Scrub.show(self.ui, { page = self.nodes[i].page })
    end
    return true
end

---A finger is moving. Where it started decides what it drags.
---@param _args any
---@param gesture Gesture
---@return boolean
function Contents:onTocPan(_args, gesture)
    local moved = gesture.relative or { x = 0, y = 0 }
    if not self.drag then
        local start = { x = gesture.pos.x - moved.x, y = gesture.pos.y - moved.y }
        self.drag = { first = self.first, grip = self:onGrip(start) }
    end
    self.hurry = self.drag.grip -- flying past: don't stop to read how chapters begin
    if self.drag.grip then
        return self:scrollTo(self:firstAt(gesture.pos), "fast")
    end
    return self:scrollTo(self.drag.first - math.floor(moved.y / self.row_h + 0.5), "fast")
end

---The finger lifts after moving.
---@return boolean
function Contents:onTocPanRelease()
    self.drag, self.hurry = nil, nil
    if self.mode then
        self:scrollTo(self.first) -- once more, in full quality
    end
    return true
end

---A quick movement. It may have begun as a drag that already scrolled: then it counts from where that began.
---@param _args any
---@param gesture Gesture
---@return boolean
function Contents:onTocSwipe(_args, gesture)
    local drag = self.drag
    self.drag, self.hurry = nil, nil
    if drag and drag.grip then
        return self:scrollTo(self:firstAt(gesture.end_pos or gesture.pos))
    end
    local from = drag and drag.first or self.first
    if gesture.direction == "north" then
        return self:scrollTo(from + self.per_screen - 1)
    elseif gesture.direction == "south" then
        return self:scrollTo(from - self.per_screen + 1)
    end
    return self:onTocPanRelease()
end

---Opens or closes a part. Its row stays where it is if it can; only what is below it changes.
---@param i number  the entry
---@return boolean
function Contents:toggle(i)
    local had_open = next(self.open) ~= nil
    self.open[i] = not self.open[i] or nil
    local first = self.first
    self:collect()
    self.first = self:clamp(first)
    if had_open ~= (next(self.open) ~= nil) then -- "Close all" becomes "Open all"
        return self:refresh()
    end
    local row = Kit.firstWhere(#self.rows, function(index) return self.rows[index] >= i end)
    return self:refreshRows("ui", self.first == first and row or nil)
end

---Closes the window and opens the book at an entry. The return button leads back.
---@param node OutlineNode
function Contents:go(node)
    UIManager:close(self)
    self.ui.link:addCurrentLocationToStack()
    if node.xpointer then
        self.ui:handleEvent(Event:new("GotoXPointer", node.xpointer, node.xpointer))
    else
        self.ui:handleEvent(Event:new("GotoPage", node.page))
    end
end

---Shows only the entries that match, from the top; or all of them again, around where the reader is.
---@param text? string  nil = show all
function Contents:search(text)
    self.query = text
    self:collect()
    self:showNode(not text and self.here or nil)
    self:refresh()
end

---Asks for the words to search for. An empty answer shows all again.
function Contents:ask()
    Kit.ask(_("Find a chapter"), self.query, _("Find"), function(text) self:search(text ~= "" and text or nil) end)
end

---Opens KOReader's own contents instead. `comfort_stock` tells our replacement at the end of this file to let it.
function Contents:stock()
    UIManager:close(self)
    self.ui.toc.comfort_stock = true
    self.ui.toc:onShowToc()
    self.ui.toc.comfort_stock = nil
end

---@return boolean
function Contents:onClose()
    UIManager:close(self)
    return true
end

---KOReader calls this when the window opens.
function Contents:onShow() UIManager:setDirty(self, "ui") end

---KOReader calls this when the window closes: frees the kept texts.
function Contents:onCloseWidget()
    self.closed = true
    for i in pairs(self.texts) do
        self:drop(i)
    end
    UIManager:setDirty(nil, "ui")
end

-- Wherever KOReader or another part opens the contents, ours opens. KOReader's own list calls the same function to open itself again
-- during a search in it (`search_string`), and that must stay its own.
Kit.replace(ReaderToc, "onShowToc", "toc", function(original, toc)
    if toc.comfort_stock or toc.search_string then
        return original(toc)
    end
    UIManager:show(Contents:new({ ui = toc.ui }))
    return true
end)
