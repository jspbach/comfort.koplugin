-- Typesetting dictionary entries: text in, HTML out, no KOReader needed.
-- Dictionaries come with hard-coded colours, tiny grey print and every sense run together with <br>. These
-- functions keep the words and give all of them one layout: number in the margin, example indented below.
local Typeset = {}

-- ---- style attributes --------------------------------------------------

-- Pale colours vanish on e-ink. Greys become one dark grey; other colours keep their hue but are darkened.
function Typeset.readable(color)
    local hex = color:match("^#(%x+)$")
    if hex and #hex == 3 then
        hex = hex:gsub(".", "%0%0")
    end
    if not hex or #hex ~= 6 then
        return color:find("^rgba?%(") and "#777777" or color
    end
    local r, g, b = tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
    local light = 0.3 * r + 0.59 * g + 0.11 * b
    if math.max(r, g, b) - math.min(r, g, b) < 40 then
        return light < 60 and "#000000" or "#444444"
    end
    local scale = math.min(1, 95 / math.max(1, light))
    return ("#%02X%02X%02X"):format(r * scale, g * scale, b * scale)
end

-- MuPDF gives an inline-block a line of its own, so small labels must become ordinary text; boxes without their
-- background need no padding.
local DROP = { ["line-height"] = true, ["font-family"] = true, ["letter-spacing"] = true, opacity = true }
local BOX = { display = true, width = true, border = true, padding = true, ["margin-left"] = true }
local function cleanStyle(style)
    local kept = {}
    local label = style:find("inline-block", 1, true) ~= nil
    local boxed = label or style:find("background", 1, true) ~= nil
    for name, value in style:gmatch("([%w%-]+)%s*:%s*([^;]+)") do
        name = name:lower()
        if name == "color" then
            kept[#kept + 1] = "color:" .. Typeset.readable(value)
        elseif name == "font-size" then
            local size = tonumber(value:match("^([%d%.]*%.?%d+)em$"))
            kept[#kept + 1] = "font-size:" .. (size and math.max(0.88, math.min(1.2, size)) .. "em" or value)
        elseif DROP[name] or name:find("^background") or name:find("^border%-radius") then
            name = nil -- nothing is kept
        elseif not (label and BOX[name]) and not (boxed and name == "padding") then
            kept[#kept + 1] = name .. ":" .. value
        end
    end
    return table.concat(kept, ";")
end

-- A number or arrow hung in the margin the web way: a padded block whose first child is pulled back out of it.
-- The print way does the same and MuPDF knows it: a negative indent on the block.
local function hangMarkers(html)
    html = html:gsub(
        '(<div style="[^"]-padding%-left:([%d%.]+)em[^"]*)">(<span style="display:inline%-block;[^"]-margin%-left:%-[^"]*">)(.-</span>)(<%w)',
        function(block_start, indent, marker, text, after)
            if text:find("<span", 1, true) then -- the marker holds a span of its own: `after` is not its end yet
                return nil
            end
            return block_start .. ";text-indent:-" .. indent .. 'em">' .. marker .. text .. "&nbsp;" .. after
        end
    )
    return (
        html:gsub(
            '(<div style="[^"]-padding%-left:([%d%.]+)em[^"]*)">(<span style="display:inline%-block;[^"]-margin%-left:%-[^"]*"><span[^>]*>[^<]*</span></span>)',
            '%1;text-indent:-%2em">%3&nbsp;&nbsp;'
        )
    )
end

-- ---- entries -----------------------------------------------------------

local function eachLine(html, handle)
    for line in (html:gsub("<[bB][rR]%s*/?>", "\0") .. "\0"):gmatch("(%Z*)%z") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then
            handle(line)
        end
    end
end

local function block(class, html) return '<div class="' .. class .. '">' .. html .. "</div>" end

-- One line of an entry: a numbered sense, a quoted example, or neither.
local function classify(line)
    local number, rest = line:match("^<span[^>]*>(%d+)%.</span>%s*(.*)$")
    if not number then
        number, rest = line:match("^(%d+)%.%s+(.+)$")
    end
    if number then
        return block("sense", '<span class="num">' .. number .. "</span> " .. rest)
    end
    if line:find("^<i[^>]*>&ldquo;") or line:find("^<i[^>]*>“") then
        return block("ex", line)
    end
    return block("line", line)
end

local function lines(html)
    local out = {}
    eachLine(html, function(line) out[#out + 1] = classify(line) end)
    return table.concat(out)
end

function Typeset.escape(text) return (text:gsub("[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" })) end

-- result = one of KOReader's: { definition, is_html }
function Typeset.entry(result)
    local html = result.definition or ""
    if not result.is_html then -- plain text: every line break is meant
        return lines(Typeset.escape(html):gsub("\n", "<br>"))
    end
    html = html
        :gsub("^%s+", "")
        :gsub("<[fF][oO][nN][tT] color=[\"']white[\"']>.-</[fF][oO][nN][tT]>", "") -- hidden words for searching
        :gsub("^%-%s+", "")
    -- <div>/how it sounds/</div>, then <div><i>n.</i> 1. … <br/> example <br/> 2. … </div> for each kind of word
    html = html:gsub('<div style="color:#666666">([^<]*)</div>', '<div class="say">%1</div>')
    html = html:gsub(
        "<div>(<i>[^<]*</i>)%s*(<span[^>]*>%d+%.</span>.-)</div>",
        function(kind, senses) return block("pos", kind) .. lines(senses) end
    )
    if not html:find("<div") then
        html = lines(html)
    end
    html = html:gsub("</span><span([^>]-)inline%-block", "</span> <span%1inline-block") -- labels had margins, now a space
    html = hangMarkers(html):gsub('<span style="display:inline%-block;width:[^"]*"></span>', "&nbsp;&nbsp;") -- spacers
    return (
        html:gsub('(<[^>]-)%sstyle="([^"]*)"', function(tag, style)
            style = cleanStyle(style)
            return style == "" and tag or tag .. ' style="' .. style .. '"'
        end)
    )
end

-- Keep one dictionary's own stylesheet from reaching the others on the same page, and its pale colours readable.
function Typeset.scope(css, class)
    local out = {}
    css = css:gsub("/%*.-%*/", "")
    for selectors, rules in css:gmatch("([^{}]+)(%b{})") do
        if not selectors:find("@", 1, true) then
            local scoped = {}
            for selector in selectors:gmatch("[^,]+") do
                selector = selector:gsub("^%s+", ""):gsub("%s+$", "")
                local rest = selector:match("^html%s+body(.*)$")
                    or selector:match("^body(.*)$")
                    or selector:match("^html(.*)$")
                scoped[#scoped + 1] = "." .. class .. (rest or " " .. selector)
            end
            rules = rules
                :gsub("background[^;}]*;?", "")
                :gsub("(color%s*:%s*)([^;}%s]+)", function(name, value) return name .. Typeset.readable(value) end)
            out[#out + 1] = table.concat(scoped, ",") .. rules
        end
    end
    return table.concat(out, "\n")
end

-- "Từ điển Trung-Việt β (trung) v1.0 (zh-vi)" is too long for a tab: "Trung-Việt β".
-- Bare language codes read better as "FR → EN", or "EN" for a dictionary in its own language.
function Typeset.shortName(name)
    local from, to = name:match("^(%l%l)%-(%l%l)$")
    if from then
        return from == to and from:upper() or from:upper() .. " → " .. to:upper()
    end
    local short = name:gsub("%b()", ""):gsub("%b[]", ""):gsub("%sv?%d+%.%d[%d%.]*", "")
    for _i, word in ipairs({
        "Từ điển ",
        "từ điển ",
        "Dictionary of ",
        " Dictionary",
        " dictionary",
        "Dictionnaire ",
    }) do
        short = short:gsub(word, "")
    end
    short = short:gsub("%s+", " "):gsub("^[%s%-–:]+", ""):gsub("[%s%-–:]+$", "")
    if short == "" then
        short = name
    end
    if #short > 24 then
        short = short:sub(1, 24):gsub("%s*[^%s]*$", "")
        if short == "" then
            short = name:match("^[^%s]+") or name
        end
    end
    return short
end

return Typeset
