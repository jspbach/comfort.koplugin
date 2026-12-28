-- A KOReader that lacks functions we need: those parts are off, the rest works.
-- remove: apps/reader/modules/readerthumbnail:cancelPageThumbnailRequests,apps/reader/modules/readerbookmark:getBookmarkPageString
return function(D)
    local Kit = require("src/shared/comfort_kit")
    D.ok(
        "scrubber off, with a reason",
        Kit.off.scrub and Kit.off.scrub:find("cancelPageThumbnailRequests"),
        Kit.off.scrub
    )
    D.ok("list off", Kit.off.list)
    D.ok("others on", Kit.on("search") and Kit.on("highlight") and Kit.on("pin") and Kit.on("palette"))
    D.ui.search:onShowFulltextSearchInput()
    D.w(0.5)
    D.ok("search still opens", D.top() ~= D.ui)
    D.closeAll()
    D.done()
end
