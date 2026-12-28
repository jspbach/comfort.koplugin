-- Bring back an export: Comfort's settings, colours and looks; the colours of bookmarks and the type of every book that is here;
-- and, for the open book, every highlight, note and bookmark it has lost. No highlight, note or bookmark you have now is deleted or
-- moved. Comfort's own settings become those of the export.
--
-- A highlight goes back where it was if the same words are still there. If not (another edition, another file), its words are
-- searched, and the hit whose neighbours look most like "before" and "after" wins. A place that isn't certain is left out and
-- counted: the words are still in the export.
local Kit = require("src/shared/comfort_kit")
local Books = require("src/utils/comfort_books")
local Export = require("src/modules/data/comfort_export")
local Ledger = require("src/modules/data/comfort_ledger")
local Palette = require("src/modules/marks/comfort_palette")
local Plain = require("src/utils/comfort_plain")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local JSON = require("rapidjson")
local Utf8Proc = require("ffi/utf8proc")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local T = require("ffi/util").template
local _ = require("gettext")

---What an export says about one highlight or bookmark: the facts of its section, by name (comfort_export.lua writes them).
---All are text, and any can be missing.
---@class ExportedFacts
---@field text? string             the marked words
---@field before? string           the words before it
---@field after? string            the words after it; for a bookmark, the first words of its page
---@field start? string            where it starts: an xpointer, or for books with fixed pages a page number or JSON
---@field end? string              where it ends, in the same form
---@field page? string             "12 of 300"
---@field note? string
---@field chapter? string
---@field date? string             when it was made
---@field changed? string          when it was last changed
---@field colour? string           the reader's name for its colour
---@field ["KOReader colour"]? string
---@field ["drawn as"]? string     how a highlight is drawn; missing on bookmarks

---One section of a file in an export, as Plain.read gives it.
---@class ExportedSection
---@field name string                 such as "book", "highlight 3" or "comfort settings"
---@field facts table<string, string>
---@field settings table<string, any>

---A place where KOReader's search found the words.
---@class SearchHit
---@field start string       xpointer
---@field end string         xpointer
---@field prev_text? string  the words before it
---@field next_text? string  the words after it

---@class Import
local Import = {}

