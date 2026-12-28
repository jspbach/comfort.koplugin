-- Going back from the Typographer edition to Comfort. If it left anything behind, one screen says what, asks what to put
-- back, and cleans up: this book, every other book it changed, the settings for new books, looks, and files.
-- With nothing to clean, it says nothing. Its screen also asks the questions before Comfort is uninstalled.
local Kit = require("comfort_kit")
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
local scale = Kit.scale

---The answers to the questions on the screen: true = put it back as it was, false or nil = keep it as it is. Uninstalling asks more
---questions on the same screen; its answers are described in comfort_uninstall.lua.
---@class LeaveChoices
---@field book? boolean      the type of the open book
---@field books? boolean     the type of all other books
---@field defaults? boolean  the settings for new books
---@field looks? boolean     the looks, which are KOReader profiles

---What the Typographer edition left behind.
---@class Leftovers
---@field book? table      the open book's ledger (comfort_ledger.lua); nil if its type wasn't changed
---@field defaults? table  the ledger of the settings for new books
---@field books number     how many other books it changed
---@field looks string[]   names of the profiles it made or changed
---@field any boolean      whether there is anything at all

---One question.
---@class LeaveRow
---@field key string       the field of the answers that it sets
---@field title string
---@field text string      a line or two of explanation
---@field labels? string[] the button's text for true and for false, if they aren't "Put back" and "Keep"

---@class Leave
local Leave = {}
local SIDE = 28 -- the margin at the left and right of the screen, in design units

-- ---- what is left behind -------------------------------------------------------

-- What the settings that aren't KOReader's own page options are called on the screen.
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

---The settings in a ledger as a line of text, each once, and at most four parts: "Font, Font size, Language, 2 more".
---@param ui ReaderUI
---@param ledger table
---@return string
local function names(ui, ledger)
    local titles = {}
    -- KOReader's names for its page options
    for _i, tab in ipairs(CreOptions) do
        for _j, option in ipairs(tab.options) do
            titles["copt_" .. option.name] = option.name_text
        end
    end
    titles.copt_font_size = _("Font size")
    local found, seen = {}, {}
    for key in pairs(ledger or {}) do
        local tweak = key:match("^tweak:(.*)$") -- "tweak:a_blue" gives "a_blue"
        -- a tweak by its own title, or, if this edition doesn't know it, as fine points; an unknown setting is one of hyphenation's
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

