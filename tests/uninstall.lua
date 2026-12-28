-- Uninstalling: everything put back, every trace found, the plugin gone, and an honest report.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    local DataStorage = require("datastorage")
    local DocSettings = require("docsettings")
    local Event = require("ui/event")
    local lfs = require("libs/libkoreader-lfs")
    local util = require("util")
    local ui, ok, press = D.ui, D.ok, D.press
    local settings = G_reader_settings
    local function corners() return ui.gestures.data or ui.gestures.settings_data.data end -- 2026.07 or 2026.03
    local data, dir = DataStorage:getDataDir(), Kit.dir
    ui:handleEvent(Event:new("GotoPage", 60))
    D.w(0.5)

    -- coloured bookmarks: asked about only if there are any
    local Uninstall = require("src/modules/data/comfort_uninstall")
    local other = D.other()
    io.open(other, "w"):close()
    local function asksAboutMarks()
        Uninstall.show(ui)
        D.w(0.4)
        local screen, asks = D.find("comfort_leave"), false
        for _, row in ipairs(screen.rows) do
            asks = asks or row.key == "marks"
        end
        press(D.named(screen, "Cancel"))
        return asks
    end
    local function saveBook()
        ui.annotation:onSaveSettings()
        ui.doc_settings:flush()
    end
    local function otherHas(bookmark)
        local book = DocSettings:open(other)
        book:saveSetting("annotations", { bookmark })
        book:flush()
        return DocSettings:findSidecarFile(other)
    end
    ok("no bookmark: not asked", not asksAboutMarks())
    ui.bookmark:onToggleBookmark()
    saveBook()
    ok("one here: asked", asksAboutMarks())
    ui.bookmark:onToggleBookmark()
    ok("removed a moment ago, still on disk: not asked", not asksAboutMarks())
    saveBook()
    local mark = { page = "/body", text = "in Chapter 1", comfort_color = "cyan" }
    local marked = otherHas(mark)
    ok("one in a closed book: asked", asksAboutMarks())
    os.rename(marked, marked .. ".old")
    mark.comfort_color, mark.note = nil, "comfort_color"
    otherHas(mark)
    ok("plain ones, and a coloured one in a safety copy: not asked", not asksAboutMarks())
    require("ffi/util").purgeDir(DocSettings:getSidecarDir(other))

    -- a reader who used everything
    if Kit.typographer then
        local Controls, Looks =
            require("src/modules/typographer/comfort_controls"), require("src/modules/typographer/comfort_looks")
        local set = Controls.of(ui)
        Controls.apply(set, { font_size = 24, ligatures = "rare" })
        Looks.update(set, "evening")
        Looks.update(set, Looks.DEFAULT)
    end
    Kit.set("palette", { { slot = "yellow", name = "Mine", code = "#FFE14D", shown = true } })
    local Palette = require("src/modules/marks/comfort_palette")
    Palette.reload()
    Palette.apply(ui.highlight)
    ui.bookmark:onToggleBookmark()
    D.w(0.3)
    local annotation = ui.annotation.annotations[1]
    ok("a coloured bookmark", annotation and annotation.comfort_color)
    -- two highlights: a phrase, and one that runs over two paragraphs
    local document = ui.document
    local from = document:getXPointer()
    local function add(start, n, color, note)
        local to = start
        for _ = 1, n do
            to = document:getNextVisibleWordEnd(to)
        end
        ui.annotation:addItem({
            page = start,
            pos0 = start,
            pos1 = to,
            drawer = "lighten",
            color = color,
            text = document:getTextFromXPointers(start, to),
            chapter = "Chapter",
            note = note,
        })
        return to
    end
    local next_one = add(from, 5, "yellow", "First line.\n\nThird line: with a colon.")
    add(document:getNextVisibleWordStart(next_one), 140, "purple")
    ui.link.comfort_pin = { loc = { xpointer = ui.rolling:getLastProgress() }, depth = 1 }
    corners().gesture_reader.tap_top_left_corner =
        { comfort_scrub = true, toggle_bookmark = true, settings = { order = { "comfort_scrub", "toggle_bookmark" } } }
    ui.gestures.updated = true
    util.makePath(data .. "/comfort-lessons")
    util.writeToFile("### Bitter `Bitter`\n\nMine.\n", data .. "/comfort-lessons/fonts.md")
    -- another book, closed long ago, with a safety copy; and one on a card that isn't in
    local sidecar = DocSettings:open(other)
    sidecar:saveSetting("copt_font_size", 30)
    sidecar:saveSetting("copt_line_spacing", 95)
    sidecar:saveSetting("comfort_ledger", {
        copt_font_size = { was = 17, now = 30 },
        copt_line_spacing = { was = 100, now = 120 }, -- changed by the reader since
    })
    sidecar:saveSetting("comfort_pin", { xpointer = "/body" })
    -- KOReader sets bookmarks aside when a book is opened with its other engine
    sidecar:saveSetting("annotations_paging", { { page = 3, text = "Page 3", comfort_color = "cyan" } })
    sidecar:flush()
    local file = DocSettings:findSidecarFile(other)
    require("ffi/util").copyFile(file, file .. ".old")
    lfs.touch(file .. ".old", 1700000000, 1700000000)
    Kit.set("type_books", { [other] = true, ["/mnt/card/away.epub"] = true })
    util.writeToFile("local ok, Kit = pcall(require, 'src/shared/comfort_kit')\n", data .. "/patches/9-mine.lua") -- the reader's own
    settings:flush()
    local safety = dofile(data .. "/settings.reader.lua")
    safety.style_tweaks = { comfort_rare_ligatures = true, a_blue = true }
    util.writeToFile(require("dump")(safety, nil, true), data .. "/settings.reader.lua.old", true, true)

    -- the question
    Uninstall.show(ui)
    D.w(0.5)
    D.shot("ask")
    local screen = D.find("comfort_leave")
    ok("it asks", screen)
    for _, button in ipairs(D.btns(screen)) do
        ok("help: " .. button.hint, require("src/config/comfort_help")[button.hint])
    end
    press(D.named(screen, "Cancel"))
    ok("cancel changes nothing", D.top() == ui and not Kit.gone and Kit.get("palette") and not Kit.get("leave_later"))
    Uninstall.show(ui)
    D.w(0.4)
    screen = D.find("comfort_leave")
    screen.choices.marks = false -- "As a note"
    for _ = 1, 5 do
        for _, button in ipairs(D.btns(screen)) do
            ok("on the screen", button.dimen.y + button.dimen.h <= require("device").screen:getHeight(), button.hint)
            ok("help: " .. button.hint, require("src/config/comfort_help")[button.hint])
        end
        if not D.named(screen, "Next") then
            break
        end
        press(D.named(screen, "Next"))
        D.shot("ask2")
    end
    press(D.named(screen, "Uninstall"))
    D.w(4)
    D.shot("report")
    ui = D.sync()
    local report = Uninstall.report
    for _, line in ipairs(report.did) do
        D.log("did:", line)
    end
    for _, line in ipairs(report.left) do
        D.log("left:", (line:gsub("\n", " | ")))
    end

    -- the copy
    local Plain = require("src/utils/comfort_plain")
    local copy = data .. "/comfort-export"
    for name in lfs.dir(copy) do
        copy = name:find("^20") and copy .. "/" .. name or copy
    end
    local function slurp(path)
        local f = io.open(path)
        return f and f:read("*a") or "", f and f:close()
    end
    for _, name in ipairs({ "READ ME.txt", "settings.txt", "books/Moby Dick - Herman Melville.txt" }) do
        ok("copied: " .. name, #slurp(copy .. "/" .. name) > 200)
    end
    local sections = {}
    for _, section in ipairs(Plain.read((slurp(copy .. "/books/Moby Dick - Herman Melville.txt")))) do
        sections[section.name] = section
    end
    local one, two = sections["highlight 1"], sections["highlight 2"]
    ok("words around it", one and #one.facts.before > 100 and #one.facts.after > 100)
    ok("its colour, for good", one.facts.colour == "Mine" and one.facts["colour code"] == "#FFE14D")
    ok("its note, lines and all", one.facts.note == "First line.\n\nThird line: with a colon.", one.facts.note)
    ok("two paragraphs", two.facts.text:find("\n", 1, true))
    ok("the bookmark's colour", sections["bookmark 1"].facts["KOReader colour"] == "orange")
    local html = slurp(copy .. "/books/Moby Dick - Herman Melville.html")
    ok("in colour", html:find("background:#FFE14D", 1, true))

    -- the settings
    ok("nothing in KOReader's settings", settings:hasNot("comfort"))
    ok("footnotes as before", settings:hasNot("footnote_link_in_popup"))
    ok("size for new books", settings:readSetting("copt_font_size") == 18, settings:readSetting("copt_font_size"))
    ok("size here", ui.document.configurable.font_size == 18, ui.document.configurable.font_size)
    ok("the bookmark stays, plain", #ui.annotation.annotations == 3)
    for _, a in ipairs(ui.annotation.annotations) do
        ok("no colour of ours, but its name", not a.comfort_color and (a.drawer or a.note == "Orange"), a.note)
    end
    ok("names and shades stay in KOReader", settings:readSetting("highlight_custom_colors").yellow.code == "#FFE14D")
    sidecar = DocSettings:open(other)
    ok("the other book", sidecar:readSetting("copt_font_size") == 17 and sidecar:readSetting("copt_line_spacing") == 95)
    ok("the look", not ui.profiles.data.evening)
    local corner = corners().gesture_reader.tap_top_left_corner
    ok("the gesture keeps the rest", corner.toggle_bookmark and not corner.comfort_scrub and not corner.settings)
    -- the disk
    ok("the plugin is gone", not lfs.attributes(dir))
    settings:flush()
    ui:saveSettings()
    local pipe = io.popen(
        ("grep -rl comfort '%s' '%s' 2>/dev/null"):format(data, require("ffi/util").realpath(other:match("^(.*)/")))
    )
    local traces = {}
    for path in pipe:lines() do
        if
            not path:find("/out/")
            and not path:find("%.log$")
            and not path:find("/patches/")
            and not path:find("/comfort%-export/")
        then
            traces[#traces + 1] = path
        end
    end
    pipe:close()
    ok("no trace on disk", #traces == 0, table.concat(traces, " "))
    ok("safety copy still older", lfs.attributes(file .. ".old", "modification") == 1700000000)
    local left = table.concat(report.left, "\n")
    ok("says what is left: 4 things", #report.left == 4, #report.left)
    ok("the lessons", left:find("comfort-lessons", 1, true) and lfs.attributes(data .. "/comfort-lessons"))
    ok("the book that wasn't here", left:find("/mnt/card/away.epub", 1, true))
    ok("a file that isn't ours", left:find("9-mine.lua", 1, true))
    -- KOReader without us, before it has even restarted
    D.tapbtn("Later")
    D.w(0.3)
    ok("report closes", D.top() == ui)
    ui:handleEvent(Event:new("ShowToc"))
    D.w(0.5)
    ok("KOReader's own contents", D.top() ~= ui and not D.find("comfort_toc"))
    D.closeAll()
    for _, event in ipairs({ "ComfortScrub", "ComfortType", "ComfortReturn" }) do
        ui:handleEvent(Event:new(event))
    end
    D.w(0.3)
    ok("nothing of ours opens", D.top() == ui)
    ui.bookmark:onToggleBookmark()
    ui:handleEvent(Event:new("ShowMenu"))
    D.w(0.4)
    D.shot("after")
    D.closeAll()
    ok("still no settings", settings:hasNot("comfort"))
    D.done()
end
