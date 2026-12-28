-- Notes: a page to write on. The passage stays in view, colours are one tap away, Save is one word.
local K = require("comfort_kit")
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
local S = K.S

K.needs("notes", ReaderBookmark, "ReaderBookmark", "setBookmarkNote", "removeItemByIndex")
local kind = K.kind

local Editor = InputContainer:extend({ is_always_active = true, covers_fullscreen = false })

function Editor:init()
    local W, H, side = Screen:getWidth(), Screen:getHeight(), S(20)
    self.dimen = Geom:new({ x = 0, y = 0, w = W, h = H })
    local anno, hl = self.annotation, self.ui.highlight
    local dummy = InputText:new({ text = "", width = W, parent = self, for_measurement_only = true })
    local kb = dummy:getKeyboardDimen().h
    dummy:onCloseKeyboard()
    dummy:onCloseWidget()
    local h = H - kb

    local head = OverlapGroup:new({
        dimen = Geom:new({ w = W, h = S(50) }),
        LeftContainer:new({
            dimen = Geom:new({ w = W, h = S(50) }),
            HorizontalGroup:new({
                K.gap(6),
                K.textButton(_("Cancel"), function() self:cancel() end, { plain = true, bold = false, size = 16 }),
            }),
        }),
        K.box(
            W,
            S(50),
            K.text(
                anno.chapter and anno.chapter ~= "" and anno.chapter or _("Note"),
                14,
                { color = K.GREY, max_width = math.floor(W * 0.5) }
            )
        ),
        RightContainer:new({
            dimen = Geom:new({ w = W, h = S(50) }),
            HorizontalGroup:new({
                K.textButton(_("Save"), function() self:save() end, { filled = true, size = 15, vpad = 5 }),
                K.gap(16),
            }),
        }),
    })
    local face = K.book(self.ui, 17)
    local quote = TextBoxWidget:new({
        text = (anno.text or ""):gsub("%s+", " "),
        face = face,
        width = W - 2 * side - S(14),
        line_height = 0.25,
        fgcolor = K.GREY,
    })
    if #quote.vertical_string_list > 3 then
        local lh = quote:getLineHeight()
        quote:free()
        quote = TextBoxWidget:new({
            text = (anno.text or ""):gsub("%s+", " "),
            face = face,
            width = W - 2 * side - S(14),
            line_height = 0.25,
            fgcolor = K.GREY,
            height = 3 * lh,
            height_adjust = true,
            height_overflow_show_ellipsis = true,
        })
    end
    local qh = quote:getSize().h
    local Bar = LineWidget:extend({
        paintTo = function(b, bb, x, y)
            local c = hl:getHighlightColor(anno.color)
            if require("ffi/blitbuffer").isColor8(c) then
                bb:paintRect(x, y, S(4), qh, c)
            else
                bb:paintRectRGB32(x, y, S(4), qh, c)
            end
        end,
    })
    local quote_row = HorizontalGroup:new({
        HorizontalGroup:new({ K.gap(20) }),
        Bar:new({ dimen = Geom:new({ w = S(4), h = qh }) }),
        K.gap(10),
        quote,
    })

    local foot = HorizontalGroup:new({ align = "center", K.gap(8) })
    if anno.drawer then
        self.dots = {}
        for _i, c in ipairs(K.colors) do
            local d = K.dot(hl, c, anno.color == c, function()
                K.set("last_color", c)
                K.setColor(hl, self.index, c)
                for _i, o in ipairs(self.dots) do
                    o[1].ring = o[1].color == c
                end
                UIManager:setDirty(self, "ui", self.region)
            end, _("Changes the highlight to this colour."))
            table.insert(self.dots, d)
            table.insert(foot, d)
        end
    end
    local input_h = h - S(50) - S(6) - qh - S(14) - S(K.CELL) - S(6)
    self.input = InputText:new({
        text = self.text or "",
        hint = _("Write a note…"),
        face = K.ui(19),
        width = W - 2 * side,
        height = input_h - S(10),
        scroll = true,
        bordersize = 0,
        padding = 0,
        margin = 0,
        parent = self,
        cursor_at_end = true,
    })
    self.frame = FrameContainer:new({
        background = K.WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        width = W,
        height = h,
        VerticalGroup:new({
            align = "left",
            head,
            K.vgap(6),
            quote_row,
            K.vgap(14),
            HorizontalGroup:new({ K.gap(20), self.input }),
            K.vgap(10),
            foot,
            K.vgap(6),
        }),
    })
    self[1] = self.frame
    self.region = Geom:new({ x = 0, y = 0, w = W, h = self.frame:getSize().h })
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
end
function Editor:paintTo(bb) self.frame:paintTo(bb, 0, 0) end
K.safePaint(Editor, "notes")
function Editor:onShow() UIManager:setDirty(self, "ui", self.region) end
function Editor:onShowKeyboard() self.input:onShowKeyboard() end
function Editor:getInputText() return self.input:getText() end
function Editor:shut()
    self.input:onCloseKeyboard()
    UIManager:close(self, "flashui")
end
function Editor:onClose()
    self:cancel()
    return true
end
function Editor:cancel()
    local function drop()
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
            ok_callback = drop,
        }))
    else
        drop()
    end
end
function Editor:save()
    local v = self.input:getText()
    self:shut()
    self.on_save(v ~= "" and v or nil)
end

K.replace(ReaderBookmark, "setBookmarkNote", "notes", function(orig, bm, item_or_index, is_new, new_note, done)
    local item = bm.bookmark_menu and item_or_index or nil
    local index = item and bm:getBookmarkItemIndex(item) or item_or_index
    local anno = bm.ui.annotation.annotations[index]
    local text = anno.note
    if new_note then
        text = text and text .. "\n\n" .. new_note or new_note
    end
    local before = kind(anno)
    local editor = Editor:new({
        ui = bm.ui,
        bookmark = bm,
        annotation = anno,
        index = index,
        is_new = is_new,
        text = text,
        on_save = function(value)
            anno.note = value -- first, so the words are kept whatever happens next
            local after = kind(anno)
            bm.ui.highlight:writePdfAnnotation("content", anno, value or "")
            if before ~= after then
                local d = before == "highlight" and 1 or -1
                bm.ui:handleEvent(
                    Event:new("AnnotationsModified", { anno, nb_highlights_added = -d, nb_notes_added = d })
                )
            end
            if item then
                item.note, item.type = value, after
                item.text = bm:getBookmarkItemText(item)
            end
            if done then
                done()
            end
        end,
    })
    UIManager:show(editor)
    editor:onShowKeyboard()
end)
