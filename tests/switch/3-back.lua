-- Comfort installed over the Typographer: it notices, says what is left, and cleans up.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    local Leave = require("src/modules/data/comfort_leave")
    local Palette = require("src/modules/marks/comfort_palette")
    local lfs = require("libs/libkoreader-lfs")
    local ui, ok, press = D.ui, D.ok, D.press
    D.w(1)
    local screen = D.find("comfort_leave")
    ok("it asks", screen)
    D.shot("leave")
    local found = screen.found
    ok("this book, defaults, looks", found.book and found.defaults and #found.looks == 2, #found.looks)
    ok("other books", found.books == 2, found.books)
    ok("nothing done yet", ui.document.configurable.font_size == 24)
    for _, button in ipairs(D.btns(screen)) do
        ok("help: " .. button.hint, require("src/config/comfort_help")[button.hint])
    end
    press(D.named(screen, "Later"))
    ok("later", D.top() == ui and Leave.pending(ui))
    Leave.show(ui)
    D.w(0.4)
    screen = D.find("comfort_leave")
    screen.choices.looks = true
    press(D.named(screen, "Clean up"))
    D.w(3)

    ui = D.sync()
    local now, defaults = ui.document.configurable, G_reader_settings
    ok(
        "size and spacing are back",
        now.font_size == 18 and now.line_spacing == 110,
        now.font_size .. " " .. now.line_spacing
    )
    ok("the reader's own change stays", now.font_gamma == 30, now.font_gamma)
    ok("hanging punctuation is back", ui.typography.floating_punctuation == 0)
    ok("own tweak is back", ui.styletweak.doc_tweaks.a_black and not ui.styletweak.doc_tweaks.a_blue)
    for _, tweaks in ipairs({ ui.styletweak.doc_tweaks, ui.styletweak.global_tweaks }) do
        for id in pairs(tweaks) do
            ok("no dead tweak", not id:find("^comfort_"), id)
        end
    end
    ok("defaults are back", defaults:readSetting("copt_font_size") == 18, defaults:readSetting("copt_font_size"))
    local profiles = ui.profiles.data
    ok("a look made there is gone", not profiles["made here"])
    ok("a profile is as it was", profiles.stock.font_size == 22 and profiles.stock.line_spacing == nil)
    local other = require("docsettings"):open(D.other())
    ok("other book is back", other:readSetting("copt_font_size") == 17 and other:hasNot("comfort_ledger"))
    ok("no trace in this one", ui.doc_settings:hasNot("comfort_ledger") and ui.doc_settings:hasNot("comfort_look"))
    for key in pairs(defaults:readSetting("comfort")) do
        ok("no trace: " .. key, not key:find("^type_") and key ~= "looks" and key ~= "leave_later")
    end
    ok("a lost book is cleaned when it turns up", Kit.get("leave_books") == "back")
    ok(
        "files are gone",
        not lfs.attributes(Kit.dir .. "/src/modules/typographer") and not lfs.attributes(Kit.dir .. "/lessons")
    )
    ok("the others stay", lfs.attributes(Kit.dir .. "/src/icons/next.svg"))
    ok("settings kept", Kit.get("mark_style") == "ribbon" and Palette.list[1].name == "Mine")
    ok("it doesn't ask again", not D.find("comfort_leave") and not Leave.pending(ui))
    D.shot("after")
    D.done()
    ui:onClose()
    G_reader_settings:flush()
end
