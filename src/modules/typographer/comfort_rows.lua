-- A list that scrolls up and down, painted straight onto the screen: rows are not widgets, and rows out of sight cost
-- nothing. Each row paints itself and says which parts of it can be tapped. Used by every page of Looks and Type.
--
--   ┌───────────────────────────────────┐
--   │ row `first`                     ┃ │   the row at the top; it is always shown whole
--   │ …                               ┃ │
--   │ …                               │ │   the scroll bar, only if the rows don't all fit
--   │ row `last` (its end may be cut) │ │
--   └───────────────────────────────────┘
--
-- Heights of rows are in design units, places on the screen in pixels. Kit.scale turns the first into the second.
local Kit = require("src/shared/comfort_kit")
local Geom = require("ui/geometry")
local scale = Kit.scale

---A part of a row that does something of its own when touched. It is as high as the row.
---@class RowZone
---@field x number            its left edge on the screen, in pixels
---@field w number            its width in pixels
---@field tapped? fun()       what a tap on it does
---@field held? fun()         what a long press on it does

---One row. Whoever makes a list gives plain tables with the first four fields; Rows.new adds the rest.
---@class Row
---@field h number            height in design units
---@field paint fun(row: Row, bb: BlitBuffer, x: number, y: number, w: number, h: number)
---  draws the row in this rectangle (pixels). It may call `row:text` and `row:zone`
---@field tapped? fun()       what a tap does outside the row's zones
---@field held? fun()         what a long press does outside the row's zones
---@field kept table<string, { look: string, widget: Widget }>  the texts of the row, by slot
---@field zones RowZone[]     filled while painting
---@field y? number           where the row was painted last; nil if it never was
local Row = {}
Row.__index = Row

---A text for the row, laid out once and kept until it says something else or looks different. Call it while painting.
---The font alone is not noticed as a difference: give `name` too if the font of a slot can change.
---@param slot string  which text of the row this is, such as "name" or "value"; one text is kept for each
---@param text string
---@param size number  font size
---@param options? table  as for Kit.text: { bold, color, max_width, face, auto_direction }, and `name` = which font `face`
---  is. `color` may be black, white or one grey: two greys are not told apart
---@return Widget  owned by the row: paint it, but don't free it
function Row:text(slot, text, size, options)
    options = options or {}
    local color = options.color and (options.color == Kit.WHITE and "white" or "grey") or "black"
    -- everything that makes the text look the way it does, in one string to compare
    local look =
        table.concat({ text, size, options.bold and 1 or 0, options.max_width or 0, options.name or "", color }, "\1")
    local kept = self.kept[slot]
    if not kept or kept.look ~= look then
        if kept then
            kept.widget:free()
        end
        kept = { look = look, widget = Kit.text(text, size, options) }
        self.kept[slot] = kept
    end
    return kept.widget
end

