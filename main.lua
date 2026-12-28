-- Comfort: quieter in-book screens for KOReader.
-- Every part has its own file and switch (Tools > More tools > Comfort). See docs/DEVELOPMENT.md.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("gettext")
local Kit = require("src/shared/comfort_kit")
local Palette = require("src/modules/marks/comfort_palette")
require("src/modules/navigation/comfort_footnote")
local Pin = require("src/modules/navigation/comfort_pin")
require("src/modules/marks/comfort_highlight")
require("src/modules/marks/comfort_notes")
require("src/modules/navigation/comfort_search")
local Mark = require("src/modules/marks/comfort_bookmark")
require("src/modules/marks/comfort_list")
local Scrub = require("src/modules/navigation/comfort_scrub")
require("src/modules/navigation/comfort_bar")
require("src/modules/navigation/comfort_toc")
require("src/modules/dictionary/comfort_dict")
-- one or the other: what the Typographer edition adds, or the way back from it
local Type = Kit.typographer and require("src/modules/typographer/comfort_type")
local Leave = not Kit.typographer and require("src/modules/data/comfort_leave")

-- After an update from before 1.0.0, whose files were all in the plugin's own folder. If it fails, they stay, and nothing else changes.
pcall(require("src/utils/comfort_sweep").oldLayout, Kit.dir)

-- ---- the first start ever ------------------------------------------------

local first_run = not Kit.get("first_run_done")
if first_run then
    Kit.set("before", { -- so that uninstalling can put it back
        footnotes = G_reader_settings:readSetting("footnote_link_in_popup"),
        colors = require("util").tableDeepCopy(G_reader_settings:readSetting("highlight_custom_colors") or {}),
    })
    G_reader_settings:makeTrue("footnote_link_in_popup") -- off by default in KOReader
    Kit.set("first_run_done", true)
end
if not Kit.get("palette") then
    Palette.save()
end

---The plugin as KOReader sees it. KOReader makes one for each opened book, and calls the `on…` functions below for its events.
---@class Comfort
---@field ui ReaderUI  the open book
local Comfort = WidgetContainer:extend({ name = "comfort", is_doc_only = true })

-- ============================================================================
-- CORE: What starts when a book opens, and in which order
--
-- Most parts put themselves in place when their file is loaded, at the top of this file. What needs the open book starts here, in the
-- order in which KOReader calls these functions: `init`, then `onDocSettingsLoad` with the book's settings, then `onReaderReady`
-- when the first page is laid out. To start a new part, or to add a gesture for it, start here.
-- Each start is a Kit.try of its own, so that a part that fails doesn't take the others with it.
-- ============================================================================

---Starts what has to be in place before the book's settings are read, and registers the menu and the gestures.
---Looks and type is only for books whose text flows (`ui.rolling`), such as EPUB.
function Comfort:init()
    if Kit.gone then -- uninstalled, but KOReader hasn't restarted yet: Kit.on is false for every part
        return
    end
    Kit.try("palette", Palette.apply, self.ui.highlight)
    self.ui.menu:registerToMainMenu(self)
    if Type and self.ui.rolling then
        Kit.try("type", Type.setup, self.ui)
        Kit.set("edition", "typographer") -- so that the other edition knows what to look for
        Kit.set("leave_books", nil)
        Kit.set("leave_later", nil)
    end
    self.ui:registerPostReaderReadyCallback(function() Kit.try("pin", Pin.restore, self.ui) end)
    Dispatcher:registerAction(
        "comfort_return",
        { category = "none", event = "ComfortReturn", title = _("Return to pinned page"), reader = true }
    )
    Dispatcher:registerAction(
        "comfort_scrub",
        { category = "none", event = "ComfortScrub", title = _("Look around the book"), reader = true }
    )
    if Type then
        Dispatcher:registerAction(
            "comfort_type",
            { category = "none", event = "ComfortType", title = _("Looks and type"), rolling = true }
        )
    end
end

---In the Comfort edition: cleans a book that the Typographer edition left its settings in, before KOReader uses them.
---@param settings table  the book's settings, KOReader's DocSettings
function Comfort:onDocSettingsLoad(settings)
    if Leave and not Kit.gone then
        Kit.try("leave", Leave.beforeReading, settings)
    end
end

---Starts the parts that need the laid out book. After the very first start, also offers to bring back an earlier export.
function Comfort:onReaderReady()
    if Kit.gone then
        return
    end
    if Leave and self.ui.rolling then
        Kit.try("leave", Leave.ready, self.ui)
    end
    Kit.try("pin", Pin.setup, self.ui)
    Kit.try("bookmark", Mark.setup, self.ui)
    Kit.try("scrub", Scrub.setup, self.ui)
    if first_run then
        first_run = false
        Kit.try("data", require("src/modules/data/comfort_import").welcome, self.ui)
    end
end

---Writes the pinned place to the book's settings, whenever KOReader saves them.
function Comfort:onSaveSettings()
    if not Kit.gone then
        Kit.try("pin", Pin.save, self.ui)
    end
end

-- ---- gestures ------------------------------------------------------------
-- The reader can put these on any gesture. `true` tells KOReader that the event was handled.

---Goes back to the pinned page.
---@return boolean?  nil if the return button is off
function Comfort:onComfortReturn()
    if Kit.on("pin") then
        Pin.goBack(self.ui)
        return true
    end
end

