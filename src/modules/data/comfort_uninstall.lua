-- Uninstall: make a copy of what is the reader's (comfort_export.lua), undo what Comfort did to KOReader and to every book, take its
-- traces out, delete the plugin, and say what was done.
-- It works from what is on disk, not from what Comfort believes it wrote: every book's settings file is read and searched.
--
-- What Comfort leaves outside its own folder:
--   settings.reader.lua     comfort = { … }, footnote pop-ups, defaults for new books, highlight colours (newer KOReaders)
--   a book's metadata file  comfort_ledger, comfort_look, comfort_pin, comfort_… tweaks, comfort_color on bookmarks
--   gestures, keys, profiles   the actions comfort_return, comfort_scrub, comfort_type
--   settings/profiles.lua   looks
-- and KOReader's safety copies (.old) of all of these. A new kind of trace belongs in this list, and in the function below that cleans
-- its place: cleanMemory, cleanBooks, cleanSettings, cleanSafetyCopies or deleteFiles.
local Kit = require("src/shared/comfort_kit")
local Books = require("src/utils/comfort_books")
local Export = require("src/modules/data/comfort_export")
local Leave = require("src/modules/data/comfort_leave")
local Ledger = require("src/modules/data/comfort_ledger")
local Palette = require("src/modules/marks/comfort_palette")
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local N_ = require("gettext").ngettext
local T = ffiUtil.template
local _ = require("gettext")

---The answers to the questions: true = put it back as it was, false or nil = keep it as it is.
---@class UninstallChoices: LeaveChoices
---@field copy? boolean       make an export first
---@field footnotes? boolean  turn footnotes in a pop-up off again
---@field colors? boolean     KOReader's own names and shades for highlight colours
---@field marks? boolean      coloured bookmarks just lose their colour; if not true, its name becomes the bookmark's note
---@field lessons? boolean    delete the lessons the reader wrote

---What Comfort changed. The questions are about these.
---@class Traces: Leftovers
---@field footnotes boolean  Comfort turned footnotes in a pop-up on
---@field colors boolean     a highlight colour has another name or shade
---@field lessons? string    the folder with the reader's own lessons
---@field marks? boolean     a bookmark has a colour of ours; only Uninstall.show fills it in, as every book must be read for it

---What the reader is told at the end, a line for each thing.
---@class UninstallReport
---@field did string[]   what was done
---@field left string[]  what is still there, and why

---@class Uninstall
---@field report? UninstallReport  of the last run, for the tests
local Uninstall = {}
-- Comfort's actions, which the reader may have given to gestures, keys and profiles.
local ACTIONS = { comfort_return = true, comfort_scrub = true, comfort_type = true }

---Takes our actions out of any table, whatever its shape: { comfort_scrub = true, order = { "comfort_scrub" } }. Changes it in place.
local function removeActions(data)
    for i = #data, 1, -1 do
        if ACTIONS[data[i]] then
            table.remove(data, i)
        end
    end
    for key, value in pairs(data) do
        if ACTIONS[key] then
            data[key] = nil
        elseif type(value) == "table" then
            removeActions(value)
        end
    end
end

-- ---- what there is to put back ---------------------------------------------------

---What some of KOReader's settings were before Comfort's first start.
---@return { footnotes?: boolean, colors?: table }?  nil if that was in a version that didn't write it down
local function settingsBefore() return Kit.get("before") end

---Looks for what Comfort changed, all but coloured bookmarks. Changes nothing.
---@param ui ReaderUI
---@return Traces
function Uninstall.traces(ui)
    local found = Leave.unfinished(ui)
    local was = settingsBefore()
    found.footnotes = G_reader_settings:isTrue("footnote_link_in_popup") and not (was and was.footnotes == true)
    local colors = G_reader_settings:readSetting("highlight_custom_colors")
    found.colors = colors ~= nil and next(colors) ~= nil and not util.tableEquals(colors, was and was.colors or {})
    for _i, color in ipairs(Palette.list) do
        found.colors = found.colors or color.name ~= nil or color.code ~= nil
    end
    local lessons = DataStorage:getDataDir() .. "/comfort-lessons"
    found.lessons = lfs.attributes(lessons, "mode") == "directory" and lessons or nil
    return found
end

