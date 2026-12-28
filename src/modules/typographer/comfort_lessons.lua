-- Lessons: what the Type tab says. All of it is in lessons/*.md, which anyone can read and change without knowing Lua:
-- the names of the settings, their order, which ones show at first, and every explanation. lessons/README.md says how.
--
-- Opening the tab reads the files and finds their headings. The text under one is turned into a page when somebody asks for it.
local DataStorage = require("datastorage")
local Kit = require("src/shared/comfort_kit")
local Utf8Proc = require("ffi/utf8proc")
local lfs = require("libs/libkoreader-lfs")

---One heading of a lesson file, with the text under it.
---@class LessonEntry
---@field name string      the heading without its ids and its star: "Contrast"
---@field level number     how many # it has: 2 for a group, 3 for a lesson or a font card
---@field ids string[]     what it belongs to: settings, or in a font file the names of the font
---@field shown boolean    true if it has a star: the setting shows at first
---@field file LessonFile
---@field topic string     the file's name without number and ending: "letters" for "1-letters.md"
---@field is_font boolean  true in the files for font cards, whose names begin with "fonts"
---@field sample? string   fonts only: the line to show the font with
---@field group? string    fonts only: the name of the "##" heading above it, such as "Thai"
---@field text string      the whole file; its own part goes from `from` to `to`
---@field from number      the first byte after the heading
---@field to number        the last byte before the next heading, or the end of the file

---@class LessonFile
---@field dir string   its folder, without a slash at the end
---@field name string  "1-letters.md"
---@field path string  both together

---Everything the lesson files hold.
---@class LessonIndex
---@field all LessonEntry[]                 in reading order
---@field by table<string, LessonEntry>     the lesson for a setting, by the setting's id
---@field name table<string, LessonEntry>   by topic and heading, written together: "lettersContrast"
---@field fonts { name: string, entry: LessonEntry }[]  every name on a font card, as plainName makes it
---@field samples { group: string, line: string?, topic: string }[]  the "##" headings of the font files, with their sample line

---@class Lessons
---@field repo string  where readers can send corrections
local Lessons = {}
Lessons.repo = "github.com/jspbach/comfort.koplugin"

-- ---- reading the files ---------------------------------------------------

---The folders with lessons: the plugin's, then the reader's own. The reader's come last, so that they win. A plugin update
---never touches that folder.
local function folders() return { Kit.dir .. "/lessons", DataStorage:getDataDir() .. "/comfort-lessons" } end

---Lists the lesson files, in the order of their names within each folder.
---@return LessonFile[] found
---@return string stamp  all paths, dates and sizes in one text. It is different as soon as a file is
local function files()
    local found, stamp = {}, {}
    for _i, dir in ipairs(folders()) do
        local names = {}
        if lfs.attributes(dir, "mode") == "directory" then
            for name in lfs.dir(dir) do
                -- ends in ".md" and doesn't begin with "." or "_": "1-letters.md", but not "._1-letters.md", which macOS
                -- leaves behind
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

---Takes a heading apart: "Contrast `font_gamma` ★" is called "Contrast", belongs to "font_gamma", and shows at first.
---@param heading string  the line without its #
---@param level number    how many # it had
---@param file LessonFile
---@return LessonEntry entry  without its text; the caller adds that
local function parseHeading(heading, level, file)
    local entry = { level = level, file = file, ids = {}, shown = heading:find("★", 1, true) ~= nil }
    -- what is between two backticks: "Sarabun `Sarabun, TH Sarabun New`" gives "Sarabun, TH Sarabun New"
    for quoted in heading:gmatch("`([^`]*)`") do
        -- the parts between commas: "Sarabun" and " TH Sarabun New"
        for id in quoted:gmatch("[^,]+") do
            entry.ids[#entry.ids + 1] = id:match("^%s*(.-)%s*$") -- without the spaces around it: "TH Sarabun New"
        end
    end
    -- the name is the rest: no backticks and what is in them, no star, one space for several, none around it
    entry.name = heading:gsub("`[^`]*`", ""):gsub("★", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
    return entry
end

---Reads a file and adds its headings to a list, each knowing where its text is. A file that can't be opened adds nothing.
---@param file LessonFile
---@param all LessonEntry[]  the list, in reading order
local function readFile(file, all)
    local handle = io.open(file.path, "r")
    if not handle then
        return
    end
    -- the line break in front lets the pattern below find a heading in the first line too
    local text = "\n" .. handle:read("*a"):gsub("\r", "")
    handle:close()
    local last
    -- a line that begins with two # or more: "\n### Contrast `font_gamma`" gives "###" and "Contrast `font_gamma`".
    -- The empty brackets give places in the text: that of the line break before the heading, and that of the one after it.
    for start, marks, heading, stop in text:gmatch("()\n(##+)%s+([^\n]*)()") do
        if last then
            last.to = start
        end
        last = parseHeading(heading, #marks, file)
        last.text, last.from, last.to = text, stop, #text
        all[#all + 1] = last
    end
end

---The text under a heading, as it is in the file.
local function textOf(entry) return entry.text:sub(entry.from, entry.to) end

-- Words that tell the files of one font apart, in the order in which they are taken off the end of a name.
local STYLES = { "regular", "normal", "book", "roman", "medium", "bold", "italic", "variable", "vf", "wght", "r" }

---A font's name without what differs from file to file, for comparing: "NotoSerifSC-Regular.otf" and "Noto Serif SC" both give
---"notoserifsc".
---@param name string  a font's name, or the path of its file
---@return string
local function plainName(name)
    name = name
        :gsub("^.*/", "") -- the folders: "/fonts/Bitter.ttf" gives "Bitter.ttf"
        :gsub("%.[ot]t[fc]$", "") -- the ending: .otf, .ttf, .otc or .ttc
        :gsub("%[.*%]", "") -- the axes of a variable font: "Bitter[wght]" gives "Bitter"
        :gsub("^[NK][VF] ", "") -- two letters that some collections for e-readers put in front: "NV Bitter", "KF Bitter"
    name = Utf8Proc.lowercase(Utf8Proc.normalize_NFC(name))
    for _i, style in ipairs(STYLES) do
        -- the style with the space, _ or - before it, at the end: "bitter-regular" gives "bitter"
        name = name:gsub("[%s_%-]" .. style .. "$", "")
    end
    return (name:gsub("[%s_%-%.]", "")) -- spaces, _, - and dots anywhere: "noto serif sc" gives "notoserifsc"
