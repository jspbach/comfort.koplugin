-- The return button: "Back to 48".
--
-- The first jump (a footnote, a search hit, the contents) remembers the exact spot in the text. That spot, the *pin*, stays through
-- further jumps, page turns and font changes, until the reader uses the button or dismisses it.
local Kit = require("src/shared/comfort_kit")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ReaderLink = require("apps/reader/modules/readerlink")
local ReaderView = require("apps/reader/modules/readerview")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local T = require("ffi/util").template
local _ = require("gettext")
local scale = Kit.scale

---A place in the book, as KOReader keeps it in its history of jumps.
---@class Location
---@field xpointer? string        in books that flow (EPUB): the position in the text, independent of the font
---@field marker_xpointer? string  where KOReader shows its small arrow after jumping back
---@field [1]? { page: number }    in books with fixed pages (PDF): the page

---The pinned place. It is kept in `ui.link.comfort_pin`.
---@class PinnedPlace
---@field loc Location
---@field depth number  how many jumps KOReader's history held before the pin; -1 when the pin comes from the book's settings

---@class Pin
local Pin = {}
Kit.needs(
    "pin",
    ReaderLink,
    "ReaderLink",
    "addCurrentLocationToStack",
    "popFromLocationStack",
    "onClearForwardLocationStack"
)
Kit.needs("pin", ReaderView, "ReaderView", "paintTo")

---The page a location is on at the current font and size.
---@param ui ReaderUI
---@param location Location
---@return number? page  nil if the location names no page
local function pageOf(ui, location)
    if location.xpointer then
        return ui.document:getPageFromXPointer(location.xpointer)
    end
    return location[1] and location[1].page
end

-- ============================================================================
-- CORE: When a place is pinned, and when the pin is used up
--
-- KOReader calls these two functions for every jump and every step back. The first jump sets the pin; later ones leave it alone.
-- To change when the button appears or disappears, start here.
-- ============================================================================

