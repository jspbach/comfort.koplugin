-- The ledger: what every type setting was before Comfort changed it, and what Comfort made of it.
--
-- The Typographer edition writes it, for each book in the book's own settings and for the defaults in KOReader's. It is what
-- makes a clean way back possible (comfort_leave.lua): a setting is put back only if it still is what Comfort made of it.
-- Whatever the reader changed since, in KOReader's own menus, stays.
--
-- An entry is { was = value, now = value }; a missing value means "not set". An entry whose two sides are equal is
-- struck out, so a book that ended where it began leaves nothing to clean.
-- Tweaks have an entry each: "tweak:a_blue".
local Kit = require("src/shared/comfort_kit")
local util = require("util")

---One line of a ledger.
---@class LedgerEntry
---@field was any  the value before Comfort's first change; nil: it wasn't set
---@field now any  what Comfort made of it; nil: Comfort removed it

---@class Ledger
local Ledger = {}
local TWEAK = "tweak:"

---Whether two values are equal. Tables are compared by what is in them.
local function same(one, other)
    if type(one) == "table" and type(other) == "table" then
        return util.tableEquals(one, other)
    end
    return one == other
end

---A copy of a value, so that a later change to the original doesn't change it too.
local function copy(value) return type(value) == "table" and util.tableDeepCopy(value) or value end

-- ---- reading what is there ---------------------------------------------------

-- What a book keeps besides copt_*: the name in its settings file, and the field of KOReader's ReaderTypography that has the value.
local TYPOGRAPHY = {
    text_lang = "text_lang_tag",
    text_lang_embedded_langs = "text_lang_embedded_langs",
    hyphenation = "hyphenation",
    hyph_trust_soft_hyphens = "hyph_trust_soft_hyphens",
    hyph_soft_hyphens_only = "hyph_soft_hyphens_only",
    hyph_force_algorithmic = "hyph_force_algorithmic",
    floating_punctuation = "floating_punctuation",
}
-- KOReader's settings for new books, besides copt_*.
local DEFAULTS = {
    "cre_font",
    "footnote_link_in_popup",
    "hyph_left_hyphen_min",
    "hyph_right_hyphen_min",
    "text_lang_embedded_langs",
    "hyphenation",
    "hyph_trust_soft_hyphens",
    "hyph_soft_hyphens_only",
    "hyph_force_algorithmic",
    "floating_punctuation",
}

---What the open book has now, under the names its settings file will use. Style tweaks are listed as "tweak:" and their id.
---@param ui ReaderUI
---@return table<string, any>
local function book(ui)
    local flat = { font_face = ui.font.font_face, css = ui.typeset.css }
    for name, value in pairs(ui.document.configurable) do
        local kind = type(value)
        if kind == "number" or kind == "string" or kind == "table" then
            flat["copt_" .. name] = copy(value)
        end
    end
    for name, field in pairs(TYPOGRAPHY) do
        flat[name] = ui.typography[field]
    end
    for id, enabled in pairs(ui.styletweak.doc_tweaks) do
        flat[TWEAK .. id] = enabled
    end
    return flat
end

---What a new book would get now: KOReader's defaults, under the names its settings use. Style tweaks as above.
---@param ui ReaderUI
---@return table<string, any>
local function defaults(ui)
    local flat = {}
    for name, value in pairs(G_reader_settings.data) do
        if type(name) == "string" and name:sub(1, 5) == "copt_" then
            flat[name] = copy(value)
        end
    end
    for _i, name in ipairs(DEFAULTS) do
        flat[name] = G_reader_settings:readSetting(name)
    end
    for id, enabled in pairs(ui.styletweak.global_tweaks) do
        flat[TWEAK .. id] = enabled
    end
    return flat
end

-- ============================================================================
-- CORE: What is written down
--
-- Only what a change has really changed. The oldest value counts: ten changes in a row still lead back to the value before the first.
-- But if someone else changed the setting in between, their value is the one to go back to.
-- ============================================================================

---Brings a ledger up to date after a change.
---@param ledger table<string, LedgerEntry>  changed in place
---@param before table<string, any>          all values before the change
---@param after table<string, any>           all values after it
local function note(ledger, before, after)
    local keys = {}
    for key in pairs(before) do
        keys[key] = true
    end
    for key in pairs(after) do
        keys[key] = true
    end
    for key in pairs(keys) do
        if not same(before[key], after[key]) then
            local entry = ledger[key]
            local was = before[key]
            -- still what Comfort made of it the last time? then the value from before that is the one to go back to
            if entry and same(entry.now, before[key]) then
                was = entry.was
            end
            -- back where it began: the entry is struck out
            ledger[key] = not same(was, after[key]) and { was = was, now = after[key] } or nil
        end
    end
end

