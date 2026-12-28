-- The note editor: a page to write on. The passage stays in view above it, and the highlight's colour can be changed below it.
local Kit = require("src/shared/comfort_kit")
local Device = require("device")
local Event = require("ui/event")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputText = require("ui/widget/inputtext")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local LeftContainer = require("ui/widget/container/leftcontainer")
local RightContainer = require("ui/widget/container/rightcontainer")
local ReaderBookmark = require("apps/reader/modules/readerbookmark")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = Device.screen
local _ = require("gettext")
local scale = Kit.scale

Kit.needs("notes", ReaderBookmark, "ReaderBookmark", "setBookmarkNote", "removeItemByIndex")

-- ---- the window --------------------------------------------------------
--
--   ┌────────────────────────────────────┐
--   │ Cancel        Loomings      [Save] │   HEADER_HEIGHT
--   │ ┃ Call me Ishmael. Some years ago… │   the passage, at most three lines, with a stripe in its colour
--   │                                    │
--   │ Write a note…                      │   the text field takes all the height that is left
--   │                                    │
--   │ ● ● ● ● ●                          │   colours, for highlights only
--   ├────────────────────────────────────┤
--   │ KOReader's keyboard                │

local HEADER_HEIGHT = 50
local SIDE_MARGIN = 20
local STRIPE_WIDTH, STRIPE_GAP = 4, 10 -- the coloured stripe, and the space between it and the passage
local GAP_ABOVE_PASSAGE, GAP_BELOW_PASSAGE = 6, 14
local GAP_BELOW_FIELD, GAP_AT_BOTTOM = 10, 6

---The window for writing one note. It closes itself after Save or Cancel.
---@class Editor
---@field ui ReaderUI
---@field bookmark ReaderBookmark
---@field annotation table  the highlight or bookmark, as KOReader stores it
---@field index number  its place in KOReader's list of annotations
---@field is_new? boolean  it was made for this note, so Cancel deletes it again
---@field text? string  the note to begin with
---@field on_save fun(note: string?)  called after the window has closed; nil means an empty note
---@field input InputText  the text field
---@field dots Widget[]  the colour buttons, for highlights only
---@field frame Widget  everything that is drawn
---@field region Geom  where the window is on the screen: all of it above the keyboard
local Editor = InputContainer:extend({ is_always_active = true, covers_fullscreen = false })

---The height of KOReader's keyboard at the current settings, in pixels. Only a text field can tell, so this makes one and drops it.
---@return number
function Editor:keyboardHeight()
    local probe = InputText:new({ text = "", width = self.dimen.w, parent = self, for_measurement_only = true })
    local height = probe:getKeyboardDimen().h
    probe:onCloseKeyboard()
    probe:onCloseWidget()
    return height
end

---The top line: Cancel, the chapter's title, Save.
---@return Widget
function Editor:header()
    local width, height = self.dimen.w, scale(HEADER_HEIGHT)
    local chapter = self.annotation.chapter
    return OverlapGroup:new({
        dimen = Geom:new({ w = width, h = height }),
        LeftContainer:new({
            dimen = Geom:new({ w = width, h = height }),
            HorizontalGroup:new({
                Kit.gap(6),
                Kit.textButton(_("Cancel"), function() self:cancel() end, { plain = true, bold = false, size = 16 }),
            }),
        }),
        Kit.box(
            width,
            height,
            Kit.text(
                chapter and chapter ~= "" and chapter or _("Note"),
                14,
                { color = Kit.GREY, max_width = math.floor(width * 0.5) }
            )
        ),
        RightContainer:new({
            dimen = Geom:new({ w = width, h = height }),
            HorizontalGroup:new({
                Kit.textButton(_("Save"), function() self:save() end, { filled = true, size = 15, vpad = 5 }),
                Kit.gap(16),
            }),
        }),
    })
end

