-- And to the Typographer once more, without changing anything.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    D.ok("works again", Kit.typographer and Kit.get("leave_books") == nil and Kit.get("mark_style") == "ribbon")
    D.ui:handleEvent(require("ui/event"):new("ComfortType"))
    D.w(0.4)
    D.ok("opens", D.find("comfort_type"))
    D.closeAll()
    D.done()
    D.ui:onClose()
    G_reader_settings:flush()
end
