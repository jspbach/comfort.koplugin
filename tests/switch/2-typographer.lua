-- The Typographer edition installed over it: there at once, and everything of the reader's still there.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    local Controls = require("src/modules/typographer/comfort_controls")
    local Looks = require("src/modules/typographer/comfort_looks")
    local ui, ok = D.ui, D.ok
    ok("Typographer edition", Kit.typographer and Kit.get("edition") == "typographer")
    ok("settings kept", Kit.get("mark_style") == "ribbon" and Kit.get("search") == false)
    ok("colour names kept", require("src/modules/marks/comfort_palette").list[1].name == "Mine")
    local now = ui.document.configurable
    ok(
        "the book's settings kept",
        now.line_spacing == 110 and ui.styletweak:isTweakEnabled("a_black"),
        now.line_spacing
    )
    ui:handleEvent(require("ui/event"):new("ComfortType"))
    D.w(0.4)
    ok("it's there", D.find("comfort_type"))
    D.closeAll()

    local set = Controls.of(ui)
    Controls.apply(set, { font_size = 21 })
    Controls.apply(set, { font_size = 18 })
    ok("there and back leaves no trace", ui.doc_settings:hasNot("comfort_ledger") and not Kit.get("type_books"))
    Controls.apply(set, { font_size = 23, line_spacing = 125, link_colour = "blue", hanging_punctuation = true })
    Controls.apply(set, { ligatures = "rare", font_gamma = 20 })
    now.font_gamma = 30 -- by the reader, in KOReader's own panel
    Looks.update(set, "made here")
    Looks.update(set, "stock")
    Controls.apply(set, { font_size = 24 })
    Looks.update(set, Looks.DEFAULT)
    ok("defaults changed", G_reader_settings:readSetting("copt_font_size") == 24)
    Kit.set("type_wait", true)
    local other = require("docsettings"):open(D.other())
    other:saveSetting("copt_font_size", 24)
    other:saveSetting("comfort_ledger", { copt_font_size = { was = 17, now = 24 } })
    other:flush()
    local books = Kit.get("type_books")
    books[D.other()] = true
    books["/gone/lost.epub"] = true
    D.w(1)
    D.done()
    ui:onClose()
    G_reader_settings:flush()
end