---Makes a part of the row react to touch. Call it while painting. Where zones overlap, the one added last wins.
---@param x number  left edge on the screen, in pixels
---@param w number  width in pixels
---@param tapped? fun()
---@param held? fun()  if missing, a long press here does what it does on the rest of the row
function Row:zone(x, w, tapped, held) self.zones[#self.zones + 1] = { x = x, w = w, tapped = tapped, held = held } end

---Frees the kept texts. The row can still be painted afterwards; it then makes them again.
function Row:free()
    for _slot, kept in pairs(self.kept) do
        kept.widget:free()
    end
    self.kept = {}
end

---The list.
---@class Rows
---@field rows Row[]
---@field region Geom         where the list is on the screen
---@field first number        index of the row at the top. Set it to scroll, then paint; keep it within `clamp`
---@field last number         index of the last row that was painted; `first` - 1 before the first painting
---@field max_first number    the highest value for `first`: the end of the list is then at the bottom of the region
local Rows = {}
Rows.__index = Rows

---Makes a list. Nothing is painted yet.
---@param rows Row[]  plain tables with `h`, `paint` and perhaps `tapped` and `held`. They become the list's own
---@param region Geom  where the list goes on the screen, in pixels
---@param first? number  which row to start at (default 1); moved into the possible range
---@return Rows
function Rows.new(rows, region, first)
    for _i, row in ipairs(rows) do
        if getmetatable(row) ~= Row then
            row.kept = {}
            setmetatable(row, Row)
        end
        row.zones = {}
    end
    local list = setmetatable({ rows = rows, region = region }, Rows)
    -- Fill the region from the bottom up with the last rows. The first of those that still fit is the last row that can
    -- be at the top without leaving a hole below.
    local room, above = region.h, #rows
    while above > 0 and room >= scale(rows[above].h) do
        room, above = room - scale(rows[above].h), above - 1
    end
    list.max_first = math.min(above + 1, math.max(1, #rows))
    list.first = list:clamp(first or 1)
    list.last = list.first - 1 -- nothing is painted yet
    return list
end

---The nearest row that can be at the top.
---@param first number  any index, also one outside the list
---@return number first  from 1 to `max_first`
function Rows:clamp(first) return math.max(1, math.min(first, self.max_first)) end

---Whether there is more than fits in the region.
---@return boolean
function Rows:scrolls() return self.max_first > 1 end

---Paints the rows in view and the scroll bar, and notes where each row is, for touches. The last row may stick out below
---the region: whoever calls this paints over that.
---@param bb BlitBuffer  what to draw on
function Rows:paint(bb)
    local region = self.region
    bb:paintRect(region.x, region.y, region.w, region.h, Kit.WHITE)
    local y, bottom = region.y, region.y + region.h
    self.last = self.first
    for i = self.first, #self.rows do
        local row = self.rows[i]
        local h = scale(row.h)
        if y >= bottom then
            break
        end
        row.y, row.zones = y, {}
        row:paint(bb, region.x, y, region.w, h)
        y, self.last = y + h, i
    end
    if self:scrolls() then
        -- the thumb is as long as the share of the rows in view, but never too short to grab
        local thumb_height = math.max(scale(36), math.floor(region.h * (self.last - self.first + 1) / #self.rows))
        local thumb_top = math.floor((region.h - thumb_height) * (self.first - 1) / (self.max_first - 1))
        local thumb_left = region.x + region.w - scale(12)
        -- a thin line from top to bottom, and the thumb centred on it
        bb:paintRect(thumb_left + scale(2), region.y, scale(1), region.h, Kit.HAIR)
        bb:paintRoundedRect(thumb_left, region.y + thumb_top, scale(5), thumb_height, Kit.BLACK, scale(2))
    end
end

---Whether a touch is inside the list.
---@param pos { x: number, y: number }  a place on the screen, in pixels
---@return boolean
function Rows:contains(pos)
    local region = self.region
    return pos.x >= region.x and pos.x < region.x + region.w and pos.y >= region.y and pos.y < region.y + region.h
end

-- ============================================================================
-- CORE: What a touch on the list hits
--
-- First the row, by its height on the screen. Then its zones, from the last one painted to the first, and at the end the
-- row itself. To change what a touch does when parts overlap, or when it lands between them, start here.
-- ============================================================================

---The row at a place, and what it does there. Only knows rows that have been painted.
---@param pos { x: number, y: number }  a place on the screen, in pixels
---@param which "tapped"|"held"  the kind of touch
---@return Row? row  nil outside the list and below its last row
---@return fun()? act  what to call; nil if nothing happens there
function Rows:at(pos, which)
    if not self:contains(pos) then
        return
    end
    for i = self.first, self.last do
        local row = self.rows[i]
        if pos.y >= row.y and pos.y < row.y + scale(row.h) then
            for zone_number = #row.zones, 1, -1 do
                local zone = row.zones[zone_number]
                if zone[which] and pos.x >= zone.x and pos.x < zone.x + zone.w then
                    return row, zone[which]
                end
            end
            return row, row[which]
        end
    end
end

-- ============================================================================
-- CORE: Which row goes to the top after scrolling
--
-- The list moves by whole rows, never by pixels. Each kind of scrolling has a function that only answers which row should
-- come first; the caller sets `first` and paints. To change how far a drag, a swipe or the scroll bar goes, start here.
-- ============================================================================

---Whether a touch is on the scroll bar. The strip that counts is wider than what is drawn.
---@param pos { x: number, y: number }  a place on the screen, in pixels
---@return boolean
function Rows:onGrip(pos)
    return self:scrolls() and self:contains(pos) and pos.x >= self.region.x + self.region.w - scale(24)
end

---The row for a finger on the scroll bar: the top of the region is the start of the list, its bottom the end.
---@param pos { x: number, y: number }  a place on the screen, in pixels; may be above or below the list
---@return number first
function Rows:firstAt(pos)
    local ratio = (pos.y - self.region.y) / self.region.h
    return self:clamp(math.floor(ratio * (self.max_first - 1) + 1.5)) -- 1 for the first row, 0.5 to round
end

---The row for a finger that drags the list itself. A row counts as passed when the finger has moved over half of it.
---@param first number  the row that was at the top when the drag began
---@param distance number  how far the finger moved since then, in pixels; negative = up, which goes on in the list
---@return number first
function Rows:dragged(first, distance)
    local i = first
    while distance < 0 and i < self.max_first and -distance > scale(self.rows[i].h) / 2 do
        distance, i = distance + scale(self.rows[i].h), i + 1
    end
    while distance > 0 and i > 1 and distance > scale(self.rows[i - 1].h) / 2 do
        distance, i = distance - scale(self.rows[i - 1].h), i - 1
    end
    return self:clamp(i)
end

---The row for going one screen on or back. Going on, the last row in view comes first next time, as it may have been cut
---off. Going on needs a painted list.
---@param direction number  above 0 = on, else back
---@return number first
function Rows:page(direction)
    if direction > 0 then
        return self:clamp(math.max(self.first + 1, self.last))
    end
    local room, i = self.region.h, self.first
    while i > 1 and room >= scale(self.rows[i - 1].h) do
        room, i = room - scale(self.rows[i - 1].h), i - 1
    end
    return self:clamp(i)
end

-- ---- the rest ------------------------------------------------------------

---Where a row is on the screen, for refreshing only that part.
---@param row Row
---@return Geom? area  where it was painted last, even if it is out of view now; nil if it never was painted
function Rows:areaOf(row)
    if row.y then
        return Geom:new({ x = self.region.x, y = row.y, w = self.region.w, h = scale(row.h) })
    end
end

---Frees the texts of all rows. Call it when the list is no longer shown.
function Rows:free()
    for _i, row in ipairs(self.rows) do
        row:free()
    end
end

return Rows
