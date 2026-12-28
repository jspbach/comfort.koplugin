-- Export: everything you made with Comfort, and every highlight, note and bookmark, as files that need no KOReader to read.
--
--   comfort-export/2026-12-28 09.30/
--       READ ME.txt             what this is, and how to use it by hand
--       settings.txt            Comfort's settings, colours, looks, defaults for new books
--       books/<title>.txt       one book: each highlight with its colour, note, place, and the words before and after it
--       books/<title>.html      the same, in colour, for any browser
--       originals/<title>.lua   KOReader's own file for that book, as it was
--
-- The .txt files are what comfort_import.lua reads. Their format is in comfort_plain.lua, and is never to be broken.
local K = require("comfort_kit")
local Books = require("comfort_books")
local Palette = require("comfort_palette")
local Plain = require("comfort_plain")
local DataStorage = require("datastorage")
local Trapper = require("ui/trapper")
local JSON = require("rapidjson")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local T = ffiUtil.template
local _ = require("gettext")
local N_ = _.ngettext

local Export = {}
local WORDS = 40 -- before and after a highlight
Export.NOTICE = "# Comfort export, format 1. Plain text, UTF-8. READ ME.txt says how to read it."

function Export.folder() return DataStorage:getFullDataDir() .. "/comfort-export" end

-- Comfort's settings in words. What isn't here is exported all the same, under its own name.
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
-- Bookkeeping that means nothing outside this device.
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

local function sorted(map)
    local keys = {}
    for key in pairs(map) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

-- ---- the words around a place ----------------------------------------------------

