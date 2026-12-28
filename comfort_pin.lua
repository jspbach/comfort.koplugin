-- Return button: the first jump pins the exact spot in the text; it stays through more jumps,
-- page turns and font changes until you use it or dismiss it.
local K = require("comfort_kit")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ReaderLink = require("apps/reader/modules/readerlink")
local ReaderView = require("apps/reader/modules/readerview")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local T = require("ffi/util").template
local _ = require("gettext")
local S = K.S

local Pin = {}
K.needs(
    "pin",
    ReaderLink,
    "ReaderLink",
    "addCurrentLocationToStack",
    "popFromLocationStack",
    "onClearForwardLocationStack"
)
K.needs("pin", ReaderView, "ReaderView", "paintTo")

local function pageOf(ui, loc)
    if loc.xpointer then
        return ui.document:getPageFromXPointer(loc.xpointer)
    end
    return loc[1] and loc[1].page
end

local orig_add = ReaderLink.addCurrentLocationToStack
function ReaderLink:addCurrentLocationToStack(loc)
    local depth = self.location_stack and #self.location_stack
    orig_add(self, loc)
    if K.on("pin") and depth and self.location_stack and not self.comfort_pin then
        self.comfort_pin = { loc = self.location_stack[#self.location_stack], depth = depth }
    end
end
local orig_pop = ReaderLink.popFromLocationStack -- a search that found its hit on this very page undoes its entry
function ReaderLink:popFromLocationStack()
    local r = orig_pop(self)
    if self.comfort_pin and self.location_stack and #self.location_stack <= self.comfort_pin.depth then
        self.comfort_pin = nil
    end
    return r
end

function Pin.label(ui)
    local loc = ui.link.comfort_pin.loc
    local page = pageOf(ui, loc)
    local ok, ref = pcall(function() return ui.annotation:getPageRef(loc.xpointer or page, page) end)
    return ok and ref or page
end

function Pin.goBack(ui)
    local p = ui.link.comfort_pin
    if not p then
        return
    end
    ui.link.comfort_pin = nil
    while #ui.link.location_stack > math.max(0, p.depth) do
        table.remove(ui.link.location_stack)
    end
    ui.link:onClearForwardLocationStack()
    if p.loc.xpointer then
        ui:handleEvent(Event:new("GotoXPointer", p.loc.xpointer, p.loc.marker_xpointer))
    else
        ui:handleEvent(Event:new("RestoreBookLocation", p.loc))
    end
end
function Pin.dismiss(ui)
    ui.link.comfort_pin = nil
    if ui.comfort_pill then
        UIManager:setDirty(ui.dialog, "ui", ui.comfort_pill)
    end
end

local H = 32
-- Bottom if the blank band there can hold it, else the top margin: it should cover margin, not text.
local function place(ui, w)
    local where, h = K.get("pin_place", "auto"), S(H)
    local m = ui.document.getPageMargins and ui.rolling and ui.document:getPageMargins() or { top = 0, bottom = 0 }
    if where == "auto" then
        local footer = ui.view.footer and ui.view.footer_visible and ui.view.footer:getHeight() or 0
        where = (m.bottom + footer >= h and "bottom") or (m.top >= h and "top") or "bottom"
    end
    local x = Screen:getWidth() - w - S(12)
    if where == "top" then
        return math.floor((Screen:getWidth() - w) / 2), math.max(S(4), math.floor((m.top - h) / 2))
    end
    return x, Screen:getHeight() - h - S(3)
end

local orig_paint = ReaderView.paintTo
function ReaderView:paintTo(bb, x, y)
    orig_paint(self, bb, x, y)
    local ui = self.ui
    if bb ~= Screen.bb then
        return
    end -- a page picture for the scrubber, not the screen
    ui.comfort_pill, ui.comfort_pill_x = nil, nil
    if not (K.on("pin") and ui.link and ui.link.comfort_pin) then
        return
    end
    K.try("pin", function()
        local here = ui.rolling and ui.document:getCurrentPage() or ui:getCurrentPage()
        if pageOf(ui, ui.link.comfort_pin.loc) == here then
            return
        end
        local text = T(_("Back to %1"), Pin.label(ui))
        local pill = require("ui/widget/container/framecontainer"):new({
            background = K.WHITE,
            bordersize = S(1.5),
            radius = S(H / 2),
            padding = 0,
            margin = 0,
            HorizontalGroup:new({
                align = "center",
                K.gap(11),
                K.icon("back", 17),
                K.gap(6),
                K.text(text, 15, { bold = true }),
                K.gap(4),
                K.box(
                    S(13),
                    S(H - 3),
                    require("ui/widget/linewidget"):new({
                        background = K.HAIR,
                        dimen = Geom:new({ w = S(1), h = S(16) }),
                    })
                ),
                K.box(S(24), S(H - 3), K.icon("close", 15)),
                K.gap(6),
            }),
        })
        local s = pill:getSize()
        local px, py = place(ui, s.w)
        pill:paintTo(bb, px, py)
        pill:free()
        ui.comfort_pill = Geom:new({ x = px, y = py, w = s.w, h = s.h })
        ui.comfort_pill_x = px + s.w - S(43)
    end)
end

-- KOReader reloads the book in the background after a font or margin change and forgets its history.
-- The pin is kept with the book instead, so it survives that, and closing the book too.
function Pin.save(ui)
    local p = ui.link and ui.link.comfort_pin
    if p then
        ui.doc_settings:saveSetting("comfort_pin", p.loc)
    else
        ui.doc_settings:delSetting("comfort_pin")
    end
end
function Pin.restore(ui)
    local loc = ui.doc_settings:readSetting("comfort_pin")
    ui.link.comfort_pin = nil
    if loc and (not loc.xpointer or (ui.rolling and ui.document:isXPointerInDocument(loc.xpointer))) then
        ui.link.comfort_pin = { loc = loc, depth = -1 }
    end
end

function Pin.setup(ui)
    local function zone(ges, act)
        return {
            id = "comfort_pin_" .. ges,
            ges = ges,
            screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
            overrides = K.allZones(ui),
            handler = function(ges)
                local r = ui.comfort_pill
                if not r then
                    return
                end
                local pad = S(8) -- a thumb is bigger than the pill
                if
                    ges.pos.x < r.x - pad
                    or ges.pos.x > r.x + r.w + pad
                    or ges.pos.y < r.y - pad
                    or ges.pos.y > r.y + r.h + pad
                then
                    return
                end
                act(ges.pos.x >= ui.comfort_pill_x, r)
                return true
            end,
        }
    end
    ui:registerTouchZones({
        zone("tap", function(on_cross) (on_cross and Pin.dismiss or Pin.goBack)(ui) end),
        zone("hold", function(_on_cross, pill) K.explain(_("Return button"), nil, pill) end),
    })
end

return Pin
