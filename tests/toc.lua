-- Contents: opening parts, finding chapters, going there, looking first
return function(D)
    local Event = require("ui/event")
    local ui, ok, press = D.ui, D.ok, D.press
    local function window() return D.find("comfort_toc") end
    -- rows are painted, not built: this is where one is on the screen
    local function at(title)
        local w = window()
        for n = w.first, w.last do
            if w.nodes[w.rows[n]].title:find(title, 1, true) then
                return 300, math.floor(w.rows_region.y + (n - w.first + 0.5) * w.row_h), w.rows[n]
            end
        end
    end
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
    ok("current chapter is on screen", at("Whiteness of the Whale"))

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
    ok("back to the page", at("Whiteness of the Whale"))

    -- scrolling: a flick is a screen less one row, a slow finger takes the rows along, the bar goes anywhere
    local first, W = w.first, w.dimen.w
    D.g("swipe", 600, 900, { direction = "north" })
    D.w(0.2)
    ok("flick up", w.first == first + w.per_screen - 1, w.first)
    D.g("swipe", 600, 900, { direction = "south" })
    D.w(0.2)
    ok("flick down", w.first == first, w.first)
    D.g("pan", 600, 900 - 3 * w.row_h, { direction = "north", relative = { x = 0, y = -3 * w.row_h } })
    D.w(0.2)
    ok("rows follow the finger", w.first == first + 3 and w.mode == "fast", w.first)
    D.shot("dragged")
    D.g("pan_release", 600, 900 - 3 * w.row_h)
    D.w(0.2)
    ok("and stay when it lifts", w.first == first + 3 and not w.mode and not w.drag)
    local bottom = w.rows_region.y + w.rows_region.h - 5
    D.tap(W - 10, bottom)
    ok("scroll bar: the end", w.last == #w.rows, w.last)
    D.g(
        "pan",
        W - 10,
        w.rows_region.y + 5,
        { direction = "north", relative = { x = 0, y = w.rows_region.y + 5 - bottom } }
    )
    D.g("pan_release", W - 10, w.rows_region.y + 5)
    D.w(0.2)
    ok("scroll bar: the start", w.first == 1, w.first)

    -- an arrow opens and closes in place; the title goes there
    press(D.labelled(w, "Page 212"))
    w:scrollTo(1)
    D.w(0.2)
    local _x, y, part = at("Moby Dick")
    local open, rows = w.open[part], #w.rows
    D.tap(W - 200, y)
    ok("arrow closes or opens", (w.open[part] or false) ~= (open or false) and #w.rows ~= rows, #w.rows)
    ok("its row stays put", select(2, at("Moby Dick")) == y and window())
    D.shot("toggled")
    D.tap(W - 200, y)
    ok("and back", #w.rows == rows)
    D.w(0.2)
    D.w(0.3)

    press(D.named(w, "Find a chapter"))
    D.w(0.4)
    D.top():setInputText("ahab")
    D.tapbtn("Find")
    ok("found by title", #w.rows >= 3 and #w.rows < 15, #w.rows)
    D.shot("found")
    press(D.labelled(w, "Show all"))
    ok("everything again", not w.query)

    D.tap(at("Hark!"))
    ok("goes to the chapter", not window() and D.page() == 218, D.page())
    ok("return button", ui.link.comfort_pin)
    ui:handleEvent(Event:new("ComfortReturn"))
    D.w(0.4)

    ui.toc:onShowToc()
    D.w(0.5)
    local arrow = 900 -- this book has no parts to open, so one row gets an arrow for the test
    local _x, row_y, entry = at("Hark!")
    window().texts[entry].arrow = arrow
    D.g("hold", arrow + 5, row_y)
    D.w(0.4)
    ok("a long press on an arrow explains it", D.find("comfort_help") and window())
    require("ui/uimanager"):close(D.find("comfort_help"))
    D.g("hold", 300, (select(2, at("Hark!"))))
    D.w(0.6)
    ok("hold looks first", D.find("comfort_scrub") and D.find("comfort_scrub").page == 218 and D.page() == 212)
    D.find("comfort_scrub"):onScrubSwipe(nil, { direction = "north", pos = { x = 300, y = 300 } })
    D.w(0.4)
    ok("up again shows the contents", window())
    D.tap(at("Moby Dick") or 0, select(2, at("Moby Dick")) or 0)
    D.w(0.3)
    if window() then
        press(D.named(window(), "Back to your page"))
    end
    ui.toc:onShowToc()
    D.w(0.3)
    press(D.named(window(), "KOReader's own contents"))
    ok("KOReader's own", not window() and D.top() ~= ui)
    D.closeAll()
    D.done()
end
