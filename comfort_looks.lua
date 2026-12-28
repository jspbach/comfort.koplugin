-- Looks: a full set of type settings under a name, and which one this book wears. No screens here.
--
-- A look is a KOReader profile, so gestures and auto-run keep working. What a profile can't hold (hyphenation, hanging
-- punctuation, style tweaks) is kept beside it in Comfort's settings. The default for new books is a look too, with id "".
-- Putting one on leaves a note in the book: its name, the day, and its values that day. Three comparisons tell the rest:
--   note and look    did the look change since?      note and book    did you change the book since?
--   look and book    does it fit, even if no look was ever put on here?
local Controls = require("comfort_controls")
local K = require("comfort_kit")
local Ledger = require("comfort_ledger")
local _ = require("gettext")
local same = Controls.same

local Looks = {}
Looks.DEFAULT = ""

function Looks.name(id) return id == Looks.DEFAULT and _("Default") or id end

local function extras() return K.get("looks", {}) end
local function profiles(ui) return ui.profiles and ui.profiles.data or {} end

-- Which controls a look speaks about.
local function each(set, visit)
    local repairs = Looks.repairs(set)
    for _i, control in ipairs(set.list) do
        if control.look ~= false and not repairs[control.id] then
            visit(control)
        end
    end
end
-- Repairs belong to one badly made book, never to a look.
function Looks.repairs(set)
    if not set.repairs then
        set.repairs = {}
        for _i, entry in ipairs(require("comfort_lessons").index().all) do
            if entry.topic == "fix-this-book" then
                for _j, id in ipairs(entry.ids) do
                    set.repairs[id] = true
                end
            end
        end
    end
    return set.repairs
end

-- What the book has now, and what a new book would get: { id = value }.
function Looks.book(set)
    local values = {}
    each(set, function(control) values[control.id] = control.get() end)
    return values
end
local function defaults(set)
    local values = {}
    each(set, function(control) values[control.id] = control.default() end)
    return values
end

-- The values of a look. A setting it says nothing about is missing: then it isn't compared or changed.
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
        if control.key then
            if profile[control.key] ~= nil then
                values[control.id] = control.fromProfile and control.fromProfile(profile[control.key])
                    or profile[control.key]
            end
        elseif extra then
            values[control.id] = extra[control.id]
            if control.single and values[control.id] == nil then
                values[control.id] = false
            end
        end
    end)
    return values
end

-- Ids whose value differs, in the order of the controls.
function Looks.diff(set, from, to)
    local ids = {}
    for _i, control in ipairs(set.list) do
        local a, b = from[control.id], to[control.id]
        if a ~= nil and b ~= nil and not same(a, b) then
            ids[#ids + 1] = control.id
        end
    end
    return ids
end

-- Names in the order KOReader's menu has them, the default first. A profile that sets nothing about type isn't a look.
function Looks.list(set)
    local names = {}
    for name in pairs(profiles(set.ui)) do
        if next(Looks.values(set, name)) ~= nil then
            names[#names + 1] = name
        end
    end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    table.insert(names, 1, Looks.DEFAULT)
    return names
end

-- ---- what the book wears -------------------------------------------------------

-- { look, sure, differs = ids, look_changed = ids, book_changed = ids, date }. `sure` = it was put on here.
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

-- Leave the note. `values` = the look's, as it is today.
local function note(set, name, values)
    set.ui.doc_settings:saveSetting("comfort_look", { name = name, date = os.time(), values = values })
    Ledger.remember(set.ui)
end

-- Put a look on this book. `keep` = ids to leave alone. Returns what to give to Looks.undo.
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
function Looks.undo(set, before)
    Controls.apply(set, before.values)
    set.ui.doc_settings:saveSetting("comfort_look", before.note)
    Ledger.remember(set.ui)
end

-- ---- changing looks ---------------------------------------------------------------

local function profilesChanged(ui)
    ui.profiles.updated = true
    ui.profiles:onFlushSettings()
end

-- Make a look say what this book has now. Whatever else its profile does (light, rotation) stays in it.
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
                if order and profile[control.key] == nil then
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
        K.set("looks", all)
        profilesChanged(ui)
    end
    note(set, name, Looks.values(set, name))
end

function Looks.available(set) return set.ui.profiles ~= nil and type(set.ui.profiles.data) == "table" end
function Looks.free(set, name) return name ~= "" and not profiles(set.ui)[name] end

-- KOReader's own functions rename and remove what else hangs on a profile: gestures, auto-run, the action list.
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
    K.set("looks", all)
    profilesChanged(ui)
    local worn = ui.doc_settings:readSetting("comfort_look")
    if worn and worn.name == old then
        worn.name = new
    end
end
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
    K.set("looks", all)
    profilesChanged(ui)
end
function Looks.reregister(old, new)
    local Dispatcher, Event, UIManager = require("dispatcher"), require("ui/event"), require("ui/uimanager")
    local T = require("ffi/util").template
    local prefix = "profile_exec_"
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
