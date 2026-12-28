-- Lessons: what the Type tab says. All of it is in lessons/*.md, which anyone can read and change without knowing Lua:
-- the names of the settings, their order, which ones show at first, and every explanation. lessons/README.md says how.
--
-- Opening the tab reads only the headings. The text under one is turned into a page when somebody asks for it.
local DataStorage = require("datastorage")
local K = require("comfort_kit")
local Utf8Proc = require("ffi/utf8proc")
local lfs = require("libs/libkoreader-lfs")

local Lessons = {}
Lessons.repo = "github.com/jspbach/comfort.koplugin"

-- Yours come last, so that they win: a plugin update never touches that folder.
local function folders() return { K.dir .. "/lessons", DataStorage:getDataDir() .. "/comfort-lessons" } end

local function files()
    local found, stamp = {}, {}
    for _i, dir in ipairs(folders()) do
        local names = {}
        if lfs.attributes(dir, "mode") == "directory" then
            for name in lfs.dir(dir) do
                if name:match("^[^._].*%.md$") and name ~= "README.md" then
                    names[#names + 1] = name
                end
            end
        end
        table.sort(names)
        for _j, name in ipairs(names) do
            local path = dir .. "/" .. name
            found[#found + 1] = { dir = dir, name = name, path = path }
            stamp[#stamp + 1] = path .. (lfs.attributes(path, "modification") or 0) .. lfs.attributes(path, "size")
        end
    end
    return found, table.concat(stamp)
end

-- "### Contrast `font_gamma` ★" → an entry with a name, its ids, and whether it shows at first.
local function entry(line, level, file)
    local e = { level = level, file = file, ids = {}, shown = line:find("★", 1, true) ~= nil }
    for quoted in line:gmatch("`([^`]*)`") do
        for id in quoted:gmatch("[^,]+") do
            e.ids[#e.ids + 1] = id:match("^%s*(.-)%s*$")
        end
    end
    e.name = line:gsub("`[^`]*`", ""):gsub("★", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
    return e
end

-- Every entry in reading order, each knowing where its text is.
local function read(file, all)
    local handle = io.open(file.path, "r")
    if not handle then
        return
    end
    local text = "\n" .. handle:read("*a"):gsub("\r", "")
    handle:close()
    local last
    for start, marks, line, stop in text:gmatch("()\n(##+)%s+([^\n]*)()") do
        if last then
            last.to = start
        end
        last = entry(line, #marks, file)
        last.text, last.from, last.to = text, stop, #text
        all[#all + 1] = last
    end
end

-- A font's name without what differs from file to file: "NotoSerifSC-Regular.otf" and "Noto Serif SC" are the same.
local STYLES = { "regular", "normal", "book", "roman", "medium", "bold", "italic", "variable", "vf", "wght", "r" }
local function plain(name)
    name = name:gsub("^.*/", ""):gsub("%.[ot]t[fc]$", ""):gsub("%[.*%]", ""):gsub("^[NK][VF] ", "")
    name = Utf8Proc.lowercase(Utf8Proc.normalize_NFC(name))
    for _i, style in ipairs(STYLES) do
        name = name:gsub("[%s_%-]" .. style .. "$", "")
    end
    return (name:gsub("[%s_%-%.]", ""))
end

