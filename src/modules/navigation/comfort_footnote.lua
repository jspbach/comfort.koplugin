-- Footnotes: a sheet at the bottom of the screen, with a "Go to note" button.
--
--   ╭────────────────────────────────╮
--   │  Note 12      Go to note ↗ │ ✕ │   header
--   │  Text of the note, in the     ▐│   the scroll bar only if it is longer than the sheet
--   │  book's own font.             ▐│
--   └────────────────────────────────┘
--
-- KOReader still decides what is a footnote and handles all touches. Only what the popup looks like is ours.
local Kit = require("src/shared/comfort_kit")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local FootnoteWidget = require("ui/widget/footnotewidget")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local LeftContainer = require("ui/widget/container/leftcontainer")
local ReaderLink = require("apps/reader/modules/readerlink")
local RightContainer = require("ui/widget/container/rightcontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = require("device").screen
local _ = require("gettext")
local scale = Kit.scale

Kit.needs("footnote", FootnoteWidget, "FootnoteWidget", "init", "onFollow", "onClose")
Kit.needs("footnote", ReaderLink, "ReaderLink", "showAsFootnotePopup")

local HEADER_HEIGHT = 44 -- in design units

-- The marker of the note being opened, "12" or "*". Set when a link is tapped, read when the popup is built; nil if there is none.
local note_marker

local originalShow = ReaderLink.showAsFootnotePopup
---Replaces KOReader's function, which shows a link's target as a footnote if it is one: also remembers the text of the link.
---@param link table  KOReader's description of the link
---@param ... any     passed on to KOReader's function
---@return boolean  what KOReader's function returns: false if the link isn't a footnote
function ReaderLink:showAsFootnotePopup(link, ...)
    note_marker = nil
    pcall(function()
        local link_text = self.document:getTextFromXPointer(link.from_xpointer or link.a_xpointer)
        -- spaces and brackets around the marker: "[12] " becomes "12"
        link_text = link_text and link_text:gsub("[%s%[%]%(%)]", "")
        if link_text and link_text ~= "" and #link_text <= 6 then -- in bytes; anything longer is words, not a marker
            note_marker = link_text
        end
    end)
    return originalShow(self, link, ...)
end

-- %s is the alignment of the text; %% stands for a single %
local CSS = [[
@page { margin: 0; font-family: 'Book'; }
body { margin: 0; padding: 0; line-height: 1.3; font-family: 'Book'; text-align: %s; }
h1,h2,h3,h4,h5,h6,p,ol,ul,dl,div,aside,section { margin: 0; padding: 0; }
p + p { text-indent: 1.2em; }
blockquote, dd { margin: 0 1em; } pre { margin: .5em 0; }
a { color: black; text-decoration: none; }
body > li { list-style-type: none; } .noprint { display: none; }
autoBoxing, floatBox, tabularBox { display: block; }
emphasis { font-style: italic; } small { font-size: 80%%; }
empty-line, v, poem, stanza, epigraph, text-author { display: block; }
*[dir=rtl] { text-align: initial; }
]]

-- ============================================================================
-- CORE: What is taken out of a note before it is shown
--
-- A note in a book is written to be read at the end of the book: it begins with its number and ends with an arrow back to the text.
-- The sheet has the number in its header and closes with a tap, so both go. If a book's notes show too much or too little, start here.
-- ============================================================================

---The note's text without its number and its arrows back, and without what MuPDF, which draws it, gets wrong.
---@param html string
---@param marker? string  the text of the link that led here; nil = leave the note's number in
---@return string html
local function cleanNote(html, marker)
    -- a line break with attributes would leave an empty line: '<br class="x"/>' becomes "<br/>"
    html = html:gsub("<br[^>]*>", "<br/>")
    -- an id would add a line above its element: '<p class="q" id="n1">' becomes '<p class="q" data-id="n1">'
    html = html:gsub("(<[^>]* )[iI][dD]=", "%1data-id=")
    -- a link that begins with an arrow (U+2190 to U+21BF), after spaces or not: '<a href="#r12">↩</a>' goes
    html = html:gsub("<a%s[^>]*>[%s\194\160]*\226\134[\144-\191][^<]*</a>", "")
    if marker then
        -- the first link and what is in it: '<p><a href="#r12">12</a>. The whale' gives "12"
        local link_start, link_end, link_html = html:find("<a%s[^>]*>(.-)</a>")
        if
            link_start
            -- it says the same as the marker, whatever tags, spaces, brackets and dots are in it: "<sup>[12]</sup>" is "12"
            and link_html:gsub("<[^>]*>", ""):gsub("[%s%[%]%(%)%.]", "") == marker
            -- and there is nothing but tags and spaces before it: "<p> " is, "<p>See " isn't
            and html:sub(1, link_start - 1):gsub("<[^>]*>", ""):match("^%s*$")
        then
            -- the link goes, and what set it off from the text: ". The whale" becomes "The whale"
            html = html:sub(1, link_start - 1) .. html:sub(link_end + 1):gsub("^[%s%.%)%]:]+", "")
        end
    end
    return html
end

---The size of the note's text, from KOReader's own footnote settings: a fixed size, or the book's and a little more or less.
---@param doc_font_size number  the book's, in pixels
---@return number  in pixels
local function noteFontSize(doc_font_size)
    local fixed_size = G_reader_settings:readSetting("footnote_popup_absolute_font_size")
    return fixed_size and scale(fixed_size)
        or doc_font_size + (G_reader_settings:readSetting("footnote_popup_relative_font_size") or -2)
end

---Builds the header: "Note 12" at the left, "Go to note" and the cross at the right.
---@param widget FootnoteWidget  what the buttons act on
---@param side number  margin left and right of the sheet's text, in pixels
---@return Widget
local function buildHeader(widget, side)
    local screen_width, height = Screen:getWidth(), scale(HEADER_HEIGHT)
    local go_button = Kit.Tap:new({
        hint = _("Go to note"),
        callback = function() widget:onFollow() end,
        Kit.box(
            scale(112),
            height,
            HorizontalGroup:new({
                align = "center",
                Kit.text(_("Go to note"), 15, { bold = true }),
                Kit.gap(5),
                Kit.icon("goto", 17),
            })
        ),
    })
    local close_button = Kit.iconButton(
        "close",
        _("Close"),
        function() widget:onClose() end,
        { size = 20, h = HEADER_HEIGHT }
    )
    local title = note_marker and (_("Note") .. " " .. note_marker) or _("Note")
    return OverlapGroup:new({
        dimen = Geom:new({ w = screen_width, h = height }),
        LeftContainer:new({
            dimen = Geom:new({ w = screen_width, h = height }),
            HorizontalGroup:new({
                HorizontalSpan:new({ width = side }),
                Kit.text(title, 15, { color = Kit.GREY }),
            }),
        }),
        RightContainer:new({
            dimen = Geom:new({ w = screen_width, h = height }),
            HorizontalGroup:new({
                align = "center",
                go_button,
                Kit.vline(20),
                close_button,
                -- the cross is 20 wide in a button of 46: with its empty 13 at the right, it ends where the text ends
                HorizontalSpan:new({ width = math.max(0, side - scale(13)) }),
            }),
        }),
    })
end

---Builds the note's text. It ends at the right margin; the scroll bar has its place in the margin.
---@param widget FootnoteWidget
---@param html string  from cleanNote()
---@param side number  margin left and right of the text, in pixels
---@return ScrollHtmlWidget  a good third of the screen high, even if the note is shorter
local function buildText(widget, html, side)
    local alignment = G_reader_settings:nilOrTrue("footnote_popup_justify") and "justify" or "left"
    local scroll_bar_width, scroll_bar_gap = scale(3), scale(12)
    return ScrollHtmlWidget:new({
        html_body = html,
        is_xhtml = true,
        css = Kit.fontCss(widget.doc_font_name) .. CSS:format(alignment),
        default_font_size = noteFontSize(widget.doc_font_size),
        width = Screen:getWidth() - 2 * side + scroll_bar_gap + scroll_bar_width,
        height = math.floor(Screen:getHeight() * 0.36),
        scroll_bar_width = scroll_bar_width,
        text_scroll_span = scroll_bar_gap,
        dialog = widget.dialog,
        highlight_text_selection = true,
    })
end

---Puts our sheet into KOReader's popup, in place of what its own init() built. An error leaves the popup half changed: see below.
---@param self FootnoteWidget
local function buildSheet(self)
    local screen_width = Screen:getWidth()
    self.width = screen_width
    local html = cleanNote(self.html, note_marker)
    local side = math.max(scale(18), math.min(self.doc_margins.left, scale(40))) -- the book's margin, within reason
    self.htmlwidget = buildText(self, html, side)

    local text = HorizontalGroup:new({ HorizontalSpan:new({ width = side }), self.htmlwidget })
    local short_height = self.htmlwidget:getSinglePageHeight() -- nil if the note has to scroll
    if short_height then -- the sheet is only as high as the text, although the text's widget is higher
        text = require("ui/widget/container/widgetcontainer"):new({
            dimen = Geom:new({ w = screen_width, h = short_height }),
            text,
        })
        function text:getSize() return self.dimen end
    end
    self.container = Kit.Sheet:new({
        VerticalGroup:new({
            align = "left",
            Kit.vgap(5),
            buildHeader(self, side),
            Kit.vgap(1),
            text,
            Kit.vgap(short_height and 18 or 12),
        }),
    })

    -- If the sheet can't be drawn, close it. The next note opens in KOReader's own popup.
    local widget, paint = self, self.container.paintTo
    function self.container:paintTo(...)
        if widget.broken or Kit.try("footnote", paint, self, ...) then
            return
        end
        widget.broken = true
        require("ui/uimanager"):nextTick(function() widget:onClose() end)
    end
    self.height = self.container:getSize().h -- KOReader hands it on when the popup closes
    self[1] = BottomContainer:new({ dimen = Screen:getSize(), self.container })
    self.html = html
end

local originalInit = FootnoteWidget.init
---Replaces KOReader's function, which builds the popup: lets it do so, for its gestures and keys, and then puts our sheet in.
---If that fails, KOReader's popup stays as it was built.
function FootnoteWidget:init()
    originalInit(self)
    if Kit.on("footnote") then
        local container, frame, text, height = self[1], self.container, self.htmlwidget, self.height
        if Kit.try("footnote", buildSheet, self) then
            if text and text.free then
                text:free()
            end
        else
            self[1], self.container, self.htmlwidget, self.height = container, frame, text, height
        end
    end
end