---Runs something that changes type settings, and writes down what it did, for the open book and for KOReader's defaults.
---Every change that Comfort makes to them must go through here, or it can't be undone. An error in `change` reaches the caller, and
---then nothing is written down.
---@param ui ReaderUI
---@param change fun(): any
---@return any  what `change` returns
function Ledger.track(ui, change)
    local book_before, defaults_before = book(ui), defaults(ui)
    local result = change()
    local mine = ui.doc_settings:readSetting("comfort_ledger", {})
    note(mine, book_before, book(ui))
    if next(mine) == nil then
        ui.doc_settings:delSetting("comfort_ledger")
    end
    local all = Kit.get("type_ledger", {})
    note(all, defaults_before, defaults(ui))
    Kit.set("type_ledger", next(all) and all or nil)
    Ledger.remember(ui)
    return result
end

---Keeps the list of books that have something of Comfort's in their settings, so that leaving can find them. Call it after changing
---"comfort_ledger" or "comfort_look" in the open book's settings.
---@param ui ReaderUI
function Ledger.remember(ui)
    local settings, file = ui.doc_settings, ui.document.file
    local books = Kit.get("type_books", {})
    local marked = settings:has("comfort_ledger") or settings:has("comfort_look")
    if (books[file] or false) ~= marked then
        books[file] = marked or nil
        Kit.set("type_books", next(books) and books or nil)
    end
end

---Keeps a KOReader profile as it was before Comfort first changes it. Call it before every change; only the first call counts.
---@param name string  the profile's name
---@param data? table  the profile, which is copied; nil if there is none yet, so that Comfort is about to make it
function Ledger.profile(name, data)
    local kept = Kit.get("type_profiles", {})
    if kept[name] == nil then
        kept[name] = data and util.tableDeepCopy(data) or false
        Kit.set("type_profiles", kept)
    end
end

---Follows a profile to its new name, or forgets it when the reader has deleted it.
---@param old string
---@param new? string  nil: it was deleted
function Ledger.renamed(old, new)
    local kept = Kit.get("type_profiles", {})
    if new and kept[old] ~= nil then
        kept[new] = kept[old]
    end
    kept[old] = nil -- if it was deleted, the reader wanted that: nothing to bring back
    Kit.set("type_profiles", next(kept) and kept or nil)
end

-- ============================================================================
-- CORE: What is put back
--
-- A setting goes back only if it still is what Comfort made of it. One that was changed since belongs to the reader and stays.
-- ============================================================================

---Puts settings back as they were before Comfort. Also removes the tweaks that only the Typographer edition has.
---The change is in memory: the caller saves the settings. The ledger itself is not removed.
---@param settings table                       a book's settings, or KOReader's own (G_reader_settings)
---@param ledger? table<string, LedgerEntry>  the ledger that belongs to them; nil puts nothing back
function Ledger.restore(settings, ledger)
    local tweaks = settings:readSetting("style_tweaks") or {}
    for key, entry in pairs(ledger or {}) do
        -- "tweak:a_blue" is the tweak "a_blue"; every other key is a setting of its own
        local id = key:sub(1, #TWEAK) == TWEAK and key:sub(#TWEAK + 1)
        if id then
            if same(tweaks[id], entry.now) then
                tweaks[id] = entry.was
            end
        elseif same(settings:readSetting(key), entry.now) then
            if entry.was == nil then
                settings:delSetting(key)
            else
                settings:saveSetting(key, copy(entry.was))
            end
        end
    end
    Ledger.dropOurTweaks(settings, tweaks)
end

---Removes the style tweaks that only the Typographer edition has. Without it they would be dead names in a list.
---The change is in memory: the caller saves the settings.
---@param settings table  a book's settings, or KOReader's own
---@param tweaks? table<string, boolean>  the list to clean and to store; the stored one if missing
function Ledger.dropOurTweaks(settings, tweaks)
    local stored = settings:readSetting("style_tweaks")
    tweaks = tweaks or stored or {}
    for id in pairs(tweaks) do
        if id:sub(1, 8) == "comfort_" then -- 8 = the length of "comfort_"
            tweaks[id] = nil
        end
    end
    if stored or next(tweaks) then -- an empty list stays: "none" is a choice, and no list means KOReader's own
        settings:saveSetting("style_tweaks", tweaks)
    end
end

---Takes everything of the Typographer edition out of a book's settings. The change is in memory: the caller saves the settings.
---@param settings table    the book's settings
---@param put_back boolean  true: the type settings go back to what they were; false: they stay as they are now
---@return boolean          false if there was nothing of Comfort's in them; then nothing was changed
function Ledger.leaveBook(settings, put_back)
    local ledger = settings:readSetting("comfort_ledger")
    if not ledger and settings:hasNot("comfort_look") then
        return false
    end
    if put_back then
        Ledger.restore(settings, ledger)
    else
        Ledger.dropOurTweaks(settings)
    end
    settings:delSetting("comfort_ledger")
    settings:delSetting("comfort_look")
    return true
end

return Ledger
