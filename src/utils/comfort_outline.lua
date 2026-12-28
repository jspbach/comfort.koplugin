-- Outline: the book's contents as a tree, built once and then only looked up.
-- KOReader gives a flat list of { depth, page, title, xpointer } in reading order. What our screens ask is about the
-- tree in it: which part holds this page, where does it end, what comes after it. One pass answers all of that.
local Kit = require("src/shared/comfort_kit")

---One entry of the contents, and its place in the tree. Entries are named by their index in `Outline.nodes`.
---@class OutlineNode
---@field index number        its own index
---@field depth number        KOReader's depth. Some books skip depths, so use `level` to compare
---@field level number        how deep it really is in the tree; 1 = outermost
---@field page number         the page it starts on
---@field last number         its last page, with everything inside it; never before `page`
---@field stop number         index of the first entry after it and everything inside it; one past the end if there is none
---@field parent? number      index of the entry it is in; nil on the outermost level
---@field children number     how many entries are directly inside it
---@field title string        on one line, without spaces around it; may be empty
---@field xpointer? string    its exact place in the text, in books that flow (EPUB)
---@field opening? string|false  its first words, once `Outline:opening` has looked; false = there is nothing to show

---@class Outline
---@field nodes OutlineNode[]  in reading order, with the same indexes as KOReader's own list
---@field source table        KOReader's list that this was made from
---@field total number        how many pages the book has
local Outline = {}
Outline.__index = Outline

-- ============================================================================
-- CORE: From KOReader's flat list to a tree
--
-- Decides which entry is inside which, and where each one ends. If a book's contents show the wrong nesting, or a chapter
-- the wrong last page, start here.
-- ============================================================================

---Builds the tree in one pass with a stack of open entries. An entry is closed by the next one that is not deeper; that is
---when its end is known. Every entry is opened and closed once, so this takes time in proportion to the contents.
---
---    depth 1  Book I        opened, stays open
---    depth 2    Chapter 1   opened inside Book I
---    depth 2    Chapter 2   closes Chapter 1, opened inside Book I
---    depth 1  Book II       closes Chapter 2 and Book I
---@param toc table[]  KOReader's list
---@param total number  how many pages the book has
---@return OutlineNode[]
local function build(toc, total)
    local nodes, open = {}, {} -- `open` holds indexes, the outermost entry first
    ---`last_page` can lie before the entry when the next one starts on the same page: then its own page is its last.
    local function close(i, stop, last_page)
        nodes[i].stop = stop
        nodes[i].last = math.max(nodes[i].page, last_page)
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
            -- line breaks become a space, and spaces at both ends go: " Part\nOne " gives "Part One"
            title = entry.title:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", ""),
            parent = parent,
            children = 0,
        }
        if parent then
            nodes[parent].children = nodes[parent].children + 1
        end
        open[#open + 1] = i
    end
    while #open > 0 do -- what is still open runs to the end of the book
        close(table.remove(open), #toc + 1, total)
    end
    return nodes
end

---The outline of the open book. Kept in `ui.comfort_outline` and made again only when the contents or the number of pages
---changed. KOReader makes a new table whenever the contents change, so the table itself says if ours is still good.
---@param ui ReaderUI
---@return Outline  without entries if the book has no contents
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

-- ============================================================================
-- CORE: Which entry a page belongs to
--
-- Every screen that names a chapter asks here: the contents, the reading bar and the scrubber. To change what counts as
-- "the chapter of this page", for example where two of them share a page, start here.
-- ============================================================================

---The entry a page is in: the first one that starts on it, else the last one that started before it. That is the innermost
---one, a chapter rather than the part around it, except on a page where both start.
---@param page number
---@return number? i  its index; nil before the first entry, and in a book without contents
function Outline:at(page)
    local nodes = self.nodes
    local i = Kit.firstWhere(#nodes, function(index) return nodes[index].page >= page end)
    if nodes[i] and nodes[i].page == page then
        return i
    end
    return i > 1 and i - 1 or nil
end

---The entry on one level of the tree that holds a page.
---@param page number
---@param level number  1 = outermost
---@return OutlineNode? node  nil if the page is in no entry that deep
function Outline:sectionAt(page, level)
    local i = self:at(page)
    while i and self.nodes[i].level > level do
        i = self.nodes[i].parent
    end
    return i and self.nodes[i].level == level and self.nodes[i] or nil
end

-- ---- what to call an entry -----------------------------------------------

---The title of the entry a page is in.
---@param page number
---@return string title  "" if there is none
function Outline:titleAt(page)
    local i = self:at(page)
    return i and self.nodes[i].title or ""
end

---The parts around an entry, the outermost first: "Book I › Part II".
---@param i number  the entry's index; it must exist
---@return string path  "" for an entry on the outermost level
function Outline:pathTo(i)
    local names, node = {}, self.nodes[self.nodes[i].parent]
    while node do
        table.insert(names, 1, node.title)
        node = self.nodes[node.parent]
    end
    return table.concat(names, " › ")
end

---Whether a title says nothing by itself, so that the first words of the chapter should stand beside it.
---@param title string
---@return boolean
function Outline.isBare(title)
    -- nothing but digits, letters of Roman numerals, dots, spaces and "§": "X", "12." and "§ 4", but not "Chapter 1"
    return title == "" or title:find("^[%dIVXLCDMivxlcdm%.%s§]+$") ~= nil
end

local OPENING_BYTES = 52 -- how much of a chapter's beginning is shown

---How a chapter with a bare title begins: "Prince Vasíli kept the promise…" for the chapter `X`. Read from the book once,
---when first asked for, and kept in the node: reading is the slow part.
---@param ui ReaderUI
---@param i number  the entry's index; it must exist
---@return string? opening  nil if the title says enough, if the entry has others inside it, if the book has fixed pages
---  (PDF), if the entry starts on the book's last page, or if nothing could be read
function Outline:opening(ui, i)
    local node = self.nodes[i]
    if node.opening == nil then
        node.opening = false
        if node.children == 0 and node.xpointer and Outline.isBare(node.title) and ui.rolling then
            -- the text from the title to the end of its page
            local ok, text = pcall(function()
                local document = ui.document
                local page_end = node.page < self.total and document:getPageXPointer(node.page + 1)
                return page_end and document:getTextFromXPointers(node.xpointer, page_end)
            end)
            -- On one line: every run of spaces and line breaks becomes one space, and none is left in front.
            -- A page is 2,000 bytes, so cut it first.
            text = ok and text and text:sub(1, 200):gsub("%s+", " "):gsub("^ ", "") or ""
            if node.title ~= "" and text:sub(1, #node.title) == node.title then
                -- without the title, and without the dots and spaces after it: "X. Prince" gives "Prince"
                text = text:sub(#node.title + 1):gsub("^[%s%.]+", "")
            end
            if #text > OPENING_BYTES then
                -- the last word, probably cut in the middle, and the space before it: "kept the prom" gives "kept the"
                text = text:sub(1, OPENING_BYTES):gsub("%s*[^%s]*$", "") .. "…"
            end
            node.opening = text ~= "" and text ~= "…" and text or false
        end
    end
    return node.opening or nil
end

return Outline
