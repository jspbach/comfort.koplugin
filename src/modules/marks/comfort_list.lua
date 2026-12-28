-- The list: every highlight, note and bookmark in the book, filtered by colour, kind and words.
--
-- Several colours can be chosen together; none chosen means all. KOReader's own list is one tap away, behind "…".
local Kit = require("src/shared/comfort_kit")
local Bar = require("src/modules/navigation/comfort_bar")
local Palette = require("src/modules/marks/comfort_palette")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local ReaderBookmark = require("apps/reader/modules/readerbookmark")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TopContainer = require("ui/widget/container/topcontainer")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local Screen = Device.screen
local ffiUtil = require("ffi/util")
local _ = require("gettext")
local scale = Kit.scale

Kit.needs(
    "list",
    ReaderBookmark,
    "ReaderBookmark",
    "onShowBookmark",
    "gotoBookmark",
    "getBookmarkPageString",
    "getBookmarkPageNumber",
    "removeItemByIndex",
    "setDogearVisibility",
    "setBookmarkNote",
    "getCurrentPageNumber"
)

---What the list shows. While the reader is away from the list, it is kept in `ui.bookmark.comfort_filter`.
---@class ListFilter
---@field kind string  "all", "highlight", "note" or "bookmark"
---@field colors table<string, true>  the chosen colours; empty means all of them
---@field text? string  words to find

---One annotation, with everything the filter compares worked out before or kept after the first time.
---@class ListEntry
---@field a table  the annotation as KOReader stores it: a highlight has a `drawer`, a page bookmark has none
---@field kind string  "highlight", "note" or "bookmark"
---@field slot string  its colour, or "none"
---@field text? string  what the row says; filled in by `List:textOf`
---@field page? number  filled in by `List:pageOf`
---@field haystack? string  all its words without capitals; filled in by `List:filter`
---@field lines? number  how many lines its text takes, 1 or 2; filled in by `List:rowHeight`

-- The buttons for the kinds: id, name, and what a long press says.
local KINDS = {
    { "all", _("All"), _("Highlights, notes and bookmarks together.") },
    { "highlight", _("Highlights"), _("Only highlights without a note.") },
    { "note", _("Notes"), _("Only highlights with a note.") },
    { "bookmark", _("Bookmarks"), _("Only bookmarked pages.") },
}

-- ---- what an annotation says -------------------------------------------

---The colour of an annotation, as KOReader's colour id.
---@return string  "none" for a bookmark that was never given a colour
local function colorOf(ui, annotation)
    if annotation.drawer then
        return annotation.color or ui.view.highlight.saved_color or "yellow"
    end
    return annotation.comfort_color or "none"
end

---A text on one line.
local function oneLine(text)
    return (text or "")
        :gsub("%s+", " ") -- line breaks and runs of spaces: "Call\n  me" gives "Call me"
        :gsub("^ ", "") -- the space that may be left at the start
end

---A text without capitals and with accents written one way, for comparing.
local function lowerCase(text) return Utf8Proc.lowercase(Utf8Proc.normalize_NFC(text or "")) end

---The words of a row: the highlighted passage, or how the page begins for a bookmark, which has no words of its own.
---@param ui ReaderUI
---@param annotation table
---@return string  never empty for a bookmark
local function rowText(ui, annotation)
    if annotation.drawer then
        return oneLine(annotation.text)
    end
    local ok, text = pcall(function() -- fails in books with fixed pages, and on a page that is gone
        local document = ui.document
        local page = document:getPageFromXPointer(annotation.page)
        local page_start = document:getPageXPointer(page)
        local page_end = page < document:getPageCount() and document:getPageXPointer(page + 1)
        return page_end and document:getTextFromXPointers(page_start, page_end)
    end)
    text = ok and text and oneLine(text) or ""
    if #text > 240 then -- more than two lines ever show
        text = text:sub(1, 240):gsub("[^ ]*$", "") -- the word that was cut in two: "the great wha" gives "the great "
    end
    return text ~= "" and text or _("Bookmarked page")
