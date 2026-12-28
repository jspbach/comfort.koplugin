-- Every book's settings, on disk: finding the files, reading and rewriting them, and opening a book just to read its words.
local DataStorage = require("datastorage")
local Device = require("device")
local DocSettings = require("docsettings")
local dump = require("dump")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local Kit = require("src/shared/comfort_kit")

---@class Books
local Books = {}
local MOST_FILES = 200000 -- a home folder with more than this isn't a shelf of books

-- ---- one file or folder ----------------------------------------------------

---What is in a folder, for a `for` loop: `for name, path in Books.entries(dir) do`.
---@param dir string  without a slash at the end
---@return fun(): string?, string?  gives the name and the full path of each file and folder, in no order. Gives nothing if the folder
---                                 isn't there or can't be read.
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

---Everything in a file.
---@param path string
---@return string  "" if the file can't be read
function Books.text(path)
    local file = io.open(path, "rb")
    if not file then
        return ""
    end
    local text = file:read("*a")
    file:close()
    return text or ""
end

---The table in one of KOReader's settings files. Such a file is Lua code, and reading it runs it: use it only for KOReader's own files.
---@param path string
---@return table?  nil if the file is missing, damaged or holds something else
function Books.data(path)
    local ok, data = pcall(dofile, path)
    return ok and type(data) == "table" and data or nil
end

---Rewrites a settings file in place. It keeps its date, by which KOReader tells a safety copy from the real one.
---@param path string  a file that exists
---@param data table   all that will be in it
---@return boolean     false if it couldn't be written
function Books.rewrite(path, data)
    local date = lfs.attributes(path, "modification")
    if not util.writeToFile(dump(data, nil, true), path, true, true) then
        return false
    end
    lfs.touch(path, date, date)
    return true
end

-- ---- every book ------------------------------------------------------------

---The books that Comfort can name: the open one, those with something of Comfort's in their settings, and those in KOReader's history.
---@param ui ReaderUI
---@return string[]  paths, the open book first, each once. Some may be gone from the disk.
function Books.known(ui)
    local list, seen = {}, {}
    local function add(path)
        if path and not seen[path] then
            seen[path], list[#list + 1] = true, path
        end
    end
    add(ui.document.file)
    for path in pairs(Kit.get("type_books", {})) do
        add(path)
    end
    for _i, entry in ipairs(require("readhistory").hist or {}) do
        add(entry.file)
    end
    return list
end

-- ============================================================================
-- CORE: Where books' settings are looked for
--
-- KOReader can keep a book's settings in a folder beside the book ("Moby Dick.sdr"), or in one of its own folders. All of them are
-- searched, whatever the reader has chosen now, since the choice may have been another one before.
-- If KOReader ever adds a new place, add it at the end of this function.
-- ============================================================================

---Finds every file in which KOReader keeps a book's settings, and their safety copies (.old). It goes through whole folders, so it can
---take a while.
---@param known string[]     books to look at wherever they are; the others are found in the reader's home folder and KOReader's own
---@return string[] files    full paths
---@return boolean too_many  true if there were more files than MOST_FILES, so that some were not looked at
function Books.files(known)
    local found, seen, looked = {}, {}, 0
    local koreader_folder = DataStorage:getFullDataDir()
    ---Searches a folder and those in it. Only a folder that ends in .sdr holds settings, unless `all` says that this one does too.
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
            -- "metadata.epub.lua" and its safety copy "metadata.epub.lua.old"
            if settings and (name:find("%.lua$") or name:find("%.lua%.old$")) then
                found[#found + 1] = path
            -- not into hidden folders, KOReader's own, or links, which could lead round in circles
            elseif
                name:sub(1, 1) ~= "."
                and path ~= koreader_folder
                and lfs.symlinkattributes(path, "mode") == "directory"
            then
                look(path)
            end
        end
    end
    ---Starts a search in a folder that may be missing. The same folder under two names is searched once.
    local function lookFrom(dir, all)
        local path = dir and ffiUtil.realpath(dir)
        if path then
            look(path, all)
        end
    end
    for _i, file in ipairs(known) do
        for _j, place in ipairs({ "doc", "dir" }) do -- beside the book, and in KOReader's folder for them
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

---Opens a book only to read its words, without a layout or a screen, and closes it again. The open book is used as it is.
---@param ui ReaderUI
---@param path string  the book
---@param data table   the book's settings, from Books.data
---@param read fun(document: table): any  does the reading. An error in it is caught, but not if the book is the open one.
---@return any         what `read` returns, but nil in place of false if the book had to be opened; also nil if it is gone, can't be opened
---                    or `read` failed
function Books.withDocument(ui, path, data, read)
    if ui.document and path == ui.document.file then
        return read(ui.document)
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
        return read(document)
    end)
    document:close()
    return ok and result or nil
end

return Books
