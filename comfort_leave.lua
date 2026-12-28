-- Going back from the Typographer edition to Comfort. If it left anything behind, one screen says what, asks what to put
-- back, and cleans up: this book, every other book it changed, the settings for new books, looks, and files.
-- With nothing to clean, it says nothing. Its screen also asks the questions before Comfort is uninstalled.
local K = require("comfort_kit")
local Ledger = require("comfort_ledger")
local CreOptions = require("ui/data/creoptions")
local Device = require("device")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Screen = Device.screen
local T = require("ffi/util").template
local _ = require("gettext")
local S = K.S

local Leave = {}
local SIDE = 28

-- ---- what is left behind -------------------------------------------------------

local function count(list)
    local n = 0
    for _key in pairs(list or {}) do
        n = n + 1
    end
    return n
end
local OTHER = {
    font_face = _("Font"),
    cre_font = _("Font"),
    css = _("Render style"),
    text_lang = _("Language"),
    text_lang_embedded_langs = _("Language"),
    hyphenation = _("Hyphenation"),
    floating_punctuation = _("Hanging punctuation"),
    footnote_link_in_popup = _("Footnotes"),
}
-- The settings in a ledger, by KOReader's names for them, each once.
local function names(ui, ledger)
    local titles = {}
    for _i, tab in ipairs(CreOptions) do
        for _j, option in ipairs(tab.options) do
            titles["copt_" .. option.name] = option.name_text
        end
    end
    titles.copt_font_size = _("Font size")
    local found, seen = {}, {}
    for key in pairs(ledger or {}) do
        local tweak = key:match("^tweak:(.*)$")
        local title = tweak and ui.styletweak and (ui.styletweak.tweaks_by_id[tweak] or {}).title
            or titles[key]
            or OTHER[key]
            or tweak and _("Fine points of type")
            or _("Hyphenation")
        if not seen[title] then
            seen[title], found[#found + 1] = true, title
        end
    end
    table.sort(found)
    if #found > 4 then
        found = { found[1], found[2], found[3], T(_("%1 more"), #found - 3) }
    end
    return table.concat(found, ", ")
end

function Leave.unfinished(ui)
    local settings = ui.doc_settings
    local found = {
        book = settings:readSetting("comfort_ledger"),
        defaults = K.get("type_ledger"),
        books = 0,
        looks = {},
    }
    for file in pairs(K.get("type_books", {})) do
        if file ~= ui.document.file then
            found.books = found.books + 1
        end
    end
    for name in pairs(K.get("type_profiles", {})) do
        found.looks[#found.looks + 1] = name
    end
    table.sort(found.looks)
    found.any = found.book ~= nil or found.defaults ~= nil or found.books > 0 or #found.looks > 0
    return found
end

-- ---- cleaning ---------------------------------------------------------------------

local OURS = {
    "type_ledger",
    "type_books",
    "type_profiles",
    "type_shown",
    "type_tab",
    "type_wait",
    "looks",
    "leave_later",
    "font_cards",
}

-- Files of the other edition, if this one was unpacked over it.
local function sweep()
    for _i, name in ipairs(K.edition.strays) do
        local path = K.dir .. "/" .. name
        if require("libs/libkoreader-lfs").attributes(path, "mode") == "directory" then
            require("ffi/util").purgeDir(path)
        else
            os.remove(path)
        end
    end
end

function Leave.cleanLooks(ui, put_back)
    local data = put_back and ui.profiles and ui.profiles.data
    for name, was in pairs(data and K.get("type_profiles", {}) or {}) do
        local settings = data[name] and data[name].settings
        if was then
            data[name] = was
        elseif data[name] then
            data[name] = nil
            ui.profiles:updateAutoExec(name)
            if settings and settings.registered then
                require("dispatcher"):removeAction("profile_exec_" .. name)
            end
        end
        ui.profiles.updated = true
    end
    if data then
        ui.profiles:onFlushSettings()
    end
end

-- choices = { book, books, defaults, looks }: true = put back, false = keep. The open book is cleaned when KOReader opens
-- it again, which we ask for: only then does nothing in memory write over it.
function Leave.clean(ui, choices)
    local DocSettings = require("docsettings")
    if choices.defaults then
        Ledger.restore(G_reader_settings, K.get("type_ledger"))
    else
        Ledger.dropOurTweaks(G_reader_settings)
    end
    ui.styletweak.global_tweaks = G_reader_settings:readSetting("style_tweaks") or ui.styletweak.global_tweaks
    Leave.cleanLooks(ui, choices.looks)
    local missed
    for file in pairs(K.get("type_books", {})) do
        if file ~= ui.document.file then
            if DocSettings:hasSidecarFile(file) then
                local settings = DocSettings:open(file)
                if Ledger.leaveBook(settings, choices.books) then
                    settings:flush()
                end
            else
                missed = true -- moved or on a card that isn't in: cleaned the same way whenever it is opened
            end
        end
    end
    for _i, key in ipairs(OURS) do
        K.set(key, nil)
    end
    K.set("leave_books", missed and (choices.books and "back" or "keep") or nil)
    K.set("edition", K.edition.id)
    sweep()
    local file = ui.document.file
    ui:reloadDocument(function()
        local settings = DocSettings:open(file)
        if Ledger.leaveBook(settings, choices.book) then
            settings:flush()
        end
    end)
    UIManager:show(require("ui/widget/notification"):new({ text = _("Clean. Everything is as you chose.") }))
end

-- ---- the screen ---------------------------------------------------------------------

local Screenful = InputContainer:extend({ name = "comfort_leave", covers_fullscreen = true })

function Screenful:init()
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new({ x = 0, y = 0, w = W, h = H })
    self.first, self.pages = 1, {} -- first row shown, and those of the pages before
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    self:build()
end

local function paragraph(text, size, width, color)
    return TextBoxWidget:new({
        text = text,
        face = K.ui(size),
        width = width,
        line_height = 0.3,
        fgcolor = color or K.BLACK,
    })
end

function Screenful:build()
    if self[1] then
        self[1]:free()
    end
    local W, H = self.dimen.w, self.dimen.h
    local width = W - 2 * S(SIDE)
    local parts = VerticalGroup:new({ align = "left", K.vgap(28) })
    local function add(widget, gap)
        table.insert(parts, HorizontalGroup:new({ K.gap(SIDE), widget }))
        table.insert(parts, K.vgap(gap or 0))
    end
    add(K.text(self.title, 26, { face = K.book(self.ui, 26), bold = true, max_width = width }), 10)
    add(paragraph(self.intro, 16, width), 18)
    local note = paragraph(self.note, 14, width)
    local room_left = H - parts:getSize().h - note:getSize().h - S(110) -- what the lines below the rows need
    parts:resetLayout() -- it remembers what it measured, and more is coming
    local last = self.first - 1
    for i = self.first, #self.rows do
        local row = self.rows[i]
        local key = row.key
        local back = self.choices[key]
        local button = K.textButton(
            back and (row.labels and row.labels[1] or _("Put back")) or (row.labels and row.labels[2] or _("Keep")),
            function()
                self.choices[key] = not back
                self:build()
                UIManager:setDirty(self, "ui")
            end,
            { filled = back, hint = _("Put back or keep") }
        )
        local room = width - S(130)
        local words = VerticalGroup:new({
            align = "left",
            K.text(row.title, 17, { bold = true, max_width = room }),
            K.vgap(2),
            paragraph(row.text, 14, room, K.GREY),
        })
        local height = math.max(64, math.ceil(words:getSize().h / S(1)) + 22)
        room_left = room_left - S(height + 1)
        if room_left < 0 and i > self.first then
            break -- the rest goes on the next page
        end
        last = i
        add(K.hline(width))
        add(K.line(width, height, words, button))
    end
    local function turn(first)
        self.first = first
        self:build()
        UIManager:setDirty(self, "ui")
    end
    add(K.hline(width), 14)
    add(note, 22)
    add(HorizontalGroup:new({
        align = "center",
        last < #self.rows
                and K.textButton(_("Next"), function()
                    table.insert(self.pages, self.first)
                    turn(last + 1)
                end, { filled = true, size = 17, pad = 22, vpad = 10, hint = _("Next") })
            or K.textButton(self.go, function()
                UIManager:close(self)
                K.try("leave", self.done, self.ui, self.choices)
            end, { filled = true, size = 17, pad = 22, vpad = 10 }),
        K.gap(12),
        self.first > 1 and K.textButton(_("Back"), function() turn(table.remove(self.pages)) end, {
            plain = true,
            bold = false,
            size = 16,
        }) or K.textButton(self.no, function() self:onClose() end, { plain = true, bold = false, size = 16 }),
    }))
    self[1] = K.fullPage(self.dimen, { parts, K.vgap(math.max(0, (H - parts:getSize().h) / S(1))) })
end
function Screenful:onShow() UIManager:setDirty(self, "ui") end
function Screenful:onCloseWidget() UIManager:setDirty(nil, "ui") end
function Screenful:onClose()
    if self.later then
        self.later()
    end
    UIManager:close(self)
    return true
end
K.safePaint(Screenful, "leave")

-- What there is to decide, a row for each: { key, title, text, labels = { yes, no }, if they aren't "Put back" and "Keep" }.
function Leave.rows(ui, found)
    local rows = {}
    local function row(key, title, text) rows[#rows + 1] = { key = key, title = title, text = text } end
    if found.book then
        row("book", _("This book"), names(ui, found.book))
    end
    if found.books > 0 then
        row(
            "books",
            found.books == 1 and _("1 other book") or T(_("%1 other books"), found.books),
            _("Anything you changed yourself since then stays.")
        )
    end
    if found.defaults then
        row("defaults", _("New books"), names(ui, found.defaults))
    end
    if #found.looks > 0 then
        row(
            "looks",
            _("Looks"),
            T(
                _(
                    "%1. They're KOReader profiles, and work without Comfort. “Put back” deletes the ones you made in the Typographer edition."
                ),
                table.concat(found.looks, ", ")
            )
        )
    end
    return rows
end
-- opt = { title, intro, rows, choices, note, go, no, done = f(ui, choices), later = f }
function Leave.ask(ui, opt)
    opt.ui = ui
    UIManager:show(Screenful:new(opt))
end
function Leave.show(ui)
    local found = Leave.unfinished(ui)
    Leave.ask(ui, {
        title = _("Back to Comfort"),
        intro = _(
            "The Typographer edition changed how your books look. Here is what it left. Put each back as it was, or keep it."
        ),
        found = found,
        rows = Leave.rows(ui, found),
        choices = { book = true, books = true, defaults = true, looks = false },
        note = _("Your place, highlights, notes and bookmarks don't change. This book opens again when you're done."),
        go = _("Clean up"),
        no = _("Later"),
        done = Leave.clean,
        later = function() K.set("leave_later", true) end, -- don't ask again by ourselves: the Comfort menu has a line for it
    })
end

-- ---- when ------------------------------------------------------------------------------

-- Before a book's settings are read, so that a book that was missed is simply opened clean.
function Leave.beforeReading(settings)
    local how = K.get("leave_books")
    if how then
        Ledger.leaveBook(settings, how == "back")
    end
end
function Leave.pending(ui) return K.get("edition") == "typographer" and Leave.unfinished(ui).any end
function Leave.ready(ui)
    if K.get("edition") ~= "typographer" then
        return
    elseif not Leave.unfinished(ui).any then -- nothing was changed: tidy up without a word
        for _i, key in ipairs(OURS) do
            K.set(key, nil)
        end
        K.set("edition", K.edition.id)
        return sweep()
    elseif not K.get("leave_later") then
        UIManager:nextTick(function() K.try("leave", Leave.show, ui) end)
    end
end

return Leave
