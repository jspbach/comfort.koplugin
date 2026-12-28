-- Outline: the book's contents as a tree, built once and then only looked up.
-- KOReader gives a flat list of { depth, page, title, xpointer } in reading order. What our screens ask is about the
-- tree in it: which part holds this page, where does it end, what comes after it. One pass answers all of that.
local K = require("comfort_kit")

local Outline = {}
Outline.__index = Outline

-- One pass with a stack of open entries. An entry is closed by the next one that is not deeper; that is when
-- its end is known. Every entry is opened and closed once, so this takes time in proportion to the contents.
--   parent    index of the entry it belongs to, or nil
--   stop      index of the first entry after it and everything inside it
--   last      its last page
--   children  how many entries are directly inside it
local function build(toc, total)
    local nodes, open = {}, {}
    local function close(i, stop, last)
        nodes[i].stop = stop
        nodes[i].last = math.max(nodes[i].page, last)
    end
    for i, entry in ipairs(toc) do
        while #open > 0 and nodes[open[#open]].depth >= entry.depth do
            close(table.remove(open), i, entry.page - 1)
        end
        local parent = open[#open]
        nodes[i] = {
            index = i,
            depth = entry.depth,
            level = #open + 1, -- counted, not copied: some books skip depths
            page = entry.page,
            xpointer = entry.xpointer,
            title = entry.title:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", ""),
            parent = parent,
            children = 0,
        }
        if parent then
            nodes[parent].children = nodes[parent].children + 1
        end
        open[#open + 1] = i
    end
    while #open > 0 do
        close(table.remove(open), #toc + 1, total)
    end
    return nodes
end

-- KOReader makes a new table whenever the contents change, so the table itself says if ours is still good.
function Outline.of(ui)
    ui.toc:fillToc()
    local toc, total = ui.toc.toc or {}, ui.document:getPageCount()
    local cached = ui.comfort_outline
    if cached and cached.source == toc and cached.total == total then
        return cached
    end
    local outline = setmetatable({ source = toc, total = total, nodes = build(toc, total) }, Outline)
    ui.comfort_outline = outline
    return outline
end

-- The entry a page is in: the first one that starts on it, else the last one that started before it.
function Outline:at(page)
    local nodes = self.nodes
    local i = K.firstWhere(#nodes, function(n) return nodes[n].page >= page end)
    if nodes[i] and nodes[i].page == page then
        return i
    end
    return i > 1 and i - 1 or nil
end

-- The entry on `level` (1 = outermost) that holds a page.
function Outline:sectionAt(page, level)
    local i = self:at(page)
    while i and self.nodes[i].level > level do
        i = self.nodes[i].parent
    end
    return i and self.nodes[i].level == level and self.nodes[i] or nil
end

function Outline:titleAt(page)
    local i = self:at(page)
    return i and self.nodes[i].title or ""
end

-- "Book I › Part II": the parts around an entry.
function Outline:pathTo(i)
    local names, node = {}, self.nodes[self.nodes[i].parent]
    while node do
        table.insert(names, 1, node.title)
        node = self.nodes[node.parent]
    end
    return table.concat(names, " › ")
end

-- "X", "12." or "§ 4": a title that says nothing by itself.
function Outline.isBare(title) return title == "" or title:find("^[%dIVXLCDMivxlcdm%.%s§]+$") ~= nil end

-- How a chapter with a bare title begins: `X`, "Prince Vasíli kept the promise…". Read once, when first shown.
function Outline:opening(ui, i)
    local node = self.nodes[i]
    if node.opening == nil then
        node.opening = false
        if node.children == 0 and node.xpointer and Outline.isBare(node.title) and ui.rolling then
            local ok, text = pcall(function()
                local doc = ui.document
                local to = node.page < self.total and doc:getPageXPointer(node.page + 1)
                return to and doc:getTextFromXPointers(node.xpointer, to)
            end)
            text = ok and text and text:sub(1, 200):gsub("%s+", " "):gsub("^ ", "") or "" -- a page is 2,000 bytes; 52 are shown
            if node.title ~= "" and text:sub(1, #node.title) == node.title then
                text = text:sub(#node.title + 1):gsub("^[%s%.]+", "")
            end
            if #text > 52 then
                text = text:sub(1, 52):gsub("%s*[^%s]*$", "") .. "…"
            end
            node.opening = text ~= "" and text ~= "…" and text or false
        end
    end
    return node.opening or nil
end

return Outline