-- { all = entries in order, by = { id = entry }, fonts = names, name = { heading = entry },
-- samples = groups of fonts with a line to show them with }.
-- Read again only when a file changed, so an edit on the device shows the next time the tab opens.
local kept, kept_stamp
function Lessons.index()
    local list, stamp = files()
    if stamp == kept_stamp then
        return kept
    end
    local all, index = {}, { all = {}, by = {}, fonts = {}, name = {}, samples = {} }
    for _i, file in ipairs(list) do
        read(file, all)
    end
    local sample, group
    for _i, e in ipairs(all) do
        e.topic = e.file.name:gsub("^%d+%-", ""):gsub("%.md$", "")
        e.is_font = e.topic:sub(1, 5) == "fonts"
        if e.is_font then -- "> a line": the sample of one card, or of all cards under a "##"
            local line = e.text:sub(e.from, e.to):match("\n> ([^\n]+)")
            if e.level == 2 then
                sample, group = line, e.name
                index.samples[#index.samples + 1] = { group = group, line = line, topic = e.topic }
            end
            e.sample, e.group = line or sample, group
        end
        local before = e.level > 2 and index.name[e.topic .. e.name]
        if before then -- yours replaces ours, in its place
            before.text, before.from, before.to, before.file, before.shown, before.sample =
                e.text, e.from, e.to, e.file, e.shown, e.sample
        else
            index.all[#index.all + 1] = e
            index.name[e.topic .. e.name] = e
            for _j, id in ipairs(e.ids) do
                if e.is_font then
                    index.fonts[#index.fonts + 1] = { name = plain(id), entry = e }
                else
                    index.by[id] = e
                end
            end
        end
    end
    kept, kept_stamp = index, stamp
    return index
end

-- ---- which card belongs to a font --------------------------------------------

-- `names` = what the font calls itself, and its file. First what the reader chose; then the longest name on a card that one
-- of these begins with, so that "EB Garamond Cursive" finds "EB Garamond", and "Noto Sans Thai" isn't taken for "Noto Sans".
function Lessons.font(names)
    local chosen = K.get("font_cards", {})[names[1]]
    if chosen ~= nil then
        return chosen and Lessons.index().name[chosen] or nil
    end
    local best
    for _i, name in ipairs(names) do
        name = plain(name)
        for _j, font in ipairs(Lessons.index().fonts) do
            if name:sub(1, #font.name) == font.name and (not best or #font.name > #best.name) then
                best = font
            end
        end
    end
    return best and best.entry
end
function Lessons.chooseCard(face, entry)
    local chosen = K.get("font_cards", {})
    chosen[face] = entry and entry.topic .. entry.name or false
    K.set("font_cards", chosen)
end

-- How alike two names are, from 0 to 1: the share of three-letter pieces they have in common.
local function pieces(name)
    local found, n = {}, 0
    name = "  " .. name .. " "
    for i = 1, #name - 2 do
        local piece = name:sub(i, i + 2)
        if not found[piece] then
            found[piece], n = true, n + 1
        end
    end
    return found, n
end
local function alike(a, na, b)
    local other, nb = pieces(b)
    local common = 0
    for piece in pairs(a) do
        common = common + (other[piece] and 1 or 0)
    end
    return 2 * common / (na + nb)
end

-- The cards nearest to a font without one: { { entry, by = "name" or "shape" } }, best first.
-- covers(text) says whether the font has these letters; measured = Measure.font's numbers, compared with those on the cards.
function Lessons.nearest(names, measured, covers, most)
    local index, best, usable = Lessons.index(), {}, {}
    for _i, sample in ipairs(index.samples) do
        usable[sample.group] = covers(sample.line)
    end
    local mine = {}
    for i, name in ipairs(names) do
        local found, n = pieces(plain(name))
        mine[i] = { found, n }
    end
    for _i, font in ipairs(index.fonts) do
        local entry = font.entry
        if usable[entry.group] then
            local name = 0
            for _j, own in ipairs(mine) do
                name = math.max(name, alike(own[1], own[2], font.name))
            end
            if not best[entry] or name > best[entry].name then
                best[entry] = { entry = entry, name = name }
            end
        end
    end
    local list = {}
    for entry, found in pairs(best) do
        local numbers = {}
        for number in (entry.text:sub(entry.from, entry.to):match("<!%-%- measured: ([^>]*)%-%->") or ""):gmatch("%S+") do
            numbers[#numbers + 1] = tonumber(number)
        end
        local shape = 0.3 -- not measured: no opinion
        if measured and #numbers == 6 then
            local own = { measured.x * 100, (measured.rise + measured.drop) / measured.x * 100, measured.width * 100 }
            own[4], own[5], own[6] = measured.thick * 100, measured.thin * 100, measured.dark * 100
            local far = 0
            for i, usual in ipairs({ 5, 25, 4, 1.5, 2, 4 }) do -- how much fonts usually differ in each
                far = far + math.min(3, math.abs(own[i] - numbers[i]) / usual)
            end
            shape = math.max(0, 1 - far / 9)
        end
        found.by = found.name > 0.4 and "name" or "shape"
        found.score = 0.6 * found.name + 0.4 * shape
        list[#list + 1] = found
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.entry.name < b.entry.name
    end)
    for i = #list, most + 1, -1 do
        list[i] = nil
    end
    return list
end

function Lessons.about(topic, name) return Lessons.index().name[topic .. name] end

-- Who wrote it: "<!-- by: Name -->" in the lesson. Ours without a name are Claude's; the reader's own say nothing.
function Lessons.by(e)
    local name = e.text:sub(e.from, e.to):match("<!%-%- by: (.-) %-%->")
    return name or e.file.dir == folders()[1] and "" or nil
end
function Lessons.markdown(e)
    local text = e.text:sub(e.from, e.to):gsub("<!%-%-.-%-%->", "")
    if e.is_font then
        text = text:gsub("\n> [^\n]+", "") -- it is shown large, in the font itself
    end
    return text:match("^%s*(.-)%s*$")
end
-- Straight quotes are easier to type, and wrong on the page.
local function curl(text) return (" " .. text):gsub('([%s%(%*])"', "%1“"):gsub('"', "”"):gsub("'", "’"):sub(2) end
function Lessons.html(markdown)
    markdown = curl(markdown)
    return require("apps/filemanager/lib/md")(markdown, {}) or markdown
end

return Lessons
