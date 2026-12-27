-- Comfort: six small in-book changes, each with its own switch (Tools > More tools > Comfort).
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local K = require("comfort_kit")
require("comfort_footnote")
local Pin = require("comfort_pin")
require("comfort_highlight")
require("comfort_notes")
require("comfort_search")
local Mark = require("comfort_bookmark")

if not K.get("first_run_done") then
    G_reader_settings:makeTrue("footnote_link_in_popup") -- off by default in KOReader
    K.set("first_run_done", true)
end

local Comfort = WidgetContainer:extend{ name = "comfort", is_doc_only = true }
function Comfort:init()
    pcall(K.applyPalette, self.ui.highlight)
    self.ui.menu:registerToMainMenu(self)
    self.ui:registerPostReaderReadyCallback(function() K.try("pin", Pin.restore, self.ui) end)
    require("dispatcher"):registerAction("comfort_return", { category = "none", event = "ComfortReturn", title = _("Return to pinned page"), reader = true })
end
function Comfort:onReaderReady() K.try("pin", Pin.setup, self.ui) K.try("bookmark", Mark.setup, self.ui) end
function Comfort:onSaveSettings() K.try("pin", Pin.save, self.ui) end
function Comfort:onComfortReturn() Pin.goBack(self.ui) return true end

function Comfort:addToMainMenu(items)
    local function switch(key, text)
        return { text_func = function() return K.off[key] and text .. " " .. _("(off: KOReader changed)") or text end,
            help_text = K.off[key], enabled_func = function() return not K.off[key] end, checked_func = function() return K.on(key) end, callback = function() K.set(key, not K.get(key, true)) UIManager:setDirty(self.ui.dialog, "ui") end }
    end
    local function pick(key, default, value, text)
        return { text = text, radio = true, checked_func = function() return K.get(key, default) == value end, callback = function() K.set(key, value) UIManager:setDirty(self.ui.dialog, "ui") end }
    end
    items.comfort = { text = _("Comfort"), sorting_hint = "more_tools", sub_item_table = {
        switch("footnote", _("Footnote sheet")), switch("pin", _("Return button")), switch("highlight", _("Highlight bar")),
        switch("notes", _("Note editor")), switch("search", _("Search box and results")), switch("bookmark", _("Coloured bookmarks")),
        { text = _("Return button position"), sub_item_table = { pick("pin_place", "auto", "auto", _("Where it covers no text")), pick("pin_place", "auto", "bottom", _("Bottom")), pick("pin_place", "auto", "top", _("Top")) } },
        { text = _("Bookmark shape"), sub_item_table = { pick("mark_style", "flag", "flag", _("Flag on the side edge")), pick("mark_style", "flag", "ribbon", _("Ribbon from the top")) } },
    } }
end
return Comfort