---Opens the scrubber.
---@return boolean?  nil if it is off
function Comfort:onComfortScrub()
    if Kit.on("scrub") then
        Scrub.show(self.ui)
        return true
    end
end

---Opens the window for looks and type.
---@return boolean?  nil if it is off or this edition doesn't have it
function Comfort:onComfortType()
    if Type and Kit.on("type") then
        Type.show(self.ui)
        return true
    end
end

---Tells the window for looks and type that the book has been laid out anew, so that it can show the new measures.
function Comfort:onDocumentRerendered()
    if Type and not Kit.gone then
        Kit.try("type", Type.laidOut, self.ui)
    end
end
Comfort.onDocumentPartiallyRerendered = Comfort.onDocumentRerendered

-- ---- the menu ------------------------------------------------------------

---Adds Comfort's menu to KOReader's, under Tools > More tools. KOReader calls it each time it builds its menu.
---@param items table  KOReader's menu, by name; gets a new entry `comfort`
function Comfort:addToMainMenu(items)
    local function redraw() UIManager:setDirty(self.ui.dialog, "ui") end
    ---On or off for one part. It is grey if the part switched itself off; a long press then gives the reason.
    local function switch(key, text)
        return {
            text_func = function() return Kit.off[key] and text .. " " .. _("(off: KOReader changed)") or text end,
            help_text = Kit.off[key],
            enabled_func = function() return not Kit.off[key] end,
            checked_func = function() return Kit.on(key) end,
            callback = function()
                Kit.set(key, not Kit.get(key, true))
                redraw()
            end,
        }
    end
    ---One of several values for a setting. `value` is the one that this line stands for.
    local function choice(key, default, value, text)
        return {
            text = text,
            radio = true,
            checked_func = function() return Kit.get(key, default) == value end,
            callback = function()
                Kit.set(key, value)
                redraw()
            end,
        }
    end
    ---On or off for a setting that isn't a part of its own.
    local function toggle(key, default, text)
        return {
            text = text,
            checked_func = function() return Kit.get(key, default) end,
            callback = function() Kit.set(key, not Kit.get(key, default)) end,
        }
    end
    -- What only one of the two editions has. It goes above the switches of the parts.
    local parts = {}
    if Type then
        parts[1] = switch("type", _("Looks and type"))
    elseif self.ui.rolling and Leave.pending(self.ui) then
        parts[1] = {
            text = _("Clean up after the Typographer edition"),
            callback = function() Leave.show(self.ui) end,
        }
    end
    items.comfort = {
        text = Kit.typographer and _("Comfort, Typographer edition") or _("Comfort"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Look around the book"),
                enabled_func = function() return Kit.on("scrub") end,
                callback = function() Scrub.show(self.ui) end,
            },
            {
                text = _("Highlight colours"),
                enabled_func = function() return not Kit.off.palette end,
                callback = function() Palette.show(self.ui) end,
                separator = true,
            },
            switch("bar", _("Reading bar")),
            switch("footnote", _("Footnote sheet")),
            switch("pin", _("Return button")),
            switch("scrub", _("Scrubber")),
            switch("toc", _("Contents")),
            switch("dict", _("Dictionary sheet")),
            switch("highlight", _("Highlight bar")),
            switch("notes", _("Note editor")),
            switch("list", _("List of highlights and bookmarks")),
            switch("search", _("Search box and results")),
            switch("bookmark", _("Coloured bookmarks")),
            {
                text = _("Options"),
                sub_item_table = {
                    toggle("scrub_swipe", true, _("Swipe up from the bottom opens the scrubber")),
                    toggle("dict_justify", false, _("Justify dictionary text")),
                    {
                        text = _("Return button position"),
                        sub_item_table = {
                            choice("pin_place", "auto", "auto", _("Where it covers no text")),
                            choice("pin_place", "auto", "bottom", _("Bottom")),
                            choice("pin_place", "auto", "top", _("Top")),
                        },
                    },
                    {
                        text = _("Bookmark shape"),
                        sub_item_table = {
                            choice("mark_style", "flag", "flag", _("Flag on the side edge")),
                            choice("mark_style", "flag", "ribbon", _("Ribbon from the top")),
                        },
                    },
                },
            },
        },
    }
    for _i, item in ipairs(parts) do
        -- third: after "Look around the book" and "Highlight colours"
        table.insert(items.comfort.sub_item_table, 3, item)
    end
    table.insert(items.comfort.sub_item_table, {
        text = _("Your data"),
        separator = true,
        sub_item_table = {
            {
                text = _("Export everything"),
                help_text = _(
                    "Every highlight, note and bookmark, your colours, looks and settings, as plain files that need no KOReader."
                ),
                callback = function() require("src/modules/data/comfort_export").show(self.ui) end,
            },
            {
                text = _("Bring back an export"),
                help_text = _(
                    "Settings, colours, looks, and what this book has lost. Nothing you have now is deleted."
                ),
                callback = function() require("src/modules/data/comfort_import").show(self.ui) end,
                separator = true,
            },
            {
                text = _("Uninstall Comfort"),
                help_text = _("Offers a copy of everything, undoes what Comfort did, deletes it, and reports."),
                callback = function() require("src/modules/data/comfort_uninstall").show(self.ui) end,
            },
        },
    })
    table.insert(items.comfort.sub_item_table, {
        text = T(_("Version: %1"), Kit.edition.version),
        enabled = false,
    })
end

return Comfort
