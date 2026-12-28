-- A list that scrolls up and down, painted straight onto the screen: rows are not widgets, and rows out of sight cost
-- nothing. Each row paints itself and says which parts of it can be tapped. Used by every page of Looks and Type.
--
-- A row: { h = height in units, paint = function(row, bb, x, y, w, h) }. While painting it may call
--   row:text(slot, text, size, opt)     a text, laid out once and kept until it says something else
--   row:zone(x, w, tapped, held)        a part that can be tapped or held; the last one painted wins
--   row.tapped, row.held                for the rest of the row
local K = require("comfort_kit")
local Geom = require("ui/geometry")
local S = K.S

local Row = {}
Row.__index = Row
function Row:text(slot, text, size, opt)
    opt = opt or {}
    local color = opt.color and (opt.color == K.WHITE and "white" or "grey") or "black"
    local look = table.concat({ text, size, opt.bold and 1 or 0, opt.max_width or 0, opt.name or "", color }, "\1")
    local kept = self.kept[slot]
    if not kept or kept.look ~= look then
        if kept then
            kept.widget:free()
        end
        kept = { look = look, widget = K.text(text, size, opt) }
        self.kept[slot] = kept
    end
    return kept.widget
end
function Row:zone(x, w, tapped, held) self.zones[#self.zones + 1] = { x = x, w = w, tapped = tapped, held = held } end
function Row:free()
    for _slot, kept in pairs(self.kept) do
        kept.widget:free()
    end
    self.kept = {}
end

local Rows = {}
Rows.__index = Rows

-- rows = plain tables as above; region = where the list is on the screen
function Rows.new(rows, region, first)
    for _i, row in ipairs(rows) do
        if getmetatable(row) ~= Row then
            row.kept = {}
            setmetatable(row, Row)
        end
        row.zones = {}
    end
    local list = setmetatable({ rows = rows, region = region }, Rows)
    -- the last row that can be at the top without leaving a hole below
    local room, last = region.h, #rows
    while last > 0 and room >= S(rows[last].h) do
        room, last = room - S(rows[last].h), last - 1
    end
    list.max_first = math.min(last + 1, math.max(1, #rows))
    list.first = list:clamp(first or 1)
    list.last = list.first - 1 -- nothing is painted yet
    return list
end
function Rows:clamp(first) return math.max(1, math.min(first, self.max_first)) end
function Rows:scrolls() return self.max_first > 1 end

function Rows:paint(bb)
    local region = self.region
    bb:paintRect(region.x, region.y, region.w, region.h, K.WHITE)
    local y, bottom = region.y, region.y + region.h
    self.last = self.first
    for i = self.first, #self.rows do
        local row = self.rows[i]
        local h = S(row.h)
        if y >= bottom then
            break
        end
        row.y, row.zones = y, {}
        row:paint(bb, region.x, y, region.w, h)
        y, self.last = y + h, i
    end
    if self:scrolls() then
        local thumb = math.max(S(36), math.floor(region.h * (self.last - self.first + 1) / #self.rows))
        local at = math.floor((region.h - thumb) * (self.first - 1) / (self.max_first - 1))
        local x = region.x + region.w - S(12)
        bb:paintRect(x + S(2), region.y, S(1), region.h, K.HAIR)
        bb:paintRoundedRect(x, region.y + at, S(5), thumb, K.BLACK, S(2))
    end
end

function Rows:contains(pos)
    local r = self.region
    return pos.x >= r.x and pos.x < r.x + r.w and pos.y >= r.y and pos.y < r.y + r.h
end
-- The row at a place, and the function for it: which = "tapped" or "held".
function Rows:at(pos, which)
    if not self:contains(pos) then
        return
    end
    for i = self.first, self.last do
        local row = self.rows[i]
        if pos.y >= row.y and pos.y < row.y + S(row.h) then
            for n = #row.zones, 1, -1 do
                local zone = row.zones[n]
                if zone[which] and pos.x >= zone.x and pos.x < zone.x + zone.w then
                    return row, zone[which]
                end
            end
            return row, row[which]
        end
    end
end
function Rows:onGrip(pos)
    return self:scrolls() and self:contains(pos) and pos.x >= self.region.x + self.region.w - S(24)
end
function Rows:firstAt(pos)
    local ratio = (pos.y - self.region.y) / self.region.h
    return self:clamp(math.floor(ratio * (self.max_first - 1) + 1.5))
end
-- The row to put at the top after the finger moved `dy` from where row `first` was at the top.
function Rows:dragged(first, dy)
    local i = first
    while dy < 0 and i < self.max_first and -dy > S(self.rows[i].h) / 2 do
        dy, i = dy + S(self.rows[i].h), i + 1
    end
    while dy > 0 and i > 1 and dy > S(self.rows[i - 1].h) / 2 do
        dy, i = dy - S(self.rows[i - 1].h), i - 1
    end
    return self:clamp(i)
end
-- One screen on or back; the row that was cut off comes first next time.
function Rows:page(direction)
    if direction > 0 then
        return self:clamp(math.max(self.first + 1, self.last))
    end
    local room, i = self.region.h, self.first
    while i > 1 and room >= S(self.rows[i - 1].h) do
        room, i = room - S(self.rows[i - 1].h), i - 1
    end
    return self:clamp(i)
end
function Rows:areaOf(row)
    if row.y then
        return Geom:new({ x = self.region.x, y = row.y, w = self.region.w, h = S(row.h) })
    end
end
function Rows:free()
    for _i, row in ipairs(self.rows) do
        row:free()
    end
end

return Rows
