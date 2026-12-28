-- And to the Typographer once more, without changing anything.
return function(D)
    local K = require("comfort_kit")
    D.ok("works again", K.typographer and K.get("leave_books") == nil and K.get("mark_style") == "ribbon")
    D.ui:handleEvent(require("ui/event"):new("ComfortType"))
    D.w(0.4)
    D.ok("opens", D.find("comfort_type"))
    D.closeAll()
    D.done()
    D.ui:onClose()
    G_reader_settings:flush()
end
