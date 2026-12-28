-- Search: the magnifier opens the box straight away. Whole words by default. Results are a list you can read.
local K = require("comfort_kit")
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
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local S = K.S

K.needs(
    "search",
    ReaderSearch,
    "ReaderSearch",
    "onShowFulltextSearchInput",
    "onShowFindAllResults",
    "gotoResultsItem",
    "searchText",
    "restorePageView"
)

-- ---- finding -----------------------------------------------------------
-- KOReader reports the letters glued to each hit, so "whole word" = no letters glued on.
-- (Its regular expressions can't do this: \ball\b also matches "small".)
local function letterEnd(s) return s and s:find("[%w\195-\225][\128-\191]*$") and not s:find("\194[\128-\191]$") end
local function letterStart(s) return s and s:find("^[%w\195-\225]") end
local function isWhole(i)
    return (i.matched_word_prefix or "") == ""
        and (i.matched_word_suffix or "") == ""
        and not letterEnd(i.prev_text)
        and not letterStart(i.next_text)
end

local function remember(q)
    local r = { q }
    for _i, o in ipairs(K.get("recent", {})) do
        if o ~= q and #r < 5 then
            r[#r + 1] = o
        end
    end
    K.set("recent", r)
end

local showResults
local function find(search, text, whole, case)
    text = Utf8Proc.normalize_NFC(text):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then
        return
    end
    remember(text)
    local ui = search.ui
    ui.doc_settings:saveSetting("fulltext_search_last_search_text", text)
    search.last_search_text = text
    search.start_page = ui.paging and search.view.state.page or ui.document:getXPointer()
    search.case_insensitive, search.current_search_type = not case, search.default_search_type
    Trapper:wrap(function()
        local info = InfoMessage:new({ text = _("Searching…") })
        UIManager:show(info)
        UIManager:forceRePaint()
        local done, res = Trapper:dismissableRunInSubprocess(function()
            local flags = search.default_search_type and search.default_search_type.flags -- none before 2026.07
            if flags and whole and ui.rolling and search.whole_words_flags then
                flags = flags + search.whole_words_flags
            end -- KOReader's own, once it has it
            local all = ui.document:findAllText(text, not case, 12, whole and 20000 or 5000, false, flags) or {}
            if not whole then
                return all
            end
            local out = {}
            if ui.paging then -- PDFs report the full word around a hit
                if text:find("%s") then
                    return all
                end
                local function bare(s) return Utf8Proc.lowercase(s):gsub("^%p+", ""):gsub("%p+$", "") end
                for _i, i in ipairs(all) do
                    if
                        bare((i.matched_word_prefix or "") .. i.matched_text .. (i.matched_word_suffix or ""))
                        == bare(text)
                    then
                        out[#out + 1] = i
                    end
                end
                return out
            end
            for _i, i in ipairs(all) do
                if isWhole(i) then
                    out[#out + 1] = i
                end
            end
            return out
        end, info)
        if not done then
            return
        end
        UIManager:close(info)
        if not res then -- the search itself broke: hand over to KOReader's box, words filled in
            K.fail("search", "the search failed")
            return search:onShowFulltextSearchInput(text)
        end
        search.findall_results = res
        search.last_search_hash = "comfort" .. text .. tostring(whole) .. tostring(case)
        search.comfort_query = { text = text, whole = whole, case = case }
        if #res == 0 then
            UIManager:show(InfoMessage:new({
                text = whole and T(_("“%1” isn't in this book as a whole word."), text)
                    or T(_("“%1” isn't in this book."), text),
            }))
        else
            showResults(search)
        end
    end)
end

-- ---- results list ------------------------------------------------------
local Results = InputContainer:extend({ covers_fullscreen = true, first = 1 })
function Results:pageOf(i)
    local it = self.items[i]
    if not it.pageno then
        it.pageno = self.ui.rolling and self.ui.document:getPageFromXPointer(it.start) or it.start
    end
    return it.pageno
end
function Results:chapterOf(i)
    local it = self.items[i]
    if not it.chapter then
        it.chapter = self.ui.toc:getTocTitleByPage(it.start) or ""
    end
    return it.chapter
end
function Results:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.face = K.book(self.ui, 18)
    local lh = TextBoxWidget:new({ text = "X", face = self.face, width = 500, line_height = 0.25 })
    self.line = lh:getLineHeight()
    lh:free()
    self.item_item = 2 * self.line + S(20)
    self.ges_events = { Swipe = { GestureRange:new({ ges = "swipe", range = self.dimen }) } }
    if Device:hasKeys() then
        local g = Device.input.group
        self.key_events = { Close = { { g.Back } }, NextPage = { { g.PgFwd } }, PrevPage = { { g.PgBack } } }
    end
    self:build()
end
function Results:snippet(it, w)
    local P = TextBoxWidget
    local function sp(s) return s or "" end
    local pad = self.ui.paging and " " or ""
    local t = P.PTF_HEADER
        .. "…"
        .. sp(it.prev_text):gsub("^%s+", ""):gsub("%s+", " ")
        .. pad
        .. sp(it.matched_word_prefix)
        .. P.PTF_BOLD_START
        .. it.matched_text
        .. P.PTF_BOLD_END
        .. sp(it.matched_word_suffix)
        .. pad
        .. sp(it.next_text):gsub("%s+", " ")
        .. "…"
    return TextBoxWidget:new({
        text = t,
        face = self.face,
        width = w,
        line_height = 0.25,
        height = 2 * self.line,
        height_adjust = true,
        height_overflow_show_ellipsis = true,
    })
end
function Results:snippetHeight(it, w)
    it.widget = self:snippet(it, w)
    return it.widget:getSize().h
end
local HEAD, CHAP = 60, 34
function Results:room() return self.dimen.h - S(HEAD) - S(K.FOOT) end
function Results:build()
    if self[1] then
        self[1]:free()
    end
    local W, side = self.dimen.w, S(24)
    local q = self.search.comfort_query
    local body, used, i = VerticalGroup:new({ align = "left" }), 0, self.first
    while self.items[i] do
        local chap = self:chapterOf(i)
        local new = i == self.first or chap ~= self:chapterOf(i - 1)
        local need = self.item_item + (new and S(CHAP) or 0)
        if used + need > self:room() then
            break
        end
        if new then
            table.insert(
                body,
                LeftContainer:new({
                    dimen = Geom:new({ w = W, h = S(CHAP) }),
                    HorizontalGroup:new({
                        K.gap(24),
                        K.text(
                            chap ~= "" and chap
                                or (
                                    #(self.ui.toc.toc or {}) > 0 and _("Before the first chapter")
                                    or _("In this document")
                                ),
                            14,
                            { bold = true, max_width = W - 2 * side }
                        ),
                    }),
                })
            )
        end
        local index, it = i, self.items[i]
        local page = self:pageOf(i)
        local ref = self.ui.annotation:getPageRef(it.start, page) or page
        table.insert(
            body,
            K.Tap:new({
                hint = _("Match"),
                callback = function() self:pick(index) end,
                VerticalGroup:new({
                    align = "left",
                    K.box(
                        W,
                        self.item_item - S(1),
                        HorizontalGroup:new({
                            align = "top",
                            require("ui/widget/container/topcontainer"):new({
                                dimen = Geom:new({ w = W - 2 * side - S(60), h = 2 * self.line }),
                                LeftContainer:new({
                                    dimen = Geom:new({
                                        w = W - 2 * side - S(60),
                                        h = self:snippetHeight(it, W - 2 * side - S(60)),
                                    }),
                                    it.widget,
                                }),
                            }),
                            RightContainer:new({
                                dimen = Geom:new({ w = S(60), h = self.line }),
                                K.text(tostring(ref), 15, { color = K.GREY }),
                            }),
                        })
                    ),
                    HorizontalGroup:new({ K.gap(24), K.hline(W - 2 * side) }),
                }),
            })
        )
        used, i = used + need, i + 1
    end
    self.last = i - 1
    local count = T(#self.items == 1 and _("%1 match") or _("%1 matches"), #self.items)
    local head = K.line(
        W,
        HEAD,
        HorizontalGroup:new({
            align = "center",
            K.gap(24),
            K.text("“" .. q.text .. "”", 20, { bold = true, max_width = math.floor(W * 0.5) }),
            K.gap(10),
            K.text(count .. (q.whole and "" or _(", parts of words too")), 15, { color = K.GREY }),
        }),
        HorizontalGroup:new({
            K.iconButton("search", _("New search"), function()
                self:onClose()
                self.search:onShowFulltextSearchInput(q.text)
            end, { size = 22 }),
            K.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }),
            K.gap(10),
        })
    )
    local on_prev, on_next = function() self:onPrevPage() end, function() self:onNextPage() end
    self[1] = K.fullPage(self.dimen, {
        head,
        body,
        require("ui/widget/verticalspan"):new({ width = self:room() - used }),
        K.pager(W, self.first, self.last, #self.items, on_prev, on_next),
    })
end
function Results:show_from(i)
    self.first = math.max(1, i)
    self:build()
    UIManager:setDirty(self, "ui")
    return true
end
function Results:onNextPage()
    if self.last < #self.items then
        self:show_from(self.last + 1)
    end
    return true
end
function Results:onPrevPage()
    if self.first == 1 then
        return true
    end
    local used, i = 0, self.first
    while i > 1 do -- fill a screen backwards; every row may need a chapter line at the top
        local need = self.item_item + ((i == 2 or self:chapterOf(i - 1) ~= self:chapterOf(i - 2)) and S(CHAP) or 0)
        if used + need > self:room() - S(CHAP) then
            break
        end
        used, i = used + need, i - 1
    end
    return self:show_from(i)
end
function Results:onSwipe(_, ges)
    if ges.direction == "west" or ges.direction == "north" then
        return self:onNextPage()
    elseif ges.direction == "east" or ges.direction == "south" then
        return self:onPrevPage()
    end
    return true
end
function Results:pick(i)
    UIManager:close(self)
    self.search.comfort_first = self.first
    self.search:gotoResultsItem(i)
end
function Results:onClose()
    UIManager:close(self)
    return true
end
function Results:paintTo(bb, x, y) InputContainer.paintTo(self, bb, x, y) end
K.safePaint(Results, "search")
function Results:onShow() UIManager:setDirty(self, "ui") end
function Results:onCloseWidget() UIManager:setDirty(nil, "ui") end

showResults = function(search, first)
    local w = Results:new({
        search = search,
        ui = search.ui,
        items = search.findall_results,
        first = 1,
        name = "comfort_results",
    })
    if not first then -- open at your place in the book, not at page 1
        local here = search.ui:getCurrentPage()
        first = K.firstWhere(#w.items, function(n) return w:pageOf(n) >= here end)
        first = first > #w.items and 1 or first
        if w.last >= first then
            first = 1
        end
    end
    if first > 1 then
        w.first = first
        w:build()
    end
    search.result_menu = { item_table = search.findall_results } -- for KOReader code that looks here
    UIManager:show(w)
end

K.replace(ReaderSearch, "onShowFindAllResults", "search", function(orig, search, not_cached)
    if not (search.comfort_query and search.findall_results and #search.findall_results > 0) then
        return orig(search, not_cached)
    end
    showResults(search, search.comfort_first)
end)

K.replace(ReaderSearch, "gotoResultsItem", "search", function(orig, search, index)
    local ui, items = search.ui, search.result_menu.item_table
    if not ui.rolling then
        return orig(search, index)
    end
    local item, card = items[index], nil
    ui.link:addCurrentLocationToStack()
    ui.rolling:onGotoXPointer(item.start, item.start)
    ui.document:getTextFromXPointers(item.start, item["end"], true)
    local function step(i)
        UIManager:close(card)
        search:gotoResultsItem(i)
    end
    local off = K.gap(K.CELL)
    local frame = K.card(HorizontalGroup:new({
        align = "center",
        index > 1 and K.iconButton("prev", _("Previous match"), function() step(index - 1) end) or off,
        K.box(S(92), S(K.CELL), K.text(T(_("%1 of %2"), index, #items), 15)),
        index < #items and K.iconButton("next", _("Next match"), function() step(index + 1) end) or off,
        K.vline(),
        K.iconButton("list", _("All matches"), function()
            UIManager:close(card)
            search:restorePageView()
            search:onShowFindAllResults()
        end),
        K.iconButton("close", _("Done"), function() card:onClose() end, { size = 21 }),
    }))
    local s = frame:getSize()
    card = K.Float:new({
        part = "search",
        frame = frame,
        x = math.floor((Screen:getWidth() - s.w) / 2),
        y = Screen:getHeight() - s.h - S(38),
        on_dismiss = function() search:restorePageView() end,
    })
    UIManager:show(card)
end)

-- from the highlight bar
K.replace(ReaderSearch, "searchText", "search", function(_orig, search, text)
    search.ui.highlight:onClose()
    find(search, text, true, false)
end)

-- ---- the box -----------------------------------------------------------
local Box = InputContainer:extend({ is_always_active = true, scope = "book" })
function Box:init()
    local W, H, side = Screen:getWidth(), Screen:getHeight(), S(16)
    self.dimen = Geom:new({ x = 0, y = 0, w = W, h = H })
    local text = self.input and self.input:getText() or self.text or ""
    if not self.input then
        self.input = InputText:new({
            text = text,
            hint = _("Search"),
            face = K.ui(20),
            width = W - 2 * side - S(150),
            parent = self,
            scroll = false,
            bordersize = 0,
            padding = 0,
            margin = 0,
            height = nil,
            enter_callback = function() self:go() end,
        })
    end
    self.kb = self.kb or self.input:getKeyboardDimen().h
    local field = FrameContainer:new({
        background = K.WHITE,
        bordersize = S(1.5),
        radius = S(24),
        padding = 0,
        margin = 0,
        HorizontalGroup:new({
            align = "center",
            K.gap(12),
            K.icon("search", 20),
            K.gap(8),
            self.input,
            K.iconButton("close", _("Clear"), function() self.input:setText("") end, { size = 16, w = 34, h = 44 }),
            K.textButton(_("Search"), function() self:go() end, { filled = true, size = 15 }),
            K.gap(4),
        }),
    })
    local function pill(name, label, on, cb)
        return K.textButton(
            label,
            cb,
            { filled = on, border = on and K.BLACK or K.GREY, bold = on, size = 14, pad = 12, vpad = 6, hint = name }
        )
    end
    local function scope(id, label)
        return pill(label, label, self.scope == id, function()
            self.scope = id
            self:rebuild()
        end)
    end
    local function toggle(key, default, label)
        return pill(label, (K.get(key, default) and "✓ " or "") .. label, K.get(key, default), function()
            K.set(key, not K.get(key, default))
            self:rebuild()
        end)
    end
    local left = HorizontalGroup:new({
        align = "center",
        K.gap(16),
        scope("book", _("Book")),
        K.gap(6),
        scope("dict", _("Dictionary")),
        K.gap(6),
        scope("wiki", _("Wikipedia")),
    })
    local right = self.scope == "book"
            and HorizontalGroup:new({
                align = "center",
                toggle("whole", true, _("Whole word")),
                K.gap(6),
                toggle("case", false, _("Match case")),
                K.gap(16),
            })
        or K.gap(1)
    local content = VerticalGroup:new({
        align = "center",
        K.vgap(12),
        field,
        K.vgap(9),
        OverlapGroup:new({
            dimen = Geom:new({ w = W, h = S(36) }),
            LeftContainer:new({ dimen = Geom:new({ w = W, h = S(36) }), left }),
            RightContainer:new({ dimen = Geom:new({ w = W, h = S(36) }), right }),
        }),
    })
    local recent = K.get("recent", {})
    if #recent > 0 then
        local row, room =
            HorizontalGroup:new({ align = "center", K.gap(20), K.text(_("Recent"), 14, { color = K.GREY }), K.gap(6) }),
            W - S(110)
        for _i, q in ipairs(recent) do
            local b = K.textButton(q, function()
                self.input:setText(q)
                self:go()
            end, { plain = true, bold = false, size = 15, pad = 9, vpad = 8, hint = _("Recent search") })
            local w = b:getSize().w
            if w > room then
                break
            end
            room = room - w
            table.insert(row, b)
        end
        table.insert(content, K.vgap(5))
        table.insert(content, LeftContainer:new({ dimen = Geom:new({ w = W, h = S(36) }), row }))
    end
    table.insert(content, K.vgap(8))
    self.frame = K.Sheet:new({ content })
    self[1] = self.frame
    local h = self.frame:getSize().h
    self.region = Geom:new({ x = 0, y = H - self.kb - h, w = W, h = h })
    self.ges_events = {
        TapOut = { GestureRange:new({ ges = "tap", range = self.dimen }) },
        SwipeOut = { GestureRange:new({ ges = "swipe", range = self.dimen }) },
    }
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
end
function Box:rebuild()
    self:init()
    UIManager:setDirty(self, "ui", self.region)
end
function Box:paintTo(bb) self.frame:paintTo(bb, 0, self.region.y) end
K.safePaint(Box, "search")
function Box:onShow() UIManager:setDirty(self, "ui", self.region) end
function Box:onCloseWidget()
    UIManager:setDirty(
        nil,
        "ui",
        Geom:new({ x = 0, y = self.region.y, w = self.dimen.w, h = self.dimen.h - self.region.y })
    )
end
function Box:onClose()
    self.input:onCloseKeyboard()
    UIManager:close(self)
    return true
end
function Box:onTapOut(_, ges)
    if ges.pos.y < self.region.y then
        self:onClose()
    end
    return true
end
function Box:onSwipeOut(_, ges)
    if ges.direction == "south" then
        self:onClose()
    end
    return true
end
function Box:go()
    local text = self.input:getText()
    if text:match("^%s*$") then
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
        find(self.search, text, K.get("whole", true), K.get("case", false))
    end
end

K.replace(ReaderSearch, "onShowFulltextSearchInput", "search", function(_orig, search, text)
    local box = Box:new({ search = search, text = text, name = "comfort_search" })
    UIManager:show(box)
    box.input:onShowKeyboard()
    return true
end)

-- Magnifier tab: tap = search box. Hold = the old list (dictionary settings and so on).
local orig_menu = ReaderMenu.onShowMenu
function ReaderMenu:onShowMenu(...)
    local r = orig_menu(self, ...)
    if K.on("search") and self.menu_container then
        K.try("search", function()
            local menu = self.menu_container[1]
            for k, tab in ipairs(menu.tab_item_table) do
                if tab.icon == "appbar.search" then
                    local button = menu.bar.icon_widgets[k]
                    local open_list = button.callback
                    button.hold_callback = open_list
                    button.callback = function()
                        if menu.cur_tab == k then
                            return open_list()
                        end
                        self:onCloseReaderMenu()
                        self.ui.search:onShowFulltextSearchInput()
                    end
                end
            end
        end)
    end
    return r
end
