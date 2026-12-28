-- Comfort: quieter in-book screens for KOReader.
-- Every part has its own file and switch (Tools > More tools > Comfort). See docs/DEVELOPMENT.md.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("gettext")
local K = require("comfort_kit")
local Palette = require("comfort_palette")
require("comfort_footnote")
local Pin = require("comfort_pin")
require("comfort_highlight")
require("comfort_notes")
require("comfort_search")
local Mark = require("comfort_bookmark")
require("comfort_list")
local Scrub = require("comfort_scrub")
require("comfort_bar")
require("comfort_toc")
require("comfort_dict")
-- one or the other: what the Typographer edition adds, or the way back from it
local Type = K.typographer and require("comfort_type")
local Leave = not K.typographer and require("comfort_leave")

local first_run = not K.get("first_run_done")
if first_run then
    K.set("before", { -- so that uninstalling can put it back
        footnotes = G_reader_settings:readSetting("footnote_link_in_popup"),
        colors = require("util").tableDeepCopy(G_reader_settings:readSetting("highlight_custom_colors") or {}),
    })
    G_reader_settings:makeTrue("footnote_link_in_popup") -- off by default in KOReader
    K.set("first_run_done", true)
end
if not K.get("palette") then
    Palette.save()
end

local Comfort = WidgetContainer:extend({ name = "comfort", is_doc_only = true })

function Comfort:init()
    if K.gone then -- uninstalled, but KOReader hasn't restarted yet: K.on is false for every part
        return
    end
    K.try("palette", Palette.apply, self.ui.highlight)
    self.ui.menu:registerToMainMenu(self)
    if Type and self.ui.rolling then
        K.try("type", Type.setup, self.ui)
        K.set("edition", "typographer") -- so that the other edition knows what to look for
        K.set("leave_books", nil)
        K.set("leave_later", nil)
    end
    self.ui:registerPostReaderReadyCallback(function() K.try("pin", Pin.restore, self.ui) end)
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

function Comfort:onDocSettingsLoad(settings)
    if Leave and not K.gone then
        K.try("leave", Leave.beforeReading, settings)
    end
end
function Comfort:onReaderReady()
    if K.gone then
        return
    end
    if Leave and self.ui.rolling then
        K.try("leave", Leave.ready, self.ui)
    end
    K.try("pin", Pin.setup, self.ui)
    K.try("bookmark", Mark.setup, self.ui)
    K.try("scrub", Scrub.setup, self.ui)
    if first_run then
        first_run = false
        K.try("data", require("comfort_import").welcome, self.ui)
    end
end
function Comfort:onSaveSettings()
    if not K.gone then
        K.try("pin", Pin.save, self.ui)
    end
end
function Comfort:onComfortReturn()
    if K.on("pin") then
        Pin.goBack(self.ui)
        return true
    end
end
function Comfort:onComfortScrub()
    if K.on("scrub") then
        Scrub.show(self.ui)
        return true
    end
end
function Comfort:onComfortType()
    if Type and K.on("type") then
        Type.show(self.ui)
        return true
    end
end
function Comfort:onDocumentRerendered()
    if Type and not K.gone then
        K.try("type", Type.laidOut, self.ui)
    end
end
Comfort.onDocumentPartiallyRerendered = Comfort.onDocumentRerendered

function Comfort:addToMainMenu(items)
    local function redraw() UIManager:setDirty(self.ui.dialog, "ui") end
    -- on/off for one part; grey, with the reason on hold, if the part switched itself off
    local function switch(key, text)
        return {
            text_func = function() return K.off[key] and text .. " " .. _("(off: KOReader changed)") or text end,
            help_text = K.off[key],
            enabled_func = function() return not K.off[key] end,
            checked_func = function() return K.on(key) end,
            callback = function()
                K.set(key, not K.get(key, true))
                redraw()
            end,
        }
    end
    local function choice(key, default, value, text)
        return {
            text = text,
            radio = true,
            checked_func = function() return K.get(key, default) == value end,
            callback = function()
                K.set(key, value)
                redraw()
            end,
        }
    end
    local function toggle(key, default, text)
        return {
            text = text,
            checked_func = function() return K.get(key, default) end,
            callback = function() K.set(key, not K.get(key, default)) end,
        }
    end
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
        text = K.typographer and _("Comfort, Typographer edition") or _("Comfort"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Look around the book"),
                enabled_func = function() return K.on("scrub") end,
                callback = function() Scrub.show(self.ui) end,
            },
            {
                text = _("Highlight colours"),
                enabled_func = function() return not K.off.palette end,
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
                callback = function() require("comfort_export").show(self.ui) end,
            },
            {
                text = _("Bring back an export"),
                help_text = _(
                    "Settings, colours, looks, and what this book has lost. Nothing you have now is deleted."
                ),
                callback = function() require("comfort_import").show(self.ui) end,
                separator = true,
            },
            {
                text = _("Uninstall Comfort"),
                help_text = _("Offers a copy of everything, undoes what Comfort did, deletes it, and reports."),
                callback = function() require("comfort_uninstall").show(self.ui) end,
            },
        },
    })
    table.insert(items.comfort.sub_item_table, {
        text = T(_("Version: %1"), K.edition.version),
        enabled = false,
    })
end

return Comfort