---Looks for what the Typographer edition left behind. Changes nothing.
---@param ui ReaderUI
---@return Leftovers
function Leave.unfinished(ui)
    local settings = ui.doc_settings
    local found = {
        book = settings:readSetting("comfort_ledger"),
        defaults = Kit.get("type_ledger"),
        books = 0,
        looks = {},
    }
    for file in pairs(Kit.get("type_books", {})) do
        if file ~= ui.document.file then
            found.books = found.books + 1
        end
    end
    for name in pairs(Kit.get("type_profiles", {})) do
        found.looks[#found.looks + 1] = name
    end
    table.sort(found.looks)
    found.any = found.book ~= nil or found.defaults ~= nil or found.books > 0 or #found.looks > 0
    return found
end

-- ---- cleaning ---------------------------------------------------------------------

-- Comfort's settings that only the Typographer edition uses.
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

---Deletes the files that only the Typographer edition has, if this one was unpacked over it.
local function sweep()
    for _i, name in ipairs(Kit.edition.strays) do
        local path = Kit.dir .. "/" .. name
        if require("libs/libkoreader-lfs").attributes(path, "mode") == "directory" then
            require("ffi/util").purgeDir(path)
        else
            os.remove(path)
        end
    end
end

---Puts the looks back: deletes the profiles that the Typographer edition made, and gives those it changed their old contents.
---@param ui ReaderUI
---@param put_back? boolean  if not true, nothing happens
function Leave.cleanLooks(ui, put_back)
    local data = put_back and ui.profiles and ui.profiles.data
    -- `was` is a profile as it was before, or false if there was none
    for name, was in pairs(data and Kit.get("type_profiles", {}) or {}) do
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

-- ============================================================================
-- CORE: What going back does, for each answer
--
-- "Put back" gives a setting its old value, but only if it still is what Comfort made of it (Ledger.restore). "Keep" only removes what
-- would be dead without the Typographer edition. Something new that edition writes needs its cleaning here, and its name in OURS above.
-- ============================================================================

---Cleans up after the Typographer edition, and opens the book again. The open book itself is cleaned while it is closed: only then does
---nothing in memory write over it.
---@param ui ReaderUI  closed by this call: don't use it afterwards
---@param choices LeaveChoices
function Leave.clean(ui, choices)
    local DocSettings = require("docsettings")
    -- new books
    if choices.defaults then
        Ledger.restore(G_reader_settings, Kit.get("type_ledger"))
    else
        Ledger.dropOurTweaks(G_reader_settings)
    end
    ui.styletweak.global_tweaks = G_reader_settings:readSetting("style_tweaks") or ui.styletweak.global_tweaks
    Leave.cleanLooks(ui, choices.looks)
    -- other books
    local missed
    for file in pairs(Kit.get("type_books", {})) do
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
    -- Comfort's own settings and files
    for _i, key in ipairs(OURS) do
        Kit.set(key, nil)
    end
    Kit.set("leave_books", missed and (choices.books and "back" or "keep") or nil)
    Kit.set("edition", Kit.edition.id)
    sweep()
    -- this book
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

--
--   Uninstall Comfort                 title
--   First a copy of what is …         intro
--   ─────────────────────────────
--   This book           (Put back)    a row for each question; tapping its button changes the answer
--   Font, Line spacing
--   ─────────────────────────────
--   New books               (Keep)
--   Font size
--   ─────────────────────────────
--   Your place, highlights in …       note
--   ( Next )  Back                    if there are more rows; on the last page: the action, and a way out

---@class LeaveScreen
---@field ui ReaderUI
---@field title string
---@field intro string            what this is about
---@field rows LeaveRow[]         the questions; they are spread over several pages if need be
---@field choices LeaveChoices    the answers so far, by the rows' keys; they change with every tap
---@field note string             what doesn't change
---@field go string               the main button's text
---@field no string               the other button's text
---@field done fun(ui: ReaderUI, choices: LeaveChoices)  called after the main button closed the screen
---@field later? fun()            called when the screen is closed without it
---@field found? Leftovers        for the tests
local Screenful = InputContainer:extend({ name = "comfort_leave", covers_fullscreen = true })

---Fills the screen, with its first page.
function Screenful:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.first = 1 -- the first row on this page
    self.pages = {} -- the first rows of the pages before it, for "Back"
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
    self:build()
end

---A text of several lines.
---@param size number   of the letters
---@param width number  in pixels
local function paragraph(text, size, width, color)
    return TextBoxWidget:new({
        text = text,
        face = Kit.ui(size),
        width = width,
        line_height = 0.3,
        fgcolor = color or Kit.BLACK,
    })
end

---One question: its title and explanation at the left, the button with the answer at the right.
---@param screen LeaveScreen
---@param row LeaveRow
---@param width number  in pixels
---@return Widget line
---@return number height  in design units
local function buildRow(screen, row, width)
    local put_back = screen.choices[row.key]
    local yes_text = row.labels and row.labels[1] or _("Put back")
    local no_text = row.labels and row.labels[2] or _("Keep")
    local button = Kit.textButton(put_back and yes_text or no_text, function()
        screen.choices[row.key] = not put_back
        screen:build()
        UIManager:setDirty(screen, "ui")
    end, { filled = put_back, hint = _("Put back or keep") })
    local words_width = width - scale(130) -- the rest is for the button
    local words = VerticalGroup:new({
        align = "left",
        Kit.text(row.title, 17, { bold = true, max_width = words_width }),
        Kit.vgap(2),
        paragraph(row.text, 14, words_width, Kit.GREY),
    })
    -- as high as its words, back in design units, with 11 above and below; at least 64
    local words_height = math.ceil(words:getSize().h / scale(1))
    local height = math.max(64, words_height + 22)
    return Kit.line(width, height, words, button), height
end

---Builds the page that starts with row `self.first`: as many rows as fit, at least one.
function Screenful:build()
    if self[1] then
        self[1]:free()
    end
    local width = self.dimen.w - 2 * scale(SIDE)
    local parts = VerticalGroup:new({ align = "left", Kit.vgap(28) })
    ---Puts something at the left margin, below what is there, and `gap` design units of space under it.
    local function add(widget, gap)
        table.insert(parts, HorizontalGroup:new({ Kit.gap(SIDE), widget }))
        table.insert(parts, Kit.vgap(gap or 0))
    end
    ---Shows the page that starts with another row.
    local function turnTo(first)
        self.first = first
        self:build()
        UIManager:setDirty(self, "ui")
    end

    add(Kit.text(self.title, 26, { face = Kit.book(self.ui, 26), bold = true, max_width = width }), 10)
    add(paragraph(self.intro, 16, width), 18)

    -- the rows, until the height between the intro and the note is used up
    local note = paragraph(self.note, 14, width)
    local below_rows = note:getSize().h + scale(110) -- the note; and the last rule, the gaps, the buttons and the lower margin
    local room_left = self.dimen.h - parts:getSize().h - below_rows
    parts:resetLayout() -- it remembers what it measured, and more is coming
    local last = self.first - 1 -- the last row on this page
    for i = self.first, #self.rows do
        local line, height = buildRow(self, self.rows[i], width)
        room_left = room_left - scale(height + 1) -- 1 for the rule above it
        if room_left < 0 and i > self.first then
            break -- the rest goes on the next page
        end
        last = i
        add(Kit.hline(width))
        add(line)
    end
    add(Kit.hline(width), 14)
    add(note, 22)

    -- the two buttons
    local main_button, other_button
    if last < #self.rows then
        main_button = Kit.textButton(_("Next"), function()
            table.insert(self.pages, self.first)
            turnTo(last + 1)
        end, { filled = true, size = 17, pad = 22, vpad = 10, hint = _("Next") })
    else
        main_button = Kit.textButton(self.go, function()
            UIManager:close(self)
            Kit.try("leave", self.done, self.ui, self.choices)
        end, { filled = true, size = 17, pad = 22, vpad = 10 })
    end
    local quiet = { plain = true, bold = false, size = 16 }
    if self.first > 1 then
        other_button = Kit.textButton(_("Back"), function() turnTo(table.remove(self.pages)) end, quiet)
    else
        other_button = Kit.textButton(self.no, function() self:onClose() end, quiet)
    end
    add(HorizontalGroup:new({ align = "center", main_button, Kit.gap(12), other_button }))

    -- white space down to the lower edge, in design units
    local space_below = math.max(0, (self.dimen.h - parts:getSize().h) / scale(1))
    self[1] = Kit.fullPage(self.dimen, { parts, Kit.vgap(space_below) })
end

---Draws the screen when it opens.
function Screenful:onShow() UIManager:setDirty(self, "ui") end
---Draws what is under it when it closes.
function Screenful:onCloseWidget() UIManager:setDirty(nil, "ui") end
---Closes it without doing anything, by its second button or the Back key.
---@return true  the key is dealt with
function Screenful:onClose()
    if self.later then
        self.later()
    end
    UIManager:close(self)
    return true
end
Kit.safePaint(Screenful, "leave")

---The questions about what the Typographer edition left behind; one for each thing there is.
---@param ui ReaderUI
---@param found Leftovers
---@return LeaveRow[] rows  empty if there is nothing
function Leave.rows(ui, found)
    local rows = {}
    ---Adds a question.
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

---Shows the screen with the questions. Also used by the uninstaller.
---@param ui ReaderUI
---@param opt LeaveScreen  all its fields but `ui`; the table itself becomes the screen
function Leave.ask(ui, opt)
    opt.ui = ui
    UIManager:show(Screenful:new(opt))
end

---Asks what to do with what the Typographer edition left behind, and does it. Also has its own line in Comfort's menu.
---@param ui ReaderUI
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
        -- don't ask again by ourselves: the Comfort menu has a line for it
        later = function() Kit.set("leave_later", true) end,
    })
