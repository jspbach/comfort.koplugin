-- Search in the book: the search box, the list of matches, and the small card for stepping from match to match.
--
-- The magnifier in KOReader's menu opens the box at once. A search finds whole words unless the reader asks for parts of words too.
-- KOReader does the searching; this file drops the matches that aren't whole words and shows the rest.
local Kit = require("src/shared/comfort_kit")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputText = require("ui/widget/inputtext")
local LeftContainer = require("ui/widget/container/leftcontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local ReaderMenu = require("apps/reader/modules/readermenu")
local ReaderSearch = require("apps/reader/modules/readersearch")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TopContainer = require("ui/widget/container/topcontainer")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local scale = Kit.scale

Kit.needs(
    "search",
    ReaderSearch,
    "ReaderSearch",
    "onShowFulltextSearchInput",
    "onShowFindAllResults",
    "gotoResultsItem",
    "searchText",
    "restorePageView"
)

---One match, as KOReader's `findAllText` returns it.
---@class SearchHit
---@field start string|number  where it begins: a position in the text (EPUB), or the page (PDF)
---@field end string|number  where it ends, likewise
---@field matched_text string
---@field matched_word_prefix? string  letters of the same word before the match: "s" when "mall" is found in "small"
---@field matched_word_suffix? string  letters of the same word after it
---@field prev_text? string  a few words before the match
---@field next_text? string  a few words after it
---@field pageno? number  filled in by `Results:pageOf`
---@field chapter? string  filled in by `Results:chapterOf`

---What was searched for. It is kept in `ui.search.comfort_query`.
---@class SearchQuery
---@field text string
---@field whole boolean  whole words only
---@field case boolean  capitals must match

-- ---- finding -----------------------------------------------------------

-- ============================================================================
-- CORE: Which matches count as a whole word
--
-- KOReader finds the text anywhere, also inside words, and reports what stands next to it. A match is a whole word if no letter or
-- digit is glued to either side. (KOReader's regular expressions can't do this: \ball\b also matches "small".)
-- To change what counts as a letter, or to treat hyphens and apostrophes differently, start here.
-- ============================================================================

-- In UTF-8 a letter like "é" is a first byte that tells how long the letter is, and then one or more bytes from \128 to \191.
-- The first bytes \195 to \225 cover the accented, Greek, Cyrillic and other alphabets, but not dashes and curly quotes (\226).

---Whether a text ends in a letter or digit: "small" and "café" do, "small " and "small—" don't.
---@param text? string
---@return any  true or a number if it does; nil or false if not, or without a text
local function endsInLetter(text)
    return text
        and text:find("[%w\195-\225][\128-\191]*$") -- the last letter with all its bytes: the "é" of "café"
        and not text:find("\194[\128-\191]$") -- but not a sign such as "«" or a no-break space
end

---Whether a text begins with a letter or digit: "small" and "été" do, " small" and "—small" don't.
---@param text? string
---@return any  a number if it does; nil if not, or without a text
local function startsWithLetter(text)
    return text and text:find("^[%w\195-\225]") -- the first byte of a letter: the "s" of "small", half of the "é" of "été"
end

---Whether a match in an EPUB is a word, or several words, of its own.
---@param hit SearchHit
---@return boolean
local function isWholeWord(hit)
    return (hit.matched_word_prefix or "") == ""
        and (hit.matched_word_suffix or "") == ""
        and not endsInLetter(hit.prev_text)
        and not startsWithLetter(hit.next_text)
end

---A word without capitals and without the punctuation around it, to compare words in a PDF.
local function bareWord(word)
    return Utf8Proc
        .lowercase(word)
        :gsub("^%p+", "") -- punctuation at the start: "(whale" gives "whale"
        :gsub("%p+$", "") -- punctuation at the end: "whale," gives "whale"
end

---Searches the book and keeps the matches the reader asked for. Slow in a big book, so it runs in a separate process.
---@param search ReaderSearch
---@param text string
---@param whole boolean  whole words only
---@param case boolean  capitals must match
---@return SearchHit[]  in reading order
local function collectHits(search, text, whole, case)
    local ui = search.ui
    local flags = search.default_search_type and search.default_search_type.flags -- none before 2026.07
    if flags and whole and ui.rolling and search.whole_words_flags then
        flags = flags + search.whole_words_flags -- KOReader's own search for whole words, once it has it
    end
    -- 12 words around each match; more matches for whole words, since many of them are dropped again
    local all = ui.document:findAllText(text, not case, 12, whole and 20000 or 5000, false, flags) or {}
    if not whole then
        return all
    end
    local kept = {}
    if ui.paging then -- a PDF reports the full word around a match, with its punctuation
        if text:find("%s") then -- several words, "white whale": there is no single word to compare with
            return all
        end
        for _i, hit in ipairs(all) do
            local full_word = (hit.matched_word_prefix or "") .. hit.matched_text .. (hit.matched_word_suffix or "")
            if bareWord(full_word) == bareWord(text) then
                kept[#kept + 1] = hit
            end
        end
        return kept
    end
    for _i, hit in ipairs(all) do
        if isWholeWord(hit) then
            kept[#kept + 1] = hit
        end
    end
    return kept
end

---Puts a search at the front of the recent ones. The last five are kept, each once.
local function remember(query)
    local recent = { query }
    for _i, earlier in ipairs(Kit.get("recent", {})) do
        if earlier ~= query and #recent < 5 then
            recent[#recent + 1] = earlier
        end
    end
    Kit.set("recent", recent)
end

local showResults -- defined below the list it opens

---Searches the book and opens the list of matches, or says that there are none. The reader can stop the search with a tap.
---Leaves the matches and the query in KOReader's search module, where KOReader expects them.
---If KOReader's search fails, this part is switched off and KOReader's own search box opens with the words filled in.
---@param search ReaderSearch
---@param text string  as typed; does nothing if it holds only spaces
---@param whole boolean  whole words only
---@param case boolean  capitals must match
local function find(search, text, whole, case)
    text = Utf8Proc
        .normalize_NFC(text)
        :gsub("^%s+", "") -- spaces at the start: " whale" gives "whale"
        :gsub("%s+$", "") -- spaces at the end
    if text == "" then
        return
    end
    remember(text)
    -- what KOReader's own search box would have left behind: its other search functions read it
    local ui = search.ui
    ui.doc_settings:saveSetting("fulltext_search_last_search_text", text)
    search.last_search_text = text
    search.start_page = ui.paging and search.view.state.page or ui.document:getXPointer()
    search.case_insensitive, search.current_search_type = not case, search.default_search_type
    Trapper:wrap(function()
        local message = InfoMessage:new({ text = _("Searching…") })
        UIManager:show(message)
        UIManager:forceRePaint()
        local completed, hits = Trapper:dismissableRunInSubprocess(
            function() return collectHits(search, text, whole, case) end,
            message
        )
        if not completed then
            return
        end
        UIManager:close(message)
        if not hits then -- the search itself broke
            Kit.fail("search", "the search failed")
            return search:onShowFulltextSearchInput(text)
        end
        search.findall_results = hits
        search.last_search_hash = "comfort" .. text .. tostring(whole) .. tostring(case)
        search.comfort_query = { text = text, whole = whole, case = case }
        if #hits == 0 then
            UIManager:show(InfoMessage:new({
                text = whole and T(_("“%1” isn't in this book as a whole word."), text)
                    or T(_("“%1” isn't in this book."), text),
            }))
        else
            showResults(search)
        end
    end)
end

-- ---- the list of matches ----------------------------------------------
--
--   ┌──────────────────────────────────────┐
--   │ “whale”  214 matches          (o)  ✕ │   HEADER_HEIGHT
--   │ Loomings                             │   CHAPTER_HEIGHT, above the first match of each chapter
--   │ …there floated the great          12 │   a row: two lines of text, the page at the right
--   │ **whale**, spouting his frothed…     │
--   │ ──────────────────────────────────── │
--   │  ‹            1–9 of 214           › │   Kit.FOOT
--   └──────────────────────────────────────┘

local HEADER_HEIGHT, CHAPTER_HEIGHT = 60, 34
local SIDE_MARGIN = 24
local PAGE_COLUMN = 60 -- width of the page number at the right of a row
local LINE_SPACING = 0.25 -- extra space between lines, as a part of the letter size

---The window with the matches. It shows as many rows as fit, from `first` on.
---@class Results
---@field search ReaderSearch
---@field ui ReaderUI
---@field items SearchHit[]
---@field first number  index of the match at the top
---@field last number  index of the last match on the screen, set by `build`
---@field face table  the book's font
---@field line_height number  one line of text, in pixels
---@field row_height number  one match, in pixels
local Results = InputContainer:extend({ covers_fullscreen = true, first = 1 })

---The page a match is on. Kept in the match, because asking for it is slow in a book that flows.
---@param index number
---@return number
function Results:pageOf(index)
    local hit = self.items[index]
    if not hit.pageno then
        hit.pageno = self.ui.rolling and self.ui.document:getPageFromXPointer(hit.start) or hit.start
    end
    return hit.pageno
end

---The title of the chapter a match is in. Kept in the match.
---@param index number
---@return string  empty before the first chapter, or if the book has none
function Results:chapterOf(index)
    local hit = self.items[index]
    if not hit.chapter then
        hit.chapter = self.ui.toc:getTocTitleByPage(hit.start) or ""
    end
    return hit.chapter
end

---Measures the text and builds the first screen. Called by KOReader when the window is made.
function Results:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.face = Kit.book(self.ui, 18)
    local sample = TextBoxWidget:new({ text = "X", face = self.face, width = 500, line_height = LINE_SPACING })
    self.line_height = sample:getLineHeight()
    sample:free()
    self.row_height = 2 * self.line_height + scale(20)
    self.ges_events = { Swipe = { GestureRange:new({ ges = "swipe", range = self.dimen }) } }
    if Device:hasKeys() then
        local keys = Device.input.group
        self.key_events = { Close = { { keys.Back } }, NextPage = { { keys.PgFwd } }, PrevPage = { { keys.PgBack } } }
    end
    self:build()
end

---The text around a match, with the match in bold: at most two lines.
---@param hit SearchHit
---@param width number  in pixels
---@return TextBoxWidget
function Results:snippet(hit, width)
    -- An EPUB's texts hold the spaces around the match, a PDF's don't.
    local space = self.ui.paging and " " or ""
    local before = (hit.prev_text or "")
        :gsub("^%s+", "") -- spaces at the start
        :gsub("%s+", " ") -- line breaks and runs of spaces: "the\n  whale" gives "the whale"
    local after = (hit.next_text or ""):gsub("%s+", " ") -- the same
    local text = TextBoxWidget.PTF_HEADER -- tells KOReader that the text holds marks for bold
        .. "…"
        .. before
        .. space
        .. (hit.matched_word_prefix or "")
        .. TextBoxWidget.PTF_BOLD_START
        .. hit.matched_text
        .. TextBoxWidget.PTF_BOLD_END
        .. (hit.matched_word_suffix or "")
        .. space
        .. after
        .. "…"
    return TextBoxWidget:new({
        text = text,
        face = self.face,
        width = width,
        line_height = LINE_SPACING,
        height = 2 * self.line_height,
        height_adjust = true,
        height_overflow_show_ellipsis = true,
    })
end

---The height left for rows and chapter lines, in pixels.
---@return number
function Results:room() return self.dimen.h - scale(HEADER_HEIGHT) - scale(Kit.FOOT) end

---The line with a chapter's title, above its matches.
---@param chapter string  empty for text outside every chapter
---@return Widget
function Results:chapterLine(chapter)
    local width = self.dimen.w
    local title = chapter
    if chapter == "" then
        local has_contents = #(self.ui.toc.toc or {}) > 0
        title = has_contents and _("Before the first chapter") or _("In this document")
    end
    return LeftContainer:new({
        dimen = Geom:new({ w = width, h = scale(CHAPTER_HEIGHT) }),
        HorizontalGroup:new({
            Kit.gap(SIDE_MARGIN),
            Kit.text(title, 14, { bold = true, max_width = width - 2 * scale(SIDE_MARGIN) }),
        }),
    })
end

---One match: its text, its page at the right, and a thin line below. A tap opens the book there.
---@param index number
---@return Widget
function Results:row(index)
    local hit = self.items[index]
    local page = self:pageOf(index)
    local page_label = self.ui.annotation:getPageRef(hit.start, page) or page

    local width = self.dimen.w
    local content_width = width - 2 * scale(SIDE_MARGIN)
    local text_width = content_width - scale(PAGE_COLUMN)
    local snippet = self:snippet(hit, text_width)
    local text = TopContainer:new({ -- always two lines high, so that all rows are equal
        dimen = Geom:new({ w = text_width, h = 2 * self.line_height }),
        LeftContainer:new({ dimen = Geom:new({ w = text_width, h = snippet:getSize().h }), snippet }),
    })
    local page_number = RightContainer:new({ -- level with the first line of the text
        dimen = Geom:new({ w = scale(PAGE_COLUMN), h = self.line_height }),
        Kit.text(tostring(page_label), 15, { color = Kit.GREY }),
    })
    return Kit.Tap:new({
        hint = _("Match"),
        callback = function() self:pick(index) end,
        VerticalGroup:new({
            align = "left",
            Kit.box(width, self.row_height - scale(1), HorizontalGroup:new({ align = "top", text, page_number })),
            HorizontalGroup:new({ Kit.gap(SIDE_MARGIN), Kit.hline(content_width) }),
        }),
    })
end

---The top line: what was searched and how often it was found; at the right a new search, and close.
---@return Widget
function Results:header()
    local width, query = self.dimen.w, self.search.comfort_query
    local count = T(#self.items == 1 and _("%1 match") or _("%1 matches"), #self.items)
    return Kit.line(
        width,
        HEADER_HEIGHT,
        HorizontalGroup:new({
            align = "center",
            Kit.gap(SIDE_MARGIN),
            Kit.text("“" .. query.text .. "”", 20, { bold = true, max_width = math.floor(width * 0.5) }),
            Kit.gap(10),
            Kit.text(count .. (query.whole and "" or _(", parts of words too")), 15, { color = Kit.GREY }),
        }),
        HorizontalGroup:new({
            Kit.iconButton("search", _("New search"), function()
                self:onClose()
                self.search:onShowFulltextSearchInput(query.text)
            end, { size = 22 }),
            Kit.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }),
            Kit.gap(10),
        })
    )
end

---Builds the screen from the match `first` on, and sets `last`. Doesn't draw it: that is `showFrom`.
function Results:build()
    if self[1] then
        self[1]:free()
    end
    -- add rows until the next one doesn't fit
    local rows, used, index = VerticalGroup:new({ align = "left" }), 0, self.first
    while self.items[index] do
        local chapter = self:chapterOf(index)
        local starts_chapter = index == self.first or chapter ~= self:chapterOf(index - 1)
        local needed = self.row_height + (starts_chapter and scale(CHAPTER_HEIGHT) or 0)
        if used + needed > self:room() then
            break
        end
        if starts_chapter then
            table.insert(rows, self:chapterLine(chapter))
        end
        table.insert(rows, self:row(index))
        used, index = used + needed, index + 1
    end
    self.last = index - 1

    local on_prev, on_next = function() self:onPrevPage() end, function() self:onNextPage() end
    self[1] = Kit.fullPage(self.dimen, {
        self:header(),
        rows,
        VerticalSpan:new({ width = self:room() - used }), -- keeps the page arrows at the bottom
        Kit.pager(self.dimen.w, self.first, self.last, #self.items, on_prev, on_next),
    })
end

---Shows the matches from a given one on.
---@param index number  anything below 1 means the first
---@return true
function Results:showFrom(index)
    self.first = math.max(1, index)
    self:build()
    UIManager:setDirty(self, "ui")
    return true
end

---The next screen of matches; nothing happens on the last one.
---@return true
function Results:onNextPage()
    if self.last < #self.items then
        self:showFrom(self.last + 1)
    end
    return true
end

---The previous screen of matches; nothing happens on the first one.
---@return true
function Results:onPrevPage()
    if self.first == 1 then
        return true
    end
    -- Fill a screen backwards. The match that ends up at the top always gets a chapter line, so its height is kept free.
    local room = self:room() - scale(CHAPTER_HEIGHT)
    local used, index = 0, self.first
    while index > 1 do
        local starts_chapter = index == 2 or self:chapterOf(index - 1) ~= self:chapterOf(index - 2)
        local needed = self.row_height + (starts_chapter and scale(CHAPTER_HEIGHT) or 0)
        if used + needed > room then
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
function Results:onSwipe(_args, gesture)
    if gesture.direction == "west" or gesture.direction == "north" then
        return self:onNextPage()
    elseif gesture.direction == "east" or gesture.direction == "south" then
        return self:onPrevPage()
    end
    return true
end

---Closes the list and opens the book at a match. The list's place is kept, for "All matches".
---@param index number
function Results:pick(index)
    UIManager:close(self)
    self.search.comfort_first = self.first
    self.search:gotoResultsItem(index)
end

---Closes the list and stays on the open page.
---@return true
function Results:onClose()
    UIManager:close(self)
    return true
end

---Draws the window. Only here so that `Kit.safePaint` has a function to guard.
---@param bb BlitBuffer
---@param x number
---@param y number
function Results:paintTo(bb, x, y) InputContainer.paintTo(self, bb, x, y) end
Kit.safePaint(Results, "search")

---Refreshes the screen when the window opens.
function Results:onShow() UIManager:setDirty(self, "ui") end
---Refreshes the screen when the window has closed.
function Results:onCloseWidget() UIManager:setDirty(nil, "ui") end

---Opens the list with the matches of the last search.
---@param search ReaderSearch  with `findall_results` and `comfort_query` set
---@param first? number  the match at the top; without it, the first screen if the next match from here is on it, else that match on top
showResults = function(search, first)
    local window = Results:new({
        search = search,
        ui = search.ui,
        items = search.findall_results,
        first = 1,
        name = "comfort_results",
    })
    if not first then -- open at the reader's place in the book, not at page 1
        local current_page = search.ui:getCurrentPage()
        first = Kit.firstWhere(#window.items, function(index) return window:pageOf(index) >= current_page end)
        first = first > #window.items and 1 or first -- none after this page
        if window.last >= first then
            first = 1
        end
    end
    if first > 1 then
        window.first = first
        window:build()
    end
    search.result_menu = { item_table = search.findall_results } -- for KOReader code that looks here
    UIManager:show(window)
end

---Replaces KOReader's list of matches. Matches that KOReader's own search found are left to KOReader's list.
Kit.replace(ReaderSearch, "onShowFindAllResults", "search", function(original, search, not_cached)
    if not (search.comfort_query and search.findall_results and #search.findall_results > 0) then
        return original(search, not_cached)
    end
    showResults(search, search.comfort_first)
end)

-- ---- from match to match ------------------------------------------------
--
--   ╭───────────────────────────────╮
--   │  ‹   3 of 214   ›  │  ≡    ✕  │   near the bottom of the page; ✕, or a tap outside, ends the search on this page
--   ╰───────────────────────────────╯

---Replaces KOReader's jump to a match, in books that flow: goes there, marks the match, and shows the card above.
---@param index number  the match, in `search.result_menu.item_table`
Kit.replace(ReaderSearch, "gotoResultsItem", "search", function(original, search, index)
    local ui, items = search.ui, search.result_menu.item_table
    if not ui.rolling then
        return original(search, index)
    end
    local item, card = items[index], nil
    ui.link:addCurrentLocationToStack()
    ui.rolling:onGotoXPointer(item.start, item.start) -- the second one: where KOReader shows its small arrow
    ui.document:getTextFromXPointers(item.start, item["end"], true) -- true: mark this text on the page

    local function step(new_index)
        UIManager:close(card)
        search:gotoResultsItem(new_index)
    end
    local no_arrow = Kit.gap(Kit.CELL) -- in place of an arrow, so that nothing moves at the first and the last match
    local frame = Kit.card(HorizontalGroup:new({
        align = "center",
        index > 1 and Kit.iconButton("prev", _("Previous match"), function() step(index - 1) end) or no_arrow,
        Kit.box(scale(92), scale(Kit.CELL), Kit.text(T(_("%1 of %2"), index, #items), 15)),
        index < #items and Kit.iconButton("next", _("Next match"), function() step(index + 1) end) or no_arrow,
        Kit.vline(),
        Kit.iconButton("list", _("All matches"), function()
            UIManager:close(card)
            search:restorePageView()
            search:onShowFindAllResults()
        end),
        Kit.iconButton("close", _("Done"), function() card:onClose() end, { size = 21 }),
    }))
    local size = frame:getSize()
    card = Kit.Float:new({
        part = "search",
        frame = frame,
        x = math.floor((Screen:getWidth() - size.w) / 2),
        y = Screen:getHeight() - size.h - scale(38),
        on_dismiss = function() search:restorePageView() end,
    })
    UIManager:show(card)
end)

---Replaces KOReader's search for selected text: always for whole words, whatever is set in the search box.
Kit.replace(ReaderSearch, "searchText", "search", function(_original, search, text)
    search.ui.highlight:onClose()
    find(search, text, true, false)
end)

-- ---- the search box ------------------------------------------------------
--
--   ╭─────────────────────────────────────────────────╮
--   │ ( o  whale                      ✕  [ Search ] ) │   the field
--   │ [Book] Dictionary Wikipedia    [✓ Whole word] … │   where to search; how, if in the book
--   │ Recent  harpoon  ambergris                      │   only if there are any
--   ├─────────────────────────────────────────────────┤
--   │ KOReader's keyboard                             │

local BOX_MARGIN = 16
local ROW_HEIGHT = 36 -- of the choices, and of the recent searches

---The search box, on top of the keyboard.
---@class Box
---@field search ReaderSearch
---@field text? string  the words to begin with
---@field scope string  where to search: "book", "dict" or "wiki"
---@field input InputText  the text field; made once and kept when the box is rebuilt
---@field keyboard_height number  in pixels
---@field frame Widget  everything that is drawn
---@field region Geom  where the box is on the screen
local Box = InputContainer:extend({ is_always_active = true, scope = "book" })

---The text field with its magnifier, the cross that empties it, and the search button.
---@return Widget
function Box:field()
    return FrameContainer:new({
        background = Kit.WHITE,
        bordersize = scale(1.5),
        radius = scale(24),
        padding = 0,
        margin = 0,
        HorizontalGroup:new({
            align = "center",
            Kit.gap(12),
            Kit.icon("search", 20),
            Kit.gap(8),
            self.input,
            Kit.iconButton("close", _("Clear"), function() self.input:setText("") end, { size = 16, w = 34, h = 44 }),
            Kit.textButton(_("Search"), function() self:go() end, { filled = true, size = 15 }),
            Kit.gap(4),
        }),
    })
end

---The line of choices below the field: where to search at the left, how to search at the right.
---@return Widget
function Box:choices()
    ---A small button that is black while its choice is on.
    local function pill(name, label, active, callback)
        return Kit.textButton(label, callback, {
            filled = active,
            border = active and Kit.BLACK or Kit.GREY,
            bold = active,
            size = 14,
            pad = 12,
            vpad = 6,
            hint = name,
        })
    end
    ---One of the places to search.
    local function scope(id, label)
        return pill(label, label, self.scope == id, function()
            self.scope = id
            self:rebuild()
        end)
    end
    ---A setting that is on or off, with a tick while it is on.
    local function toggle(key, default, label)
        return pill(label, (Kit.get(key, default) and "✓ " or "") .. label, Kit.get(key, default), function()
            Kit.set(key, not Kit.get(key, default))
            self:rebuild()
        end)
    end
    local left = HorizontalGroup:new({
        align = "center",
        Kit.gap(BOX_MARGIN),
        scope("book", _("Book")),
        Kit.gap(6),
        scope("dict", _("Dictionary")),
        Kit.gap(6),
        scope("wiki", _("Wikipedia")),
    })
    local right = self.scope == "book"
            and HorizontalGroup:new({
                align = "center",
                toggle("whole", true, _("Whole word")),
                Kit.gap(6),
                toggle("case", false, _("Match case")),
                Kit.gap(BOX_MARGIN),
            })
        or Kit.gap(1)
    local width = self.dimen.w
    return OverlapGroup:new({
        dimen = Geom:new({ w = width, h = scale(ROW_HEIGHT) }),
        LeftContainer:new({ dimen = Geom:new({ w = width, h = scale(ROW_HEIGHT) }), left }),
        RightContainer:new({ dimen = Geom:new({ w = width, h = scale(ROW_HEIGHT) }), right }),
    })
end

---The line of recent searches, as many as fit. A tap searches again.
---@param recent string[]  newest first
---@return Widget
function Box:recentLine(recent)
    local width = self.dimen.w
    local row = HorizontalGroup:new({
        align = "center",
        Kit.gap(20),
        Kit.text(_("Recent"), 14, { color = Kit.GREY }),
        Kit.gap(6),
    })
    local room = width - scale(110) -- without the word "Recent" and the margins
    for _i, query in ipairs(recent) do
        local button = Kit.textButton(query, function()
            self.input:setText(query)
            self:go()
        end, { plain = true, bold = false, size = 15, pad = 9, vpad = 8, hint = _("Recent search") })
        local button_width = button:getSize().w
        if button_width > room then
            break
        end
        room = room - button_width
        table.insert(row, button)
    end
    return LeftContainer:new({ dimen = Geom:new({ w = width, h = scale(ROW_HEIGHT) }), row })
end

---Builds the box. Runs again after every change of a choice; the text field and its keyboard stay as they are.
function Box:init()
    local screen_width, screen_height = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new({ x = 0, y = 0, w = screen_width, h = screen_height })
    if not self.input then
        self.input = InputText:new({
            text = self.text or "",
            hint = _("Search"),
            face = Kit.ui(20),
            width = screen_width - 2 * scale(BOX_MARGIN) - scale(150), -- 150: the icon and the two buttons beside it
            parent = self,
            scroll = false,
            bordersize = 0,
            padding = 0,
            margin = 0,
            height = nil,
            enter_callback = function() self:go() end,
        })
    end
    self.keyboard_height = self.keyboard_height or self.input:getKeyboardDimen().h

    local content = VerticalGroup:new({
        align = "center",
        Kit.vgap(12),
        self:field(),
        Kit.vgap(9),
        self:choices(),
    })
    local recent = Kit.get("recent", {})
    if #recent > 0 then
        table.insert(content, Kit.vgap(5))
        table.insert(content, self:recentLine(recent))
    end
    table.insert(content, Kit.vgap(8))
    self.frame = Kit.Sheet:new({ content })
    self[1] = self.frame

    -- the box stands right on top of the keyboard
    local height = self.frame:getSize().h
    self.region = Geom:new({ x = 0, y = screen_height - self.keyboard_height - height, w = screen_width, h = height })
    self.ges_events = {
        TapOut = { GestureRange:new({ ges = "tap", range = self.dimen }) },
        SwipeOut = { GestureRange:new({ ges = "swipe", range = self.dimen }) },
    }
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
end

---Builds the box again and draws it, after a choice was changed.
function Box:rebuild()
    self:init()
    UIManager:setDirty(self, "ui", self.region)
end

---Draws the box at its place above the keyboard.
---@param bb BlitBuffer
function Box:paintTo(bb) self.frame:paintTo(bb, 0, self.region.y) end
Kit.safePaint(Box, "search")

---Refreshes the box's part of the screen when it opens.
function Box:onShow() UIManager:setDirty(self, "ui", self.region) end

---Refreshes everything from the top of the box down when it has closed: the keyboard goes with it.
function Box:onCloseWidget()
    local below_top = self.dimen.h - self.region.y
    UIManager:setDirty(nil, "ui", Geom:new({ x = 0, y = self.region.y, w = self.dimen.w, h = below_top }))
end

---Closes the box and the keyboard.
---@return true
function Box:onClose()
    self.input:onCloseKeyboard()
    UIManager:close(self)
    return true
end

---A tap on the page above the box closes it.
---@param _args any  unused
---@param gesture table  KOReader's gesture, with its `pos`
---@return true
function Box:onTapOut(_args, gesture)
    if gesture.pos.y < self.region.y then
        self:onClose()
    end
    return true
end

---A swipe down closes the box.
---@param _args any  unused
---@param gesture table  KOReader's gesture, with its `direction`
---@return true
function Box:onSwipeOut(_args, gesture)
    if gesture.direction == "south" then
        self:onClose()
    end
    return true
end

---Closes the box and searches where the reader chose. Does nothing while the field is empty.
function Box:go()
    local text = self.input:getText()
    if text:match("^%s*$") then -- nothing but spaces
        return
    end
    self:onClose()
    local ui = self.search.ui
    if self.scope == "dict" then
        remember(text)
        ui.dictionary:onLookupWord(text, true)
    elseif self.scope == "wiki" then
        remember(text)
        ui.wikipedia:onLookupWikipedia(text, true)
    else
        find(self.search, text, Kit.get("whole", true), Kit.get("case", false))
    end
end

---Replaces KOReader's search box. `text` fills the field in.
Kit.replace(ReaderSearch, "onShowFulltextSearchInput", "search", function(_original, search, text)
    local box = Box:new({ search = search, text = text, name = "comfort_search" })
    UIManager:show(box)
    box.input:onShowKeyboard()
    return true
end)

-- ---- the magnifier in KOReader's menu --------------------------------------

local originalShowMenu = ReaderMenu.onShowMenu
---Replaces KOReader's function, which opens its top menu: a tap on the magnifier opens the search box. A long press, or a tap while its
---tab is already open, shows what the tab held before (dictionary settings and so on).
---@param ... any  passed on to KOReader's function
---@return any  what KOReader's function returns
function ReaderMenu:onShowMenu(...)
    local result = originalShowMenu(self, ...)
    if Kit.on("search") and self.menu_container then
        Kit.try("search", function()
            local menu = self.menu_container[1]
            for tab_index, tab in ipairs(menu.tab_item_table) do
                if tab.icon == "appbar.search" then
                    local button = menu.bar.icon_widgets[tab_index]
                    local open_tab = button.callback
                    button.hold_callback = open_tab
                    button.callback = function()
                        if menu.cur_tab == tab_index then
                            return open_tab()
                        end
                        self:onCloseReaderMenu()
                        self.ui.search:onShowFulltextSearchInput()
                    end
                end
            end
        end)
    end
    return result
end
