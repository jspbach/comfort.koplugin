-- After tests/uninstall.lua, on the same settings: Comfort is installed again and finds the copy.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    local Books = require("src/utils/comfort_books")
    local DocSettings = require("docsettings")
    local Import = require("src/modules/data/comfort_import")
    local Palette = require("src/modules/marks/comfort_palette")
    local util = require("util")
    local ui, ok = D.ui, D.ok
    D.w(1)
    ok("it says welcome back", D.top().ok_text == "Bring back")
    D.shot("welcome")
    ok("nothing yet", Kit.get("palette")[1].name == nil and ui.doc_settings:hasNot("comfort_ledger"))
    local worded
    for _, a in ipairs(ui.annotation.annotations) do
        worded = worded or not a.drawer and a.note == "Orange"
    end
    ok("a plain bookmark with a word", worded)
    D.tapbtn("Bring back")
    D.w(4)
    D.shot("back")
    ui = D.sync()
    local function notes() return ui.annotation.annotations end
    D.closeAll()
    ok("nothing twice", #notes() == 3, #notes())
    ok(
        "the bookmark has its colour",
        notes()[1].comfort_color == "orange" or notes()[2].comfort_color or notes()[3].comfort_color
    )
    for _, a in ipairs(notes()) do
        ok("no word in its place", a.note ~= "Orange")
    end
    ok(
        "names and shades",
        Palette.name(ui.highlight, "yellow") == "Mine" and Palette.code(ui.highlight, "yellow") == "#FFE14D"
    )
    if Kit.typographer then
        ok("the look", ui.profiles.data.evening and ui.profiles.data.evening.font_size == 24)
        ok("size here", ui.document.configurable.font_size == 24, ui.document.configurable.font_size)
        ok("size for new books", G_reader_settings:readSetting("copt_font_size") == 24)
        ok("and leaving again would work", ui.doc_settings:readSetting("comfort_ledger").copt_font_size.was == 18)
    end
    local other = DocSettings:open(D.other())
    ok("the other book", other:readSetting("copt_font_size") == 30, other:readSetting("copt_font_size"))

    -- another device: no highlights here, and positions that mean nothing
    local path = Import.found()[1].path
    local book
    for name, file in Books.entries(path .. "/books") do
        book = name:find("^Moby.*%.txt$") and file or book
    end
    local before = {}
    for i, a in ipairs(notes()) do
        before[a.page .. (a.pos1 or "")] =
            { page = a.page, pos1 = a.pos1, note = a.note, color = a.color or a.comfort_color }
    end
    local text = Books.text(book)
        :gsub("(\n[se][tn][ad]r?t?): /body[^\n]*", "%1: /body/DocFragment[3]/body/p[99]/text().7")
    text = text:gsub("February’s", "February's"):gsub("\n", "\r\n") -- and somebody's editor has been at it
    util.writeToFile(text, book)
    for i = #notes(), 1, -1 do
        table.remove(notes(), i)
    end
    Import.run(ui, path)
    D.w(4)
    ui = D.sync()
    D.shot("found")
    D.closeAll()
    ok("all found by their words", #notes() == 3, #notes())
    for i, a in ipairs(notes()) do
        local was = before[a.page .. (a.pos1 or "")]
        ok("same place " .. i, was, a.page)
        ok(
            "same note and colour " .. i,
            was and was.note == a.note and was.color == (a.color or a.comfort_color),
            a.note
        )
    end
    -- a word that is everywhere, with nothing around it: no guessing
    local start = Import.find(ui.document, { text = "whale" })
    ok("doesn't guess", start == nil, start)

    -- An export of format 1, made on 28 December 2026. Never edit it, and never delete this: Comfort promised to read it always.
    local old = debug.getinfo(1, "S").source:match("^@(.*)/") .. "/exports/1"
    local Plain, facts = require("src/utils/comfort_plain"), {}
    for _, section in ipairs(Plain.read(Books.text(old .. "/books/Moby Dick - Herman Melville.txt"))) do
        facts[section.name] = section
    end
    ok("format 1: book", facts.book.facts.title == "Moby Dick" and facts.book.facts.authors == "Herman Melville")
    local one = facts["highlight 1"].facts
    ok(
        "format 1: highlight",
        one.text == "venturous maritime life he had" and one["colour code"] == "#FFE14D",
        one.text
    )
    ok("format 1: note", one.note == "First line.\n\nThird line: with a colon.")
    ok("format 1: bookmark", facts["bookmark 1"].facts["KOReader colour"] == "orange")
    ok("format 1: type", facts.type.settings.copt_h_page_margins[2] == 36)
    for _, section in ipairs(Plain.read(Books.text(old .. "/settings.txt"))) do
        facts[section.name] = section
    end
    ok("format 1: colours", facts["comfort settings"].settings.palette[1].code == "#FFE14D")
    if Kit.typographer then
        ok("format 1: look", facts["look evening"].settings.font_size == 24)
    end
    D.done()
end
