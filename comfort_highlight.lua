-- Highlights: one slim bar (colours, then icons) instead of the grid of words.
-- Tapping a highlight shows the same bar, with its note on top if it has one.
local K = require("comfort_kit")
local Event = require("ui/event")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local ReaderHighlight = require("apps/reader/modules/readerhighlight")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local ffiUtil = require("ffi/util")
local util = require("util")
local Screen = require("device").screen
local _ = require("gettext")
local S = K.S

K.needs(
    "highlight",
    ReaderHighlight,
    "ReaderHighlight",
    "onShowHighlightMenu",
    "showHighlightNoteOrDialog",
    "getHighlightVisibleBoxes",
    "saveHighlight",
    "deleteHighlight",
    "editNote",
    "getHighlightColor",
    "showHighlightDialog",
    "lookupDict",
    "onHighlightSearch"
)

local function boxesOf(hl, index)
    local boxes = index and hl:getHighlightVisibleBoxes(index)
        or (hl.selected_text and (hl.selected_text.sboxes or hl.selected_text.pboxes))
    if boxes and hl.ui.paging then
        local page = index and hl.ui.annotation.annotations[index].pos0.page or hl.selected_text.pos0.page
        local out = {}
        for _i, b in ipairs(boxes) do
            out[#out + 1] = hl.view:pageToScreenTransform(page, b)
        end
        boxes = out
    end
    return boxes
end

function K.setColor(hl, index, color) -- same steps as KOReader's own colour picker
    local item = hl.ui.annotation.annotations[index]
    if hl.applyHighlightChanges then
        item.color = color
        return hl:applyHighlightChanges(item)
    end -- newer KOReader
    hl:writePdfAnnotation("delete", item)
    item.color = color
    if hl.ui.paging then
        hl:writePdfAnnotation("save", item)
        if item.note then
            hl:writePdfAnnotation("content", item, item.note)
        end
    end
    UIManager:setDirty(hl.dialog, "ui")
    hl.ui:handleEvent(Event:new("AnnotationsModified", { item }))
end

local ON_BAR = { ["02_highlight"] = true, ["04_add_note"] = true, ["06_dictionary"] = true, ["12_search"] = true }
local function showMore(hl, index, boxes, extra, bar)
    local card
    local rows = extra or {}
    for id, make in ffiUtil.orderedPairs(hl._highlight_buttons) do
        if not ON_BAR[id] and not (index and id == "09_view_html") then
            local button = make(hl, index)
            if not button.show_in_highlight_dialog_func or button.show_in_highlight_dialog_func() then
                rows[#rows + 1] =
                    { button.text or (button.text_func and button.text_func()) or id, button.callback, button.enabled }
            end
        end
    end
    local frame = K.menuCard(rows, 210, function() UIManager:close(card) end)
    local x, y = K.near(frame, boxes)
    if bar then -- drops from its own button
        x = math.max(S(12), bar.x + bar.region.w - frame:getSize().w)
    end
    card = K.Float:new({ frame = frame, x = x, y = y })
    UIManager:show(card)
end

local function lastColor(hl) return K.get("last_color") or hl.view.highlight.saved_color or "yellow" end

-- new selection
K.replace(ReaderHighlight, "onShowHighlightMenu", "highlight", function(orig, hl, index)
    if index or not hl.selected_text then
        return orig(hl, index)
    end
    local boxes, last = boxesOf(hl), lastColor(hl)
    local function save(color)
        K.set("last_color", color)
        hl.selected_text.color = color
        local i = hl:saveHighlight(true)
        hl:onClose()
        return i
    end
    local row = HorizontalGroup:new({ align = "center" })
    for _i, c in ipairs(K.colors) do
        table.insert(row, K.dot(hl, c, false, function() save(c) end, _("Highlights the words in this colour.")))
    end
    table.insert(row, K.vline())
    table.insert(
        row,
        K.iconButton("note", _("Add note"), function()
            local i = save(last)
            if i then
                hl:editNote(i, true)
            end
        end)
    )
    table.insert(
        row,
        K.iconButton("dict", _("Dictionary"), function()
            hl:lookupDict()
            hl:onClose(true)
        end)
    )
    table.insert(row, K.iconButton("search", _("Search in book"), function() hl:onHighlightSearch() end))
    table.insert(
        row,
        K.iconButton("more", _("More"), function() showMore(hl, nil, boxes, nil, hl.highlight_dialog) end)
    )
    local frame = K.card(row)
    local x, y = K.near(frame, boxes)
    hl.highlight_dialog = K.Float:new({
        frame = frame,
        x = x,
        y = y,
        on_dismiss = function()
            hl.highlight_dialog = nil
            if hl.hold_pos then
                hl:clear()
            end
        end,
    })
    UIManager:show(hl.highlight_dialog, "[ui]")
end)

-- existing highlight
K.replace(ReaderHighlight, "showHighlightNoteOrDialog", "highlight", function(orig, hl, index)
    local item = hl.ui.annotation.annotations[index]
    if item.note and (item.note_format or item.note:match("^%s*[<#%[]")) then
        return orig(hl, index)
    end -- formatted note: KOReader's viewer
    local boxes, card = boxesOf(hl, index), nil
    local function close() UIManager:close(card) end
    local row = HorizontalGroup:new({ align = "center" })
    for _i, c in ipairs(K.colors) do
        table.insert(
            row,
            K.dot(hl, c, item.color == c, function()
                close()
                K.set("last_color", c)
                K.setColor(hl, index, c)
            end, _("Changes the highlight to this colour."))
        )
    end
    table.insert(row, K.vline())
    table.insert(
        row,
        K.iconButton("note", item.note and _("Edit note") or _("Add note"), function()
            close()
            hl:editNote(index)
        end)
    )
    table.insert(
        row,
        K.iconButton("search", _("Search in book"), function()
            close()
            hl.ui.search:searchText(item.text)
        end)
    )
    table.insert(
        row,
        K.iconButton("trash", _("Delete highlight"), function()
            if not item.note then
                close()
                hl:deleteHighlight(index)
                return
            end
            UIManager:show(require("ui/widget/confirmbox"):new({
                text = _("Delete this highlight and its note?"),
                ok_text = _("Delete"),
                ok_callback = function()
                    close()
                    hl:deleteHighlight(index)
                end,
            }))
        end)
    )
    table.insert(
        row,
        K.iconButton("more", _("More"), function()
            local extra = {
                {
                    _("Adjust ends, style…"),
                    function()
                        close()
                        hl:showHighlightDialog(index)
                    end,
                },
                {
                    _("Details"),
                    function()
                        close()
                        hl.ui.bookmark:showBookmarkDetails(index)
                    end,
                },
            }
            if item.note then
                table.insert(extra, 1, {
                    _("Delete note only"),
                    function()
                        close()
                        item.note = nil
                        hl.ui:handleEvent(
                            Event:new("AnnotationsModified", { item, nb_highlights_added = 1, nb_notes_added = -1 })
                        )
                        hl:writePdfAnnotation("content", item, "")
                        UIManager:setDirty(hl.dialog, "ui")
                    end,
                })
            end
            hl.selected_text = util.tableDeepCopy(item)
            showMore(hl, index, boxes, extra, card)
        end)
    )
    local content = row
    if item.note then
        local w, face = math.min(Screen:getWidth() - S(48), S(460)), K.ui(17)
        local text = TextBoxWidget:new({ text = item.note, face = face, width = w - S(24), line_height = 0.35 })
        local max = 7 * text:getLineHeight()
        if text:getSize().h > max then
            text:free()
            text = ScrollTextWidget:new({
                text = item.note,
                face = face,
                width = w - S(24),
                height = max,
                line_height = 0.35,
            })
        end
        local note = K.Tap:new({
            callback = function()
                close()
                hl:editNote(index)
            end,
            hint = _("Your note"),
            HorizontalGroup:new({ K.gap(12), text, K.gap(12) }),
        })
        content = VerticalGroup:new({ align = "center", K.vgap(12), note, K.vgap(10), K.hline(w), row })
    end
    local frame = K.card(content)
    local x, y = K.near(frame, boxes)
    card = K.Float:new({ frame = frame, x = x, y = y })
    if card.frame then
        UIManager:show(card)
    end
end)
