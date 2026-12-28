-- Dictionary: one sheet for every dictionary that knows the word.
-- "All" shows them under each other, to compare; a tab shows one. Hold a word in a definition to look that up too:
-- it opens in the same sheet, with a way back. KOReader still does the looking up; this only shows the answers.
local K = require("comfort_kit")
local Typeset = require("comfort_typeset")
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
local S = K.S

K.needs("dict", ReaderDictionary, "ReaderDictionary", "showDict", "onLookupWord", "onHtmlDictionaryLinkTapped")

local SIDE, HEAD, TABS = 26, 56, 46
local NORMAL, TALL = 0.6, 0.9 -- of the screen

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

local function same(a, b) return Utf8Proc.lowercase(a or "") == Utf8Proc.lowercase(b or "") end

-- ---- what was found ----------------------------------------------------

local function nameOf(dict) return K.get("dict_names", {})[dict] or Typeset.shortName(dict) end

-- KOReader's results gathered by dictionary: { dict, results = { … } }. Both keep KOReader's order, except that
-- entries for the word itself come before other words that can take the same form ("run" before "rin").
local function byDictionary(results, word)
    local groups, index = {}, {}
    for _i, result in ipairs(results) do
        local group = index[result.dict]
        if not group then
            group = { dict = result.dict, results = {} }
            index[result.dict], groups[#groups + 1] = group, group
        end
        if same(result.word, word) then
            group.exact = (group.exact or 0) + 1
            table.insert(group.results, group.exact, result)
        else
            table.insert(group.results, result)
        end
    end
    return groups
end

local Sheet = InputContainer:extend({ name = "comfort_dict" })

-- A dictionary's part of the page. Made once per lookup, since switching tabs asks for it again.
function Sheet:htmlOf(n)
    local group = self.look.groups[n]
    if not group.html then
        local out = {}
        for _i, result in ipairs(group.results) do
            if not same(result.word, self.look.word) then
                out[#out + 1] = '<div class="word">' .. Typeset.escape(result.word or "") .. "</div>"
            end
            local entry = Typeset.entry(result)
            if result.dictionary_resource_directory then -- pictures: full paths, as one page can hold several folders
                local folder = result.dictionary_resource_directory:gsub("^/", "")
                entry = entry:gsub("(<img[^>]-src=[\"'])([^/\"'][^\"']*)", "%1" .. folder:gsub("%%", "%%%%") .. "/%2")
            end
            out[#out + 1] = entry:gsub("(<a%s[^>]-href=[\"'])", "%1" .. n .. "|") -- which dictionary a link is from
        end
        group.html = '<div class="d' .. n .. '">' .. table.concat(out) .. "</div>"
        local css = group.results[1].css
        group.css = css and Typeset.scope(css, "d" .. n) or ""
    end
    return group.html, group.css
end

function Sheet:page() -- html and css of the current tab
    local groups, tab = self.look.groups, self.look.tab
    if tab > 0 then
        return self:htmlOf(tab)
    end
    local html, css = {}, {}
    for n, group in ipairs(groups) do
        local entry, own = self:htmlOf(n)
        html[#html + 1] = ('<div class="name%s"><a href="tab:%d" style="color:#000000">%s</a></div>%s'):format(
            n > 1 and " next" or "",
            n,
            Typeset.escape(nameOf(group.dict)),
            entry
        )
        css[#css + 1] = own
    end
    return table.concat(html), table.concat(css, "\n")
end

-- ---- window ------------------------------------------------------------

-- Where an open footnote is, KOReader's or ours. A word held in a note is looked up while the note stays open.
local function footnoteRegion()
    for i = #UIManager._window_stack, 1, -1 do
        local window = UIManager._window_stack[i].widget
        if window.follow_callback and window.container and window.container.dimen then
            return window.container.dimen
        end
    end
end

function Sheet:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.history = {}
    self.closers = {}
    self.ges_events = {}
    for name, ges in pairs({
        Tap = "tap",
        Swipe = "swipe",
        Hold = "hold",
        HoldPan = "hold_pan",
        HoldEnd = "hold_release",
    }) do
        self.ges_events["Dict" .. name] = { GestureRange:new({ ges = ges, range = self.dimen }) }
    end
    if Device:hasKeys() then
        local group = Device.input.group
        self.key_events =
            { Close = { { group.Back } }, NextPage = { { group.PgFwd } }, PrevPage = { { group.PgBack } } }
    end
    self.font_css = K.fontCss(self.ui.font and self.ui.font.font_face or "Noto Serif")
        .. CSS:format(K.get("dict_justify", false) and "justify" or "left")
    self.size = S(G_reader_settings:readSetting("dict_font_size") or 18)
end

-- Show another word in this sheet; `keep` remembers the present one for the way back.
function Sheet:setWord(word, results, keep)
    if keep and self.look then
        self.look.ratio = self.view.getCurrentRatio and self.view:getCurrentRatio() -- not in 2026.03
        self.history[#self.history + 1] = self.look
    end
    local groups = byDictionary(results, word)
    self.look = { word = word, groups = groups, tab = (#groups > 1 and K.get("dict_all", true)) and 0 or 1 }
    self:build()
end

function Sheet:build()
    local W, H = self.dimen.w, self.dimen.h
    local look, side = self.look, S(SIDE)
    local tabs = #look.groups > 1 and self:tabs(W - 2 * side) or nil
    local bar, span = S(3), S(12)
    local chrome = S(8) + S(HEAD) + (tabs and S(TABS) + S(10) or S(4)) + S(14)
    local note = not self.tall and footnoteRegion() -- keep clear of it, unless asked to be tall
    local limit = math.floor(H * (self.tall and TALL or NORMAL))
    if note then
        limit = math.max(math.floor(H * 0.4), math.min(limit, note.y - S(8)))
    end
    local room = limit - chrome

    local html, css = self:page()
    local function text(height)
        return ScrollHtmlWidget:new({
            html_body = html,
            css = self.font_css .. css,
            default_font_size = self.size,
            width = W - 2 * side + bar + span,
            height = height,
            scroll_bar_width = bar,
            text_scroll_span = span,
            html_resource_directory = "/",
            dialog = self,
            highlight_text_selection = true,
            html_link_tapped_callback = function(link) self:follow(link) end,
        })
    end
    -- As tall as its text, but never lower than it was for this word: tabs should not jump under the finger.
    -- The view paints its whole height, so a short entry is laid out again in exactly the room it gets.
    local view = text(room)
    local needed = view:getSinglePageHeight()
    look.height = math.min(room, math.max(look.height or 0, needed and needed + S(4) or room))
    if look.height < room then
        view:free()
        view = text(look.height)
    end
    if self[1] then
        self[1]:free()
    end
    self.view = view
    if look.ratio then
        view:scrollToRatio(look.ratio)
        look.ratio = nil
    end
    local body = HorizontalGroup:new({ HorizontalSpan:new({ width = side }), view })

    local parts = VerticalGroup:new({ align = "left", K.vgap(8), self:head() })
    if tabs then
        table.insert(parts, HorizontalGroup:new({ HorizontalSpan:new({ width = side }), tabs }))
        table.insert(parts, K.vgap(10))
    else
        table.insert(parts, K.vgap(4))
    end
    table.insert(parts, body)
    table.insert(parts, K.vgap(14))

    local before = self.region
    self:place(parts:getSize().h, note)
    self.sheet = K.Sheet:new({ from_top = self.from_top, parts })
    self[1] = self.sheet
    self.changed = before and before:combine(self.region) or self.region
end

-- At the bottom, unless a footnote is there, or the word is and there is more room above it.
function Sheet:place(h, note)
    local W, H = self.dimen.w, self.dimen.h
    if note then
        self.from_top = true
    elseif self.boxes and not self.tall then
        local top, bottom = H, 0
        for _i, box in ipairs(self.boxes) do
            top, bottom = math.min(top, box.y), math.max(bottom, box.y + box.h)
        end
        self.from_top = bottom > H - h and top > H - bottom
    end
    self.region = Geom:new({ x = 0, y = self.from_top and 0 or H - h, w = W, h = h })
end

function Sheet:head()
    local W, look = self.dimen.w, self.look
    local left = HorizontalGroup:new({ align = "center" })
    if #self.history > 0 then
        table.insert(left, K.gap(SIDE - 16))
        table.insert(
            left,
            K.iconButton(
                "prev",
                T(_("Back to “%1”"), self.history[#self.history].word),
                function() self:back() end,
                {
                    help = _("Returns to the word you looked up before."),
                }
            )
        )
    else
        table.insert(left, K.gap(SIDE))
    end
    local right = HorizontalGroup:new({
        align = "center",
        K.iconButton("search", _("Look up another word"), function()
            K.ask(_("Look up"), look.word, _("Look up"), function(text)
                if text ~= "" then
                    self:lookUp(text, true)
                end
            end)
        end, { size = 22 }),
        K.iconButton("more", _("More"), function() self:more() end, { size = 22 }),
        K.iconButton("close", _("Close"), function() self:onClose() end, { size = 22 }),
        K.gap(12),
    })
    local room = W - left:getSize().w - right:getSize().w
    left:resetLayout()
    local word = K.text(look.word, 27, { face = K.book(self.ui, 27), bold = true, max_width = room - S(8) })
    table.insert(left, word)
    if #look.groups == 1 then
        local rest = room - word:getSize().w - S(24)
        if rest > S(70) then
            table.insert(left, K.gap(12))
            table.insert(left, K.text(nameOf(look.groups[1].dict), 14, { color = K.GREY, max_width = rest }))
        end
    end
    return K.line(W, HEAD, left, right)
end

-- One row of tabs. If they don't fit, the row starts further on and an arrow at each end leads to the rest.
function Sheet:tabs(w)
    local look = self.look
    local tabs = {}
    for n = 0, #look.groups do
        local dict = n > 0 and look.groups[n].dict
        local on = look.tab == n
        tabs[n] = K.textButton(dict and nameOf(dict) or _("All"), function() self:show(n) end, {
            filled = on,
            bold = on,
            size = 15,
            pad = 13,
            vpad = 7,
            max_width = S(170),
            hold = dict and function() self:rename(dict) end,
        })
    end
    local gap, arrow = S(7), S(30)
    local function fits(from) -- the last tab that fits when the row starts at `from`
        local used, last = from > 0 and arrow or 0, from - 1
        for n = from, #tabs do
            used = used + tabs[n]:getSize().w + gap
            if used - gap > w - (n < #tabs and arrow or 0) then
                break
            end
            last = n
        end
        return math.max(last, from)
    end
    local from = 0
    while fits(from) < look.tab do
        from = from + 1
    end
    local last = fits(from)
    local row = HorizontalGroup:new({ align = "center" })
    local function more(icon, n)
        return K.iconButton(icon, _("More dictionaries"), function() self:show(n) end, { w = 30, size = 18 })
    end
    if from > 0 then
        table.insert(row, more("prev", look.tab - 1))
    end
    for n = from, last do
        table.insert(row, tabs[n])
        table.insert(row, HorizontalSpan:new({ width = gap }))
    end
    if last < #tabs then
        table.insert(row, more("next", math.min(#tabs, look.tab + 1)))
    end
    return K.line(w, TABS, row)
end

function Sheet:show(n)
    if n < 0 or n > #self.look.groups or n == self.look.tab or (n == 0 and #self.look.groups == 1) then
        return
    end
    self.look.tab = n
    K.set("dict_all", n == 0)
    self:refresh()
end
function Sheet:refresh()
    self:build()
    self:dirty()
end
function Sheet:dirty()
    -- the page behind shows where the sheet used to be: repaint from there up
    UIManager:setDirty("all", function() return "ui", self.changed end)
end

function Sheet:rename(dict)
    K.ask(_("Short name for this dictionary"), nameOf(dict), _("Save"), function(text)
        local names = K.get("dict_names", {})
        names[dict] = text ~= "" and text or nil
        K.set("dict_names", names)
        self:refresh()
    end, dict)
end

-- ---- looking further ---------------------------------------------------

function Sheet:lookUp(word, exact)
    self.ui.dictionary:onLookupWord(word, exact) -- comes back through showDict below, into this sheet
end
function Sheet:back()
    self.look = table.remove(self.history)
    self:refresh()
end
function Sheet:follow(link)
    local uri = link.uri or ""
    local tab = uri:match("^tab:(%d+)$")
    if tab then
        return self:show(tonumber(tab))
    end
    local n, target = uri:match("^(%d+)|(.*)$")
    local group = n and self.look.groups[tonumber(n)]
    if group and target:sub(1, 1) ~= "#" then
        link.uri = target
        self.ui.dictionary:onHtmlDictionaryLinkTapped(group.dict, link)
    end
end

function Sheet:more()
    local card
    local word, look = self.look.word, self.look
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
    if self.highlight and self.highlight.selected_text and #self.history == 0 then
        rows[#rows + 1] = {
            _("Highlight"),
            function()
                self.highlight.selected_text.color = K.get("last_color")
                self.highlight:saveHighlight(true)
                self:onClose()
            end,
        }
    end
    rows[#rows + 1] = {
        _("KOReader's window"),
        function()
            local results = {}
            for _i, group in ipairs(look.groups) do
                for _i, result in ipairs(group.results) do
                    results[#results + 1] = result
                end
            end
            self.ui.dictionary.comfort_stock = true
            self.ui.dictionary:showDict(word, results, self.boxes)
            self.ui.dictionary.comfort_stock = nil
        end,
    }
    local frame = K.menuCard(rows, 220, function() UIManager:close(card) end)
    local size = frame:getSize()
    local y = math.max(S(8), math.min(self.region.y + S(HEAD), self.dimen.h - size.h - S(12)))
    card = K.Float:new({ part = "dict", frame = frame, x = self.dimen.w - size.w - S(14), y = y })
    UIManager:show(card)
end

-- ---- gestures ----------------------------------------------------------

function Sheet:onDictTap(_, ges)
    if ges.pos:notIntersectWith(self.region) then
        self:onClose()
    end
    return true
end
function Sheet:onDictSwipe(_, ges)
    local up, down = ges.direction == "north", ges.direction == "south"
    if up or down then -- on the text these scroll, and never get here
        local grow = up == not self.from_top -- away from the edge it hangs on
        if grow ~= (self.tall or false) then
            self.tall = grow
            self.look.height = nil
            self:refresh()
        elseif not grow then
            self:onClose()
        end
    elseif ges.direction == "west" then
        self:show(self.look.tab + 1)
    elseif ges.direction == "east" then
        if self.look.tab == (#self.look.groups > 1 and 0 or 1) and #self.history > 0 then
            self:back()
        else
            self:show(self.look.tab - 1)
        end
    end
    return true
end
-- Holding a word, or dragging over several, looks them up.
function Sheet:onDictHold(_, ges) return self.view.htmlbox_widget:onHoldStartText(nil, ges) or true end
function Sheet:onDictHoldPan(_, ges)
    self.view.htmlbox_widget:onHoldPanText(nil, ges)
    return true
end
function Sheet:onDictHoldEnd(_, ges)
    self.view.htmlbox_widget:onHoldReleaseText(function(text) self:lookUp(text) end, ges)
    return true
end
function Sheet:onNextPage()
    self.view:scrollText(1)
    return true
end
function Sheet:onPrevPage()
    self.view:scrollText(-1)
    return true
end

function Sheet:paintTo(bb) self.sheet:paintTo(bb, self.region.x, self.region.y) end
K.safePaint(Sheet, "dict")
function Sheet:onShow()
    UIManager:setDirty(self, function() return "ui", self.region end)
    return true
end
function Sheet:onCloseWidget()
    UIManager:setDirty(nil, function() return "ui", self.region end)
    if self.ui.comfort_dict == self then
        self.ui.comfort_dict = nil
    end
    local highlight = self.highlight
    if highlight then -- leave the word marked for a moment, to find your place again
        local id = highlight:getClearId()
        UIManager:scheduleIn(G_defaults:readSetting("DELAY_CLEAR_HIGHLIGHT_S"), function() highlight:clear(id) end)
    end
    for _i, done in ipairs(self.closers) do
        done()
    end
end
function Sheet:onClose()
    UIManager:close(self)
    return true
end

-- ---- taking over -------------------------------------------------------

-- Wikipedia uses the same function and keeps KOReader's window.
K.replace(ReaderDictionary, "showDict", "dict", function(original, dictionary, word, results, boxes, link, on_close)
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