end

-- ---- the mark at the left of a row -------------------------------------

local MARK_COLUMN = 16 -- width of the stripe or flag, with the space between it and the text

---A stripe in the highlight's colour, or a small flag for a bookmark.
---@class Edge
---@field hl ReaderHighlight  knows the colours
---@field color string  colour id, or "none" for black
---@field flag boolean  a bookmark
---@field h number  height of the row's text, in pixels
local Edge = Widget:extend({})

---How much room it takes.
---@return Geom
function Edge:getSize() return Geom:new({ w = scale(MARK_COLUMN), h = self.h }) end

---Draws the stripe or the flag.
---@param bb BlitBuffer
---@param x number
---@param y number
function Edge:paintTo(bb, x, y)
    local color = self.color ~= "none" and self.hl:getHighlightColor(self.color) or Kit.BLACK
    if not self.flag then
        Kit.fill(bb, x, y + scale(3), scale(4), self.h - scale(6), color)
        return
    end
    -- The flag is a ribbon with a notch, drawn as columns one pixel wide: black, and inside it the colour.
    --   ███████
    --   ███████
    --   ██   ██   the notch is deepest in the middle
    local width, height, top, border = scale(11), scale(18), y + scale(4), scale(1)
    for column = 0, width - 1 do
        local distance_from_middle = math.abs(column + 0.5 - width / 2)
        local notch = math.floor((width / 2 - distance_from_middle) * 0.75)
        Kit.fill(bb, x + column, top, 1, height - notch, Kit.BLACK)
        if column > 0 and column < width - 1 then
            Kit.fill(bb, x + column, top + border, 1, height - notch - 2 * border, color)
        end
    end
end

-- ---- the window --------------------------------------------------------
--
--   ┌────────────────────────────────────────┐
--   │ the reading bar's icons                │   or a title with buttons, if the reading bar is off
--   │ [All 21] Highlights 12 Notes 4 …  Find │   KINDS_HEIGHT
--   │ ● 5   ● 3   ● 9   ● 4                  │   COLORS_HEIGHT
--   │ Loomings                               │   CHAPTER_HEIGHT, above the first row of each chapter
--   │ ┃ Call me Ishmael. Some years       12 │   a row: mark, text of one or two lines, page
--   │ ┃ ago, never mind how long…            │
--   │ ┃ My note about it                     │   NOTE_HEIGHT, only with a note
--   │ ────────────────────────────────────── │
--   │  ‹        Orange · 1–8 of 21         › │   Kit.FOOT
--   └────────────────────────────────────────┘

local HEADER_HEIGHT, KINDS_HEIGHT, COLORS_HEIGHT, CHAPTER_HEIGHT, NOTE_HEIGHT = 60, 44, 54, 34, 25
local SIDE_MARGIN = 24
local PAGE_COLUMN = 52 -- width of the page number at the right of a row
local LINE_SPACING = 0.25 -- extra space between lines, as a part of the letter size

---The window with the list. It shows as many rows as fit, from `first` on.
---@class List
---@field ui ReaderUI
---@field bm ReaderBookmark
---@field f ListFilter
---@field entries ListEntry[]  every annotation, in reading order
---@field slots_used table<string, true>  the colours that occur in this book
---@field items ListEntry[]  the entries that pass the filter
---@field kinds table<string, number>  the number beside each kind
---@field counts table<string, number>  the number beside each colour; nil means 0
---@field first number  index of the item at the top
---@field last number  index of the last item on the screen, set by `build`
---@field face table  the book's font
---@field line_height number  one line of text, in pixels
---@field header_height number  in pixels, set by `build`
local List = InputContainer:extend({ name = "comfort_list", covers_fullscreen = true, first = 1 })

