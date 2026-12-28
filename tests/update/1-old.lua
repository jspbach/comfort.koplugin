-- With an old release: a reader marks things in four colours and sets something. What they see is written down for 2-new.lua.
return function(D)
    local Kit = require("comfort_kit")
    local ui, hl = D.ui, D.ui.highlight
    local slots = { "yellow", "orange", "purple", "cyan" }
    for i, slot in ipairs(slots) do
        ui:handleEvent(require("ui/event"):new("GotoPage", 180 + i * 9))
        D.w(0.5)
        D.hold(300, 720, 900, 780)
        local card = D.find("comfort_card")
        if card then
            require("ui/uimanager"):close(card)
        end
        hl.selected_text.color = slot
        hl:saveHighlight(true)
        hl:clear()
    end
    Kit.set("search", false)
    local names = {}
    for _, slot in ipairs(slots) do
        names[slot] = Kit.dot(hl, slot, false, function() end).hint
    end
    D.ok("four highlights", #ui.annotation.annotations == 4, #ui.annotation.annotations)
    G_reader_settings:saveSetting("update_test", {
        names = names,
        stored = require("util").tableDeepCopy(G_reader_settings:readSetting("comfort")),
    })
    ui:saveSettings()
    G_reader_settings:flush() -- or the next run starts from nothing, and passes
    D.done()
end
