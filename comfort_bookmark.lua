-- Bookmarks: a coloured page flag instead of the folded corner. It sits in the side margin beside the
-- first lines, clear of the header and of the text. Tap the corner as before to add or remove;
-- tap the flag itself to change its colour. Old bookmarks without a colour are drawn black.
local K = require("comfort_kit")
local Blitbuffer = require("ffi/blitbuffer")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ReaderBookmark = require("apps/reader/modules/readerbookmark")
local ReaderDogear = require("apps/reader/modules/readerdogear")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local _ = require("gettext")
local S = K.S

local Mark = {}
K.needs(
    "bookmark",
    ReaderBookmark,
    "ReaderBookmark",
    "toggleBookmark",
    "onToggleBookmark",
    "getDogearBookmarkIndex",
    "getCurrentPageNumber"
)
K.needs("bookmark", ReaderDogear, "ReaderDogear", "paintTo", "getRefreshRegion")

local function current(ui)
    local i = ui.bookmark:getDogearBookmarkIndex(ui.bookmark:getCurrentPageNumber())
    return i and ui.annotation.annotations[i], i
end

local function region(ui)
    local m = ui.rolling and ui.document:getPageMargins() or { right = S(26), top = S(40) }
    local style = K.get("mark_style", "flag")
    local W, room = Screen:getWidth(), m.right - S(5) -- never reach the text
    if style == "ribbon" then
        local w = math.max(S(12), math.min(S(17), room))
        return Geom:new({ x = W - w - math.max(S(4), math.floor((m.right - w) / 2)), y = 0, w = w, h = S(34) }), style
    end
    local w = math.max(S(14), math.min(S(27), room))
    return Geom:new({ x = W - w, y = math.max(m.top, S(24)) + S(3), w = w, h = S(17) }), style
end

local function fill(bb, x, y, w, h, c)
    if w <= 0 or h <= 0 then
        return
    end
    if Blitbuffer.isColor8(c) then
        bb:paintRect(x, y, w, h, c)
    else
        bb:paintRectRGB32(x, y, w, h, c)
    end
end
-- ribbon end with a V cut, drawn one pixel row (flag) or column (ribbon) at a time
local function shape(bb, r, style, inset, c)
    local across = style == "ribbon" and r.w or r.h
    for i = inset, across - 1 - inset do
        local cut = math.floor((across / 2 - math.abs(i + 0.5 - across / 2)) * 0.75)
        if style == "ribbon" then
            fill(bb, r.x + i, r.y, 1, r.h - cut - math.floor(inset * 1.6), c)
        else
            local d = cut + math.floor(inset * 1.6)
            fill(bb, r.x + d, r.y + i, r.w - d, 1, c)
        end
    end
end

local orig_paint = ReaderDogear.paintTo
function ReaderDogear:paintTo(bb, x, y)
    local ok = K.on("bookmark")
        and K.try("bookmark", function()
            local r, style = region(self.ui)
            local anno = current(self.ui)
            local color = anno and anno.comfort_color and self.ui.highlight:getHighlightColor(anno.comfort_color)
            shape(bb, r, style, 0, K.BLACK)
            if color then
                shape(bb, r, style, S(1), color)
            end
            self.comfort_region = r
        end)
    if not ok then
        self.comfort_region = nil
        orig_paint(self, bb, x, y)
    end
end
local orig_region = ReaderDogear.getRefreshRegion
function ReaderDogear:getRefreshRegion()
    if K.on("bookmark") then
        local ok, r = K.try("bookmark", region, self.ui)
        if ok then
            return r
        end
    end
    return orig_region(self)
end

local orig_toggle = ReaderBookmark.toggleBookmark
function ReaderBookmark:toggleBookmark(pageno)
    orig_toggle(self, pageno)
    if K.on("bookmark") and not pageno then
        K.try("bookmark", function()
            local anno = current(self.ui)
            if anno and not anno.comfort_color then
                anno.comfort_color = K.get("mark_color", "orange")
            end
        end)
    end
end

function Mark.menu(ui)
    local anno = current(ui)
    if not anno then
        return
    end
    local card
    local row = HorizontalGroup:new({ align = "center" })
    for _i, c in ipairs(K.colors) do
        table.insert(
            row,
            K.dot(ui.highlight, c, anno.comfort_color == c, function()
                UIManager:close(card)
                anno.comfort_color = c
                K.set("mark_color", c)
                ui:handleEvent(Event:new("AnnotationsModified", { anno }))
                UIManager:setDirty(ui.dialog, "ui", (region(ui)))
            end, _("Gives the bookmark this colour. Your next bookmark gets it too."))
        )
    end
    table.insert(row, K.vline())
    table.insert(
        row,
        K.iconButton("trash", _("Remove bookmark"), function()
            UIManager:close(card)
            ui.bookmark:onToggleBookmark()
        end)
    )
    local frame, r = K.card(row), region(ui)
    card = K.Float:new({
        part = "bookmark",
        frame = frame,
        x = Screen:getWidth() - frame:getSize().w - S(10),
        y = r.y + r.h + S(8),
    })
    UIManager:show(card)
end

function Mark.setup(ui)
    local function zone(ges, act)
        return {
            id = "comfort_mark_" .. ges,
            ges = ges,
            screen_zone = { ratio_x = 0.8, ratio_y = 0, ratio_w = 0.2, ratio_h = 0.25 },
            overrides = K.allZones(ui),
            handler = function(ges)
                if not (K.on("bookmark") and ui.view.dogear_visible) then
                    return
                end
                local r = region(ui)
                local low = r.y == 0 and S(6) or r.y - S(10)
                if ges.pos.x >= r.x - S(12) and ges.pos.y >= low and ges.pos.y <= r.y + r.h + S(16) then
                    act(r)
                    return true
                end
            end,
        }
    end
    ui:registerTouchZones({
        zone("tap", function() Mark.menu(ui) end),
        zone("hold", function(r) K.explain(_("Bookmark"), nil, r) end),
    })
end

return Mark
