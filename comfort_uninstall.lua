-- Uninstall: make a copy of what is the reader's (comfort_export.lua), undo what Comfort did to KOReader and to every book, take its traces out, delete the plugin, and say what was done.
-- It works from what is on disk, not from what Comfort believes it wrote: every book's settings file is read and searched.
--
-- What Comfort leaves outside its own folder:
--   settings.reader.lua     comfort = { … }, footnote pop-ups, defaults for new books, highlight colours (newer KOReaders)
--   a book's metadata file  comfort_ledger, comfort_look, comfort_pin, comfort_… tweaks, comfort_color on bookmarks
--   gestures, keys, profiles   the actions comfort_return, comfort_scrub, comfort_type
--   settings/profiles.lua   looks
-- and KOReader's safety copies (.old) of all of these. A new kind of trace belongs in this list, and in Sweep below.
local K = require("comfort_kit")
local Books = require("comfort_books")
local Export = require("comfort_export")
local Leave = require("comfort_leave")
local Ledger = require("comfort_ledger")
local Palette = require("comfort_palette")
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

local Uninstall = {}
local ACTIONS = { comfort_return = true, comfort_scrub = true, comfort_type = true }

-- Take our words out of any table, whatever its shape: { comfort_scrub = true, order = { "comfort_scrub" } }.
local function strip(data)
    for i = #data, 1, -1 do
        if ACTIONS[data[i]] then
            table.remove(data, i)
        end
    end
    for key, value in pairs(data) do
        if ACTIONS[key] then
            data[key] = nil
        elseif type(value) == "table" then
            strip(value)
        end
    end
end

-- ---- what there is to put back ---------------------------------------------------

-- What the defaults were before Comfort's first start, or nil if that was in a version that didn't write it down.
local function before() return K.get("before") end

function Uninstall.traces(ui)
    local found = Leave.unfinished(ui)
    local was = before()
    found.footnotes = G_reader_settings:isTrue("footnote_link_in_popup") and not (was and was.footnotes == true)
    local colors = G_reader_settings:readSetting("highlight_custom_colors")
    found.colors = colors ~= nil and next(colors) ~= nil and not util.tableEquals(colors, was and was.colors or {})
    for _i, p in ipairs(Palette.list) do
        found.colors = found.colors or p.name ~= nil or p.code ~= nil
    end
    local lessons = DataStorage:getDataDir() .. "/comfort-lessons"
    found.lessons = lfs.attributes(lessons, "mode") == "directory" and lessons or nil
    return found
end

