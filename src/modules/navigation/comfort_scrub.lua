-- Scrubber: look around the book without losing your place.
--
--   ┌────────────────────────────┐
--   │▌ ┌──────────────────────┐ ▐│
--   │▌ │     page picture     │ ▐│   one large page, its neighbours hanging over the edges of the screen; or a grid of pages
--   │▌ └──────────────────────┘ ▐│
--   ├────────────────────────────┤
--   │ Chapter title    ▦   ☰   ✕ │   from here down: the sheet
--   │ Page 48 of 600             │
--   │ Part two    12% of the book│   only if the bar covers one part of the book
--   │ ▬▬▬ ▬▬▬▬▬▬█▬▬▬ ▬▬ ▬▬▬▬▬▬▬▬ │   the bar, cut into chapters
--   │ ▬▬▬▬▬▬▬ ▬▬▬ ▬▬▬▬▬▬▬▬▬▬▬▬▬▬ │   the thin strip for the whole book: only if the bar covers one part
--   │ «  ‹  Back · Go to 48  ›  »│
--   └────────────────────────────┘
--
-- Page pictures come from KOReader's own thumbnail service (ReaderThumbnail): it draws them in a separate process and caches them.
-- While a finger drags, only the sheet is redrawn; pictures are asked for when the finger lifts. The book underneath never moves
-- until the reader chooses a page.
local Kit = require("src/shared/comfort_kit")
local Outline = require("src/utils/comfort_outline")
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
local scale = Kit.scale

Kit.needs("scrub", ReaderThumbnail, "ReaderThumbnail", "getPageThumbnail", "cancelPageThumbnailRequests")
Kit.needs("scrub", ReaderToc, "ReaderToc", "getTocTicksFlattened", "getNextChapter", "getPreviousChapter")

local MAX_SEGMENTS = 150 -- with more chapters than this the bar shows one part of the book instead
local MIN_SEGMENTS = 3 -- but never a part with fewer chapters than this
local SIDE = 28 -- margin left and right of the sheet's contents
local BACKDROP = Blitbuffer.COLOR_GRAY_E -- behind the page pictures

---A stretch of the book that a bar covers.
---@class BarRange
---@field first number     its first page
---@field last number      its last page
---@field starts number[]  the pages where the bar is cut, in order; the first one is always `first`
---@field whole? boolean   true if it is the whole book
---@field title? string    the title of the part, if it is a part
---@field level? number    the level of the part in the contents, 1 = outermost
---@field marks? Mark[]    the reader's marks in it; added by the scrubber

