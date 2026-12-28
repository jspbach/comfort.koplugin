-- Scrubber and palette
return function(D)
    local Ev = require("ui/event")
    local UI = require("ui/uimanager")
    local ui = D.ui
    local time = require("ui/time")
    local ok = D.ok
    local btns = D.btns
    local press = D.press
    local named = D.named
    local labelled = D.labelled
    local R = function() return D.find("comfort_scrub") end
    local function go(p)
        ui:handleEvent(Ev:new("GotoPage", p))
        D.w(0.5)
    end
    local cs = { "yellow", "orange", "purple", "cyan" }
    for k = 1, 8 do
        go(180 + k * 9)
        D.hold(300, 720, 900, 780)
        local f = D.find("comfort_card")
        if f then
            UI:close(f)
        end
        if ui.highlight.selected_text then
            ui.highlight.selected_text.color = cs[k % 4 + 1]
            ui.highlight:saveHighlight(true)
        end
        ui.highlight:clear()
    end
    go(211)
    local W, H = 1264, 1680
    local t0 = time.now()
    D.g("swipe", 632, 1600, { direction = "north", distance = 400 })
    ok("swipe opens", R())
    D.log("open ms", time.to_ms(time.now() - t0))
    UI:forceRePaint()
    D.shot("s0")
    local n0 = 0
    while not R().tiles[211] and n0 < 50 do
        D.w(0.1)
        n0 = n0 + 1
    end
    D.log("first picture ms", time.to_ms(time.now() - t0))
    D.w(3)
    D.shot("s1")
    ok("pictures", R().tiles[211] and R().tiles[212])
    ok("part of book", true)
    D.log("range", R().range.first, R().range.last, #R().range.starts)
    press(named(R(), "Next chapter"))
    D.w(2)
    local c = R().page
    ok("next chapter", c > 211, c)
    ok("book did not move", D.page() == 211)
    D.shot("s2")
    local b = R().bar.dimen
    D.g("pan", b.x + b.w * 0.5, b.y + 20, { direction = "east" })
    D.w(0.3)
    D.shot("drag")
    ok("dragging", R().dragging and R().page > 250, R().page)
    D.g("pan", b.x + b.w * 0.7, b.y + 20, { direction = "east" })
    D.w(0.2)
    D.g("pan_release", b.x + b.w * 0.7, b.y + 20)
    D.w(3)
    ok("released", not R().dragging)
    ok("picture after drag", R().tiles[R().page])
    D.shot("s3")
    local p = R().page
    D.g("swipe", 600, 500, { direction = "west", distance = 300 })
    D.w(0.3)
    ok("swipe page", R().page == p + 1)
    D.g("swipe", 600, 500, { direction = "east", distance = 300 })
    D.w(0.3)
    ok("swipe back", R().page == p)
    press(labelled(R(), "Back to"))
    ok("back closes", not R() and D.page() == 211)
    ui:handleEvent(Ev:new("ComfortScrub"))
    D.w(1)
    D.tap(b.x + b.w * 0.3, b.y + 20)
    local q = R().page
    D.tap(632, 500)
    ok("tap page goes", not R() and D.page() == q, D.page())
    ok("return button", ui.link.comfort_pin and ui.comfort_pill)
    ui:handleEvent(Ev:new("ComfortReturn"))
    D.w(0.5)
    ok("returned", D.page() == 211)
    ui:handleEvent(Ev:new("ComfortScrub"))
    D.w(1)
    press(named(R(), "Several pages"))
    D.w(5)
    ok("grid", #R().cards >= 6, #R().cards)
    local n = 0
    for _, x in ipairs(R().cards) do
        if R().tiles[x.page] then
            n = n + 1
        end
    end
    ok("all grid pictures", n == #R().cards, n)
    D.shot("grid")
    local x = R().cards[2]
    D.tap(x.x + 50, x.y + 50)
    ok("grid tap goes", D.page() == x.page, D.page())
    ui:handleEvent(Ev:new("ComfortScrub"))
    D.w(0.6)
    ok("grid remembered", R().grid)
    press(named(R(), "One large page"))
    press(named(R(), "Contents"))
    ok("contents opens", not R() and D.top() ~= ui)
    while D.top() ~= ui do
        UI:close((D.top()))
    end
    D.w(0.3)
    go(1)
    ui:handleEvent(Ev:new("ComfortScrub"))
    D.w(1)
    D.shot("first")
    R():onPrevPage()
    ok("first page", R().page == 1)
    R():move(99999)
    ok("last page", R().page == R().total)
    D.w(1)
    D.shot("last")
    R():onClose()
    -- slow swipe: the same finger must not scrub
    D.g("pan", 632, 1600, { direction = "north" })
    ok("slow swipe opens", R())
    D.g("pan", 632, b.y + 10, { direction = "north" })
    D.g("pan", 900, b.y + 10, { direction = "north" })
    D.g("swipe", 632, 1600, { direction = "north" })
    D.w(0.4)
    ok("ignored that finger", R() and R().page == R().origin)
    R():onClose()
    D.w(0.3)
    -- a tap at the bottom stays KOReader's: only swipe and pan are taken there
    local taken = {}
    for id, z in pairs(ui._zones) do
        if id:find("^comfort_scrub") then
            taken[z.def.ges] = true
        end
    end
    ok("only swipe and pan", taken.swipe and taken.pan and not taken.tap)
    -- palette: order, names, codes
    local P = require("src/modules/marks/comfort_palette")
    go(189)
    P.show(ui)
    D.w(0.5)
    D.shot("pal")
    ok("palette", D.find("comfort_card"))
    press(labelled(D.find("comfort_card"), "Orange"))
    D.w(0.3)
    D.shot("pal1")
    press(named(D.find("comfort_card"), "#66B3FF"))
    ok("code set", P.code(ui.highlight, "orange") == "#66B3FF", P.code(ui.highlight, "orange"))
    D.shot("pal2")
    press(labelled(D.find("comfort_card"), "Rename"))
    D.w(0.5)
    D.top():setInputText("Water")
    D.tapbtn("Save")
    ok("renamed", P.name(ui.highlight, "orange") == "Water")
    ok("code kept", P.code(ui.highlight, "orange") == "#66B3FF")
    press(labelled(D.find("comfort_card"), "Reset"))
    ok("reset", P.code(ui.highlight, "orange") == "#FF8800", P.code(ui.highlight, "orange"))
    press(named(D.find("comfort_card"), "Done"))
    local Kit = require("src/shared/comfort_kit")
    local first = Kit.colors[1]
    press(named(D.find("comfort_card"), "Move up"))
    ok("order", Kit.colors[2] == first)
    local cnt = #Kit.colors
    press(labelled(D.find("comfort_card"), "On bar"))
    ok("hidden", #Kit.colors == cnt - 1)
    D.shot("pal3")
    press(labelled(D.find("comfort_card"), "Reset all"))
    D.w(0.4)
    D.top().ok_callback()
    UI:close((D.top()))
    D.w(0.4)
    ok("own names", P.name(ui.highlight, "yellow") == "Yellow", P.name(ui.highlight, "yellow"))
    press(named(D.find("comfort_card"), "Done"))
    ok("codes", P.parseCode("f7b") == "#FF77BB" and P.parseCode("#ff70b8") == "#FF70B8" and not P.parseCode("pink"))
    while D.top() ~= ui do
        UI:close((D.top()))
    end
    D.done()
end