---The exports on this device, newest first. Their names are dates, so the order of the names is the order in time.
---@return { name: string, path: string }[]  empty if there are none
function Import.found()
    local list = {}
    for name, path in Books.entries(Export.folder()) do
        if lfs.attributes(path .. "/settings.txt") then
            list[#list + 1] = { name = name, path = path }
        end
    end
    table.sort(list, function(one, other) return one.name > other.name end)
    return list
end

-- ---- finding words ----------------------------------------------------------------

-- What two editions of a text may write differently, and the one form we compare. Case and runs of spaces are dealt with below.
local SAME = {
    ["\194\173"] = "", -- soft hyphen
    ["\194\160"] = " ", -- no-break space
    ["“"] = '"',
    ["”"] = '"',
    ["‘"] = "'",
    ["’"] = "'",
    ["–"] = "-",
    ["—"] = "-",
}

---A text in the form in which two editions of it are equal: small letters, no soft hyphens, one space between words, straight quotes,
---plain dashes.
---@param text? string
---@return string  "" for nil
local function simplify(text)
    text = Utf8Proc.lowercase(Utf8Proc.normalize_NFC(text or ""))
    -- One letter of two or three bytes that starts with byte 194 or 226, as everything in SAME does: "“" becomes '"', and "€", which
    -- isn't in SAME, stays. In a damaged text a stray third byte may follow a two-byte letter; it is kept.
    text = text:gsub(
        "[\194\226][\128-\191][\128-\191]?",
        function(char)
            return SAME[char]
                or char:sub(1, 1) == "\194" and SAME[char:sub(1, 2)] and SAME[char:sub(1, 2)] .. char:sub(3)
                or nil
        end
    )
    -- any run of spaces and line breaks becomes one space; then the text without the space at either end: " a b " gives "a b"
    return (text:gsub("%s+", " "):match("^ ?(.-) ?$"))
end
Import.plain = simplify

---The words of a text, in a list. nil has none.
local function split(text)
    local words = {}
    -- whatever stands between spaces: "it's  late." gives "it's" and "late."
    for word in (text or ""):gmatch("%S+") do
        words[#words + 1] = word
    end
    return words
end

---How many words of two texts agree before the first difference.
---@param exported? string  the words from the export
---@param found? string     the words in this book
---@param backwards? boolean  count from the last word towards the first: for the words before a place
---@return number
local function countMatching(exported, found, backwards)
    local exported_words, found_words = split(simplify(exported)), split(simplify(found))
    local matching = 0
    for i = 1, math.min(#exported_words, #found_words) do
        local exported_word, found_word = exported_words[i], found_words[i]
        if backwards then
            exported_word, found_word = exported_words[#exported_words + 1 - i], found_words[#found_words + 1 - i]
        end
        if exported_word ~= found_word then
            break
        end
        matching = matching + 1
    end
    return matching
end

local CONTEXT_WORDS, MOST_HITS = 12, 200
---Searches the whole book, in any case, and also gives the words around each hit.
---@param document Document
---@param words string
---@return SearchHit[] hits  the first 200; empty if there are none or the search fails
local function search(document, words)
    -- true: in any case; false: the words are no regular expression
    local ok, hits = pcall(document.findAllText, document, words, true, CONTEXT_WORDS, MOST_HITS, false)
    return ok and hits or {}
end

-- ============================================================================
-- CORE: Where a highlight goes, and when that is certain
--
-- First choice is its old position, if the same words are still there. If not, the book is searched, and the hit whose neighbours agree
-- with most of the export's "before" and "after" wins. When two do equally well, neither is taken: a highlight in the wrong place is
-- worse than one that is reported as missing. To make the search bolder or stricter, start here.
-- ============================================================================

---The hit whose neighbours agree best with the words around the highlight.
---@param hits SearchHit[]
---@param before? string  the words before the highlight, from the export
---@param after? string   the words after it
---@return SearchHit?     nil if there is no hit, or two are equally good; a single hit is taken whatever stands around it
local function bestHit(hits, before, after)
    local best, best_score = nil, -1
    local tie = false
    for _i, hit in ipairs(hits) do
        local score = (before and countMatching(before, hit.prev_text, true) or 0)
            + (after and countMatching(after, hit.next_text) or 0)
        if score > best_score then
            best, best_score, tie = hit, score, false
        elseif score == best_score then
            tie = true
        end
    end
    return not tie and best or nil
end

---Finds where a highlight stands in a book that flows. Changes nothing.
---@param document Document
---@param fact ExportedFacts  uses `text`, `before`, `after`, `start` and `end`
---@return string? start   xpointer; nil if there is no text, or its place isn't certain
---@return string? finish  xpointer
function Import.find(document, fact)
    local text, start, finish = fact.text, fact.start, fact["end"]
    ---Whether the words between two places are those of the highlight.
    local function reads(from, to) return simplify(document:getTextFromXPointers(from, to)) == simplify(text) end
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
        local hit = bestHit(search(document, table.concat(words, " ")), fact.before, fact.after)
        return hit and hit.start, hit and hit["end"]
    end
    -- Long, perhaps over several paragraphs: find its first words and its last, and see if all between is the same. Eight words at each end
    -- are the most certain; if that finds nothing, try four, then two.
    for _i, count in ipairs({ 8, 4, 2 }) do
        local first_words, following_words = table.concat(words, " ", 1, count), table.concat(words, " ", count + 1)
        local last_words = table.concat(words, " ", #words - count + 1)
        local first = bestHit(search(document, first_words), fact.before, following_words)
        if first then
            for _j, last in ipairs(search(document, last_words)) do
                local in_order = document:compareXPointers(first.start, last["end"]) == 1
                if in_order and reads(first.start, last["end"]) then
                    return first.start, last["end"]
                end
            end
        end
    end
end

---Finds the page of a bookmark in a book that flows. A bookmark has no words of its own: "after" is how its page began.
---@param document Document
---@param fact ExportedFacts  uses `start`, `before` and `after`
---@return string? start  xpointer; nil if the place isn't certain
local function findPage(document, fact)
    if fact.start and document:isXPointerInDocument(fact.start) then
        -- the old position is right if at least the first four of the six words that follow it are those of "after"
        local from = fact.start
        local to = from
        for _i = 1, 6 do
            to = document:getNextVisibleWordEnd(to) or to
        end
        if not fact.after or countMatching(fact.after, document:getTextFromXPointers(from, to)) >= 4 then
            return from
        end
    end
    local words = split(fact.after)
    if #words >= 4 then
        local first_words, following_words =
            table.concat(words, " ", 1, math.min(8, #words)), table.concat(words, " ", 9)
        local hit = bestHit(search(document, first_words), fact.before, following_words)
        return hit and hit.start
    end
end

-- ---- the open book -------------------------------------------------------------------

---A position in a book with fixed pages, from the JSON in the export: '{"page":3,"x":10,"y":20}'.
---@param text? string
---@return table?  nil for anything else, such as an xpointer or a page number
local function decodePosition(text)
    if text and text:sub(1, 1) == "{" then
        local ok, value = pcall(JSON.decode, text)
        return ok and value or nil
    end
end

-- ============================================================================
-- CORE: What counts as already there, and what is added
--
-- Bringing back an export twice must not give anything twice, and what the reader has changed since must stay as it is. So a highlight is
-- the same if it is at the same place, or if it was made in the same second and has the same words. If highlights come back double, or
-- don't come back, start here.
-- ============================================================================

---Finds a highlight or bookmark of the export among those a book has.
---@param annotations Annotation[]
---@param fact ExportedFacts
---@param start? string|number|table  where it would start in this book: an xpointer or page number; a table matches nothing
---@param finish? any                 where it would end; not used for bookmarks
---@return Annotation?  nil if the book doesn't have it
local function findExisting(annotations, fact, start, finish)
    for _i, annotation in ipairs(annotations) do
        local highlight = annotation.drawer ~= nil
        if highlight == (fact["drawn as"] ~= nil) then
            if start and annotation.page == start and (not highlight or annotation.pos1 == finish) then
                return annotation
            elseif annotation.datetime == fact.date and simplify(annotation.text) == simplify(fact.text) then
                return annotation
            end
        end
    end
end

---Adds the highlights, notes and bookmarks that the open book lacks. In a book with fixed pages that isn't the very same file, nothing
---can be found again, and all count as lost.
---@param ui ReaderUI
---@param sections ExportedSection[]  the book's file in the export
---@return number added
---@return number lost  how many have no certain place here
local function addMissing(ui, sections)
    local document, annotations = ui.document, ui.annotation.annotations
    local same_file = sections[1].facts.fingerprint == ui.doc_settings:readSetting("partial_md5_checksum")
    local added, lost, highlights_added = 0, 0, 0
    for _i, section in ipairs(sections) do
        local fact = section.facts
        local is_highlight = section.name:find("^highlight ") ~= nil -- "highlight 3"
        local is_bookmark = section.name:find("^bookmark ") -- "bookmark 1"
        if
            (is_highlight or is_bookmark)
            and not findExisting(annotations, fact, decodePosition(fact.start) or fact.start, fact["end"])
        then
            -- where it goes; `page` is what KOReader sorts by: an xpointer in books that flow, else a page number
            local start, finish, page
            if ui.rolling then
                if is_highlight then
                    start, finish = Import.find(document, fact)
                else
                    start = findPage(document, fact)
                end
                page = start
            elseif same_file then
                start, finish = decodePosition(fact.start), decodePosition(fact["end"])
                page = start and start.page or tonumber((fact.page or ""):match("^%d+")) -- "12 of 300" gives "12"
            end
            -- it may have been found where the reader has marked the same words again: then that one stays
            if page and not findExisting(annotations, fact, page, finish) then
                ui.annotation:addItem({
                    page = page,
                    pos0 = is_highlight and start or nil,
                    pos1 = is_highlight and finish or nil,
                    drawer = fact["drawn as"],
                    color = is_highlight and fact["KOReader colour"] or nil,
                    comfort_color = not is_highlight and fact["KOReader colour"] or nil,
                    text = fact.text,
                    note = fact.note,
                    chapter = fact.chapter,
                    datetime = fact.date,
                    datetime_updated = fact.changed,
                })
                added = added + 1
                highlights_added = highlights_added + (is_highlight and 1 or 0)
            elseif not page then
                lost = lost + 1
            end
        end
    end
    if added > 0 then
        -- let KOReader know, and draw the page with them
        ui:handleEvent(Event:new("AnnotationsModified", { nb_highlights_added = highlights_added, index_modified = 1 }))
        if ui.view.resetHighlightBoxesCache then
            ui.view:resetHighlightBoxesCache()
        end
        ui.view.footer:maybeUpdateFooter()
        UIManager:setDirty(ui.dialog, "ui")
    end
    return added, lost
end

-- ---- books on disk ----------------------------------------------------------------------

---Makes type settings what Comfort had made of them, and notes in the ledger what they were until now, so that leaving Comfort still puts
---them back. An entry the ledger already has stays: it knows the older value.
---@param settings table  a book's settings, or KOReader's own (G_reader_settings)
---@param changed table<string, { was: any, now: any }>  the ledger from the export; anything damaged in it is skipped
---@param ledger table    the ledger to add to; changed in place, and for the caller to save
local function reapplyType(settings, changed, ledger)
    local tweaks -- the book's style tweaks; they are entries of one setting, which is written once at the end
    for key, entry in pairs(changed) do
        local tweak_id = key:match("^tweak:(.*)$") -- "tweak:a_blue" gives "a_blue"
        -- a tweak like "comfort_rare_ligatures" exists only in the Typographer edition
        local unknown_here = tweak_id and tweak_id:find("^comfort_") and not Kit.typographer
        if type(entry) == "table" and not unknown_here then
            local was
            if tweak_id then
                tweaks = tweaks or settings:readSetting("style_tweaks") or {}
                was, tweaks[tweak_id] = tweaks[tweak_id], entry.now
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

---Brings back what a book had from Comfort besides highlights: the colours of its bookmarks, its type and its look. Works on the book's
---settings file, so the book must not be open: KOReader would write over it.
---@param file string  the book's file
---@param sections ExportedSection[]  the book's file in the export
---@param by_name table<string, ExportedSection>  the same sections by their names
---@return boolean? done  nil if KOReader has no settings for this book here, so there is nothing to do
local function restoreClosedBook(file, sections, by_name)
    if not DocSettings:hasSidecarFile(file) then
        return
    end
    local settings = DocSettings:open(file)
    for _i, section in ipairs(sections) do
        local slot = section.name:find("^bookmark ") and section.facts["KOReader colour"] -- "bookmark 1", if it had a colour
        local bookmark = slot
            and findExisting(
                settings:readSetting("annotations") or {},
                section.facts,
                decodePosition(section.facts.start) or section.facts.start
            )
        if bookmark and not bookmark.comfort_color then
            bookmark.comfort_color = slot
            -- uninstalling may have left the colour's name as a note in its place
            if bookmark.note == section.facts.colour and section.facts.note == nil then
                bookmark.note = nil
            end
        end
    end
    -- only if Comfort hasn't changed this book's type since
    if by_name["changed with Comfort"] and settings:hasNot("comfort_ledger") then
        local ledger = {}
        reapplyType(settings, by_name["changed with Comfort"].settings, ledger)
        settings:saveSetting("comfort_ledger", ledger)
        settings:saveSetting("comfort_look", by_name.look and by_name.look.settings.comfort_look)
        -- the list of books that leaving has to clean
        local books = Kit.get("type_books", {})
        books[file] = true
        Kit.set("type_books", books)
    end
    settings:flush()
    return true
end

-- ---- all of it ---------------------------------------------------------------------------

---The sections of a file by their names. Of two with the same name, the last counts.
---@param sections ExportedSection[]
---@return table<string, ExportedSection>
local function byName(sections)
    local by_name = {}
    for _i, section in ipairs(sections) do
        by_name[section.name] = section
    end
    return by_name
end

---Brings back Comfort's settings and colours, the type of new books, and the looks. A setting that the export has replaces the present
---one. A look, which is a KOReader profile, is only added if there is none of that name.
---@param ui ReaderUI
---@param path string  the export's folder
local function restoreSettings(ui, path)
    local by_name = byName(Plain.read(Books.text(path .. "/settings.txt")))
    for key, value in pairs((by_name["comfort settings"] or { settings = {} }).settings) do
        Kit.set(key, value)
    end
    Palette.reload()
    if by_name["new books"] then
        local ledger = Kit.get("type_ledger", {})
        reapplyType(G_reader_settings, by_name["new books"].settings, ledger)
        Kit.set("type_ledger", next(ledger) and ledger or nil)
    end
    local profiles = ui.profiles and ui.profiles.data
    for name, section in pairs(by_name) do
        local look = name:match("^look (.*)$") -- "look evening" gives "evening"
        if look and profiles and not profiles[look] then
            Ledger.profile(look, nil) -- nil: there was none, so leaving Comfort deletes it again
            profiles[look] = section.settings
            ui.profiles.updated = true
        end
    end
    if ui.profiles and ui.profiles.updated then
        ui.profiles:onFlushSettings()
    end
end

---Goes through the books of an export while no book is open. Restores what each had from Comfort, and looks for the one that was open.
---@param ui ReaderUI      the reader that was just closed; its book's settings can still be read
---@param path string      the export's folder
---@param file string      the file of the book that was open
---@param title? string    its title
---@return ExportedSection[]? open_book  what the export has about that book; nil if it isn't in there
---@return number restored  how many books are as they were with Comfort
local function restoreBooks(ui, path, file, title)
    local open_book, restored = nil, 0
    for name, book_path in Books.entries(path .. "/books") do
        if name:find("%.txt$") then -- "Moby Dick.txt", not "Moby Dick.html"
            local sections = Plain.read(Books.text(book_path))
            local facts = sections[1] and sections[1].facts or {}
            local same_file = facts.file == file
                or facts.fingerprint and facts.fingerprint == ui.doc_settings:readSetting("partial_md5_checksum")
            -- the same file counts most; without one, another copy with the same title will do
            if same_file or not open_book and title and facts.title == title then
                open_book = sections
            end
            local book_file = same_file and file or facts.file
            local ok, done = Kit.try("data", restoreClosedBook, book_file or "", sections, byName(sections))
            restored = restored + (ok and done and 1 or 0)
        end
    end
    return open_book, restored
end

---What the reader is told at the end.
---@param restored number  how many books are as they were with Comfort
---@param in_export boolean  whether the open book is in the export; if not, the rest isn't used
---@param ok boolean       whether adding its highlights worked
---@param added any        how many were added, or what went wrong
---@param lost? number     how many have no certain place
---@param path string      the export's folder
---@return string
local function reportText(restored, in_export, ok, added, lost, path)
    local text =
        T(_("Your settings, colours and looks are back, and %1 books are as they were with Comfort."), restored)
    if in_export then
        local about_this_book = ok
                and T(_("This book: %1 highlights, notes and bookmarks were missing and are back."), added)
            or tostring(added)
        text = text .. "\n\n" .. about_this_book
        if ok and lost > 0 then
            text = text .. " " .. T(_("%1 have no certain place here. You'll find them in %2/books."), lost, path)
        end
    end
    return text .. "\n\n" .. _("Highlights missing in another book? Open it and do this again.")
end

---Brings back an export, and says how it went. The settings come first. Then the open book is closed, so that every book's settings can
---be changed on disk; it opens again, and gets the highlights it lacks.
---@param ui ReaderUI  the open book's; it is closed by this call, so don't use it afterwards
---@param path string  the export's folder, from Import.found
function Import.run(ui, path)
    ui:saveSettings()
    local file = ui.document.file
    local title = (ui.doc_props or {}).title or (ui.doc_props or {}).display_title
    local open_book, restored
    restoreSettings(ui, path)
    ui:reloadDocument(
        function()
            open_book, restored = restoreBooks(ui, path, file, title)
        end,
        nil,
        function()
            UIManager:nextTick(function() -- when the page is on the screen
                local new_ui = require("apps/reader/readerui").instance
                local ok, added, lost = true, 0, 0
                if open_book and new_ui then
                    ok, added, lost = Kit.try("data", addMissing, new_ui, open_book)
                end
                local text = reportText(restored, open_book ~= nil, ok, added, lost, path)
                UIManager:show(require("ui/widget/infomessage"):new({ text = text }))
            end)
        end
    )
end

---Asks which export to bring back, for the button in Comfort's menu. Offers the six newest, or says where to put one if there are none.
---@param ui ReaderUI
---@return nil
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
                    Kit.try("data", Import.run, ui, list[i].path)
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

---After a fresh install: offers to bring back the newest export, if there is one. The caller sees to it that this happens once.
---@param ui ReaderUI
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
            ok_callback = function() Kit.try("data", Import.run, ui, last.path) end,
        }))
    end
end

return Import
