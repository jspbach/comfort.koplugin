-- Removes files that an earlier install left in the plugin's folder.
--
-- An update is unpacked over the old version, so files that a new version no longer has would stay there for ever. They do no harm, but
-- they take up space and confuse anyone who looks. Nothing the reader made is ever in this folder.
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")

---@class Sweep
local Sweep = {}

---Removes files and folders. Names that aren't there are skipped.
---@param folder string   the plugin's folder
---@param names string[]  what to remove, as paths inside that folder; a folder goes with everything in it
function Sweep.remove(folder, names)
    for _i, name in ipairs(names) do
        local path = folder .. "/" .. name
        if lfs.attributes(path, "mode") == "directory" then
            ffiUtil.purgeDir(path)
        else
            os.remove(path)
        end
    end
end

---Removes what versions before 1.0.0 kept directly in the plugin's folder: `comfort_*.lua` and the icons, which are in `src/` now.
---Leaves everything else alone, also files in `icons/` that aren't Comfort's. Costs one look at the disk if there is nothing to do.
---@param folder string  the plugin's folder
function Sweep.oldLayout(folder)
    if not lfs.attributes(folder .. "/comfort_kit.lua") then -- every old version had this file
        return
    end
    local old = {}
    for name in lfs.dir(folder) do
        if name:find("^comfort_%l+%.lua$") then -- "comfort_kit.lua", but not "main.lua" or "my_comfort_notes.lua"
            old[#old + 1] = name
        end
    end
    for name in lfs.dir(folder .. "/src/icons") do
        if name:find("%.svg$") then -- an icon, "search.svg"; not the folder's own entries "." and ".."
            old[#old + 1] = "icons/" .. name
        end
    end
    Sweep.remove(folder, old)
    os.remove(folder .. "/icons") -- a folder only goes if it is empty by now
end

return Sweep