---The places to cut a stretch of the book: its first page, and every chapter that starts after that.
---@param ticks number[]  the first pages of all chapters, in order
---@param first number
---@param last number
---@return number[]
local function startsWithin(ticks, first, last)
    local starts = { first }
    for i = Kit.firstWhere(#ticks, function(index) return ticks[index] > first end), #ticks do
        if ticks[i] > last then
            break
        end
        starts[#starts + 1] = ticks[i]
    end
    return starts
end

-- ============================================================================
-- CORE: What the bar covers
--
-- The whole book, as long as its chapters can be told apart on the bar. With more than MAX_SEGMENTS of them, the part around the page:
-- one level of the contents deeper at a time, until few enough are left. A part with fewer than MIN_SEGMENTS chapters is passed over.
-- To show more or less of the book at once, change the two numbers at the top or the loop below.
-- ============================================================================

---What the bar should cover while the reader looks at a page. Changes nothing.
---@param ui ReaderUI
---@param page number   the page that must be on the bar
---@param total number  pages in the book
---@return BarRange  may still have too many chapters, if the contents have no deeper level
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

--        ▮           ▮          the reader's marks, in their colours
--   ▬▬▬▬ ▬▬▬▬▬▬▬▬█▬▬▬▬ ▬▬▬▬▬▬   one segment for each chapter, black up to the handle and grey after it
--          ▲                    the page the reader came from

---A bar of chapters with a handle at one page. The reading bar uses it too.
---`dimen` is set by painting. pageAt() needs its x, so set it yourself if you ask before the first painting.
---@class ChapterBar
---@field width number      in pixels
---@field height number     in pixels: the touch area, higher than the bar itself
---@field thick number      thickness of the segments in design units
---@field first number      the first page it covers
---@field last number       the last page it covers
---@field page number       where the handle is
---@field starts number[]   the pages where it is cut into segments, in order
---@field marks? Mark[]     what the reader marked; without this field only the segments are drawn, and no handle
---@field origin? number    the page to put the small triangle under
---@field dimen? Geom       where it is on the screen
local Bar = Widget:extend({ width = 0, height = 0, thick = 8, first = 1, last = 1, page = 1 })

---@return Geom size  in pixels
function Bar:getSize() return Geom:new({ w = self.width, h = self.height }) end

---How far from the left end of the bar a page begins.
---@param page number  from `first` to `last`
---@return number  whole pixels
function Bar:xOf(page) return math.floor((page - self.first) / math.max(1, self.last - self.first + 1) * self.width) end

---The page under a finger. Beside the bar it is the first or last page. Needs `dimen`.
---@param x number  on the screen, in pixels
---@return number page
function Bar:pageAt(x)
    local ratio = math.max(0, math.min(1, (x - self.dimen.x) / self.width))
    return math.min(self.last, self.first + math.floor(ratio * (self.last - self.first + 1)))
end

---Draws the segments: grey, and black on top as far as the handle.
---@param bar ChapterBar
---@param bb BlitBuffer
---@param x number          left end of the bar
---@param top number        upper edge of the segments
---@param thickness number  in pixels
local function paintSegments(bar, bb, x, top, thickness)
    local crowded = bar.width / #bar.starts < scale(10) -- wide gaps would look like a barcode
    local gap = crowded and 1 or scale(2)
    local read_to = bar:xOf(bar.page)
    for i, start in ipairs(bar.starts) do
        local segment_left = bar:xOf(start)
        local segment_right = bar.starts[i + 1] and bar:xOf(bar.starts[i + 1]) - gap or bar.width
        if segment_right > segment_left then
            Kit.fill(bb, x + segment_left, top, segment_right - segment_left, thickness, Kit.HAIR)
            if read_to > segment_left then
                local read_width = math.min(read_to, segment_right) - segment_left
                Kit.fill(bb, x + segment_left, top, read_width, thickness, Kit.BLACK)
            end
        end
    end
end

---Draws the reader's marks along the upper edge: small upright flags of colour with a black outline.
---@param bar ChapterBar
---@param bb BlitBuffer
---@param x number  left end of the bar
---@param y number  upper edge of the bar's touch area
local function paintMarks(bar, bb, x, y)
    local outline = scale(1)
    for _i, mark in ipairs(bar.marks) do
        local mark_left = x + bar:xOf(mark.page) - scale(3) -- 7 wide, so that its middle is on the page
        Kit.fill(bb, mark_left, y + scale(2), scale(7), scale(12), Kit.BLACK)
        Kit.fill(bb, mark_left + outline, y + scale(3), scale(5), scale(10), mark.color)
    end
end

---KOReader calls this to draw the bar. Remembers in `dimen` where that is, for touches.
---@param bb BlitBuffer
---@param x number
---@param y number
function Bar:paintTo(bb, x, y)
    self.dimen = Geom:new({ x = x, y = y, w = self.width, h = self.height })
    local thickness = scale(self.thick)
    local top = y + math.floor((self.height - thickness) / 2) -- the segments run through the middle of the touch area
    paintSegments(self, bb, x, top, thickness)
    if not self.marks then -- the thin strip for the whole book ends here
        return
    end
    paintMarks(self, bb, x, y)

    -- the handle: an upright black stroke, with a white one behind it that keeps it clear of the segments
    local handle_x = x + self:xOf(self.page)
    Kit.fill(bb, handle_x - scale(4), top - scale(7), scale(9), thickness + scale(14), Kit.WHITE)
    Kit.fill(bb, handle_x - scale(2), top - scale(5), scale(5), thickness + scale(10), Kit.BLACK)

    -- the triangle under the page the reader came from: rows of pixels, each a little wider than the one above
    if self.origin and self.origin ~= self.page and self.origin >= self.first and self.origin <= self.last then
        local tip_x, tip_y = x + self:xOf(self.origin), top + thickness + scale(3)
        for row = 0, scale(7) do
            Kit.fill(bb, tip_x - math.floor(row / 2), tip_y + row, row + 1, 1, Kit.BLACK)
        end
    end
end

-- ---- window ------------------------------------------------------------

---A place for a page picture.
---@class PageCard
---@field page number
---@field x number       left edge in pixels; a neighbour of the large page begins or ends outside the screen
---@field y number
---@field w number
---@field h number
---@field label? number  height of the line for the page number below it; only in the grid

---The window. Pass `ui`, and the rest only if needed.
---@class Scrub
---@field ui ReaderUI
---@field page number          the page being looked at; the open page if you don't pass it
---@field opening? boolean     the finger that opened the window is still down: ignore it until it lifts
---@field dragging? boolean    a finger is moving the handle: no pictures, a large page number instead
---@field drag_bar? "bar"|"strip"|false  what the finger is dragging; false = it started beside both, nil = no finger is down
---@field held? ChapterBar     the bar a finger is resting on
---@field origin number        the open page, where the reader came from
---@field total number         pages in the book
---@field grid boolean         several pages instead of a large one
---@field per_grid? number     how many pages the grid holds; known after its first layout
---@field cards PageCard[]     the places for pictures on this screen
---@field tiles table<number, table>  the pictures that have arrived, by page
---@field tiles_size? string   the size they were asked for, "300x400"
---@field batch string         the name under which KOReader keeps our requests, to cancel them together
---@field marks Mark[]         everything the reader marked in the book
---@field range? BarRange      what the bar covers now
---@field bar ChapterBar
---@field strip? ChapterBar    the whole book, if `bar` covers only a part of it
---@field sheet_region Geom    where the sheet is
---@field closed? boolean      pictures that arrive now are too late
local Scrub = InputContainer:extend({ name = "comfort_scrub", covers_fullscreen = true })

---KOReader calls this from new(): takes stock of the book, listens for touches and keys, and lays out the first screen.
function Scrub:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.total = self.ui.document:getPageCount()
    self.origin = self.ui:getCurrentPage()
    self.page = self.page or self.origin
    self.grid = Kit.get("scrub_grid", false)
    self.tiles = {}
    self.batch = "comfort_scrub_" .. tostring(self)
    self.marks = Kit.marks(self.ui)
    self.ges_events = {}
    -- "ScrubTap" makes KOReader call onScrubTap, and so on
    for name, gesture_name in pairs({
        Tap = "tap",
        Pan = "pan",
        PanRelease = "pan_release",
        Swipe = "swipe",
        Hold = "hold",
        HoldPan = "hold_pan",
        HoldRelease = "hold_release",
    }) do
        self.ges_events["Scrub" .. name] = { GestureRange:new({ ges = gesture_name, range = self.dimen }) }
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

-- ---- the sheet ---------------------------------------------------------

---One line of the sheet: something at the left and something at the right.
---@param width number   in pixels
---@param height number  in design units
---@param left Widget
---@param right Widget
---@return OverlapGroup  more can be put on top of it
local function line(width, height, left, right)
    return OverlapGroup:new({
        dimen = Geom:new({ w = width, h = scale(height) }),
        LeftContainer:new({ dimen = Geom:new({ w = width, h = scale(height) }), left }),
        RightContainer:new({ dimen = Geom:new({ w = width, h = scale(height) }), right }),
    })
end

---What the bar covers now. Worked out again only when the page leaves it, so that the bar stands still under a finger.
---@return BarRange  with its marks
function Scrub:currentRange()
    local range = self.range
    if not range or self.page < range.first or self.page > range.last then
        range = rangeFor(self.ui, self.page, self.total)
        range.marks = Kit.marksWithin(self.marks, range.first, range.last)
        self.range = range
    end
    return range
end

---The top line: chapter and page at the left, three buttons at the right.
---@param width number  in pixels
---@return Widget
function Scrub:buildHead(width)
    local title = Outline.of(self.ui):titleAt(self.page)
    local place = T(_("Page %1 of %2"), Kit.pageLabel(self.ui, self.page), Kit.pageLabel(self.ui, self.total))
    local tools = HorizontalGroup:new({
        align = "center",
        Kit.iconButton(
            self.grid and "page" or "grid",
            self.grid and _("One large page") or _("Several pages"),
            function() self:toggleGrid() end
        ),
        Kit.iconButton("contents", _("Contents"), function()
            self:close()
            self.ui.toc:onShowToc()
        end),
        Kit.iconButton("close", _("Back to your page"), function() self:close() end),
    })
    local text_width = width - tools:getSize().w - scale(8)
    return line(
        width,
        58,
        VerticalGroup:new({
            align = "left",
            Kit.text(
                title ~= "" and title or _("No chapter"),
                20,
                { face = Kit.book(self.ui, 20), bold = true, max_width = text_width }
            ),
            Kit.text(place, 14, { color = Kit.GREY, max_width = text_width }),
        }),
        tools
    )
end

---What stands between the arrows: the two ways out, or "You are here" while the reader looks at the open page.
---@return Widget
function Scrub:buildChoice()
    local choice = HorizontalGroup:new({ align = "center" })
    if self.page == self.origin then
        table.insert(choice, Kit.text(_("You are here"), 15, { color = Kit.GREY }))
        return choice
    end
    table.insert(
        choice,
        Kit.textButton(
            T(_("Back to %1"), Kit.pageLabel(self.ui, self.origin)),
            function() self:close() end,
            { size = 16, vpad = 9, hint = _("Stay") }
        )
    )
    table.insert(choice, Kit.gap(8))
    table.insert(
        choice,
        Kit.textButton(
            T(_("Go to %1"), Kit.pageLabel(self.ui, self.page)),
            function() self:go(self.page) end,
            { filled = true, size = 16, vpad = 9, hint = _("Go") }
        )
    )
    return choice
end

---The bottom line: chapter and page arrows at both ends, the choice in the middle.
---@param width number  in pixels
---@return Widget
function Scrub:buildButtons(width)
    local step = self.grid and self.per_grid or 1

    ---@param icon string
    ---@param name string          what a long press says
    ---@param target fun(): number  the page a tap goes to; asked when it is tapped
    ---@param far_page? number     the page a long press goes to, instead of the explanation
    local function arrow(icon, name, target, far_page)
        local on_hold = far_page and function() self:move(far_page) end
        return Kit.iconButton(icon, name, function() self:move(target()) end, { hold = on_hold })
    end

    local toc = self.ui.toc
    local buttons = line(
        width,
        60,
        HorizontalGroup:new({
            align = "center",
            arrow("chapter_prev", _("Previous chapter"), function() return toc:getPreviousChapter(self.page) or 1 end),
            arrow("prev", _("Earlier"), function() return self.page - step end, self.page - 10 * step),
        }),
        HorizontalGroup:new({
            align = "center",
            arrow("next", _("Next"), function() return self.page + step end, self.page + 10 * step),
            arrow("chapter_next", _("Next chapter"), function() return toc:getNextChapter(self.page) or self.total end),
        })
    )
    table.insert(buttons, Kit.box(width, scale(60), self:buildChoice()))
    return buttons
end

---Builds the sheet for the current page. Also makes `self.bar` and `self.strip` anew.
---@return Widget
function Scrub:sheet()
    local screen_width = self.dimen.w
    local width = screen_width - 2 * scale(SIDE)
    local range = self:currentRange()
    local rows = VerticalGroup:new({ align = "center", Kit.vgap(8), self:buildHead(width) })

    -- A drag may ask the new bars for a page before they are painted, so they take over the place of the old ones.
    local old_bar, old_strip = self.bar, self.strip
    self.bar = Bar:new({
        dimen = old_bar and old_bar.dimen or Geom:new({ x = scale(SIDE), y = -1, w = width, h = 0 }), -- not painted yet: x is known
        width = width,
        height = scale(46),
        first = range.first,
        last = range.last,
        starts = range.starts,
        page = self.page,
        origin = self.origin,
        marks = range.marks,
    })
    self.strip = nil
    if range.whole then
        table.insert(rows, self.bar)
    else
        local percent = math.floor(self.page / self.total * 100 + 0.5) .. "%"
        table.insert(
            rows,
            line(
                width,
                22,
                Kit.text(range.title or "", 14, { bold = true, max_width = width * 0.65 }),
                Kit.text(T(_("%1 of the book"), percent), 14, { color = Kit.GREY })
            )
        )
        table.insert(rows, self.bar)
        self.strip = Bar:new({
            dimen = old_strip and old_strip.dimen,
            width = width,
            height = scale(24),
            thick = 5,
            first = 1,
            last = self.total,
            starts = self:partStarts(range.level),
            page = self.page,
        })
        table.insert(rows, self.strip)
    end

    table.insert(rows, self:buildButtons(width))
    table.insert(rows, Kit.vgap(4))
    return Kit.Sheet:new({ Kit.box(screen_width, rows:getSize().h, rows) })
end

---Where to cut the thin strip: at every section as large as the one on the main bar, and at the larger ones.
---@param level number  the level of that section in the contents, 1 = outermost
---@return number[] pages  in order, from page 1; kept for the next time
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

-- ---- where the page pictures go ------------------------------------------

---Lays out the grid in the room above the sheet: pages of the screen's own shape, 3 side by side, or 5 on a wide screen.
---Fills `self.cards` and sets `self.per_grid`. The grid turns like pages do: it always begins at a multiple of its size.
---@param room number  height above the sheet in pixels
---@param gap number   between two pictures, in pixels
function Scrub:placeGrid(room, gap)
    local screen_width, screen_height = self.dimen.w, self.dimen.h
    local label_height = scale(26)
    local columns = screen_width > screen_height and 5 or 3
    local card_width = math.floor((screen_width - (columns + 1) * gap) / columns)
    local card_height = math.floor(card_width * screen_height / screen_width)
    local rows = math.max(1, math.floor((room - gap) / (card_height + label_height)))
    if card_height + label_height + gap > room then -- landscape: one row, as tall as fits
        card_height = room - label_height - gap
        card_width = math.floor(card_height * screen_width / screen_height)
        columns = math.max(1, math.floor((screen_width - gap) / (card_width + gap)))
    end
    self.per_grid = columns * rows

    -- the whole grid in the middle of the room
    local grid_width = columns * card_width + (columns - 1) * gap
    local grid_left = math.floor((screen_width - grid_width) / 2)
    local grid_top = math.floor((room - rows * (card_height + label_height)) / 2) + scale(4)

    local first_page = self.page - (self.page - 1) % self.per_grid
    for i = 0, self.per_grid - 1 do
        if first_page + i <= self.total then
            local column, row = i % columns, math.floor(i / columns)
            self.cards[#self.cards + 1] = {
                page = first_page + i,
                w = card_width,
                h = card_height,
                label = label_height,
                x = grid_left + column * (card_width + gap),
                y = grid_top + row * (card_height + label_height),
            }
        end
    end
end

---Lays out one large page in the middle, as high as the room above the sheet allows, and its neighbours beside it.
---Fills `self.cards`.
---@param room number  height above the sheet in pixels
---@param gap number   between two pictures, in pixels
function Scrub:placeLargePage(room, gap)
    local screen_width, screen_height = self.dimen.w, self.dimen.h
    local card_top = scale(20) -- and as much below
    local card_height = room - 2 * card_top
    local card_width = math.floor(card_height * screen_width / screen_height)
    local middle_left = math.floor((screen_width - card_width) / 2)
    for i = -1, 1 do
        local page = self.page + i
        if page >= 1 and page <= self.total then
            local card_left = middle_left + i * (card_width + gap)
            self.cards[#self.cards + 1] = { page = page, w = card_width, h = card_height, x = card_left, y = card_top }
        end
    end
end

---Builds the sheet and works out where each page picture goes. Call it after every change of page or view.
---It draws nothing and asks for no pictures: see move().
function Scrub:layout()
    if self.sheet_widget then
        self.sheet_widget:free()
    end
    self.sheet_widget = self:sheet()
    self[1] = self.sheet_widget
    local sheet_height = self.sheet_widget:getSize().h
    local room, gap = self.dimen.h - sheet_height, scale(16)
    self.sheet_region = Geom:new({ x = 0, y = room, w = self.dimen.w, h = sheet_height })
    self.cards = {}
    if self.grid then
        self:placeGrid(room, gap)
    else
        self:placeLargePage(room, gap)
    end
end

-- ============================================================================
-- CORE: Which page pictures are asked for, and in which order
--
-- The nearest page comes first. Around a large page, the two pages after the neighbours are fetched too, so that the next swipe is ready.
-- Pictures that are still wanted are kept, all others are let go. To fetch more pages ahead, or fewer, change `wanted`.
-- ============================================================================

---Asks KOReader for the pictures of this screen that are missing, after cancelling what it hasn't drawn yet.
---Pictures come one by one, now or later, and each repaints its own card. Needs layout() first.
function Scrub:requestTiles()
    local thumbnail = self.ui.thumbnail
    thumbnail:cancelPageThumbnailRequests(self.batch)

    local wanted = {} -- page numbers; those outside the book are skipped below
    for _i, card in ipairs(self.cards) do
        wanted[#wanted + 1] = card.page
    end
    table.sort(wanted, function(one, other) return math.abs(one - self.page) < math.abs(other - self.page) end)
    if not self.grid then
        wanted[#wanted + 1] = self.page + 2
        wanted[#wanted + 1] = self.page - 2
    end

    -- keep the pictures we have, unless they are of another size
    local width, height = self.cards[1].w, self.cards[1].h
    local size = width .. "x" .. height
    local kept = {}
    for _i, page in ipairs(wanted) do
        if page >= 1 and page <= self.total then
            kept[page] = self.tiles_size == size and self.tiles[page] or nil
        end
    end
    self.tiles, self.tiles_size = kept, size

    for _i, page in ipairs(wanted) do
        if page >= 1 and page <= self.total and not kept[page] then
            thumbnail:getPageThumbnail(page, width, height, self.batch, function(tile, _batch, delayed)
                if not tile or self.closed or self.tiles_size ~= size then
                    return
                end
                self.tiles[page] = tile
                if not delayed then -- it was in KOReader's cache: whoever called us repaints the window anyway
                    return
                end
                for _j, card in ipairs(self.cards) do
                    if card.page == page then
                        local region = Geom:new({ x = math.max(0, card.x), y = card.y, w = card.w, h = card.h })
                        UIManager:setDirty(self, "ui", region)
                    end
                end
            end)
        end
    end
end

-- ---- drawing -------------------------------------------------------------
-- In the functions below, `x` and `y` are the top left corner of the window, and `card_x` and `card_y` that of the card on the screen.
-- A neighbour of the large page hangs over the edge of the screen, and only the part that shows may be painted.

---Draws the picture in the middle of its card, or the page number while there is no picture.
---@param bb BlitBuffer
---@param x number
---@param card PageCard
---@param card_x number
---@param card_y number
function Scrub:paintPicture(bb, x, card, card_x, card_y)
    local screen_right = x + self.dimen.w
    local tile = self.tiles[card.page]
    if tile and tile.bb then
        local tile_width, tile_height = tile.bb:getWidth(), tile.bb:getHeight()
        local tile_x = card_x + math.floor((card.w - tile_width) / 2)
        local tile_y = card_y + math.floor((card.h - tile_height) / 2)
        local hidden_left = math.max(0, x - tile_x) -- so much of it is beyond the left edge
        local visible_width = math.min(tile_width - hidden_left, screen_right - (tile_x + hidden_left))
        if visible_width > 0 then
            bb:blitFrom(tile.bb, tile_x + hidden_left, tile_y, hidden_left, 0, visible_width, tile_height)
        end
        return
    end
    local number = Kit.text(Kit.pageLabel(self.ui, card.page), self.grid and 20 or 34, { color = Kit.GREY })
    local size = number:getSize()
    local number_x = card_x + math.floor((card.w - size.w) / 2)
    if number_x >= x and number_x + size.w <= screen_right then -- the whole number or none
        number:paintTo(bb, number_x, card_y + math.floor((card.h - size.h) / 2))
    end
    number:free()
end

---Draws one card: white paper, the picture, a frame, and in the grid the page number below.
---@param bb BlitBuffer
---@param x number
---@param y number
---@param card PageCard
function Scrub:paintCard(bb, x, y, card)
    local card_x, card_y = x + card.x, y + card.y
    local screen_right = x + self.dimen.w
    local visible_left, visible_right = math.max(card_x, x), math.min(card_x + card.w, screen_right)
    local visible_width = visible_right - visible_left
    if visible_width <= 0 then
        return
    end
    bb:paintRect(visible_left, card_y, visible_width, card.h, Kit.WHITE)
    self:paintPicture(bb, x, card, card_x, card_y)

    -- the frame: top, bottom, and the left and right side if they are on the screen
    local current = self.grid and card.page == self.page
    local border = current and scale(3) or scale(1.5)
    bb:paintRect(visible_left, card_y, visible_width, border, Kit.BLACK)
    bb:paintRect(visible_left, card_y + card.h - border, visible_width, border, Kit.BLACK)
    if card_x >= x then
        bb:paintRect(card_x, card_y, border, card.h, Kit.BLACK)
    end
    if card_x + card.w <= screen_right then
        bb:paintRect(card_x + card.w - border, card_y, border, card.h, Kit.BLACK)
    end

    if card.label then -- the page number, centred below the card
        local number = Kit.pageLabel(self.ui, card.page)
        local text = card.page == self.origin and T(_("%1, you are here"), number) or number
        local label = Kit.text(text, 14, { bold = current, max_width = card.w })
        label:paintTo(bb, card_x + math.floor((card.w - label:getSize().w) / 2), card_y + card.h + scale(3))
        label:free()
    end
end

---KOReader calls this to draw the window: the backdrop, the pictures or the large number of a drag, and the sheet.
---@param bb BlitBuffer
---@param x number
---@param y number
function Scrub:paintTo(bb, x, y)
    local room = self.dimen.h - self.sheet_region.h -- height above the sheet
    bb:paintRect(x, y, self.dimen.w, room + scale(16), BACKDROP) -- scale(16): behind the sheet's round corners
    if self.dragging then -- the number is what you steer by
        if self.big_number then
            self.big_number:free()
        end
        self.big_number = Kit.text(Kit.pageLabel(self.ui, self.page), 64, { bold = true })
        local size = self.big_number:getSize()
        local number_x = x + math.floor((self.dimen.w - size.w) / 2)
        local number_y = y + math.floor((room - size.h) / 2)
        self.big_number:paintTo(bb, number_x, number_y)
    else
        for _i, card in ipairs(self.cards) do
            self:paintCard(bb, x, y, card)
        end
    end
    self.sheet_widget:paintTo(bb, x, y + room)
end
Kit.safePaint(Scrub, "scrub")

-- ---- moving ------------------------------------------------------------

---Looks at another page. The book itself doesn't move.
---@param page number        outside the book, the first or last page is taken
---@param dragging? boolean  a finger is still moving: pictures wait until it lifts. Pass nil, not false, when no finger is down
function Scrub:move(page, dragging)
    page = math.max(1, math.min(self.total, page))
    if page == self.page and dragging == self.dragging then
        return
    end
    local was_dragging = self.dragging
    self.page, self.dragging = page, dragging
    self:layout()
    if dragging then
        self.ui.thumbnail:cancelPageThumbnailRequests(self.batch)
        UIManager:setDirty(self, was_dragging and "fast" or "ui") -- the first time, the pictures must go cleanly
    else
        self:requestTiles()
        UIManager:setDirty(self, "ui")
    end
end

---Changes between one large page and the grid, and remembers the choice for the next time.
function Scrub:toggleGrid()
    self.grid = not self.grid
    Kit.set("scrub_grid", self.grid)
    self:layout()
    self:requestTiles()
    UIManager:setDirty(self, "ui")
end

---Closes the window and opens the book at a page.
---@param page number  nothing more happens if it is the page that is open already
function Scrub:go(page)
    self:close()
    if page == self.origin then
        return
    end
    self.ui.link:addCurrentLocationToStack() -- this is also what shows the return button
    self.ui:handleEvent(Event:new("GotoPage", page))
end

---The bar or the strip at the height of a touch. How far left or right it is doesn't matter.
---@param pos Geom
---@return ChapterBar? bar  nil if there is neither
function Scrub:barUnder(pos)
    for _i, bar in ipairs({ self.bar, self.strip }) do
        if bar.dimen and pos.y >= bar.dimen.y and pos.y < bar.dimen.y + bar.dimen.h then
            return bar
        end
    end
end

---The picture under a touch, with its page number.
---@param pos Geom
---@return PageCard? card  nil if there is none
function Scrub:cardUnder(pos)
    for _i, card in ipairs(self.cards) do
        local in_width = pos.x >= card.x and pos.x < card.x + card.w
        local in_height = pos.y >= card.y and pos.y < card.y + card.h + (card.label or 0)
        if in_width and in_height then
            return card
        end
    end
end

-- ============================================================================
-- CORE: What taps, drags and swipes do
--
--   tap     on a bar: look at that page. On a neighbour: look at it. On the large page or in the grid: go there
--   drag    on a bar: move the handle
--   swipe   left or right: the next or previous page or grid. Down: close. Up: the contents
--   hold    on a bar: explain it when the finger lifts
-- KOReader calls these functions with each touch that no button took. They return true: nothing below the window may react to it.
-- ============================================================================

---@param _args any
---@param gesture Gesture
---@return boolean
function Scrub:onScrubTap(_args, gesture)
    local bar = self:barUnder(gesture.pos)
    if bar then
        self:move(bar:pageAt(gesture.pos.x))
        return true
    end
    local card = self:cardUnder(gesture.pos)
    if card then
        if self.grid or card.page == self.page then
            self:go(card.page)
        else
            self:move(card.page)
        end
    end
    return true
end

---A finger is moving. Where it started decides what it drags, wherever it goes after that.
---@param _args any
---@param gesture Gesture
---@return boolean
function Scrub:onScrubPan(_args, gesture)
    if self.opening then
        return true
    end
    if self.drag_bar == nil then
        local bar = self:barUnder(gesture.pos)
        self.drag_bar = bar and (bar == self.strip and "strip" or "bar") or false
    end
    if self.drag_bar then -- a name, not the bar itself: every move makes new bars
        self:move(self[self.drag_bar]:pageAt(gesture.pos.x), true)
    end
    return true
end

---A finger rests. If it lifts again, the reader wants to know what this is; if it moves on, it is dragging.
---@param _args any
---@param gesture Gesture
---@return boolean
function Scrub:onScrubHold(_args, gesture)
    self.held = self:barUnder(gesture.pos)
    return true
end

---The finger moves after resting: a drag like any other.
---@param _args any
---@param gesture Gesture
---@return boolean
function Scrub:onScrubHoldPan(_args, gesture)
    self.held = nil
    return self:onScrubPan(nil, gesture)
end

---The finger lifts after moving: the pictures come back.
---@return boolean
function Scrub:onScrubPanRelease()
    self.opening = nil
    self.drag_bar = nil
    if self.dragging then
        self:move(self.page, nil)
    end
    return true
end

---The finger lifts after resting: explains the bar, unless the finger moved in between.
---@return boolean
function Scrub:onScrubHoldRelease()
    if self.held then
        Kit.explain(_("Chapter bar"), nil, self.held.dimen)
    end
    self.held = nil
    return self:onScrubPanRelease()
end

---@param _args any
---@param gesture Gesture
---@return boolean
function Scrub:onScrubSwipe(_args, gesture)
    if self.opening then
        self.opening = nil
        return true
    end
    local bar = self.drag_bar and self[self.drag_bar] or self:barUnder(gesture.pos)
    self.drag_bar = nil
    if bar then -- a quick flick along the bar ends as a swipe
        self:move(bar:pageAt((gesture.end_pos or gesture.pos).x), nil)
        return true
    end
    if gesture.direction == "south" then
        return self:onClose()
    end
    if gesture.direction == "north" then -- up, and up again: the contents
        self:close()
        self.ui.toc:onShowToc()
        return true
    end
    if gesture.direction == "west" then
        self:onNextPage()
    elseif gesture.direction == "east" then
        self:onPrevPage()
    end
    return true
end

---The next page, or the next grid. Also for the page buttons of the device.
---@return boolean
function Scrub:onNextPage()
    self:move(self.page + (self.grid and self.per_grid or 1))
    return true
end

---The previous page, or the previous grid.
---@return boolean
function Scrub:onPrevPage()
    self:move(self.page - (self.grid and self.per_grid or 1))
    return true
end

---The Back key, or a swipe down.
---@return boolean
function Scrub:onClose()
    self:close()
    return true
end

---Closes the window. The book stays where it is.
function Scrub:close() UIManager:close(self) end

---KOReader calls this when the window opens.
---@return boolean
function Scrub:onShow()
    UIManager:setDirty(self, "ui")
    return true
end

---KOReader calls this when the window closes: no more pictures, and those of another size leave KOReader's cache.
function Scrub:onCloseWidget()
    self.closed = true
    self.ui.thumbnail:cancelPageThumbnailRequests(self.batch)
    if self.ui.thumbnail.tidyCache then
        self.ui.thumbnail:tidyCache()
    end
    UIManager:setDirty(nil, "ui")
end

-- ---- opening it --------------------------------------------------------

---What the rest of the plugin uses. The reading bar shows the same bar of chapters, so it borrows `Bar`, `rangeFor` and `SIDE`.
---@class Scrubber
---@field Bar ChapterBar
---@field rangeFor fun(ui: ReaderUI, page: number, total: number): BarRange
---@field SIDE number  margin left and right of the bar, in design units
local Scrubber = { Bar = Bar, rangeFor = rangeFor, SIDE = SIDE }

---@class ScrubberOptions
---@field page? number       where to start looking, if not at the open page
---@field opening? boolean   the finger that opened it is still on the screen; ignore it until it lifts
---@field dragging? boolean  that finger is on the bar and goes on dragging

---Opens the scrubber on top of the book. Does nothing if the part is off.
---@param ui ReaderUI
---@param options? ScrubberOptions
function Scrubber.show(ui, options)
    if not Kit.on("scrub") then
        return
    end
    options = options or {}
    Kit.try(
        "scrub",
        function()
            UIManager:show(Scrub:new({
                ui = ui,
                page = options.page,
                opening = options.opening,
                dragging = options.dragging,
                drag_bar = options.dragging and "bar" or nil,
            }))
        end
    )
end

---Makes a swipe up from the bottom edge open the scrubber. Call it once for each opened book.
---Tapping there still opens the bottom menu or the reading bar, and the outer edges are left to KOReader's brightness swipes.
---KOReader reacts to the slow version of the same movement ("pan") too, so both have to be taken over.
---@param ui ReaderUI
function Scrubber.setup(ui)
    local zones = {}
    for _i, gesture_name in ipairs({ "swipe", "pan" }) do
        zones[#zones + 1] = {
            id = "comfort_scrub_" .. gesture_name,
            ges = gesture_name,
            overrides = Kit.allZones(ui),
            screen_zone = { ratio_x = 0.15, ratio_y = 0.86, ratio_w = 0.7, ratio_h = 0.14 }, -- parts of the screen, from 0 to 1
            handler = function(gesture)
                if gesture.direction ~= "north" or not Kit.on("scrub") or not Kit.get("scrub_swipe", true) then
                    return
                end
                Scrubber.show(ui, { opening = gesture_name == "pan" })
                return true
            end,
        }
    end
    ui:registerTouchZones(zones)
end

return Scrubber