end

-- ---- when ------------------------------------------------------------------------------

---Cleans a book that wasn't there when the others were cleaned. Call it before KOReader reads the book's settings: then the book simply
---opens clean. Does nothing if no book was missed.
---@param settings table  the book's settings; changed in place
function Leave.beforeReading(settings)
    local how = Kit.get("leave_books") -- "back", "keep", or nil if no book was missed
    if how then
        Ledger.leaveBook(settings, how == "back")
    end
end

---Whether there is something to clean up after the Typographer edition.
---@param ui ReaderUI
---@return boolean
function Leave.pending(ui) return Kit.get("edition") == "typographer" and Leave.unfinished(ui).any end

-- ============================================================================
-- CORE: When the question comes up
--
-- Once, when a book is opened and the last edition that ran was the Typographer. If it changed nothing, there is no question. After
-- "Later" it doesn't come up again by itself. To ask at another moment, or not at all, change this.
-- ============================================================================

---Asks about what the Typographer edition left behind, if there is reason to. Call it when a book is ready.
---@param ui ReaderUI
---@return nil
function Leave.ready(ui)
    if Kit.get("edition") ~= "typographer" then
        return
    elseif not Leave.unfinished(ui).any then -- nothing was changed: tidy up without a word
        for _i, key in ipairs(OURS) do
            Kit.set(key, nil)
        end
        Kit.set("edition", Kit.edition.id)
        return sweep()
    elseif not Kit.get("leave_later") then
        UIManager:nextTick(function() Kit.try("leave", Leave.show, ui) end)
    end
end

return Leave
