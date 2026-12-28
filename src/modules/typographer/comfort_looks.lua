-- Looks: a full set of type settings under a name, and which one this book wears. No screens here.
--
-- A look is a KOReader profile, so gestures and auto-run keep working. What a profile can't hold (hyphenation, hanging
-- punctuation, style tweaks) is kept beside it in Comfort's settings. The default for new books is a look too, with id "".
-- Putting one on leaves a note in the book: its name, the day, and its values that day. Three comparisons tell the rest:
--   note and look    did the look change since?      note and book    did the reader change the book since?
--   look and book    does it fit, even if no look was ever put on here?
local Controls = require("src/modules/typographer/comfort_controls")
local Kit = require("src/shared/comfort_kit")
local Ledger = require("src/modules/data/comfort_ledger")
local _ = require("gettext")
local same = Controls.same

---The open book's type settings, from Controls.of(ui): `list` holds the controls, `by` the same by id, `ui` is KOReader's reader.
---@alias ControlSet table

---Values of controls by the control's id: { font_size = 19 }. A control that isn't in it is neither compared nor changed.
---@alias LookValues table<string, any>

---What a book wears.
---@class LookState
---@field look string            the look's name
---@field sure? boolean          true if it was put on this book; nil if it is only the one that fits best
---@field date? number           when it was put on, in seconds since 1970; only if sure
---@field differs string[]       ids of the controls in which the book differs from the look
---@field look_changed string[]  ids that have changed in the look since it was put on; empty if not sure
---@field book_changed string[]  ids that have changed in the book since then; empty if not sure

---@class Looks
local Looks = {}
Looks.DEFAULT = "" -- the name of the default for new books

---A look's name for the screen.
---@param id string  the look's name, or Looks.DEFAULT
---@return string
function Looks.name(id) return id == Looks.DEFAULT and _("Default") or id end

---What profiles can't hold, by the name of the look.
local function extras() return Kit.get("looks", {}) end

---KOReader's profiles by name; empty if its Profiles plugin is off.
local function profiles(ui) return ui.profiles and ui.profiles.data or {} end

-- ============================================================================
-- CORE: Which settings belong to a look
--
-- All, except those that a control keeps out itself (`look = false`), and repairs. To keep one out, set `look = false` in
-- comfort_controls.lua. To make one a repair, name it in lessons/fix-this-book.md.
-- ============================================================================

---Calls a function for every control that a look speaks about.
---@param set ControlSet
---@param visit fun(control: table)
local function each(set, visit)
    local repairs = Looks.repairs(set)
    for _i, control in ipairs(set.list) do
        if control.look ~= false and not repairs[control.id] then
            visit(control)
        end
    end
end

---The settings that mend one badly made book, and so are never part of a look. They are the ones in lessons/fix-this-book.md.
---@param set ControlSet  keeps the answer in `set.repairs`
---@return table<string, boolean>  true for each such id
function Looks.repairs(set)
    if not set.repairs then
        set.repairs = {}
        for _i, entry in ipairs(require("src/modules/typographer/comfort_lessons").index().all) do
            if entry.topic == "fix-this-book" then
                for _j, id in ipairs(entry.ids) do
                    set.repairs[id] = true
                end
            end
        end
    end
    return set.repairs
end

---What the open book has now, for every setting that belongs to a look.
---@param set ControlSet
---@return LookValues
function Looks.book(set)
    local values = {}
    each(set, function(control) values[control.id] = control.get() end)
    return values
end

---What a new book would get.
---@param set ControlSet
---@return LookValues
local function defaults(set)
    local values = {}
    each(set, function(control) values[control.id] = control.default() end)
    return values
end

---The values of a look. A setting that it says nothing about is missing.
---@param set ControlSet
---@param id string     the look's name, or Looks.DEFAULT
---@return LookValues?  nil if there is no such look; empty if it is a profile that sets nothing about type
function Looks.values(set, id)
    if id == Looks.DEFAULT then
        return defaults(set)
    end
    local profile, extra = profiles(set.ui)[id], extras()[id]
    if not profile then
        return
    end
    local values = {}
    each(set, function(control)
        if control.key then -- a profile can hold it, sometimes in a form of its own
            if profile[control.key] ~= nil then
                values[control.id] = control.fromProfile and control.fromProfile(profile[control.key])
                    or profile[control.key]
            end
        elseif extra then
            values[control.id] = extra[control.id]
            -- a look lists such a switch only when it is on
            if control.single and values[control.id] == nil then
                values[control.id] = false
            end
        end
    end)
    return values
