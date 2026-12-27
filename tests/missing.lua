-- A KOReader that lacks functions we need: those parts are off, the rest works.
-- remove: apps/reader/modules/readerthumbnail:cancelPageThumbnailRequests,apps/reader/modules/readerbookmark:getBookmarkPageString
return function(D)
    local K = require("comfort_kit")
    D.ok("scrubber off, with a reason", K.off.scrub and K.off.scrub:find("cancelPageThumbnailRequests"), K.off.scrub)
    D.ok("list off", K.off.list)
    D.ok("others on", K.on("search") and K.on("highlight") and K.on("pin") and K.on("palette"))
    D.ui.search:onShowFulltextSearchInput()
    D.w(0.5)
    D.ok("search still opens", D.top() ~= D.ui)
    D.closeAll()
    D.done()
end
