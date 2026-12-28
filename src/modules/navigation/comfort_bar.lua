-- Reading bar: tap the top or bottom of the page for icons above and the place in the book below.
--
--   ┌───────────────────────────┐
--   │ ⌂         ☰  ▤  ⌕  Aa  ☼ …│   library; contents, list, search, text, light; KOReader's menu
--   ├───────────────────────────┤
--   │      the page itself      │   stays as it is; a tap on it closes the bar
--   ├───────────────────────────┤
--   │ Chapter      3 pages left │
--   │ ▬▬▬ ▬▬▬▬▬▬█▬▬▬ ▬▬ ▬▬▬▬▬▬▬ │   the chapters of the book; a touch leads to the scrubber
--   │ Page 48 of 600 · 8%  Part │
--   └───────────────────────────┘
--
-- The row of icons stays on the contents and the list too, so each is one tap from the other.
-- KOReader's own menu is behind "…", and a swipe down from the top still opens it directly.
local Kit = require("src/shared/comfort_kit")
local Outline = require("src/utils/comfort_outline")
local Scrub = require("src/modules/navigation/comfort_scrub")
local Device = require("device")
local Event = require("ui/event")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local ReaderConfig = require("apps/reader/modules/readerconfig")
local ReaderMenu = require("apps/reader/modules/readermenu")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local scale = Kit.scale

Kit.needs("bar", ReaderMenu, "ReaderMenu", "onTapShowMenu", "onShowMenu")
Kit.needs("bar", ReaderConfig, "ReaderConfig", "onTapShowConfigMenu", "onShowConfigMenu")

---@class ReadingBar
local Bar = {}

-- Sizes in design units
local HEIGHT = 62 -- of the row of icons
local EDGE = 10 -- margin left and right of it
local CELL = 66 -- width of the touch area of an icon, where there is room
local ICON = 29

-- ---- icons -------------------------------------------------------------

---@class BarItem
---@field id string                 the name that a screen passes to Bar.icons() to have this icon lit
---@field icon? string              file name in icons/, without ".svg"; there must be one with "_lit" too if a screen lights it.
---                                 Without it, the letters "Aa" are shown
---@field name string               what a long press says
---@field shown? fun(): boolean     whether this device has a use for it; always shown if missing
---@field open fun(ui: ReaderUI)    what a tap does

-- ============================================================================
-- CORE: Which icons there are, and what each one opens
--
-- In the order in which they stand on the bar. An event is used rather than a call where KOReader has one, so that other plugins can
-- answer too. A new icon needs an entry here, a file in icons/ and a line in comfort_help.lua under its name. The last icon, KOReader's
-- menu or the cross, and the library at the left are made in Bar.icons().
-- ============================================================================

---@type BarItem[]
local ITEMS = {
    { id = "contents", icon = "contents", name = _("Contents"), open = function(ui) ui.toc:onShowToc() end },
    {
        id = "list",
        icon = "marker",
        name = _("Highlights and bookmarks"),
        open = function(ui) ui.bookmark:onShowBookmark() end,
    },
    {
        id = "search",
        icon = "search",
        name = _("Search the book"),
        open = function(ui) ui.search:onShowFulltextSearchInput() end,
    },
    {
        id = "text",
        name = _("Text and page"),
        open = function(ui)
            ui:handleEvent(
                Event:new(ui.rolling and Kit.typographer and Kit.on("type") and "ComfortType" or "ShowConfigMenu")
            )
        end,
    },
    {
        id = "light",
        icon = "light",
        name = _("Light"),
        shown = function() return Device:hasFrontlight() end,
        open = function(ui) ui:handleEvent(Event:new("ShowFlDialog")) end,
    },
}

---The picture of one item.
---@class ItemFace
---@field ui ReaderUI
---@field item BarItem
---@field lit boolean    the reader is on that screen: white on a black tile
---@field width number   of the touch area, in pixels
local Face = Widget:extend({ lit = false })

---KOReader calls this from new().
function Face:init()
    if self.item.icon then
        self.picture = Kit.icon(self.item.icon .. (self.lit and "_lit" or ""), ICON)
    else -- the one icon that is best said in letters, and in the book's own
        self.picture = Kit.text("Aa", 25, { face = Kit.book(self.ui, 25), bold = true })
    end
end

---@return Geom size  in pixels
function Face:getSize() return Geom:new({ w = self.width, h = scale(HEIGHT) }) end

---KOReader calls this when the picture is no longer needed.
function Face:free() self.picture:free() end