---Measures the text and collects what is to be shown. Doesn't build the screen: that is `build`.
function List:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.face = Kit.book(self.ui, 18)
    local sample = TextBoxWidget:new({ text = "X", face = self.face, width = 500, line_height = LINE_SPACING })
    self.line_height = sample:getLineHeight()
    sample:free()
    self.ges_events = { Swipe = { GestureRange:new({ ges = "swipe", range = self.dimen }) } }
    if Device:hasKeys() then
        local keys = Device.input.group
        self.key_events = { Close = { { keys.Back } }, NextPage = { { keys.PgFwd } }, PrevPage = { { keys.PgBack } } }
    end
    self:index()
    self:filter()
end

---Makes one entry for each annotation: when the list opens, and after an edit. Filtering then only compares ready values: no page
---lookups, no text from the book, no lower-casing. See "The list" in docs/DEVELOPMENT.md.
function List:index()
    self.entries, self.slots_used = {}, {}
    for i, annotation in ipairs(self.ui.annotation.annotations) do
        local slot = colorOf(self.ui, annotation)
        self.entries[i] = { a = annotation, kind = Kit.kind(annotation), slot = slot }
        self.slots_used[slot] = true
    end
end

---The words of an entry's row. Kept in the entry, because a bookmark's come from the book.
---@param entry ListEntry
---@return string
function List:textOf(entry)
    entry.text = entry.text or rowText(self.ui, entry.a)
    return entry.text
end

---The page an item is on. Kept in the entry.
---@param index number  in `items`
---@return number
function List:pageOf(index)
    local entry = self.items[index]
    entry.page = entry.page or self.bm:getBookmarkPageNumber(entry.a)
    return entry.page
end

-- ============================================================================
-- CORE: What the filter lets through, and the number on each button
--
-- An entry is shown if its colour, its kind and its words all fit. The words are those of the passage, the note and the chapter.
-- A button's number says what a tap on it would show: the kinds count what fits the chosen colours and words, whatever its kind,
-- and the colours count what fits the chosen kind and words, whatever its colour.
-- To add a filter, or to search in more than those three texts, start here.
-- ============================================================================