end

-- ============================================================================
-- CORE: Which heading belongs to what
--
-- Puts all headings in order and ties them to settings and fonts. A "###" heading in the reader's own folder replaces the
-- plugin's with the same name in the same file: its text, star and sample. The ids stay the plugin's. A "##" is always added.
-- To change what a heading can say about itself, or what the reader's own files may replace, start here.
-- ============================================================================

-- The last index, and the stamp of the files it was made from
local kept, kept_stamp

---Everything in the lesson files. They are read again only when one has changed, so an edit on the device shows the next time
---the tab opens. The result is shared: don't change it.
---@return LessonIndex
function Lessons.index()
    local list, stamp = files()
    if stamp == kept_stamp then
        return kept
    end
    local all, index = {}, { all = {}, by = {}, fonts = {}, name = {}, samples = {} }
    for _i, file in ipairs(list) do
        readFile(file, all)
    end
    local group_sample, group -- of the last "##" in a font file
    for _i, entry in ipairs(all) do
        -- without the number in front and the ending: "1-letters.md" gives "letters"
        entry.topic = entry.file.name:gsub("^%d+%-", ""):gsub("%.md$", "")
        entry.is_font = entry.topic:sub(1, 5) == "fonts"
        if entry.is_font then
            -- the sample is a line that begins with ">": "> The quick brown fox" gives "The quick brown fox".
            -- Under a "##" it holds for all cards of the group, under a "###" for that card.
            local sample = textOf(entry):match("\n> ([^\n]+)")
            if entry.level == 2 then
                group_sample, group = sample, entry.name
                index.samples[#index.samples + 1] = { group = group, line = sample, topic = entry.topic }
            end
            entry.sample, entry.group = sample or group_sample, group
        end
        local before = entry.level > 2 and index.name[entry.topic .. entry.name]
        if before then -- the reader's own replaces the plugin's, in its place
            before.text, before.from, before.to, before.file, before.shown, before.sample =
                entry.text, entry.from, entry.to, entry.file, entry.shown, entry.sample
        else
            index.all[#index.all + 1] = entry
            index.name[entry.topic .. entry.name] = entry
            for _j, id in ipairs(entry.ids) do
                if entry.is_font then
                    index.fonts[#index.fonts + 1] = { name = plainName(id), entry = entry }
                else
                    index.by[id] = entry
                end
            end
        end
    end
    kept, kept_stamp = index, stamp
    return index
end

-- ============================================================================
-- CORE: Which card belongs to a font
--
-- Lessons.font answers when a name fits, Lessons.nearest guesses when none does.
-- To change which names count as the same, see plainName above. To change what makes two fonts alike, change the weights in
-- Lessons.nearest.
-- ============================================================================

---The card for a font. First what the reader chose; then the longest name on a card that one of the font's names begins with,
---so that "EB Garamond Cursive" finds "EB Garamond", and "Noto Sans Thai" isn't taken for "Noto Sans".
---@param names string[]  what the font calls itself, and its file. The first is its name in KOReader
---@return LessonEntry? card  nil if no name fits, or if the reader said that none does
function Lessons.font(names)
    local chosen = Kit.get("font_cards", {})[names[1]]
    if chosen ~= nil then
        return chosen and Lessons.index().name[chosen] or nil
    end
    local best
    for _i, name in ipairs(names) do
        name = plainName(name)
        for _j, font in ipairs(Lessons.index().fonts) do
            if name:sub(1, #font.name) == font.name and (not best or #font.name > #best.name) then
                best = font
            end
        end
    end
    return best and best.entry
end

---Remembers which card the reader chose for a font. Lessons.font then gives that one.
---@param face string          the font's name in KOReader
---@param entry? LessonEntry  nil for "none of these"
function Lessons.chooseCard(face, entry)
    local chosen = Kit.get("font_cards", {})
    chosen[face] = entry and entry.topic .. entry.name or false
    Kit.set("font_cards", chosen)
end

---Cuts a name into all its pieces of three bytes, which are letters in Latin names: "abc" gives "  a", " ab", "abc" and "bc ".
---The spaces around it make its beginning count more.
---@param name string
---@return table<string, boolean> found  the pieces, each once
---@return number count                  how many there are
local function pieces(name)
    local found, count = {}, 0
    name = "  " .. name .. " "
    for i = 1, #name - 2 do
        local piece = name:sub(i, i + 2)
        if not found[piece] then
            found[piece], count = true, count + 1
        end
    end
    return found, count
end

---How alike two names are, from 0 to 1: the share of pieces they have in common.
---@param own table<string, boolean>  the pieces of one name
---@param own_count number            how many
---@param name string                 the other name
---@return number
local function alike(own, own_count, name)
    local other, other_count = pieces(name)
    local common = 0
    for piece in pairs(own) do
        common = common + (other[piece] and 1 or 0)
    end
    return 2 * common / (own_count + other_count)
end

---How alike two fonts look, from 0 to 1, by the measurements on a card.
---@param measured? table      what Measure.font found for the font, in parts of the letter size
---@param entry LessonEntry  the card
---@return number  0.3 if one of the two isn't measured: no opinion
local function shapeLikeness(measured, entry)
    -- the comment with the numbers: "<!-- measured: 41 141 38 8.1 3.1 32 -->" gives "41 141 38 8.1 3.1 32 "
    local line = textOf(entry):match("<!%-%- measured: ([^>]*)%-%->") or ""
    local on_card = {}
    for number in line:gmatch("%S+") do -- what is between spaces: "41", "141"…
        on_card[#on_card + 1] = tonumber(number)
    end
    if not (measured and #on_card == 6) then
        return 0.3
    end
    -- the same six for the font, in percent and in the order of the card
    local own = {
        measured.x * 100, -- x-height
        (measured.rise + measured.drop) / measured.x * 100, -- reach above and below, as a share of the x-height
        measured.width * 100,
        measured.thick * 100, -- thick strokes
        measured.thin * 100, -- thin strokes
        measured.dark * 100, -- darkness of a line
    }
    local usual_difference = { 5, 25, 4, 1.5, 2, 4 } -- between two fonts, for each of the six
    local distance = 0
    for i, usual in ipairs(usual_difference) do
        -- 1 for a usual difference; 3 at most, so that one odd number doesn't decide alone
        distance = distance + math.min(3, math.abs(own[i] - on_card[i]) / usual)
    end
    return math.max(0, 1 - distance / 9) -- 9 is one and a half times the usual difference in all six
end

---A card that may fit a font.
---@class NearCard
---@field entry LessonEntry
---@field by string     why: "name" if the names are alike, else "shape"
---@field name number   how alike the names are, 0 to 1
---@field score number  name and shape together, 0 to 1

---The cards nearest to a font that has none. Only cards of a script that the font has letters for.
---@param names string[]    the font's names, as for Lessons.font
---@param measured? table   what Measure.font found; nil if the font couldn't be measured
---@param covers fun(text: string?): boolean?  whether the font has the letters of a text. Called with the sample of each group
---@param most number       how many cards to give at most
---@return NearCard[] cards  best first; empty if the font has the letters of no group
function Lessons.nearest(names, measured, covers, most)
    local index, best, usable = Lessons.index(), {}, {}
    for _i, sample in ipairs(index.samples) do
        usable[sample.group] = covers(sample.line)
    end

    -- the names: for each card, the best match between any name of the font and any name on the card
    local own_names = {}
    for i, name in ipairs(names) do
        local found, count = pieces(plainName(name))
        own_names[i] = { found, count }
    end
    for _i, font in ipairs(index.fonts) do
        local entry = font.entry
        if usable[entry.group] then
            local likeness = 0
            for _j, own in ipairs(own_names) do
                likeness = math.max(likeness, alike(own[1], own[2], font.name))
            end
            if not best[entry] or likeness > best[entry].name then
                best[entry] = { entry = entry, name = likeness }
            end
        end
    end

    -- the shapes, and both together: a name says a little more than a shape
    local list = {}
    for entry, found in pairs(best) do
        found.by = found.name > 0.4 and "name" or "shape"
        found.score = 0.6 * found.name + 0.4 * shapeLikeness(measured, entry)
        list[#list + 1] = found
    end
    table.sort(list, function(one, other)
        if one.score ~= other.score then
            return one.score > other.score
        end
        return one.entry.name < other.entry.name
    end)
    for i = #list, most + 1, -1 do
        list[i] = nil
    end
    return list
end

-- ---- the text of a lesson -------------------------------------------------

---Finds a heading by its name.
---@param topic string  the file's name without number and ending, such as "typefaces"
---@param name string   the heading
---@return LessonEntry? entry  nil if there is none
function Lessons.about(topic, name) return Lessons.index().name[topic .. name] end

---Who wrote a lesson, for the line at its end.
---@param entry LessonEntry
---@return string? author  the name in the lesson. Without one: "" for the plugin's lessons, nil for the reader's own
function Lessons.by(entry)
    -- "<!-- by: Lan Anh -->" gives "Lan Anh"
    local name = textOf(entry):match("<!%-%- by: (.-) %-%->")
    return name or entry.file.dir == folders()[1] and "" or nil
end

---The text of a lesson as Markdown, without what is only for this file: comments and a font's sample line.
---@param entry LessonEntry
---@return string markdown  no empty lines at the start and the end
function Lessons.markdown(entry)
    local text = textOf(entry):gsub("<!%-%-.-%-%->", "") -- every comment: "<!-- by: Lan Anh -->"
    if entry.is_font then
        -- the line that begins with ">": it is shown large, in the font itself
        text = text:gsub("\n> [^\n]+", "")
    end
    return text:match("^%s*(.-)%s*$") -- without the spaces and line breaks around it
end

---Turns straight quotes, which are easier to type, into curly ones: "Hi", it's gives “Hi”, it’s.
local function curlQuotes(text)
    -- A double quote after a space, "(" or "*" opens; every other one closes. The space in front lets a quote at the very
    -- start open, and is taken off at the end.
    return (" " .. text):gsub('([%s%(%*])"', "%1“"):gsub('"', "”"):gsub("'", "’"):sub(2)
end

---Turns Markdown into HTML for a page.
---@param markdown string
---@return string html  the Markdown itself if KOReader can't convert it
function Lessons.html(markdown)
    markdown = curlQuotes(markdown)
    return require("apps/filemanager/lib/md")(markdown, {}) or markdown
end

return Lessons
