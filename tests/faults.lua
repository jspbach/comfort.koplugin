-- Resilience: break each part on purpose. KOReader must stay up, and its own screen must take over.
-- settings: ["comfort"]={["palette"]={{["slot"]="nonsense"},{["slot"]="green",["shown"]=true},7},["first_run_done"]=true}
return function(D)
    local Event = require("ui/event")
    local UIManager = require("ui/uimanager")
    local Kit = require("src/shared/comfort_kit")
    local Palette = require("src/modules/marks/comfort_palette")
    local ui, ok = D.ui, D.ok

    -- run `open` with one of our building blocks broken
    local function broken(key, block, open)
        local original = Kit[block]
        Kit[block] = function() error("broken on purpose") end
        local alive, err = pcall(open)
        D.w(0.4)
        Kit[block] = original
        ok(key .. ": no error reaches KOReader", alive, err)
        ok(key .. ": switched off", Kit.off[key], Kit.off[key])
        ok(key .. ": something is still usable", D.top() ~= nil)
        D.closeAll()
        Kit.off[key] = nil
        if ui.highlight.selected_text then
            ui.highlight:clear()
        end
        ui.bookmark.comfort_stock = nil
    end

    ok(
        "damaged palette settings are repaired",
        #Palette.list == 9 and Kit.colors[1] == "green" and #Kit.colors == 1,
        #Palette.list
    )

    ui:handleEvent(Event:new("GotoPage", 60))
    D.w(0.5)
    ui.bookmark:onToggleBookmark()
    D.w(0.3)
    broken("list", "iconButton", function() ui.bookmark:onShowBookmark() end)
    broken("scrub", "iconButton", function() ui:handleEvent(Event:new("ComfortScrub")) end)
    broken("toc", "iconButton", function() ui.toc:onShowToc() end)
    broken(
        "dict",
        "iconButton",
        function() ui.dictionary:showDict("word", { { dict = "D", word = "word", definition = "text" } }) end
    )
    broken("palette", "textButton", function() Palette.show(ui) end)
    broken("highlight", "iconButton", function() D.hold(300, 720, 900, 760) end)
    broken("search", "text", function() ui.search:onShowFulltextSearchInput() end)

    if Kit.typographer then
        broken("type", "iconButton", function() ui:handleEvent(Event:new("ComfortType")) end)
        local index = require("src/modules/typographer/comfort_lessons").index
        require("src/modules/typographer/comfort_lessons").index = function()
            return { all = {}, by = {}, fonts = {}, name = {} }
        end
        ui:handleEvent(Event:new("ComfortType"))
        D.w(0.4)
        ok("type works without lessons", D.find("comfort_type") and not Kit.off.type, Kit.off.type)
        D.find("comfort_type"):open("choose")
        D.w(0.3)
        D.shot("no_lessons")
        D.closeAll()
        require("src/modules/typographer/comfort_lessons").index = index
    end

    -- a window that opens but cannot be drawn closes itself
    ui:handleEvent(Event:new("ComfortScrub"))
    D.w(0.5)
    local scrub = D.find("comfort_scrub")
    scrub.paintCard = function() error("cannot draw") end
    UIManager:setDirty(scrub, "ui")
    D.w(0.6)
    ok("undrawable window closes", not D.find("comfort_scrub") and Kit.off.scrub)
    Kit.off.scrub = nil

    -- KOReader cannot make page pictures
    local thumbnail = ui.thumbnail.getPageThumbnail
    ui.thumbnail.getPageThumbnail = function(_, _, _, _, batch, callback) callback(nil, batch, true) end
    ui:handleEvent(Event:new("ComfortScrub"))
    D.w(0.5)
    ok("scrubber works without pictures", D.find("comfort_scrub") and not Kit.off.scrub, Kit.off.scrub)
    D.closeAll()
    ui.thumbnail.getPageThumbnail = thumbnail

    -- a book without contents
    local toc, ticks = ui.toc.toc, ui.toc.getTocTicksFlattened
    ui.toc.toc, ui.toc.getTocTicksFlattened = {}, function() return {} end
    ui:handleEvent(Event:new("ComfortScrub"))
    D.w(0.5)
    ok("scrubber works without contents", D.find("comfort_scrub") and not Kit.off.scrub, Kit.off.scrub)
    D.shot("no_contents")
    D.closeAll()
    ui.toc:onShowToc()
    D.w(0.4)
    ok("contents screen without contents", D.find("comfort_toc") and not Kit.off.toc, Kit.off.toc)
    D.closeAll()
    ui.toc.toc, ui.toc.getTocTicksFlattened = toc, ticks

    -- a very full book: opening and filtering must stay quick
    local time = require("ui/time")
    local list = ui.annotation.annotations
    for page = 61, 600 do
        local xp = ui.document:getPageXPointer(page)
        list[#list + 1] = {
            page = xp,
            pos0 = xp,
            pos1 = xp,
            text = "Words number " .. page,
            chapter = "C" .. math.floor(page / 20),
            datetime = "2026-01-01 00:00:00",
            drawer = page % 5 > 0 and "lighten" or nil,
            color = page % 2 > 0 and "cyan" or "green",
        }
    end
    local start = time.now()
    ui.bookmark:onShowBookmark()
    local opened = time.to_ms(time.now() - start)
    local window = D.find("comfort_list")
    window.f.colors.cyan = true
    start = time.now()
    window:filter()
    D.log(#list, "items: open", opened, "ms, filter", string.format("%.2f", (time.now() - start) / 1000), "ms")
    ok("full book lists", window and #window.items > 200, window and #window.items)
    D.closeAll()
    D.done()
end
