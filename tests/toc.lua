-- Contents: opening parts, finding chapters, going there, looking first
return function(D)
    local Event = require("ui/event")
    local ui, ok, press = D.ui, D.ok, D.press
    local function window() return D.find("comfort_toc") end
    local function go(page)
        ui:handleEvent(Event:new("GotoPage", page))
        D.w(0.5)
    end
    go(212)
    ui.toc:onShowToc()
    D.w(0.5)
    ok("opens", window())
    D.shot("contents")
    local w = window()
    local here = w.nodes[w.here]
    ok("current chapter holds the page", here.page <= 212 and here.last >= 212, here.title)
    ok("current chapter is on screen", D.labelled(w, "Whiteness of the Whale"))

    -- the index: every entry ends where the next outside it begins, and lies within its parent
    local sound = true
    for i, node in ipairs(w.nodes) do
        local parent = w.nodes[node.parent]
        sound = sound and node.stop > i and (not parent or (i < parent.stop and node.last <= parent.last))
        for page = node.page, node.page do -- the first entry that starts on a page answers for it
            local at = w.outline:at(page)
            sound = sound and at and at <= i and w.nodes[at].page == page
        end
    end
    ok("index is sound", sound)
    local KOReader = {}
    for page = 1, w.outline.total, 7 do
        KOReader[#KOReader + 1] = ui.toc:getTocIndexByPage(page) == w.outline:at(page) or page
    end
    local agrees = true
    for _, answer in ipairs(KOReader) do
        agrees = agrees and answer == true
    end
    ok(
        "agrees with KOReader on every page tried",
        agrees,
        table.concat(
            (function()
                local t = {}
                for i, v in ipairs(KOReader) do
                    if v ~= true then
                        t[#t + 1] = v
                    end
                end
                return t
            end)(),
            " "
        )
    )

    press(D.labelled(w, "Close all"))
    ok("parts closed", #w.rows < 20 and #w.rows > 1, #w.rows)
    press(D.labelled(w, "Page 212"))
    ok("back to the page", D.labelled(w, "Whiteness of the Whale"))
    local first = w.first
    w:onNextPage()
    ok("next screen", w.first == w.per_screen + first, w.first)
    w:onPrevPage()
    ok("previous screen", w.first == first)

    press(D.named(w, "Find a chapter"))
    D.w(0.4)
    D.top():setInputText("ahab")
    D.tapbtn("Find")
    ok("found by title", #w.rows >= 3 and #w.rows < 15, #w.rows)
    D.shot("found")
    press(D.labelled(w, "Show all"))
    ok("everything again", not w.query)

    press(D.labelled(w, "Hark!"))
    ok("goes to the chapter", not window() and D.page() == 218, D.page())
    ok("return button", ui.link.comfort_pin)
    ui:handleEvent(Event:new("ComfortReturn"))
    D.w(0.4)

    ui.toc:onShowToc()
    D.w(0.5)
    local row = D.labelled(window(), "Hark!").dimen
    D.g("hold", row.x + 200, row.y + 20)
    D.w(0.6)
    ok("hold looks first", D.find("comfort_scrub") and D.find("comfort_scrub").page == 218 and D.page() == 212)
    D.find("comfort_scrub"):onScrubSwipe(nil, { direction = "north", pos = { x = 300, y = 300 } })
    D.w(0.4)
    ok("up again shows the contents", window())
    press(D.named(window(), "KOReader's own contents"))
    ok("KOReader's own", not window() and D.top() ~= ui)
    D.closeAll()
    D.done()
end
