-- Reading bar: both tap areas, every icon, moving between screens, the chapter bar, and help on a long press
return function(D)
    local Event = require("ui/event")
    local UIManager = require("ui/uimanager")
    local Kit = require("src/shared/comfort_kit")
    local ui, ok, press = D.ui, D.ok, D.press
    local function bar() return D.find("comfort_bar") end
    local function open()
        D.closeAll()
        D.tap(632, 60)
        return bar()
    end
    local function go(page)
        ui:handleEvent(Event:new("GotoPage", page))
        D.w(0.5)
    end
    go(212)
    for k, color in ipairs({ "yellow", "orange", "cyan" }) do
        go(205 + k * 6)
        D.hold(300, 720, 900, 780)
        D.closeAll()
        if ui.highlight.selected_text then
            ui.highlight.selected_text.color = color
            ui.highlight:saveHighlight(true)
        end
        ui.highlight:clear()
    end
    go(212)

    ok("tap at the top", open())
    D.shot("bar")
    ok("KOReader's menu stays closed", not ui.menu.menu_container)
    local w = bar()
    ok(
        "the page stays visible",
        w.top_region.h + w.bottom_region.h < 0.3 * w.dimen.h,
        w.top_region.h + w.bottom_region.h
    )
    D.tap(632, 800)
    ok("tap on the page closes", D.top() == ui and D.page() == 212, D.page())
    D.tap(632, 1500) -- the very edge belongs to the status bar
    ok("tap at the bottom", bar())
    D.closeAll()

    -- every icon opens its screen, and the row stays where it is
    open()
    local before = D.named(bar(), "Contents").dimen.x
    press(D.named(bar(), "Contents"))
    local toc = D.find("comfort_toc")
    ok("contents", toc and not bar())
    D.shot("contents")
    ok("icons stay put", D.named(toc, "Contents").dimen.x == before, D.named(toc, "Contents").dimen.x)
    ok("rows fit", toc.last - toc.first + 1 <= toc.per_screen and D.labelled(toc, "Page 212"))
    press(D.named(toc, "Highlights and bookmarks"))
    local list = D.find("comfort_list")
    ok("contents to list", list and not D.find("comfort_toc"))
    D.shot("list")
    list.f.colors.orange = true
    list:refilter()
    D.w(0.3)
    D.shot("list_orange")
    press(D.named(list, "Contents"))
    press(D.named(D.find("comfort_toc"), "Highlights and bookmarks"))
    list = D.find("comfort_list")
    ok("filter kept on the way back", list and list.f.colors.orange)
    press(D.named(list, "Highlights and bookmarks"))
    ok("the lit icon closes", D.top() == ui)
    ui.bookmark:onShowBookmark()
    D.w(0.4)
    ok("closing clears the filter", not next(D.find("comfort_list").f.colors))
    press(D.named(D.find("comfort_list"), "Back to your page"))
    ok("back to the page", D.top() == ui and D.page() == 212)

    press(D.named(open(), "Search the book"))
    ok("search", D.find("comfort_search") and not bar())
    D.closeAll()
    press(D.named(open(), "Text and page"))
    local type_open = D.find("comfort_type")
    if not require("src/shared/comfort_kit").typographer then -- KOReader's own panel
        type_open = ui.config.config_dialog
    end
    ok("text settings", type_open and not bar())
    D.closeAll()
    local light = D.named(open(), "Light")
    ok("light only with a light", (light ~= nil) == (require("device"):hasFrontlight() and true or false))
    if light then
        press(light)
        ok("light opens", D.top() ~= ui and not bar())
    end
    press(D.named(open(), "KOReader's menu"))
    ok("KOReader's menu", ui.menu.menu_container and not bar())
    D.shot("menu")
    ui.menu:onCloseReaderMenu()
    D.w(0.3)
    D.g("swipe", 632, 60, { direction = "south", distance = 300 })
    D.w(0.5)
    ok("swipe down: KOReader's menu", ui.menu.menu_container and not bar())
    ui.menu:onTapCloseMenu()
    D.closeAll()

    -- the chapter bar leads to the scrubber; the book stays
    local d = open().bar.dimen
    local page = bar().bar:pageAt(d.x + d.w * 0.6)
    D.tap(d.x + d.w * 0.6, d.y + 20)
    local scrub = D.find("comfort_scrub")
    ok("tap on the bar looks there", scrub and scrub.page == page and D.page() == 212, scrub and scrub.page)
    ok("same bar in both", scrub.bar:pageAt(d.x + d.w * 0.6) == page, scrub.bar:pageAt(d.x + d.w * 0.6))
    D.closeAll()
    open()
    D.g("pan", d.x + d.w * 0.4, d.y + 20, { direction = "east" })
    D.w(0.2)
    scrub = D.find("comfort_scrub")
    ok("dragging opens the scrubber", scrub and scrub.dragging and not bar())
    D.g("pan", d.x + d.w * 0.8, d.y + 20, { direction = "east" })
    D.w(0.2)
    ok("and goes on under the finger", scrub.page == scrub.bar:pageAt(d.x + d.w * 0.8) and scrub.dragging, scrub.page)
    D.g("pan_release", d.x + d.w * 0.8, d.y + 20)
    D.w(0.5)
    ok("lifting ends it", not scrub.dragging and D.page() == 212)
    D.closeAll()
    open()
    D.g("swipe", 632, 900, { direction = "north", distance = 300 })
    D.w(0.4)
    ok("swipe up: scrubber", D.find("comfort_scrub") and not bar())
    D.closeAll()

    -- a long press explains, and does nothing else
    local contents = D.named(open(), "Contents").dimen
    D.g("hold", contents.x + 20, contents.y + 20)
    D.w(0.4)
    D.g("hold_release", contents.x + 20, contents.y + 20)
    D.w(0.4)
    ok("long press explains", D.find("comfort_help") and bar() and not D.find("comfort_toc"))
    D.shot("help")
    D.tap(632, 900)
    ok("a tap puts it away", not D.find("comfort_help") and bar())
    D.g("hold", d.x + 100, d.y + 20)
    D.g("hold_release", d.x + 100, d.y + 20)
    D.w(0.4)
    ok("chapter bar explains itself", D.find("comfort_help"))
    D.shot("help_bar")
    D.closeAll()
    ui.link:addCurrentLocationToStack()
    go(300)
    local pill = ui.comfort_pill
    D.g("hold", pill.x + 30, pill.y + 10)
    D.w(0.4)
    ok("return button explains itself", D.find("comfort_help") and D.page() == 300)
    D.closeAll()
    ui:handleEvent(Event:new("ComfortReturn"))
    D.w(0.4)

    -- nothing without words: every button on every screen has a name and a line of help, or a hold action
    local Help, mute = require("src/config/comfort_help"), {}
    local function audit(name, window)
        if not window then
            return ok("audit: " .. name .. " opens", false)
        end
        for _, button in ipairs(D.btns(window)) do
            if not button.hold_callback and not (button.hint and (button.help or Help[button.hint])) then
                mute[#mute + 1] = name .. ": " .. tostring(button.hint)
            end
        end
        D.closeAll()
    end
    audit("bar", open())
    ui.toc:onShowToc()
    D.w(0.3)
    audit("contents", D.find("comfort_toc"))
    ui.bookmark:onShowBookmark()
    D.w(0.3)
    list = D.find("comfort_list")
    list.f.text = "e"
    list:refilter()
    audit("list", list)
    ui.bookmark:onShowBookmark()
    D.w(0.3)
    D.find("comfort_list"):edit(ui.annotation.annotations[1])
    D.w(0.3)
    audit("list card", D.find("comfort_card"))
    ui.bookmark.comfort_filter = nil
    ui:handleEvent(Event:new("ComfortScrub"))
    D.w(0.4)
    D.find("comfort_scrub"):move(230)
    audit("scrubber", D.find("comfort_scrub"))
    require("src/modules/marks/comfort_palette").show(ui)
    D.w(0.3)
    audit("colours", D.find("comfort_card"))
    require("src/modules/marks/comfort_palette").show(ui)
    D.w(0.3)
    press(D.named(D.find("comfort_card"), "Change this colour"))
    audit("one colour", D.find("comfort_card"))
    Kit.set("recent", { "whale" })
    ui.search:onShowFulltextSearchInput()
    D.w(0.4)
    audit("search box", D.find("comfort_search"))
    ui.search:onShowFulltextSearchInput("whale")
    D.w(0.4)
    D.find("comfort_search"):go()
    D.w(4)
    audit("results", D.find("comfort_results"))
    go(60)
    D.hold(300, 720, 900, 760)
    audit("highlight bar", D.find("comfort_card"))
    ui.highlight:clear()
    ui.dictionary:showDict("word", {
        { dict = "One", word = "word", definition = "text" },
        { dict = "Two", word = "word", definition = "text" },
    })
    D.w(0.4)
    audit("dictionary", D.find("comfort_dict"))
    ok("every button explains itself", #mute == 0, table.concat(mute, "; "))

    -- set to open by swipe only: the tap belongs to the page again
    ui.menu.activation_menu, ui.config.activation_menu = "swipe", "swipe"
    D.tap(632, 60)
    ok("swipe-only setting is kept", not bar())
    ui.menu.activation_menu, ui.config.activation_menu = "swipe_tap", "swipe_tap"
    D.closeAll()

    -- switched off: KOReader's menu, and the old headers
    Kit.set("bar", false)
    D.tap(632, 60)
    ok("off: KOReader's menu", ui.menu.menu_container and not bar())
    ui.menu:onTapCloseMenu()
    D.closeAll()
    ui.toc:onShowToc()
    D.w(0.4)
    ok("off: contents with its own header", D.named(D.find("comfort_toc"), "Look around the book"))
    D.shot("contents_off")
    D.closeAll()
    Kit.set("bar", true)

    -- the light, on a clock: opening must feel like nothing
    local time = require("ui/time")
    local start, n = time.now(), 20
    for _ = 1, n do
        require("src/modules/navigation/comfort_bar").show(ui)
        UIManager:forceRePaint()
        D.closeAll()
    end
    D.log("reading bar: open, draw and close", string.format("%.1f", time.to_us(time.now() - start) / 1000 / n), "ms")
    D.done()
end
