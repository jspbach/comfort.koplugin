-- The export format: text that a person can read and a ten-line script can parse. Version 1. It may gain sections and facts,
-- but nothing in it is ever renamed or given another meaning: an export from today has to be readable in twenty years.
--
--   # a remark
--   [a section]
--   name: a fact
--       and its next line, indented by four spaces
--   setting = JSON
local JSON = require("rapidjson")

---@class Plain
local Plain = {}

---A section to write. [1] is its name. Each further item is one of these:
---    "# a remark"                          a text, written as it is; the "#" is up to the caller
---    { "fact", text }                      left out if the text is nil or empty
---    { "setting", value, json = true }     any value that JSON can hold
---@alias SectionToWrite table

---Turns sections into text.
---A name of a fact must have no ":" in it, and a name of a setting no "=", "#" or space; otherwise it can't be read back.
---@param sections SectionToWrite[]
---@return string
function Plain.write(sections)
    local out = {}
    for _i, section in ipairs(sections) do
        out[#out + 1] = "[" .. section[1] .. "]"
        for i = 2, #section do
            local line = section[i]
            if type(line) == "string" then
                out[#out + 1] = line
            elseif line.json then
                out[#out + 1] = line[1] .. " = " .. JSON.encode(line[2], { sort_keys = true })
            elseif line[2] ~= nil and line[2] ~= "" then
                -- Every kind of line end ("\r\n", "\r") becomes "\n", and each further line of the text is indented by four spaces:
                -- "one\r\ntwo" is written as "one\n    two".
                out[#out + 1] = line[1] .. ": " .. tostring(line[2]):gsub("\r\n?", "\n"):gsub("\n", "\n    ")
            end
        end
        out[#out + 1] = ""
    end
    return table.concat(out, "\n")
end

---A section that was read.
---@class Section
---@field name string
---@field facts table<string, string>    texts, with "\n" between their lines
---@field settings table<string, any>    values, decoded from JSON

-- ============================================================================
-- CORE: How a line of an export is understood
--
-- Exports of every age must stay readable, also after someone opened them in an editor. So this may learn to understand more, but must
-- never understand an old line in a new way.
-- ============================================================================

---Reads the text of an export. Skips every line that it doesn't understand, and everything before the first section.
---@param text string
---@return Section[]  in the order of the text; empty if it holds none. If a name comes twice in a section, the last one counts.
function Plain.read(text)
    -- `open_fact` is the name of the fact that the next indented line belongs to, `blank_lines` how many empty lines came since.
    local sections, section, open_fact, blank_lines = {}, nil, nil, 0
    -- without the mark that some editors put at the start of a file (three bytes, EF BB BF), and with "\n" at the end of every line
    text = text:gsub("^\239\187\191", ""):gsub("\r\n?", "\n")
    -- line by line: "a\nb\n" gives "a", then "b"
    for line in (text .. "\n"):gmatch("(.-)\n") do
        -- the next line of a fact, indented by four spaces: "    and more" gives "and more"
        local more = line:match("^    (.*)$")
        -- the start of a section: "[highlight 1]" gives "highlight 1"
        local name = line:match("^%[(.+)%]%s*$")
        -- a setting: "size = 12" gives "size" and "12". Not a remark, "# size = 12", and not a fact that begins with "=": "text: = 5 apples".
        local setting, json = line:match("^([^%s=#]*[^%s=#:]) = (.+)$")
        -- a fact: "chapter: 3: The Whale" gives "chapter" and "3: The Whale". Not a remark, and not an indented line.
        local key, value = line:match("^([^%s:#][^:]*): (.*)$")
        if more and open_fact then
            section.facts[open_fact] = section.facts[open_fact] .. ("\n"):rep(blank_lines + 1) .. more
            blank_lines = 0
        elseif line:find("^%s*$") then -- nothing but spaces, or nothing at all
            blank_lines = blank_lines + 1 -- an editor may have trimmed an empty line inside a fact
        else
            open_fact, blank_lines = nil, 0
            if name then
                section = { name = name, facts = {}, settings = {} }
                sections[#sections + 1] = section
            elseif section and setting then
                local ok, decoded = pcall(JSON.decode, json)
                if ok and decoded ~= JSON.null then
                    section.settings[setting] = decoded
                end
            elseif section and key then
                section.facts[key], open_fact = value, key
            end
        end
    end
    return sections
end

return Plain
