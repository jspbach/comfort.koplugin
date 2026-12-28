-- Every book's settings, on disk: finding the files, reading and rewriting them, and opening a book just to read its words.
local DataStorage = require("datastorage")
local Device = require("device")
local DocSettings = require("docsettings")
local dump = require("dump")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local K = require("comfort_kit")

local Books = {}
local MOST_FILES = 200000 -- a home folder with more than this isn't a shelf of books

function Books.entries(dir)
    local ok, iterator, object = pcall(lfs.dir, dir)
    if not ok then
        return function() end
    end
    return function()
        local name
        repeat
            name = iterator(object)
        until name ~= "." and name ~= ".."
        return name, name and dir .. "/" .. name
    end
end
function Books.text(path)
    local file = io.open(path, "rb")
    if not file then
        return ""
    end
    local text = file:read("*a")
    file:close()
    return text or ""
end
function Books.data(path)
    local ok, data = pcall(dofile, path)
    return ok and type(data) == "table" and data or nil
end
-- Rewrite a settings file in place. It keeps its date, by which KOReader tells a safety copy from the real one.
function Books.rewrite(path, data)
    local date = lfs.attributes(path, "modification")
    if not util.writeToFile(dump(data, nil, true), path, true, true) then
        return false
    end
    lfs.touch(path, date, date)
    return true
end

-- Books we know by name: the open one, those that carry a note of ours, and those KOReader remembers.
function Books.known(ui)
    local list, seen = {}, {}
    local function add(path)
        if path and not seen[path] then
            seen[path], list[#list + 1] = true, path
        end
    end
    add(ui.document.file)
    for path in pairs(K.get("type_books", {})) do
        add(path)
    end
    for _i, entry in ipairs(require("readhistory").hist or {}) do
        add(entry.file)
    end
    return list
end

-- Every file in which KOReader keeps a book's settings, and their safety copies (.old). `known` = books to look at wherever they
-- are; the rest is found in KOReader's home folder and its own. Second answer: true if there were too many files to see all.
function Books.files(known)
    local found, seen, looked = {}, {}, 0
    local home = DataStorage:getFullDataDir()
    local function look(dir, all)
        if seen[dir] then
            return
        end
        seen[dir] = true
        local settings = all or dir:sub(-4) == ".sdr"
        for name, path in Books.entries(dir) do
            looked = looked + 1
            if looked > MOST_FILES then
                return
            end
            if settings and (name:find("%.lua$") or name:find("%.lua%.old$")) then
                found[#found + 1] = path
            elseif name:sub(1, 1) ~= "." and path ~= home and lfs.symlinkattributes(path, "mode") == "directory" then
                look(path)
            end
        end
    end
    local function lookFrom(dir, all)
        local path = dir and ffiUtil.realpath(dir)
        if path then
            look(path, all)
        end
    end
    for _i, file in ipairs(known) do
        for _j, place in ipairs({ "doc", "dir" }) do
            lookFrom(DocSettings:getSidecarDir(file, place))
        end
    end
    lookFrom(DataStorage:getDocSettingsDir())
    lookFrom(DataStorage:getDocSettingsHashDir())
    lookFrom(DataStorage:getHistoryDir(), true)
    lookFrom(G_reader_settings:readSetting("document_metadata_arc_folder"), true)
    lookFrom(G_reader_settings:readSetting("home_dir") or Device.home_dir)
    return found, looked > MOST_FILES
end

-- Call f(document) with a book opened for its words only: no layout, no screen. The open book is used as it is.
function Books.withDocument(ui, path, data, f)
    if ui.document and path == ui.document.file then
        return f(ui.document)
    elseif not lfs.attributes(path) then
        return
    end
    local ok, document = pcall(function() return require("document/documentregistry"):openDocument(path) end)
    if not ok or not document then
        return
    end
    local result
    ok, result = pcall(function()
        if document.requestDomVersion then -- positions in the book count its elements the way this version did
            if data.cre_dom_version then
                document:requestDomVersion(data.cre_dom_version)
            end
            document:loadDocument()
        end
        return f(document)
    end)
    document:close()
    return ok and result or nil
end

return Books