---The passage the note is about, in grey and at most three lines.
---@return TextBoxWidget
function Editor:passage()
    local face = Kit.book(self.ui, 17)
    ---The passage as a text box; height nil means as high as the text needs.
    local function textBox(height)
        return TextBoxWidget:new({
            text = (self.annotation.text or ""):gsub("%s+", " "), -- line breaks and runs of spaces: "Call\n me" gives "Call me"
            face = face,
            width = self.dimen.w - 2 * scale(SIDE_MARGIN) - scale(STRIPE_WIDTH + STRIPE_GAP),
            line_height = 0.25, -- extra space between lines, as a part of the letter size
            fgcolor = Kit.GREY,
            height = height,
            height_adjust = height and true,
            height_overflow_show_ellipsis = height and true,
        })
    end
    local passage = textBox()
    if #passage.vertical_string_list > 3 then -- KOReader's list of the lines it broke the text into
        local three_lines = 3 * passage:getLineHeight()
        passage:free()
        passage = textBox(three_lines)
    end
    return passage
end

---The passage with its stripe. The stripe looks its colour up each time it is drawn, so a new colour shows at once.
---@param passage TextBoxWidget
---@return Widget
function Editor:passageRow(passage)
    local annotation, highlight = self.annotation, self.ui.highlight
    local stripe_height = passage:getSize().h
    local Stripe = LineWidget:extend({
        paintTo = function(_stripe, bb, x, y)
            Kit.fill(bb, x, y, scale(STRIPE_WIDTH), stripe_height, highlight:getHighlightColor(annotation.color))
        end,
    })
    return HorizontalGroup:new({
        HorizontalGroup:new({ Kit.gap(SIDE_MARGIN) }),
        Stripe:new({ dimen = Geom:new({ w = scale(STRIPE_WIDTH), h = stripe_height }) }),
        Kit.gap(STRIPE_GAP),
        passage,
    })
end

---The line of colours at the bottom. A tap changes the highlight at once, whether the note is saved or not. Empty for a bookmark.
---@return Widget
function Editor:colorRow()
    local annotation, highlight = self.annotation, self.ui.highlight
    local row = HorizontalGroup:new({ align = "center", Kit.gap(8) })
    if not annotation.drawer then -- a bookmark: only highlights have a drawing style
        return row
    end
    self.dots = {}
    for _i, color in ipairs(Kit.colors) do
        local dot = Kit.dot(highlight, color, annotation.color == color, function()
            Kit.set("last_color", color)
            Kit.setColor(highlight, self.index, color)
            for _j, other in ipairs(self.dots) do -- move the ring; other[1] is the dot inside its button
                other[1].ring = other[1].color == color
            end
            UIManager:setDirty(self, "ui", self.region)
        end, _("Changes the highlight to this colour."))
        table.insert(self.dots, dot)
        table.insert(row, dot)
    end
    return row
end

---Builds the window. Called by KOReader when it is made.
function Editor:init()
    local width, screen_height = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new({ x = 0, y = 0, w = width, h = screen_height })
    local height = screen_height - self:keyboardHeight()

    local header = self:header()
    local passage = self:passage()
    local passage_row = self:passageRow(passage)
    local color_row = self:colorRow()

    -- the text field gets what the other parts leave
    local field_height = height
        - scale(HEADER_HEIGHT)
        - scale(GAP_ABOVE_PASSAGE)
        - passage:getSize().h
        - scale(GAP_BELOW_PASSAGE)
        - scale(GAP_BELOW_FIELD)
        - scale(Kit.CELL) -- the colours
        - scale(GAP_AT_BOTTOM)
    self.input = InputText:new({
        text = self.text or "",
        hint = _("Write a note…"),
        face = Kit.ui(19),
        width = width - 2 * scale(SIDE_MARGIN),
        height = field_height,
        scroll = true,
        bordersize = 0,
        padding = 0,
        margin = 0,
        parent = self,
        cursor_at_end = true,
    })
    self.frame = FrameContainer:new({
        background = Kit.WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        width = width,
        height = height,
        VerticalGroup:new({
            align = "left",
            header,
            Kit.vgap(GAP_ABOVE_PASSAGE),
            passage_row,
            Kit.vgap(GAP_BELOW_PASSAGE),
            HorizontalGroup:new({ Kit.gap(SIDE_MARGIN), self.input }),
            Kit.vgap(GAP_BELOW_FIELD),
            color_row,
            Kit.vgap(GAP_AT_BOTTOM),
        }),
    })
    self[1] = self.frame
    self.region = Geom:new({ x = 0, y = 0, w = width, h = self.frame:getSize().h })
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
end