---KOReader calls this to draw the picture.
---@param bb BlitBuffer
---@param x number
---@param y number
function Face:paintTo(bb, x, y)
    self.dimen = Geom:new({ x = x, y = y, w = self.width, h = scale(HEIGHT) })
    if self.lit then -- the black tile, in the middle of the touch area
        local tile_width, tile_height = scale(52), scale(46)
        local tile_x = x + math.floor((self.width - tile_width) / 2)
        local tile_y = y + math.floor((scale(HEIGHT) - tile_height) / 2)
        bb:paintRoundedRect(tile_x, tile_y, tile_width, tile_height, Kit.BLACK, scale(11))
    end
    local size = self.picture:getSize()
    local picture_x = x + math.floor((self.width - size.w) / 2)
    local picture_y = y + math.floor((scale(HEIGHT) - size.h) / 2)
    self.picture:paintTo(bb, picture_x, picture_y)
    if self.item.id == "list" then -- the line under the marker, in the colour used last, with a black outline
        local color = self.ui.highlight:getHighlightColor(Kit.get("last_color") or "yellow")
        local line_x, line_y = picture_x + scale(3), picture_y + size.h - scale(7)
        local line_width, line_height = size.w - 2 * scale(3), scale(6)
        local outline = scale(1)
        bb:paintRect(line_x, line_y, line_width, line_height, Kit.BLACK)
        Kit.fill(bb, line_x + outline, line_y + outline, line_width - 2 * outline, line_height - 2 * outline, color)
    end
end

