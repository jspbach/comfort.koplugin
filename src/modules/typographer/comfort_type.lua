-- Looks and Type, behind "Aa": which look this book wears, and the type settings that matter, each with a lesson.
-- One window with pages in it. A page is a function that returns its title, rows and footer; the window does the rest.
--
-- The rows come from three places, so there is no list of settings here: what KOReader has (comfort_controls.lua), what
-- to call it, in which order, and what to say about it (lessons/*.md), and what the reader wants to see.
--
-- In this file, from top to bottom: things to paint, rows, pages, the window, changing a setting, looks, lessons, touch.
local Kit = require("src/shared/comfort_kit")
local Controls = require("src/modules/typographer/comfort_controls")
local Lessons = require("src/modules/typographer/comfort_lessons")
local Looks = require("src/modules/typographer/comfort_looks")
local Measure = require("src/modules/typographer/comfort_measure")
local Rows = require("src/modules/typographer/comfort_rows")
local Device = require("device")
local Event = require("ui/event")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local ReaderStyleTweak = require("apps/reader/modules/readerstyletweak")
local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local scale = Kit.scale
local same = Controls.same

Kit.needs(
    "type",
    ReaderStyleTweak,
    "ReaderStyleTweak",
    "isTweakEnabled",
    "resolveConflictsBeforeEnabling",
    "updateCssText"
)

---What a page function returns: everything the window needs to show it.
---@class TypePage
---@field title? string       in the header, beside the back button; missing on the two tabs
---@field tabs? "looks"|"type"  for the two tabs: the header shows both words, and this one is lit
---@field tall? boolean       covers the whole screen, instead of leaving a part of the book in view
---@field rows Row[]          as comfort_rows.lua wants them
---@field first? number       the row to start at
---@field info? fun()         gives the title an i button that does this
---@field foot? fun(): Widget?, Widget?  makes what stands in the footer, at the left and at the right

local Type = {}
-- Sizes in design units, as everywhere: Kit.scale turns them into pixels.
local HEADER_HEIGHT, FOOTER_HEIGHT = 62, 58
local LEFT_MARGIN, RIGHT_MARGIN = 28, 30
local NAME_LEFT = 58 -- where the name of a setting begins, to the right of its i
local SWITCH_WIDTH = 52
local SHEET_SHARE = 0.76 -- of the screen's height: the rest shows the page change
local PAUSE_SECONDS = 0.7 -- without a tap, then the book is laid out

-- ---- small painted things --------------------------------------------------
-- They all paint straight onto `bb`. `y` and `h` are the top and the height of the row they are in, in pixels, and they
-- centre themselves in it. Controls stand at the right end of a row, so they get `right`, the x where they must end, and
-- return how wide they are.

---Paints a widget centred between the top and the bottom of a row.
local function paintCentred(bb, widget, x, y, h) widget:paintTo(bb, x, y + math.floor((h - widget:getSize().h) / 2)) end

---Paints a switch: a black pill with its white knob at the right when it is on, a hollow one with a black knob at the left
---when it is off.
---@param x number  its left edge; it is SWITCH_WIDTH wide
local function paintSwitch(bb, x, y, h, is_on)
    local width, height, radius, border = scale(SWITCH_WIDTH), scale(30), scale(15), scale(2)
    local top = y + math.floor((h - height) / 2)
    bb:paintRoundedRect(x, top, width, height, Kit.BLACK, radius)
    if not is_on then -- hollow it out
        bb:paintRoundedRect(
            x + border,
            top + border,
            width - 2 * border,
            height - 2 * border,
            Kit.WHITE,
            radius - border
        )
    end
    local knob, gap_beside_knob = scale(18), scale(6)
    local knob_left = is_on and x + width - knob - gap_beside_knob or x + gap_beside_knob
    local knob_top = top + math.floor((height - knob) / 2)
    bb:paintRoundedRect(knob_left, knob_top, knob, knob, is_on and Kit.WHITE or Kit.BLACK, math.floor(knob / 2))
end

---Paints a pill cut into words, of which one is chosen and black, and makes each word tappable.
---
---    ╭────────┬────────┬──────────────╮
---    │  Book  │██Left██│  Both edges  │
---    ╰────────┴────────┴──────────────╯
---@param options table[]  { value, word } for each part
---@param value any  the chosen value; if it is none of the options, no word is black
---@param pick fun(value: any)  called with the value of the word that was tapped
---@return number width  in pixels
local function paintChoice(row, bb, right, y, h, options, value, pick)
    -- how wide each part is: its word, and the same gap on both sides
    local gap_beside_word = scale(11)
    local width, parts = 0, {}
    for i, option in ipairs(options) do
        local chosen = same(option[1], value)
        local color = chosen and Kit.WHITE or Kit.BLACK
        local word = row:text("option" .. i, option[2], 14, { bold = chosen, color = color })
        parts[i] = { word = word, width = word:getSize().w + 2 * gap_beside_word }
        width = width + parts[i].width
    end

    -- the hollow pill: a black one, and a white one inside it. The border lies half outside and half inside the parts.
    local line, height = scale(1), scale(38)
    local left, top = right - width, y + math.floor((h - height) / 2)
    bb:paintRoundedRect(left - line, top - line, width + 2 * line, height + 2 * line, Kit.BLACK, scale(19))
    bb:paintRoundedRect(left + line, top + line, width - 2 * line, height - 2 * line, Kit.WHITE, scale(17))

    local part_left = left
    for i, option in ipairs(options) do
        local part_width = parts[i].width
        if same(option[1], value) then
            -- Black and round at both ends. Then square again at each end that isn't an end of the pill.
            local half = math.floor(part_width / 2)
            bb:paintRoundedRect(part_left, top, part_width, height, Kit.BLACK, scale(18))
            if i > 1 then
                bb:paintRect(part_left, top, half, height, Kit.BLACK)
            end
            if i < #options then
                bb:paintRect(part_left + half, top, part_width - half, height, Kit.BLACK)
            end
        end
        paintCentred(bb, parts[i].word, part_left + gap_beside_word, y, h)
        row:zone(part_left, part_width, function() pick(option[1]) end)
        part_left = part_left + part_width
    end
    return width
end

---Paints a row of small squares that can each be on (black) or off, such as H1 to H6, and makes each tappable.
---@param options table[]  { id, word } for each chip
---@param value boolean[]  which ones are on, in the order of `options`
---@param flip fun(i: number)  called with the number of the chip that was tapped
---@return number width  in pixels
local function paintChips(row, bb, right, y, h, options, value, flip)
    local size, gap, line = scale(36), scale(5), scale(1)
    local top = y + math.floor((h - size) / 2)
    local chip_left = right
    for i = #options, 1, -1 do -- from the right end to the left; each chip has a gap to its right
        chip_left = chip_left - size - gap
        bb:paintRoundedRect(chip_left, top, size, size, Kit.BLACK, scale(8))
        if not value[i] then -- hollow it out
            bb:paintRoundedRect(chip_left + line, top + line, size - 2 * line, size - 2 * line, Kit.WHITE, scale(7))
        end
        local color = value[i] and Kit.WHITE or Kit.BLACK
        local word = row:text("chip" .. i, options[i][2], 13, { bold = true, color = color })
        paintCentred(bb, word, chip_left + math.floor((size - word:getSize().w) / 2), y, h)
        row:zone(chip_left, size + gap, function() flip(i) end)
    end
    return right - chip_left
end

---Paints a value between a minus and a plus, and makes both halves tappable: a thumb that lands on the value counts for the
---nearer sign.
---
---    │   −    │   18.5    │   +    │   what is painted: sign_room, value_room, sign_room
---    │     less     │     more     │   what can be tapped
---@param text string  the value, as shown
---@param less? fun()  what a tap on the minus does; nil at the end of the range: the sign is grey, and a tap does nothing
---@param more? fun()  the same for the plus
---@return number width  in pixels
local function paintStep(row, bb, right, y, h, text, less, more)
    local value = row:text("value", text, 17, { bold = true })
    local value_width = value:getSize().w
    -- the room for the value has a least width, so that the signs don't move with every step
    local sign_room, value_room = scale(48), math.max(scale(58), value_width + scale(10))
    local left = right - 2 * sign_room - value_room

    local middle_y, arm, thickness = y + math.floor(h / 2), scale(8), math.max(2, scale(1.6))
    ---One bar for a minus, a second one across it for a plus.
    local function paintSign(middle_x, is_plus, active)
        local color = active and Kit.BLACK or Kit.HAIR
        bb:paintRect(middle_x - arm, middle_y - math.floor(thickness / 2), 2 * arm, thickness, color)
        if is_plus then
            bb:paintRect(middle_x - math.floor(thickness / 2), middle_y - arm, thickness, 2 * arm, color)
        end
    end
    paintSign(left + math.floor(sign_room / 2), false, less)
    paintSign(right - math.floor(sign_room / 2), true, more)
    paintCentred(bb, value, left + sign_room + math.floor((value_room - value_width) / 2), y, h)

    -- a zone that does nothing is still needed at the end of the range: else the tap would go to the row
    local half = sign_room + math.floor(value_room / 2)
    row:zone(left, half, less or function() end)
    row:zone(left + half, half + scale(12), more or function() end)
    return 2 * sign_room + value_room
end

---Paints a button inside a row, and makes it tappable. Unlike the controls it is placed by its own top left corner.
---@param slot string  a name for its text, different for each button of the row
---@param filled boolean  black, for the main one
---@param tapped fun()
---@return number x  where the next button can begin
local function paintButton(row, bb, x, y, slot, text, filled, tapped)
    local word = row:text(slot, text, 15, { bold = true, color = filled and Kit.WHITE or Kit.BLACK })
    local gap_beside_word, border = scale(16), scale(1.5)
    local width, height = word:getSize().w + 2 * gap_beside_word, scale(40)
    bb:paintRoundedRect(x, y, width, height, Kit.BLACK, scale(20))
    if not filled then -- hollow it out
        bb:paintRoundedRect(x + border, y + border, width - 2 * border, height - 2 * border, Kit.WHITE, scale(18))
    end
    paintCentred(bb, word, x + gap_beside_word, y, height)
    row:zone(x, width, tapped)
    return x + width + scale(10)
end

---Paints the thin line at the bottom of a row, between the margins.
local function paintDivider(bb, x, y, w, h)
    local line = scale(1)
    bb:paintRect(x + scale(LEFT_MARGIN), y + h - line, w - scale(LEFT_MARGIN) - scale(RIGHT_MARGIN), line, Kit.HAIR)
end

-- ---- rows ------------------------------------------------------------------

---A row with a paragraph, as tall as its text needs.
---@param text string
---@param width number  of the row, in pixels
---@param size number  font size
---@param options? { face?: table, bold?: boolean, line_height?: number, shade?: boolean, pad?: number }
---  `shade` = on grey; `pad` = space above and below the text, in design units (default 9)
---@return Row
local function paragraph(text, width, size, options)
    options = options or {}
    local box = TextBoxWidget:new({
        text = text,
        face = options.face or Kit.ui(size),
        bold = options.bold,
        width = width - scale(LEFT_MARGIN) - scale(RIGHT_MARGIN),
        line_height = options.line_height or 0.25,
        bgcolor = options.shade and Kit.SHADE or nil,
    })
    local pad = options.pad or 9
    return {
        h = math.ceil(box:getSize().h / scale(1)) + 2 * pad, -- rows are measured in design units, the box in pixels
        paint = function(_row, bb, x, y, w, h)
            if options.shade then
                bb:paintRect(x, y, w, h, Kit.SHADE)
            end
            box:paintTo(bb, x + scale(LEFT_MARGIN), y + scale(pad))
        end,
    }
end

---A row with a small bold heading, close to what comes below it.
local function heading(text)
    return {
        h = 38,
        paint = function(row, bb, x, y, w, h)
            row:text("name", text, 15, { bold = true, max_width = w - scale(60) })
                :paintTo(bb, x + scale(LEFT_MARGIN), y + h - scale(26))
        end,
    }
end

---Paints the control of a setting at the right end of its row, in the form its kind asks for, and makes it tappable.
---@param window TypeWindow
---@param control Control  see the top of comfort_controls.lua for the kinds
---@param value any  what it shows: the value that waits, or the book's
---@param w number  the width of the row, in pixels
---@return number width  how much of the row's right end it takes, in pixels
local function paintControl(row, bb, window, control, value, right, y, w, h)
    local function choose(new_value) window:change(control, new_value) end

    if control.kind == "switch" then
        local width = scale(SWITCH_WIDTH)
        paintSwitch(bb, right - width, y, h, value == control.on)
        -- the zone is wider than the switch: it begins to the left of it and ends in the margin
        local zone_left, zone_width = right - scale(110), scale(110) + scale(RIGHT_MARGIN) - scale(14)
        row:zone(zone_left, zone_width, function() choose(value == control.on and control.off or control.on) end)
        return width
    elseif control.kind == "choice" then
        return paintChoice(row, bb, right, y, h, control.options, value, choose)
    elseif control.kind == "chips" then
        return paintChips(row, bb, right, y, h, control.options, value, function(flipped)
            -- a new list, as the old one is still what the book has
            local new_value = {}
            for i = 1, #control.options do
                new_value[i] = value[i] or false
            end
            new_value[flipped] = not new_value[flipped]
            choose(new_value)
        end)
    elseif control.kind == "step" then
        local less, more = control.move(value, -1), control.move(value, 1) -- nil at the end; false is a value
        return paintStep(
            row,
            bb,
            right,
            y,
            h,
            control.show(value),
            less ~= nil and function() choose(less) end or nil,
            more ~= nil and function() choose(more) end or nil
        )
    end
    -- "open": the value and an arrow, which lead to a page of its own
    paintCentred(bb, window.arrow, right - scale(18), y, h)
    local shown_value = row:text("value", control.show(value), 17, { max_width = math.floor(w * 0.5) })
    local width = shown_value:getSize().w + scale(24)
    paintCentred(bb, shown_value, right - width, y, h)
    row:zone(right - width - scale(20), width + scale(40), function() window:open(control.screen, control) end)
    return width
end

---The row of one setting.
---
---    │ (i)  Name of the setting            its control │
---    │      what is worth saying about it              │
---
---A tap on the i, or a long press anywhere, opens its lesson.
---@param window TypeWindow
---@param control Control
---@param entry? LessonEntry  its lesson, which also gives it its name; nil if nobody has written one
---@return Row  with `control` added, by which the window finds the row to refresh
function Type.settingRow(window, control, entry)
    local name = entry and entry.name or control.title or control.name or control.id
    return {
        h = 52,
        control = control,
        held = function() window:lesson(control, entry) end,
        paint = function(row, bb, x, y, w, h)
            local value, waiting = window:value(control)
            paintCentred(bb, window.info, x + scale(23), y, h)
            row:zone(x, scale(NAME_LEFT), function() window:lesson(control, entry) end)
            local right = x + w - scale(RIGHT_MARGIN)
            local control_width = paintControl(row, bb, window, control, value, right, y, w, h)

            -- the name in the room that is left, bold while its new value waits
            local name_left = x + scale(NAME_LEFT)
            local name_room = w - scale(NAME_LEFT) - scale(RIGHT_MARGIN) - control_width - scale(12)
            local note = window:noteFor(control, value, waiting)
            local title = row:text("name", name, 16, { bold = waiting, max_width = name_room })
            if note then
                -- name and note as one block in the middle of the row, a little closer than their line heights
                local small = row:text("note", note, 13, { color = Kit.GREY, max_width = name_room })
                local block_height = title:getSize().h + small:getSize().h - scale(3)
                local block_top = y + math.floor((h - block_height) / 2)
                title:paintTo(bb, name_left, block_top)
                small:paintTo(bb, name_left, block_top + block_height - small:getSize().h)
            else
                paintCentred(bb, title, name_left, y, h)
            end
            paintDivider(bb, x, y, w, h)
        end,
    }
end

-- ---- pages -----------------------------------------------------------------

---The pages by name. Each is a function(window, argument) that returns a TypePage; `Window:open(name, argument)` shows it.
---To add a page, add a function here.
local Pages = {}

---A date for a sentence: "5 Mar". Empty if there is none.
local function dayOf(date)
    -- without the 0 in front: "05 Mar" gives "5 Mar"
    return date and os.date("%d %b", date):gsub("^0", "") or ""
end

---The names of some settings in one line: "Font, Font size, 2 more".
---@param set ControlSet
---@param ids string[]
---@param most number  how many to name; the others are only counted
local function listNames(set, ids, most)
    local names = {}
    for i, id in ipairs(ids) do
        if i > most then
            names[#names + 1] = T(_("%1 more"), #ids - most)
            break
        end
        names[#names + 1] = Type.nameOf(set, id)
    end
    return table.concat(names, ", ")
end

---What to call a setting: as its lesson does, else as KOReader does.
---@param set ControlSet
---@param id string  of a control in the set, or of a lesson
---@return string
function Type.nameOf(set, id)
    local entry = Lessons.index().by[id]
    return entry and entry.name or set.by[id].title or set.by[id].name or id
end

-- ============================================================================
-- CORE: What the Looks tab says about this book, and what it offers
--
-- A look can have changed since this book put it on, and so can the book. Each case gets its own sentence and its own
-- buttons:
--
--   nothing differs            "This book wears …"          no buttons
--   no look was ever put on    the nearest one              save this as a look, or put the nearest on
--   only the book changed      what is different here       put back, or keep it in the look
--   only the look changed      what changed since           update this book
--   both changed               both lists                   update but keep mine, or update all
--
-- Which case it is comes from Looks.state (comfort_looks.lua). To change the wording or the choices, start here.
-- ============================================================================

---The words and buttons at the top of Looks.
---@param window TypeWindow
---@param state LookState  from Looks.state
---@return string title
---@return string line  the smaller text below it
---@return table[] buttons  { text, what a tap does }, the main one first; empty if there is nothing to decide
function Type.words(window, state)
    local set, name = window.set, Looks.name(state.look)
    local differ_count = #state.differs
    local function wear(keep)
        return function() window:wear(state.look, keep) end
    end
    local function update()
        return function() window:updateLook(state.look) end
    end
    if differ_count == 0 then
        return T(_("This book wears %1."), name), _("Every setting in the look matches."), {}
    elseif not state.sure then -- no look was put on here: this one is only the nearest
        local line = differ_count == 1
                and T(_("Nearest: %1. One setting differs: %2."), name, listNames(set, state.differs, 3))
            or T(_("Nearest: %1. %2 settings differ: %3."), name, differ_count, listNames(set, state.differs, 3))
        return _("This book has its own look."),
            line,
            {
                { _("Save as a look"), function() window:newLook() end },
                { T(_("Put on %1"), name), wear() },
            }
    elseif #state.look_changed == 0 then -- only the book changed
        local line
        if differ_count == 1 then
            local control, values = set.by[state.differs[1]], Looks.values(set, state.look)
            line = T(
                _("One thing is different here: %1 is %2. The look says %3."),
                Type.nameOf(set, control.id),
                control.show(control.get()),
                control.show(values[control.id])
            )
        else
            line = T(_("%1 things are different here: %2."), differ_count, listNames(set, state.differs, 4))
        end
        return T(_("This book wears %1."), name),
            line,
            { { _("Put back"), wear() }, { _("Keep in the look"), update() } }
    elseif #state.book_changed == 0 then -- only the look changed
        return T(_("%1 has changed."), name),
            T(
                _("You put it on here on %1. Different since then: %2."),
                dayOf(state.date),
                listNames(set, state.differs, 4)
            ),
            { { _("Update this book"), wear() } }
    end
    return T(_("%1 has changed, and so has this book."), name),
        T(
            _("The look: %1. This book: %2."),
            listNames(set, state.look_changed, 3),
            listNames(set, state.book_changed, 3)
        ),
        { { _("Update, keep mine"), wear(state.book_changed) }, { _("Update all"), wear() } }
end

-- ---- the Looks tab ---------------------------------------------------------

---The row of one look: its name in the book's font, and how far it is from this book. A tap puts it on.
---@param worn boolean  this book wears it: grey behind it, and bold
---@param note string  the small text below the name
local function lookRow(window, name, worn, note)
    return {
        h = 60,
        tapped = function() window:wear(name) end,
        held = function() window:open("inside", name) end,
        paint = function(row, bb, x, y, w, h)
            if worn then
                bb:paintRect(x, y, w, h, Kit.SHADE)
            end
            local label = Looks.name(name) .. (name == Looks.DEFAULT and "  ★" or "")
            local size, text_left, text_room = 20, x + scale(LEFT_MARGIN), w - scale(LEFT_MARGIN) - scale(80)
            row:text("name", label, size, { face = Kit.book(window.ui, size), bold = worn, max_width = text_room })
                :paintTo(bb, text_left, y + scale(6))
            local small = row:text("note", note, 13, { color = Kit.GREY, max_width = text_room })
            small:paintTo(bb, text_left, y + h - small:getSize().h - scale(5))
            -- the i at the right, with a zone that reaches to the edge
            paintCentred(bb, window.info, x + w - scale(RIGHT_MARGIN) - scale(25), y, h)
            row:zone(x + w - scale(74), scale(74), function() window:open("inside", name) end)
            paintDivider(bb, x, y, w, h)
        end,
    }
end

---The Looks tab: what this book wears, what can be done about it, and every look there is.
---@param window TypeWindow
---@return TypePage
function Pages.looks(window)
    local set, width = window.set, window.dimen.w
    local state = window.state
    local title, line, buttons = Type.words(window, state)
    local rows = {
        paragraph(title, width, 22, { face = Kit.book(window.ui, 22), bold = true, pad = 8, line_height = 0.1 }),
        paragraph(line, width, 15, { pad = 0 }),
    }
    if #buttons > 0 then
        rows[#rows + 1] = {
            h = 62,
            paint = function(row, bb, x, y)
                local button_left = x + scale(LEFT_MARGIN)
                for i, button in ipairs(buttons) do
                    button_left =
                        paintButton(row, bb, button_left, y + scale(12), "button" .. i, button[1], i == 1, button[2])
                end
            end,
        }
    end
    if not Looks.available(set) then
        rows[#rows + 1] = paragraph(_("Turn on KOReader's Profiles plugin to save looks of your own."), width, 15)
    end
    rows[#rows + 1] = heading(_("Your looks"))
    local book = Looks.book(set)
    for _i, name in ipairs(Looks.list(set)) do
        local worn = name == state.look and (state.sure or #state.differs == 0)
        local differ_count = #Looks.diff(set, Looks.values(set, name), book)
        local note = differ_count == 0 and _("Same as this book")
            or differ_count == 1 and _("1 difference")
            or T(_("%1 differences"), differ_count)
        rows[#rows + 1] = lookRow(window, name, worn, note)
    end
    return {
        tabs = "looks",
        rows = rows,
        foot = function()
            return Looks.available(set)
                    and Kit.textButton(
                        _("Save this book as a look"),
                        function() window:newLook() end,
                        { plain = true, bold = false }
                    )
                or nil
        end,
    }
end

-- ---- inside a look ---------------------------------------------------------

---A row with three columns: a setting, what the look says, and what the book has.
local function compareRow(name, look_value, book_value, bold)
    return {
        h = 42,
        paint = function(row, bb, x, y, w, h)
            ---`share` = how much of the row's width the text may take
            local function paintColumn(slot, text, left, share)
                local shown_text = row:text(slot, text, 15, { bold = bold, max_width = math.floor(w * share) })
                paintCentred(bb, shown_text, left, y, h)
            end
            paintColumn("name", name, x + scale(LEFT_MARGIN), 0.36)
            paintColumn("look", look_value, x + math.floor(w * 0.43), 0.29)
            paintColumn("book", book_value, x + math.floor(w * 0.74), 0.2)
            paintDivider(bb, x, y, w, h)
        end,
    }
end

---The ids of all settings that a look speaks about: in the order of the lessons, then the ones without a lesson.
local function idsInOrder(set, values)
    local order, seen = {}, {}
    for _i, entry in ipairs(Lessons.index().all) do
        for _j, id in ipairs(entry.ids) do
            if set.by[id] and values[id] ~= nil and not seen[id] then
                order[#order + 1], seen[id] = id, true
            end
        end
    end
    for _i, control in ipairs(set.list) do
        if values[control.id] ~= nil and not seen[control.id] then
            order[#order + 1] = control.id
        end
    end
    return order
end

---Everything a look says, beside what the book has.
---@param window TypeWindow
---@param name string  the look's id
---@return TypePage
function Pages.inside(window, name)
    local set, width = window.set, window.dimen.w
    local values, book = Looks.values(set, name) or {}, Looks.book(set)
    local differs = {}
    for _i, id in ipairs(Looks.diff(set, values, book)) do
        differs[id] = true
    end
    -- what differs first; then the rest, without the switches that are off in both
    local different, equal, hidden_count = {}, {}, 0
    for _i, id in ipairs(idsInOrder(set, values)) do
        local control = set.by[id]
        local look_value = control.show(values[id])
        if differs[id] then
            different[#different + 1] = compareRow(Type.nameOf(set, id), look_value, control.show(book[id]), true)
        elseif control.single and not values[id] and not window.show_all then
            hidden_count = hidden_count + 1
        else
            equal[#equal + 1] = compareRow(Type.nameOf(set, id), look_value, _("same"), false)
        end
    end
    local rows = { compareRow("", _("This look"), _("This book"), false) }
    for _i, part in ipairs({ different, equal }) do
        for _j, row in ipairs(part) do
            rows[#rows + 1] = row
        end
    end
    if hidden_count > 0 then
        rows[#rows + 1] = {
            h = 52,
            paint = function(row, bb, x, y, _width, h)
                local text = row:text("name", T(_("Show %1 more that are off"), hidden_count), 15, { bold = true })
                paintCentred(bb, text, x + scale(LEFT_MARGIN), y, h)
            end,
            tapped = function()
                window.show_all = true
                window:rebuild()
            end,
        }
    end
    local is_default = name == Looks.DEFAULT
    if is_default then
        rows[#rows + 1] = paragraph(
            _("New books start with this. Books you've opened before keep the font, sizes and margins they had."),
            width,
            14
        )
    end
    return {
        title = Looks.name(name),
        tall = true,
        rows = rows,
        foot = function()
            local group = HorizontalGroup:new({
                align = "center",
                Kit.textButton(_("Put on"), function() window:wear(name) end, { filled = true }),
                Kit.gap(8),
                Kit.textButton(_("Update from this book"), function() window:updateLook(name) end),
            })
            if not is_default then
                table.insert(group, Kit.gap(2))
                table.insert(
                    group,
                    Kit.iconButton("note", _("Rename"), function() window:renameLook(name) end, { size = 22 })
                )
                table.insert(
                    group,
                    Kit.iconButton("trash", _("Delete look"), function() window:deleteLook(name) end, { size = 22 })
                )
            end
            return group
        end,
    }
end

-- ============================================================================
-- CORE: Which settings show on the Type tab, and in which order
--
-- Order and stars come from lessons/*.md: to move a setting or to show it by default, change it there. What the reader
-- ticks under "Choose what shows" wins over the stars. Change this code only to change those rules themselves.
-- ============================================================================

---Whether a setting is on the tab: the reader's word, else the ★ in the lessons.
---@param entry? LessonEntry
---@param control Control
---@return boolean
local function isShown(entry, control)
    local wish = Kit.get("type_shown", {})[control.id]
    if wish ~= nil then
        return wish
    end
    return entry and entry.shown or false
end

---Goes through every setting once, in the order of the lessons; the ones without a lesson come last. Repairs of badly made
---books are left out: they have a page of their own.
---@param set ControlSet
---@param visit fun(control: Control, entry: LessonEntry?, group: string?)  `group` = the heading it stands under
function Type.each(set, visit)
    local seen, group = {}, nil
    for _i, entry in ipairs(Lessons.index().all) do
        if entry.topic ~= "fix-this-book" and not entry.is_font then
            if entry.level == 2 then -- a "##" heading
                group = entry.name
            end
            for _j, id in ipairs(entry.ids) do
                if set.by[id] and not seen[id] then
                    seen[id] = true
                    visit(set.by[id], entry, group)
                end
            end
        end
    end
    local repairs = Looks.repairs(set)
    for _i, control in ipairs(set.list) do
        if not seen[control.id] and not repairs[control.id] then
            visit(control, nil, _("New in KOReader, or yours"))
        end
    end
end

-- ---- the Type tab ----------------------------------------------------------

---How many characters fit on a line, read from the page itself: looks at the text at eight heights, and the longest line
---counts. Asks the engine about the page, so call it only when the book is laid out: else it lays it out on the spot.
---@param ui ReaderUI  with a book that flows (EPUB)
---@return number? characters  nil if the page has no line of more than 15, such as a title page
function Type.measure(ui)
    local document = ui.document
    local margins = document:getPageMargins()
    local screen_width, screen_height = Screen:getWidth(), Screen:getHeight()
    local longest = 0
    for i = 1, 8 do
        local y = math.floor(screen_height * (0.1 + 0.08 * i)) -- from 18% to 74% of the way down
        local ok, line = pcall(function()
            -- from the left margin to the right one
            local from, to = { x = margins.left + 1, y = y }, { x = screen_width - margins.right - 1, y = y }
            local found = document:getTextFromPositions(from, to, true)
            return found and found.sboxes and #found.sboxes == 1 and found.text -- one box: it is all on one line
        end)
        if ok and line then
            -- Counts the bytes that begin a character: "é" is two bytes, and only its second is in \128-\191.
            local _text, letters = line:gsub("[^\128-\191]", "")
            longest = math.max(longest, letters)
        end
    end
    return longest > 15 and longest or nil
end

---A row that leads to another page: a name with a note below it, and at the right a value and an arrow.
---@param open fun()  what a tap does
local function linkRow(window, name, note, value, open)
    return {
        h = 56,
        tapped = open,
        paint = function(row, bb, x, y, w, h)
            local text_left, right = x + scale(LEFT_MARGIN), x + w - scale(RIGHT_MARGIN)
            row:text("name", name, 16, { bold = true }):paintTo(bb, text_left, y + scale(7))
            local small = row:text("note", note, 13, { color = Kit.GREY })
            small:paintTo(bb, text_left, y + h - small:getSize().h - scale(6))
            paintCentred(bb, window.arrow, right - scale(18), y, h)
            local value_text = row:text("value", value, 15)
            paintCentred(bb, value_text, right - scale(24) - value_text:getSize().w, y, h)
            paintDivider(bb, x, y, w, h)
        end,
    }
end

---The Type tab: how long the lines are, the settings that show, and the ways to the repairs and to all settings.
---@param window TypeWindow
---@return TypePage
function Pages.type(window)
    local set, width = window.set, window.dimen.w
    local rows, all_count, shown_count = {}, 0, 0
    local letters = window.letters
    if letters then
        local verdict = letters < 45 and _("A little short: 45 to 75 reads well.")
            or letters > 75 and _("A little long: 45 to 75 reads well.")
            or _("That reads well.")
        rows[1] =
            paragraph(T(_("Your page: about %1 characters a line. %2"), letters, verdict), width, 15, { shade = true })
    end
    Type.each(set, function(control, entry)
        all_count = all_count + 1
        if isShown(entry, control) then
            shown_count = shown_count + 1
            rows[#rows + 1] = Type.settingRow(window, control, entry)
        end
    end)
    local repairs_on = 0
    for id in pairs(Looks.repairs(set)) do
        local control = set.by[id]
        if control and control.get() == control.on then
            repairs_on = repairs_on + 1
        end
    end
    rows[#rows + 1] = linkRow(
        window,
        _("Fix this book"),
        _("Repairs, for this book only"),
        repairs_on > 0 and T(_("%1 on"), repairs_on) or _("None on"),
        function() window:open("fix") end
    )
    rows[#rows + 1] = linkRow(
        window,
        _("Choose what shows"),
        _("Every setting KOReader has"),
        T(_("%1 of %2"), shown_count, all_count),
        function() window:open("choose") end
    )
    return { tabs = "type", rows = rows, foot = function() return Type.applyBar(window) end }
end

---The footer of Type: a switch to change at once or to wait, and the button that fits the moment. That is Apply while
---changes wait, else "Update …" if the book differs from the look it wears, else none.
---@param window TypeWindow
---@return Widget left
---@return Widget? right
function Type.applyBar(window)
    local wait, pending_count = Kit.get("type_wait", false), Controls.count(window.pending)
    local switch_picture = Widget:extend({})
    function switch_picture:getSize() return Geom:new({ w = scale(SWITCH_WIDTH), h = scale(Kit.CELL) }) end
    function switch_picture:paintTo(bb, x, y)
        self.dimen = Geom:new({ x = x, y = y, w = scale(SWITCH_WIDTH), h = scale(Kit.CELL) })
        paintSwitch(bb, x, y, scale(Kit.CELL), wait)
    end
    local toggle = Kit.Tap:new({
        hint = _("Wait before changing"),
        callback = function() window:setWait(not wait) end,
        HorizontalGroup:new({ align = "center", switch_picture:new({}), Kit.gap(9), Kit.text(_("Wait"), 15) }),
    })
    local right
    if pending_count > 0 and wait then
        right = HorizontalGroup:new({
            align = "center",
            Kit.textButton(_("Drop"), function() window:drop() end, { plain = true, bold = false }),
            Kit.textButton(
                pending_count == 1 and _("Apply 1 change") or T(_("Apply %1 changes"), pending_count),
                function() window:apply() end,
                { filled = true, hint = _("Apply") }
            ),
        })
    else
        local state = window.state
        if state.sure and #state.differs > 0 then
            right = Kit.textButton(
                T(_("Update %1"), Looks.name(state.look)),
                function() window:updateLook(state.look) end,
                { hint = _("Update look"), max_width = scale(230) }
            )
        end
    end
    return toggle, right
end

---Repairs for badly made books, in the order of lessons/*fix-this-book.md.
---@param window TypeWindow
---@return TypePage
function Pages.fix(window)
    local set, rows = window.set, {}
    rows[1] = paragraph(
        _("What is wrong with it? These stay in this book. Your looks don't change."),
        window.dimen.w,
        15,
        { shade = true }
    )
    for _i, entry in ipairs(Lessons.index().all) do
        for _j, id in ipairs(entry.topic == "fix-this-book" and entry.ids or {}) do
            if set.by[id] then
                rows[#rows + 1] = Type.settingRow(window, set.by[id], entry)
                rows[#rows].h = 58
            end
        end
    end
    return { title = _("Fix this book"), tall = true, rows = rows, foot = function() return Type.applyBar(window) end }
end

-- ---- choosing what shows ---------------------------------------------------

---A row with a tick box for one setting: is it on the Type tab? At the right are its value and its i.
local function choiceRow(window, control, entry)
    local name = entry and entry.name or control.title or control.id
    return {
        h = 48,
        held = function() window:lesson(control, entry) end,
        tapped = function()
            local wishes = Kit.get("type_shown", {})
            local usual, new = entry and entry.shown or false, not isShown(entry, control)
            wishes[control.id] = nil
            if new ~= usual then -- keep only what differs, so that new stars still show
                wishes[control.id] = new
            end
            Kit.set("type_shown", wishes)
            window:refresh(window.list.region)
        end,
        paint = function(row, bb, x, y, w, h)
            -- the tick box: black with a white tick, or hollow
            local box, box_left = scale(24), x + scale(LEFT_MARGIN)
            local box_top, border = y + math.floor((h - box) / 2), scale(1.5)
            bb:paintRoundedRect(box_left, box_top, box, box, Kit.BLACK, scale(4))
            if isShown(entry, control) then
                paintCentred(bb, window.check, box_left + scale(2), y, h)
            else
                bb:paintRoundedRect(
                    x + scale(LEFT_MARGIN + 1.5),
                    box_top + border,
                    box - 2 * border,
                    box - 2 * border,
                    Kit.WHITE,
                    scale(3)
                )
            end
            -- the value ends where the room for the i begins; the name gets what is left between box and value
            local value_right = w - scale(84)
            local value = row:text("value", control.show(control.get()), 14, {
                color = Kit.GREY,
                max_width = math.floor(w * 0.3),
            })
            local value_width = value:getSize().w
            paintCentred(bb, value, x + value_right - value_width, y, h)
            local name_room = value_right - value_width - scale(LEFT_MARGIN + 52)
            paintCentred(bb, row:text("name", name, 16, { max_width = name_room }), x + scale(LEFT_MARGIN + 40), y, h)
            paintCentred(bb, window.info, x + w - scale(RIGHT_MARGIN) - scale(29), y, h)
            row:zone(x + w - scale(78), scale(78), function() window:lesson(control, entry) end)
            paintDivider(bb, x, y, w, h)
        end,
    }
end

---Every setting KOReader has, under the headings of the lessons, to tick what shows on the Type tab.
---@param window TypeWindow
---@return TypePage
function Pages.choose(window)
    local rows, last_group = {}, nil
    Type.each(window.set, function(control, entry, group)
        if group ~= last_group then
            rows[#rows + 1], last_group = heading(group), group
        end
        rows[#rows + 1] = choiceRow(window, control, entry)
    end)
    return {
        title = _("Choose what shows"),
        tall = true,
        rows = rows,
        foot = function()
            return Kit.textButton(_("Back to the usual ones"), function()
                Kit.set("type_shown", nil)
                window:rebuild()
            end, { plain = true, bold = false })
        end,
    }
end

-- ---- fonts -----------------------------------------------------------------

---The first sentence of a sample line, with the space after its full stop: "One. Two." gives "One. ". The whole line if it
---is only one sentence.
local function firstSentence(line)
    return line:match("^.-%. ") or line -- as little as possible, up to the first ". "
end

---What a font may be known as: KOReader's name first, then the one in KOReader's menu, and its file.
---@param face string  KOReader's name for the font
---@param path? string  its file, if known
---@param index? number  which font in that file
---@return string[] names  for Lessons.font and Lessons.nearest
function Type.namesOf(face, path, index)
    local names = { face }
    if path then
        names[2] = require("fontlist"):getLocalizedFontName(path, index) or path
        names[3] = path
    end
    return names
end

---A line to show a font with, in a script the font has: its card's, else that of the first group of cards that fits.
---The second sentence of the Latin line is Vietnamese, which many fonts can't write: those get the first alone.
---@param path? string  the font's file
---@param index? number  which font in that file
---@param card? LessonEntry  the font's card
---@return string line  as much as the font can write
---@return string first  only its first sentence, for a list of fonts
function Type.sampleFor(path, index, card)
    ---The two results for a line, or nothing if the font can't write even its first sentence.
    local function fits(line)
        local first = firstSentence(line)
        if Measure.covers(path, index, line) then
            return line, first
        elseif first ~= line and Measure.covers(path, index, first) then
            return first, first
        end
    end
    local line, first
    if path and card and card.sample then
        line, first = fits(card.sample)
    end
    for _i, sample in ipairs(line and {} or Lessons.index().samples) do
        if path and sample.line and not line then
            line, first = fits(sample.line)
        end
    end
    return line or Type.FOX, first or Type.FOX
end
---The line for a font whose file isn't known, or that can write none of the others.
Type.FOX = "The quick brown fox jumps over the lazy dog."

---The file of a font.
---@param face string  KOReader's name for the font
---@return string? path  nil if the engine doesn't know the font
---@return number? index  which font in that file, as some hold several
function Type.fileOf(face)
    local cre = require("document/credocument"):engineInit()
    local path, index = cre.getFontFaceFilenameAndFaceIndex(face)
    if not path then -- a font that only comes in italic
        path, index = cre.getFontFaceFilenameAndFaceIndex(face, nil, true)
    end
    return path, index
end

---Whether a font came with KOReader, by the folder its file is in.
local function isBundled(path)
    if not path then
        return false
    end
    local found = path:find("/fonts/noto/", 1, true)
        or path:find("/fonts/free", 1, true)
        or path:find("/fonts/droid/", 1, true)
    return found ~= nil
end

---The row of one font: a sentence set in it, and below that its name and where it comes from.
---
---    │ The quick brown fox jumps over the lazy dog.       │
---    │ EB Garamond   Yours · Default                 (i)  │
---
---@param control Control  the one for the font
---@param font { face: string, path: string?, index: number?, bundled: boolean }
local function fontRow(window, control, font)
    local card = Lessons.font(Type.namesOf(font.face, font.path, font.index))
    local sample, drawn_face -- found when the row is seen for the first time: opening a font takes time
    return {
        h = 78,
        tapped = function()
            window:change(control, font.face)
            window:back()
        end,
        held = function() window:fontCard(font.face) end,
        paint = function(row, bb, x, y, w, h)
            if font.face == window:value(control) then
                bb:paintRect(x, y, w, h, Kit.SHADE)
            end
            local sample_height = scale(50) -- the part of the row above the name
            if not drawn_face and font.path then
                local number = Measure.regular(font.path, font.index)
                drawn_face = Font:getFace(font.path, 23, number)
                -- a font whose lines are too high for that part is drawn smaller: Nastaliq hangs over two lines
                local too_tall = drawn_face.ftsize:getHeightAndAscender() / sample_height
                if too_tall > 1 then
                    drawn_face = Font:getFace(font.path, math.floor(23 / too_tall ^ 0.7), number)
                end
            end
            sample = sample or select(2, Type.sampleFor(font.path, font.index, card))

            local text_left, text_room = x + scale(LEFT_MARGIN), w - scale(LEFT_MARGIN) - scale(80)
            local sample_text = row:text("sample", sample, 23, {
                face = drawn_face or Kit.ui(20),
                name = font.face,
                max_width = text_room,
                auto_direction = true,
            })
            local sample_top = y + math.floor((sample_height - sample_text:getSize().h) / 2) + scale(3)
            sample_text:paintTo(bb, text_left, sample_top)

            local note = font.bundled and _("Comes with KOReader") or _("Yours")
            if font.face == control.default() then
                note = note .. "  ·  " .. _("Default")
            end
            -- the name takes at most 60% of the line, the note behind it at most 40%
            local name = row:text("name", font.face, 14, { bold = true, max_width = math.floor(text_room * 0.6) })
            local name_top = y + h - name:getSize().h - scale(5)
            name:paintTo(bb, text_left, name_top)
            row:text("note", note, 14, { color = Kit.GREY, max_width = math.floor(text_room * 0.4) })
                :paintTo(bb, text_left + name:getSize().w + scale(10), name_top)

            paintCentred(bb, window.info, x + w - scale(RIGHT_MARGIN) - scale(25), y, h)
            row:zone(x + w - scale(74), scale(74), function() window:fontCard(font.face) end)
            paintDivider(bb, x, y, w, h)
        end,
    }
end

---Every font, each drawn in itself: the current one first, then the reader's own, then the ones that came with KOReader.
---@param window TypeWindow
---@return TypePage
function Pages.fonts(window)
    local control = window.set.by.font
    local cre = require("document/credocument"):engineInit()
    local own, bundled = {}, {}
    local current_face = window:value(control)
    for _i, face in ipairs(cre.getFontFaces()) do
        local path, index = Type.fileOf(face)
        local font = { face = face, path = path, index = index, bundled = isBundled(path) }
        if face == current_face then
            table.insert(own, 1, font)
        else
            table.insert(font.bundled and bundled or own, font)
        end
    end
    local rows = {}
    for _i, fonts in ipairs({ own, bundled }) do
        for _j, font in ipairs(fonts) do
            rows[#rows + 1] = fontRow(window, control, font)
        end
    end
    return {
        title = _("Fonts"),
        tall = true,
        rows = rows,
        info = function() window:open("about") end,
        foot = function()
            return Kit.textButton(
                _("Words for what you feel"),
                function() window:article("typefaces", "Words for what you feel") end,
                { plain = true, bold = false }
            ),
                Kit.textButton(_("Font settings"), function() window:menu() end, { plain = true, bold = false })
        end,
    }
end

---"Which font is this?": the nearest cards first, then all of them. A tap on one makes it the card of this font.
---@param window TypeWindow
---@param face string  KOReader's name for the font
---@return TypePage
function Pages.which(window, face)
    local path, index = Type.fileOf(face)
    local names = Type.namesOf(face, path, index)
    local covers = function(line) return path and Measure.covers(path, index, firstSentence(line)) end
    local nearest = Lessons.nearest(names, path and Measure.font(path, index), covers, 5)
    local rows = {
        paragraph(
            Lessons.font(names) and T(_("Which card fits %1?"), face)
                or T(_("%1 has no card under its name. Is it one of these?"), face),
            window.dimen.w,
            15,
            { shade = true }
        ),
    }
    ---The row of a card: its name, the first line of its text, and at the right `why` it is offered.
    local function add(entry, why)
        -- the first line, without the marks for bold, italic and code: "A *warm* serif.\nMore" gives "A warm serif."
        local first_line = Lessons.markdown(entry):match("^[^\n]*"):gsub("[%*`]", "")
        rows[#rows + 1] = {
            h = 62,
            tapped = function()
                Lessons.chooseCard(face, entry)
                window:back()
                window:fontCard(face)
            end,
            paint = function(row, bb, x, y, w, h)
                local text_left, text_room = x + scale(LEFT_MARGIN), w - scale(LEFT_MARGIN) - scale(RIGHT_MARGIN)
                local why_text = why and row:text("why", why, 13, { color = Kit.GREY })
                local name_room = text_room - (why_text and why_text:getSize().w + scale(12) or 0)
                row:text("name", entry.name, 17, { bold = true, max_width = name_room })
                    :paintTo(bb, text_left, y + scale(7))
                local small = row:text("note", first_line, 13, { color = Kit.GREY, max_width = text_room })
                small:paintTo(bb, text_left, y + h - small:getSize().h - scale(6))
                if why_text then
                    why_text:paintTo(bb, x + w - scale(RIGHT_MARGIN) - why_text:getSize().w, y + scale(11))
                end
                paintDivider(bb, x, y, w, h)
            end,
        }
    end
    for _i, near in ipairs(nearest) do
        add(near.entry, near.by == "name" and _("similar name") or _("similar shape"))
    end
    rows[#rows + 1] = heading(_("All cards"))
    for _i, entry in ipairs(Lessons.index().all) do
        if entry.is_font and entry.level == 3 then -- a "###" heading: one font
            add(entry)
        end
    end
    return {
        title = _("Which font is this?"),
        tall = true,
        rows = rows,
        foot = function()
            return Kit.textButton(_("None of these"), function()
                Lessons.chooseCard(face, nil)
                window:back()
                window:fontCard(face)
            end, { plain = true, bold = false })
        end,
    }
end

---The articles in lessons/typefaces*.md: one row for each heading.
---@param window TypeWindow
---@return TypePage
function Pages.about(window)
    local rows = {}
    for _i, entry in ipairs(Lessons.index().all) do
        if entry.topic:sub(1, 9) == "typefaces" and entry.level == 2 then
            rows[#rows + 1] = {
                h = 60,
                tapped = function() window:showLesson(entry.name, entry) end,
                paint = function(row, bb, x, y, w, h)
                    local look = { face = Kit.book(window.ui, 21), max_width = w - scale(100) }
                    paintCentred(bb, row:text("name", entry.name, 21, look), x + scale(LEFT_MARGIN), y, h)
                    paintCentred(bb, window.arrow, x + w - scale(RIGHT_MARGIN) - scale(18), y, h)
                    paintDivider(bb, x, y, w, h)
                end,
            }
        end
    end
    return { title = _("About type"), tall = true, rows = rows }
end

---The languages KOReader has typography rules for, to choose the book's. Starts with a few rows above the current one.
---@param window TypeWindow
---@param control Control  the one for the language
---@return TypePage
function Pages.languages(window, control)
    local tags, names = window.ui.typography.getLangTags()
    local rows, first = {}, 1
    for i, tag in ipairs(tags) do
        if tag ~= true then -- `true` is KOReader's "book language", which isn't a language to choose
            rows[#rows + 1] = {
                h = 48,
                tapped = function()
                    window:change(control, tag)
                    window:back()
                end,
                paint = function(row, bb, x, y, w, h)
                    local current = tag == window:value(control)
                    if current then
                        bb:paintRect(x, y, w, h, Kit.SHADE)
                    end
                    local name = row:text("name", names[i], 16, { bold = current, max_width = w - scale(90) })
                    paintCentred(bb, name, x + scale(LEFT_MARGIN), y, h)
                    paintDivider(bb, x, y, w, h)
                end,
            }
            if tag == window:value(control) then
                first = #rows - 4 -- below 1 for the first languages: the list corrects that
            end
        end
    end
    return { title = Type.nameOf(window.set, control.id), tall = true, rows = rows, first = first }
end

-- ---- the window ------------------------------------------------------------
--
--   ╭───────────────────────────────────╮
--   │ Looks  Type               ⋮    ✕  │   header, self[1]: the two tabs, or a back button and a title
--   ├───────────────────────────────────┤
--   │ rows                            ┃ │   self.list, in between; only this part scrolls
--   ├───────────────────────────────────┤
--   │ left                       right  │   footer, self[2]: what the page's `foot` returns
--   └───────────────────────────────────┘
--
-- It stands at the bottom of the screen. The two tabs leave the top of the book's page in view; other pages are `tall`.

local pending_by_file = {} -- the changes that wait, for each book opened since KOReader started: file → { id = value }

---The window. `Type.show` makes it.
---@class TypeWindow
---@field ui ReaderUI
---@field page? "looks"|"type"  which tab to open at; else the one that was open last
---@field set ControlSet      every setting of this book
---@field state LookState     what the book wears, and in `values` what that look says
---@field pending table<string, any>  changes that wait, by the id of their setting
---@field letters? number     characters on a line, from Type.measure
---@field stack table[]       the pages on top of each other: { name, argument, first }, the open one last
---@field built table         the item of `stack` that the rows on the screen were made for
---@field page_now TypePage   what its page function returned
---@field region Geom         the part of the screen the window covers
---@field list Rows
---@field show_all? boolean   inside a look: also the switches that are off
---@field drag? { first: number, grip: boolean }  while a finger moves: the row at the top when it began, and whether it
---  is on the scroll bar
---@field mode? "fast"        the list was last refreshed quickly and roughly, so it needs one more in full quality
---@field follow fun()        applies the changes that wait; kept here so that it can be scheduled and unscheduled
---@field closed? boolean     the window is gone, but a layout it started may still end
local Window = InputContainer:extend({ name = "comfort_type" })

---Reads the state of the book and shows the first page. KOReader calls it from `new`.
function Window:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = {}
    local gestures = { Tap = "tap", Hold = "hold", Swipe = "swipe", Pan = "pan", PanRelease = "pan_release" }
    for name, gesture in pairs(gestures) do -- each calls the function of the same name below, such as onTypeTap
        self.ges_events["Type" .. name] = { GestureRange:new({ ges = gesture, range = self.dimen }) }
    end
    if Device:hasKeys() then
        local group = Device.input.group
        self.key_events =
            { Close = { { group.Back } }, NextPage = { { group.PgFwd } }, PrevPage = { { group.PgBack } } }
    end
    self.set = Controls.of(self.ui)
    self.info, self.arrow = Kit.icon("info", 25), Kit.icon("next", 18)
    self.check = Kit.icon("check", 20)
    local file = self.ui.document.file -- changes that wait survive closing the window, and KOReader reloading the book
    pending_by_file[file] = pending_by_file[file] or {}
    self.pending = pending_by_file[file]
    self.letters = Type.measure(self.ui)
    self.follow = function() self:apply() end
    self.stack = {}
    self:readState()
    self:open(self.page or Kit.get("type_tab", "type"))
end

---Goes to a page. The two tabs replace everything; other pages go on top, and `back` returns from them.
---@param name string  of a function in Pages
---@param argument? any  what that function wants, such as the name of a look
function Window:open(name, argument)
    if name == "looks" or name == "type" then
        self.stack = {}
        Kit.set("type_tab", name)
    end
    self.stack[#self.stack + 1] = { name = name, argument = argument }
    self.show_all = nil
    self:rebuild(true)
end

---Goes back one page, or closes the window on the first.
---@return boolean  always true: the gesture has been dealt with
function Window:back()
    if #self.stack < 2 then
        return self:onClose()
    end
    self.stack[#self.stack] = nil
    self:rebuild()
    return true
end

---Makes the open page again, from what is true now, and keeps the place in its list.
---@param is_new? boolean  the page was just opened: start where it wants to start
---@param quiet? boolean  don't redraw the screen: somebody else is about to
function Window:rebuild(is_new, quiet)
    local open_page = self.stack[#self.stack]
    if self.list then
        -- the list on the screen may still be that of another page: then its place says nothing about this one
        open_page.first = not is_new and self.built == open_page and self.list.first or open_page.first
        self.list:free()
    end
    for i = 1, 2 do -- header and footer
        if self[i] then
            self[i]:free()
        end
    end
    local page = Pages[open_page.name](self, open_page.argument)
    self.page_now, self.built = page, open_page
    local old_region = self.region
    local height = page.tall and self.dimen.h or math.floor(self.dimen.h * SHEET_SHARE)
    self.region = Geom:new({ x = 0, y = self.dimen.h - height, w = self.dimen.w, h = height })
    self[1] = self:head(page)
    self[2] = self:foot(page)
    -- the list gets what is left between header and footer
    local list_top = self.region.y + self[1]:getSize().h
    local list_height = self.dimen.h - list_top - scale(FOOTER_HEIGHT)
    self.list = Rows.new(
        page.rows,
        Geom:new({ x = 0, y = list_top, w = self.dimen.w, h = list_height }),
        open_page.first or page.first
    )
    if not quiet then -- also where the last page was, as it may have been taller
        self:refresh(old_region and old_region:combine(self.region) or self.region)
    end
end

---Makes the header: the two tabs, or a back button and the page's title.
---@param page TypePage
---@return Widget
function Window:head(page)
    local width = self.dimen.w
    local close = Kit.iconButton("close", _("Close"), function() self:onClose() end)
    if page.tabs then
        local tabs = HorizontalGroup:new({ align = "center", Kit.gap(LEFT_MARGIN - 8) })
        for _i, tab in ipairs({ { "looks", _("Looks") }, { "type", _("Type") } }) do
            local lit = tab[1] == page.tabs
            table.insert(
                tabs,
                Kit.Tap:new({
                    hint = tab[2],
                    callback = function() self:open(tab[1]) end,
                    Type.tab(tab[2], lit),
                })
            )
        end
        local more = Kit.iconButton("more", _("KOReader's text settings"), function()
            self:onClose()
            self.ui:handleEvent(Event:new("ShowConfigMenu"))
        end)
        return Kit.line(width, HEADER_HEIGHT, tabs, HorizontalGroup:new({ more, close, Kit.gap(10) }))
    end
    local title =
        Kit.text(page.title, 23, { face = Kit.book(self.ui, 23), bold = true, max_width = width - scale(230) })
    local left = HorizontalGroup:new({
        align = "center",
        Kit.gap(8),
        Kit.iconButton("back", _("Back"), function() self:back() end),
        Kit.gap(4),
        title,
    })
    if page.info then
        table.insert(left, Kit.iconButton("info", _("About typefaces"), page.info))
    end
    return Kit.line(width, HEADER_HEIGHT, left, HorizontalGroup:new({ close, Kit.gap(10) }))
end

---The word of a tab, with a thick line under it when you are there.
---@class TypeTab
---@field word Widget   the text
---@field lit boolean   this tab is open
local Tab = Widget:extend({})
local TAB_PADDING = 14 -- to the left and right of the word

---The size, with the padding.
---@return Geom
function Tab:getSize() return Geom:new({ w = self.word:getSize().w + 2 * scale(TAB_PADDING), h = scale(HEADER_HEIGHT) }) end

---Frees the text.
function Tab:free() self.word:free() end

---Paints the word, and the line at the bottom of the header, as wide as the word.
---@param bb BlitBuffer
---@param x number
---@param y number
function Tab:paintTo(bb, x, y)
    local size = self:getSize()
    self.dimen = Geom:new({ x = x, y = y, w = size.w, h = size.h })
    local word_left = x + scale(TAB_PADDING)
    paintCentred(bb, self.word, word_left, y, size.h)
    if self.lit then
        bb:paintRect(word_left, y + size.h - scale(5), size.w - 2 * scale(TAB_PADDING), scale(4), Kit.BLACK)
    end
end

---Makes the word of a tab.
---@param text string
---@param lit boolean  this tab is open
---@return TypeTab
function Type.tab(text, lit) return Tab:new({ word = Kit.text(text, 19, { bold = lit }), lit = lit }) end

---Makes the footer.
---@param page TypePage
---@return Widget
function Window:foot(page)
    local left, right
    if page.foot then
        left, right = page.foot()
    end
    -- on the Looks tab there is one plain button at the left: its padding is 14, so its text begins at the left margin
    local left_gap = page.tabs == "looks" and LEFT_MARGIN - 14 or 18
    return Kit.line(
        self.dimen.w,
        FOOTER_HEIGHT,
        left and HorizontalGroup:new({ align = "center", Kit.gap(left_gap), left }),
        right and HorizontalGroup:new({ align = "center", right, Kit.gap(18) })
    )
end

---Paints the window: the paper, the rows, and header and footer over them.
---@param bb BlitBuffer
function Window:paintTo(bb)
    local region = self.region
    if self.page_now.tall then
        bb:paintRect(region.x, region.y, region.w, region.h, Kit.WHITE)
    else
        -- A sheet with round corners and a black line, both only at the top. White goes on black, one line lower, and
        -- then white again below the corners, to make the rest square.
        local radius, border = scale(18), scale(1.5)
        bb:paintRoundedRect(region.x, region.y, region.w, region.h, Kit.BLACK, radius)
        bb:paintRoundedRect(region.x, region.y + border, region.w, region.h - border, Kit.WHITE, radius)
        bb:paintRect(region.x, region.y + radius, region.w, region.h - radius, Kit.WHITE)
    end
    self.list:paint(bb)
    local header_height, footer_top = self[1]:getSize().h, self.dimen.h - scale(FOOTER_HEIGHT)
    self[1]:paintTo(bb, 0, region.y)
    bb:paintRect(0, region.y + header_height - scale(1), region.w, scale(1), Kit.HAIR)
    bb:paintRect(0, footer_top, region.w, scale(FOOTER_HEIGHT), Kit.WHITE) -- over the end of a row that is cut off
    bb:paintRect(0, footer_top, region.w, scale(1), Kit.HAIR)
    self[2]:paintTo(bb, 0, footer_top)
end
Kit.safePaint(Window, "type")

---Has a part of the screen redrawn. Painting is cheap, the screen is not: say exactly which part of it changed.
---@param region? Geom  the whole window if missing
---@param mode? string  KOReader's kind of refresh; "ui" if missing, "fast" while a finger moves
function Window:refresh(region, mode) UIManager:setDirty(self, mode or "ui", region or self.region) end

---KOReader calls it when the window appears.
function Window:onShow() self:refresh() end

---KOReader calls it when the window goes. Changes that were about to be applied are applied now; with Wait on they stay
---for the next time the window opens.
function Window:onCloseWidget()
    self.closed = true
    if not Kit.get("type_wait", false) then
        self.follow()
    end
    self.list:free()
    if self.ui.comfort_type_window == self then
        self.ui.comfort_type_window = nil
    end
    UIManager:setDirty(nil, "ui", self.region)
end

---Closes the window.
---@return boolean  always true: the key or gesture has been dealt with
function Window:onClose()
    UIManager:close(self)
    return true
end

-- ---- what a row shows --------------------------------------------------------

---What a control shows: the value that waits, or the book's.
---@param control Control
---@return any value
---@return boolean waiting  the book doesn't have this value yet
function Window:value(control)
    local waiting = self.pending[control.id]
    if waiting ~= nil then
        return waiting, true
    end
    return control.get(), false
end

---What is worth saying below the name of a setting. Only one thing fits; the first that applies wins.
---@param control Control
---@param value any  what the control shows
---@param waiting boolean  from Window:value
---@return string? note
function Window:noteFor(control, value, waiting)
    if waiting and Kit.get("type_wait", false) then
        return T(_("Now %1"), control.show(control.get()))
    end
    local state = self.state
    if state and state.sure then
        local look_value = state.values and state.values[control.id]
        if look_value ~= nil and not same(look_value, value) then
            return T(_("%1 says %2"), Looks.name(state.look), control.show(look_value))
        end
    end
    if control.all_books then
        return _("For all books")
    end
    if control.kind == "choice" then -- a value that is none of the words
        for _i, option in ipairs(control.options) do
            if same(option[1], value) then
                return
            end
        end
        return control.show(value)
    end
end

-- ============================================================================
-- CORE: When a change reaches the book
--
-- Laying out a book takes a while. So the new value shows at once, in the row, and waits in `pending`. The book follows
-- when the reader stops tapping for PAUSE_SECONDS, or, with Wait on, when they tap Apply. Tapping back to the old value
-- in that time costs no layout at all. To change what happens at once, and what waits for how long, start here.
-- ============================================================================

---Gives a setting a new value. A setting that moves no text, or that closes the window, reaches the book at once; every
---other one waits.
---@param control Control
---@param value any  nil, or the value it shows already, changes nothing
---@return nil
function Window:change(control, value)
    if value == nil or same(value, (self:value(control))) then
        return
    end
    if control.closes or control.no_layout then
        if control.closes then
            self:onClose()
        end
        return self:changed(Controls.apply(self.set, { [control.id] = value }))
    end
    self.pending[control.id] = nil
    if not same(control.get(), value) then
        self.pending[control.id] = value
    end
    UIManager:unschedule(self.follow)
    if not Kit.get("type_wait", false) then
        UIManager:scheduleIn(PAUSE_SECONDS, self.follow)
    end
    self:showChange(control)
end

---Applies all changes that wait, with one layout for all of them. Does nothing if none wait.
---@return nil
function Window:apply()
    UIManager:unschedule(self.follow)
    local changes = {}
    for id, value in pairs(self.pending) do
        changes[id], self.pending[id] = value, nil
    end
    if next(changes) then
        return self:changed(Controls.apply(self.set, changes))
    end
end

---Forgets all changes that wait. The book stays as it is.
function Window:drop()
    UIManager:unschedule(self.follow)
    for id in pairs(self.pending) do
        self.pending[id] = nil
    end
    self:rebuild()
end

---Turns Wait on or off, for all books. Turning it off applies what waits.
---@param wait boolean
function Window:setWait(wait)
    if not wait then
        self:apply()
    end
    Kit.set("type_wait", wait)
    self:rebuild()
end

-- ---- showing that something changed ------------------------------------------

---Shows a new value that waits. Only the row and the footer change.
---@param control Control
function Window:showChange(control)
    self[2]:free()
    self[2] = self:foot(self.page_now)
    for _i, row in ipairs(self.list.rows) do
        if row.control == control then
            self:refresh(self.list:areaOf(row))
        end
    end
    local footer_height = scale(FOOTER_HEIGHT)
    self:refresh(Geom:new({ x = 0, y = self.dimen.h - footer_height, w = self.dimen.w, h = footer_height }))
end

---Call it after the book changed: the notes under the names and the footer may say something else now. Does nothing if the
---window has been closed.
---@param layout boolean  whether a layout follows, from Controls.apply. Then KOReader redraws the screen after it, and this
---  window with it, so it isn't drawn here a second time
function Window:changed(layout)
    if not self.closed then
        self:readState()
        self:rebuild(false, layout)
    end
end

---Finds out again what the book wears. Sets `state`.
function Window:readState()
    local state = Looks.state(self.set)
    state.values = Looks.values(self.set, state.look)
    self.state = state
end

-- ---- looks ---------------------------------------------------------------------

---Puts a look on the book, closes the window so that the page can be seen, and offers to undo it. Changes that wait are
---dropped.
---@param name string  the look's id
---@param keep? string[]  ids of settings to leave as they are
function Window:wear(name, keep)
    local before = Looks.wear(self.set, name, keep)
    self:drop()
    self:onClose()
    Type.undoBar(self.ui, self.set, name, before)
end

---Shows "Now wearing Evening · Undo" at the bottom of the page the look was chosen for.
---@param _ui ReaderUI
---@param set ControlSet
---@param name string  the look's id
---@param before table  what Looks.wear returned
function Type.undoBar(_ui, set, name, before)
    local bar
    local function close() UIManager:close(bar) end
    local group = HorizontalGroup:new({
        align = "center",
        Kit.gap(10),
        Kit.text(T(_("Now wearing %1"), Looks.name(name)), 16, { max_width = scale(300) }),
        Kit.gap(6),
        Kit.textButton(_("Undo"), function()
            close()
            Looks.undo(set, before)
        end, { plain = true }),
        Kit.iconButton("close", _("Keep it"), close, { size = 18, w = 40 }),
    })
    local frame = Kit.card(group, { radius = 24, vpad = 0 })
    -- centred from side to side, a little above the bottom edge
    local size = frame:getSize()
    local left, top = math.floor((Screen:getWidth() - size.w) / 2), Screen:getHeight() - size.h - scale(16)
    bar = Kit.Float:new({ name = "comfort_undo", part = "type", frame = frame, x = left, y = top })
    UIManager:show(bar)
end

---Makes a look say what this book has now. Asks first for the default, as that changes other books too.
---@param name string  the look's id; it must exist
---@return nil
function Window:updateLook(name)
    local function update()
        Looks.update(self.set, name)
        self:changed(false)
        UIManager:show(require("ui/widget/notification"):new({ text = T(_("%1 updated"), Looks.name(name)) }))
    end
    if name ~= Looks.DEFAULT then
        return update()
    end
    UIManager:show(require("ui/widget/confirmbox"):new({
        text = _(
            "Use this book's settings for every new book?\n\nStyle tweaks and footnotes also change in books you've already opened."
        ),
        ok_text = _("Update"),
        ok_callback = update,
    }))
end

---Asks for the name of a look. A name that is empty or taken is refused with a message, and the box stays open.
---@param title string  of the box
---@param value string  the name in it at first; entering the same one again just closes the box
---@param done fun(name: string)  called with a name that is free
function Window:nameLook(title, value, done)
    Kit.ask(title, value, _("Save"), function(name)
        if name == value then
            return
        elseif not Looks.free(self.set, name) then
            UIManager:show(require("ui/widget/infomessage"):new({
                text = name == "" and _("Give it a name first.") or _("There is already a profile with that name."),
            }))
            return false
        end
        done(name)
    end)
end

---Asks for a name and saves what this book has as a new look.
function Window:newLook()
    self:nameLook(_("Name of the look"), "", function(name)
        Looks.update(self.set, name)
        self:open("looks")
    end)
end

---Asks for a new name for a look.
---@param name string  the look's id; not the default, which has no name of its own
function Window:renameLook(name)
    self:nameLook(_("Rename"), name, function(new_name)
        Looks.rename(self.set, name, new_name)
        self:open("looks")
    end)
end

---Deletes a look and its KOReader profile, after asking.
---@param name string  the look's id; not the default
function Window:deleteLook(name)
    UIManager:show(require("ui/widget/confirmbox"):new({
        text = T(
            _("Delete %1?\n\nThis also deletes the KOReader profile. Books that wear it keep their settings."),
            name
        ),
        ok_text = _("Delete"),
        ok_callback = function()
            Looks.remove(self.set, name)
            self:open("looks")
        end,
    }))
end

-- ---- lessons -----------------------------------------------------------------

local CSS = [[
body { font-family: 'Book'; }
b, strong { font-family: 'Label'; font-weight: normal; font-size: 0.86em; }
@page { margin: 0; }
body { margin: 0; line-height: 1.45; }
p { margin: 0 0 0.7em; }
ul, ol { margin: 0 0 0.7em; padding-left: 1.2em; }
li { margin: 0 0 0.3em; }
img { width: 100%; margin: 0.2em 0; }
h2, h3 { font-size: 1.1em; margin: 0.8em 0 0.3em; }
.sample { font-size: 1.55em; line-height: 1.5; margin-bottom: 0.6em; }
.by { font-size: 0.8em; }
.foot { color: #444; font-size: 0.85em; border-top: 1px solid #999; padding-top: 0.6em; margin-top: 1em; }
]]

---The CSS that makes the font called 'Label' in the style sheet above. A variable font has no bold that MuPDF can find, so
---what is bold in a lesson is set in the bold of KOReader's menus.
---@return string css  empty if that font can't be found: then bold words look like the rest
local function labelFont()
    local path
    for _i, file in ipairs(require("fontlist"):getFontList()) do
        if file:sub(-#Font.fontmap.tfont) == Font.fontmap.tfont then -- "tfont" is KOReader's name for its title font
            path = require("ffi/util").realpath(file)
        end
    end
    return path and "@font-face{font-family:'Label';src:url('" .. path .. "')}\n" or ""
end

---A lesson: a full page of text that scrolls, over the window.
---@class TypeLesson
---@field ui ReaderUI
---@field title string
---@field html string
---@field font? string    KOReader's name of the font to show it in; the book's if missing
---@field other? fun()    adds a button "Not this font?" that closes the lesson and does this
local Lesson = InputContainer:extend({ name = "comfort_lesson", covers_fullscreen = true })

---Builds the page. KOReader calls it from `new`.
function Lesson:init()
    local width, height = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new({ x = 0, y = 0, w = width, h = height })
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    local close = function() self:onClose() end
    local title_room = width - scale(self.other and 250 or 100)
    local header = Kit.line(
        width,
        HEADER_HEIGHT,
        HorizontalGroup:new({
            align = "center",
            Kit.gap(8),
            Kit.iconButton("back", _("Back"), close),
            Kit.gap(4),
            Kit.text(self.title, 23, { face = Kit.book(self.ui, 23), bold = true, max_width = title_room }),
        }),
        self.other
            and HorizontalGroup:new({
                Kit.textButton(_("Not this font?"), function()
                    self:onClose()
                    self.other()
                end, { plain = true, bold = false, size = 14 }),
                Kit.gap(6),
            })
    )
    self.text = ScrollHtmlWidget:new({
        html_body = self.html,
        css = Kit.fontCss(self.font or self.ui.font.font_face) .. labelFont() .. CSS,
        default_font_size = scale(17),
        width = width - scale(LEFT_MARGIN) - scale(14), -- the scroll bar stands in the right margin
        height = height - scale(HEADER_HEIGHT) - scale(20),
        scroll_bar_width = scale(5),
        text_scroll_span = scale(11),
        html_resource_directory = "/",
        dialog = self,
    })
    self[1] = Kit.fullPage(self.dimen, {
        header,
        Kit.hline(width),
        Kit.vgap(14),
        HorizontalGroup:new({ Kit.gap(LEFT_MARGIN), self.text }),
    })
end

---KOReader calls it when the lesson appears.
function Lesson:onShow() UIManager:setDirty(self, "ui") end

---KOReader calls it when the lesson goes: what was below it has to be drawn again.
function Lesson:onCloseWidget() UIManager:setDirty(nil, "ui") end

---Closes the lesson.
---@return boolean  always true: the key has been dealt with
function Lesson:onClose()
    UIManager:close(self)
    return true
end
Kit.safePaint(Lesson, "type")

---The end of a lesson: where to correct it, and who wrote it.
---@param file string  the lesson's file, without its folder
---@param author? string  from Lessons.by: "" for a lesson of ours without a name, nil to say nothing
---@return string html
local function lessonFooter(file, author)
    local invitation = T(
        _(
            "Want to add or correct something? Edit %1 at %2 and send a pull request. You only need to write, not to code."
        ),
        "<b>lessons/" .. file .. "</b>",
        Lessons.repo
    )
    local credit = ""
    if author then
        local text = author == "" and _("Generated with Claude")
            or T(_("Written by %1"), require("util").htmlEscape(author))
        credit = "<br/><i class='by'>" .. text .. "</i>"
    end
    return '\n\n<div class="foot">' .. invitation .. credit .. "</div>"
end

---Shows a lesson, or an invitation to write one.
---@param title string
---@param entry? LessonEntry  nil if nobody has written this lesson yet
---@param options? { before?: string, after?: string, font?: string, other?: fun() }
---  `before` and `after` = HTML around the text; `font` and `other` as in TypeLesson. With `other` and no entry, the
---  invitation speaks of a font's card
function Window:showLesson(title, entry, options)
    options = options or {}
    local html = options.before or ""
    if entry then
        html = html
            .. Lessons.html(Lessons.markdown(entry))
            .. (options.after or "")
            .. lessonFooter(entry.file.name, Lessons.by(entry))
        -- a picture stands in a folder beside the lesson: src="pictures/x.png" gets the full path of that folder
        html = html:gsub('src="pictures/', 'src="' .. entry.file.dir .. "/pictures/")
    else
        local invitation = options.other and _("Nobody has written a card for this font yet. Would you?")
            or _("Nobody has written a lesson for this yet. Would you?")
        html = html .. (options.after or "") .. "<p>" .. invitation .. "</p>" .. lessonFooter("README.md")
    end
    UIManager:show(Lesson:new({ ui = self.ui, title = title, html = html, font = options.font, other = options.other }))
end

---Shows the lesson of a setting. Without one, shows what KOReader says about it.
---@param control Control
---@param entry? LessonEntry
---@return nil
function Window:lesson(control, entry)
    local escape = require("util").htmlEscape
    if entry then
        local koreader_name = T(_("KOReader calls it: %1."), "<b>" .. escape(control.title or control.id) .. "</b>")
        return self:showLesson(entry.name, entry, { after = "<p>" .. koreader_name .. "</p>" })
    end
    local description = control.description and "<p>" .. escape(control.description):gsub("\n", "<br/>") .. "</p>"
    self:showLesson(control.title or control.id, nil, { before = description })
end

---The languages a font can write: a few that many readers look for, and those of the sample lines on the cards.
---@param path string  the font's file
---@param index? number  which font in that file
---@return string[] names
function Type.languages(path, index)
    local found = {}
    ---`letters` = some that a font needs for this language
    local function try(name, letters)
        if letters and Measure.covers(path, index, letters) then
            found[#found + 1] = name
        end
    end
    try(_("English"), "Rg")
    try(_("Vietnamese"), "ấẫệộươđ")
    try(_("Greek"), "Ελληνική")
    try(_("ancient Greek"), "ἄῥᾷὗ")
    try(_("Russian"), "Привет")
    for _i, sample in ipairs(Lessons.index().samples) do
        -- these two files hold the Latin fonts and the ones with many scripts, whose groups aren't named after a language
        if sample.topic ~= "fonts" and sample.topic ~= "fonts-many-scripts" then
            try(sample.group, sample.line)
        end
    end
    return found
end

---What this device finds out about a font, as items of an HTML list.
---@param path? string  the font's file; without it nothing can be measured
---@param index? number  which font in that file
---@return string[] items
local function measuredItems(path, index)
    local items = {}
    if not path then
        return items
    end
    local measured = Measure.font(path, index)
    for i, measure in ipairs(measured and Measure.words(measured) or {}) do
        items[i] = ("<li><b>%s</b> %s · %s</li>"):format(measure[1], measure[2], measure[3]) -- name, number, word for it
    end
    local is_variable, style_count = Measure.variable(path, index)
    local variable_text = is_variable
            and T(_("yes, with %1 named styles. Boldness and bold words use weights the designer drew."), style_count)
        or _("no. One file is one weight, so Boldness thickens the strokes by itself.")
    items[#items + 1] = "<li><b>" .. _("Variable font") .. "</b> " .. variable_text .. "</li>"
    local languages = table.concat(Type.languages(path, index), ", ")
    items[#items + 1] = "<li><b>" .. _("Has letters for") .. "</b> " .. languages .. "</li>"
    return items
end

---Shows the card of a font: a line set in it, what somebody wrote about it, and what this device measures. A font that no
---card knows gets the nearest ones to choose from, unless the reader has said before that none of them is right.
---@param face string  KOReader's name for the font
---@return nil
function Window:fontCard(face)
    local path, index = Type.fileOf(face)
    local entry = Lessons.font(Type.namesOf(face, path, index))
    if not entry and Kit.get("font_cards", {})[face] == nil then
        return self:open("which", face)
    end
    local items = measuredItems(path, index)
    local sample = Type.sampleFor(path, index, entry)
    -- Hebrew and Arabic letters are two bytes, the first from \215 to \219: "שלום". Such a sample runs from the right.
    local right_to_left = sample:find("[\215-\219][\128-\191]") == 1
    local before = '<p class="sample"'
        .. (right_to_left and ' dir="rtl"' or "")
        .. ">"
        .. require("util").htmlEscape(sample)
        .. "</p>"
    local after
    if #items > 0 then
        -- a sample that begins with a plain letter, A to Z, is Latin; for others say which letters were measured
        local title = sample:find("^%a") and _("Measured here") or _("Measured here, on its Latin letters")
        after = "<p><b>" .. title .. "</b></p><ul>" .. table.concat(items) .. "</ul>"
    end
    self:showLesson(entry and entry.name or face, entry, {
        before = before,
        after = after,
        font = face,
        other = function() self:open("which", face) end,
    })
end

---Shows an article about type.
---@param topic string  the lesson file it is in, without number and ending: "typefaces"
---@param name string  its heading there, which is also the title
function Window:article(topic, name)
    local entry = Lessons.about(topic, name)
    self:showLesson(name, entry)
end

---Closes the window and opens KOReader's own menu, at the tab with its font settings.
function Window:menu()
    self:onClose()
    self.ui.menu:onShowMenu(2)
end

-- ---- touch and keys ------------------------------------------------------------
-- The buttons in the header and footer are widgets and get their touches first. What they don't take arrives here.
-- `true` tells KOReader that the gesture has been dealt with, so that it doesn't reach the page below.

---Puts a row at the top and has the list redrawn, if that changes anything.
---@param first number  from one of the list's functions, so within its range
---@param mode? "fast"  while a finger moves: quick and rough. The next call without it draws the list once more, properly
---@return boolean  always true
function Window:scrollTo(first, mode)
    if first ~= self.list.first or (self.mode and not mode) then
        self.list.first, self.mode = first, mode
        self:refresh(self.list.region, mode)
    end
    return true
end

---The page-turn keys: one screen on.
---@return boolean
function Window:onNextPage() return self:scrollTo(self.list:page(1)) end

---The page-turn keys: one screen back.
---@return boolean
function Window:onPrevPage() return self:scrollTo(self.list:page(-1)) end

---A tap: above the window it closes it, on the scroll bar it goes there, on a row it does what the row says.
---@param _ any  unused, KOReader's arguments for the gesture
---@param gesture { pos: Geom }
---@return boolean
function Window:onTypeTap(_, gesture)
    if gesture.pos.y < self.region.y then
        return self:onClose()
    elseif self.list:onGrip(gesture.pos) then
        return self:scrollTo(self.list:firstAt(gesture.pos))
    end
    local _row, act = self.list:at(gesture.pos, "tapped")
    if act then
        act()
    end
    return true
end

---A long press on a row.
---@param _ any
---@param gesture { pos: Geom }
---@return boolean
function Window:onTypeHold(_, gesture)
    local _row, act = self.list:at(gesture.pos, "held")
    if act then
        act()
    end
    return true
end

---A finger that moves slowly: drags the scroll bar if it began there, else the list.
---@param _ any
---@param gesture { pos: Geom, relative: { x: number, y: number }? }  `relative` = how far it has moved since it came down
---@return boolean
function Window:onTypePan(_, gesture)
    local moved = gesture.relative or { x = 0, y = 0 }
    if not self.drag then
        local start = { x = gesture.pos.x - moved.x, y = gesture.pos.y - moved.y }
        self.drag = { first = self.list.first, grip = self.list:onGrip(start) }
    end
    if self.drag.grip then
        return self:scrollTo(self.list:firstAt(gesture.pos), "fast")
    end
    return self:scrollTo(self.list:dragged(self.drag.first, moved.y), "fast")
end

---The finger that dragged lifts: draws the list once more in full quality.
---@return boolean
function Window:onTypePanRelease()
    self.drag = nil
    if self.mode then
        self:scrollTo(self.list.first)
    end
    return true
end

---A quick move of the finger: up or down is one screen, to the right is back. It may come after a slow one that has
---already moved the list; then the screen counts from where that one began.
---@param _ any
---@param gesture { pos: Geom, end_pos: Geom?, direction: string }
---@return boolean
function Window:onTypeSwipe(_, gesture)
    local drag = self.drag
    self.drag = nil
    if gesture.pos.y < self.region.y then
        return self:onClose()
    elseif drag and drag.grip then
        return self:scrollTo(self.list:firstAt(gesture.end_pos or gesture.pos))
    end
    if drag then
        self.list.first = drag.first
    end
    if gesture.direction == "north" then
        return self:scrollTo(self.list:page(1))
    elseif gesture.direction == "south" then
        return self:scrollTo(self.list:page(-1))
    elseif gesture.direction == "east" and #self.stack > 1 then
        return self:back()
    end
    return self:onTypePanRelease()
end

-- ---- opening it -----------------------------------------------------------------

---Tells KOReader about our own style tweaks. Call it when a book opens, before its settings are read. See Controls.setup.
---@type fun(ui: ReaderUI)
Type.setup = Controls.setup

---Opens the window. Opens KOReader's own bottom menu instead if the book has fixed pages (PDF), if this part is off, or if
---the window can't be made.
---@param ui ReaderUI
---@param page? "looks"|"type"  which tab; the one that was open last if missing
function Type.show(ui, page)
    if not ui.rolling or not Kit.on("type") then
        ui:handleEvent(Event:new("ShowConfigMenu"))
        return
    end
    local ok, window = Kit.try("type", function() return Window:new({ ui = ui, page = page }) end)
    if not ok then
        ui:handleEvent(Event:new("ShowConfigMenu"))
        return
    end
    ui.comfort_type_window = window
    UIManager:show(window)
end

---Call it when KOReader has laid the book out again: brings the length of the lines on the Type tab up to date, if that is
---open. KOReader is about to redraw the screen then. Only now is it right to ask how long the lines are: asking earlier
---would make the engine lay the book out on the spot.
---@param ui ReaderUI
function Type.laidOut(ui)
    local window = ui.comfort_type_window
    if window and not window.closed and window.page_now.tabs == "type" then
        UIManager:nextTick(function()
            local letters = not window.closed and Type.measure(ui)
            if letters and letters ~= window.letters then
                window.letters = letters
                window:rebuild()
            end
        end)
    end
end

return Type
