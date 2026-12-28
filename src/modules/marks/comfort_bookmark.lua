-- Bookmarks: a coloured flag or ribbon instead of KOReader's folded corner.
--
--            flag                     ribbon
--   ┌──────────────────┐      ┌──────────────────┐
--   │                  │      │               ██ │   both stay in the margin, clear of the text
--   │  First line   ▀██│      │  First line   ██ │
--   │  of the page  ▄██│      │  of the page  ▀▀ │
--
-- Tap the corner of the page to add or remove a bookmark, as in KOReader; tap the mark itself to change its colour. A bookmark
-- without a colour, made before Comfort or while this part was off, is drawn black.
--
-- The colour is `comfort_color` in KOReader's own bookmark, a KOReader colour id like "orange".
local Kit = require("src/shared/comfort_kit")
local Blitbuffer = require("ffi/blitbuffer")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ReaderBookmark = require("apps/reader/modules/readerbookmark")
local ReaderDogear = require("apps/reader/modules/readerdogear")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local _ = require("gettext")
local scale = Kit.scale

---@class BookmarkMark
local Mark = {}
Kit.needs(
    "bookmark",
    ReaderBookmark,
    "ReaderBookmark",
    "toggleBookmark",
    "onToggleBookmark",
    "getDogearBookmarkIndex",
    "getCurrentPageNumber"
)
Kit.needs("bookmark", ReaderDogear, "ReaderDogear", "paintTo", "getRefreshRegion")

---The bookmark on the open page.
---@param ui ReaderUI
---@return table? bookmark  KOReader's annotation, not a copy; nil if the page has none
---@return number? index    its place in `ui.annotation.annotations`
local function current(ui)
    local index = ui.bookmark:getDogearBookmarkIndex(ui.bookmark:getCurrentPageNumber())
    return index and ui.annotation.annotations[index], index
end

-- ============================================================================
-- CORE: Where the mark goes, and how large it is
--
-- Always in the right margin, and narrower where the margin is narrow: it should never reach the text, as long as the margin leaves
-- room for the smallest mark. The flag hangs on the edge of the screen beside the first line, below the header. The ribbon hangs from the top.
-- ============================================================================

---@param ui ReaderUI
---@return Geom mark     in pixels on the screen
---@return string style  the reader's choice in Comfort's options: "flag" or "ribbon"
local function region(ui)
    -- books with fixed pages (PDF) have no margins that KOReader knows of: take usual ones
    local margins = ui.rolling and ui.document:getPageMargins() or { right = scale(26), top = scale(40) }
    local style = Kit.get("mark_style", "flag")
    local screen_width, room = Screen:getWidth(), margins.right - scale(5) -- never reach the text
    if style == "ribbon" then
        local width = math.max(scale(12), math.min(scale(17), room))
        local gap_right = math.max(scale(4), math.floor((margins.right - width) / 2)) -- in the middle of the margin
        return Geom:new({ x = screen_width - width - gap_right, y = 0, w = width, h = scale(34) }), style
    end
    local width = math.max(scale(14), math.min(scale(27), room))
    local top = math.max(margins.top, scale(24)) + scale(3)
    return Geom:new({ x = screen_width - width, y = top, w = width, h = scale(17) }), style
end

---Paints a rectangle in a grey or in a real colour. One without width or height is left out.
---@param bb BlitBuffer
---@param x number
---@param y number
---@param w number
---@param h number
---@param color Color
local function fill(bb, x, y, w, h, color)
    if w <= 0 or h <= 0 then
        return
    end
    if Blitbuffer.isColor8(color) then
        bb:paintRect(x, y, w, h, color)
    else
        bb:paintRectRGB32(x, y, w, h, color)
    end
end

---Paints the mark: a strip with a V cut out of its free end, which is the left end of a flag and the lower end of a ribbon.
---It is made of lines one pixel thick along the strip, each shorter the nearer it is to the middle:
---
---    ▬▬▬▬▬▬▬▬▬▬
---       ▬▬▬▬▬▬▬
---          ▬▬▬▬   the middle line has the deepest cut
---       ▬▬▬▬▬▬▬
---    ▬▬▬▬▬▬▬▬▬▬
---@param bb BlitBuffer
---@param mark Geom
---@param style string   "flag" or "ribbon"
---@param inset number   how much smaller to paint it, in pixels: 0 for the black shape, more for the colour inside it
---@param color Color
local function paintMark(bb, mark, style, inset, color)
    local thickness = style == "ribbon" and mark.w or mark.h -- across the strip
    for i = inset, thickness - 1 - inset do
        local from_middle = math.abs(i + 0.5 - thickness / 2)
        local cut = math.floor((thickness / 2 - from_middle) * 0.75)
        -- the cut runs at a slant: more than the inset is needed for a black edge as thick as on the long sides
        local shortened = cut + math.floor(inset * 1.6)
        if style == "ribbon" then
            fill(bb, mark.x + i, mark.y, 1, mark.h - shortened, color)
        else
            fill(bb, mark.x + shortened, mark.y + i, mark.w - shortened, 1, color)
        end
    end
