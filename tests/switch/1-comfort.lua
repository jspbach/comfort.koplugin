-- A Comfort reader with settings of their own. Nothing here may change when an edition is installed over another.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    local Palette = require("src/modules/marks/comfort_palette")
    local ui, ok = D.ui, D.ok
    ok("Comfort edition", not Kit.typographer and Kit.get("edition") == nil)
    ok("no type screens in it", not pcall(require, "src/modules/typographer/comfort_type"))
    ui:handleEvent(require("ui/event"):new("ComfortType"))
    D.w(0.3)
    ok("nothing opens", D.top() == ui)
    Kit.set("mark_style", "ribbon")
    Kit.set("search", false)
    Palette.list[1].name = "Mine"
    Palette.save()
    ui.profiles.data.stock = { settings = { name = "stock", order = { "font_size" } }, font_size = 22 }
    ui.profiles.updated = true
    ui.styletweak:onToggleStyleTweak("a_black", nil, true)
    ui.document.configurable.line_spacing = 110
    D.w(1)
    -- another book of theirs
    local path = D.other()
    io.open(path, "w"):close()
    local other = require("docsettings"):open(path)
    other:saveSetting("copt_font_size", 17)
    other:flush()
    D.done()
    ui:onClose()
    G_reader_settings:flush()
end
