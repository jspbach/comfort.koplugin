-- The dictionary: one sheet for every dictionary that knows the word.
--
-- "All" shows them under each other, to compare; a tab shows one. A word held in a definition is looked up too: it opens in the same
-- sheet, with a way back. KOReader still does the looking up; this file only shows the answers.
local Kit = require("src/shared/comfort_kit")
local Typeset = require("src/modules/dictionary/comfort_typeset")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local scale = Kit.scale

Kit.needs("dict", ReaderDictionary, "ReaderDictionary", "showDict", "onLookupWord", "onHtmlDictionaryLinkTapped")

-- The font and the layout of the whole sheet; %s is the alignment. Classes such as .sense come from comfort_typeset.lua.
-- Left-aligned unless the reader asked for justified: without hyphens, short lines get wide gaps.
-- MuPDF, which draws this, knows a small part of CSS: no max-width, no flex, em but not rem.
local CSS = [[
@page { margin: 0; font-family: 'Book'; }
body { margin: 0; padding: 0; line-height: 1.32; font-family: 'Book'; text-align: %s; }
div { text-indent: 0; }
p, ul, ol, dl, blockquote { margin: .25em 0; }
ul, ol { padding: 0 0 0 1.4em; } dd, blockquote { margin: 0 1em; }
a { color: #000000; text-decoration: underline; }
.name { font-family: 'Noto Sans'; font-size: .74em; font-weight: bold; text-align: left; margin: 0 0 .3em; }
.name a { text-decoration: none; }
.next { border-top: 1px solid #999999; margin-top: .9em; padding-top: .7em; }
.word { font-size: 1.2em; font-weight: bold; text-align: left; margin-top: .55em; }
.say { font-family: 'Noto Sans'; font-size: .86em; color: #444444; text-align: left; }
.pos { font-weight: bold; margin-top: .35em; }
.sense { margin: .3em 0 0 1.5em; text-indent: -1.5em; }
.num { font-family: 'Noto Sans'; font-size: .8em; font-weight: bold; }
.ex { margin: .1em 0 0 1.5em; font-size: .95em; color: #333333; }
.line { margin-top: .15em; }
]]

-- ---- what was found ----------------------------------------------------

---One answer, as KOReader's lookup returns it.
---@class DictResult
---@field dict string  the dictionary's full name
---@field word? string  the headword that was found: "run" for a lookup of "running"
---@field definition string
---@field is_html? boolean
---@field css? string  the dictionary's own style sheet
---@field dictionary_resource_directory? string  where its pictures are

---All answers of one dictionary.
---@class DictGroup
---@field dict string  the dictionary's full name
---@field results DictResult[]  best ones first
---@field exact? number  how many of them are for the word itself
---@field html? string  filled in by `Sheet:htmlOf`
---@field css? string  likewise

---One word in the sheet. Words looked up from inside the sheet put the earlier ones in `Sheet.history`.
---@class DictLook
---@field word string
---@field groups DictGroup[]
---@field tab number  the dictionary shown, counted in `groups`; 0 is "All"
---@field height? number  height of the text in pixels, so that it doesn't shrink from tab to tab
---@field ratio? number  how far the reader had scrolled, 0 to 1, for the way back

---Whether two words are the same but for their capitals.
local function sameWord(word, other) return Utf8Proc.lowercase(word or "") == Utf8Proc.lowercase(other or "") end

---A dictionary's name on its tab: the reader's own name for it, else a shortened one.
local function nameOf(dict) return Kit.get("dict_names", {})[dict] or Typeset.shortName(dict) end

-- ============================================================================
-- CORE: In which order the answers appear
--
-- One group for each dictionary, in KOReader's order of dictionaries. Within a group, entries for the word itself come before other
-- words that can take the same form ("run" before "rin"). For the rest KOReader's order stays.
-- To sort dictionaries or entries differently, start here.
-- ============================================================================

---Gathers KOReader's answers by dictionary.
---@param results DictResult[]
---@param word string  the word that was looked up
---@return DictGroup[]
local function byDictionary(results, word)
    local groups, group_of = {}, {}
    for _i, result in ipairs(results) do
        local group = group_of[result.dict]
        if not group then
            group = { dict = result.dict, results = {} }
            group_of[result.dict], groups[#groups + 1] = group, group
        end
        if sameWord(result.word, word) then
            group.exact = (group.exact or 0) + 1
            table.insert(group.results, group.exact, result) -- after the exact ones found so far
        else
            table.insert(group.results, result)
        end
    end
    return groups
end

-- ---- the sheet ---------------------------------------------------------
--
--   ╭──────────────────────────────────────╮   GAP_AT_TOP below the edge
--   │ ‹  harpoon               (o)  …   ✕ │   HEADER_HEIGHT; the arrow only after a lookup from inside
--   │ [All]  EN  FR → EN  Trung-Việt β   › │   TABS_HEIGHT; only with several dictionaries
--   │                                      │
--   │ EN                                   │   the text, drawn as HTML by KOReader. It scrolls.
--   │ 1. A spear with a rope…            ▐ │
--   ╰──────────────────────────────────────╯   GAP_AT_BOTTOM below the text
--
-- It hangs at the bottom of the screen, or at the top (`from_top`) when it would cover the word.

local SIDE_MARGIN, HEADER_HEIGHT, TABS_HEIGHT = 26, 56, 46
local GAP_AT_TOP, GAP_AT_BOTTOM = 8, 14
local GAP_BELOW_TABS, GAP_WITHOUT_TABS = 10, 4 -- the space above the text
local NORMAL, TALL = 0.6, 0.9 -- the most it takes, as a part of the screen's height
local LOWEST = 0.4 -- above a footnote it gets smaller, but its limit never goes below this

---The window.
---@class Sheet
---@field ui ReaderUI
---@field boxes? Geom[]  where the word is on the page
---@field highlight? ReaderHighlight  KOReader's, if a word was selected on the page
---@field look DictLook  the word shown now
---@field history DictLook[]  the words before it, the last one at the end
---@field closers function[]  what KOReader wants done when the window closes
---@field tall? boolean  the reader swiped for more room
---@field from_top? boolean  it hangs at the top of the screen
---@field view ScrollHtmlWidget  the text
---@field sheet Widget  everything that is drawn
---@field region Geom  where it is on the screen
---@field changed Geom  what to refresh after `build`: where it is now and where it was before
---@field font_css string  the style sheet for all dictionaries
---@field size number  letter size in pixels
local Sheet = InputContainer:extend({ name = "comfort_dict" })

---One dictionary's part of the page. Made once for each lookup, since switching tabs asks for it again.
---@param group_index number  in `look.groups`
---@return string html, string css
function Sheet:htmlOf(group_index)
    local group = self.look.groups[group_index]
    if not group.html then
        local parts = {}
        for _i, result in ipairs(group.results) do
            if not sameWord(result.word, self.look.word) then
                parts[#parts + 1] = '<div class="word">' .. Typeset.escape(result.word or "") .. "</div>"
            end
            local entry = Typeset.entry(result)
            if result.dictionary_resource_directory then
                -- Pictures need full paths, as one page can hold several folders.
                local folder = result.dictionary_resource_directory:gsub("^/", "") -- "/mnt/dict" gives "mnt/dict"
                local folder_as_replacement = folder:gsub("%%", "%%%%") -- a % in a replacement must be doubled
                -- a picture with a relative path: <img src="cat.png"> gives <img src="mnt/dict/cat.png">
                entry = entry:gsub("(<img[^>]-src=[\"'])([^/\"'][^\"']*)", "%1" .. folder_as_replacement .. "/%2")
            end
            -- Every link says which dictionary it is from, for `follow`: <a href="bword://whale"> gives <a href="2|bword://whale">
            parts[#parts + 1] = entry:gsub("(<a%s[^>]-href=[\"'])", "%1" .. group_index .. "|")
        end
        group.html = '<div class="d' .. group_index .. '">' .. table.concat(parts) .. "</div>"
        local css = group.results[1].css
        group.css = css and Typeset.scope(css, "d" .. group_index) or ""
    end
    return group.html, group.css
end

---The text of the current tab. On "All", each dictionary has its name above it, which is a link to its tab.
---@return string html, string css
function Sheet:page()
    local groups, tab = self.look.groups, self.look.tab
    if tab > 0 then
        return self:htmlOf(tab)
    end
    local html, css = {}, {}
    for group_index, group in ipairs(groups) do
        local group_html, group_css = self:htmlOf(group_index)
        html[#html + 1] = ('<div class="name%s"><a href="tab:%d" style="color:#000000">%s</a></div>%s'):format(
            group_index > 1 and " next" or "",
            group_index,
            Typeset.escape(nameOf(group.dict)),
            group_html
        )
        css[#css + 1] = group_css
    end
    return table.concat(html), table.concat(css, "\n")
end

---Where an open footnote is, KOReader's or ours. A word held in a note is looked up while the note stays open.
---@return Geom?
local function footnoteRegion()
    for i = #UIManager._window_stack, 1, -1 do
        local window = UIManager._window_stack[i].widget
        if window.follow_callback and window.container and window.container.dimen then
            return window.container.dimen
        end
    end
end

---Prepares the window. It is empty until `setWord` gives it a word.
function Sheet:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.history = {}
    self.closers = {}
    self.ges_events = {}
    for name, gesture_name in pairs({
        Tap = "tap",
        Swipe = "swipe",
        Hold = "hold",
        HoldPan = "hold_pan",
        HoldEnd = "hold_release",
    }) do
        self.ges_events["Dict" .. name] = { GestureRange:new({ ges = gesture_name, range = self.dimen }) }
    end
    if Device:hasKeys() then
        local keys = Device.input.group
        self.key_events = { Close = { { keys.Back } }, NextPage = { { keys.PgFwd } }, PrevPage = { { keys.PgBack } } }
    end
    self.font_css = Kit.fontCss(self.ui.font and self.ui.font.font_face or "Noto Serif")
        .. CSS:format(Kit.get("dict_justify", false) and "justify" or "left")
    self.size = scale(G_reader_settings:readSetting("dict_font_size") or 18)
end

---Shows a word in this sheet. Builds it, but doesn't draw it: call `dirty` if the sheet is open already.
---@param word string
---@param results DictResult[]  at least one
---@param keep? boolean  remember the present word for the way back
function Sheet:setWord(word, results, keep)
    if keep and self.look then
        self.look.ratio = self.view.getCurrentRatio and self.view:getCurrentRatio() -- not in 2026.03
        self.history[#self.history + 1] = self.look
    end
    local groups = byDictionary(results, word)
    self.look = { word = word, groups = groups, tab = (#groups > 1 and Kit.get("dict_all", true)) and 0 or 1 }
    self:build()
end

---The most height the sheet may take.
---@param footnote? Geom  an open footnote to stay clear of
---@return number  in pixels
function Sheet:heightLimit(footnote)
    local screen_height = self.dimen.h
    local limit = math.floor(screen_height * (self.tall and TALL or NORMAL))
    if footnote then
        limit = math.max(math.floor(screen_height * LOWEST), math.min(limit, footnote.y - scale(8)))
    end
    return limit
end

---The current tab's text, ready to scroll. As tall as its text, but never lower than it was for this word: tabs should not jump under
---the finger. Keeps that height in `look.height`.
---@param room number  the most height it may take, in pixels
---@return ScrollHtmlWidget
function Sheet:textView(room)
    local look = self.look
    local scroll_bar_width, scroll_bar_gap = scale(3), scale(12)
    local html, css = self:page()
    ---The text in a view of a given height.
    local function viewOf(height)
        return ScrollHtmlWidget:new({
            html_body = html,
            css = self.font_css .. css,
            default_font_size = self.size,
            width = self.dimen.w - 2 * scale(SIDE_MARGIN) + scroll_bar_width + scroll_bar_gap, -- the bar is in the margin
            height = height,
            scroll_bar_width = scroll_bar_width,
            text_scroll_span = scroll_bar_gap,
            html_resource_directory = "/",
            dialog = self,
            highlight_text_selection = true,
            html_link_tapped_callback = function(link) self:follow(link) end,
        })
    end
    -- The view paints its whole height, so a short entry is laid out again in exactly the room it gets.
    local view = viewOf(room)
    local text_height = view:getSinglePageHeight() -- nil if it doesn't fit in `room`
    look.height = math.min(room, math.max(look.height or 0, text_height and text_height + scale(4) or room))
    if look.height < room then
        view:free()
        view = viewOf(look.height)
    end
    return view
end

---Builds the sheet for the current word and tab, and works out where it goes. Doesn't draw it: that is `refresh`.
function Sheet:build()
    local look, side = self.look, scale(SIDE_MARGIN)
    local tabs = #look.groups > 1 and self:tabs(self.dimen.w - 2 * side) or nil
    local footnote = not self.tall and footnoteRegion() -- keep clear of it, unless asked to be tall

    -- the text gets what the other parts leave
    local around_text = scale(GAP_AT_TOP)
        + scale(HEADER_HEIGHT)
        + (tabs and scale(TABS_HEIGHT) + scale(GAP_BELOW_TABS) or scale(GAP_WITHOUT_TABS))
        + scale(GAP_AT_BOTTOM)
    local view = self:textView(self:heightLimit(footnote) - around_text)
    if self[1] then
        self[1]:free()
    end
    self.view = view
    if look.ratio then -- back at an earlier word: where the reader was in it
        view:scrollToRatio(look.ratio)
        look.ratio = nil
    end

    local parts = VerticalGroup:new({ align = "left", Kit.vgap(GAP_AT_TOP), self:head() })
    if tabs then
        table.insert(parts, HorizontalGroup:new({ HorizontalSpan:new({ width = side }), tabs }))
        table.insert(parts, Kit.vgap(GAP_BELOW_TABS))
    else
        table.insert(parts, Kit.vgap(GAP_WITHOUT_TABS))
    end
    table.insert(parts, HorizontalGroup:new({ HorizontalSpan:new({ width = side }), view }))
    table.insert(parts, Kit.vgap(GAP_AT_BOTTOM))

    local region_before = self.region
    self:place(parts:getSize().h, footnote)
    self.sheet = Kit.Sheet:new({ from_top = self.from_top, parts })
    self[1] = self.sheet
    self.changed = region_before and region_before:combine(self.region) or self.region
end

-- ============================================================================
-- CORE: Where the sheet goes
--
-- At the bottom of the screen, unless that hides what the reader is looking at: an open footnote, or the word itself.
-- To change its place, start here; how high it may be is in `heightLimit`.
-- ============================================================================

---Sets `region` and `from_top`.
---@param height number  the sheet's height in pixels
---@param footnote? Geom  an open footnote; false or nil if there is none
function Sheet:place(height, footnote)
    local screen_width, screen_height = self.dimen.w, self.dimen.h
    if footnote then -- footnotes are at the bottom
        self.from_top = true
    elseif self.boxes and not self.tall then
        local word_top, word_bottom = screen_height, 0
        for _i, box in ipairs(self.boxes) do -- several boxes if the word is broken over two lines
            word_top, word_bottom = math.min(word_top, box.y), math.max(word_bottom, box.y + box.h)
        end
        local would_cover_word = word_bottom > screen_height - height
        local more_room_above = word_top > screen_height - word_bottom
        self.from_top = would_cover_word and more_room_above
    end
    self.region = Geom:new({ x = 0, y = self.from_top and 0 or screen_height - height, w = screen_width, h = height })
end

---The top line: the way back, the word, and the buttons. With one dictionary there are no tabs, so its name stands beside the word.
---@return Widget
function Sheet:head()
    local width, look = self.dimen.w, self.look
    local left = HorizontalGroup:new({ align = "center" })
    if #self.history > 0 then
        table.insert(left, Kit.gap(SIDE_MARGIN - 16)) -- the arrow has empty space of its own
        table.insert(
            left,
            Kit.iconButton(
                "prev",
                T(_("Back to “%1”"), self.history[#self.history].word),
                function() self:back() end,
                {
                    help = _("Returns to the word you looked up before."),
                }
            )
        )
    else
        table.insert(left, Kit.gap(SIDE_MARGIN))
    end
    local right = HorizontalGroup:new({
        align = "center",
        Kit.iconButton("search", _("Look up another word"), function()
            Kit.ask(_("Look up"), look.word, _("Look up"), function(text)
                if text ~= "" then
                    self:lookUp(text, true)
                end
            end)
        end, { size = 22 }),
        Kit.iconButton("more", _("More"), function() self:more() end, { size = 22 }),
        Kit.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }),
        Kit.gap(12),
    })
    local room = width - left:getSize().w - right:getSize().w
    left:resetLayout() -- it was measured, and now it grows
    local word = Kit.text(look.word, 27, { face = Kit.book(self.ui, 27), bold = true, max_width = room - scale(8) })
    table.insert(left, word)
    if #look.groups == 1 then
        local name_width = room - word:getSize().w - scale(24)
        if name_width > scale(70) then -- else there is room for a few letters only
            table.insert(left, Kit.gap(12))
            table.insert(left, Kit.text(nameOf(look.groups[1].dict), 14, { color = Kit.GREY, max_width = name_width }))
        end
    end
    return Kit.line(width, HEADER_HEIGHT, left, right)
end

---One row of tabs. If they don't fit, the row starts further on, and an arrow at each end leads to the rest.
---@param width number  in pixels
---@return Widget
function Sheet:tabs(width)
    local look = self.look
    local tabs = {} -- tabs[0] is "All"
    for tab = 0, #look.groups do
        local dict = tab > 0 and look.groups[tab].dict
        local chosen = look.tab == tab
        tabs[tab] = Kit.textButton(dict and nameOf(dict) or _("All"), function() self:show(tab) end, {
            filled = chosen,
            bold = chosen,
            size = 15,
            pad = 13,
            vpad = 7,
            max_width = scale(170),
            hold = dict and function() self:rename(dict) end,
        })
    end

    local gap, arrow_width = scale(7), scale(30)
    ---The last tab that fits when the row starts at `first`. At least `first` itself, even if it is too wide.
    local function lastThatFits(first)
        local used, last = first > 0 and arrow_width or 0, first - 1
        for tab = first, #tabs do
            used = used + tabs[tab]:getSize().w + gap
            local arrow_after = tab < #tabs and arrow_width or 0
            if used - gap > width - arrow_after then
                break
            end
            last = tab
        end
        return math.max(last, first)
    end
    local first = 0
    while lastThatFits(first) < look.tab do -- start as early as possible with the chosen tab in view
        first = first + 1
    end
    local last = lastThatFits(first)

    local row = HorizontalGroup:new({ align = "center" })
    ---An arrow that opens the next tab in its direction.
    local function arrow(icon, tab)
        return Kit.iconButton(icon, _("More dictionaries"), function() self:show(tab) end, { w = 30, size = 18 })
    end
    if first > 0 then
        table.insert(row, arrow("prev", look.tab - 1))
    end
    for tab = first, last do
        table.insert(row, tabs[tab])
        table.insert(row, HorizontalSpan:new({ width = gap }))
    end
    if last < #tabs then
        table.insert(row, arrow("next", math.min(#tabs, look.tab + 1)))
    end
    return Kit.line(width, TABS_HEIGHT, row)
end

---Shows another tab, and remembers whether the reader prefers "All". Does nothing if there is no such tab.
---@param tab number  0 is "All"
function Sheet:show(tab)
    if tab < 0 or tab > #self.look.groups or tab == self.look.tab or (tab == 0 and #self.look.groups == 1) then
        return
    end
    self.look.tab = tab
    Kit.set("dict_all", tab == 0)
    self:refresh()
end

---Builds the sheet again and draws it.
function Sheet:refresh()
    self:build()
    self:dirty()
end

---Draws the sheet, and the page behind it where the sheet used to be: hence "all" windows.
function Sheet:dirty()
    UIManager:setDirty("all", function() return "ui", self.changed end)
end

---Asks for a short name for a dictionary. An empty one brings the automatic name back.
---@param dict string  the dictionary's full name
function Sheet:rename(dict)
    Kit.ask(_("Short name for this dictionary"), nameOf(dict), _("Save"), function(text)
        local names = Kit.get("dict_names", {})
        names[dict] = text ~= "" and text or nil
        Kit.set("dict_names", names)
        self:refresh()
    end, dict)
end

-- ---- looking further ---------------------------------------------------

---Looks another word up. The answer comes back through `showDict` at the end of this file, into this sheet.
---@param word string
---@param exact? boolean  take the word as it is; without it, KOReader first removes punctuation around it
function Sheet:lookUp(word, exact) self.ui.dictionary:onLookupWord(word, exact) end

---Returns to the word before this one. Requires that there is one in `history`.
function Sheet:back()
    self.look = table.remove(self.history)
    self:refresh()
end

---Acts on a tapped link: a dictionary's name opens its tab, a link in an entry is looked up. Links to a place on the same page are
---ignored.
---@param link table  KOReader's link: its `uri`, and where it is on the screen
function Sheet:follow(link)
    local uri = link.uri or ""
    local tab = uri:match("^tab:(%d+)$") -- a name on "All": "tab:2" gives "2"
    if tab then
        self:show(tonumber(tab))
        return
    end
    -- a link in an entry, with its dictionary before it: "2|bword://whale" gives "2" and "bword://whale"
    local group_index, target = uri:match("^(%d+)|(.*)$")
    local group = group_index and self.look.groups[tonumber(group_index)]
    if group and target:sub(1, 1) ~= "#" then
        link.uri = target
        self.ui.dictionary:onHtmlDictionaryLinkTapped(group.dict, link)
    end
end

---Opens KOReader's own window on top, with the same answers.
---@param look DictLook  the word to show
function Sheet:showStock(look)
    local results = {}
    for _i, group in ipairs(look.groups) do
        for _j, result in ipairs(group.results) do
            results[#results + 1] = result
        end
    end
    local dictionary = self.ui.dictionary
    dictionary.comfort_stock = true -- tells `showDict` below to step aside
    dictionary:showDict(look.word, results, self.boxes)
    dictionary.comfort_stock = nil
end

---Opens the menu behind "…": other things to do with the word.
function Sheet:more()
    local card
    local look = self.look
    local word = look.word
    local rows = {
        { _("Wikipedia"), function() self.ui:handleEvent(Event:new("LookupWikipedia", word, true)) end },
        { _("Translate"), function() require("ui/translator"):showTranslation(word, true) end },
    }
    if self.ui.search then
        rows[#rows + 1] = {
            _("Search in book"),
            function()
                self:onClose()
                self.ui.search:searchText(word)
            end,
        }
    end
    -- only for the word on the page, not for one looked up from inside the sheet
    if self.highlight and self.highlight.selected_text and #self.history == 0 then
        rows[#rows + 1] = {
            _("Highlight"),
            function()
                self.highlight.selected_text.color = Kit.get("last_color")
                self.highlight:saveHighlight(true)
                self:onClose()
            end,
        }
    end
    rows[#rows + 1] = { _("KOReader's window"), function() self:showStock(look) end }

    -- at the right, just below the top line, but never off the screen
    local frame = Kit.menuCard(rows, 220, function() UIManager:close(card) end)
    local size = frame:getSize()
    local below_header = self.region.y + scale(HEADER_HEIGHT)
    local lowest = self.dimen.h - size.h - scale(12)
    card = Kit.Float:new({
        part = "dict",
        frame = frame,
        x = self.dimen.w - size.w - scale(14),
        y = math.max(scale(8), math.min(below_header, lowest)),
    })
    UIManager:show(card)
end

-- ---- gestures ----------------------------------------------------------
-- All of these get KOReader's gesture: its `pos` on the screen, and for a swipe its `direction`.

---A tap outside the sheet closes it.
---@param _args any  unused
---@param gesture table
---@return true
function Sheet:onDictTap(_args, gesture)
    if gesture.pos:notIntersectWith(self.region) then
        self:onClose()
    end
    return true
end

---A swipe away from the edge the sheet hangs on makes it tall; back towards it makes it normal again, and then closes it.
---Swipes to the side go through the tabs, and from the first one back to the word before. On the text itself, swiping up and down
---scrolls and never gets here.
---@param _args any  unused
---@param gesture table
---@return true
function Sheet:onDictSwipe(_args, gesture)
    local upwards, downwards = gesture.direction == "north", gesture.direction == "south"
    if upwards or downwards then
        local grow = upwards == not self.from_top -- up if it hangs at the bottom, down if it hangs at the top
        if grow ~= (self.tall or false) then
            self.tall = grow
            self.look.height = nil
            self:refresh()
        elseif not grow then
            self:onClose()
        end
    elseif gesture.direction == "west" then
        self:show(self.look.tab + 1)
    elseif gesture.direction == "east" then
        local first_tab = #self.look.groups > 1 and 0 or 1
        if self.look.tab == first_tab and #self.history > 0 then
            self:back()
        else
            self:show(self.look.tab - 1)
        end
    end
    return true
end

---Holding a word, or dragging over several, selects them; lifting the finger looks them up. The text view does the selecting.
---@param _args any  unused
---@param gesture table
---@return any  always counts as handled
function Sheet:onDictHold(_args, gesture) return self.view.htmlbox_widget:onHoldStartText(nil, gesture) or true end

---The finger moves while it holds: selects more words.
---@param _args any  unused
---@param gesture table
---@return true
function Sheet:onDictHoldPan(_args, gesture)
    self.view.htmlbox_widget:onHoldPanText(nil, gesture)
    return true
end

---The finger lifts: looks the selected words up.
---@param _args any  unused
---@param gesture table
---@return true
function Sheet:onDictHoldEnd(_args, gesture)
    self.view.htmlbox_widget:onHoldReleaseText(function(text) self:lookUp(text) end, gesture)
    return true
end

---The page key forward scrolls the text down.
---@return true
function Sheet:onNextPage()
    self.view:scrollText(1)
    return true
end

---The page key back scrolls the text up.
---@return true
function Sheet:onPrevPage()
    self.view:scrollText(-1)
    return true
end

-- ---- opening and closing -----------------------------------------------

---Draws the sheet at its place.
---@param bb BlitBuffer
function Sheet:paintTo(bb) self.sheet:paintTo(bb, self.region.x, self.region.y) end
Kit.safePaint(Sheet, "dict")

---Refreshes the sheet's part of the screen when it opens.
---@return true
function Sheet:onShow()
    UIManager:setDirty(self, function() return "ui", self.region end)
    return true
end

---Cleans up when the window has closed, however that happened.
function Sheet:onCloseWidget()
    UIManager:setDirty(nil, function() return "ui", self.region end)
    if self.ui.comfort_dict == self then
        self.ui.comfort_dict = nil
    end
    local highlight = self.highlight
    if highlight then -- leave the word marked for a moment, to find your place again
        local clear_id = highlight:getClearId() -- KOReader ignores it if something else was marked by then
        UIManager:scheduleIn(
            G_defaults:readSetting("DELAY_CLEAR_HIGHLIGHT_S"),
            function() highlight:clear(clear_id) end
        )
    end
    for _i, on_close in ipairs(self.closers) do
        on_close()
    end
end

---Closes the sheet.
---@return true
function Sheet:onClose()
    UIManager:close(self)
    return true
end

-- ---- taking over -------------------------------------------------------

---Replaces KOReader's function, the last step of every lookup: shows the answers in the open sheet, or opens one.
---KOReader keeps its own window for Wikipedia, which uses the same function, when nothing was found, and outside a book.
---@param word string
---@param results DictResult[]
---@param boxes? Geom[]  where the word is on the page
---@param link? table  the link that was tapped, only for KOReader's window
---@param on_close? function  what KOReader wants done when the window closes
Kit.replace(ReaderDictionary, "showDict", "dict", function(original, dictionary, word, results, boxes, link, on_close)
    if dictionary.is_wiki or dictionary.comfort_stock or not (results and results[1]) or not dictionary.ui.document then
        return original(dictionary, word, results, boxes, link, on_close)
    end
    local ui = dictionary.ui
    local sheet = ui.comfort_dict
    if sheet then
        sheet:setWord(word, results, true)
        sheet:dirty()
    else
        sheet = Sheet:new({ ui = ui, boxes = boxes, highlight = dictionary.highlight })
        sheet:setWord(word, results)
        ui.comfort_dict = sheet
        UIManager:show(sheet)
    end
    dictionary.dict_window = sheet
    table.insert(sheet.closers, on_close)
    if dictionary.dismissLookupInfo then
        dictionary:dismissLookupInfo()
    end
end)
