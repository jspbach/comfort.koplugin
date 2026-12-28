-- The export format: text that a person can read and a ten-line script can parse. Version 1. It may gain sections and facts,
-- but nothing in it is ever renamed or given another meaning: an export from today has to be readable in twenty years.
--
--   # a remark
--   [a section]
--   name: a fact
--       and its next line, indented by four spaces
--   setting = JSON
local JSON = require("rapidjson")

local Plain = {}

-- sections = { { name, "# remark" | { "fact", text } | { "setting", value, json = true }, … }, … }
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
                out[#out + 1] = line[1] .. ": " .. tostring(line[2]):gsub("\r\n?", "\n"):gsub("\n", "\n    ")
            end
        end
        out[#out + 1] = ""
    end
    return table.concat(out, "\n")
end

-- { { name = "a section", facts = { fact = text }, settings = { setting = value } }, … }. Skips what it doesn't understand.
function Plain.read(text)
    local sections, section, fact, blank = {}, nil, nil, 0
    text = text:gsub("^\239\187\191", ""):gsub("\r\n?", "\n")
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local more = line:match("^    (.*)$")
        local name = line:match("^%[(.+)%]%s*$")
        local setting, json = line:match("^([^%s=#]+) = (.+)$")
        local key, value = line:match("^([^%s:#][^:]*): (.*)$")
        if more and fact then
            section.facts[fact] = section.facts[fact] .. ("\n"):rep(blank + 1) .. more
            blank = 0
        elseif line:find("^%s*$") then
            blank = blank + 1 -- an editor may have trimmed an empty line inside a fact
        else
            fact, blank = nil, 0
            if name then
                section = { name = name, facts = {}, settings = {} }
                sections[#sections + 1] = section
            elseif section and setting then
                local ok, decoded = pcall(JSON.decode, json)
                if ok and decoded ~= JSON.null then
                    section.settings[setting] = decoded
                end
            elseif section and key then
                section.facts[key], fact = value, key
            end
        end
    end
    return sections
end

return Plain
