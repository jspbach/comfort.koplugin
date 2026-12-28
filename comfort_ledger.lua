-- The ledger: what every type setting was before Comfort changed it, and what Comfort made of it.
--
-- The Typographer edition writes it, for each book in the book's own settings and for the defaults in KOReader's. It is what
-- makes a clean way back possible (comfort_leave.lua): a setting is put back only if it still is what Comfort made of it.
-- Whatever you changed yourself since, in KOReader's own menus, stays yours.
--
-- An entry is { was = value, now = value }; a missing value means "not set". An entry whose two sides are equal is
-- struck out, so a book that ended where it began leaves nothing to clean.
-- Tweaks have an entry each: "tweak:a_blue".
local K = require("comfort_kit")
local util = require("util")

local Ledger = {}
local TWEAK = "tweak:"

local function same(a, b)
    if type(a) == "table" and type(b) == "table" then
        return util.tableEquals(a, b)
    end
    return a == b
end
local function copy(value) return type(value) == "table" and util.tableDeepCopy(value) or value end

-- ---- reading what is there ---------------------------------------------------

-- KOReader's names for what a book keeps, besides copt_*.
local TYPOGRAPHY = {
    text_lang = "text_lang_tag",
    text_lang_embedded_langs = "text_lang_embedded_langs",
    hyphenation = "hyphenation",
    hyph_trust_soft_hyphens = "hyph_trust_soft_hyphens",
    hyph_soft_hyphens_only = "hyph_soft_hyphens_only",
    hyph_force_algorithmic = "hyph_force_algorithmic",
    floating_punctuation = "floating_punctuation",
}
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

-- What the open book has now, under the names its settings file will use.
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
    for id, on in pairs(ui.styletweak.doc_tweaks) do
        flat[TWEAK .. id] = on
    end
    return flat
end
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
    for id, on in pairs(ui.styletweak.global_tweaks) do
        flat[TWEAK .. id] = on
    end
    return flat
end

-- ---- writing -------------------------------------------------------------------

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
            -- changed by somebody else since our last time? then that is what to go back to
            local was = before[key]
            if entry and same(entry.now, before[key]) then
                was = entry.was
            end
            ledger[key] = not same(was, after[key]) and { was = was, now = after[key] } or nil
        end
    end
end

-- Run something that changes type settings, and write down what it did.
function Ledger.track(ui, change)
    local book_before, defaults_before = book(ui), defaults(ui)
    local result = change()
    local mine = ui.doc_settings:readSetting("comfort_ledger", {})
    note(mine, book_before, book(ui))
    if next(mine) == nil then
        ui.doc_settings:delSetting("comfort_ledger")
    end
    local all = K.get("type_ledger", {})
    note(all, defaults_before, defaults(ui))
    K.set("type_ledger", next(all) and all or nil)
    Ledger.remember(ui)
    return result
end
-- Books that carry a note of ours, so that leaving can clean them without opening each.
function Ledger.remember(ui)
    local settings, file = ui.doc_settings, ui.document.file
    local books = K.get("type_books", {})
    local marked = settings:has("comfort_ledger") or settings:has("comfort_look")
    if (books[file] or false) ~= marked then
        books[file] = marked or nil
        K.set("type_books", next(books) and books or nil)
    end
end

-- A profile before we first touch it. false = it wasn't there: we made it.
function Ledger.profile(name, data)
    local kept = K.get("type_profiles", {})
    if kept[name] == nil then
        kept[name] = data and util.tableDeepCopy(data) or false
        K.set("type_profiles", kept)
    end
end
function Ledger.renamed(old, new)
    local kept = K.get("type_profiles", {})
    if new and kept[old] ~= nil then
        kept[new] = kept[old]
    end
    kept[old] = nil -- deleted by the reader's own hand: nothing to bring back
    K.set("type_profiles", next(kept) and kept or nil)
end

-- ---- going back ------------------------------------------------------------------

-- Put back what still is as we left it. `settings` = a book's, or KOReader's own.
function Ledger.restore(settings, ledger)
    local tweaks = settings:readSetting("style_tweaks") or {}
    for key, entry in pairs(ledger or {}) do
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
-- Tweaks that only the Typographer edition has: without it they'd be dead names in a list.
function Ledger.dropOurTweaks(settings, tweaks)
    local stored = settings:readSetting("style_tweaks")
    tweaks = tweaks or stored or {}
    for id in pairs(tweaks) do
        if id:sub(1, 8) == "comfort_" then
            tweaks[id] = nil
        end
    end
    if stored or next(tweaks) then -- an empty list stays: "none" is a choice, and no list means KOReader's own
        settings:saveSetting("style_tweaks", tweaks)
    end
end

-- Take our traces out of a book's settings, and put its page back unless the reader wants to keep it.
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
