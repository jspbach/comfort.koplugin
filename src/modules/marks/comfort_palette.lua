-- Palette: which highlight colours the bars offer, in what order, under which names and codes.
-- The reader edits it on the device (Comfort > Highlight colours). Nothing here needs changing by hand.
--
-- A *slot* is KOReader's own colour id ("yellow", "purple"…). KOReader saves it with each highlight, so renaming or
-- recolouring a slot changes how old highlights look but never touches them.
--
-- Where names and codes live:
--   KOReader up to 2026.07 has no such setting, so they are kept in Comfort's settings and written over
--   KOReader's tables at start. Newer versions have `highlight_custom_colors`; there KOReader's setting is the
--   truth, Comfort edits the same one, and Comfort's stored values only fill slots KOReader has nothing for.
local Kit = require("src/shared/comfort_kit")
local Blitbuffer = require("ffi/blitbuffer")
local ConfirmBox = require("ui/widget/confirmbox")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local LeftContainer = require("ui/widget/container/leftcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = require("device").screen
local _ = require("gettext")
local scale = Kit.scale

---One colour of the palette. The list of them is saved in Comfort's settings under "palette".
---@class PaletteEntry
---@field slot string    KOReader's id for the colour, such as "yellow"
---@field name? string   the reader's own name; nil for KOReader's
---@field code? string   the reader's own shade, "#RRGGBB"; nil for KOReader's
---@field shown? boolean true if the bars offer it, else nil

---@class Palette
---@field list PaletteEntry[]  every slot once, in the reader's order. Empty after Palette.forget
local Palette = {}

-- KOReader's slots, in Comfort's default order.
local DEFAULT = {
    { slot = "yellow", shown = true },
    { slot = "orange", shown = true },
    { slot = "purple", shown = true },
    { slot = "cyan", shown = true },
    { slot = "green", shown = true },
    { slot = "gray", shown = true },
    { slot = "red" },
    { slot = "blue" },
    { slot = "olive" },
}
-- The shades to choose from, one table for each row on the screen.
-- They stay readable behind text on a colour e-ink screen.
local SWATCHES = {
    { "#FFFF33", "#FFE14D", "#FFC233", "#FF8800", "#FF6633", "#FF3300", "#FF8A80" },
    { "#FFB3D1", "#FF70B8", "#EE00FF", "#C58CFF", "#8F7BFF", "#0066FF", "#66B3FF" },
    { "#99E6FF", "#00FFEE", "#5CD6B8", "#00AA66", "#88FF77", "#C6E03A", "#D9B38C" },
}

-- KOReader's own codes and names by slot, kept because Palette.apply writes over them.
-- Gray has no code in KOReader up to 2026.07, so it is missing in `original_codes`.
local original_codes, original_names = {}, {}
for slot, code in pairs(Blitbuffer.HIGHLIGHT_COLORS) do
    original_codes[slot] = code
end

-- ---- data --------------------------------------------------------------

---Reads the palette from the settings. Damaged entries, unknown slots and repeated ones are skipped. Missing slots are added at
---the end: as in DEFAULT on the first run, else hidden.
---@return PaletteEntry[]
local function readEntries()
    local missing, list = {}, {}
    for _i, default in ipairs(DEFAULT) do
        missing[default.slot] = true
    end
    local stored = Kit.get("palette")
    if type(stored) == "table" then
        for _i, entry in ipairs(stored) do
            if type(entry) == "table" and missing[entry.slot] then
                missing[entry.slot] = nil
                list[#list + 1] = { slot = entry.slot, name = entry.name, code = entry.code, shown = entry.shown }
            end
        end
    end
    for _i, default in ipairs(DEFAULT) do
        if missing[default.slot] then
            list[#list + 1] = { slot = default.slot, shown = not stored and default.shown or nil }
        end
    end
    return list
end

---Fills `Kit.colors`, the slots that the bars offer. Every bar holds this same table, so it is changed in place.
local function refreshShown()
    for i = #Kit.colors, 1, -1 do
        Kit.colors[i] = nil
    end
    for _i, entry in ipairs(Palette.list) do
        if entry.shown then
            Kit.colors[#Kit.colors + 1] = entry.slot
        end
    end
end

Palette.list = readEntries()
Kit.colors = {}
refreshShown()

---The palette's entry for a slot. It is the entry itself, not a copy.
---@param slot string
---@return PaletteEntry? entry  nil for a slot that KOReader doesn't have
function Palette.entry(slot)
    for _i, entry in ipairs(Palette.list) do
        if entry.slot == slot then
            return entry
        end
    end
end

-- ============================================================================
-- CORE: Whose name and shade a highlight colour gets
--
-- Three sources, the first that has something wins: KOReader's own setting (`custom_colors`, newer versions only), Comfort's
-- palette, KOReader's original. Palette.apply then makes KOReader show the same on the page.
-- To change which source wins, or to follow a change in how KOReader keeps its colours, start here.
-- ============================================================================

---The name to show for a colour.
---@param highlight ReaderHighlight  `ui.highlight`
---@param slot string
---@return string name  the slot itself if nothing has a name for it
function Palette.name(highlight, slot)
    local custom = highlight.custom_colors and highlight.custom_colors[slot]
    if custom and custom.name then
        return custom.name
    end
    local entry = Palette.entry(slot)
    if entry and entry.name then
        return entry.name
    end
    for _i, name_and_slot in ipairs(highlight.highlight_colors) do
        if name_and_slot[2] == slot then
            return original_names[slot] or name_and_slot[1]
        end
    end
    return slot
end

---Whether a colour can have a shade of its own. Gray can't in KOReader up to 2026.07, which draws it in another way.
local function canHaveCode(highlight, slot) return highlight.custom_colors ~= nil or original_codes[slot] ~= nil end

---The shade of a colour.
---@param highlight ReaderHighlight  `ui.highlight`
---@param slot string
---@return string? code  "#RRGGBB"; nil if nothing has a code for it, as for gray in KOReader up to 2026.07
function Palette.code(highlight, slot)
    local custom = highlight.custom_colors and highlight.custom_colors[slot]
    local entry = Palette.entry(slot)
    return custom and custom.code or entry and entry.code or original_codes[slot]
end

---Makes KOReader use the palette's names and codes, so that highlights on the page match the dots on the bars.
---Newer KOReader: fills the empty slots of its setting and saves it. Older: writes over its two tables until it restarts.
---@param highlight ReaderHighlight  `ui.highlight`
function Palette.apply(highlight)
    if highlight.custom_colors then
        for _i, entry in ipairs(Palette.list) do
            if (entry.name or entry.code) and not highlight.custom_colors[entry.slot] then
                highlight.custom_colors[entry.slot] = { name = entry.name, code = entry.code }
            end
        end
        G_reader_settings:saveSetting("highlight_custom_colors", highlight.custom_colors)
        return
    end
    for _i, name_and_slot in ipairs(highlight.highlight_colors) do
        local slot = name_and_slot[2]
        local entry = Palette.entry(slot) or {}
        original_names[slot] = original_names[slot] or name_and_slot[1]
        name_and_slot[1] = entry.name or original_names[slot]
        if original_codes[slot] then
            Blitbuffer.HIGHLIGHT_COLORS[slot] = entry.code or original_codes[slot]
        end
    end
end

-- ---- keeping it ----------------------------------------------------------

---Reads the palette from the settings again, after an import has changed them. KOReader follows at the next Palette.apply.
function Palette.reload()
    Palette.list = readEntries()
    refreshShown()
end

---Gives KOReader's tables their own names and codes back and empties the palette. For the uninstaller. Changes no settings.
function Palette.forget()
    Palette.list = {}
    for slot, code in pairs(original_codes) do
        Blitbuffer.HIGHLIGHT_COLORS[slot] = code
    end
    for _i, name_and_slot in ipairs(require("apps/reader/modules/readerhighlight").highlight_colors or {}) do
        name_and_slot[1] = original_names[name_and_slot[2]] or name_and_slot[1]
    end
end

---Writes `Palette.list` to the settings, and offers its shown colours on the bars.
function Palette.save()
    Kit.set("palette", Palette.list)
    refreshShown()
end

---Call after every edit: saves the palette, hands it to KOReader and draws the page again.
---@param ui ReaderUI
---@param edited? PaletteEntry  the entry whose name or code changed; nil if only the order or what is shown did
local function applyEdit(ui, edited)
    local highlight = ui.highlight
    if edited and highlight.custom_colors then
        highlight.custom_colors[edited.slot] = (edited.name or edited.code)
                and { name = edited.name, code = edited.code }
            or nil
    end
    Palette.save()
    Palette.apply(highlight)
    -- pictures of pages and boxes that KOReader keeps still have the old shade
    if ui.thumbnail and ui.thumbnail.resetCache then
        ui.thumbnail:resetCache()
    end
    if ui.view.resetHighlightBoxesCache then
        ui.view:resetHighlightBoxesCache()
    end
    UIManager:setDirty(ui.dialog, "ui")
end

---Reads a colour code that somebody typed. "#F7B", "ff77bb" and "#FF77BB" all mean the same.
---@param text string
---@return string? code  "#RRGGBB" in capitals; nil if the text isn't a code
function Palette.parseCode(text)
    -- hexadecimal digits, with or without "#": "#ff70b8" gives "ff70b8"
    local digits = text:match("^#?(%x+)$")
    if digits and #digits == 3 then
        digits = digits:gsub(".", "%0%0") -- each digit twice: "F7B" gives "FF77BB"
    end
    return digits and #digits == 6 and "#" .. digits:upper() or nil
end

-- ---- screens -----------------------------------------------------------

local SIDE_MARGIN = 24 -- left and right of everything on the two sheets
local TITLE_HEIGHT = 50 -- of the list's title
local SWITCH_WIDTH = 104 -- the cell of "On bar" and "Hidden"

local showList

---The width between the side margins, in pixels.
local function contentWidth() return Screen:getWidth() - 2 * scale(SIDE_MARGIN) end

---Shows rows on a sheet over the whole width, at the bottom of the screen.
---@param rows Widget
---@return Widget sheet  for UIManager:close
local function showSheet(rows)
    local screen_width = Screen:getWidth()
    local frame = Kit.Sheet:new({ Kit.box(screen_width, rows:getSize().h, rows) })
    local float = Kit.Float:new({
        part = "palette",
        frame = frame,
        x = 0,
        y = Screen:getHeight() - frame:getSize().h,
    })
    UIManager:show(float)
    return float
end

---The first line of a sheet: something at the left, and the cross that closes it at the right.
---@param height number  in pixels
---@param left Widget
---@param on_close function
---@return Widget
local function titleLine(height, left, on_close)
    return HorizontalGroup:new({
        align = "center",
        LeftContainer:new({
            dimen = Geom:new({ w = contentWidth() - scale(Kit.CELL), h = height }), -- all but the cross
            left,
        }),
        Kit.iconButton("close", _("Done"), on_close),
    })
end

---A colour's dot with its name beside it.
---@param highlight ReaderHighlight
---@param slot string
---@param size number  of the letters
---@param look table   for Kit.text: bold, color, max_width
---@return Widget
local function dotAndName(highlight, slot, size, look)
    return HorizontalGroup:new({
        align = "center",
        Kit.dot(highlight, slot),
        Kit.gap(6),
        Kit.text(Palette.name(highlight, slot), size, look),
    })
end

---The shades to choose from, or a line that says why there are none.
---@param rows Widget     the sheet's rows, which get the new ones at their end
---@param highlight ReaderHighlight
---@param slot string
---@param current? string the code in use, which gets a ring
---@param choose function  called with the code that was tapped
local function addSwatches(rows, highlight, slot, current, choose)
    if not canHaveCode(highlight, slot) then
        local reason = Kit.text(
            _("This KOReader draws gray with “Gray highlight opacity”, not a code."),
            15,
            { color = Kit.GREY, max_width = contentWidth() }
        )
        table.insert(rows, Kit.box(contentWidth(), scale(50), reason))
        return
    end
    for _i, codes in ipairs(SWATCHES) do
        local line = HorizontalGroup:new({ align = "center" })
        for _j, code in ipairs(codes) do
            table.insert(line, Kit.swatch(code, code == current, function() choose(code) end))
        end
        table.insert(rows, line)
    end
end

---The sheet for one colour. Closing it with the cross leads back to the list.
---
---   ●  Yellow                    ✕
---      ●  ●  ●  ●  ●  ●  ●           three lines of shades; the one in use has a ring
---    (Rename)  (#FFFF33)  (Reset)    the middle button takes a code
---
---@param ui ReaderUI
---@param slot string
local function showOne(ui, slot)
    local highlight, entry = ui.highlight, Palette.entry(slot)
    local name, code = Palette.name(highlight, slot), Palette.code(highlight, slot)
    local float
    local function reopen()
        UIManager:close(float)
        showOne(ui, slot)
    end
    local function set(key, value)
        entry[key] = value
        applyEdit(ui, entry)
        reopen()
    end
    -- start from what is in use, so that editing one value keeps the other
    if highlight.custom_colors and highlight.custom_colors[slot] then
        entry.name, entry.code = highlight.custom_colors[slot].name, highlight.custom_colors[slot].code
    end

    local rows = VerticalGroup:new({ align = "center", Kit.vgap(12) })
    local label = dotAndName(highlight, slot, 20, { bold = true, max_width = contentWidth() * 0.6 })
    table.insert(
        rows,
        titleLine(scale(Kit.CELL), label, function()
            UIManager:close(float)
            showList(ui)
        end)
    )
    addSwatches(rows, highlight, slot, code, function(chosen)
        -- KOReader's own shade is stored as "nothing chosen"
        set("code", chosen ~= original_codes[slot] and chosen or nil)
    end)

    local buttons = HorizontalGroup:new({
        align = "center",
        Kit.textButton(_("Rename"), function()
            Kit.ask(
                _("Name of this colour"),
                name,
                _("Save"),
                function(text) set("name", text ~= "" and text or nil) end,
                original_names[slot]
            )
        end),
        Kit.gap(8),
    })
    if canHaveCode(highlight, slot) then
        local function askForCode()
            Kit.ask(_("Colour code"), code, _("Save"), function(text)
                local typed = Palette.parseCode(text)
                if not typed then
                    UIManager:show(require("ui/widget/notification"):new({ text = _("Use a code like #FF70B8") }))
                    return false -- keeps the box open
                end
                set("code", typed)
            end, "#FF70B8")
        end
        table.insert(buttons, Kit.textButton(code or _("Code"), askForCode, { hint = _("Colour code") }))
        table.insert(buttons, Kit.gap(8))
    end
    table.insert(
        buttons,
        Kit.textButton(_("Reset"), function()
            entry.name, entry.code = nil, nil
            applyEdit(ui, entry)
            reopen()
        end)
    )
    table.insert(rows, Kit.vgap(8))
    table.insert(rows, buttons)
    table.insert(rows, Kit.vgap(18))
    float = showSheet(rows)
end

---One line of the list: the colour, the arrow, and whether it is on the bars.
---@param ui ReaderUI
---@param position number  its place in Palette.list
---@param close function   closes the list
---@param reopen function  closes the list and shows it anew
---@return Widget
local function colourLine(ui, position, close, reopen)
    local entry = Palette.list[position]
    -- the colour takes what the arrow and the switch leave
    local colour_width = contentWidth() - scale(Kit.CELL) - scale(SWITCH_WIDTH)
    local colour = Kit.Tap:new({
        hint = _("Change this colour"),
        callback = function()
            close()
            showOne(ui, entry.slot)
        end,
        LeftContainer:new({
            dimen = Geom:new({ w = colour_width, h = scale(Kit.CELL) }),
            dotAndName(ui.highlight, entry.slot, 17, {
                bold = entry.shown,
                color = entry.shown and Kit.BLACK or Kit.GREY,
                max_width = contentWidth() * 0.45,
            }),
        }),
    })
    -- the first colour can't go further up: a gap keeps the column
    local arrow = position > 1
            and Kit.iconButton("up", _("Move up"), function()
                Palette.list[position], Palette.list[position - 1] = Palette.list[position - 1], entry
                applyEdit(ui)
                reopen()
            end, { size = 20 })
        or Kit.gap(Kit.CELL)
    local switch = Kit.textButton(entry.shown and _("On bar") or _("Hidden"), function()
        if entry.shown and #Kit.colors == 1 then -- a bar needs one colour
            return
        end
        entry.shown = not entry.shown or nil
        applyEdit(ui)
        reopen()
    end, { filled = entry.shown, size = 14, vpad = 6, pad = 12, bold = entry.shown })
    return HorizontalGroup:new({
        align = "center",
        colour,
        arrow,
        Kit.box(scale(SWITCH_WIDTH), scale(Kit.CELL), switch),
    })
end

---The sheet with all colours.
---
---   Highlight colours                  ✕
---   ──────────────────────────────────────
---   ●  Yellow             ↑    ( On bar )    a tap on the name opens the colour's own sheet
---   ──────────────────────────────────────
---   ●  Red                ↑    ( Hidden )
---   ──────────────────────────────────────
---                 Reset all
---
---@param ui ReaderUI
function showList(ui)
    local float
    local function close() UIManager:close(float) end
    local function reopen()
        close()
        showList(ui)
    end
    local title = Kit.text(_("Highlight colours"), 20, { bold = true })
    local rows = VerticalGroup:new({
        align = "center",
        Kit.vgap(8),
        titleLine(scale(TITLE_HEIGHT), title, close),
    })
    for position = 1, #Palette.list do
        table.insert(rows, Kit.hline(contentWidth()))
        table.insert(rows, colourLine(ui, position, close, reopen))
    end
    table.insert(rows, Kit.hline(contentWidth()))
    table.insert(rows, Kit.vgap(6))

    local function resetAll()
        for _i, entry in ipairs(Palette.list) do
            entry.name, entry.code = nil, nil
            if ui.highlight.custom_colors then
                ui.highlight.custom_colors[entry.slot] = nil
            end
        end
        applyEdit(ui)
        reopen()
    end
    table.insert(
        rows,
        Kit.textButton(
            _("Reset all"),
            function()
                UIManager:show(ConfirmBox:new({
                    text = _("Use KOReader's own names and colours again? Your highlights stay as they are."),
                    ok_text = _("Reset"),
                    ok_callback = resetAll,
                }))
            end,
            { plain = true }
        )
    )
    table.insert(rows, Kit.vgap(10))
    float = showSheet(rows)
end

---Opens the screen for the highlight colours. If it fails, the part is off until KOReader restarts and nothing is shown.
---@param ui ReaderUI
function Palette.show(ui) Kit.try("palette", showList, ui) end

return Palette
