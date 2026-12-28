-- Looks and Type: every control against KOReader, waiting, looks and their states, lessons, fonts
-- settings: ["style_tweaks"]={["a_blue"]=true,["footnote-inpage_epub"]=true,["inpage_footnote_font-size_smaller"]=true}
return function(D)
    local UIManager = require("ui/uimanager")
    local Kit = require("src/shared/comfort_kit")
    local Controls = require("src/modules/typographer/comfort_controls")
    local Lessons = require("src/modules/typographer/comfort_lessons")
    local Looks = require("src/modules/typographer/comfort_looks")
    local Type = require("src/modules/typographer/comfort_type")
    local time = require("ui/time")
    local ui, ok, press = D.ui, D.ok, D.press
    local set = Controls.of(ui)
    local same = Controls.same
    local function window() return D.find("comfort_type") end
    local function show(page)
        D.closeAll()
        ui:handleEvent(require("ui/event"):new("ComfortType"))
        D.w(0.4)
        if page then
            window():open(page)
            D.w(0.3)
        end
        return window()
    end
    -- the zone of a row that a tap at its n-th zone would hit
    local function tapRow(w, id, n)
        for i, row in ipairs(w.list.rows) do
            if row.control and row.control.id == id then
                if i < w.list.first or i >= w.list.last then
                    w:scrollTo(w.list:clamp(i))
                    D.w(0.2)
                end
                local zone = row.zones[n]
                D.tap(zone.x + zone.w / 2, row.y + Kit.scale(row.h) / 2)
                return
            end
        end
        ok("row " .. id, false)
    end
    ui:handleEvent(require("ui/event"):new("GotoPage", 60))
    D.w(0.5)

    -- lessons and controls belong together
    local index, missing, stray = Lessons.index(), {}, {}
    for _, c in ipairs(set.list) do
        if not index.by[c.id] then
            missing[#missing + 1] = c.id
        end
        ok("has a value: " .. c.id, c.get() ~= nil or c.id == "text_lang", c.id)
        ok("can be shown: " .. c.id, type(c.show(c.get())) == "string" and type(c.show(c.default())) == "string", c.id)
    end
    local newer = { no_pseudo_element_first_letter = true, no_pseudo_element_first_line = true } -- not in 2026.03 yet
    for id in pairs(index.by) do
        if not set.by[id] and not newer[id] then
            stray[#stray + 1] = id
        end
    end
    ok("every control has a lesson", #missing == 0, table.concat(missing, " "))
    ok("every lesson has a control", #stray == 0, table.concat(stray, " "))
    D.log("controls", #set.list, "fonts", #index.fonts)
    for _, e in ipairs(index.all) do
        if e.level == 3 then
            ok(
                "lesson has text: " .. e.name,
                #Lessons.markdown(e) > 20 and Lessons.html(Lessons.markdown(e)):find("<p>")
            )
        end
    end
    ok("font card by the start of its name", Lessons.font({ "EB Garamond Cursive" }).name == "EB Garamond")

    -- every control can be changed and changed back, and KOReader agrees
    local home = Looks.book(set)
    for _, c in ipairs(set.list) do
        local now, new = c.get(), nil
        if c.id == "rotation_mode" or c.id == "font" or c.id == "text_lang" then
            new = nil
        elseif c.kind == "switch" then
            new = now == c.on and c.off or c.on
        elseif c.kind == "choice" then
            new = c.options[1][1]
            if same(new, now) then
                new = c.options[2][1]
            end
        elseif c.kind == "step" then
            new = c.move(now, 1)
            if new == nil then
                new = c.move(now, -1)
            end
        elseif c.kind == "chips" then
            new = { true, false, true, false, false, false }
        end
        if new ~= nil then
            local alive, err = pcall(Controls.apply, set, { [c.id] = new })
            ok("set " .. c.id, alive and same(c.get(), new), tostring(err) .. " " .. c.show(c.get()))
            Controls.apply(set, { [c.id] = now })
            ok("back " .. c.id, same(c.get(), now), c.show(c.get()))
        end
    end
    Controls.apply(set, home) -- some settings push others aside, as they do in KOReader
    D.w(2)
    ok(
        "everything is as before",
        #Looks.diff(set, home, Looks.book(set)) == 0,
        table.concat(Looks.diff(set, home, Looks.book(set)), " ")
    )
    ok("no layout is left pending", ui.rolling.batched_update_count == 0, ui.rolling.batched_update_count)

    -- the tab
    local start = time.now()
    local w = Type.show(ui)
    w = window()
    D.log(("type: open %.1f ms"):format(time.to_ms(time.now() - start)))
    ok("opens on Type", w and w.page_now.tabs == "type")
    D.w(0.5)
    D.shot("type")
    local bb = require("device").screen.bb
    start = time.now()
    for _ = 1, 20 do
        w:paintTo(bb)
    end
    D.log(("type: paint again %.2f ms"):format(time.to_ms(time.now() - start) / 20))
    start = time.now()
    w:rebuild()
    D.log(("type: rebuild %.2f ms"):format(time.to_ms(time.now() - start)))
    start = time.now()
    w:paintTo(bb)
    D.log(("type: paint after rebuild %.2f ms"):format(time.to_ms(time.now() - start)))
    ok("letters on a line", (Type.measure(ui) or 0) > 40 and Type.measure(ui) < 110, Type.measure(ui))
    tapRow(w, "font_size", 3)
    D.w(1)
    ok("plus makes it bigger at once", ui.document.configurable.font_size == 18.5, ui.document.configurable.font_size)
    tapRow(w, "font_size", 2)
    D.w(1)
    ok("minus brings it back", ui.document.configurable.font_size == 18)
    tapRow(w, "font_gamma", 3)
    ok("contrast", ui.document.configurable.font_gamma == 18, ui.document.configurable.font_gamma)
    tapRow(w, "font_gamma", 2)
    w:scrollTo(w.list.max_first)
    D.w(0.3)
    D.shot("type_end")
    ok("stays open", window() == w)

    -- however often you tap, the book is laid out once; and not at all if you end where you began
    local layouts, rolling = 0, ui.rolling
    local update = rolling.handleRenderingDelayed
    rolling.handleRenderingDelayed = function(...)
        layouts = layouts + 1
        return update(...)
    end
    local function quick(id, n, times)
        for i, row in ipairs(w.list.rows) do
            if row.control and row.control.id == id then
                w:scrollTo(w.list:clamp(i - 2))
                w:paintTo(bb)
                for _ = 1, times do
                    row.zones[n].tapped()
                    w:paintTo(bb)
                end
            end
        end
    end
    quick("font_size", 3, 6)
    ok("shown before the book follows", ui.document.configurable.font_size == 18 and w:value(set.by.font_size) == 21)
    D.w(1.5)
    ok("six taps, one layout", layouts == 1 and ui.document.configurable.font_size == 21, layouts)
    quick("font_size", 2, 6)
    D.w(1.5)
    layouts = 0
    quick("font_size", 3, 2)
    quick("font_size", 2, 2)
    D.w(1.5)
    ok("there and back, no layout", layouts == 0, layouts)
    quick("font_gamma", 3, 3)
    quick("font_gamma", 2, 3)
    D.w(1)
    ok("contrast needs no layout", layouts == 0, layouts)
    Controls.apply(set, { footnotes = "popup" })
    Controls.apply(set, { footnotes = "page" })
    D.w(1)
    rolling.handleRenderingDelayed = update

    -- waiting
    press(D.named(w, "Wait before changing"))
    tapRow(w, "font_size", 3)
    tapRow(w, "font_size", 3)
    tapRow(w, "hanging_punctuation", 2)
    ok("nothing changed yet", ui.document.configurable.font_size == 18 and ui.typography.floating_punctuation == 0)
    ok("two wait", Controls.count(w.pending) == 2, Controls.count(w.pending))
    w:scrollTo(1)
    D.w(0.3)
    D.shot("waiting")
    D.closeAll()
    w = show()
    ok("they still wait after closing", Controls.count(w.pending) == 2)
    press(D.named(w, "Apply"))
    D.w(1)
    ok("applied together", ui.document.configurable.font_size == 19 and ui.typography.floating_punctuation == 1)
    ok("none wait", Controls.count(w.pending) == 0)
    tapRow(w, "font_size", 3)
    press(D.named(w, "Drop"))
    ok("dropped", Controls.count(w.pending) == 0 and ui.document.configurable.font_size == 19)
    press(D.named(w, "Wait before changing"))

    -- looks
    w = show("looks")
    D.shot("looks_before")
    ok("differs from the default", w.state.look == "" and #w.state.differs == 2, table.concat(w.state.differs, " "))
    Looks.update(set, "evening")
    ok("saved as a KOReader profile", ui.profiles.data.evening and ui.profiles.data.evening.font_size == 19)
    ok("profile holds KOReader's values", ui.profiles.data.evening.embedded_css == true)
    ok("wears it", Looks.state(set).look == "evening" and #Looks.state(set).differs == 0)
    ui.profiles.data.stock =
        { settings = { name = "stock", order = { "font_size", "line_spacing" } }, font_size = 22, line_spacing = 110 }
    ui.profiles.data.lamp = { settings = { name = "lamp" }, toggle_frontlight = true }
    ok("a profile without type isn't a look", #Looks.list(set) == 3, table.concat(Looks.list(set), ","))
    w = show("looks")
    D.shot("looks")
    local before = Looks.wear(set, "stock")
    D.w(1)
    ok(
        "KOReader's own profile can be put on",
        ui.document.configurable.font_size == 22 and ui.document.configurable.line_spacing == 110
    )
    ok("the rest is left alone", ui.typography.floating_punctuation == 1)
    Looks.undo(set, before)
    D.w(1)
    ok("undo", ui.document.configurable.font_size == 19 and Looks.state(set).look == "evening")
    Controls.apply(set, { line_spacing = 120 })
    ok("book changed", #Looks.state(set).book_changed == 1 and #Looks.state(set).look_changed == 0)
    w = show("looks")
    D.shot("looks_changed")
    ui.profiles.data.evening.font_size = 20
    ok("both changed", #Looks.state(set).book_changed == 1 and #Looks.state(set).look_changed == 1)
    w = show("looks")
    D.shot("looks_both")
    w:wear("evening", { "line_spacing" })
    D.w(1)
    ok("update, keep mine", ui.document.configurable.font_size == 20 and ui.document.configurable.line_spacing == 120)
    ok("says so", D.find("comfort_undo"))
    D.shot("undo")
    press(D.named(D.find("comfort_undo"), "Undo"))
    D.w(1)
    ok("undo from the bar", ui.document.configurable.font_size == 19)
    w = show("type")
    D.shot("quick")
    ok("quick update is offered", D.named(w, "Update look"))
    press(D.named(w, "Update look"))
    ok("look follows the book", ui.profiles.data.evening.line_spacing == 120 and #Looks.state(set).differs == 0)
    ok("the rest of a profile stays", ui.profiles.data.lamp.toggle_frontlight)
    w:open("inside", "stock")
    D.w(0.3)
    D.shot("inside")
    Looks.rename(set, "evening", "night")
    ok("renamed", Looks.state(set).look == "night" and not ui.profiles.data.evening and Kit.get("looks").night)
    Looks.remove(set, "night")
    ok("deleted", not ui.profiles.data.night and Looks.state(set).look ~= "night")

    -- repairs, choosing, fonts, lessons
    w = show("fix")
    D.shot("fix")
    tapRow(w, "pure_black_and_white", 2)
    D.w(1)
    ok("repair is on", set.by.pure_black_and_white.get())
    ok("repairs aren't in looks", Looks.book(set).pure_black_and_white == nil)
    Controls.apply(set, { pure_black_and_white = false })
    w = show("choose")
    D.shot("choose")
    local shown = #show("type").list.rows
    Kit.set("type_shown", { font_kerning = true, font = false })
    ok("the reader chooses", #show("type").list.rows == shown)
    Kit.set("type_shown", nil)
    w = show("fonts")
    D.shot("fonts")
    local Measure = require("src/modules/typographer/comfort_measure")
    local cre = require("document/credocument"):engineInit()
    local path, number = cre.getFontFaceFilenameAndFaceIndex("EB Garamond")
    local m = Measure.font(path, number)
    ok("measures a font", m and m.x > 0.38 and m.x < 0.43 and m.thick > m.thin, m and m.x)
    ok(
        "knows a variable font",
        Measure.variable(path, number) and not Measure.variable(cre.getFontFaceFilenameAndFaceIndex("FreeSerif"))
    )
    w = show("type")
    w:open("languages", set.by.text_lang)
    D.w(0.3)
    D.shot("languages")
    w = show("type")
    tapRow(w, "font_gamma", 1)
    ok("lesson", D.find("comfort_lesson"))
    D.shot("lesson")
    press(D.named(D.find("comfort_lesson"), "Back"))
    ok("back to the tab", D.top() == w)
    for name, card in pairs({
        ["NotoSerifSC-Regular.otf"] = "Source Han Serif",
        ["Noto Sans CJK SC"] = "Source Han Sans",
        ["Noto Sans Thai"] = "Loopless Thai",
        ["霞鹜文楷"] = "LXGW WenKai",
        ["TH Sarabun New"] = "Sarabun",
        ["/fonts/Zawgyi-One.ttf"] = "Zawgyi",
        ["NV Bitter"] = "Bitter",
        ["Noto Sans Ogham"] = "Noto Sans",
    }) do
        local found = Lessons.font({ name })
        ok("card for " .. name, found and found.name == card, found and found.name)
    end
    local card = Lessons.font({ "Bitter" })
    ok("says who wrote it", Lessons.by(card) == "")
    local signed = { text = "<!-- by: Lan Anh -->\n\nHers.", from = 1, to = -1, file = card.file }
    ok("a signature counts, and isn't shown", Lessons.by(signed) == "Lan Anh" and Lessons.markdown(signed) == "Hers.")
    ok("no card for nonsense", not Lessons.font({ "Qwzx Text" }))
    local near = Lessons.nearest({ "My Garamont" }, m, function(text) return Measure.covers(path, number, text) end, 5)
    ok("nearest by name and shape", #near == 5 and near[1].entry.name == "EB Garamond", near[1].entry.name)
    for _, found in ipairs(near) do
        ok("only scripts it has", found.entry.topic == "fonts", found.entry.topic)
    end
    w:open("which", "EB Garamond")
    D.w(0.4)
    D.shot("which")
    w:back()
    Lessons.chooseCard("EB Garamond", Lessons.font({ "Bitter" }))
    ok("the reader's choice wins", Lessons.font({ "EB Garamond" }).name == "Bitter")
    Kit.set("font_cards", nil)
    w:fontCard("EB Garamond")
    D.w(0.4)
    D.shot("card")
    D.closeAll()
    show("fonts"):article("typefaces", "Words for what you feel")
    D.w(0.4)
    D.shot("article")
    D.closeAll()
    show("type"):lesson({ id = "new", title = "Something new", description = "KOReader says this." }, nil)
    D.w(0.4)
    D.shot("nolesson")
    D.closeAll()

    -- every button explains itself
    local help = require("src/config/comfort_help")
    for _, page in ipairs({ "looks", "type", "fix", "choose", "fonts", "about" }) do
        for _, button in ipairs(D.btns(show(page))) do
            ok("help: " .. tostring(button.hint), button.help or help[button.hint], page)
        end
    end
    D.closeAll()
    UIManager:setDirty(ui.dialog, "ui")
    D.done()
end