local originalAdd = ReaderLink.addCurrentLocationToStack
---Replaces KOReader's function, which runs just before every jump: also pins the place if nothing is pinned yet.
---@param location? Location  the place to remember; KOReader takes the current one if it is missing
function ReaderLink:addCurrentLocationToStack(location)
    local depth_before = self.location_stack and #self.location_stack
    originalAdd(self, location)
    if Kit.on("pin") and depth_before and self.location_stack and not self.comfort_pin then
        self.comfort_pin = { loc = self.location_stack[#self.location_stack], depth = depth_before }
    end
end

local originalPop = ReaderLink.popFromLocationStack
---Replaces KOReader's function, which takes the last jump out of the history: also drops the pin if that was the jump that set it.
---This happens when a search finds its hit on the page that is already open, so that there was no jump after all.
---@return Location? removed  what KOReader's function returns
function ReaderLink:popFromLocationStack()
    local removed = originalPop(self)
    if self.comfort_pin and self.location_stack and #self.location_stack <= self.comfort_pin.depth then
        self.comfort_pin = nil
    end
    return removed
end

---Returns to the pinned place and removes the pin. The jumps made since are taken out of KOReader's history, so that KOReader's own
---"back" doesn't lead through them again. Does nothing if no place is pinned.
---@param ui ReaderUI
function Pin.goBack(ui)
    local pin = ui.link.comfort_pin
    if not pin then
        return
    end
    ui.link.comfort_pin = nil
    while #ui.link.location_stack > math.max(0, pin.depth) do
        table.remove(ui.link.location_stack)
    end
    ui.link:onClearForwardLocationStack()
    if pin.loc.xpointer then
        ui:handleEvent(Event:new("GotoXPointer", pin.loc.xpointer, pin.loc.marker_xpointer))
    else
        ui:handleEvent(Event:new("RestoreBookLocation", pin.loc))
    end
end

---Removes the pin and stays on the current page.
---@param ui ReaderUI
function Pin.dismiss(ui)
    ui.link.comfort_pin = nil
    if ui.comfort_pill then
        UIManager:setDirty(ui.dialog, "ui", ui.comfort_pill)
    end
end

-- ---- the button on the page ---------------------------------------------
--
--   ╭───────────────────────────╮
--   │  ‹   Back to 48   │   ✕   │   a tap left of the divider goes back, a tap right of it dismisses
--   ╰───────────────────────────╯

local BUTTON_HEIGHT = 32
-- The right end of the button, from the divider to the edge: divider cell + cross cell + gap at the end.
local DIVIDER_WIDTH, CROSS_WIDTH, END_GAP = 13, 24, 6

---The page number on the button, in the book's own numbering if it has one.
---Requires a pinned place.
---@param ui ReaderUI
---@return string|number
function Pin.label(ui)
    local location = ui.link.comfort_pin.loc
    local page = pageOf(ui, location)
    local found, reference = pcall(function() return ui.annotation:getPageRef(location.xpointer or page, page) end)
    return found and reference or page
end

---Where the button goes. It should cover margin and never text: the blank band at the bottom if that is high enough, else the top
---margin. The reader can also fix it to one of the two in Comfort's options.
---@param ui ReaderUI
---@param width number  the button's width in pixels
---@return number x, number y  its top left corner on the screen
local function place(ui, width)
    local edge, height = Kit.get("pin_place", "auto"), scale(BUTTON_HEIGHT)
    local margins = ui.document.getPageMargins and ui.rolling and ui.document:getPageMargins()
        or { top = 0, bottom = 0 }
    if edge == "auto" then
        local status_bar = ui.view.footer and ui.view.footer_visible and ui.view.footer:getHeight() or 0
        edge = (margins.bottom + status_bar >= height and "bottom") or (margins.top >= height and "top") or "bottom"
    end
    -- at the bottom: in the right corner, a little away from both edges
    local corner_x = Screen:getWidth() - width - scale(12)
    if edge == "top" then
        -- at the top: centred from side to side, and centred in the margin from top to bottom
        return math.floor((Screen:getWidth() - width) / 2), math.max(scale(4), math.floor((margins.top - height) / 2))
    end
    return corner_x, Screen:getHeight() - height - scale(3)
end

---Builds the button.
---@param ui ReaderUI
---@return Widget
local function buildButton(ui)
    local inner_height = scale(BUTTON_HEIGHT - 3) -- the height between the two borders
    local divider = require("ui/widget/linewidget"):new({
        background = Kit.HAIR,
        dimen = Geom:new({ w = scale(1), h = scale(16) }),
    })
    return require("ui/widget/container/framecontainer"):new({
        background = Kit.WHITE,
        bordersize = scale(1.5),
        radius = scale(BUTTON_HEIGHT / 2), -- half the height: fully round ends
        padding = 0,
        margin = 0,
        HorizontalGroup:new({
            align = "center",
            Kit.gap(11),
            Kit.icon("back", 17),
            Kit.gap(6),
            Kit.text(T(_("Back to %1"), Pin.label(ui)), 15, { bold = true }),
            Kit.gap(4),
            Kit.box(scale(DIVIDER_WIDTH), inner_height, divider),
            Kit.box(scale(CROSS_WIDTH), inner_height, Kit.icon("close", 15)),
            Kit.gap(END_GAP),
        }),
    })
end

local originalPaint = ReaderView.paintTo
---Replaces KOReader's function, which draws the page: draws the return button on top, unless the pinned place is on this very page.
---Remembers where the button is, for taps: `ui.comfort_pill` is its rectangle, `ui.comfort_pill_x` where its cross begins.
---@param bb BlitBuffer  what to draw on
---@param x number
---@param y number
function ReaderView:paintTo(bb, x, y)
    originalPaint(self, bb, x, y)
    local ui = self.ui
    if bb ~= Screen.bb then -- a small picture of the page for the scrubber
        return
    end
    ui.comfort_pill, ui.comfort_pill_x = nil, nil
    if not (Kit.on("pin") and ui.link and ui.link.comfort_pin) then
        return
    end
    Kit.try("pin", function()
        local current_page = ui.rolling and ui.document:getCurrentPage() or ui:getCurrentPage()
        if pageOf(ui, ui.link.comfort_pin.loc) == current_page then
            return
        end
        local button = buildButton(ui)
        local size = button:getSize()
        local button_x, button_y = place(ui, size.w)
        button:paintTo(bb, button_x, button_y)
        button:free()
        ui.comfort_pill = Geom:new({ x = button_x, y = button_y, w = size.w, h = size.h })
        ui.comfort_pill_x = button_x + size.w - scale(DIVIDER_WIDTH + CROSS_WIDTH + END_GAP)
    end)
end

-- ---- keeping the pin with the book ----------------------------------------
-- KOReader reloads the book in the background after a font or margin change and forgets its history of jumps.
-- The pin is kept in the book's settings instead, so it survives that, and closing the book too.

---Writes the pin to the book's settings, or removes it there if nothing is pinned.
---@param ui ReaderUI
function Pin.save(ui)
    local pin = ui.link and ui.link.comfort_pin
    if pin then
        ui.doc_settings:saveSetting("comfort_pin", pin.loc)
    else
        ui.doc_settings:delSetting("comfort_pin")
    end
end

---Brings back the pin from the book's settings. A place that the book no longer has, because its file was replaced, is ignored.
---@param ui ReaderUI
function Pin.restore(ui)
    local location = ui.doc_settings:readSetting("comfort_pin")
    ui.link.comfort_pin = nil
    if location and (not location.xpointer or (ui.rolling and ui.document:isXPointerInDocument(location.xpointer))) then
        ui.link.comfort_pin = { loc = location, depth = -1 }
    end
end

---Makes the button react to taps and long presses. Call it once for each opened book.
---@param ui ReaderUI
function Pin.setup(ui)
    ---A touch zone over the whole screen that only acts on the button and lets everything else through.
    local function zone(gesture_name, act)
        return {
            id = "comfort_pin_" .. gesture_name,
            ges = gesture_name,
            screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
            overrides = Kit.allZones(ui),
            handler = function(gesture)
                local button = ui.comfort_pill
                if not button then
                    return
                end
                local touch, slack = gesture.pos, scale(8) -- a thumb is bigger than the button
                local outside = touch.x < button.x - slack
                    or touch.x > button.x + button.w + slack
                    or touch.y < button.y - slack
                    or touch.y > button.y + button.h + slack
                if outside then
                    return
                end
                act(touch.x >= ui.comfort_pill_x, button)
                return true
            end,
        }
    end
    ui:registerTouchZones({
        zone("tap", function(on_cross)
            if on_cross then
                Pin.dismiss(ui)
            else
                Pin.goBack(ui)
            end
        end),
        zone("hold", function(_on_cross, button) Kit.explain(_("Return button"), nil, button) end),
    })
end

return Pin
