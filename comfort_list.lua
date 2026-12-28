-- List: every highlight, note and bookmark in the book, filtered by colour, kind and words.
-- Colours: tap several to see them together; none = all. KOReader's own list is one tap away (More).
local K = require("comfort_kit")
local Bar = require("comfort_bar")
local Palette = require("comfort_palette")
local Device = require("device")
local Event = require("ui/event")
local Blitbuffer = require("ffi/blitbuffer")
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
local S = K.S

K.needs(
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

local KINDS = {
    { "all", _("All"), _("Highlights, notes and bookmarks together.") },
    { "highlight", _("Highlights"), _("Only highlights without a note.") },
    { "note", _("Notes"), _("Only highlights with a note.") },
    { "bookmark", _("Bookmarks"), _("Only bookmarked pages.") },
}
local HEAD, KIND, DOTS, CHAP, NOTE = 60, 44, 54, 34, 25
local SIDE, PAGE = 24, 52

local function colorOf(ui, a) -- "none" = a bookmark from before Comfort
    if a.drawer then
        return a.color or ui.view.highlight.saved_color or "yellow"
    end
    return a.comfort_color or "none"
end
local function flat(s) return (s or ""):gsub("%s+", " "):gsub("^ ", "") end
local function lower(s) return Utf8Proc.lowercase(Utf8Proc.normalize_NFC(s or "")) end

-- A bookmark has no words of its own, so show how its page begins.
local function words(ui, a)
    if a.drawer then
        return flat(a.text)
    end
    local ok, s = pcall(function()
        local d = ui.document
        local page = d:getPageFromXPointer(a.page)
        local from, to = d:getPageXPointer(page), page < d:getPageCount() and d:getPageXPointer(page + 1)
        return to and d:getTextFromXPointers(from, to)
    end)
    s = ok and s and flat(s) or ""
    if #s > 240 then
        s = s:sub(1, 240):gsub("[^ ]*$", "")
    end
    return s ~= "" and s or _("Bookmarked page")
end

-- colour strip for a highlight, small flag for a bookmark
local Edge = Widget:extend({})
function Edge:getSize() return Geom:new({ w = S(16), h = self.h }) end
function Edge:paintTo(bb, x, y)
    local function rect(rx, ry, w, h, c)
        if Blitbuffer.isColor8(c) then
            bb:paintRect(rx, ry, w, h, c)
        else
            bb:paintRectRGB32(rx, ry, w, h, c)
        end
    end
    local c = self.color ~= "none" and self.hl:getHighlightColor(self.color) or K.BLACK
    if not self.flag then
        return rect(x, y + S(3), S(4), self.h - S(6), c)
    end
    local w, h, top = S(11), S(18), y + S(4)
    for i = 0, w - 1 do
        local cut = math.floor((w / 2 - math.abs(i + 0.5 - w / 2)) * 0.75)
        rect(x + i, top, 1, h - cut, K.BLACK)
        if i > 0 and i < w - 1 then
            rect(x + i, top + S(1), 1, h - cut - 2 * S(1), c)
        end
    end
end

local List = InputContainer:extend({ name = "comfort_list", covers_fullscreen = true, first = 1 })
function List:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.face = K.book(self.ui, 18)
    local one = TextBoxWidget:new({ text = "X", face = self.face, width = 500, line_height = 0.25 })
    self.line = one:getLineHeight()
    one:free()
    self.ges_events = { Swipe = { GestureRange:new({ ges = "swipe", range = self.dimen }) } }
    if Device:hasKeys() then
        local g = Device.input.group
        self.key_events = { Close = { { g.Back } }, NextPage = { { g.PgFwd } }, PrevPage = { { g.PgBack } } }
    end
    self:index()
    self:filter()
end
-- One entry per annotation, made once when the list opens. Filtering then only compares ready values:
-- no page lookups, no text from the book, no lower-casing. See "The list" in docs/DEVELOPMENT.md.
function List:index()
    self.entries, self.slots_used = {}, {}
    for i, a in ipairs(self.ui.annotation.annotations) do
        local slot = colorOf(self.ui, a)
        self.entries[i] = { a = a, kind = K.kind(a), slot = slot }
        self.slots_used[slot] = true
    end
end
function List:textOf(entry)
    entry.text = entry.text or words(self.ui, entry.a)
    return entry.text
end
function List:pageOf(i)
    local entry = self.items[i]
    entry.page = entry.page or self.bm:getBookmarkPageNumber(entry.a)
    return entry.page
end
-- f = { kind = "all"|"highlight"|"note"|"bookmark", colors = { [slot] = true }, text }
-- Each row of filters counts what it would show with the *other* filters applied.
function List:filter()
    local f, query = self.f, self.f.text and lower(self.f.text)
    local any_color = next(f.colors) == nil
    local kinds, counts, items = { all = 0, highlight = 0, note = 0, bookmark = 0 }, {}, {}
    for _i, entry in ipairs(self.entries) do
        local color_ok = any_color or f.colors[entry.slot]
        local kind_ok = f.kind == "all" or f.kind == entry.kind
        if (color_ok or kind_ok) and query then
            entry.haystack = entry.haystack
                or lower(self:textOf(entry) .. "\n" .. (entry.a.note or "") .. "\n" .. (entry.a.chapter or ""))
            if not entry.haystack:find(query, 1, true) then
                color_ok, kind_ok = false, false
            end
        end
        if color_ok then
            kinds.all, kinds[entry.kind] = kinds.all + 1, kinds[entry.kind] + 1
        end
        if kind_ok then
            counts[entry.slot] = (counts[entry.slot] or 0) + 1
        end
        if color_ok and kind_ok then
            items[#items + 1] = entry
        end
    end
    self.items, self.kinds, self.counts = items, kinds, counts
end
-- First item at or after the open page. Annotations are kept in reading order, so halve the range.
function List:here()
    local now = self.ui:getCurrentPage()
    local i = K.firstWhere(#self.items, function(n) return self:pageOf(n) >= now end)
    return self.items[i] and i or 1
end
function List:refilter()
    self:filter()
    self:from(1)
end
function List:rowHeight(i) -- one or two lines of text, plus the note
    local entry = self.items[i]
    if not entry.lines then
        local s = self:textOf(entry)
        entry.lines = 2
        if #s < 200 then
            local one = K.text(s, 18, { face = self.face })
            if one:getWidth() < self.dimen.w - S(2 * SIDE + 16 + PAGE) - S(2) then
                entry.lines = 1
            end
            one:free()
        end
    end
    return entry.lines * self.line + S(18) + (entry.a.note and S(NOTE) or 0)
end
function List:newChapter(i) return i == 1 or (self.items[i].a.chapter or "") ~= (self.items[i - 1].a.chapter or "") end
function List:room() return self.dimen.h - self.head_h - S(KIND) - S(DOTS) - S(K.FOOT) end
function List:title()
    local names = {}
    for _i, p in ipairs(Palette.list) do
        if self.f.colors[p.slot] then
            names[#names + 1] = Palette.name(self.ui.highlight, p.slot)
        end
    end
    return #names > 0 and table.concat(names, ", ") or nil
end

function List:row(i)
    local entry, W = self.items[i], self.dimen.w
    local a = entry.a
    local h, w = self:rowHeight(i) - S(1), W - S(2 * SIDE + 16 + PAGE)
    local text = VerticalGroup:new({
        align = "left",
        TextBoxWidget:new({
            text = self:textOf(entry),
            face = self.face,
            width = w,
            line_height = 0.25,
            height = 2 * self.line,
            height_adjust = true,
            height_overflow_show_ellipsis = true,
            fgcolor = a.drawer and K.BLACK or K.GREY,
        }),
    })
    if a.note then
        table.insert(
            text,
            LeftContainer:new({
                dimen = Geom:new({ w = w, h = S(NOTE) }),
                K.text(flat(a.note), 15, { bold = true, max_width = w }),
            })
        )
    end
    local here = self:pageOf(i) == self.ui:getCurrentPage()
    return K.Tap:new({
        callback = function() self:go(a) end,
        hold_callback = function() self:edit(a) end,
        VerticalGroup:new({
            align = "left",
            K.box(
                W,
                h,
                HorizontalGroup:new({
                    align = "top",
                    Edge:new({ hl = self.ui.highlight, color = entry.slot, flag = not a.drawer, h = text:getSize().h }),
                    TopContainer:new({ dimen = Geom:new({ w = w, h = text:getSize().h }), text }),
                    RightContainer:new({
                        dimen = Geom:new({ w = S(PAGE), h = self.line }),
                        K.text(
                            self.bm:getBookmarkPageString(a.page),
                            15,
                            { bold = here, color = here and K.BLACK or K.GREY }
                        ),
                    }),
                })
            ),
            HorizontalGroup:new({ K.gap(SIDE), K.hline(W - 2 * S(SIDE)) }),
        }),
    })
end

function List:build()
    if self[1] then
        self[1]:free()
    end
    local W, f = self.dimen.w, self.f
    local function line(h, left, right) return K.line(W, h, left, right) end
    local tools = HorizontalGroup:new({ align = "center" })
    local stock = K.iconButton("more", _("KOReader's own list"), function() self:stock() end, { size = 22 })
    local head = Bar.icons(self.ui, "list", function(going)
        self:onClose()
        self.bm.comfort_filter = going and f or nil -- kept for the way back
    end)
    local icons = head
    if icons then
        if not f.text then
            local opt = { bold = false, size = 14, pad = 12, vpad = 6, hint = _("Find words in this list") }
            table.insert(tools, K.textButton(_("Find"), function() self:ask() end, opt))
        end
        table.insert(tools, stock)
        table.insert(tools, K.gap(10))
    end
    head = head
        or line(
            HEAD,
            HorizontalGroup:new({
                K.gap(SIDE),
                K.text(
                    self:title() or _("Highlights and bookmarks"),
                    20,
                    { bold = true, max_width = W - S(SIDE + 3 * K.CELL + 24) }
                ),
            }),
            HorizontalGroup:new({
                K.iconButton("search", _("Find words in this list"), function() self:ask() end, { size = 22 }),
                stock,
                K.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }),
                K.gap(10),
            })
        )

    self.head_h = head:getSize().h

    local kinds = HorizontalGroup:new({ align = "center", K.gap(SIDE - 10) })
    for _i, k in ipairs(KINDS) do
        local on = f.kind == k[1]
        table.insert(
            kinds,
            K.textButton(k[2] .. " " .. self.kinds[k[1]], function()
                f.kind = k[1]
                self:refilter()
            end, {
                filled = on,
                plain = not on,
                bold = on,
                size = 14,
                pad = 10,
                vpad = 6,
                hint = k[2],
                help = k[3],
            })
        )
    end
    if f.text then
        local left = W - kinds:getSize().w - tools:getSize().w - S(6 + 20 + 14)
        kinds:resetLayout()
        table.insert(kinds, K.gap(6))
        table.insert(
            kinds,
            K.textButton("×  “" .. f.text .. "”", function()
                f.text = nil
                self:refilter()
            end, {
                bold = false,
                size = 14,
                pad = 10,
                vpad = 6,
                max_width = left,
                hint = _("Clear the words"),
            })
        )
    end

    local slots, seen = {}, {}
    for _i, c in ipairs(K.colors) do
        slots[#slots + 1], seen[c] = c, true
    end
    for c in ffiUtil.orderedPairs(self.slots_used) do -- colours that are not on the bars, only if this book has them
        if not seen[c] then
            slots[#slots + 1] = c
        end
    end
    local cell = math.max(S(K.CELL), math.min(S(92), math.floor((W - 2 * S(SIDE - 10)) / #slots)))
    local dots = HorizontalGroup:new({ align = "center", K.gap(SIDE - 10) })
    for _i, c in ipairs(slots) do
        local n = self.counts[c]
        table.insert(
            dots,
            K.dot(
                self.ui.highlight,
                c,
                f.colors[c],
                function()
                    f.colors[c] = not f.colors[c] or nil
                    self:refilter()
                end,
                _("Shows only this colour. Tap several to see them together."),
                cell > S(K.CELL + 12) and { w = cell - S(K.CELL), text = n and tostring(n) or "" }
            )
        )
    end

    local body, used, i = VerticalGroup:new({ align = "left" }), 0, self.first
    while self.items[i] do
        local new = i == self.first or self:newChapter(i)
        local need = self:rowHeight(i) + (new and S(CHAP) or 0)
        if used + need > self:room() then
            break
        end
        if new then
            local chap = self.items[i].a.chapter
            table.insert(
                body,
                line(
                    CHAP,
                    HorizontalGroup:new({
                        K.gap(SIDE),
                        K.text(
                            chap and chap ~= "" and chap
                                or #(self.ui.toc.toc or {}) > 0 and _("Before the first chapter")
                                or _("In this document"),
                            14,
                            { bold = true, max_width = W - 2 * S(SIDE) }
                        ),
                    })
                )
            )
        end
        table.insert(body, self:row(i))
        used, i = used + need, i + 1
    end
    self.last = i - 1
    if #self.items == 0 then
        local empty = #self.ui.annotation.annotations == 0 and _("Nothing marked in this book yet.")
            or _("Nothing here matches.")
        used = S(120)
        table.insert(body, K.box(W, used, K.text(empty, 16, { color = K.GREY })))
    end
    local on_prev, on_next = function() self:onPrevPage() end, function() self:onNextPage() end
    self[1] = K.fullPage(self.dimen, {
        head,
        line(KIND, kinds, tools),
        line(DOTS, dots),
        body,
        VerticalSpan:new({ width = self:room() - used }),
        K.pager(W, self.first, self.last, #self.items, on_prev, on_next, icons and self:title()),
    })
end
function List:from(i)
    self.first = math.max(1, i)
    self:build()
    UIManager:setDirty(self, "ui")
    return true
end
function List:onNextPage()
    if self.last < #self.items then
        self:from(self.last + 1)
    end
    return true
end
function List:onPrevPage()
    local used, i = S(CHAP), self.first
    while i > 1 do -- fill a screen backwards; the top row always carries its chapter
        local need = self:rowHeight(i - 1) + ((i < self.first and self:newChapter(i)) and S(CHAP) or 0)
        if used + need > self:room() then
            break
        end
        used, i = used + need, i - 1
    end
    return self:from(i)
end
function List:onSwipe(_, ges)
    if ges.direction == "west" or ges.direction == "north" then
        return self:onNextPage()
    end
    if ges.direction == "east" or ges.direction == "south" then
        return self:onPrevPage()
    end
    return true
end
function List:onClose()
    self.bm.comfort_filter = nil
    UIManager:close(self)
    return true
end
function List:paintTo(bb, x, y) InputContainer.paintTo(self, bb, x, y) end
K.safePaint(List, "list")
function List:onShow() UIManager:setDirty(self, "ui") end
function List:onCloseWidget() UIManager:setDirty(nil, "ui") end

function List:go(a) -- the filter is kept, so the list reopens as you left it
    self.bm.comfort_filter = self.f
    UIManager:close(self)
    self.ui.link:addCurrentLocationToStack()
    self.bm:gotoBookmark(a.page, a.pos0)
end
function List:indexOf(a)
    for i, b in ipairs(self.ui.annotation.annotations) do
        if a == b then
            return i
        end
    end
end
function List:changed()
    self:index()
    self:filter()
    self:from(math.min(self.first, math.max(1, #self.items)))
end

-- hold a row: colours, note, delete
function List:edit(a)
    local card
    local row = HorizontalGroup:new({ align = "center" })
    local function act(f)
        return function()
            UIManager:close(card)
            local i = self:indexOf(a)
            if i then
                f(i)
            end
        end
    end
    for _i, c in ipairs(K.colors) do
        table.insert(
            row,
            K.dot(
                self.ui.highlight,
                c,
                colorOf(self.ui, a) == c,
                act(function(i)
                    if a.drawer then
                        K.setColor(self.ui.highlight, i, c)
                    else
                        a.comfort_color = c
                        self.ui:handleEvent(Event:new("AnnotationsModified", { a }))
                    end
                    self:changed()
                end),
                _("Changes the colour to this one.")
            )
        )
    end
    table.insert(row, K.vline())
    if a.drawer then
        table.insert(
            row,
            K.iconButton(
                "note",
                a.note and _("Edit note") or _("Add note"),
                act(function(i)
                    self.bm:setBookmarkNote(i, nil, nil, function() self:changed() end)
                end)
            )
        )
    end
    table.insert(
        row,
        K.iconButton(
            "trash",
            _("Delete"),
            act(function()
                UIManager:show(require("ui/widget/confirmbox"):new({
                    ok_text = _("Delete"),
                    text = not a.drawer and _("Delete this bookmark?") or a.note and _(
                        "Delete this highlight and its note?"
                    ) or _("Delete this highlight?"),
                    ok_callback = function()
                        local i = self:indexOf(a)
                        if not i then
                            return
                        end
                        if a.drawer then
                            self.ui.highlight:deleteHighlight(i)
                        else
                            self.bm:removeItemByIndex(i)
                            self.bm:setDogearVisibility(self.bm:getCurrentPageNumber())
                        end
                        self:changed()
                    end,
                }))
            end)
        )
    )
    local frame = K.card(row)
    local s = frame:getSize()
    card = K.Float:new({
        part = "list",
        frame = frame,
        x = math.floor((self.dimen.w - s.w) / 2),
        y = self.dimen.h - s.h - S(K.FOOT + 8),
    })
    UIManager:show(card)
end

function List:ask()
    K.ask(_("Find in highlights, notes and chapters"), self.f.text, _("Find"), function(text)
        self.f.text = text ~= "" and text or nil
        self:refilter()
    end)
end

-- KOReader's own list, for sorting, export and selecting several. It reopens itself after some actions, so
-- let it: for the rest of the tap that closed it, onShowBookmark still means KOReader's.
local orig_show
function List:stock()
    self:onClose()
    self.bm.comfort_stock = true
    self.bm:onShowBookmark()
    if not self.bm.bookmark_menu then
        self.bm.comfort_stock = nil
    end -- newer KOReader: a separate browser that never comes back here
end
orig_show = ReaderBookmark.onShowBookmark
function ReaderBookmark:onShowBookmark(...)
    if
        K.on("list")
        and not (
            self.comfort_stock
            or self.match_table
            or self.show_edited_only
            or self.show_drawer_only
            or self.show_color_only
        )
    then
        local ok = K.try("list", function()
            local f = self.comfort_filter or { kind = "all", colors = {} }
            local list = List:new({ ui = self.ui, bm = self, f = f })
            local at = list:here()
            list.first = 1
            list:build()
            if at > list.last then
                list.first = at
                list:build()
            end
            UIManager:show(list)
        end)
        if ok then
            return true
        end
    end
    local res = orig_show(self, ...)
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
    return res
end
