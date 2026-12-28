-- Export: everything you made with Comfort, and every highlight, note and bookmark, as files that need no KOReader to read.
--
--   comfort-export/2026-12-28 09.30/
--       READ ME.txt             what this is, and how to use it by hand
--       settings.txt            Comfort's settings, colours, looks, defaults for new books
--       books/<title>.txt       one book: each highlight with its colour, note, place, and the words before and after it
--       books/<title>.html      the same, in colour, for any browser
--       originals/<title>.lua   KOReader's own file for that book, as it was
--
-- The .txt files are what comfort_import.lua reads. Their format is in comfort_plain.lua. It may gain facts and sections, but
-- none is ever renamed, removed or given another meaning: an export made years ago has to be readable.
local Kit = require("src/shared/comfort_kit")
local Books = require("src/utils/comfort_books")
local Palette = require("src/modules/marks/comfort_palette")
local Plain = require("src/utils/comfort_plain")
local DataStorage = require("datastorage")
local Trapper = require("ui/trapper")
local JSON = require("rapidjson")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local T = ffiUtil.template
local _ = require("gettext")
local N_ = _.ngettext

---What KOReader keeps for one highlight or bookmark, as far as Comfort uses it. A position is an xpointer (a string) in books that
---flow (EPUB), and a table with a page number and coordinates in books with fixed pages (PDF).
---@class Annotation
---@field page string|number        where it is: an xpointer, or a page number in books with fixed pages
---@field pos0? string|table        where a highlight starts; missing on bookmarks
---@field pos1? string|table        where a highlight ends; missing on bookmarks
---@field drawer? string            how a highlight is drawn, such as "lighten"; missing on bookmarks, which tells the two apart
---@field color? string             a highlight's colour, by KOReader's name for it
---@field comfort_color? string     a bookmark's colour, by KOReader's name for it; only Comfort writes this
---@field text? string              the marked words, or KOReader's description of a bookmark
---@field note? string
---@field chapter? string
---@field pageno? number
---@field datetime? string          when it was made
---@field datetime_updated? string  when it was last changed

---One highlight or bookmark, ready for the HTML page.
---@class ShownAnnotation
---@field annotation Annotation
---@field before? string  the words before it
---@field after? string   the words after it
---@field code? string    the shade of its colour, such as "#FF70B8"
---@field name? string    the reader's name for its colour

---What the names and headings of a book's files are made of.
---@class BookSummary
---@field title string
---@field authors? string  one per line
---@field items number     how many highlights and bookmarks it has

---What an export did.
---@class ExportResult
---@field folder string      where the files are
---@field books number       how many books are in it
---@field highlights number  how many highlights, notes and bookmarks
---@field unread string[]    titles of books with a highlight or bookmark whose surrounding words couldn't be read

---@class Export
---@field NOTICE string  the remark that opens every .txt file
local Export = {}
local WORDS_AROUND = 40 -- how many words to copy before a highlight, and after it, in a book that flows
local BYTES_AROUND = 250 -- the same for a book with fixed pages, in bytes
Export.NOTICE = "# Comfort export, format 1. Plain text, UTF-8. READ ME.txt says how to read it."

---The folder that holds all exports. It may not exist yet.
---@return string path
function Export.folder() return DataStorage:getFullDataDir() .. "/comfort-export" end

-- What Comfort's settings mean, written above each. A setting that isn't here is exported all the same, under its own name.
local MEANING = {
    palette = "Highlight colours: their order, names, shades, and which ones the bars show",
    mark_style = "Shape of bookmarks",
    mark_color = "Colour of a new bookmark",
    last_color = "Last highlight colour used",
    pin_place = "Where the return button sits",
    scrub_swipe = "Swiping up from the bottom opens the scrubber",
    scrub_grid = "Pages on the scrubber's grid",
    dict_justify = "Dictionary text has straight edges",
    dict_all = "The dictionary sheet shows all dictionaries",
    dict_names = "Dictionary names",
    recent = "Words you searched for lately",
    whole = "Search: whole words",
    case = "Search: capitals matter",
    type_shown = "Settings shown on the Type tab",
    type_tab = "Tab that Looks and type opened with last",
    type_wait = "Type waits for Apply",
    looks = "Looks: what a KOReader profile can't hold",
    font_cards = "Which card you chose for a font",
}
-- Settings that are left out: bookkeeping that means nothing outside this device.
local PRIVATE = {
    before = true,
    edition = true,
    first_run_done = true,
    leave_books = true,
    leave_later = true,
    type_books = true,
    type_ledger = true,
    type_profiles = true,
}

