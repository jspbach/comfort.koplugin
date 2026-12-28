-- Dictionary sheet: comparing, tabs, looking further, keeping clear of a footnote. Answers are made up here, so no
-- dictionary has to be installed.
return function(D)
    local Event = require("ui/event")
    local Kit = require("src/shared/comfort_kit")
    local Typeset = require("src/modules/dictionary/comfort_typeset")
    local UIManager = require("ui/uimanager")
    local ui, ok, press = D.ui, D.ok, D.press
    local function window() return D.find("comfort_dict") end
    local function answers(word)
        local list = {}
        for _, dict in ipairs({ "en-en", "Big Dictionary of Everything (en-vi) v1.2", "fr-en" }) do
            list[#list + 1] = {
                dict = dict,
                word = word .. "x",
                is_html = true,
                definition = "<div><i>n.</i> <span>1.</span> Not the word itself.</div>",
            }
            list[#list + 1] = {
                dict = dict,
                word = word,
                is_html = true,
                css = "p{color:red} .own, body b{color:#ccc}",
                definition = '<div style="color:#666666">/wɜːd/</div><div><i>n.</i> <span style="color:#666666">1.</span> <b>first</b> sense<br/><i>&ldquo;An example.&rdquo;</i><br/><span>2.</span> See <a href="bword://whale">whale</a>.</div>',
            }
        end
        list[#list + 1] = { dict = "Plain", word = word, definition = "one <two> & three\nsecond line" }
        return list
    end
    -- KOReader asks its lookup program; answer in its place
    function ui.dictionary:stardictLookup(word, _, _, boxes, link, on_close)
        self:showDict(word, answers(word), boxes, link, on_close)
    end
    local function look(word, boxes)
        ui.dictionary:onLookupWord(word, true, boxes)
        D.w(0.6)
    end

    ui:handleEvent(Event:new("GotoPage", 212))
    D.w(0.5)
    look("whale")
    local w = window()
    ok("opens on All", w and w.look.tab == 0)
    ok("one tab for each dictionary", #w.look.groups == 4, #w.look.groups)
    ok("the word itself first", w.look.groups[1].results[1].word == "whale")
    D.shot("all")
    ok("nothing painted below a short text", w.view:getSize().h <= w.look.height, w.view:getSize().h)
    press(D.labelled(w, "Everything"))
    ok("a tab", w.look.tab == 2, w.look.tab)
    D.shot("one")
    D.g("swipe", 600, w.region.y + 60, { direction = "west" })
    ok("swipe to the next", w.look.tab == 3, w.look.tab)

    -- names
    ok(
        "short names",
        Typeset.shortName("fr-en") == "FR → EN"
            and Typeset.shortName("Big Dictionary of Everything (en-vi) v1.2") == "Big Everything",
        Typeset.shortName("Big Dictionary of Everything (en-vi) v1.2")
    )
    w:rename("fr-en")
    D.w(0.4)
    D.top():setInputText("Français")
    D.tapbtn("Save")
    ok("renamed", D.labelled(w, "Français"))

    -- a link, then back
    w:follow({ uri = "3|bword://harpoon", x0 = 0, x1 = 1, y0 = 0, y1 = 1 })
    D.w(0.6)
    ok("link opens in the same sheet", window() == w and w.look.word == "harpoon" and #w.history == 1, w.look.word)
    press(D.named(w, "Back to “whale”"))
    ok("back to where it was", w.look.word == "whale" and w.look.tab == 3 and #w.history == 0)

    -- a word held in a definition
    local box = w.view.htmlbox_widget
    local page = box.document:openPage(1)
    local word = page:getPageText()[3][2] -- "1 first": the second word of the third line
    page:close()
    local x, y = box.dimen.x + (word.x0 + word.x1) / 2, box.dimen.y + (word.y0 + word.y1) / 2
    D.hold(x, y, x, y)
    D.w(0.5)
    ok("a held word is looked up", w.look.word == word.word and #w.history == 1, w.look.word)
    w:back()
    D.w(0.4)

    -- size
    local low = w.region.h
    D.g("swipe", 600, w.region.y + 30, { direction = "north" })
    D.w(0.3)
    ok("swipe up for more room", w.tall)
    D.g("swipe", 600, w.region.y + 30, { direction = "south" })
    D.w(0.3)
    ok("swipe down for less", window() and not w.tall and w.region.h <= low + 2, w.region.h)
    D.tap(600, 100)
    ok("tap outside closes", not window())

    -- places: the word at the bottom, and a footnote
    look("whale", { { x = 300, y = 1500, w = 100, h = 50 } })
    ok("word at the bottom: sheet at the top", window().from_top and window().region.y == 0)
    D.closeAll()
    D.goxp("82_note-17")
    D.w(0.3)
    for page = 200, 260 do
        if D.find("comfort_dict") or window() then
            break
        end
        ui:handleEvent(Event:new("GotoPage", page))
        D.w(0.2)
        local tapped = false
        for _, link in ipairs(D.links()) do
            if (link.section or ""):find("note") then
                tapped = D.taplink("note")
                break
            end
        end
        if tapped then
            break
        end
    end
    local note
    for _, entry in ipairs(UIManager._window_stack) do
        if entry.widget.follow_callback then
            note = entry.widget
        end
    end
    ok("a footnote is open", note)
    if note then
        local region = note.container.dimen
        D.hold(300, region.y + 150, 340, region.y + 150)
        D.w(0.6)
        w = window()
        ok("word in the note is looked up", w)
        ok(
            "the note stays in view",
            w and w.region.y + w.region.h <= region.y,
            w and w.region.y + w.region.h .. " > " .. region.y
        )
        D.shot("footnote")
        press(D.named(w, "Close"))
        ok("the note is still there", not window() and D.top() == note)
        UIManager:close(note)
        D.w(0.3)
    end

    -- KOReader's own window
    look("whale")
    press(D.named(window(), "More"))
    D.shot("more")
    press(D.labelled(D.find("comfort_card"), "KOReader's window"))
    ok("KOReader's window", D.top() ~= window() and D.top() ~= ui)
    D.closeAll()

    -- typesetting
    local plain = Typeset.entry({ definition = "a < b\n2. two" })
    ok(
        "plain text is escaped and cut into lines",
        plain:find("a &lt; b", 1, true) and plain:find('class="sense"', 1, true),
        plain
    )
    ok("pale colours are darkened", Typeset.readable("#cccccc") == "#444444" and Typeset.readable("#000") == "#000000")
    ok(
        "stylesheets stay apart",
        Typeset.scope("body b, p{x:y} @page{z:1}", "d2") == ".d2 b,.d2 p{x:y}",
        Typeset.scope("body b, p{x:y}", "d2")
    )
    ok(
        "hidden search words are dropped",
        not Typeset.entry({ is_html = true, definition = 'x <font color="white">y</font>' }):find("y")
    )
    ok("setting remembered", Kit.get("dict_all") ~= nil)
    D.done()
end
