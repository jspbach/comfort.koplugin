-- Footnotes: stock detection and gestures, new bottom sheet with a "Go to note" button.
local K = require("comfort_kit")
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
local S = K.S

K.needs("footnote", FootnoteWidget, "FootnoteWidget", "init", "onFollow", "onClose")
K.needs("footnote", ReaderLink, "ReaderLink", "showAsFootnotePopup")

local label -- marker of the note being opened ("12", "*")
local orig_show = ReaderLink.showAsFootnotePopup
function ReaderLink:showAsFootnotePopup(link, ...)
    label = nil
    pcall(function()
        local t = self.document:getTextFromXPointer(link.from_xpointer or link.a_xpointer)
        t = t and t:gsub("[%s%[%]%(%)]", "")
        if t and t ~= "" and #t <= 6 then
            label = t
        end
    end)
    return orig_show(self, link, ...)
end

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

local orig_init = FootnoteWidget.init
local function init(self)
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.width = W
    local html = self.html:gsub("<br[^>]*>", "<br/>"):gsub("(<[^>]* )[iI][dD]=", "%1data-id=")
    html = html:gsub("<a%s[^>]*>[%s\194\160]*\226\134[\144-\191][^<]*</a>", "") -- "back" arrows make no sense in a sheet
    if label then -- the header already shows the number: drop it from the start of the note
        local a, b, inner = html:find("<a%s[^>]*>(.-)</a>")
        if
            a
            and inner:gsub("<[^>]*>", ""):gsub("[%s%[%]%(%)%.]", "") == label
            and html:sub(1, a - 1):gsub("<[^>]*>", ""):match("^%s*$")
        then
            html = html:sub(1, a - 1) .. html:sub(b + 1):gsub("^[%s%.%)%]:]+", "")
        end
    end
    local size = G_reader_settings:readSetting("footnote_popup_absolute_font_size")
    size = size and S(size)
        or self.doc_font_size + (G_reader_settings:readSetting("footnote_popup_relative_font_size") or -2)
    local side = math.max(S(18), math.min(self.doc_margins.left, S(40)))
    local css = K.fontCss(self.doc_font_name)
        .. CSS:format(G_reader_settings:nilOrTrue("footnote_popup_justify") and "justify" or "left")
    local bar, span = S(3), S(12)
    local function body(h)
        return ScrollHtmlWidget:new({
            html_body = html,
            is_xhtml = true,
            css = css,
            default_font_size = size,
            width = W - 2 * side + bar + span,
            height = h,
            scroll_bar_width = bar,
            text_scroll_span = span,
            dialog = self.dialog,
            highlight_text_selection = true,
        })
    end
    self.htmlwidget = body(math.floor(H * 0.36))

    local go = K.Tap:new({
        hint = _("Go to note"),
        callback = function() self:onFollow() end,
        K.box(
            S(112),
            S(44),
            HorizontalGroup:new({
                align = "center",
                K.text(_("Go to note"), 15, { bold = true }),
                K.gap(5),
                K.icon("goto", 17),
            })
        ),
    })
    local head = OverlapGroup:new({
        dimen = Geom:new({ w = W, h = S(44) }),
        LeftContainer:new({
            dimen = Geom:new({ w = W, h = S(44) }),
            HorizontalGroup:new({
                HorizontalSpan:new({ width = side }),
                K.text(label and (_("Note") .. " " .. label) or _("Note"), 15, { color = K.GREY }),
            }),
        }),
        RightContainer:new({
            dimen = Geom:new({ w = W, h = S(44) }),
            HorizontalGroup:new({
                align = "center",
                go,
                K.vline(20),
                K.iconButton("close", _("Close"), function() self:onClose() end, { size = 20, h = 44 }),
                HorizontalSpan:new({ width = math.max(0, side - S(13)) }),
            }),
        }),
    })
    local content = HorizontalGroup:new({ HorizontalSpan:new({ width = side }), self.htmlwidget })
    local text_h = self.htmlwidget:getSinglePageHeight()
    if text_h then -- short note: only as tall as its text
        content =
            require("ui/widget/container/widgetcontainer"):new({ dimen = Geom:new({ w = W, h = text_h }), content })
        function content:getSize() return self.dimen end
    end
    self.container = K.Sheet:new({
        VerticalGroup:new({ align = "left", K.vgap(5), head, K.vgap(1), content, K.vgap(text_h and 18 or 12) }),
    })
    local widget, paint = self, self.container.paintTo
    function self.container:paintTo(...) -- if it can't draw, close it; the next note opens in KOReader's own popup
        if widget.broken or K.try("footnote", paint, self, ...) then
            return
        end
        widget.broken = true
        require("ui/uimanager"):nextTick(function() widget:onClose() end)
    end
    self.height = self.container:getSize().h
    self[1] = BottomContainer:new({ dimen = Screen:getSize(), self.container })
    self.html = html
end

function FootnoteWidget:init()
    orig_init(self) -- gestures and keys; also the fallback look
    if K.on("footnote") then
        local keep = { self[1], self.container, self.htmlwidget, self.height }
        if K.try("footnote", init, self) then
            if keep[3] and keep[3].free then
                keep[3]:free()
            end
        else
            self[1], self.container, self.htmlwidget, self.height = unpack(keep, 1, 4)
        end
    end
end
