-- Typesetting dictionary entries: text in, HTML out, no KOReader needed.
-- Dictionaries come with hard-coded colours, tiny grey print and every sense run together with <br>. These
-- functions keep the words and give all of them one layout: number in the margin, example indented below.
--
-- An entry comes out as a few blocks, each a <div> with a class that the stylesheet in comfort_dict.lua knows:
--
--   say      /rʌn/                      how it sounds
--   pos      v.                         the kind of word
--   sense    1  to move fast on foot    a numbered sense, with its number in the margin
--   ex          "she ran home"          an example
--   line     from Old English rinnan    anything else
--
-- HTML is searched with Lua patterns, not read by a real parser. A pattern that finds nothing leaves the entry as it was.
---@class Typeset
local Typeset = {}

-- ---- style attributes --------------------------------------------------

-- ============================================================================
-- CORE: Which colours are too pale for e-ink
--
-- Greys become one dark grey, or black if they were nearly black. Other colours keep their hue but are darkened until they are no
-- lighter than LIGHTEST. If dictionary text is still hard to read, or too dark, change the numbers here.
-- ============================================================================

local NEARLY_BLACK, LIGHTEST = 60, 95 -- brightness as the eye sees it, from 0 (black) to 255 (white)

---Makes a CSS colour dark enough for e-ink.
---@param color string  "#ccc" and "#cccccc" are understood
---@return string       a colour like "#444444". An rgb() colour always becomes a middle grey; a name such as "red" is returned as it is.
function Typeset.readable(color)
    -- a colour code: "#cccccc" gives "cccccc"
    local hex = color:match("^#(%x+)$")
    if hex and #hex == 3 then
        hex = hex:gsub(".", "%0%0") -- each digit twice: "4af" gives "44aaff"
    end
    if not hex or #hex ~= 6 then
        return color:find("^rgba?%(") and "#777777" or color -- "rgb(200, 200, 200)" or "rgba(0, 0, 0, .5)"
    end
    local red, green, blue = tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
    -- the eye sees green as much brighter than blue
    local brightness = 0.3 * red + 0.59 * green + 0.11 * blue
    local is_grey = math.max(red, green, blue) - math.min(red, green, blue) < 40
    if is_grey then
        return brightness < NEARLY_BLACK and "#000000" or "#444444"
    end
    local darken = math.min(1, LIGHTEST / math.max(1, brightness))
    return ("#%02X%02X%02X"):format(red * darken, green * darken, blue * darken)
end

-- Never kept: font and spacing are the reader's choice, and opacity makes text pale.
local DROP = { ["line-height"] = true, ["font-family"] = true, ["letter-spacing"] = true, opacity = true }
-- Not kept in a label, which is a small coloured box in the text.
local BOX = { display = true, width = true, border = true, padding = true, ["margin-left"] = true }