---Works out `items`, `kinds` and `counts` from the filter `f`, in one pass over `entries`.
function List:filter()
    local filter, query = self.f, self.f.text and lowerCase(self.f.text)
    local any_color = next(filter.colors) == nil
    local kinds, counts, items = { all = 0, highlight = 0, note = 0, bookmark = 0 }, {}, {}
    for _i, entry in ipairs(self.entries) do
        local color_fits = any_color or filter.colors[entry.slot]
        local kind_fits = filter.kind == "all" or filter.kind == entry.kind
        if (color_fits or kind_fits) and query then
            entry.haystack = entry.haystack
                or lowerCase(self:textOf(entry) .. "\n" .. (entry.a.note or "") .. "\n" .. (entry.a.chapter or ""))
            if not entry.haystack:find(query, 1, true) then
                color_fits, kind_fits = false, false
            end
        end
        if color_fits then
            kinds.all, kinds[entry.kind] = kinds.all + 1, kinds[entry.kind] + 1
        end
        if kind_fits then
            counts[entry.slot] = (counts[entry.slot] or 0) + 1
        end
        if color_fits and kind_fits then
            items[#items + 1] = entry
        end
    end
    self.items, self.kinds, self.counts = items, kinds, counts
end

---The first item at or after the open page. Annotations are kept in reading order, so halving the range finds it.
---@return number index  in `items`; 1 if there is none
function List:here()
    local current_page = self.ui:getCurrentPage()
    local found = Kit.firstWhere(#self.items, function(index) return self:pageOf(index) >= current_page end)
    return self.items[found] and found or 1
end

---Applies a changed filter and shows the result from its beginning.
function List:refilter()
    self:filter()
    self:showFrom(1)
end

---The width of a row's text, in pixels.
---@return number
function List:textWidth() return self.dimen.w - scale(2 * SIDE_MARGIN + MARK_COLUMN + PAGE_COLUMN) end

---The height of a row: one or two lines of text, the note if there is one, and the space around them.
---@param index number  in `items`
---@return number  in pixels
function List:rowHeight(index)
    local entry = self.items[index]
    if not entry.lines then
        local text = self:textOf(entry)
        entry.lines = 2
        if #text < 200 then -- a longer text never fits on one line, so it needn't be measured
            local one_line = Kit.text(text, 18, { face = self.face })
            if one_line:getWidth() < self:textWidth() - scale(2) then
                entry.lines = 1
            end
            one_line:free()
        end
    end
    return entry.lines * self.line_height + scale(18) + (entry.a.note and scale(NOTE_HEIGHT) or 0)
end

---Whether an item is the first of its chapter.
---@param index number  in `items`
---@return boolean
function List:newChapter(index)
    return index == 1 or (self.items[index].a.chapter or "") ~= (self.items[index - 1].a.chapter or "")
end

---The height left for rows and chapter lines, in pixels. Needs `header_height`, so `build` sets that first.
---@return number
function List:room()
    return self.dimen.h - self.header_height - scale(KINDS_HEIGHT) - scale(COLORS_HEIGHT) - scale(Kit.FOOT)
end

---The names of the chosen colours: "Yellow, Orange".
---@return string?  nil if none is chosen
function List:title()
    local names = {}
    for _i, color in ipairs(Palette.list) do
        if self.f.colors[color.slot] then
            names[#names + 1] = Palette.name(self.ui.highlight, color.slot)
        end
    end
    return #names > 0 and table.concat(names, ", ") or nil
end

---One row: the mark, the text with its note below, the page at the right, and a thin line. A tap opens the book there, a long press
---opens the card for editing.
---@param index number  in `items`
---@return Widget
function List:row(index)
    local entry, width = self.items[index], self.dimen.w
    local annotation = entry.a
    local text_width = self:textWidth()
    local text = VerticalGroup:new({
        align = "left",
        TextBoxWidget:new({
            text = self:textOf(entry),
            face = self.face,
            width = text_width,
            line_height = LINE_SPACING,
            height = 2 * self.line_height,
            height_adjust = true,
            height_overflow_show_ellipsis = true,
            fgcolor = annotation.drawer and Kit.BLACK or Kit.GREY,
        }),
    })
    if annotation.note then
        table.insert(
            text,
            LeftContainer:new({
                dimen = Geom:new({ w = text_width, h = scale(NOTE_HEIGHT) }),
                Kit.text(oneLine(annotation.note), 15, { bold = true, max_width = text_width }),
            })
        )
    end
    local text_height = text:getSize().h
    local on_open_page = self:pageOf(index) == self.ui:getCurrentPage()
    local page_number = RightContainer:new({ -- level with the first line of the text
        dimen = Geom:new({ w = scale(PAGE_COLUMN), h = self.line_height }),
        Kit.text(
            self.bm:getBookmarkPageString(annotation.page),
            15,
            { bold = on_open_page, color = on_open_page and Kit.BLACK or Kit.GREY }
        ),
    })
    return Kit.Tap:new({
        callback = function() self:go(annotation) end,
        hold_callback = function() self:edit(annotation) end,
        VerticalGroup:new({
            align = "left",
            Kit.box(
                width,
                self:rowHeight(index) - scale(1), -- 1 for the line below
                HorizontalGroup:new({
                    align = "top",
                    Edge:new({
                        hl = self.ui.highlight,
                        color = entry.slot,
                        flag = not annotation.drawer,
                        h = text_height,
                    }),
                    TopContainer:new({ dimen = Geom:new({ w = text_width, h = text_height }), text }),
                    page_number,
                })
            ),
            HorizontalGroup:new({ Kit.gap(SIDE_MARGIN), Kit.hline(width - 2 * scale(SIDE_MARGIN)) }),
        }),
    })
end

---The top of the screen, and the buttons at the right end of the line of kinds. With the reading bar on, the top is its row of
---icons, and "Find" and "…" move down to that line. Without it, the top is a title with all buttons, and that line has none.
---@return Widget header, Widget tools, boolean has_icons
function List:header()
    local width, filter = self.dimen.w, self.f
    local tools = HorizontalGroup:new({ align = "center" })
    local stock_button = Kit.iconButton("more", _("KOReader's own list"), function() self:stock() end, { size = 22 })
    local icons = Bar.icons(self.ui, "list", function(another_screen_follows)
        self:onClose()
        self.bm.comfort_filter = another_screen_follows and filter or nil -- kept for the way back
    end)
    if icons then
        if not filter.text then
            local look = { bold = false, size = 14, pad = 12, vpad = 6, hint = _("Find words in this list") }
            table.insert(tools, Kit.textButton(_("Find"), function() self:ask() end, look))
        end
        table.insert(tools, stock_button)
        table.insert(tools, Kit.gap(10))
        return icons, tools, true
    end
    local header = Kit.line(
        width,
        HEADER_HEIGHT,
        HorizontalGroup:new({
            Kit.gap(SIDE_MARGIN),
            Kit.text(
                self:title() or _("Highlights and bookmarks"),
                20,
                { bold = true, max_width = width - scale(SIDE_MARGIN + 3 * Kit.CELL + 24) } -- three buttons
            ),
        }),
        HorizontalGroup:new({
            Kit.iconButton("search", _("Find words in this list"), function() self:ask() end, { size = 22 }),
            stock_button,
            Kit.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }),
            Kit.gap(10),
        })
    )
    return header, tools, false
end

---The buttons for the kinds, each with its number, and after them the words that are searched for, with a cross to drop them.
---@param tools Widget  what stands at the right end of this line, to know how much room is left
---@return Widget
function List:kindButtons(tools)
    local filter = self.f
    local row = HorizontalGroup:new({ align = "center", Kit.gap(SIDE_MARGIN - 10) })
    for _i, kind in ipairs(KINDS) do
        local id, name, help = kind[1], kind[2], kind[3]
        local chosen = filter.kind == id
        table.insert(
            row,
            Kit.textButton(name .. " " .. self.kinds[id], function()
                filter.kind = id
                self:refilter()
            end, {
                filled = chosen,
                plain = not chosen,
                bold = chosen,
                size = 14,
                pad = 10,
                vpad = 6,
                hint = name,
                help = help,
            })
        )
    end
    if filter.text then
        -- 6: the gap before the button, 20: its two sides, 14: some air before the tools
        local words_width = self.dimen.w - row:getSize().w - tools:getSize().w - scale(6 + 20 + 14)
        row:resetLayout() -- it was measured, and now it grows
        table.insert(row, Kit.gap(6))
        table.insert(
            row,
            Kit.textButton("×  “" .. filter.text .. "”", function()
                filter.text = nil
                self:refilter()
            end, {
                bold = false,
                size = 14,
                pad = 10,
                vpad = 6,
                max_width = words_width,
                hint = _("Clear the words"),
            })
        )
    end
    return row
end

---The colours, each with its number if there is room for numbers. Colours that aren't on the bars come last, and only if this
---book has them.
---@return Widget
function List:colorButtons()
    local filter = self.f
    local slots, listed = {}, {}
    for _i, slot in ipairs(Kit.colors) do
        slots[#slots + 1], listed[slot] = slot, true
    end
    for slot in ffiUtil.orderedPairs(self.slots_used) do
        if not listed[slot] then
            slots[#slots + 1] = slot
        end
    end

    -- the line's width divided evenly, but never less than a finger needs, and not so much that few colours stand far apart
    local even_share = math.floor((self.dimen.w - 2 * scale(SIDE_MARGIN - 10)) / #slots)
    local cell_width = math.max(scale(Kit.CELL), math.min(scale(92), even_share))
    local numbers_fit = cell_width > scale(Kit.CELL + 12)

    local row = HorizontalGroup:new({ align = "center", Kit.gap(SIDE_MARGIN - 10) })
    for _i, slot in ipairs(slots) do
        local count = self.counts[slot]
        table.insert(
            row,
            Kit.dot(
                self.ui.highlight,
                slot,
                filter.colors[slot],
                function()
                    filter.colors[slot] = not filter.colors[slot] or nil -- true or absent, never false: see `filter`
                    self:refilter()
                end,
                _("Shows only this colour. Tap several to see them together."),
                numbers_fit and { w = cell_width - scale(Kit.CELL), text = count and tostring(count) or "" }
            )
        )
    end
    return row
end

---The line with a chapter's title, above its rows.
---@param chapter? string  nil or empty for an annotation outside every chapter
---@return Widget
function List:chapterLine(chapter)
    local width = self.dimen.w
    local title = chapter
    if not chapter or chapter == "" then
        local has_contents = #(self.ui.toc.toc or {}) > 0
        title = has_contents and _("Before the first chapter") or _("In this document")
    end
    return Kit.line(
        width,
        CHAPTER_HEIGHT,
        HorizontalGroup:new({
            Kit.gap(SIDE_MARGIN),
            Kit.text(title, 14, { bold = true, max_width = width - 2 * scale(SIDE_MARGIN) }),
        })
    )
end

---Builds the screen from the item `first` on, and sets `last`. Doesn't draw it: that is `showFrom`.
function List:build()
    if self[1] then
        self[1]:free()
    end
    local width = self.dimen.w
    local header, tools, has_icons = self:header()
    self.header_height = header:getSize().h
    local kind_buttons = self:kindButtons(tools)
    local color_buttons = self:colorButtons()

    -- add rows until the next one doesn't fit
    local rows, used, index = VerticalGroup:new({ align = "left" }), 0, self.first
    while self.items[index] do
        local starts_chapter = index == self.first or self:newChapter(index)
        local needed = self:rowHeight(index) + (starts_chapter and scale(CHAPTER_HEIGHT) or 0)
        if used + needed > self:room() then
            break
        end
        if starts_chapter then
            table.insert(rows, self:chapterLine(self.items[index].a.chapter))
        end
        table.insert(rows, self:row(index))
        used, index = used + needed, index + 1
    end
    self.last = index - 1

    if #self.items == 0 then
        local message = #self.ui.annotation.annotations == 0 and _("Nothing marked in this book yet.")
            or _("Nothing here matches.")
        used = scale(120)
        table.insert(rows, Kit.box(width, used, Kit.text(message, 16, { color = Kit.GREY })))
    end

    local on_prev, on_next = function() self:onPrevPage() end, function() self:onNextPage() end
    -- the chosen colours are named at the top or, if the icons are there, at the bottom
    local footer_label = has_icons and self:title()
    self[1] = Kit.fullPage(self.dimen, {
        header,
        Kit.line(width, KINDS_HEIGHT, kind_buttons, tools),
        Kit.line(width, COLORS_HEIGHT, color_buttons),
        rows,
        VerticalSpan:new({ width = self:room() - used }), -- keeps the page arrows at the bottom
        Kit.pager(width, self.first, self.last, #self.items, on_prev, on_next, footer_label),
    })
end

---Shows the list from a given item on.
---@param index number  anything below 1 means the first
---@return true
function List:showFrom(index)
    self.first = math.max(1, index)
    self:build()
    UIManager:setDirty(self, "ui")
    return true
end

---The next screen; nothing happens on the last one.
---@return true
function List:onNextPage()
    if self.last < #self.items then
        self:showFrom(self.last + 1)
    end
    return true
end

---The previous screen; the first one is only drawn again.
---@return true
function List:onPrevPage()
    -- Fill a screen backwards. The row at the top always carries its chapter, so that line is counted from the start, and a chapter
    -- line lower down is counted when the row above it is added.
    local used, index = scale(CHAPTER_HEIGHT), self.first
    while index > 1 do
        local chapter_line_below = index < self.first and self:newChapter(index)
        local needed = self:rowHeight(index - 1) + (chapter_line_below and scale(CHAPTER_HEIGHT) or 0)
        if used + needed > self:room() then
            break
        end
        used, index = used + needed, index - 1
    end
    return self:showFrom(index)
end

---Swipes turn the pages of the list.
---@param _args any  unused
---@param gesture table  KOReader's gesture, with its `direction`
---@return true
function List:onSwipe(_args, gesture)
    if gesture.direction == "west" or gesture.direction == "north" then
        return self:onNextPage()
    end
    if gesture.direction == "east" or gesture.direction == "south" then
        return self:onPrevPage()
    end
    return true
end

---Closes the list and forgets the filter.
---@return true
function List:onClose()
    self.bm.comfort_filter = nil
    UIManager:close(self)
    return true
end

---Draws the window. Only here so that `Kit.safePaint` has a function to guard.
---@param bb BlitBuffer
---@param x number
---@param y number
function List:paintTo(bb, x, y) InputContainer.paintTo(self, bb, x, y) end
Kit.safePaint(List, "list")

---Refreshes the screen when the window opens.
function List:onShow() UIManager:setDirty(self, "ui") end
---Refreshes the screen when the window has closed.
function List:onCloseWidget() UIManager:setDirty(nil, "ui") end

---Closes the list and opens the book at an annotation. The filter is kept, so the list reopens as the reader left it.
---@param annotation table
function List:go(annotation)
    self.bm.comfort_filter = self.f
    UIManager:close(self)
    self.ui.link:addCurrentLocationToStack()
    self.bm:gotoBookmark(annotation.page, annotation.pos0)
end

-- ---- editing -----------------------------------------------------------

---An annotation's place in KOReader's own list of them. Asked for right before each change, since an edit can move or remove others.
---@param annotation table
---@return number?  nil if it was deleted
function List:indexOf(annotation)
    for i, other in ipairs(self.ui.annotation.annotations) do
        if annotation == other then
            return i
        end
    end
end

---Collects and filters again after an edit, and stays at the same place as far as it still exists.
function List:changed()
    self:index()
    self:filter()
    self:showFrom(math.min(self.first, math.max(1, #self.items)))
end

---Asks, and then deletes an annotation.
---@param annotation table
function List:confirmDelete(annotation)
    local question = not annotation.drawer and _("Delete this bookmark?")
        or annotation.note and _("Delete this highlight and its note?")
        or _("Delete this highlight?")
    UIManager:show(require("ui/widget/confirmbox"):new({
        ok_text = _("Delete"),
        text = question,
        ok_callback = function()
            local index = self:indexOf(annotation)
            if not index then
                return
            end
            if annotation.drawer then
                self.ui.highlight:deleteHighlight(index)
            else
                self.bm:removeItemByIndex(index)
                self.bm:setDogearVisibility(self.bm:getCurrentPageNumber())
            end
            self:changed()
        end,
    }))
end

---Opens the card for one annotation, from a long press on its row: its colour, its note (highlights only), delete.
---@param annotation table
function List:edit(annotation)
    local card
    ---Makes a button's action: closes the card, then calls `change` with the annotation's index, unless it is gone.
    local function action(change)
        return function()
            UIManager:close(card)
            local index = self:indexOf(annotation)
            if index then
                change(index)
            end
        end
    end
    local row = HorizontalGroup:new({ align = "center" })
    for _i, slot in ipairs(Kit.colors) do
        table.insert(
            row,
            Kit.dot(
                self.ui.highlight,
                slot,
                colorOf(self.ui, annotation) == slot,
                action(function(index)
                    if annotation.drawer then
                        Kit.setColor(self.ui.highlight, index, slot)
                    else
                        annotation.comfort_color = slot
                        self.ui:handleEvent(Event:new("AnnotationsModified", { annotation }))
                    end
                    self:changed()
                end),
                _("Changes the colour to this one.")
            )
        )
    end
    table.insert(row, Kit.vline())
    if annotation.drawer then
        table.insert(
            row,
            Kit.iconButton(
                "note",
                annotation.note and _("Edit note") or _("Add note"),
                action(function(index)
                    self.bm:setBookmarkNote(index, nil, nil, function() self:changed() end)
                end)
            )
        )
    end
    table.insert(row, Kit.iconButton("trash", _("Delete"), action(function() self:confirmDelete(annotation) end)))

    -- in the middle, just above the bottom line of the list
    local frame = Kit.card(row)
    local size = frame:getSize()
    card = Kit.Float:new({
        part = "list",
        frame = frame,
        x = math.floor((self.dimen.w - size.w) / 2),
        y = self.dimen.h - size.h - scale(Kit.FOOT + 8),
    })
    UIManager:show(card)
end

---Asks for words to find. Empty means no longer looking for any.
function List:ask()
    Kit.ask(_("Find in highlights, notes and chapters"), self.f.text, _("Find"), function(text)
        self.f.text = text ~= "" and text or nil
        self:refilter()
    end)
end

-- ---- KOReader's own list, and taking over from it ------------------------
-- KOReader's list is still needed for sorting, exporting and selecting several. It reopens itself after some actions, through the
-- same `onShowBookmark` that opens ours. `ui.bookmark.comfort_stock` is true while that function must mean KOReader's.

---Closes this list and opens KOReader's.
function List:stock()
    self:onClose()
    self.bm.comfort_stock = true
    self.bm:onShowBookmark()
    if not self.bm.bookmark_menu then
        self.bm.comfort_stock = nil
    end -- newer KOReader: a separate browser that never comes back here
end

---Opens our list at the reader's place in the book: on the first screen if that shows it, else with it at the top.
---@param bookmark ReaderBookmark
local function openList(bookmark)
    local filter = bookmark.comfort_filter or { kind = "all", colors = {} }
    local list = List:new({ ui = bookmark.ui, bm = bookmark, f = filter })
    local here = list:here()
    list.first = 1
    list:build()
    if here > list.last then
        list.first = here
        list:build()
    end
    UIManager:show(list)
end

local originalShow = ReaderBookmark.onShowBookmark

-- ============================================================================
-- CORE: Which list opens
--
-- Ours, unless the reader asked for KOReader's, or KOReader is reopening its own list with a filter only that one knows.
-- To change when KOReader's list is used, start here.
-- ============================================================================

---Replaces KOReader's function, which opens its list of bookmarks.
---@param ... any  passed on to KOReader's function
---@return any  true if our list opened, else what KOReader's function returns
function ReaderBookmark:onShowBookmark(...)
    local wants_stock = self.comfort_stock
        or self.match_table -- the rest are KOReader's own filters
        or self.show_edited_only
        or self.show_drawer_only
        or self.show_color_only
    if Kit.on("list") and not wants_stock then
        local ok = Kit.try("list", function() openList(self) end)
        if ok then
            return true
        end
    end
    local result = originalShow(self, ...)
    -- KOReader's list may close only to open again within the same tap. So its closing means KOReader's list once more, until that
    -- tap is over.
    local menu = self.bookmark_menu and self.bookmark_menu[1]
    if menu and menu.close_callback then
        local close = menu.close_callback
        menu.close_callback = function(...)
            self.comfort_stock = true
            UIManager:nextTick(function()
                if not self.bookmark_menu then
                    self.comfort_stock = nil
                end
            end)
            return close(...)
        end
    end
    return result
end