end

---The settings that two sets of values disagree about. One that is missing on either side doesn't count.
---@param set ControlSet
---@param from LookValues
---@param to LookValues
---@return string[] ids  in the order of the controls
function Looks.diff(set, from, to)
    local ids = {}
    for _i, control in ipairs(set.list) do
        local one, other = from[control.id], to[control.id]
        if one ~= nil and other ~= nil and not same(one, other) then
            ids[#ids + 1] = control.id
        end
    end
    return ids
end

---All looks. A profile that sets nothing about type isn't one.
---@param set ControlSet
---@return string[] names  the default first, then the others by name
function Looks.list(set)
    local names = {}
    for name in pairs(profiles(set.ui)) do
        if next(Looks.values(set, name)) ~= nil then
            names[#names + 1] = name
        end
    end
    table.sort(names, function(one, other) return one:lower() < other:lower() end)
    table.insert(names, 1, Looks.DEFAULT)
    return names
end

-- ============================================================================
-- CORE: Which look a book wears
--
-- The one that was put on, as long as it exists, however much has changed since. A book without one gets the look that differs in the
-- fewest settings; the first in the list wins a tie, so the default does.
-- ============================================================================

---Finds the look that the open book wears, and what has changed. See the three comparisons at the top of this file.
---@param set ControlSet
---@return LookState  a new table
function Looks.state(set)
    local book = Looks.book(set)
    local note = set.ui.doc_settings:readSetting("comfort_look")
    local values = note and Looks.values(set, note.name)
    if values then
        return {
            look = note.name,
            sure = true,
            date = note.date,
            differs = Looks.diff(set, values, book),
            look_changed = Looks.diff(set, note.values, values),
            book_changed = Looks.diff(set, note.values, book),
        }
    end
    local best
    for _i, name in ipairs(Looks.list(set)) do
        local differs = Looks.diff(set, Looks.values(set, name), book)
        if not best or #differs < #best.differs then
            best = { look = name, differs = differs, look_changed = {}, book_changed = {} }
        end
    end
    return best
end

-- ---- putting a look on ---------------------------------------------------------

---Leaves the note in the open book that says which look was put on.
---@param set ControlSet
---@param name string
---@param values LookValues  the look's, as they are today
local function note(set, name, values)
    set.ui.doc_settings:saveSetting("comfort_look", { name = name, date = os.time(), values = values })
    Ledger.remember(set.ui)
end

---Puts a look on the open book. The look must exist. The changes are made together; KOReader lays the book out afterwards.
---@param set ControlSet
---@param name string      the look's name, or Looks.DEFAULT
---@param keep? string[]   ids of settings that the book keeps as they are
---@return table before    what Looks.undo needs: the values that were changed, and the note that was there
function Looks.wear(set, name, keep)
    local values, before = Looks.values(set, name), { values = {}, note = nil }
    before.note = set.ui.doc_settings:readSetting("comfort_look")
    local changes, kept = {}, {}
    for _i, id in ipairs(keep or {}) do
        kept[id] = true
    end
    for id, value in pairs(values) do
        local now = set.by[id].get()
        if not kept[id] and not same(now, value) then
            changes[id], before.values[id] = value, now
        end
    end
    Controls.apply(set, changes)
    note(set, name, values)
    return before
end

---Takes back what Looks.wear did. Settings that were changed by it get their old values, whatever the reader did to them since.
---@param set ControlSet
---@param before table  what Looks.wear returned
function Looks.undo(set, before)
    Controls.apply(set, before.values)
    set.ui.doc_settings:saveSetting("comfort_look", before.note)
    Ledger.remember(set.ui)
end

-- ---- changing looks ---------------------------------------------------------------

---Makes KOReader save its profiles.
---@param ui ReaderUI
local function profilesChanged(ui)
    ui.profiles.updated = true
    ui.profiles:onFlushSettings()
end

---Makes a look say what the open book has now, and puts it on this book. Whatever else its profile does (light, rotation) stays in it.
---Makes a new look if there is none of this name; that needs Looks.available. With Looks.DEFAULT it changes what new books get.
---@param set ControlSet
---@param name string
function Looks.update(set, name)
    local ui, book = set.ui, Looks.book(set)
    if name == Looks.DEFAULT then
        Ledger.track(ui, function()
            each(set, function(control)
                if control.setDefault and not same(control.default(), book[control.id]) then
                    control.setDefault(book[control.id])
                end
            end)
        end)
    else
        Ledger.profile(name, profiles(ui)[name])
        local profile = profiles(ui)[name] or { settings = { name = name, order = {} } }
        local order, extra = profile.settings and profile.settings.order, {}
        each(set, function(control)
            local value = book[control.id]
            if control.key then
                if order and profile[control.key] == nil then -- new in this profile: KOReader does its actions in this order
                    order[#order + 1] = control.key
                end
                profile[control.key] = control.toProfile and control.toProfile(value) or value
            elseif not (control.single and value == false) then
                extra[control.id] = value
            end
        end)
        profiles(ui)[name] = profile
        local all = extras()
        all[name] = extra
        Kit.set("looks", all)
        profilesChanged(ui)
    end
    note(set, name, Looks.values(set, name))
end

---Whether looks can be made and changed. They need KOReader's Profiles plugin.
---@param set ControlSet
---@return boolean
function Looks.available(set) return set.ui.profiles ~= nil and type(set.ui.profiles.data) == "table" end

---Whether a new look can have this name: it isn't empty, and no profile has it.
---@param set ControlSet
---@param name string
---@return boolean
function Looks.free(set, name) return name ~= "" and not profiles(set.ui)[name] end

---Renames a look and its profile, with all that hangs on the profile: gestures, auto-run and the list of actions.
---The open book's note follows. Another book that wears it keeps the old name in its note, and is then matched by its values.
---@param set ControlSet
---@param old string  a look that exists, not Looks.DEFAULT
---@param new string  a name for which Looks.free is true
function Looks.rename(set, old, new)
    local ui, data = set.ui, profiles(set.ui)
    data[new], data[old] = data[old], nil
    data[new].settings = data[new].settings or {}
    data[new].settings.name = new
    ui.profiles:updateAutoExec(old, new)
    Ledger.renamed(old, new)
    if data[new].settings.registered then
        Looks.reregister(old, new)
    end
    local all = extras()
    all[new], all[old] = all[old], nil
    Kit.set("looks", all)
    profilesChanged(ui)
    local worn = ui.doc_settings:readSetting("comfort_look")
    if worn and worn.name == old then
        worn.name = new
    end
end

---Deletes a look and its profile. Books that wear it keep their type.
---@param set ControlSet
---@param name string  a look that exists, not Looks.DEFAULT
function Looks.remove(set, name)
    local ui, data = set.ui, profiles(set.ui)
    local registered = data[name].settings and data[name].settings.registered
    data[name] = nil
    ui.profiles:updateAutoExec(name)
    Ledger.renamed(name)
    if registered then
        Looks.reregister(name)
    end
    local all = extras()
    all[name] = nil
    Kit.set("looks", all)
    profilesChanged(ui)
end

---Updates KOReader's list of actions, where a profile can be listed so that gestures can run it, and the gestures that do.
---@param old string   the profile's name there
---@param new? string  its new name; nil takes it off the list
function Looks.reregister(old, new)
    local Dispatcher, Event, UIManager = require("dispatcher"), require("ui/event"), require("ui/uimanager")
    local T = require("ffi/util").template
    local prefix = "profile_exec_" -- KOReader's: it names the action of a profile this way
    Dispatcher:removeAction(prefix .. old)
    if new then
        Dispatcher:registerAction(
            prefix .. new,
            { category = "none", event = "ProfileExecute", arg = new, title = T(_("Profile %1"), new), general = true }
        )
    end
    UIManager:broadcastEvent(
        Event:new("DispatcherActionNameChanged", { old_name = prefix .. old, new_name = new and prefix .. new or nil })
    )
end

return Looks