-- Every bookmark and highlight a book's settings hold. KOReader sets some aside when a book is opened with its other engine.
local function allAnnotations(data)
    local all = {}
    for _i, list in ipairs({ "annotations", "annotations_rolling", "annotations_paging" }) do
        for _j, annotation in ipairs(data[list] or {}) do
            all[#all + 1] = annotation
        end
    end
    return all
end
-- Is there a bookmark in one of our colours, in any book? The open book is asked in memory: its file may be behind.
-- Safety copies don't count: a colour that is only there is one the reader has removed.
local function anyMarks(ui)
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

-- While the book is still open: what lives in KOReader's memory.
local function inMemory(ui, found, back, report)
    local did = report.did
    if #found.looks > 0 then
        Leave.cleanLooks(ui, back.looks)
        did[#did + 1] = T(
            back.looks and _("Looks deleted, or put back as they were: %1.")
                or _("Looks kept, as KOReader profiles: %1."),
            table.concat(found.looks, ", ")
        )
    end
    for name in pairs(ACTIONS) do
        UIManager:broadcastEvent(Event:new("DispatcherActionNameChanged", { old_name = name }))
        Dispatcher:removeAction(name)
    end
    UIManager:broadcastEvent(Event:new("FlushSettings"))
    did[#did + 1] = _("Comfort's actions taken out of your gestures, keys and profiles.")
end

-- While no book is open.
local function defaults(found, back, report, knows_colors)
    local did, settings, was = report.did, G_reader_settings, before() or {}
    if found.defaults then
        if back.defaults then
            Ledger.restore(settings, found.defaults)
        else
            Ledger.dropOurTweaks(settings)
        end
        did[#did + 1] = back.defaults and _("Settings for new books: back as they were.")
            or _("Settings for new books: kept.")
    end
    if found.footnotes and back.footnotes then
        settings:saveSetting("footnote_link_in_popup", was.footnotes)
        did[#did + 1] = _("Footnotes in a pop-up: off again.")
    end
    if found.colors and back.colors then
        settings:saveSetting("highlight_custom_colors", was.colors)
    elseif found.colors then -- in KOReader's own words for them, which newer versions read
        local colors = settings:readSetting("highlight_custom_colors") or {}
        for _i, p in ipairs(Palette.list) do
            if (p.name or p.code) and not colors[p.slot] then
                colors[p.slot] = { name = p.name, code = p.code }
            end
        end
        settings:saveSetting("highlight_custom_colors", colors)
    end
    Palette.forget()
    if found.colors then
        did[#did + 1] = back.colors
                and _("Names and shades of highlight colours: KOReader's again. Your highlights are untouched.")
            or knows_colors and _("Names and shades of highlight colours: kept, in KOReader's own settings.")
            or _(
                "Names and shades of highlight colours: kept in KOReader's own settings. This KOReader can't show them, newer ones can. Until then your highlights have KOReader's own shades."
            )
    end
    local disabled = settings:readSetting("plugins_disabled")
    if disabled then
        disabled.comfort = nil
    end
    settings:delSetting("comfort")
end

local function books(ui, file, known, noted, back, report)
    local files, too_many = Books.files(known)
    local cleaned, restored, marks, lost = 0, 0, 0, {}
    local seen = {}
    for _i, path in ipairs(files) do
        local copy = path:sub(-4) == ".old"
        if Books.text(path):find("comfort_", 1, true) then
            local settings = DocSettings.openSettingsFile(path)
            local mine = settings.data.doc_path == file
            local ledger = settings:readSetting("comfort_ledger")
            seen[settings.data.doc_path or path] = true
            local put_back = back[mine and "book" or "books"]
            if not Ledger.leaveBook(settings, put_back) then
                Ledger.dropOurTweaks(settings)
            end
            settings:delSetting("comfort_pin")
            local colors = 0
            for _j, annotation in ipairs(allAnnotations(settings.data)) do
                if annotation.comfort_color then
                    if not back.marks and not annotation.note then -- a colour KOReader can keep: its name
                        annotation.note = Palette.name(ui.highlight, annotation.comfort_color)
                    end
                    annotation.comfort_color, colors = nil, colors + 1
                end
            end
            if next(settings.data) == nil or not Books.rewrite(path, settings.data) then
                report.left[#report.left + 1] =
                    T(_("%1\nCouldn't be changed. It holds a line or two of Comfort's notes."), path)
            elseif not copy then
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
        did[#did + 1] = back.marks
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

-- KOReader's own safety copies, and a last look for anything that still speaks of us.
local function leftovers(report)
    local base = DataStorage:getDataDir()
    local function check(dir, pattern)
        for name, path in Books.entries(dir) do
            local ours = name:find(pattern) and Books.text(path):find("comfort", 1, true)
            if ours and name:find("%.old") then
                local data = Books.data(path)
                if data then
                    data.comfort = nil
                    for id in pairs(type(data.style_tweaks) == "table" and data.style_tweaks or {}) do
                        data.style_tweaks[id] = not id:find("^comfort_") and data.style_tweaks[id] or nil
                    end
                    strip(data)
                    Books.rewrite(path, data)
                end
            end
            if ours and Books.text(path):find("[\"']comfort[\"'_]") then
                report.left[#report.left + 1] =
                    T(_("%1\nStill mentions Comfort. Comfort didn't write it, so it is yours to change."), path)
            end
        end
    end
    check(base, "^settings%.reader%.lua")
    check(DataStorage:getSettingsDir(), "%.lua")
    check(base .. "/patches", "%.lua$")
end

local function folder(found, back, report)
    local did, left = report.did, report.left
    if found.lessons then
        if back.lessons and ffiUtil.purgeDir(found.lessons) then
            did[#did + 1] = _("Your own lessons: deleted.")
        else
            left[#left + 1] = T(
                _("%1\nLessons you wrote yourself. Nothing reads them now: delete the folder if you don't want them."),
                found.lessons
            )
        end
    end
    local dir = ffiUtil.realpath(K.dir) or K.dir
    if lfs.symlinkattributes(K.dir, "mode") == "link" then
        os.remove(K.dir)
        left[#left + 1] = T(_("%1\nWas linked into KOReader. The link is gone, the folder is yours."), dir)
    elseif lfs.attributes(K.dir .. "/.git") or not K.dir:find("comfort[^/]*%.koplugin$") then
        left[#left + 1] = T(
            _("%1\nThe plugin itself. It looks like a working copy, so it wasn't deleted. Delete the folder to finish."),
            dir
        )
    else
        ffiUtil.purgeDir(K.dir)
        if lfs.attributes(K.dir) then
            left[#left + 1] = T(_("%1\nThe plugin itself couldn't be deleted. Delete the folder to finish."), dir)
        else
            did[#did + 1] = _("The plugin's folder: deleted.")
        end
    end
end

local function text(report)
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

local function showReport(report)
    local viewer
    viewer = require("ui/widget/textviewer"):new({
        title = _("Comfort is uninstalled"),
        text = text(report),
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

-- `back` = { copy, book, books, defaults, looks, footnotes, colors, marks, lessons }: true = make one / put back, else keep.
local function run(ui, back, copy)
    local found, report = Uninstall.traces(ui), { did = {}, left = {} }
    if copy then
        report.did[1] = T(_("Copied: %1, and your settings."), Export.sum(copy))
        report.left[1] = T(
            _("%1\nYour copy. It needs no Comfort and no KOReader. If you come back, Comfort finds it."),
            copy.folder
        ) .. Export.unread(copy)
    end
    local file, known, noted = ui.document.file, Books.known(ui), K.get("type_books", {})
    -- One part that fails is one line in the report. The others still run.
    local function step(what, f, ...)
        local ok, err = pcall(f, ...)
        if not ok then
            report.left[#report.left + 1] = T(_("%1: stopped by an error, and may be unfinished (%2)."), what, err)
        end
    end
    K.gone = true -- from here on every part of Comfort is off, and nothing of ours is written
    local wait = InfoMessage:new({ text = _("Cleaning up, book by book…") })
    UIManager:show(wait)
    UIManager:forceRePaint()
    step(_("Looks and gestures"), inMemory, ui, found, back, report)
    Uninstall.report = report -- for the tests
    -- the book is closed, cleaned, and opened again without us; then the report
    ui:reloadDocument(
        function()
            step(_("Books"), books, ui, file, known, noted, back, report)
            step(_("Settings"), defaults, found, back, report, ui.highlight.custom_colors ~= nil)
            G_reader_settings:flush()
            step(_("Safety copies"), leftovers, report)
            step(_("The plugin's folder"), folder, found, back, report)
            UIManager:close(wait)
        end,
        nil,
        function()
            UIManager:nextTick(showReport, report) -- after the page is on the screen, not under it
        end
    )
end

-- First the copy. If that fails or is stopped, nothing else happens.
function Uninstall.run(ui, back)
    if not back.copy then
        return run(ui, back)
    end
    Trapper:wrap(function()
        local ok, copy = pcall(Export.run, ui)
        if ok and copy then
            UIManager:nextTick(run, ui, back, copy)
        else
            UIManager:show(InfoMessage:new({
                text = ok and _("Stopped. Nothing was changed.")
                    or T(_("The copy couldn't be made, so nothing was uninstalled: %1"), copy),
            }))
        end
    end)
end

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
    local function row(key, title, note, labels)
        rows[#rows + 1] = found[key] and { key = key, title = title, text = note, labels = labels } or nil
    end
    row("footnotes", _("Footnotes in a pop-up"), _("Comfort turned them on. KOReader starts with them off."))
    row("colors", _("Names and shades of colours"), _("“Keep” leaves them in KOReader's own settings."))
    found.marks = anyMarks(ui)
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