---Draws the window at the top of the screen.
---@param bb BlitBuffer
function Editor:paintTo(bb) self.frame:paintTo(bb, 0, 0) end
Kit.safePaint(Editor, "notes")

---Refreshes the window's part of the screen when it opens.
function Editor:onShow() UIManager:setDirty(self, "ui", self.region) end

---Opens the keyboard. Call it after the window is shown.
function Editor:onShowKeyboard() self.input:onShowKeyboard() end

---What is written now. KOReader's own input dialogs have a function of this name too.
---@return string
function Editor:getInputText() return self.input:getText() end

---Closes the window and the keyboard, and does nothing about the note.
function Editor:shut()
    self.input:onCloseKeyboard()
    UIManager:close(self, "flashui")
end

---The Back key: the same as Cancel.
---@return true
function Editor:onClose()
    self:cancel()
    return true
end

---Closes without saving; asks first if something was written. A highlight that was made only for this note is deleted again.
function Editor:cancel()
    ---Closes for good.
    local function discard()
        self:shut()
        if self.is_new then
            self.bookmark:removeItemByIndex(self.index)
        end
    end
    if self.input:getText() ~= (self.text or "") then
        UIManager:show(require("ui/widget/confirmbox"):new({
            text = _("Discard what you wrote?"),
            ok_text = _("Discard"),
            cancel_text = _("Keep writing"),
            ok_callback = discard,
        }))
    else
        discard()
    end
end

---Closes and hands the note to `on_save`. An empty note counts as none.
function Editor:save()
    local note = self.input:getText()
    self:shut()
    self.on_save(note ~= "" and note or nil)
end

-- ---- taking over -------------------------------------------------------

---Replaces KOReader's note dialog: opens the editor, and stores what comes back the way KOReader does.
---@param item_or_index table|number  a row of KOReader's own list while that is open, else the annotation's index
---@param is_new? boolean  the highlight was made for this note
---@param new_note? string  text to add below the note there is
---@param on_done? function  called after saving, not after Cancel
Kit.replace(
    ReaderBookmark,
    "setBookmarkNote",
    "notes",
    function(_original, bookmark, item_or_index, is_new, new_note, on_done)
        local item = bookmark.bookmark_menu and item_or_index or nil
        local index = item and bookmark:getBookmarkItemIndex(item) or item_or_index
        local annotation = bookmark.ui.annotation.annotations[index]
        local text = annotation.note
        if new_note then
            text = text and text .. "\n\n" .. new_note or new_note
        end
        local kind_before = Kit.kind(annotation)
        local editor = Editor:new({
            ui = bookmark.ui,
            bookmark = bookmark,
            annotation = annotation,
            index = index,
            is_new = is_new,
            text = text,
            on_save = function(note)
                annotation.note = note -- first, so the words are kept whatever happens next
                local kind_after = Kit.kind(annotation)
                bookmark.ui.highlight:writePdfAnnotation("content", annotation, note or "")
                if kind_before ~= kind_after then
                    -- KOReader counts highlights and notes apart: one more here is one less there
                    local more_notes = kind_before == "highlight" and 1 or -1
                    bookmark.ui:handleEvent(
                        Event:new(
                            "AnnotationsModified",
                            { annotation, nb_highlights_added = -more_notes, nb_notes_added = more_notes }
                        )
                    )
                end
                if item then -- KOReader's list is open: update its row
                    item.note, item.type = note, kind_after
                    item.text = bookmark:getBookmarkItemText(item)
                end
                if on_done then
                    on_done()
                end
            end,
        })
        UIManager:show(editor)
        editor:onShowKeyboard()
    end
)