---Every bookmark and highlight that a book's settings hold. KOReader sets some aside when a book is opened with its other engine.
---@param data table  the book's settings
---@return Annotation[]
local function allAnnotations(data)
    local all = {}
    for _i, list in ipairs({ "annotations", "annotations_rolling", "annotations_paging" }) do
        for _j, annotation in ipairs(data[list] or {}) do
            all[#all + 1] = annotation
        end
    end
    return all
end

---Whether there is a bookmark in one of our colours, in any book. The open book is asked in memory: its file may be behind.
---Safety copies don't count: a colour that is only there is one the reader has removed.
local function hasColoredBookmarks(ui)
    local function colored(annotations)
        for _i, annotation in ipairs(annotations or {}) do
            if annotation.comfort_color then
                return true
            end
        end
        return false
    end
    if colored(ui.annotation.annotations) then
        return true
    end
    for _i, path in ipairs((Books.files(Books.known(ui)))) do
        -- searching the text first saves loading every book's settings
        if path:sub(-4) ~= ".old" and Books.text(path):find("comfort_color", 1, true) then
            local data = Books.data(path)
            if data and data.doc_path ~= ui.document.file and colored(allAnnotations(data)) then
                return true
            end
        end
    end
    return false
end

-- ---- doing it --------------------------------------------------------------------

---Cleans what lives in KOReader's memory: looks, and our actions in gestures, keys and profiles. For while the book is still open.
---@param ui ReaderUI
---@param found Traces
---@param choices UninstallChoices
---@param report UninstallReport
local function cleanMemory(ui, found, choices, report)
    local did = report.did
    if #found.looks > 0 then
        Leave.cleanLooks(ui, choices.looks)
        did[#did + 1] = T(
            choices.looks and _("Looks deleted, or put back as they were: %1.")
                or _("Looks kept, as KOReader profiles: %1."),
            table.concat(found.looks, ", ")
        )
    end
    -- KOReader's own event for a renamed action: without a new name, everything that uses it lets go of it
    for name in pairs(ACTIONS) do
        UIManager:broadcastEvent(Event:new("DispatcherActionNameChanged", { old_name = name }))
        Dispatcher:removeAction(name)
    end
    UIManager:broadcastEvent(Event:new("FlushSettings"))
    did[#did + 1] = _("Comfort's actions taken out of your gestures, keys and profiles.")
end

---Cleans KOReader's settings, and removes our own. For while no book is open, and after cleanBooks, which still needs our names for
---colours.
---@param found Traces
---@param choices UninstallChoices
---@param report UninstallReport
---@param knows_colors boolean  whether this KOReader has a setting for names and shades of colours
local function cleanSettings(found, choices, report, knows_colors)
    local did, settings, was = report.did, G_reader_settings, settingsBefore() or {}
    -- what new books start with
    if found.defaults then
        if choices.defaults then
            Ledger.restore(settings, found.defaults)
        else
            Ledger.dropOurTweaks(settings)
        end
        did[#did + 1] = choices.defaults and _("Settings for new books: back as they were.")
            or _("Settings for new books: kept.")
    end
    if found.footnotes and choices.footnotes then
        settings:saveSetting("footnote_link_in_popup", was.footnotes)
        did[#did + 1] = _("Footnotes in a pop-up: off again.")
    end
    -- Names and shades of colours. To keep them, write them in KOReader's own words, which newer versions read.
    if found.colors and choices.colors then
        settings:saveSetting("highlight_custom_colors", was.colors)
    elseif found.colors then
        local colors = settings:readSetting("highlight_custom_colors") or {}
        for _i, color in ipairs(Palette.list) do
            if (color.name or color.code) and not colors[color.slot] then
                colors[color.slot] = { name = color.name, code = color.code }
            end
        end
        settings:saveSetting("highlight_custom_colors", colors)
    end
    Palette.forget()
    if found.colors then
        did[#did + 1] = choices.colors
                and _("Names and shades of highlight colours: KOReader's again. Your highlights are untouched.")
            or knows_colors and _("Names and shades of highlight colours: kept, in KOReader's own settings.")
            or _(
                "Names and shades of highlight colours: kept in KOReader's own settings. This KOReader can't show them, newer ones can. Until then your highlights have KOReader's own shades."
            )
    end
    -- a reader may have switched the plugin off before; and last, our own settings
    local disabled = settings:readSetting("plugins_disabled")
    if disabled then
        disabled.comfort = nil
    end
    settings:delSetting("comfort")
end

---Takes the colours off all bookmarks of a book.
---@param ui ReaderUI
---@param data table               the book's settings; changed in place
---@param name_as_note boolean     write the colour's name as the bookmark's note, if it has none
---@return number count            how many had a colour
local function clearBookmarkColors(ui, data, name_as_note)
    local count = 0
    for _i, annotation in ipairs(allAnnotations(data)) do
        if annotation.comfort_color then
            if name_as_note and not annotation.note then
                annotation.note = Palette.name(ui.highlight, annotation.comfort_color)
            end
            annotation.comfort_color, count = nil, count + 1
        end
    end
    return count
end

-- ============================================================================
-- CORE: What is taken out of a book's settings
--
-- Every settings file of every book is searched for our words, and only a file that has them is rewritten. If Comfort starts to write
-- something new into a book, it must be taken out here, or it stays there forever.
-- ============================================================================

---Cleans the settings of all books, and their safety copies. For while no book is open.
---@param ui ReaderUI        the reader that was just closed
---@param file string        the file of the book that was open: it has its own answer
---@param known string[]     books to look for wherever they are (Books.known)
---@param noted table<string, true>  books that we know carry a note of ours; those that can't be found are reported
---@param choices UninstallChoices
---@param report UninstallReport
local function cleanBooks(ui, file, known, noted, choices, report)
    local files, too_many = Books.files(known)
    local cleaned, restored, marks, lost = 0, 0, 0, {} -- books, books, bookmarks; `lost` = files that aren't here
    local seen = {}
    for _i, path in ipairs(files) do
        local is_safety_copy = path:sub(-4) == ".old"
        if Books.text(path):find("comfort_", 1, true) then
            local settings = DocSettings.openSettingsFile(path)
            local is_open_book = settings.data.doc_path == file
            local ledger = settings:readSetting("comfort_ledger")
            seen[settings.data.doc_path or path] = true
            local put_back = choices[is_open_book and "book" or "books"]
            if not Ledger.leaveBook(settings, put_back) then -- no ledger, but there may be a tweak of ours
                Ledger.dropOurTweaks(settings)
            end
            settings:delSetting("comfort_pin")
            local colors = clearBookmarkColors(ui, settings.data, not choices.marks)
            -- a file without anything in it is one that couldn't be read: don't write over it
            if next(settings.data) == nil or not Books.rewrite(path, settings.data) then
                report.left[#report.left + 1] =
                    T(_("%1\nCouldn't be changed. It holds a line or two of Comfort's notes."), path)
            elseif not is_safety_copy then
                cleaned, marks = cleaned + 1, marks + colors
                restored = restored + (ledger and put_back and 1 or 0)
            end
        end
    end
    for path in pairs(noted) do
        if not seen[path] and not lfs.attributes(path) then
            lost[#lost + 1] = path
        end
    end
    local did = report.did
    did[#did + 1] =
        T(N_("Notes taken out of 1 book's settings.", "Notes taken out of %1 books' settings.", cleaned), cleaned)
    if restored > 0 then
        did[#did + 1] = T(N_("1 book looks as it did before.", "%1 books look as they did before.", restored), restored)
    end
    if marks > 0 then
        did[#did + 1] = choices.marks
                and T(
                    N_("1 coloured bookmark is an ordinary one.", "%1 coloured bookmarks are ordinary ones.", marks),
                    marks
                )
            or T(
                N_(
                    "1 coloured bookmark is an ordinary one, with the colour's name as its note.",
                    "%1 coloured bookmarks are ordinary ones, with the colour's name as their note.",
                    marks
                ),
                marks
            )
    end
    if #lost > 0 then
        report.left[#report.left + 1] = T(
            _(
                "These books weren't here, perhaps on a card that isn't in. They keep the type settings they have, and a line of notes that KOReader ignores:\n%1"
            ),
            table.concat(lost, "\n")
        )
    end
    if too_many then
        report.left[#report.left + 1] = _(
            "Your home folder has too many files to read them all. A book deep inside may keep a line of notes that KOReader ignores."
        )
    end
end

---Cleans KOReader's safety copies of its own settings. Then reports every file there that still speaks of us, such as a patch the reader
---wrote; those aren't ours to change. Call it last of all that writes settings.
---@param report UninstallReport
local function cleanSafetyCopies(report)
    local base = DataStorage:getDataDir()
    ---Goes through the files of one folder whose names match a pattern.
    local function check(dir, pattern)
        for name, path in Books.entries(dir) do
            local ours = name:find(pattern) and Books.text(path):find("comfort", 1, true)
            if ours and name:find("%.old") then -- "settings.reader.lua.old"
                local data = Books.data(path)
                if data then
                    data.comfort = nil
                    -- tweaks of ours go, all others stay
                    for id in pairs(type(data.style_tweaks) == "table" and data.style_tweaks or {}) do
                        -- "comfort_rare_ligatures"
                        data.style_tweaks[id] = not id:find("^comfort_") and data.style_tweaks[id] or nil
                    end
                    removeActions(data)
                    Books.rewrite(path, data)
                end
            end
            -- our name as a word of its own or as the start of one, after a quote or a slash: "comfort", 'comfort_kit' or
            -- "src/shared/comfort_kit", but not "comfortable"
            if ours and Books.text(path):find("[\"'/]comfort[\"'_]") then
                report.left[#report.left + 1] =
                    T(_("%1\nStill mentions Comfort. Comfort didn't write it, so it is yours to change."), path)
            end
        end
    end
    check(base, "^settings%.reader%.lua") -- "settings.reader.lua" and "settings.reader.lua.old"
    check(DataStorage:getSettingsDir(), "%.lua") -- "gestures.lua" and "gestures.lua.old"
    check(base .. "/patches", "%.lua$") -- "2-mine.lua", but not "2-mine.lua.disabled"
end

---Deletes the reader's own lessons, if they said so, and the plugin. Leaves the plugin's folder alone if it is somebody's working copy.
---@param found Traces
---@param choices UninstallChoices
---@param report UninstallReport
local function deleteFiles(found, choices, report)
    local did, left = report.did, report.left
    if found.lessons then
        if choices.lessons and ffiUtil.purgeDir(found.lessons) then
            did[#did + 1] = _("Your own lessons: deleted.")
        else
            left[#left + 1] = T(
                _("%1\nLessons you wrote yourself. Nothing reads them now: delete the folder if you don't want them."),
                found.lessons
            )
        end
    end
    local dir = ffiUtil.realpath(Kit.dir) or Kit.dir
    -- the path ends in "comfort.koplugin", or in something like "comfort-1.0.koplugin"
    local usual_name = Kit.dir:find("comfort[^/]*%.koplugin$")
    if lfs.symlinkattributes(Kit.dir, "mode") == "link" then
        os.remove(Kit.dir) -- the link, not what it leads to
        left[#left + 1] = T(_("%1\nWas linked into KOReader. The link is gone, the folder is yours."), dir)
    elseif lfs.attributes(Kit.dir .. "/.git") or not usual_name then
        left[#left + 1] = T(
            _("%1\nThe plugin itself. It looks like a working copy, so it wasn't deleted. Delete the folder to finish."),
            dir
        )
    else
        ffiUtil.purgeDir(Kit.dir)
        if lfs.attributes(Kit.dir) then
            left[#left + 1] = T(_("%1\nThe plugin itself couldn't be deleted. Delete the folder to finish."), dir)
        else
            did[#did + 1] = _("The plugin's folder: deleted.")
        end
    end
end

---The report as one text: what was done, then what is left.
---@param report UninstallReport
---@return string
local function reportText(report)
    local lines = {}
    for _i, line in ipairs(report.did) do
        lines[#lines + 1] = "✓ " .. line
    end
    lines[#lines + 1] = ""
    if #report.left == 0 then
        lines[#lines + 1] = _("Nothing of Comfort is left. After a restart, KOReader is all KOReader.")
    else
        lines[#lines + 1] = _("Left for you:")
        for _i, line in ipairs(report.left) do
            lines[#lines + 1] = ""
            lines[#lines + 1] = "• " .. line
        end
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = _("Fonts and dictionaries you added yourself stay. Thank you for reading with Comfort.")
    return table.concat(lines, "\n")
end

---Shows the report, and offers to restart KOReader.
local function showReport(report)
    local viewer
    viewer = require("ui/widget/textviewer"):new({
        title = _("Comfort is uninstalled"),
        text = reportText(report),
        buttons_table = {
            {
                { text = _("Later"), callback = function() UIManager:close(viewer) end },
                {
                    text = _("Restart KOReader"),
                    callback = function()
                        UIManager:close(viewer)
                        UIManager:askForRestart()
                    end,
                },
            },
        },
    })
    UIManager:show(viewer)
end

-- ============================================================================
-- CORE: The order of an uninstall
--
-- First what needs an open book, then everything on disk while no book is open, so that nothing in memory is written over it, and the
-- plugin's folder last. If one step fails, the others still run. A new step needs a place in this order.
-- ============================================================================

---Uninstalls. Closes the book, cleans, opens it again without us, and shows the report.
---@param ui ReaderUI  closed by this call
---@param choices UninstallChoices
---@param copy? ExportResult  the export that was made first
local function run(ui, choices, copy)
    local found, report = Uninstall.traces(ui), { did = {}, left = {} }
    if copy then
        report.did[1] = T(_("Copied: %1, and your settings."), Export.sum(copy))
        report.left[1] = T(
            _("%1\nYour copy. It needs no Comfort and no KOReader. If you come back, Comfort finds it."),
            copy.folder
        ) .. Export.unread(copy)
    end
    local file, known, noted = ui.document.file, Books.known(ui), Kit.get("type_books", {})
    ---Runs one part. If it fails, that is one line in the report.
    local function step(what, clean, ...)
        local ok, err = pcall(clean, ...)
        if not ok then
            report.left[#report.left + 1] = T(_("%1: stopped by an error, and may be unfinished (%2)."), what, err)
        end
    end
    Kit.gone = true -- from here on every part of Comfort is off, and nothing of ours is written
    local wait = InfoMessage:new({ text = _("Cleaning up, book by book…") })
    UIManager:show(wait)
    UIManager:forceRePaint()
    step(_("Looks and gestures"), cleanMemory, ui, found, choices, report)
    Uninstall.report = report
    ui:reloadDocument(
        function()
            step(_("Books"), cleanBooks, ui, file, known, noted, choices, report)
            step(_("Settings"), cleanSettings, found, choices, report, ui.highlight.custom_colors ~= nil)
            G_reader_settings:flush()
            step(_("Safety copies"), cleanSafetyCopies, report)
            step(_("The plugin's folder"), deleteFiles, found, choices, report)
            UIManager:close(wait)
        end,
        nil,
        function()
            UIManager:nextTick(showReport, report) -- after the page is on the screen, not under it
        end
    )
end

---Makes the copy, if one is wanted, and then uninstalls. If the copy fails or the reader stops it, nothing else happens.
---@param ui ReaderUI  closed by this call, unless the copy fails: don't use it afterwards
---@param choices UninstallChoices
---@return nil
function Uninstall.run(ui, choices)
    if not choices.copy then
        return run(ui, choices)
    end
    Trapper:wrap(function()
        local ok, copy = pcall(Export.run, ui)
        if ok and copy then
            UIManager:nextTick(run, ui, choices, copy)
        else
            UIManager:show(InfoMessage:new({
                text = ok and _("Stopped. Nothing was changed.")
                    or T(_("The copy couldn't be made, so nothing was uninstalled: %1"), copy),
            }))
        end
    end)
end

---Asks what to put back and what to keep, for the button in Comfort's menu. Nothing changes until the reader confirms.
---@param ui ReaderUI
function Uninstall.show(ui)
    local found = Uninstall.traces(ui)
    local rows = {
        {
            key = "copy",
            title = _("A copy to keep"),
            text = _(
                "All highlights and notes, your colours, looks and settings, as plain files. You can come back with it."
            ),
            labels = { _("Make one"), _("Skip") },
        },
    }
    for _i, row in ipairs(Leave.rows(ui, found)) do
        rows[#rows + 1] = row
    end
    ---Adds a question, if there is something to ask about.
    local function row(key, title, note, labels)
        rows[#rows + 1] = found[key] and { key = key, title = title, text = note, labels = labels } or nil
    end
    row("footnotes", _("Footnotes in a pop-up"), _("Comfort turned them on. KOReader starts with them off."))
    row("colors", _("Names and shades of colours"), _("“Keep” leaves them in KOReader's own settings."))
    found.marks = hasColoredBookmarks(ui)
    row(
        "marks",
        _("Coloured bookmarks"),
        _("They become ordinary ones. The colours are in your copy. “As a note” writes its name on the bookmark."),
        { _("Ordinary"), _("As a note") }
    )
    row("lessons", _("Lessons you wrote"), _("The folder comfort-lessons."), { _("Delete"), _("Keep") })
    Leave.ask(ui, {
        title = _("Uninstall Comfort"),
        intro = _(
            "First a copy of what is yours. Then each change goes back, or stays: you choose. Then Comfort deletes itself and reports."
        ),
        rows = rows,
        -- what is chosen at first; what isn't here is kept
        choices = {
            copy = true,
            book = true,
            books = true,
            defaults = true,
            looks = true,
            footnotes = true,
            marks = true,
        },
        go = _("Uninstall"),
        no = _("Cancel"),
        note = _(
            "Your place, highlights in their colours, notes and bookmarks are KOReader's own. They stay in every book."
        ),
        done = Uninstall.run,
    })
end

return Uninstall