---Cleans the value of a `style` attribute: "color:#ccc;font-size:.7em;opacity:.5" gives "color:#444444;font-size:0.88em".
---MuPDF, which draws the page, gives an inline-block a line of its own, so labels become ordinary text. Backgrounds go, and a box
---without its background needs no padding.
---@param style string
---@return string  "" if nothing is left
local function cleanStyle(style)
    local kept = {}
    local label = style:find("inline-block", 1, true) ~= nil
    local boxed = label or style:find("background", 1, true) ~= nil
    -- each declaration: "font-size: 0.8em; color:#ccc" gives "font-size" and "0.8em", then "color" and "#ccc"
    for name, value in style:gmatch("([%w%-]+)%s*:%s*([^;]+)") do
        name = name:lower()
        if name == "color" then
            kept[#kept + 1] = "color:" .. Typeset.readable(value)
        elseif name == "font-size" then
            -- a size in em: "0.7em" gives 0.7, ".7em" too. It is kept between 0.88 and 1.2; "80%" and "12px" stay as they are.
            local size = tonumber(value:match("^([%d%.]*%.?%d+)em$"))
            kept[#kept + 1] = "font-size:" .. (size and math.max(0.88, math.min(1.2, size)) .. "em" or value)
        -- "background", "background-color" and the like; "border-radius"
        elseif DROP[name] or name:find("^background") or name:find("^border%-radius") then
            name = nil -- nothing is kept
        elseif not (label and BOX[name]) and not (boxed and name == "padding") then
            kept[#kept + 1] = name .. ":" .. value
        end
    end
    return table.concat(kept, ";")
end

-- A block with space at its left. Catches the tag without its end, and the space in em:
-- '<div style="padding-left:1.4em">' gives '<div style="padding-left:1.4em' and "1.4".
local PADDED_BLOCK = '(<div style="[^"]-padding%-left:([%d%.]+)em[^"]*)">'
-- The start of a marker that is pulled to the left, out of its block: '<span style="display:inline-block;margin-left:-1.4em">'
local PULLED_OUT = '<span style="display:inline%-block;[^"]-margin%-left:%-[^"]*">'

---Hangs numbers and arrows in the margin in a way that MuPDF knows.
---The web way is a block with space at its left, whose first child, the marker, is pulled back into that space. In print the first
---line of the block starts further left instead: a negative `text-indent`. So
---    <div style="padding-left:1.4em"><span style="display:inline-block;margin-left:-1.4em">1.</span><span>to move
---becomes
---    <div style="padding-left:1.4em;text-indent:-1.4em"><span style="display:inline-block;margin-left:-1.4em">1.</span>&nbsp;<span>to move
---@param html string
---@return string
local function hangMarkers(html)
    -- the marker is plain text, as above, and another tag follows it at once
    html = html:gsub(
        PADDED_BLOCK .. "(" .. PULLED_OUT .. ")(.-</span>)(<%w)",
        function(block_start, indent, marker, text, after)
            if text:find("<span", 1, true) then -- the marker holds a span of its own: `after` is not its end yet
                return nil
            end
            return block_start .. ";text-indent:-" .. indent .. 'em">' .. marker .. text .. "&nbsp;" .. after
        end
    )
    -- the marker holds a span of its own, for example a coloured arrow: '…margin-left:-1.4em"><span style="color:#999">▸</span></span>'
    return (
        html:gsub(
            PADDED_BLOCK .. "(" .. PULLED_OUT .. "<span[^>]*>[^<]*</span></span>)",
            '%1;text-indent:-%2em">%3&nbsp;&nbsp;'
        )
    )
end

-- ---- entries -----------------------------------------------------------

---Calls a function for each line of some HTML, without the spaces around it. Empty lines are left out.
---@param html string  its lines end with <br>
---@param handle fun(line: string)
local function eachLine(html, handle)
    -- "<br>", "<BR />" and the like become a zero byte, which no text contains. Then each line is all bytes up to the next zero byte:
    -- "one<br/>two" gives "one", then "two".
    for line in (html:gsub("<[bB][rR]%s*/?>", "\0") .. "\0"):gmatch("(%Z*)%z") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "") -- without spaces before and after: "  one " gives "one"
        if line ~= "" then
            handle(line)
        end
    end
end

---Puts HTML in a block with a class.
local function block(class, html) return '<div class="' .. class .. '">' .. html .. "</div>" end

-- ============================================================================
-- CORE: What a line of an entry is
--
-- A numbered sense, a quoted example, or neither. To make another dictionary's senses or examples stand out, teach `classify` how
-- they begin. For one that marks them with its own tags instead of line breaks, see Typeset.entry.
-- ============================================================================

---Puts one line of an entry into its block.
---@param line string  HTML
---@return string
local function classify(line)
    -- a number in a tag of its own: '<span class="n">2.</span> to manage' gives "2" and "to manage"
    local number, rest = line:match("^<span[^>]*>(%d+)%.</span>%s*(.*)$")
    if not number then
        -- a plain number: "2. to manage" gives "2" and "to manage"
        number, rest = line:match("^(%d+)%.%s+(.+)$")
    end
    if number then
        return block("sense", '<span class="num">' .. number .. "</span> " .. rest)
    end
    -- italics that begin with a quotation mark, written out or as HTML's name for it: '<i>“she ran home”</i>'
    if line:find("^<i[^>]*>&ldquo;") or line:find("^<i[^>]*>“") then
        return block("ex", line)
    end
    return block("line", line)
end

---Puts every line of some HTML into its block.
---@param html string  its lines end with <br>
---@return string
local function lines(html)
    local out = {}
    eachLine(html, function(line) out[#out + 1] = classify(line) end)
    return table.concat(out)
end

---Makes plain text safe to put into HTML: "a < b" gives "a &lt; b".
---@param text string
---@return string
function Typeset.escape(text)
    -- the three characters that mean something in HTML
    return (text:gsub("[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" }))
end

-- ============================================================================
-- CORE: Which dictionaries' layouts are known
--
-- Plain text is split into lines. HTML made from Wiktionary is recognised by its tags, step by step. Any other HTML that has blocks of
-- its own keeps its layout, and only its styles are cleaned. To support another dictionary, add a step here.
-- ============================================================================

---Turns a dictionary's answer into HTML with Comfort's layout.
---@param result { definition: string?, is_html: boolean? }  one of KOReader's results
---@return string html  "" if there is no definition
function Typeset.entry(result)
    local html = result.definition or ""
    if not result.is_html then -- plain text: every line break is meant
        return lines(Typeset.escape(html):gsub("\n", "<br>"))
    end
    html = html
        :gsub("^%s+", "") -- spaces at the start
        -- white words that nobody should see, there for searching: '<font color="white">ran</font>'
        :gsub(
            "<[fF][oO][nN][tT] color=[\"']white[\"']>.-</[fF][oO][nN][tT]>",
            ""
        )
        :gsub("^%-%s+", "") -- a dash before the entry: "- to move" gives "to move"

    -- Wiktionary: <div>/how it sounds/</div>, then <div><i>n.</i> 1. … <br/> example <br/> 2. … </div> for each kind of word
    -- how it sounds, in this very grey: '<div style="color:#666666">/rʌn/</div>' gives "/rʌn/"
    html = html:gsub('<div style="color:#666666">([^<]*)</div>', '<div class="say">%1</div>')
    -- a kind of word and its senses: '<div><i>v.</i> <span>1.</span> to move<br/>…</div>' gives "<i>v.</i>" and "<span>1.</span> to move<br/>…"
    html = html:gsub(
        "<div>(<i>[^<]*</i>)%s*(<span[^>]*>%d+%.</span>.-)</div>",
        function(kind, senses) return block("pos", kind) .. lines(senses) end
    )

    if not html:find("<div") then -- no blocks at all: only line breaks hold it together
        html = lines(html)
    end
    -- Labels are kept apart by margins, which cleanStyle takes away. A space goes between two of them instead:
    -- '</span><span style="display:inline-block' becomes '</span> <span style="display:inline-block'.
    html = html:gsub("</span><span([^>]-)inline%-block", "</span> <span%1inline-block")
    -- an empty box that only takes up room: '<span style="display:inline-block;width:1em"></span>'
    html = hangMarkers(html):gsub('<span style="display:inline%-block;width:[^"]*"></span>', "&nbsp;&nbsp;")
    return (
                -- every tag with a style: '<span class="n" style="color:#ccc">' gives '<span class="n"' and "color:#ccc"
html:gsub('(<[^>]-)%sstyle="([^"]*)"', function(tag, style)
            style = cleanStyle(style)
            return style == "" and tag or tag .. ' style="' .. style .. '"'
        end)
    )
end

-- ---- stylesheets and names ---------------------------------------------

---Keeps a dictionary's own stylesheet from reaching the others on the same page, and darkens its pale colours.
---"body, b { color: #ccc }" for the class "d1" becomes ".d1,.d1 b{ color: #444444 }".
---Leaves out backgrounds, comments, and every rule with an "@".
---@param css string
---@param class string  the class of the block that holds this dictionary's entries
---@return string
function Typeset.scope(css, class)
    local out = {}
    css = css:gsub("/%*.-%*/", "") -- comments: "/* old */"
    -- each rule: "p, li { margin: 0 }" gives "p, li " and "{ margin: 0 }"
    for selectors, rules in css:gmatch("([^{}]+)(%b{})") do
        if not selectors:find("@", 1, true) then
            local scoped = {}
            for selector in selectors:gmatch("[^,]+") do -- "p, li" gives "p", then " li"
                selector = selector:gsub("^%s+", ""):gsub("%s+$", "") -- without spaces before and after
                -- a rule for the whole page is meant for the whole block, so these words go and what follows them stays:
                local rest = selector:match("^html%s+body(.*)$") -- "html body b" gives " b"
                    or selector:match("^body(.*)$") -- "body" gives ""
                    or selector:match("^html(.*)$") -- "html b" gives " b"
                scoped[#scoped + 1] = "." .. class .. (rest or " " .. selector)
            end
            rules = rules
                :gsub("background[^;}]*;?", "") -- "background-color: #eee;"
                -- "color: #ccc" gives "color: " and "#ccc"; "border-color: #ccc" is darkened too
                :gsub(
                    "(color%s*:%s*)([^;}%s]+)",
                    function(name, value) return name .. Typeset.readable(value) end
                )
            out[#out + 1] = table.concat(scoped, ",") .. rules
        end
    end
    return table.concat(out, "\n")
end

---A dictionary's name, short enough for a tab. "Từ điển Trung-Việt β (trung) v1.0 (zh-vi)" becomes "Trung-Việt β".
---Bare language codes read better as "FR → EN", or "EN" for a dictionary in its own language.
---@param name string  as KOReader gives it
---@return string      never empty unless `name` is; at most 24 bytes, except that a first word is never cut
function Typeset.shortName(name)
    -- two language codes and nothing else: "fr-en" gives "fr" and "en"
    local from, to = name:match("^(%l%l)%-(%l%l)$")
    if from then
        return from == to and from:upper() or from:upper() .. " → " .. to:upper()
    end
    -- without brackets, "(zh-vi)" and "[2020]", and without a version, " v1.0" or " 2.4.1"
    local short = name:gsub("%b()", ""):gsub("%b[]", ""):gsub("%sv?%d+%.%d[%d%.]*", "")
    -- words that every dictionary has in its name, in the languages seen so far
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
    -- several spaces become one; spaces, dashes and colons at both ends go: " - Oxford: " gives "Oxford"
    short = short:gsub("%s+", " "):gsub("^[%s%-–:]+", ""):gsub("[%s%-–:]+$", "")
    if short == "" then
        short = name
    end
    if #short > 24 then
        short = short:sub(1, 24):gsub("%s*[^%s]*$", "") -- without the last word, which may be cut: "Big Everyth" gives "Big"
        if short == "" then
            short = name:match("^[^%s]+") or name -- the first word, however long
        end
    end
    return short
end

return Typeset
