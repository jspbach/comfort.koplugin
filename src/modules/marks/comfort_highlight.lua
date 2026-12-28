-- Highlights: one slim bar (colours, then icons) instead of the grid of words.
-- Tapping a highlight shows the same bar, with its note on top if it has one.
--
--   new selection:        ● ● ● ● ● ●  │  note  dictionary  search  more
--   existing highlight:   ● ● ● ● ● ●  │  note  search  delete  more
local Kit = require("src/shared/comfort_kit")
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
local scale = Kit.scale

Kit.needs(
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

---Where the marked words are, to place the bar beside them.
---@param highlight ReaderHighlight
---@param index? number  the highlight's place in KOReader's list of annotations; nil for the new selection
---@return Geom[]? boxes  one for each line of text, in pixels on the screen; nil if KOReader knows none
local function boxesOf(highlight, index)
    local boxes = index and highlight:getHighlightVisibleBoxes(index)
        or (highlight.selected_text and (highlight.selected_text.sboxes or highlight.selected_text.pboxes))
    if boxes and highlight.ui.paging then
        -- in books with fixed pages (PDF), boxes are places on the page: turn them into places on the screen
        local page = index and highlight.ui.annotation.annotations[index].pos0.page or highlight.selected_text.pos0.page
        local on_screen = {}
        for _i, box in ipairs(boxes) do
            on_screen[#on_screen + 1] = highlight.view:pageToScreenTransform(page, box)
        end
        boxes = on_screen
    end
    return boxes
end

---Gives a highlight another colour, in the same steps as KOReader's own colour picker: in a PDF the mark is written to the file
---again, the page is drawn again, and KOReader's other parts are told.
---@param highlight ReaderHighlight  `ui.highlight`
---@param index number  the highlight's place in `ui.annotation.annotations`; there must be one
---@param color string  a slot of the palette, such as "yellow"
---@return any  whatever newer KOReader's function returns; nothing on older ones. No caller needs it
function Kit.setColor(highlight, index, color)
    local item = highlight.ui.annotation.annotations[index]
    if highlight.applyHighlightChanges then -- newer KOReader does all of it in one function
        item.color = color
        return highlight:applyHighlightChanges(item)
    end
    highlight:writePdfAnnotation("delete", item)
    item.color = color
    if highlight.ui.paging then
        highlight:writePdfAnnotation("save", item)
        if item.note then
            highlight:writePdfAnnotation("content", item, item.note)
        end
    end
    UIManager:setDirty(highlight.dialog, "ui")
    highlight.ui:handleEvent(Event:new("AnnotationsModified", { item }))
end

-- KOReader's buttons that the bar already has, by KOReader's own ids. "More" shows the others.
local ON_BAR = { ["02_highlight"] = true, ["04_add_note"] = true, ["06_dictionary"] = true, ["12_search"] = true }

---Shows the menu behind "More": some lines of ours, then every button that KOReader and other plugins have for a selection.
---Requires `highlight.selected_text`, which those buttons work on.
---@param highlight ReaderHighlight
---@param index? number        the existing highlight; nil for a new selection
---@param boxes? Geom[]        the marked words, to place the menu beside them
---@param first_rows? table[]  our lines, as Kit.menuCard takes them. KOReader's are added to this table
---@param bar? Float           the bar with the "More" button
local function showMore(highlight, index, boxes, first_rows, bar)
    local card
    local rows = first_rows or {}
    for id, make in ffiUtil.orderedPairs(highlight._highlight_buttons) do
        -- "View HTML" is only for a new selection
        if not ON_BAR[id] and not (index and id == "09_view_html") then
            local button = make(highlight, index)
            if not button.show_in_highlight_dialog_func or button.show_in_highlight_dialog_func() then
                rows[#rows + 1] =
                    { button.text or (button.text_func and button.text_func()) or id, button.callback, button.enabled }
            end
        end
    end
    local frame = Kit.menuCard(rows, 210, function() UIManager:close(card) end)
    local x, y = Kit.near(frame, boxes)
    if bar then
        -- "More" is the last button: the menu drops from it, with its right edge below the bar's
        x = math.max(scale(12), bar.x + bar.region.w - frame:getSize().w)
    end
    card = Kit.Float:new({ frame = frame, x = x, y = y })
    UIManager:show(card)
end

---The colour of a highlight made without choosing one: the last one used, else KOReader's default.
local function lastColor(highlight) return Kit.get("last_color") or highlight.view.highlight.saved_color or "yellow" end

-- ============================================================================
-- CORE: What the bar offers for a new selection
--
-- KOReader calls this function when a finger lets go of selected words. A colour saves the highlight at once.
-- To add, remove or reorder buttons, change the rows here. A button also needs its help in comfort_help.lua.
-- ============================================================================

Kit.replace(ReaderHighlight, "onShowHighlightMenu", "highlight", function(original, highlight, index)
    if index or not highlight.selected_text then
        return original(highlight, index)
    end
    local boxes, last = boxesOf(highlight), lastColor(highlight)
    ---Saves the selection as a highlight and closes the bar. Returns its index, or nil if KOReader couldn't save it.
    local function save(color)
        Kit.set("last_color", color)
        highlight.selected_text.color = color
        local saved_index = highlight:saveHighlight(true) -- true: KOReader may adjust the ends, as its own button does
        highlight:onClose()
        return saved_index
    end
    local row = HorizontalGroup:new({ align = "center" })
    for _i, slot in ipairs(Kit.colors) do
        table.insert(
            row,
            Kit.dot(highlight, slot, false, function() save(slot) end, _("Highlights the words in this colour."))
        )
    end
    table.insert(row, Kit.vline())
    table.insert(
        row,
        Kit.iconButton("note", _("Add note"), function()
            local saved_index = save(last)
            if saved_index then
                highlight:editNote(saved_index, true)
            end
        end)
    )
    table.insert(
        row,
        Kit.iconButton("dict", _("Dictionary"), function()
            highlight:lookupDict()
            highlight:onClose(true)
        end)
    )
    table.insert(row, Kit.iconButton("search", _("Search in book"), function() highlight:onHighlightSearch() end))
    table.insert(
        row,
        Kit.iconButton(
            "more",
            _("More"),
            function() showMore(highlight, nil, boxes, nil, highlight.highlight_dialog) end
        )
    )
    local frame = Kit.card(row)
    local x, y = Kit.near(frame, boxes)
    -- KOReader closes its own dialog through this field, so ours goes there
    highlight.highlight_dialog = Kit.Float:new({
        frame = frame,
        x = x,
        y = y,
        on_dismiss = function()
            highlight.highlight_dialog = nil
            if highlight.hold_pos then
                highlight:clear()
            end
        end,
    })
    UIManager:show(highlight.highlight_dialog, "[ui]")
end)

-- ---- an existing highlight -----------------------------------------------

local NOTE_WIDTH = 460 -- at most, on wide screens
local NOTE_LINES = 7 -- a longer note scrolls

---The reader's note, for the space above the bar. A tap on it opens the editor.
---@param note string
---@param on_tap function
---@return Widget note_view, number width  its width in pixels
local function noteView(note, on_tap)
    local width, face = math.min(Screen:getWidth() - scale(48), scale(NOTE_WIDTH)), Kit.ui(17)
    local text_width = width - scale(24) -- without the gaps at both sides
    local text = TextBoxWidget:new({ text = note, face = face, width = text_width, line_height = 0.35 })
    local max_height = NOTE_LINES * text:getLineHeight()
    if text:getSize().h > max_height then
        text:free()
        text = ScrollTextWidget:new({
            text = note,
            face = face,
            width = text_width,
            height = max_height,
            line_height = 0.35,
        })
    end
    local note_view = Kit.Tap:new({
        callback = on_tap,
        hint = _("Your note"),
        HorizontalGroup:new({ Kit.gap(12), text, Kit.gap(12) }),
    })
    return note_view, width
end

---Deletes a highlight's note and keeps the highlight, in the same steps as KOReader's own button.
---@param highlight ReaderHighlight
---@param item table  the annotation
local function deleteNote(highlight, item)
    item.note = nil
    -- for KOReader's statistics: one note fewer, one plain highlight more
    highlight.ui:handleEvent(Event:new("AnnotationsModified", { item, nb_highlights_added = 1, nb_notes_added = -1 }))
    highlight:writePdfAnnotation("content", item, "")
    UIManager:setDirty(highlight.dialog, "ui")
end

-- ============================================================================
-- CORE: What a tap on a highlight offers
--
-- KOReader calls this function for a tap on a highlight. A note in HTML or Markdown goes to KOReader's viewer, which can show
-- it; everything else gets the bar. To change its buttons, or which notes the bar shows itself, start here.
-- ============================================================================

Kit.replace(ReaderHighlight, "showHighlightNoteOrDialog", "highlight", function(original, highlight, index)
    local item = highlight.ui.annotation.annotations[index]
    -- a formatted note: marked as such, or its first character is "<", "#" or "[", as in "<p>Hello</p>" and "# Title"
    if item.note and (item.note_format or item.note:match("^%s*[<#%[]")) then
        return original(highlight, index)
    end
    local boxes, card = boxesOf(highlight, index), nil
    local function close() UIManager:close(card) end
    local function editNote()
        close()
        highlight:editNote(index)
    end

    -- the bar
    local row = HorizontalGroup:new({ align = "center" })
    for _i, slot in ipairs(Kit.colors) do
        table.insert(
            row,
            Kit.dot(highlight, slot, item.color == slot, function()
                close()
                Kit.set("last_color", slot)
                Kit.setColor(highlight, index, slot)
            end, _("Changes the highlight to this colour."))
        )
    end
    table.insert(row, Kit.vline())
    table.insert(row, Kit.iconButton("note", item.note and _("Edit note") or _("Add note"), editNote))
    table.insert(
        row,
        Kit.iconButton("search", _("Search in book"), function()
            close()
            highlight.ui.search:searchText(item.text)
        end)
    )
    table.insert(
        row,
        Kit.iconButton("trash", _("Delete highlight"), function()
            local function delete()
                close()
                highlight:deleteHighlight(index)
            end
            if not item.note then
                delete()
                return
            end
            -- a note is work, so ask first
            UIManager:show(require("ui/widget/confirmbox"):new({
                text = _("Delete this highlight and its note?"),
                ok_text = _("Delete"),
                ok_callback = delete,
            }))
        end)
    )
    table.insert(
        row,
        Kit.iconButton("more", _("More"), function()
            local first_rows = {
                {
                    _("Adjust ends, style…"),
                    function()
                        close()
                        highlight:showHighlightDialog(index)
                    end,
                },
                {
                    _("Details"),
                    function()
                        close()
                        highlight.ui.bookmark:showBookmarkDetails(index)
                    end,
                },
            }
            if item.note then
                table.insert(first_rows, 1, {
                    _("Delete note only"),
                    function()
                        close()
                        deleteNote(highlight, item)
                    end,
                })
            end
            -- KOReader's buttons work on a selection: give them this highlight as one
            highlight.selected_text = util.tableDeepCopy(item)
            showMore(highlight, index, boxes, first_rows, card)
        end)
    )

    -- the note above it, with a line between them
    local content = row
    if item.note then
        local note_view, width = noteView(item.note, editNote)
        content = VerticalGroup:new({
            align = "center",
            Kit.vgap(12),
            note_view,
            Kit.vgap(10),
            Kit.hline(width),
            row,
        })
    end
    local frame = Kit.card(content)
    local x, y = Kit.near(frame, boxes)
    card = Kit.Float:new({ frame = frame, x = x, y = y })
    if card.frame then
        UIManager:show(card)
    end
end)
