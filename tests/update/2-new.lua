-- With this version, on the settings an old release left: nothing the reader had is gone or renamed.
return function(D)
    local Kit = require("src/shared/comfort_kit")
    local ui = D.ui
    local before = G_reader_settings:readSetting("update_test")
    D.ok("settings really came along", before)
    D.ok("four highlights", #ui.annotation.annotations == 4, #ui.annotation.annotations)
    for slot, name in pairs(before.names) do
        local now = Kit.dot(ui.highlight, slot, false, function() end).hint
        D.ok("colour name: " .. slot, now == name, name .. " -> " .. tostring(now))
    end
    for key, value in pairs(before.stored) do
        local now = Kit.get(key)
        local same = type(value) == "table" and require("util").tableEquals(value, now) or value == now
        D.ok("setting kept: " .. key, same, tostring(now))
    end
    -- old versions kept everything in the plugin's own folder: none of it is left, and nothing else is missing
    local left = {}
    for name in require("libs/libkoreader-lfs").dir(Kit.dir) do
        if name ~= "." and name ~= ".." then
            left[#left + 1] = name
        end
    end
    table.sort(left)
    D.ok(
        "no files of the old version",
        table.concat(left, " ") == "_meta.lua lessons main.lua src",
        table.concat(left, " ")
    )
    D.done()
end
