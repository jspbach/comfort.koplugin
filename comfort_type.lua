-- Looks and Type, behind "Aa": which look this book wears, and the type settings that matter, each with a lesson.
-- One window with pages in it. A page is a function that returns its title, rows and footer; the window does the rest.
--
-- The rows come from three places, so there is no list of settings here: what KOReader has (comfort_controls.lua), what
-- to call it, in which order, and what to say about it (lessons/*.md), and what the reader wants to see.
local K = require("comfort_kit")
local Controls = require("comfort_controls")
local Lessons = require("comfort_lessons")
local Looks = require("comfort_looks")
local Measure = require("comfort_measure")
local Rows = require("comfort_rows")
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
local S = K.S
local same = Controls.same

K.needs(
    "type",
    ReaderStyleTweak,
    "ReaderStyleTweak",
    "isTweakEnabled",
    "resolveConflictsBeforeEnabling",
    "updateCssText"
)

local Type = {}
local HEAD, FOOT = 62, 58
local SHEET = 0.76 -- of the screen: the rest shows the page change
local LEFT, RIGHT = 28, 30
local PAUSE = 0.7 -- seconds without a tap, then the book is laid out

-- ---- small painted things --------------------------------------------------

local function middle(widget, y, h) return y + math.floor((h - widget:getSize().h) / 2) end
local function put(bb, widget, x, y, h) widget:paintTo(bb, x, middle(widget, y, h)) end

local function paintSwitch(bb, x, y, h, on)
    local w, d, r = S(52), S(30), S(15)
    y = y + math.floor((h - d) / 2)
    bb:paintRoundedRect(x, y, w, d, K.BLACK, r)
    if not on then
        bb:paintRoundedRect(x + S(2), y + S(2), w - 2 * S(2), d - 2 * S(2), K.WHITE, r - S(2))
    end
    local knob = S(18)
    bb:paintRoundedRect(
        on and x + w - knob - S(6) or x + S(6),
        y + math.floor((d - knob) / 2),
        knob,
        knob,
        on and K.WHITE or K.BLACK,
        math.floor(knob / 2)
    )
end

-- A pill cut into words; the chosen one is black. pick(value) on tap.
local function paintChoice(row, bb, right, y, h, options, value, pick)
    local width, words = 0, {}
    for i, option in ipairs(options) do
        local chosen = same(option[1], value)
        words[i] = row:text("option" .. i, option[2], 14, { bold = chosen, color = chosen and K.WHITE or K.BLACK })
        words[i].room = words[i]:getSize().w + 2 * S(11)
        width = width + words[i].room
    end
    local x, d = right - width, S(38)
    local top = y + math.floor((h - d) / 2)
    bb:paintRoundedRect(x - S(1), top - S(1), width + 2 * S(1), d + 2 * S(1), K.BLACK, S(19))
    bb:paintRoundedRect(x + S(1), top + S(1), width - 2 * S(1), d - 2 * S(1), K.WHITE, S(17))
    for i, option in ipairs(options) do
        local room = words[i].room
        if same(option[1], value) then
            bb:paintRoundedRect(x, top, room, d, K.BLACK, S(18))
            if i > 1 then -- round only where the pill itself is round
                bb:paintRect(x, top, math.floor(room / 2), d, K.BLACK)
            end
            if i < #options then
                bb:paintRect(x + math.floor(room / 2), top, room - math.floor(room / 2), d, K.BLACK)
            end
        end
        put(bb, words[i], x + S(11), y, h)
        row:zone(x, room, function() pick(option[1]) end)
        x = x + room
    end
    return width
end

local function paintChips(row, bb, right, y, h, options, value, flip)
    local d, x = S(36), right
    for i = #options, 1, -1 do
        x = x - d - S(5)
        local top = y + math.floor((h - d) / 2)
        bb:paintRoundedRect(x, top, d, d, K.BLACK, S(8))
        if not value[i] then
            bb:paintRoundedRect(x + S(1), top + S(1), d - 2 * S(1), d - 2 * S(1), K.WHITE, S(7))
        end
        local word = row:text("chip" .. i, options[i][2], 13, { bold = true, color = value[i] and K.WHITE or K.BLACK })
        put(bb, word, x + math.floor((d - word:getSize().w) / 2), y, h)
        row:zone(x, d + S(5), function() flip(i) end)
    end
    return right - x
end

local function paintStep(row, bb, right, y, h, text, less, more)
    local cell, room = S(48), math.max(S(58), row:text("value", text, 17, { bold = true }):getSize().w + S(10))
    local x = right - 2 * cell - room
    local cy, arm, thick = y + math.floor(h / 2), S(8), math.max(2, S(1.6))
    local function sign(cx, plus, active)
        local color = active and K.BLACK or K.HAIR
        bb:paintRect(cx - arm, cy - math.floor(thick / 2), 2 * arm, thick, color)
        if plus then
            bb:paintRect(cx - math.floor(thick / 2), cy - arm, thick, 2 * arm, color)
        end
    end
    sign(x + math.floor(cell / 2), false, less)
    sign(right - math.floor(cell / 2), true, more)
    local value = row:text("value", text, 17, { bold = true })
    put(bb, value, x + cell + math.floor((room - value:getSize().w) / 2), y, h)
    row:zone(x, cell + math.floor(room / 2), less or function() end)
    row:zone(x + cell + math.floor(room / 2), cell + math.floor(room / 2) + S(12), more or function() end)
    return 2 * cell + room
end

-- A button inside a row. Returns the x after it.
local function paintButton(row, bb, x, y, slot, text, filled, tapped)
    local word = row:text(slot, text, 15, { bold = true, color = filled and K.WHITE or K.BLACK })
    local w, h = word:getSize().w + 2 * S(16), S(40)
    bb:paintRoundedRect(x, y, w, h, K.BLACK, S(20))
    if not filled then
        bb:paintRoundedRect(x + S(1.5), y + S(1.5), w - 2 * S(1.5), h - 2 * S(1.5), K.WHITE, S(18))
    end
    put(bb, word, x + S(16), y, h)
    row:zone(x, w, tapped)
    return x + w + S(10)
end

local function rule(bb, x, y, w, h) bb:paintRect(x + S(LEFT), y + h - S(1), w - S(LEFT) - S(RIGHT), S(1), K.HAIR) end

-- ---- rows ------------------------------------------------------------------

-- Paragraphs, as tall as they need to be. `shade` = on grey.
local function words(text, width, size, opt)
    opt = opt or {}
    local room = width - S(LEFT) - S(RIGHT)
    local box = TextBoxWidget:new({
        text = text,
        face = opt.face or K.ui(size),
        bold = opt.bold,
        width = room,
        line_height = opt.line_height or 0.25,
        bgcolor = opt.shade and K.SHADE or nil,
    })
    local pad = opt.pad or 9
    return {
        h = math.ceil(box:getSize().h / S(1)) + 2 * pad,
        paint = function(_row, bb, x, y, w, h)
            if opt.shade then
                bb:paintRect(x, y, w, h, K.SHADE)
            end
            box:paintTo(bb, x + S(LEFT), y + S(pad))
        end,
    }
end
local function heading(text)
    return {
        h = 38,
        paint = function(row, bb, x, y, w, h)
            row:text("name", text, 15, { bold = true, max_width = w - S(60) }):paintTo(bb, x + S(LEFT), y + h - S(26))
        end,
    }
end

-- One setting: its i, its name, what is worth saying below it, and its control at the right.
function Type.settingRow(window, control, entry)
    local name = entry and entry.name or control.title or control.name or control.id
    return {
        h = 52,
        control = control,
        held = function() window:lesson(control, entry) end,
        paint = function(row, bb, x, y, w, h)
            local value, waiting = window:value(control)
            put(bb, window.info, x + S(23), y, h)
            row:zone(x, S(58), function() window:lesson(control, entry) end)
            local right, used = x + w - S(RIGHT), 0
            local function choose(new) window:change(control, new) end
            if control.kind == "switch" then
                paintSwitch(bb, right - S(52), y, h, value == control.on)
                used = S(52)
                row:zone(
                    right - S(110),
                    S(110) + S(RIGHT) - S(14),
                    function() choose(value == control.on and control.off or control.on) end
                )
            elseif control.kind == "choice" then
                used = paintChoice(row, bb, right, y, h, control.options, value, choose)
            elseif control.kind == "chips" then
                used = paintChips(row, bb, right, y, h, control.options, value, function(i)
                    local new = {}
                    for n = 1, #control.options do
                        new[n] = value[n] or false
                    end
                    new[i] = not new[i]
                    choose(new)
                end)
            elseif control.kind == "step" then
                local less, more = control.move(value, -1), control.move(value, 1)
                used = paintStep(
                    row,
                    bb,
                    right,
                    y,
                    h,
                    control.show(value),
                    less ~= nil and function() choose(less) end or nil,
                    more ~= nil and function() choose(more) end or nil
                )
            else -- a list of its own
                put(bb, window.arrow, right - S(18), y, h)
                local shown = row:text("value", control.show(value), 17, { max_width = math.floor(w * 0.5) })
                used = shown:getSize().w + S(24)
                put(bb, shown, right - used, y, h)
                row:zone(right - used - S(20), used + S(40), function() window:open(control.screen, control) end)
            end
            local room = w - S(58) - S(RIGHT) - used - S(12)
            local note = window:noteFor(control, value, waiting)
            local title = row:text("name", name, 16, { bold = waiting, max_width = room })
            if note then
                local small = row:text("note", note, 13, { color = K.GREY, max_width = room })
                local both = title:getSize().h + small:getSize().h - S(3)
                local top = y + math.floor((h - both) / 2)
                title:paintTo(bb, x + S(58), top)
                small:paintTo(bb, x + S(58), top + both - small:getSize().h)
            else
                put(bb, title, x + S(58), y, h)
            end
            rule(bb, x, y, w, h)
        end,
    }
end

-- ---- pages -----------------------------------------------------------------

local Pages = {}
local waiting_for = {} -- file → { id = value }

local function dayOf(date) return date and os.date("%d %b", date):gsub("^0", "") or "" end
local function join(set, ids, most)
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
function Type.nameOf(set, id)
    local entry = Lessons.index().by[id]
    return entry and entry.name or set.by[id].title or set.by[id].name or id
end

-- What the top of Looks says: title, line below, buttons = { { text, what it does } }.
function Type.words(window, state)
    local set, name = window.set, Looks.name(state.look)
    local n = #state.differs
    local function wear(keep)
        return function() window:wear(state.look, keep) end
    end
    local function update()
        return function() window:updateLook(state.look) end
    end
    if n == 0 then
        return T(_("This book wears %1."), name), _("Every setting in the look matches."), {}
    elseif not state.sure then
        local line = n == 1 and T(_("Nearest: %1. One setting differs: %2."), name, join(set, state.differs, 3))
            or T(_("Nearest: %1. %2 settings differ: %3."), name, n, join(set, state.differs, 3))
        return _("This book has its own look."),
            line,
            {
                { _("Save as a look"), function() window:newLook() end },
                { T(_("Put on %1"), name), wear() },
            }
    elseif #state.look_changed == 0 then
        local line
        if n == 1 then
            local control, values = set.by[state.differs[1]], Looks.values(set, state.look)
            line = T(
                _("One thing is different here: %1 is %2. The look says %3."),
                Type.nameOf(set, control.id),
                control.show(control.get()),
                control.show(values[control.id])
            )
        else
            line = T(_("%1 things are different here: %2."), n, join(set, state.differs, 4))
        end
        return T(_("This book wears %1."), name),
            line,
            { { _("Put back"), wear() }, { _("Keep in the look"), update() } }
    elseif #state.book_changed == 0 then
        return T(_("%1 has changed."), name),
            T(_("You put it on here on %1. Different since then: %2."), dayOf(state.date), join(set, state.differs, 4)),
            { { _("Update this book"), wear() } }
    end
    return T(_("%1 has changed, and so has this book."), name),
        T(_("The look: %1. This book: %2."), join(set, state.look_changed, 3), join(set, state.book_changed, 3)),
        { { _("Update, keep mine"), wear(state.book_changed) }, { _("Update all"), wear() } }
end

function Pages.looks(window)
    local set, width = window.set, window.dimen.w
    local state = window.state
    local title, line, buttons = Type.words(window, state)
    local rows = {
        words(title, width, 22, { face = K.book(window.ui, 22), bold = true, pad = 8, line_height = 0.1 }),
        words(line, width, 15, { pad = 0 }),
    }
    if #buttons > 0 then
        rows[#rows + 1] = {
            h = 62,
            paint = function(row, bb, x, y)
                x = x + S(LEFT)
                for i, button in ipairs(buttons) do
                    x = paintButton(row, bb, x, y + S(12), "button" .. i, button[1], i == 1, button[2])
                end
            end,
        }
    end
    if not Looks.available(set) then
        rows[#rows + 1] = words(_("Turn on KOReader's Profiles plugin to save looks of your own."), width, 15)
    end
    rows[#rows + 1] = heading(_("Your looks"))
    local book = Looks.book(set)
    for _i, name in ipairs(Looks.list(set)) do
        local worn = name == state.look and (state.sure or #state.differs == 0)
        local n = #Looks.diff(set, Looks.values(set, name), book)
        local note = n == 0 and _("Same as this book") or n == 1 and _("1 difference") or T(_("%1 differences"), n)
        rows[#rows + 1] = {
            h = 60,
            tapped = function() window:wear(name) end,
            held = function() window:open("inside", name) end,
            paint = function(row, bb, x, y, w, h)
                if worn then
                    bb:paintRect(x, y, w, h, K.SHADE)
                end
                local label = Looks.name(name) .. (name == Looks.DEFAULT and "  ★" or "")
                local size, room = 20, w - S(LEFT) - S(80)
                row:text("name", label, size, { face = K.book(window.ui, size), bold = worn, max_width = room })
                    :paintTo(bb, x + S(LEFT), y + S(6))
                local small = row:text("note", note, 13, { color = K.GREY, max_width = room })
                small:paintTo(bb, x + S(LEFT), y + h - small:getSize().h - S(5))
                put(bb, window.info, x + w - S(RIGHT) - S(25), y, h)
                row:zone(x + w - S(74), S(74), function() window:open("inside", name) end)
                rule(bb, x, y, w, h)
            end,
        }
    end
    return {
        tabs = "looks",
        rows = rows,
        foot = function()
            return Looks.available(set)
                    and K.textButton(
                        _("Save this book as a look"),
                        function() window:newLook() end,
                        { plain = true, bold = false }
                    )
                or nil
        end,
    }
end

-- Everything a look says, beside what the book has.
function Pages.inside(window, name)
    local set, width = window.set, window.dimen.w
    local values, book = Looks.values(set, name) or {}, Looks.book(set)
    local differs = {}
    for _i, id in ipairs(Looks.diff(set, values, book)) do
        differs[id] = true
    end
    local function line(id, a, b, bold)
        return {
            h = 42,
            paint = function(row, bb, x, y, w, h)
                local look = { bold = bold, max_width = math.floor(w * 0.36) }
                put(bb, row:text("name", id, 15, look), x + S(LEFT), y, h)
                look.max_width = math.floor(w * 0.29)
                put(bb, row:text("look", a, 15, look), x + math.floor(w * 0.43), y, h)
                look.max_width = math.floor(w * 0.2)
                put(bb, row:text("book", b, 15, look), x + math.floor(w * 0.74), y, h)
                rule(bb, x, y, w, h)
            end,
        }
    end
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
    -- what differs first; then the rest, without the switches that are off in both
    local first, rest, quiet = {}, {}, 0
    for _i, id in ipairs(order) do
        local control = set.by[id]
        local shown = control.show(values[id])
        if differs[id] then
            first[#first + 1] = line(Type.nameOf(set, id), shown, control.show(book[id]), true)
        elseif control.single and not values[id] and not window.show_all then
            quiet = quiet + 1
        else
            rest[#rest + 1] = line(Type.nameOf(set, id), shown, _("same"), false)
        end
    end
    local rows = { line("", _("This look"), _("This book"), false) }
    for _i, part in ipairs({ first, rest }) do
        for _j, row in ipairs(part) do
            rows[#rows + 1] = row
        end
    end
    if quiet > 0 then
        rows[#rows + 1] = {
            h = 52,
            paint = function(row, bb, x, y, _w, h)
                put(
                    bb,
                    row:text("name", T(_("Show %1 more that are off"), quiet), 15, { bold = true }),
                    x + S(LEFT),
                    y,
                    h
                )
            end,
            tapped = function()
                window.show_all = true
                window:rebuild()
            end,
        }
    end
    local is_default = name == Looks.DEFAULT
    if is_default then
        rows[#rows + 1] = words(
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
                K.textButton(_("Put on"), function() window:wear(name) end, { filled = true }),
                K.gap(8),
                K.textButton(_("Update from this book"), function() window:updateLook(name) end),
            })
            if not is_default then
                table.insert(group, K.gap(2))
                table.insert(
                    group,
                    K.iconButton("note", _("Rename"), function() window:renameLook(name) end, { size = 22 })
                )
                table.insert(
                    group,
                    K.iconButton("trash", _("Delete look"), function() window:deleteLook(name) end, { size = 22 })
                )
            end
            return group
        end,
    }
end

-- Is a setting on the tab? The reader's word, else the ★ in the lessons.
local function shown(entry, control)
    local wish = K.get("type_shown", {})[control.id]
    if wish ~= nil then
        return wish
    end
    return entry and entry.shown or false
end

-- visit(control, entry, group) for every setting in the order of the lessons; the ones without a lesson come last.
function Type.each(set, visit)
    local seen, group = {}, nil
    for _i, entry in ipairs(Lessons.index().all) do
        if entry.topic ~= "fix-this-book" and not entry.is_font then
            if entry.level == 2 then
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

-- How many letters fit on a line, read from the page itself.
function Type.measure(ui)
    local document = ui.document
    local margins = document:getPageMargins()
    local W, H = Screen:getWidth(), Screen:getHeight()
    local longest = 0
    for i = 1, 8 do
        local y = math.floor(H * (0.1 + 0.08 * i))
        local ok, line = pcall(function()
            local from, to = { x = margins.left + 1, y = y }, { x = W - margins.right - 1, y = y }
            local found = document:getTextFromPositions(from, to, true)
            return found and found.sboxes and #found.sboxes == 1 and found.text
        end)
        if ok and line then
            local _text, letters = line:gsub("[^\128-\191]", "")
            longest = math.max(longest, letters)
        end
    end
    return longest > 15 and longest or nil
end

function Pages.type(window)
    local set, width = window.set, window.dimen.w
    local rows, all, n = {}, 0, 0
    local letters = window.letters
    if letters then
        local good = letters < 45 and _("A little short: 45 to 75 reads well.")
            or letters > 75 and _("A little long: 45 to 75 reads well.")
            or _("That reads well.")
        rows[1] = words(T(_("Your page: about %1 characters a line. %2"), letters, good), width, 15, { shade = true })
    end
    Type.each(set, function(control, entry)
        all = all + 1
        if shown(entry, control) then
            n = n + 1
            rows[#rows + 1] = Type.settingRow(window, control, entry)
        end
    end)
    local on = 0
    for id in pairs(Looks.repairs(set)) do
        local control = set.by[id]
        if control and control.get() == control.on then
            on = on + 1
        end
    end
    local function link(name, note, value, open)
        return {
            h = 56,
            tapped = open,
            paint = function(row, bb, x, y, w, h)
                row:text("name", name, 16, { bold = true }):paintTo(bb, x + S(LEFT), y + S(7))
                local small = row:text("note", note, 13, { color = K.GREY })
                small:paintTo(bb, x + S(LEFT), y + h - small:getSize().h - S(6))
                put(bb, window.arrow, x + w - S(RIGHT) - S(18), y, h)
                local text = row:text("value", value, 15)
                put(bb, text, x + w - S(RIGHT) - S(24) - text:getSize().w, y, h)
                rule(bb, x, y, w, h)
            end,
        }
    end
    rows[#rows + 1] = link(
        _("Fix this book"),
        _("Repairs, for this book only"),
        on > 0 and T(_("%1 on"), on) or _("None on"),
        function() window:open("fix") end
    )
    rows[#rows + 1] = link(
        _("Choose what shows"),
        _("Every setting KOReader has"),
        T(_("%1 of %2"), n, all),
        function() window:open("choose") end
    )
    return { tabs = "type", rows = rows, foot = function() return Type.applyBar(window) end }
end

-- The footer of Type: change at once or wait, and the button that does it.
function Type.applyBar(window)
    local wait, n = K.get("type_wait", false), Controls.count(window.pending)
    local picture = Widget:extend({})
    function picture:getSize() return Geom:new({ w = S(52), h = S(K.CELL) }) end
    function picture:paintTo(bb, x, y)
        self.dimen = Geom:new({ x = x, y = y, w = S(52), h = S(K.CELL) })
        paintSwitch(bb, x, y, S(K.CELL), wait)
    end
    local toggle = K.Tap:new({
        hint = _("Wait before changing"),
        callback = function() window:setWait(not wait) end,
        HorizontalGroup:new({ align = "center", picture:new({}), K.gap(9), K.text(_("Wait"), 15) }),
    })
    local right
    if n > 0 and wait then
        right = HorizontalGroup:new({
            align = "center",
            K.textButton(_("Drop"), function() window:drop() end, { plain = true, bold = false }),
            K.textButton(
                n == 1 and _("Apply 1 change") or T(_("Apply %1 changes"), n),
                function() window:apply() end,
                { filled = true, hint = _("Apply") }
            ),
        })
    else
        local state = window.state
        if state.sure and #state.differs > 0 then
            right = K.textButton(
                T(_("Update %1"), Looks.name(state.look)),
                function() window:updateLook(state.look) end,
                { hint = _("Update look"), max_width = S(230) }
            )
        end
    end
    return toggle, right
end

function Pages.fix(window)
    local set, rows = window.set, {}
    rows[1] = words(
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

function Pages.choose(window)
    local rows, last = {}, nil
    Type.each(window.set, function(control, entry, group)
        if group ~= last then
            rows[#rows + 1], last = heading(group), group
        end
        local name = entry and entry.name or control.title or control.id
        rows[#rows + 1] = {
            h = 48,
            held = function() window:lesson(control, entry) end,
            tapped = function()
                local wishes = K.get("type_shown", {})
                local usual, new = entry and entry.shown or false, not shown(entry, control)
                wishes[control.id] = nil
                if new ~= usual then -- keep only what differs, so that new stars still show
                    wishes[control.id] = new
                end
                K.set("type_shown", wishes)
                window:refresh(rows[1] and window.list.region)
            end,
            paint = function(row, bb, x, y, w, h)
                local d, top = S(24), y + math.floor((h - S(24)) / 2)
                bb:paintRoundedRect(x + S(LEFT), top, d, d, K.BLACK, S(4))
                if shown(entry, control) then
                    put(bb, window.check, x + S(LEFT) + S(2), y, h)
                else
                    bb:paintRoundedRect(x + S(LEFT + 1.5), top + S(1.5), d - 2 * S(1.5), d - 2 * S(1.5), K.WHITE, S(3))
                end
                local now = row:text("value", control.show(control.get()), 14, {
                    color = K.GREY,
                    max_width = math.floor(w * 0.3),
                })
                put(bb, now, x + w - S(84) - now:getSize().w, y, h)
                local room = w - S(84) - now:getSize().w - S(LEFT + 52)
                put(bb, row:text("name", name, 16, { max_width = room }), x + S(LEFT + 40), y, h)
                put(bb, window.info, x + w - S(RIGHT) - S(29), y, h)
                row:zone(x + w - S(78), S(78), function() window:lesson(control, entry) end)
                rule(bb, x, y, w, h)
            end,
        }
    end)
    return {
        title = _("Choose what shows"),
        tall = true,
        rows = rows,
        foot = function()
            return K.textButton(_("Back to the usual ones"), function()
                K.set("type_shown", nil)
                window:rebuild()
            end, { plain = true, bold = false })
        end,
    }
end

-- What a font may be known as: KOReader's name first, then the one in KOReader's menu, and its file.
function Type.namesOf(face, path, index)
    local names = { face }
    if path then
        names[2] = require("fontlist"):getLocalizedFontName(path, index) or path
        names[3] = path
    end
    return names
end
-- A line in a script the font has: its card's, else the first group's that fits; and the line's first sentence.
-- The second sentence of the Latin line is Vietnamese, which many fonts can't write: those get the first alone.
function Type.sampleFor(path, index, card)
    local function fits(line)
        local first = line:match("^.-%. ") or line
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
Type.FOX = "The quick brown fox jumps over the lazy dog."

-- Fonts, each drawn in itself. A font is opened when its row is seen for the first time.
function Pages.fonts(window)
    local control = window.set.by.font
    local cre = require("document/credocument"):engineInit()
    local mine, bundled = {}, {}
    local now = window:value(control)
    for _i, face in ipairs(cre.getFontFaces()) do
        local path, index = Type.fileOf(face)
        local font = { face = face, path = path, index = index }
        font.bundled = path
                and (path:find("/fonts/noto/", 1, true) or path:find("/fonts/free", 1, true) or path:find(
                    "/fonts/droid/",
                    1,
                    true
                ))
                and true
            or false
        if face == now then
            table.insert(mine, 1, font)
        else
            table.insert(font.bundled and bundled or mine, font)
        end
    end
    local rows = {}
    for _i, list in ipairs({ mine, bundled }) do
        for _j, font in ipairs(list) do
            local card = Lessons.font(Type.namesOf(font.face, font.path, font.index))
            local sample
            rows[#rows + 1] = {
                h = 78,
                tapped = function()
                    window:change(control, font.face)
                    window:back()
                end,
                held = function() window:fontCard(font.face) end,
                paint = function(row, bb, x, y, w, h)
                    if font.face == window:value(control) then
                        bb:paintRect(x, y, w, h, K.SHADE)
                    end
                    if not font.drawn and font.path then
                        local number = Measure.regular(font.path, font.index)
                        font.drawn = Font:getFace(font.path, 23, number)
                        local tall = font.drawn.ftsize:getHeightAndAscender() / S(50) -- Nastaliq hangs over two lines
                        if tall > 1 then
                            font.drawn = Font:getFace(font.path, math.floor(23 / tall ^ 0.7), number)
                        end
                    end
                    sample = sample or select(2, Type.sampleFor(font.path, font.index, card))
                    local room = w - S(LEFT) - S(80)
                    local text = row:text("sample", sample, 23, {
                        face = font.drawn or K.ui(20),
                        name = font.face,
                        max_width = room,
                        auto_direction = true,
                    })
                    text:paintTo(bb, x + S(LEFT), y + math.floor((S(50) - text:getSize().h) / 2) + S(3))
                    local note = font.bundled and _("Comes with KOReader") or _("Yours")
                    if font.face == control.default() then
                        note = note .. "  ·  " .. _("Default")
                    end
                    local name = row:text("name", font.face, 14, { bold = true, max_width = math.floor(room * 0.6) })
                    local base = y + h - name:getSize().h - S(5)
                    name:paintTo(bb, x + S(LEFT), base)
                    row:text("note", note, 14, { color = K.GREY, max_width = math.floor(room * 0.4) })
                        :paintTo(bb, x + S(LEFT) + name:getSize().w + S(10), base)
                    put(bb, window.info, x + w - S(RIGHT) - S(25), y, h)
                    row:zone(x + w - S(74), S(74), function() window:fontCard(font.face) end)
                    rule(bb, x, y, w, h)
                end,
            }
        end
    end
    return {
        title = _("Fonts"),
        tall = true,
        rows = rows,
        info = function() window:open("about") end,
        foot = function()
            return K.textButton(
                _("Words for what you feel"),
                function() window:article("typefaces", "Words for what you feel") end,
                { plain = true, bold = false }
            ),
                K.textButton(_("Font settings"), function() window:menu() end, { plain = true, bold = false })
        end,
    }
end

-- "Which font is this?": the nearest cards first, then all of them.
function Pages.which(window, face)
    local path, index = Type.fileOf(face)
    local names = Type.namesOf(face, path, index)
    local covers = function(line) return path and Measure.covers(path, index, line:match("^.-%. ") or line) end
    local nearest = Lessons.nearest(names, path and Measure.font(path, index), covers, 5)
    local rows = {
        words(
            Lessons.font(names) and T(_("Which card fits %1?"), face)
                or T(_("%1 has no card under its name. Is it one of these?"), face),
            window.dimen.w,
            15,
            { shade = true }
        ),
    }
    local function add(entry, why)
        local first = Lessons.markdown(entry):match("^[^\n]*"):gsub("[%*`]", "")
        rows[#rows + 1] = {
            h = 62,
            tapped = function()
                Lessons.chooseCard(face, entry)
                window:back()
                window:fontCard(face)
            end,
            paint = function(row, bb, x, y, w, h)
                local right = why and row:text("why", why, 13, { color = K.GREY })
                local room = w - S(LEFT) - S(RIGHT) - (right and right:getSize().w + S(12) or 0)
                row:text("name", entry.name, 17, { bold = true, max_width = room }):paintTo(bb, x + S(LEFT), y + S(7))
                local small = row:text("note", first, 13, { color = K.GREY, max_width = w - S(LEFT) - S(RIGHT) })
                small:paintTo(bb, x + S(LEFT), y + h - small:getSize().h - S(6))
                if right then
                    right:paintTo(bb, x + w - S(RIGHT) - right:getSize().w, y + S(11))
                end
                rule(bb, x, y, w, h)
            end,
        }
    end
    for _i, near in ipairs(nearest) do
        add(near.entry, near.by == "name" and _("similar name") or _("similar shape"))
    end
    rows[#rows + 1] = heading(_("All cards"))
    for _i, entry in ipairs(Lessons.index().all) do
        if entry.is_font and entry.level == 3 then
            add(entry)
        end
    end
    return {
        title = _("Which font is this?"),
        tall = true,
        rows = rows,
        foot = function()
            return K.textButton(_("None of these"), function()
                Lessons.chooseCard(face, nil)
                window:back()
                window:fontCard(face)
            end, { plain = true, bold = false })
        end,
    }
end

-- The articles in typefaces*.md: one row for each heading.
function Pages.about(window)
    local rows = {}
    for _i, entry in ipairs(Lessons.index().all) do
        if entry.topic:sub(1, 9) == "typefaces" and entry.level == 2 then
            rows[#rows + 1] = {
                h = 60,
                tapped = function() window:showLesson(entry.name, entry) end,
                paint = function(row, bb, x, y, w, h)
                    local look = { face = K.book(window.ui, 21), max_width = w - S(100) }
                    put(bb, row:text("name", entry.name, 21, look), x + S(LEFT), y, h)
                    put(bb, window.arrow, x + w - S(RIGHT) - S(18), y, h)
                    rule(bb, x, y, w, h)
                end,
            }
        end
    end
    return { title = _("About type"), tall = true, rows = rows }
end

function Pages.languages(window, control)
    local tags, names = window.ui.typography.getLangTags()
    local rows, first = {}, 1
    for i, tag in ipairs(tags) do
        if tag ~= true then
            rows[#rows + 1] = {
                h = 48,
                tapped = function()
                    window:change(control, tag)
                    window:back()
                end,
                paint = function(row, bb, x, y, w, h)
                    local current = tag == window:value(control)
                    if current then
                        bb:paintRect(x, y, w, h, K.SHADE)
                    end
                    put(
                        bb,
                        row:text("name", names[i], 16, { bold = current, max_width = w - S(90) }),
                        x + S(LEFT),
                        y,
                        h
                    )
                    rule(bb, x, y, w, h)
                end,
            }
            if tag == window:value(control) then
                first = #rows - 4
            end
        end
    end
    return { title = Type.nameOf(window.set, control.id), tall = true, rows = rows, first = first }
end

-- ---- the window ------------------------------------------------------------

local Window = InputContainer:extend({ name = "comfort_type" })

function Window:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = {}
    for name, ges in pairs({ Tap = "tap", Hold = "hold", Swipe = "swipe", Pan = "pan", PanRelease = "pan_release" }) do
        self.ges_events["Type" .. name] = { GestureRange:new({ ges = ges, range = self.dimen }) }
    end
    if Device:hasKeys() then
        local group = Device.input.group
        self.key_events =
            { Close = { { group.Back } }, NextPage = { { group.PgFwd } }, PrevPage = { { group.PgBack } } }
    end
    self.set = Controls.of(self.ui)
    self.info, self.arrow = K.icon("info", 25), K.icon("next", 18)
    self.check = K.icon("check", 20)
    local file = self.ui.document.file -- changes that wait survive closing the window, and KOReader reloading the book
    waiting_for[file] = waiting_for[file] or {}
    self.pending = waiting_for[file]
    self.letters = Type.measure(self.ui)
    self.follow = function() self:apply() end
    self.stack = {}
    self:readState()
    self:open(self.page or K.get("type_tab", "type"))
end

-- Go to a page. The two tabs replace each other; everything else goes on top.
function Window:open(name, argument)
    if name == "looks" or name == "type" then
        self.stack = {}
        K.set("type_tab", name)
    end
    self.stack[#self.stack + 1] = { name = name, argument = argument }
    self.show_all = nil
    self:rebuild(true)
end
function Window:back()
    if #self.stack < 2 then
        return self:onClose()
    end
    self.stack[#self.stack] = nil
    self:rebuild()
    return true
end

-- Make the page again, from what is true now, and keep the place in its list. `quiet` = somebody else redraws the screen.
function Window:rebuild(new, quiet)
    local at = self.stack[#self.stack]
    if self.list then
        at.first = not new and self.built == at and self.list.first or at.first
        self.list:free()
    end
    for i = 1, 2 do
        if self[i] then
            self[i]:free()
        end
    end
    local page = Pages[at.name](self, at.argument)
    self.page_now, self.built = page, at
    local old = self.region
    local height = page.tall and self.dimen.h or math.floor(self.dimen.h * SHEET)
    self.region = Geom:new({ x = 0, y = self.dimen.h - height, w = self.dimen.w, h = height })
    self[1] = self:head(page)
    self[2] = self:foot(page)
    local top = self.region.y + self[1]:getSize().h
    self.list = Rows.new(
        page.rows,
        Geom:new({ x = 0, y = top, w = self.dimen.w, h = self.dimen.h - top - S(FOOT) }),
        at.first or page.first
    )
    if not quiet then
        self:refresh(old and old:combine(self.region) or self.region)
    end
end

function Window:head(page)
    local W = self.dimen.w
    local close = K.iconButton("close", _("Close"), function() self:onClose() end)
    if page.tabs then
        local tabs = HorizontalGroup:new({ align = "center", K.gap(LEFT - 8) })
        for _i, tab in ipairs({ { "looks", _("Looks") }, { "type", _("Type") } }) do
            local lit = tab[1] == page.tabs
            table.insert(
                tabs,
                K.Tap:new({
                    hint = tab[2],
                    callback = function() self:open(tab[1]) end,
                    Type.tab(tab[2], lit),
                })
            )
        end
        local more = K.iconButton("more", _("KOReader's text settings"), function()
            self:onClose()
            self.ui:handleEvent(Event:new("ShowConfigMenu"))
        end)
        return K.line(W, HEAD, tabs, HorizontalGroup:new({ more, close, K.gap(10) }))
    end
    local left = HorizontalGroup:new({
        align = "center",
        K.gap(8),
        K.iconButton("back", _("Back"), function() self:back() end),
        K.gap(4),
        K.text(page.title, 23, { face = K.book(self.ui, 23), bold = true, max_width = W - S(230) }),
    })
    if page.info then
        table.insert(left, K.iconButton("info", _("About typefaces"), page.info))
    end
    return K.line(W, HEAD, left, HorizontalGroup:new({ close, K.gap(10) }))
end

-- A word with a thick line under it when you are there.
local Tab = Widget:extend({})
function Tab:getSize() return Geom:new({ w = self.word:getSize().w + 2 * S(14), h = S(HEAD) }) end
function Tab:free() self.word:free() end
function Tab:paintTo(bb, x, y)
    local size = self:getSize()
    self.dimen = Geom:new({ x = x, y = y, w = size.w, h = size.h })
    put(bb, self.word, x + S(14), y, size.h)
    if self.lit then
        bb:paintRect(x + S(14), y + size.h - S(5), size.w - 2 * S(14), S(4), K.BLACK)
    end
end
function Type.tab(text, lit) return Tab:new({ word = K.text(text, 19, { bold = lit }), lit = lit }) end

function Window:foot(page)
    local left, right
    if page.foot then
        left, right = page.foot()
    end
    return K.line(
        self.dimen.w,
        FOOT,
        left and HorizontalGroup:new({ align = "center", K.gap(page.tabs == "looks" and LEFT - 14 or 18), left }),
        right and HorizontalGroup:new({ align = "center", right, K.gap(18) })
    )
end

function Window:paintTo(bb)
    local r = self.region
    if self.page_now.tall then
        bb:paintRect(r.x, r.y, r.w, r.h, K.WHITE)
    else
        local round, border = S(18), S(1.5)
        bb:paintRoundedRect(r.x, r.y, r.w, r.h, K.BLACK, round)
        bb:paintRoundedRect(r.x, r.y + border, r.w, r.h - border, K.WHITE, round)
        bb:paintRect(r.x, r.y + round, r.w, r.h - round, K.WHITE)
    end
    self.list:paint(bb)
    local head_h, y = self[1]:getSize().h, self.dimen.h - S(FOOT)
    self[1]:paintTo(bb, 0, r.y)
    bb:paintRect(0, r.y + head_h - S(1), r.w, S(1), K.HAIR)
    bb:paintRect(0, y, r.w, S(FOOT), K.WHITE) -- the last row may be cut off
    bb:paintRect(0, y, r.w, S(1), K.HAIR)
    self[2]:paintTo(bb, 0, y)
end
K.safePaint(Window, "type")

-- Painting is cheap, the screen is not: say exactly which part of it changed.
function Window:refresh(region, mode) UIManager:setDirty(self, mode or "ui", region or self.region) end
function Window:onShow() self:refresh() end
function Window:onCloseWidget()
    self.closed = true
    if not K.get("type_wait", false) then
        self.follow()
    end
    self.list:free()
    if self.ui.comfort_type_window == self then
        self.ui.comfort_type_window = nil
    end
    UIManager:setDirty(nil, "ui", self.region)
end
function Window:onClose()
    UIManager:close(self)
    return true
end

-- ---- changing a setting ------------------------------------------------------

-- What a control shows: the value that waits, or the book's.
function Window:value(control)
    local waiting = self.pending[control.id]
    if waiting ~= nil then
        return waiting, true
    end
    return control.get(), false
end
function Window:noteFor(control, value, waiting)
    if waiting and K.get("type_wait", false) then
        return T(_("Now %1"), control.show(control.get()))
    end
    local state = self.state
    if state and state.sure then
        local says = state.values and state.values[control.id]
        if says ~= nil and not same(says, value) then
            return T(_("%1 says %2"), Looks.name(state.look), control.show(says))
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
    -- Laying out a book takes a while. So the new value shows at once, and the book follows when you stop tapping,
    -- or, if you chose to wait, when you tap Apply.
    UIManager:unschedule(self.follow)
    if not K.get("type_wait", false) then
        UIManager:scheduleIn(PAUSE, self.follow)
    end
    self:showChange(control)
end
-- Only the row and the footer change.
function Window:showChange(control)
    self[2]:free()
    self[2] = self:foot(self.page_now)
    for _i, row in ipairs(self.list.rows) do
        if row.control == control then
            self:refresh(self.list:areaOf(row))
        end
    end
    self:refresh(Geom:new({ x = 0, y = self.dimen.h - S(FOOT), w = self.dimen.w, h = S(FOOT) }))
end
-- The book changed: the notes under the names and the footer may say something else. If a layout follows, KOReader
-- redraws the screen after it, and this window with it. So don't draw it twice.
function Window:changed(layout)
    if not self.closed then
        self:readState()
        self:rebuild(false, layout)
    end
end
function Window:readState()
    local state = Looks.state(self.set)
    state.values = Looks.values(self.set, state.look)
    self.state = state
end

function Window:setWait(on)
    if not on then
        self:apply()
    end
    K.set("type_wait", on)
    self:rebuild()
end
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
function Window:drop()
    UIManager:unschedule(self.follow)
    for id in pairs(self.pending) do
        self.pending[id] = nil
    end
    self:rebuild()
end

-- ---- looks ---------------------------------------------------------------------

function Window:wear(name, keep)
    local before = Looks.wear(self.set, name, keep)
    self:drop()
    self:onClose()
    Type.undoBar(self.ui, self.set, name, before)
end

-- "Now wearing nice 2 · Undo", at the bottom of the page you chose it for.
function Type.undoBar(ui, set, name, before)
    local bar
    local function close() UIManager:close(bar) end
    local group = HorizontalGroup:new({
        align = "center",
        K.gap(10),
        K.text(T(_("Now wearing %1"), Looks.name(name)), 16, { max_width = S(300) }),
        K.gap(6),
        K.textButton(_("Undo"), function()
            close()
            Looks.undo(set, before)
        end, { plain = true }),
        K.iconButton("close", _("Keep it"), close, { size = 18, w = 40 }),
    })
    local frame = K.card(group, { radius = 24, vpad = 0 })
    local size = frame:getSize()
    local x, y = math.floor((Screen:getWidth() - size.w) / 2), Screen:getHeight() - size.h - S(16)
    bar = K.Float:new({ name = "comfort_undo", part = "type", frame = frame, x = x, y = y })
    UIManager:show(bar)
end

function Window:updateLook(name)
    local function go()
        Looks.update(self.set, name)
        self:changed(false)
        UIManager:show(require("ui/widget/notification"):new({ text = T(_("%1 updated"), Looks.name(name)) }))
    end
    if name ~= Looks.DEFAULT then
        return go()
    end
    UIManager:show(require("ui/widget/confirmbox"):new({
        text = _(
            "Use this book's settings for every new book?\n\nStyle tweaks and footnotes also change in books you've already opened."
        ),
        ok_text = _("Update"),
        ok_callback = go,
    }))
end
function Window:nameLook(title, value, done)
    K.ask(title, value, _("Save"), function(name)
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
function Window:newLook()
    self:nameLook(_("Name of the look"), "", function(name)
        Looks.update(self.set, name)
        self:open("looks")
    end)
end
function Window:renameLook(name)
    self:nameLook(_("Rename"), name, function(new)
        Looks.rename(self.set, name, new)
        self:open("looks")
    end)
end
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

-- A variable font has no bold that MuPDF can find, so what is bold here is set in the bold of KOReader's menus.
local function labelFont()
    local path
    for _i, file in ipairs(require("fontlist"):getFontList()) do
        if file:sub(-#Font.fontmap.tfont) == Font.fontmap.tfont then
            path = require("ffi/util").realpath(file)
        end
    end
    return path and "@font-face{font-family:'Label';src:url('" .. path .. "')}\n" or ""
end

local Lesson = InputContainer:extend({ name = "comfort_lesson", covers_fullscreen = true })
function Lesson:init()
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new({ x = 0, y = 0, w = W, h = H })
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    local close = function() self:onClose() end
    local head = K.line(
        W,
        HEAD,
        HorizontalGroup:new({
            align = "center",
            K.gap(8),
            K.iconButton("back", _("Back"), close),
            K.gap(4),
            K.text(
                self.title,
                23,
                { face = K.book(self.ui, 23), bold = true, max_width = W - S(self.other and 250 or 100) }
            ),
        }),
        self.other
            and HorizontalGroup:new({
                K.textButton(_("Not this font?"), function()
                    self:onClose()
                    self.other()
                end, { plain = true, bold = false, size = 14 }),
                K.gap(6),
            })
    )
    self.text = ScrollHtmlWidget:new({
        html_body = self.html,
        css = K.fontCss(self.font or self.ui.font.font_face) .. labelFont() .. CSS,
        default_font_size = S(17),
        width = W - S(LEFT) - S(14),
        height = H - S(HEAD) - S(20),
        scroll_bar_width = S(5),
        text_scroll_span = S(11),
        html_resource_directory = "/",
        dialog = self,
    })
    self[1] = K.fullPage(self.dimen, {
        head,
        K.hline(W),
        K.vgap(14),
        HorizontalGroup:new({ K.gap(LEFT), self.text }),
    })
end
function Lesson:onShow() UIManager:setDirty(self, "ui") end
function Lesson:onCloseWidget() UIManager:setDirty(nil, "ui") end
function Lesson:onClose()
    UIManager:close(self)
    return true
end
K.safePaint(Lesson, "type")

-- by = who wrote it, "" = Claude, nil = say nothing
local function footer(file, by)
    return '\n\n<div class="foot">'
        .. T(
            _(
                "Want to add or correct something? Edit %1 at %2 and send a pull request. You only need to write, not to code."
            ),
            "<b>lessons/" .. file .. "</b>",
            Lessons.repo
        )
        .. (by and "<br/><i class='by'>" .. (by == "" and _("Generated with Claude") or T(
            _("Written by %1"),
            require("util").htmlEscape(by)
        )) .. "</i>" or "")
        .. "</div>"
end
-- title, and what to show: entry (a lesson), html (when there is none), before and after (HTML around it),
-- font (to show it in, else the book's), other (what "Not this font?" does)
function Window:showLesson(title, entry, opt)
    opt = opt or {}
    local html = opt.before or ""
    if entry then
        html = html
            .. Lessons.html(Lessons.markdown(entry))
            .. (opt.after or "")
            .. footer(entry.file.name, Lessons.by(entry))
        html = html:gsub('src="pictures/', 'src="' .. entry.file.dir .. "/pictures/")
    else
        html = html
            .. (opt.after or "")
            .. "<p>"
            .. (opt.other and _("Nobody has written a card for this font yet. Would you?") or _(
                "Nobody has written a lesson for this yet. Would you?"
            ))
            .. "</p>"
            .. footer("README.md")
    end
    UIManager:show(Lesson:new({ ui = self.ui, title = title, html = html, font = opt.font, other = opt.other }))
end
function Window:lesson(control, entry)
    local escape = require("util").htmlEscape
    if entry then
        local stock = T(_("KOReader calls it: %1."), "<b>" .. escape(control.title or control.id) .. "</b>")
        return self:showLesson(entry.name, entry, { after = "<p>" .. stock .. "</p>" })
    end
    local own = control.description and "<p>" .. escape(control.description):gsub("\n", "<br/>") .. "</p>"
    self:showLesson(control.title or control.id, nil, { before = own })
end

function Type.fileOf(face)
    local cre = require("document/credocument"):engineInit()
    local path, index = cre.getFontFaceFilenameAndFaceIndex(face)
    if not path then
        path, index = cre.getFontFaceFilenameAndFaceIndex(face, nil, true)
    end
    return path, index
end

-- The languages whose sample line the font can write.
function Type.languages(path, index)
    local found = {}
    local function try(name, line)
        if line and Measure.covers(path, index, line) then
            found[#found + 1] = name
        end
    end
    try(_("English"), "Rg")
    try(_("Vietnamese"), "ấẫệộươđ")
    try(_("Greek"), "Ελληνική")
    try(_("ancient Greek"), "ἄῥᾷὗ")
    try(_("Russian"), "Привет")
    for _i, sample in ipairs(Lessons.index().samples) do
        if sample.topic ~= "fonts" and sample.topic ~= "fonts-many-scripts" then
            try(sample.group, sample.line)
        end
    end
    return found
end

-- What somebody wrote about a font, a line set in it, and what this device measures. A font that no card knows gets the
-- nearest ones to choose from.
function Window:fontCard(face)
    local path, index = Type.fileOf(face)
    local entry = Lessons.font(Type.namesOf(face, path, index))
    if not entry and K.get("font_cards", {})[face] == nil then
        return self:open("which", face)
    end
    local measured, lines = path and Measure.font(path, index), {}
    for i, row in ipairs(measured and Measure.words(measured) or {}) do
        lines[i] = ("<li><b>%s</b> %s · %s</li>"):format(row[1], row[2], row[3])
    end
    if path then
        local variable, named = Measure.variable(path, index)
        lines[#lines + 1] = "<li><b>"
            .. _("Variable font")
            .. "</b> "
            .. (variable and T(
                _("yes, with %1 named styles. Boldness and bold words use weights the designer drew."),
                named
            ) or _("no. One file is one weight, so Boldness thickens the strokes by itself."))
            .. "</li>"
    end
    if path then
        lines[#lines + 1] = "<li><b>"
            .. _("Has letters for")
            .. "</b> "
            .. table.concat(Type.languages(path, index), ", ")
            .. "</li>"
    end
    local sample = Type.sampleFor(path, index, entry)
    local rtl = sample:find("[\215-\219][\128-\191]") == 1 -- Hebrew and Arabic
    self:showLesson(entry and entry.name or face, entry, {
        before = '<p class="sample"'
            .. (rtl and ' dir="rtl"' or "")
            .. ">"
            .. require("util").htmlEscape(sample)
            .. "</p>",
        after = #lines > 0 and "<p><b>" .. (sample:find("^%a") and _("Measured here") or _(
            "Measured here, on its Latin letters"
        )) .. "</b></p><ul>" .. table.concat(lines) .. "</ul>",
        font = face,
        other = function() self:open("which", face) end,
    })
end
function Window:article(topic, name)
    local entry = Lessons.about(topic, name)
    self:showLesson(name, entry)
end
-- KOReader's own menu, at the tab with its font settings.
function Window:menu()
    self:onClose()
    self.ui.menu:onShowMenu(2)
end

-- ---- hands -------------------------------------------------------------------

function Window:scrollTo(first, mode)
    if first ~= self.list.first or (self.mode and not mode) then
        self.list.first, self.mode = first, mode
        self:refresh(self.list.region, mode)
    end
    return true
end
function Window:onNextPage() return self:scrollTo(self.list:page(1)) end
function Window:onPrevPage() return self:scrollTo(self.list:page(-1)) end
function Window:onTypeTap(_, ges)
    if ges.pos.y < self.region.y then
        return self:onClose()
    elseif self.list:onGrip(ges.pos) then
        return self:scrollTo(self.list:firstAt(ges.pos))
    end
    local _row, act = self.list:at(ges.pos, "tapped")
    if act then
        act()
    end
    return true
end
function Window:onTypeHold(_, ges)
    local _row, act = self.list:at(ges.pos, "held")
    if act then
        act()
    end
    return true
end
function Window:onTypePan(_, ges)
    local moved = ges.relative or { x = 0, y = 0 }
    if not self.drag then
        local from = { x = ges.pos.x - moved.x, y = ges.pos.y - moved.y }
        self.drag = { first = self.list.first, grip = self.list:onGrip(from) }
    end
    if self.drag.grip then
        return self:scrollTo(self.list:firstAt(ges.pos), "fast")
    end
    return self:scrollTo(self.list:dragged(self.drag.first, moved.y), "fast")
end
function Window:onTypePanRelease()
    self.drag = nil
    if self.mode then
        self:scrollTo(self.list.first)
    end
    return true
end
function Window:onTypeSwipe(_, ges)
    local drag = self.drag
    self.drag = nil
    if ges.pos.y < self.region.y then
        return self:onClose()
    elseif drag and drag.grip then
        return self:scrollTo(self.list:firstAt(ges.end_pos or ges.pos))
    end
    if drag then
        self.list.first = drag.first
    end
    if ges.direction == "north" then
        return self:scrollTo(self.list:page(1))
    elseif ges.direction == "south" then
        return self:scrollTo(self.list:page(-1))
    elseif ges.direction == "east" and #self.stack > 1 then
        return self:back()
    end
    return self:onTypePanRelease()
end

-- ---- opening it -----------------------------------------------------------------

Type.setup = Controls.setup

function Type.show(ui, page)
    if not ui.rolling or not K.on("type") then
        ui:handleEvent(Event:new("ShowConfigMenu"))
        return
    end
    local ok, window = K.try("type", function() return Window:new({ ui = ui, page = page }) end)
    if not ok then
        ui:handleEvent(Event:new("ShowConfigMenu"))
        return
    end
    ui.comfort_type_window = window
    UIManager:show(window)
end
-- KOReader has laid the book out again, and is about to redraw the screen. Only now is it right to ask how long the lines
-- are: asking earlier would make the engine lay the book out on the spot.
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
