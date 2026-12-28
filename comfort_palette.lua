-- Palette: which highlight colours the bars offer, in what order, under which names and codes.
-- The user edits it on the device (Comfort > Highlight colours); nothing here needs changing by hand.
--
-- A `slot` is KOReader's own colour id ("yellow", "purple"…). It is what KOReader saves with each highlight,
-- so renaming or recolouring a slot changes how old highlights look but never touches them.
--
-- Where names and codes live:
--   KOReader up to 2026.07 has no such setting, so they are kept in Comfort's settings and written over
--   KOReader's tables at start. Newer versions have `highlight_custom_colors`; there KOReader's setting is the
--   truth, both apps edit the same one, and Comfort's stored values only fill slots KOReader has nothing for.
local K = require("comfort_kit")
local Blitbuffer = require("ffi/blitbuffer")
local ConfirmBox = require("ui/widget/confirmbox")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local LeftContainer = require("ui/widget/container/leftcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = require("device").screen
local _ = require("gettext")
local S = K.S

local Palette = {}

-- KOReader's slots, in Comfort's default order. `shown` = offered on the bars.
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
-- Colours that stay readable behind text on a colour e-ink screen.
local SWATCHES = {
    { "#FFFF33", "#FFE14D", "#FFC233", "#FF8800", "#FF6633", "#FF3300", "#FF8A80" },
    { "#FFB3D1", "#FF70B8", "#EE00FF", "#C58CFF", "#8F7BFF", "#0066FF", "#66B3FF" },
    { "#99E6FF", "#00FFEE", "#5CD6B8", "#00AA66", "#88FF77", "#C6E03A", "#D9B38C" },
}

local original_codes, original_names = {}, {}
for slot, code in pairs(Blitbuffer.HIGHLIGHT_COLORS) do
    original_codes[slot] = code
end

-- ---- data --------------------------------------------------------------

local function load()
    local known, list = {}, {}
    for _i, d in ipairs(DEFAULT) do
        known[d.slot] = true
    end
    local stored = K.get("palette")
    if type(stored) == "table" then
        for _i, p in ipairs(stored) do
            if type(p) == "table" and known[p.slot] then
                known[p.slot] = nil
                list[#list + 1] = { slot = p.slot, name = p.name, code = p.code, shown = p.shown }
            end
        end
    end
    for _i, d in ipairs(DEFAULT) do -- first run, or a slot missing from the settings
        if known[d.slot] then
            list[#list + 1] = { slot = d.slot, shown = not stored and d.shown or nil }
        end
    end
    return list
end

local function refreshShown() -- K.colors is shared by every bar, so change it in place
    for i = #K.colors, 1, -1 do
        K.colors[i] = nil
    end
    for _i, p in ipairs(Palette.list) do
        if p.shown then
            K.colors[#K.colors + 1] = p.slot
        end
    end
end

Palette.list = load()
K.colors = {}
refreshShown()

function Palette.entry(slot)
    for _i, p in ipairs(Palette.list) do
        if p.slot == slot then
            return p
        end
    end
end

function Palette.name(hl, slot)
    local custom = hl.custom_colors and hl.custom_colors[slot]
    if custom and custom.name then
        return custom.name
    end
    local p = Palette.entry(slot)
    if p and p.name then
        return p.name
    end
    for _i, c in ipairs(hl.highlight_colors) do
        if c[2] == slot then
            return original_names[slot] or c[1]
        end
    end
    return slot
end

local function hasOwnCode(hl, slot) return hl.custom_colors ~= nil or original_codes[slot] ~= nil end

function Palette.code(hl, slot)
    local custom = hl.custom_colors and hl.custom_colors[slot]
    local p = Palette.entry(slot)
    return custom and custom.code or p and p.code or original_codes[slot]
end

-- Make KOReader use our names and codes, so highlights on the page match the dots.
function Palette.apply(hl)
    if hl.custom_colors then
        for _i, p in ipairs(Palette.list) do
            if (p.name or p.code) and not hl.custom_colors[p.slot] then
                hl.custom_colors[p.slot] = { name = p.name, code = p.code }
            end
        end
        G_reader_settings:saveSetting("highlight_custom_colors", hl.custom_colors)
        return
    end
    for _i, c in ipairs(hl.highlight_colors) do
        local slot = c[2]
        local p = Palette.entry(slot) or {}
        original_names[slot] = original_names[slot] or c[1]
        c[1] = p.name or original_names[slot]
        if original_codes[slot] then
            Blitbuffer.HIGHLIGHT_COLORS[slot] = p.code or original_codes[slot]
        end
    end
end

function Palette.reload() -- after an import
    Palette.list = load()
    refreshShown()
end
-- KOReader's own names and codes again, for the uninstaller.
function Palette.forget()
    Palette.list = {}
    for slot, code in pairs(original_codes) do
        Blitbuffer.HIGHLIGHT_COLORS[slot] = code
    end
    for _i, c in ipairs(require("apps/reader/modules/readerhighlight").highlight_colors or {}) do
        c[1] = original_names[c[2]] or c[1]
    end
end

function Palette.save()
    K.set("palette", Palette.list)
    refreshShown()
end

local function changed(ui, p) -- p = the entry whose name or code changed, if any
    local hl = ui.highlight
    if p and hl.custom_colors then
        hl.custom_colors[p.slot] = (p.name or p.code) and { name = p.name, code = p.code } or nil
    end
    Palette.save()
    Palette.apply(hl)
    if ui.thumbnail and ui.thumbnail.resetCache then
        ui.thumbnail:resetCache()
    end
    if ui.view.resetHighlightBoxesCache then
        ui.view:resetHighlightBoxesCache()
    end
    UIManager:setDirty(ui.dialog, "ui")
end

-- ---- screens -----------------------------------------------------------

local showList

local function sheet(ui, rows, on_dismiss)
    local W = Screen:getWidth()
    local frame = K.Sheet:new({ K.box(W, rows:getSize().h, rows) })
    local float = K.Float:new({
        part = "palette",
        frame = frame,
        x = 0,
        y = Screen:getHeight() - frame:getSize().h,
        on_dismiss = on_dismiss,
    })
    UIManager:show(float)
    return float
end

-- "#F7B", "ff70b8" and "#FF70B8" all mean the same.
function Palette.parseCode(text)
    local hex = text:match("^#?(%x+)$")
    if hex and #hex == 3 then
        hex = hex:gsub(".", "%0%0")
    end
    return hex and #hex == 6 and "#" .. hex:upper() or nil
end

local function showOne(ui, slot)
    local hl, p = ui.highlight, Palette.entry(slot)
    local W = Screen:getWidth()
    local w = W - 2 * S(24)
    -- start from what is in use, so that editing one value keeps the other
    local name, code = Palette.name(hl, slot), Palette.code(hl, slot)
    local float
    local function reopen()
        UIManager:close(float)
        showOne(ui, slot)
    end
    local function set(key, value)
        p[key] = value
        changed(ui, p)
        reopen()
    end
    if hl.custom_colors and hl.custom_colors[slot] then
        p.name, p.code = hl.custom_colors[slot].name, hl.custom_colors[slot].code
    end

    local rows = VerticalGroup:new({ align = "center", K.vgap(12) })
    table.insert(
        rows,
        HorizontalGroup:new({
            align = "center",
            LeftContainer:new({
                dimen = Geom:new({ w = w - S(K.CELL), h = S(K.CELL) }),
                HorizontalGroup:new({
                    align = "center",
                    K.dot(hl, slot),
                    K.gap(6),
                    K.text(name, 20, { bold = true, max_width = w * 0.6 }),
                }),
            }),
            K.iconButton("close", _("Done"), function()
                UIManager:close(float)
                showList(ui)
            end),
        })
    )
    if hasOwnCode(hl, slot) then
        for _i, line in ipairs(SWATCHES) do
            local group = HorizontalGroup:new({ align = "center" })
            for _i, swatch in ipairs(line) do
                table.insert(
                    group,
                    K.swatch(
                        swatch,
                        swatch == code,
                        function() set("code", swatch ~= original_codes[slot] and swatch or nil) end
                    )
                )
            end
            table.insert(rows, group)
        end
    else
        table.insert(
            rows,
            K.box(
                w,
                S(50),
                K.text(
                    _("This KOReader draws gray with “Gray highlight opacity”, not a code."),
                    15,
                    { color = K.GREY, max_width = w }
                )
            )
        )
    end
    local buttons = HorizontalGroup:new({
        align = "center",
        K.textButton(_("Rename"), function()
            K.ask(
                _("Name of this colour"),
                name,
                _("Save"),
                function(text) set("name", text ~= "" and text or nil) end,
                original_names[slot]
            )
        end),
        K.gap(8),
    })
    if hasOwnCode(hl, slot) then
        table.insert(
            buttons,
            K.textButton(code or _("Code"), function()
                K.ask(_("Colour code"), code, _("Save"), function(text)
                    local new = Palette.parseCode(text)
                    if not new then
                        UIManager:show(require("ui/widget/notification"):new({ text = _("Use a code like #FF70B8") }))
                        return false
                    end
                    set("code", new)
                end, "#FF70B8")
            end, { hint = _("Colour code") })
        )
        table.insert(buttons, K.gap(8))
    end
    table.insert(
        buttons,
        K.textButton(_("Reset"), function()
            p.name, p.code = nil, nil
            changed(ui, p)
            reopen()
        end)
    )
    table.insert(rows, K.vgap(8))
    table.insert(rows, buttons)
    table.insert(rows, K.vgap(18))
    float = sheet(ui, rows)
end

function showList(ui)
    local hl = ui.highlight
    local W = Screen:getWidth()
    local w = W - 2 * S(24)
    local float
    local function reopen()
        UIManager:close(float)
        showList(ui)
    end
    local rows = VerticalGroup:new({
        align = "center",
        K.vgap(8),
        HorizontalGroup:new({
            align = "center",
            LeftContainer:new({
                dimen = Geom:new({ w = w - S(K.CELL), h = S(50) }),
                K.text(_("Highlight colours"), 20, { bold = true }),
            }),
            K.iconButton("close", _("Done"), function() UIManager:close(float) end),
        }),
    })
    for i, p in ipairs(Palette.list) do
        local label = HorizontalGroup:new({
            align = "center",
            K.dot(hl, p.slot),
            K.gap(6),
            K.text(
                Palette.name(hl, p.slot),
                17,
                { bold = p.shown, color = p.shown and K.BLACK or K.GREY, max_width = w * 0.45 }
            ),
        })
        local open = K.Tap:new({
            hint = _("Change this colour"),
            callback = function()
                UIManager:close(float)
                showOne(ui, p.slot)
            end,
            LeftContainer:new({ dimen = Geom:new({ w = w - S(K.CELL) - S(104), h = S(K.CELL) }), label }),
        })
        local up = i > 1
                and K.iconButton("up", _("Move up"), function()
                    Palette.list[i], Palette.list[i - 1] = Palette.list[i - 1], p
                    changed(ui)
                    reopen()
                end, { size = 20 })
            or K.gap(K.CELL)
        local on_bar = K.box(
            S(104),
            S(K.CELL),
            K.textButton(p.shown and _("On bar") or _("Hidden"), function()
                if p.shown and #K.colors == 1 then
                    return
                end -- a bar needs one colour
                p.shown = not p.shown or nil
                changed(ui)
                reopen()
            end, { filled = p.shown, size = 14, vpad = 6, pad = 12, bold = p.shown })
        )
        table.insert(rows, K.hline(w))
        table.insert(rows, HorizontalGroup:new({ align = "center", open, up, on_bar }))
    end
    table.insert(rows, K.hline(w))
    table.insert(rows, K.vgap(6))
    table.insert(
        rows,
        K.textButton(_("Reset all"), function()
            UIManager:show(ConfirmBox:new({
                text = _("Use KOReader's own names and colours again? Your highlights stay as they are."),
                ok_text = _("Reset"),
                ok_callback = function()
                    for _i, p in ipairs(Palette.list) do
                        p.name, p.code = nil, nil
                        if hl.custom_colors then
                            hl.custom_colors[p.slot] = nil
                        end
                    end
                    changed(ui)
                    reopen()
                end,
            }))
        end, { plain = true })
    )
    table.insert(rows, K.vgap(10))
    float = sheet(ui, rows)
end

function Palette.show(ui) K.try("palette", showList, ui) end

return Palette