---The keys of a table in alphabetical order, so that two exports of the same data are the same text.
local function sorted(map)
    local keys = {}
    for key in pairs(map) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(one, other) return tostring(one) < tostring(other) end)
    return keys
end

-- ---- the words around a place ----------------------------------------------------
-- They are how a highlight is found again in another copy or edition of the book, where its position means nothing.

---The words before and after a passage in a book that flows.
---@param document Document
---@param from any       where the passage starts; anything but an xpointer of this book gives no words
---@param to string      where it ends
---@return string? before, string? after  nil if the book doesn't have these positions, because its file was replaced
local function wordsAroundPassage(document, from, to)
    if type(from) ~= "string" or not document:isXPointerInDocument(from) or not document:isXPointerInDocument(to) then
        return
    end
    -- walk outwards a word at a time; at the beginning or end of the book, stay there
    local start, finish = from, to
    for _i = 1, WORDS_AROUND do
        start = document:getPrevVisibleWordStart(start) or start
        finish = document:getNextVisibleWordEnd(finish) or finish
    end
    return document:getTextFromXPointers(start, from), document:getTextFromXPointers(to, finish)
end

---The words before and after a highlight in a book with fixed pages. For a bookmark: nil, and the first words of its page.
---@param document Document
---@param page number
---@param annotation Annotation
---@return string? before, string? after  both nil if the highlight's text isn't on the page as KOReader reads it
local function wordsAroundOnPage(document, page, annotation)
    -- the words of the page in reading order, with one space between them; the highlight's text is brought into the same form
    local words = {}
    for _i, line in ipairs(document:getPageTextBoxes(page) or {}) do
        for _j, box in ipairs(line) do
            words[#words + 1] = box.word
        end
    end
    local page_text = table.concat(words, " ")
    -- any run of spaces and line breaks: "one \n two" gives "one two"
    local highlight_text = (annotation.text or ""):gsub("%s+", " ")
    local first, last = page_text:find(highlight_text, 1, true)
    -- fixUtf8 drops what is left of a letter that the cut went through
    if first and annotation.drawer then
        return util.fixUtf8(page_text:sub(math.max(1, first - BYTES_AROUND), first - 1), ""),
            util.fixUtf8(page_text:sub(last + 1, last + BYTES_AROUND), "")
    end
    return nil, not annotation.drawer and util.fixUtf8(page_text:sub(1, BYTES_AROUND), "") or nil
end

---The words before and after a highlight or bookmark.
---@param document Document
---@param annotation Annotation
---@return string? before, string? after  nil where they can't be read
local function wordsAround(document, annotation)
    local from, to = annotation.pos0 or annotation.page, annotation.pos1 or annotation.pos0 or annotation.page
    if document.isXPointerInDocument then -- only books that flow have this function
        return wordsAroundPassage(document, from, to)
    end
    return wordsAroundOnPage(document, type(from) == "table" and from.page or annotation.page, annotation)
end

---A position as one line of text: an xpointer or page number as it is, a position on a fixed page as JSON.
local function positionAsText(position)
    return type(position) == "table" and JSON.encode(position, { sort_keys = true }) or position
end

-- ---- one book ------------------------------------------------------------------------

-- What belongs to a book's type besides KOReader's "copt_…" settings, by KOReader's names.
local TYPE_SETTINGS = {
    font_face = true,
    css = true,
    style_tweaks = true,
    hyphenation = true,
    text_lang = true,
    floating_punctuation = true,
}

-- ============================================================================
-- CORE: What an export says about a book, and about each highlight in it
--
-- To export something more, add a fact here: { "its name", value }. A fact without a value is left out of the file.
-- Never rename or remove one, and never use a name for something else: comfort_import.lua reads these names, and old exports have them.
-- ============================================================================

---The first section of a book's file: which book this is, and how far it was read.
---@param path string  the book's file
---@param data table   the book's settings, as KOReader stores them
---@return table section  for Plain.write
local function bookSection(path, data)
    local props = data.doc_props or {}
    return {
        "book",
        Export.NOTICE,
        -- without a title, the file's name without its folder and ending: "/books/Moby Dick.epub" gives "Moby Dick"
        { "title", props.title or path:match("([^/]*)%.[^.]*$") },
        { "authors", props.authors },
        { "series", props.series },
        { "language", props.language },
        { "identifiers", props.identifiers },
        { "file", path },
        { "fingerprint", data.partial_md5_checksum },
        { "pages", data.doc_pages },
        { "read", data.percent_finished and ("%.1f%%"):format(data.percent_finished * 100) },
        { "status", data.summary and data.summary.status },
        { "rating", data.summary and data.summary.rating },
        { "review", data.summary and data.summary.note },
    }
end

---The section of one highlight or bookmark.
---@param ui ReaderUI
---@param heading string  "highlight 3" or "bookmark 1"
---@param annotation Annotation
---@param pages? number   how many pages the book has
---@param before? string  the words before it
---@param after? string   the words after it
---@return table section          for Plain.write
---@return ShownAnnotation shown  the same for the HTML page
local function annotationSection(ui, heading, annotation, pages, before, after)
    local slot = annotation.drawer and annotation.color or annotation.comfort_color
    local color_name = slot and Palette.name(ui.highlight, slot)
    local color_code = slot and Palette.code(ui.highlight, slot)
    local section = {
        heading,
        { "colour", color_name },
        { "colour code", color_code },
        { "KOReader colour", slot },
        { "drawn as", annotation.drawer },
        { "chapter", annotation.chapter },
        {
            "page",
            annotation.pageno and pages and T("%1 of %2", annotation.pageno, pages) or annotation.pageno,
        },
        { "date", annotation.datetime },
        { "changed", annotation.datetime_updated },
        { "before", before },
        { "text", annotation.text },
        { "after", after },
        { "note", annotation.note },
        { "start", positionAsText(annotation.pos0 or annotation.page) },
        { "end", positionAsText(annotation.pos1) },
    }
    return section, { annotation = annotation, before = before, after = after, code = color_code, name = color_name }
end

---Adds the sections about a book's type: its settings, what Comfort changed of them, and its look.
---@param sections table[]
---@param data table  the book's settings
local function addTypeSections(sections, data)
    local type_section = { "type", "# How this book is set, in KOReader's own names and values" }
    for _i, key in ipairs(sorted(data)) do
        if tostring(key):sub(1, 5) == "copt_" or TYPE_SETTINGS[key] then
            type_section[#type_section + 1] = { key, data[key], json = true }
        end
    end
    sections[#sections + 1] = type_section
    if data.comfort_ledger then
        local changed = { "changed with Comfort", "# was = before Comfort changed it, now = what Comfort made of it" }
        for _i, key in ipairs(sorted(data.comfort_ledger)) do
            changed[#changed + 1] = { key, data.comfort_ledger[key], json = true }
        end
        sections[#sections + 1] = changed
    end
    if data.comfort_look then
        sections[#sections + 1] = { "look", { "comfort_look", data.comfort_look, json = true } }
    end
end

---Everything the export says about one book. Opens the book, if it is there, to read the words around each highlight.
---@param ui ReaderUI
---@param path string  the book's file
---@param data table   the book's settings, as KOReader stores them
---@return table[] sections         for Plain.write
---@return ShownAnnotation[] shown  its highlights and bookmarks, for the HTML page
---@return BookSummary summary
local function describeBook(ui, path, data)
    local sections = { bookSection(path, data) }
    local annotations = data.annotations or {}
    -- { before, after } for each annotation, empty where they can't be read; nil or false if the book can't be opened or has none
    local words = #annotations > 0
        and Books.withDocument(ui, path, data, function(document)
            local found = {}
            for index, annotation in ipairs(annotations) do
                local ok, before, after = pcall(wordsAround, document, annotation)
                found[index] = ok and { before, after } or {}
            end
            return found
        end)
    local highlights, bookmarks = 0, 0
    local shown = {}
    for index, annotation in ipairs(annotations) do
        local heading
        if annotation.drawer then
            highlights = highlights + 1
            heading = "highlight " .. highlights
        else
            bookmarks = bookmarks + 1
            heading = "bookmark " .. bookmarks
        end
        local before, after = unpack(words and words[index] or {}, 1, 2)
        local section, for_html = annotationSection(ui, heading, annotation, data.doc_pages, before, after)
        sections[#sections + 1] = section
        shown[index] = for_html
    end
    addTypeSections(sections, data)
    local title = sections[1][3][2] -- the first fact of the first section
    return sections, shown, { title = title, authors = (data.doc_props or {}).authors, items = #annotations }
end

---The page for a browser: each highlight in its colour, with its note and the words around it.
---@param summary BookSummary
---@param shown ShownAnnotation[]
---@return string html
local function buildHtml(summary, shown)
    local escape = util.htmlEscape
    ---Text for a page, with its line breaks. The brackets keep only gsub's first result.
    local function lines(text) return (escape(text or ""):gsub("\n", "<br>")) end
    local html = {
        '<!DOCTYPE html>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width">\n<title>'
            .. escape(summary.title)
            .. "</title>\n<style>body{max-width:38em;margin:3em auto;padding:0 1em;font:1.05em/1.55 Georgia,serif;color:#111}"
            .. "article{margin:0 0 2.2em}small{color:#666;font-family:sans-serif}.a{color:#888}mark{color:#111;padding:.1em 0}"
            .. "blockquote{margin:.6em 0 0;padding-left:1em;border-left:3px solid #ccc}</style>",
        "<h1>" .. escape(summary.title) .. "</h1>\n<p>" .. lines(summary.authors) .. "</p>",
    }
    for _i, item in ipairs(shown) do
        local annotation = item.annotation
        -- the small line above it: colour, chapter, page and date, those it has
        local facts = {}
        for _j, fact in ipairs({
            item.name or "",
            annotation.chapter or "",
            annotation.pageno and T(_("page %1"), annotation.pageno) or "",
            annotation.datetime or "",
        }) do
            if fact ~= "" then
                facts[#facts + 1] = escape(fact)
            end
        end
        -- the words before, the highlight itself, the words after; a bookmark shows a flag (&#9873;) in place of its text
        html[#html + 1] = "<article><small>"
            .. (annotation.drawer and "" or "&#9873; ")
            .. table.concat(facts, " · ")
            .. '</small><br><span class="a">'
            .. lines(item.before)
            .. '</span> <mark style="background:'
            .. (item.code or "#ddd")
            .. '">'
            .. (annotation.drawer and lines(annotation.text) or "&#9873;")
            .. '</mark> <span class="a">'
            .. lines(item.after)
            .. "</span>"
            .. (annotation.note and "<blockquote>" .. lines(annotation.note) .. "</blockquote>" or "")
            .. "</article>"
    end
    return table.concat(html, "\n") .. "\n"
end

-- ---- the settings -----------------------------------------------------------------------

---What settings.txt says: Comfort's settings, colours and looks, and what new books start with.
---@param ui ReaderUI
---@return table[] sections  for Plain.write
local function describeSettings(ui)
    local highlight_module, comfort = ui.highlight, G_reader_settings:readSetting("comfort") or {}
    local sections = {
        {
            "export",
            Export.NOTICE,
            { "made", os.date("%Y-%m-%d %H:%M:%S") },
            { "Comfort", Kit.edition.id .. " " .. Kit.edition.version },
            { "KOReader", (require("version"):getCurrentRevision()) },
        },
    }
    local colors =
        { "highlight colours", "# KOReader's name for the colour: your name, its shade, and whether the bars show it" }
    for _i, color in ipairs(Palette.list) do
        colors[#colors + 1] = {
            color.slot,
            table.concat({
                Palette.name(highlight_module, color.slot),
                Palette.code(highlight_module, color.slot) or "",
                color.shown and "shown" or "not shown",
            }, ", "),
        }
    end
    sections[2] = colors
    local own_settings = { "comfort settings" }
    for _i, key in ipairs(sorted(comfort)) do
        if not PRIVATE[key] then
            own_settings[#own_settings + 1] = MEANING[key] and "# " .. MEANING[key]
            own_settings[#own_settings + 1] = { key, comfort[key], json = true }
        end
    end
    sections[3] = own_settings
    if comfort.type_ledger then
        local changed = { "new books", "# What every new book starts with, as far as Comfort changed it" }
        for _i, key in ipairs(sorted(comfort.type_ledger)) do
            changed[#changed + 1] = { key, comfort.type_ledger[key], json = true }
        end
        sections[#sections + 1] = changed
    end
    local profiles = ui.profiles and ui.profiles.data or {}
    for _i, name in ipairs(sorted(comfort.type_profiles or {})) do
        if profiles[name] then
            local look = { "look " .. name, "# A KOReader profile" }
            for _j, key in ipairs(sorted(profiles[name])) do
                look[#look + 1] = { key, profiles[name][key], json = true }
            end
            sections[#sections + 1] = look
        end
    end
    return sections
end

-- The text of READ ME.txt. It is written for somebody who has neither Comfort nor KOReader.
local README = [[
COMFORT EXPORT

This folder is yours. It needs no KOReader, no Comfort and no internet. Copy it anywhere.

  books/       One book, two files.
               .html  Your highlights in their colours, notes and bookmarks. Open it in any browser.
               .txt   The same and more, as plain text. This is the one to keep.
  settings.txt Comfort's settings, your colours and your looks.
  originals/   KOReader's own file for each book, as it was on the day of this export.


READING THE .TXT FILES

  # a remark
  [highlight 3]                 a new thing begins
  colour: Feeling               your name for the colour
  colour code: #FF70B8          the shade itself, as every program understands it
  KOReader colour: purple       what KOReader calls it
  before: the words before it
  text: the words you marked
  after: the words after it
  note: what you wrote
      and its next line, indented by four spaces
  start: /body/DocFragment[14]/body/section/p[2]/text().501
  setting = 24                  a setting; its value is JSON


BRINGING IT BACK

With Comfort: copy this folder to koreader/comfort-export/, open a book, then
KOReader's menu > Tools > More tools > Comfort > Your data > Bring back an export.
Comfort is at https://github.com/jspbach/comfort.koplugin

Without Comfort, one book: with KOReader closed, copy its file from originals/ to the book's .sdr folder, as
metadata.epub.lua (or .pdf.lua, …). It works for the same copy of the book.

Without either, in another edition or another program: search the book for "text". If it's there more than once, the right
one has "before" in front of it and "after" behind it. That is all a script needs, and it survives new versions, new
editions, new devices and new apps. "start" and "end" are exact, but only for the same file.


THE PROMISE

This is format 1. Later versions may add to it. They won't rename or remove anything, and Comfort will always read it.
]]

-- ---- making it ------------------------------------------------------------------------------

---The name of a book's files, without an ending: "Title - Author".
---@param summary BookSummary
---@param used table<string, number>  how often each name was given out in this export; this call is added
---@return string name  the second book of the same name gets " (2)"
local function fileName(summary, used)
    -- of several authors, who come one per line, the first: "Neil Gaiman\nTerry Pratchett" gives "Neil Gaiman et al."
    local name = summary.title .. (summary.authors and " - " .. summary.authors:gsub("\n.*", " et al.") or "")
    -- Characters that a file system may refuse become spaces: "Who? What/Why" gives "Who What Why". Then runs of spaces become
    -- one, the name is cut to 90 bytes, and spaces and dots at its end go, which Windows doesn't allow: "Wait..." gives "Wait".
    name = util.fixUtf8(name:gsub('[%c/\\:*?"<>|]', " "):gsub("%s+", " "):sub(1, 90), ""):gsub("[ .]+$", "")
    name = name == "" and "Untitled" or name
    local key = name:lower() -- some file systems take "Emma" and "EMMA" for the same file
    used[key] = (used[key] or 0) + 1
    local count = used[key]
    return count > 1 and name .. " (" .. count .. ")" or name
end

-- ============================================================================
-- CORE: Which books are exported
--
-- A book is in if it has a highlight or bookmark, or if Comfort wrote something into its settings. To export more books, or fewer,
-- change `wanted`.
-- ============================================================================

---Finds the settings file of every book worth exporting. KOReader may have several for one book: the newest counts.
---@param ui ReaderUI
---@return table<string, { path: string, date: number }> newest  by the book's own file; `path` is its settings file
local function findBooks(ui)
    local newest = {}
    for _i, path in ipairs((Books.files(Books.known(ui)))) do
        local name = path:match("[^/]*$") -- without the folder: "a/b.lua" gives "b.lua"
        -- "metadata.epub.lua", but not its safety copy "metadata.epub.lua.old"; in KOReader's old history folder any name will do
        if name:find("^metadata%..*%.lua$") or path:find("/history/", 1, true) then
            local data = Books.data(path)
            local date = lfs.attributes(path, "modification")
            local wanted = data
                and data.doc_path
                and (data.annotations and #data.annotations > 0 or Books.text(path):find("comfort_", 1, true))
            if wanted and (not newest[data.doc_path] or newest[data.doc_path].date < date) then
                newest[data.doc_path] = { path = path, date = date }
            end
        end
    end
    return newest
end

---Writes a new export: settings.txt, READ ME.txt, and the files of every book.
---Call it inside Trapper:wrap: it says which book it is at, and the reader can tap to stop it.
---Saves the open book's settings first. Raises an error if a file can't be written; what was written so far then stays.
---@param ui ReaderUI
---@return ExportResult? result  nil if the reader stopped it; its folder is then deleted
function Export.run(ui)
    ui:saveSettings() -- the newest highlights may be in memory only
    local folder = Export.folder() .. "/" .. os.date("%Y-%m-%d %H.%M")
    if lfs.attributes(folder) then -- a second export within the same minute
        folder = folder .. os.date(".%S")
    end
    for _i, name in ipairs({ "books", "originals" }) do
        util.makePath(folder .. "/" .. name)
    end
    ---Writes one file of the export.
    local function write(name, text) assert(util.writeToFile(text, folder .. "/" .. name, true)) end
    write("READ ME.txt", README)
    write("settings.txt", Plain.write(describeSettings(ui)))

    Trapper:info(_("Looking for your books…"))
    local newest = findBooks(ui)
    local files = sorted(newest)
    local result, used_names = { folder = folder, books = #files, highlights = 0, unread = {} }, {}
    for index, file in ipairs(files) do
        local go_on =
            Trapper:info(T(_("Copying your highlights and notes…\nBook %1 of %2. Tap to stop."), index, #files))
        if not go_on then
            ffiUtil.purgeDir(folder)
            Trapper:clear()
            return
        end
        -- the book's two files, and KOReader's own
        local data = Books.data(newest[file].path)
        local sections, shown, summary = describeBook(ui, file, data)
        local name = fileName(summary, used_names)
        write("books/" .. name .. ".txt", Plain.write(sections))
        if #shown > 0 then
            write("books/" .. name .. ".html", buildHtml(summary, shown))
        end
        ffiUtil.copyFile(newest[file].path, folder .. "/originals/" .. name .. ".lua")
        result.highlights = result.highlights + summary.items
        -- one highlight without the words around it is enough to name the book in the report
        for _j, item in ipairs(shown) do
            if not item.before and not item.after then
                result.unread[#result.unread + 1] = summary.title
                break
            end
        end
        collectgarbage() -- a book that was opened for its words takes much memory
    end
    Trapper:clear()
    return result
end

---Makes an export and says how it went, for the button in Comfort's menu. Says nothing if the reader stopped it.
---@param ui ReaderUI
function Export.show(ui)
    Trapper:wrap(function()
        local ok, result = Kit.try("data", Export.run, ui)
        if ok and not result then
            return
        end
        local text = not ok and T(_("The export stopped: %1"), result)
            or T(_("Copied: %1, and your settings. They are in\n\n%2"), Export.sum(result), result.folder)
                .. Export.unread(result)
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new({ text = text }))
    end)
end

---How much was copied: "12 highlights, notes and bookmarks from 3 books", in the reader's language.
---@param result ExportResult
---@return string
function Export.sum(result)
    return T(
        N_("1 highlight, note or bookmark", "%1 highlights, notes and bookmarks", result.highlights),
        result.highlights
    ) .. " " .. T(N_("from 1 book", "from %1 books", result.books), result.books)
end

---What to say about books whose words couldn't be read.
---@param result ExportResult
---@return string text  begins with an empty line, to follow another text; "" if there is nothing to say
function Export.unread(result)
    return #result.unread == 0 and ""
        or "\n\n"
            .. T(
                _("These books aren't here, or have changed, so some highlights come without the words around them: %1"),
                table.concat(result.unread, ", ")
            )
end

return Export
