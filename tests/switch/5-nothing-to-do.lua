-- Back again with nothing to clean: not a word.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    local lfs = require("libs/libkoreader-lfs")
    D.w(1)
    D.ok("no question", D.top() == D.ui and not D.find("comfort_leave"))
    D.ok("swept", Kit.get("edition") == "comfort" and not lfs.attributes(Kit.dir .. "/lessons"))
    D.done()
end
