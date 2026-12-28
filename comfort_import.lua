-- Bring back an export: Comfort's settings, colours and looks; the colours of bookmarks and the type of every book that is here;
-- and, for the open book, every highlight, note and bookmark it has lost. Nothing you have now is deleted or replaced.
--
-- A highlight goes back where it was if the same words are still there. If not (another edition, another file), its words are
-- searched, and the hit whose neighbours look most like "before" and "after" wins. A place that isn't certain is left out and
-- counted: the words are still in the export.
local K = require("comfort_kit")
local Books = require("comfort_books")
local Export = require("comfort_export")
local Ledger = require("comfort_ledger")
local Palette = require("comfort_palette")
local Plain = require("comfort_plain")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local JSON = require("rapidjson")
local Utf8Proc = require("ffi/utf8proc")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local T = require("ffi/util").template
local _ = require("gettext")

local Import = {}

-- The exports on this device, newest first: { name, path }.
function Import.found()
    local list = {}
    for name, path in Books.entries(Export.folder()) do
        if lfs.attributes(path .. "/settings.txt") then
            list[#list + 1] = { name = name, path = path }
        end
    end
    table.sort(list, function(a, b) return a.name > b.name end)
    return list
end

-- ---- finding words ----------------------------------------------------------------

-- What two editions of a text have in common: no case, no soft hyphens, one space, straight quotes, plain dashes.
local SAME = {
    ["\194\173"] = "",
    ["\194\160"] = " ",
    ["“"] = '"',
    ["”"] = '"',
    ["‘"] = "'",
    ["’"] = "'",
    ["–"] = "-",
    ["—"] = "-",
}
local function plain(text)
    text = Utf8Proc.lowercase(Utf8Proc.normalize_NFC(text or ""))
    text = text:gsub(
        "[\194\226][\128-\191][\128-\191]?",
        function(char)
            return SAME[char]
                or char:sub(1, 1) == "\194" and SAME[char:sub(1, 2)] and SAME[char:sub(1, 2)] .. char:sub(3)
                or nil
        end
    )
    return (text:gsub("%s+", " "):match("^ ?(.-) ?$"))
end
Import.plain = plain
local function split(text)
    local words = {}
    for word in (text or ""):gmatch("%S+") do
        words[#words + 1] = word
    end
    return words
end
-- How many words agree, counted from the place outwards.
local function agree(a, b, backwards)
    a, b = split(plain(a)), split(plain(b))
    local n = 0
    for i = 1, math.min(#a, #b) do
        local x, y = a[i], b[i]
        if backwards then
            x, y = a[#a + 1 - i], b[#b + 1 - i]
        end
        if x ~= y then
            break
        end
        n = n + 1
    end
    return n
end

local function search(document, words)
    local ok, hits = pcall(document.findAllText, document, words, true, 12, 200, false)
    return ok and hits or {}
end
local function best(hits, before, after)
    local found, most = nil, -1
    local tie = false
    for _i, hit in ipairs(hits) do
        local score = (before and agree(before, hit.prev_text, true) or 0)
            + (after and agree(after, hit.next_text) or 0)
        if score > most then
            found, most, tie = hit, score, false
        elseif score == most then
            tie = true
        end
    end
    return not tie and found or nil -- two places equally good: not certain
end

-- Where `text` stands in the document: start, end. nil if that isn't certain.
function Import.find(document, fact)
    local text, start, finish = fact.text, fact.start, fact["end"]
    local function reads(from, to) return plain(document:getTextFromXPointers(from, to)) == plain(text) end
    if
        start
        and finish
        and document:isXPointerInDocument(start)
        and document:isXPointerInDocument(finish)
        and reads(start, finish)
    then
        return start, finish
    end
    local words = split(text)
    if #words == 0 then
        return
    elseif #words <= 8 then
        local hit = best(search(document, table.concat(words, " ")), fact.before, fact.after)
        return hit and hit.start, hit and hit["end"]
    end
    -- long, perhaps over several paragraphs: find its first words and its last, and see if all between is the same
    for _i, n in ipairs({ 8, 4, 2 }) do
        local first =
            best(search(document, table.concat(words, " ", 1, n)), fact.before, table.concat(words, " ", n + 1))
        if first then
            for _j, last in ipairs(search(document, table.concat(words, " ", #words - n + 1))) do
                if document:compareXPointers(first.start, last["end"]) == 1 and reads(first.start, last["end"]) then
                    return first.start, last["end"]
                end
            end
        end
    end
end
-- A bookmark has no words of its own: the page began with "after".
local function findPage(document, fact)
    if fact.start and document:isXPointerInDocument(fact.start) then
        local from = fact.start
        local to = from
        for _i = 1, 6 do
            to = document:getNextVisibleWordEnd(to) or to
        end
        if not fact.after or agree(fact.after, document:getTextFromXPointers(from, to)) >= 4 then
            return from
        end
    end
    local words = split(fact.after)
    if #words >= 4 then
        local hit = best(
            search(document, table.concat(words, " ", 1, math.min(8, #words))),
            fact.before,
            table.concat(words, " ", 9)
        )
        return hit and hit.start
    end
end

-- ---- the open book -------------------------------------------------------------------

local function position(text)
    if text and text:sub(1, 1) == "{" then
        local ok, value = pcall(JSON.decode, text)
        return ok and value or nil
    end
end

local function there(annotations, fact, start, finish)
    for _i, a in ipairs(annotations) do
        local highlight = a.drawer ~= nil
        if highlight == (fact["drawn as"] ~= nil) then
            if start and a.page == start and (not highlight or a.pos1 == finish) then
                return a
            elseif a.datetime == fact.date and plain(a.text) == plain(fact.text) then
                return a
            end
        end
    end
end

-- Add what is missing. Returns how many were added, and how many have no certain place.
local function highlights(ui, sections)
    local document, annotations = ui.document, ui.annotation.annotations
    local same_file = sections[1].facts.fingerprint == ui.doc_settings:readSetting("partial_md5_checksum")
    local added, lost, marks, drawn = 0, 0, 0, 0
    for _i, section in ipairs(sections) do
        local fact = section.facts
        local highlight = section.name:find("^highlight ") ~= nil
        if
            (highlight or section.name:find("^bookmark "))
            and not there(annotations, fact, position(fact.start) or fact.start, fact["end"])
        then
            local start, finish, page
            if ui.rolling then
                if highlight then
                    start, finish = Import.find(document, fact)
                else
                    start = findPage(document, fact)
                end
                page = start
            elseif same_file then
                start, finish = position(fact.start), position(fact["end"])
                page = start and start.page or tonumber((fact.page or ""):match("^%d+"))
            end
            if page and not there(annotations, fact, page, finish) then
                ui.annotation:addItem({
                    page = page,
                    pos0 = highlight and start or nil,
                    pos1 = highlight and finish or nil,
                    drawer = fact["drawn as"],
                    color = highlight and fact["KOReader colour"] or nil,
                    comfort_color = not highlight and fact["KOReader colour"] or nil,
                    text = fact.text,
                    note = fact.note,
                    chapter = fact.chapter,
                    datetime = fact.date,
                    datetime_updated = fact.changed,
                })
                added = added + 1
                drawn = drawn + (highlight and 1 or 0)
                marks = marks + (highlight and 0 or 1)
            elseif not page then
                lost = lost + 1
            end
        end
    end
    if added > 0 then
        ui:handleEvent(Event:new("AnnotationsModified", { nb_highlights_added = drawn, index_modified = 1 }))
        if ui.view.resetHighlightBoxesCache then
            ui.view:resetHighlightBoxesCache()
        end
        ui.view.footer:maybeUpdateFooter()
        UIManager:setDirty(ui.dialog, "ui")
    end
    return added, lost
end

-- ---- books on disk ----------------------------------------------------------------------

-- Make settings what Comfort had made of them, and note in the ledger what they are now, so that leaving still works.
local function again(settings, changed, ledger)
    local tweaks
    for key, entry in pairs(changed) do
        local id = key:match("^tweak:(.*)$")
        if type(entry) == "table" and not (id and id:find("^comfort_") and not K.typographer) then
            local was
            if id then
                tweaks = tweaks or settings:readSetting("style_tweaks") or {}
                was, tweaks[id] = tweaks[id], entry.now
            else
                was = settings:readSetting(key)
                if entry.now == nil then
                    settings:delSetting(key)
                else
                    settings:saveSetting(key, entry.now)
                end
            end
            if ledger[key] == nil then
                ledger[key] = { was = was, now = entry.now }
            end
        end
    end
    if tweaks then
        settings:saveSetting("style_tweaks", tweaks)
    end
end

local function closedBook(file, sections, by)
    if not DocSettings:hasSidecarFile(file) then
        return
    end
    local settings = DocSettings:open(file)
    for _i, section in ipairs(sections) do
        local slot = section.name:find("^bookmark ") and section.facts["KOReader colour"]
        local a = slot
            and there(
                settings:readSetting("annotations") or {},
                section.facts,
                position(section.facts.start) or section.facts.start
            )
        if a and not a.comfort_color then
            a.comfort_color = slot
            if a.note == section.facts.colour and section.facts.note == nil then -- left by the uninstaller in its place
                a.note = nil
            end
        end
    end
    if by["changed with Comfort"] and settings:hasNot("comfort_ledger") then
        local ledger = {}
        again(settings, by["changed with Comfort"].settings, ledger)
        settings:saveSetting("comfort_ledger", ledger)
        settings:saveSetting("comfort_look", by.look and by.look.settings.comfort_look)
        local books = K.get("type_books", {})
        books[file] = true
        K.set("type_books", books)
    end
    settings:flush()
    return true
end

-- ---- all of it ---------------------------------------------------------------------------

local function byName(sections)
    local by = {}
    for _i, section in ipairs(sections) do
        by[section.name] = section
    end
    return by
end

local function settings(ui, path)
    local by = byName(Plain.read(Books.text(path .. "/settings.txt")))
    for key, value in pairs((by["comfort settings"] or { settings = {} }).settings) do
        K.set(key, value)
    end
    Palette.reload()
    if by["new books"] then
        local ledger = K.get("type_ledger", {})
        again(G_reader_settings, by["new books"].settings, ledger)
        K.set("type_ledger", next(ledger) and ledger or nil)
    end
    local profiles = ui.profiles and ui.profiles.data
    for name, section in pairs(by) do
        local look = name:match("^look (.*)$")
        if look and profiles and not profiles[look] then
            Ledger.profile(look, nil)
            profiles[look] = section.settings
            ui.profiles.updated = true
        end
    end
    if ui.profiles and ui.profiles.updated then
        ui.profiles:onFlushSettings()
    end
end

function Import.run(ui, path)
    ui:saveSettings()
    local file, here, books = ui.document.file, nil, 0
    local title = (ui.doc_props or {}).title or (ui.doc_props or {}).display_title
    settings(ui, path)
    ui:reloadDocument(
        function()
            for name, book in Books.entries(path .. "/books") do
                if name:find("%.txt$") then
                    local sections = Plain.read(Books.text(book))
                    local facts = sections[1] and sections[1].facts or {}
                    local mine = facts.file == file
                        or facts.fingerprint
                            and facts.fingerprint == ui.doc_settings:readSetting("partial_md5_checksum")
                    if mine or not here and title and facts.title == title then -- another copy of the same book
                        here = sections
                    end
                    local where = mine and file or facts.file
                    local ok, done = K.try("data", closedBook, where or "", sections, byName(sections))
                    books = books + (ok and done and 1 or 0)
                end
            end
        end,
        nil,
        function()
            UIManager:nextTick(function()
                local reader = require("apps/reader/readerui").instance
                local ok, added, lost = true, 0, 0
                if here and reader then
                    ok, added, lost = K.try("data", highlights, reader, here)
                end
                local text = T(
                    _("Your settings, colours and looks are back, and %1 books are as they were with Comfort."),
                    books
                )
                if here then
                    text = text
                        .. "\n\n"
                        .. (
                            ok
                                and T(
                                    _("This book: %1 highlights, notes and bookmarks were missing and are back."),
                                    added
                                )
                            or tostring(added)
                        )
                    if ok and lost > 0 then
                        text = text
                            .. " "
                            .. T(_("%1 have no certain place here. You'll find them in %2/books."), lost, path)
                    end
                end
                text = text .. "\n\n" .. _("Highlights missing in another book? Open it and do this again.")
                UIManager:show(require("ui/widget/infomessage"):new({ text = text }))
            end)
        end
    )
end

function Import.show(ui)
    local list, dialog = Import.found(), nil
    if #list == 0 then
        return UIManager:show(require("ui/widget/infomessage"):new({
            text = T(_("No export here yet. Put the folder of one in\n%1"), Export.folder()),
        }))
    end
    local buttons = {}
    for i = 1, math.min(6, #list) do
        buttons[i] = {
            {
                text = list[i].name,
                callback = function()
                    UIManager:close(dialog)
                    K.try("data", Import.run, ui, list[i].path)
                end,
            },
        }
    end
    dialog = require("ui/widget/buttondialog"):new({
        title = _("Bring back which export?\nNothing you have now is deleted."),
        title_align = "center",
        buttons = buttons,
    })
    UIManager:show(dialog)
end

-- After a fresh install, if somebody left with an export: once.
function Import.welcome(ui)
    local last = Import.found()[1]
    if last then
        UIManager:show(require("ui/widget/confirmbox"):new({
            text = T(
                _(
                    "Welcome back. Shall Comfort bring back your settings, colours, looks and highlights from %1?\n\nYou can also do it later, in Comfort's menu."
                ),
                last.name
            ),
            ok_text = _("Bring back"),
            cancel_text = _("Not now"),
            ok_callback = function() K.try("data", Import.run, ui, last.path) end,
        }))
    end
end

return Import