local function around(document, annotation)
    local from, to = annotation.pos0 or annotation.page, annotation.pos1 or annotation.pos0 or annotation.page
    if document.isXPointerInDocument then
        if
            type(from) ~= "string"
            or not document:isXPointerInDocument(from)
            or not document:isXPointerInDocument(to)
        then
            return
        end
        local start, finish = from, to
        for _i = 1, WORDS do
            start = document:getPrevVisibleWordStart(start) or start
            finish = document:getNextVisibleWordEnd(finish) or finish
        end
        return document:getTextFromXPointers(start, from), document:getTextFromXPointers(to, finish)
    end
    -- PDF and the like: the words of the page, in order
    local page = type(from) == "table" and from.page or annotation.page
    local words = {}
    for _i, line in ipairs(document:getPageTextBoxes(page) or {}) do
        for _j, box in ipairs(line) do
            words[#words + 1] = box.word
        end
    end
    local all, text = table.concat(words, " "), (annotation.text or ""):gsub("%s+", " ")
    local first, last = all:find(text, 1, true)
    if first and annotation.drawer then
        return util.fixUtf8(all:sub(math.max(1, first - 250), first - 1), ""),
            util.fixUtf8(all:sub(last + 1, last + 250), "")
    end
    return nil, not annotation.drawer and util.fixUtf8(all:sub(1, 250), "") or nil
end

local function place(position)
    return type(position) == "table" and JSON.encode(position, { sort_keys = true }) or position
end

-- ---- one book ------------------------------------------------------------------------

local TYPE = {
    font_face = true,
    css = true,
    style_tweaks = true,
    hyphenation = true,
    text_lang = true,
    floating_punctuation = true,
}

local function book(ui, path, data)
    local props = data.doc_props or {}
    local pages, hl = data.doc_pages, ui.highlight
    local sections = {
        {
            "book",
            Export.NOTICE,
            { "title", props.title or path:match("([^/]*)%.[^.]*$") },
            { "authors", props.authors },
            { "series", props.series },
            { "language", props.language },
            { "identifiers", props.identifiers },
            { "file", path },
            { "fingerprint", data.partial_md5_checksum },
            { "pages", pages },
            { "read", data.percent_finished and ("%.1f%%"):format(data.percent_finished * 100) },
            { "status", data.summary and data.summary.status },
            { "rating", data.summary and data.summary.rating },
            { "review", data.summary and data.summary.note },
        },
    }
    local items = data.annotations or {}
    local words = #items > 0
        and Books.withDocument(ui, path, data, function(document)
            local found = {}
            for i, annotation in ipairs(items) do
                local ok, before, after = pcall(around, document, annotation)
                found[i] = ok and { before, after } or {}
            end
            return found
        end)
    local highlights, bookmarks = 0, 0
    local shown = {}
    for i, annotation in ipairs(items) do
        local slot = annotation.drawer and annotation.color or annotation.comfort_color
        if annotation.drawer then
            highlights = highlights + 1
        else
            bookmarks = bookmarks + 1
        end
        local before, after = unpack(words and words[i] or {}, 1, 2)
        local code = slot and Palette.code(hl, slot)
        local section = {
            annotation.drawer and "highlight " .. highlights or "bookmark " .. bookmarks,
            { "colour", slot and Palette.name(hl, slot) },
            { "colour code", code },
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
            { "start", place(annotation.pos0 or annotation.page) },
            { "end", place(annotation.pos1) },
        }
        sections[#sections + 1] = section
        shown[i] = { annotation = annotation, before = before, after = after, code = code, name = section[2][2] }
    end
    local type_section = { "type", "# How this book is set, in KOReader's own names and values" }
    for _i, key in ipairs(sorted(data)) do
        if tostring(key):sub(1, 5) == "copt_" or TYPE[key] then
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
    return sections, shown, { title = sections[1][3][2], authors = props.authors, items = #items }
end

local function page(about, shown)
    local escape = util.htmlEscape
    local function lines(text) return (escape(text or ""):gsub("\n", "<br>")) end
    local out = {
        '<!DOCTYPE html>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width">\n<title>'
            .. escape(about.title)
            .. "</title>\n<style>body{max-width:38em;margin:3em auto;padding:0 1em;font:1.05em/1.55 Georgia,serif;color:#111}"
            .. "article{margin:0 0 2.2em}small{color:#666;font-family:sans-serif}.a{color:#888}mark{color:#111;padding:.1em 0}"
            .. "blockquote{margin:.6em 0 0;padding-left:1em;border-left:3px solid #ccc}</style>",
        "<h1>" .. escape(about.title) .. "</h1>\n<p>" .. lines(about.authors) .. "</p>",
    }
    for _i, item in ipairs(shown) do
        local a = item.annotation
        local facts = {}
        for _j, fact in ipairs({
            item.name or "",
            a.chapter or "",
            a.pageno and T(_("page %1"), a.pageno) or "",
            a.datetime or "",
        }) do
            if fact ~= "" then
                facts[#facts + 1] = escape(fact)
            end
        end
        out[#out + 1] = "<article><small>"
            .. (a.drawer and "" or "&#9873; ")
            .. table.concat(facts, " · ")
            .. '</small><br><span class="a">'
            .. lines(item.before)
            .. '</span> <mark style="background:'
            .. (item.code or "#ddd")
            .. '">'
            .. (a.drawer and lines(a.text) or "&#9873;")
            .. '</mark> <span class="a">'
            .. lines(item.after)
            .. "</span>"
            .. (a.note and "<blockquote>" .. lines(a.note) .. "</blockquote>" or "")
            .. "</article>"
    end
    return table.concat(out, "\n") .. "\n"
end

-- ---- the settings -----------------------------------------------------------------------

local function settings(ui)
    local hl, mine = ui.highlight, G_reader_settings:readSetting("comfort") or {}
    local sections = {
        {
            "export",
            Export.NOTICE,
            { "made", os.date("%Y-%m-%d %H:%M:%S") },
            { "Comfort", K.edition.id .. " " .. K.edition.version },
            { "KOReader", (require("version"):getCurrentRevision()) },
        },
    }
    local colors =
        { "highlight colours", "# KOReader's name for the colour: your name, its shade, and whether the bars show it" }
    for _i, p in ipairs(Palette.list) do
        colors[#colors + 1] = {
            p.slot,
            table.concat(
                { Palette.name(hl, p.slot), Palette.code(hl, p.slot) or "", p.shown and "shown" or "not shown" },
                ", "
            ),
        }
    end
    sections[2] = colors
    local own = { "comfort settings" }
    for _i, key in ipairs(sorted(mine)) do
        if not PRIVATE[key] then
            own[#own + 1] = MEANING[key] and "# " .. MEANING[key]
            own[#own + 1] = { key, mine[key], json = true }
        end
    end
    sections[3] = own
    if mine.type_ledger then
        local changed = { "new books", "# What every new book starts with, as far as Comfort changed it" }
        for _i, key in ipairs(sorted(mine.type_ledger)) do
            changed[#changed + 1] = { key, mine.type_ledger[key], json = true }
        end
        sections[#sections + 1] = changed
    end
    local profiles = ui.profiles and ui.profiles.data or {}
    for _i, name in ipairs(sorted(mine.type_profiles or {})) do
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

local function fileName(about, used)
    local name = about.title .. (about.authors and " - " .. about.authors:gsub("\n.*", " et al.") or "")
    name = util.fixUtf8(name:gsub('[%c/\\:*?"<>|]', " "):gsub("%s+", " "):sub(1, 90), ""):gsub("[ .]+$", "")
    name = name == "" and "Untitled" or name
    used[name:lower()] = (used[name:lower()] or 0) + 1
    local n = used[name:lower()]
    return n > 1 and name .. " (" .. n .. ")" or name
end

-- Write everything. Call it inside Trapper:wrap: it says which book it is at, and a tap can stop it.
-- Returns { folder, books, highlights, unread = titles whose words couldn't be read }, or nil when stopped.
function Export.run(ui)
    ui:saveSettings() -- what is in memory only
    local folder = Export.folder() .. "/" .. os.date("%Y-%m-%d %H.%M")
    if lfs.attributes(folder) then
        folder = folder .. os.date(".%S")
    end
    for _i, name in ipairs({ "books", "originals" }) do
        util.makePath(folder .. "/" .. name)
    end
    local function write(name, text) assert(util.writeToFile(text, folder .. "/" .. name, true)) end
    write("READ ME.txt", README)
    write("settings.txt", Plain.write(settings(ui)))

    Trapper:info(_("Looking for your books…"))
    local newest = {}
    for _i, path in ipairs((Books.files(Books.known(ui)))) do
        local name = path:match("[^/]*$")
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
    local list = sorted(newest)
    local result, used = { folder = folder, books = #list, highlights = 0, unread = {} }, {}
    for i, file in ipairs(list) do
        local go = Trapper:info(T(_("Copying your highlights and notes…\nBook %1 of %2. Tap to stop."), i, #list))
        if not go then
            ffiUtil.purgeDir(folder)
            Trapper:clear()
            return
        end
        local data = Books.data(newest[file].path)
        local sections, shown, about = book(ui, file, data)
        local name = fileName(about, used)
        write("books/" .. name .. ".txt", Plain.write(sections))
        if #shown > 0 then
            write("books/" .. name .. ".html", page(about, shown))
        end
        ffiUtil.copyFile(newest[file].path, folder .. "/originals/" .. name .. ".lua")
        result.highlights = result.highlights + about.items
        for _j, item in ipairs(shown) do
            if not item.before and not item.after then
                result.unread[#result.unread + 1] = about.title
                break
            end
        end
        collectgarbage()
    end
    Trapper:clear()
    return result
end

function Export.show(ui)
    Trapper:wrap(function()
        local ok, result = K.try("data", Export.run, ui)
        if ok and not result then
            return
        end
        local text = not ok and T(_("The export stopped: %1"), result)
            or T(_("Copied: %1, and your settings. They are in\n\n%2"), Export.sum(result), result.folder)
                .. Export.unread(result)
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new({ text = text }))
    end)
end
function Export.sum(result)
    return T(
        N_("1 highlight, note or bookmark", "%1 highlights, notes and bookmarks", result.highlights),
        result.highlights
    ) .. " " .. T(N_("from 1 book", "from %1 books", result.books), result.books)
end
function Export.unread(result)
    return #result.unread == 0 and ""
        or "\n\n"
            .. T(
                _("These books aren't here, or have changed, so some highlights come without the words around them: %1"),
                table.concat(result.unread, ", ")
            )
end

return Export