end

local originalPaint = ReaderDogear.paintTo
---Replaces KOReader's function, which draws the folded corner on a page with a bookmark: draws our mark instead.
---@param bb BlitBuffer
---@param x number
---@param y number
function ReaderDogear:paintTo(bb, x, y)
    local ok = Kit.on("bookmark")
        and Kit.try("bookmark", function()
            local mark, style = region(self.ui)
            local bookmark = current(self.ui)
            local slot = bookmark and bookmark.comfort_color
            local color = slot and self.ui.highlight:getHighlightColor(slot)
            paintMark(bb, mark, style, 0, Kit.BLACK)
            if color then
                paintMark(bb, mark, style, scale(1), color)
            end
            self.comfort_region = mark
        end)
    if not ok then
        self.comfort_region = nil
        originalPaint(self, bb, x, y)
    end
end

local originalRegion = ReaderDogear.getRefreshRegion
---Replaces KOReader's function, which says what to redraw when a bookmark comes or goes: the place of our mark.
---@return Geom
function ReaderDogear:getRefreshRegion()
    if Kit.on("bookmark") then
        local ok, mark = Kit.try("bookmark", region, self.ui)
        if ok then
            return mark
        end
    end
    return originalRegion(self)
end

local originalToggle = ReaderBookmark.toggleBookmark
---Replaces KOReader's function, which adds or removes a bookmark: gives a new one the colour that was chosen last.
---@param pageno? number  another page than the open one, for example from the page browser; that bookmark gets no colour
function ReaderBookmark:toggleBookmark(pageno)
    originalToggle(self, pageno)
    if Kit.on("bookmark") and not pageno then
        Kit.try("bookmark", function()
            local bookmark = current(self.ui)
            if bookmark and not bookmark.comfort_color then
                bookmark.comfort_color = Kit.get("mark_color", "orange")
            end
        end)
    end
end

---Opens the card below the mark: a dot for each colour, and the bin. Does nothing if the page has no bookmark.
---A colour goes into the bookmark at once, and the next new bookmark gets it too.
---@param ui ReaderUI
function Mark.menu(ui)
    local bookmark = current(ui)
    if not bookmark then
        return
    end
    local card
    local row = HorizontalGroup:new({ align = "center" })
    for _i, slot in ipairs(Kit.colors) do
        table.insert(
            row,
            Kit.dot(ui.highlight, slot, bookmark.comfort_color == slot, function()
                UIManager:close(card)
                bookmark.comfort_color = slot
                Kit.set("mark_color", slot)
                ui:handleEvent(Event:new("AnnotationsModified", { bookmark }))
                UIManager:setDirty(ui.dialog, "ui", (region(ui)))
            end, _("Gives the bookmark this colour. Your next bookmark gets it too."))
        )
    end
    table.insert(row, Kit.vline())
    table.insert(
        row,
        Kit.iconButton("trash", _("Remove bookmark"), function()
            UIManager:close(card)
            ui.bookmark:onToggleBookmark()
        end)
    )
    local frame, mark = Kit.card(row), region(ui)
    card = Kit.Float:new({
        part = "bookmark",
        frame = frame,
        x = Screen:getWidth() - frame:getSize().w - scale(10),
        y = mark.y + mark.h + scale(8),
    })
    UIManager:show(card)
end

---Makes the mark react to taps and long presses. Call it once for each opened book.
---@param ui ReaderUI
function Mark.setup(ui)
    ---A touch zone over the corner of the page that only acts on the mark and lets everything else through.
    ---@param gesture_name string
    ---@param act fun(mark: Geom)
    local function zone(gesture_name, act)
        return {
            id = "comfort_mark_" .. gesture_name,
            ges = gesture_name,
            screen_zone = { ratio_x = 0.8, ratio_y = 0, ratio_w = 0.2, ratio_h = 0.25 }, -- parts of the screen, from 0 to 1
            overrides = Kit.allZones(ui),
            handler = function(gesture)
                if not (Kit.on("bookmark") and ui.view.dogear_visible) then
                    return
                end
                local mark, touch = region(ui), gesture.pos
                -- The touch area is larger than the mark, and reaches the right edge of the screen. Above a ribbon, which begins at
                -- the very top, a strip stays free: a tap there still removes the bookmark.
                local touch_top = mark.y == 0 and scale(6) or mark.y - scale(10)
                local touch_bottom = mark.y + mark.h + scale(16)
                if touch.x >= mark.x - scale(12) and touch.y >= touch_top and touch.y <= touch_bottom then
                    act(mark)
                    return true
                end
            end,
        }
    end
    ui:registerTouchZones({
        zone("tap", function() Mark.menu(ui) end),
        zone("hold", function(mark) Kit.explain(_("Bookmark"), nil, mark) end),
    })
end

return Mark