---The row of icons, for the top of a screen, with a line below it.
---@param ui ReaderUI
---@param current? string  the id of the item whose screen this is ("contents", "list"): its icon is lit, and a cross takes the place
---                        of "…". nil on the reading bar itself
---@param leave fun(going: boolean)  must close the screen the row is on. It is called before anything opens; `going` = another
---                        screen follows, false = back to the page
---@return Widget? row  as wide as the screen; nil if the part is off or fails, and then the screen needs a header of its own
function Bar.icons(ui, current, leave)
    if not Kit.on("bar") then
        return
    end
    local ok, row = Kit.try("bar", function()
        local screen_width = Screen:getWidth()
        local shown_items = {}
        for _i, item in ipairs(ITEMS) do
            if not item.shown or item.shown() then
                shown_items[#shown_items + 1] = item
            end
        end
        -- as wide as looks good, narrower where they don't all fit; + 2 for the library and the last icon
        local cell_width = math.min(scale(CELL), math.floor((screen_width - 2 * scale(EDGE)) / (#shown_items + 2)))

        -- at the right: the items, then the cross or KOReader's menu
        local right_group = HorizontalGroup:new({ align = "center" })
        for _i, item in ipairs(shown_items) do
            local lit = item.id == current
            table.insert(
                right_group,
                Kit.Tap:new({
                    hint = item.name,
                    help = lit and _("You are here. Tap to go back to your page.") or nil,
                    callback = function()
                        leave(not lit)
                        if not lit then
                            item.open(ui)
                        end
                    end,
                    Face:new({ ui = ui, item = item, lit = lit, width = cell_width }),
                })
            )
        end
        local button_size = { w = cell_width / scale(1), h = HEIGHT, size = ICON - 2 } -- iconButton() wants design units
        table.insert(
            right_group,
            current and Kit.iconButton("close", _("Back to your page"), function() leave(false) end, button_size)
                or Kit.iconButton("more", _("KOReader's menu"), function()
                    leave(true)
                    ui.menu:onShowMenu()
                end, button_size)
        )
        table.insert(right_group, Kit.gap(EDGE))

        -- at the left: the library
        local library = Kit.iconButton("library", _("Library"), function()
            leave(true)
            UIManager:nextTick(function() ui:handleEvent(Event:new("Home")) end)
        end, button_size)
        return VerticalGroup:new({
            align = "left",
            Kit.line(screen_width, HEIGHT, HorizontalGroup:new({ Kit.gap(EDGE), library }), right_group),
            LineWidget:new({ background = Kit.BLACK, dimen = Geom:new({ w = screen_width, h = scale(1.5) }) }),
        })
    end)
    return ok and row or nil
end

-- ---- your place --------------------------------------------------------

---Builds the lower strip: chapter and what is left of it, the bar of chapters, page and percentage.
---@param ui ReaderUI
---@return Widget strip    as wide as the screen
---@return ChapterBar bar  the bar in it, to ask it for pages
local function buildPlace(ui)
    local screen_width = Screen:getWidth()
    local width = screen_width - 2 * scale(Scrub.SIDE)
    local page, total = ui:getCurrentPage(), ui.document:getPageCount()

    -- first line: "IX   It was past one o'clock…" and at the right how much of the chapter is left
    local outline = Outline.of(ui)
    local i = outline:at(page)
    local node = i and outline.nodes[i]
    local pages_left = (node and node.last or total) - page
    local note = pages_left == 0 and (node and _("Last page of the chapter") or _("Last page"))
        or pages_left == 1 and _("1 page left")
        or T(_("%1 pages left"), pages_left)
    local note_widget = Kit.text(note, 15, { color = Kit.GREY })
    local title = node and node.title ~= "" and node.title or (ui.doc_props or {}).display_title or ""
    local opening = node and outline:opening(ui, i)
    local title_widget = Kit.text(opening and title .. "   " .. opening or title, 20, {
        face = Kit.book(ui, 20),
        bold = true,
        max_width = width - note_widget:getSize().w - scale(16),
    })

    -- the bar: the same as in the scrubber, so that a drag can start here and go on there
    local range = Scrub.rangeFor(ui, page, total)
    local bar = Scrub.Bar:new({
        width = width,
        height = scale(Kit.CELL),
        first = range.first,
        last = range.last,
        starts = range.starts,
        page = page,
        marks = Kit.marksWithin(Kit.marks(ui), range.first, range.last),
    })

    -- last line: "Page 48 of 600  ·  8%", and at the right the part of the book if the bar covers only that
    local where = T(_("Page %1 of %2"), Kit.pageLabel(ui, page), Kit.pageLabel(ui, total))
    local percent = math.floor(page / total * 100 + 0.5) .. "%"
    local last_line = Kit.line(
        width,
        24,
        Kit.text(where .. "  ·  " .. percent, 14, { color = Kit.GREY }),
        range.title and Kit.text(range.title, 14, { color = Kit.GREY, max_width = math.floor(width * 0.5) })
    )

    local rows = VerticalGroup:new({
        align = "left",
        Kit.vgap(12),
        Kit.line(width, 30, title_widget, note_widget),
        bar,
        last_line,
        Kit.vgap(12),
    })
    local strip = VerticalGroup:new({
        align = "left",
        LineWidget:new({ background = Kit.BLACK, dimen = Geom:new({ w = screen_width, h = scale(1.5) }) }),
        Kit.box(screen_width, rows:getSize().h, rows),
    })
    return strip, bar
end

-- ---- window ------------------------------------------------------------

---The two strips. Pass only `ui`.
---@class ReadingBarWindow
---@field ui ReaderUI
---@field bar ChapterBar
---@field top Widget
---@field bottom Widget
---@field top_region Geom      where the upper strip is
---@field bottom_region Geom   where the lower strip is
---@field held? boolean        a finger is resting on the bar of chapters
local Window = InputContainer:extend({ name = "comfort_bar" })

---Puts something on white, so that the page doesn't show through.
---@param child Widget
---@return Widget
local function white(child)
    return FrameContainer:new({ background = Kit.WHITE, bordersize = 0, padding = 0, margin = 0, child })
end

---KOReader calls this from new(). Without icons it raises an error, so that KOReader's own menu opens instead: see the end of this file.
function Window:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = {}
    -- "BarTap" makes KOReader call onBarTap, and so on
    for name, gesture_name in pairs({
        Tap = "tap",
        Swipe = "swipe",
        Pan = "pan",
        Hold = "hold",
        HoldPan = "hold_pan",
        HoldRelease = "hold_release",
    }) do
        self.ges_events["Bar" .. name] = { GestureRange:new({ ges = gesture_name, range = self.dimen }) }
    end
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    local icons = Bar.icons(self.ui, nil, function() self:onClose() end)
    if not icons then
        error("no icons: " .. tostring(Kit.off.bar))
    end
    local below
    below, self.bar = buildPlace(self.ui)
    self.top, self.bottom = white(icons), white(below)
    self[1], self[2] = self.top, self.bottom
    local top_size, bottom_size = self.top:getSize(), self.bottom:getSize()
    self.top_region = Geom:new({ x = 0, y = 0, w = top_size.w, h = top_size.h })
    self.bottom_region = Geom:new({ x = 0, y = self.dimen.h - bottom_size.h, w = bottom_size.w, h = bottom_size.h })
end

---KOReader calls this to draw the two strips.
---@param bb BlitBuffer
---@param x number
---@param y number
function Window:paintTo(bb, x, y)
    self.top:paintTo(bb, x, y)
    self.bottom:paintTo(bb, x, y + self.bottom_region.y)
end
Kit.safePaint(Window, "bar")

---Has only the two strips redrawn: the page between them never flickers.
---@param widget? Window  this window; nil when it has closed and the page shows again
function Window:refresh(widget)
    UIManager:setDirty(widget, "ui", self.top_region)
    UIManager:setDirty(widget, "ui", self.bottom_region)
end

---KOReader calls this when the window opens.
---@return boolean
function Window:onShow()
    self:refresh(self)
    return true
end

---KOReader calls this when the window closes.
function Window:onCloseWidget() self:refresh(nil) end

---The Back key, a tap on the page, or an icon.
---@return boolean
function Window:onClose()
    UIManager:close(self)
    return true
end

---Whether a touch is at the height of the bar of chapters.
---@param pos Geom
---@return boolean?  nil if the bar hasn't been drawn yet
function Window:onBar(pos)
    local bar_region = self.bar.dimen
    return bar_region and pos.y >= bar_region.y and pos.y < bar_region.y + bar_region.h
end

---Closes the reading bar and opens the scrubber at the page that was touched. The book itself doesn't move.
---@param pos Geom
---@param dragging? boolean  the finger is still down and goes on dragging there
---@return boolean
function Window:look(pos, dragging)
    local page = self.bar:pageAt(pos.x)
    self:onClose()
    Scrub.show(self.ui, { page = page, dragging = dragging })
    return true
end

-- KOReader calls the functions below with each touch that no button took. They return true: the page may not react to it.

---On the bar of chapters: the scrubber. On the page: closes. Beside the buttons: nothing.
---@param _args any
---@param gesture Gesture
---@return boolean
function Window:onBarTap(_args, gesture)
    if self:onBar(gesture.pos) then
        return self:look(gesture.pos)
    end
    if gesture.pos:notIntersectWith(self.top_region) and gesture.pos:notIntersectWith(self.bottom_region) then
        return self:onClose()
    end
    return true
end

---A drag that starts on the bar of chapters goes on in the scrubber.
---@param _args any
---@param gesture Gesture
---@return boolean
function Window:onBarPan(_args, gesture)
    if self:onBar(gesture.pos) then
        return self:look(gesture.pos, true)
    end
    return true
end
Window.onBarHoldPan = Window.onBarPan -- the same after the finger rested

---A flick along the bar of chapters leads to the scrubber, and so does a swipe up. Any other swipe closes.
---@param _args any
---@param gesture Gesture
---@return boolean
function Window:onBarSwipe(_args, gesture)
    if self:onBar(gesture.pos) and (gesture.direction == "west" or gesture.direction == "east") then
        return self:look(gesture.end_pos or gesture.pos)
    end
    self:onClose()
    if gesture.direction == "north" then
        Scrub.show(self.ui)
    end
    return true
end

---A finger rests: on the bar of chapters, it is explained when the finger lifts.
---@param _args any
---@param gesture Gesture
---@return boolean
function Window:onBarHold(_args, gesture)
    self.held = self:onBar(gesture.pos)
    return true
end

---@return boolean
function Window:onBarHoldRelease()
    if self.held then
        Kit.explain(_("Chapter bar"), nil, self.bar.dimen)
    end
    self.held = nil
    return true
end

-- ---- opening it --------------------------------------------------------

---Opens the reading bar on top of the page. Raises an error if it can't be built: call it where Kit.replace() or Kit.try() catches that.
---@param ui ReaderUI
---@return boolean
function Bar.show(ui)
    UIManager:show(Window:new({ ui = ui }))
    return true
end

-- ============================================================================
-- CORE: What opens the bar
--
-- KOReader's two tap areas, the top and the bottom of the page. Whoever set KOReader to open its menus by swipe only keeps that: then a
-- tap there does what KOReader does with it. If the bar fails, KOReader's own menu opens, now and until the next start.
-- ============================================================================

for _i, pair in ipairs({ { ReaderMenu, "onTapShowMenu" }, { ReaderConfig, "onTapShowConfigMenu" } }) do
    Kit.replace(pair[1], pair[2], "bar", function(original, module, ...)
        if module.activation_menu == "swipe" then
            return original(module, ...)
        end
        return Bar.show(module.ui)
    end)
end

return Bar
