-- Every type setting KOReader has, behind one face: get, set, default, and how to show it. No screens here.
--
-- Three sources, read when a book opens, so that a new KOReader brings its new settings by itself:
--   1. KOReader's bottom panel (creoptions.lua)       2. its typography menu       3. its style tweaks, and yours
-- A control is a table: { id, name, kind, get(), set(v), default(), setDefault(v), show(v) } and, by kind:
--   switch                 on or off
--   choice  options        a few words side by side
--   step    move(v, dir)   less and more; nil at the end
--   chips   options        several that can each be on
--   open    screen         a list of its own
-- `key` is its name in a KOReader profile. `look = false` keeps it out of looks. `all_books` says it isn't per book.
local CreOptions = require("ui/data/creoptions")
local Event = require("ui/event")
local Ledger = require("comfort_ledger")
local Notification = require("ui/widget/notification")
local _ = require("gettext")

local Controls = {}

function Controls.same(a, b)
    if type(a) == "table" and type(b) == "table" then
        for i = 1, math.max(#a, #b) do
            if a[i] ~= b[i] then
                return false
            end
        end
        return true
    end
    return a == b
end
local same = Controls.same
local function find(list, value)
    for i, item in ipairs(list or {}) do
        if same(item, value) then
            return i
        end
    end
end
local function onOff(value) return value and _("On") or _("Off") end

-- ---- 1. the bottom panel -------------------------------------------------

local SWITCH = {
    visible_pages = true,
    sync_t_b_page_margins = true,
    status_line = true,
    embedded_css = true,
    embedded_fonts = true,
    nightmode_images = true,
}
local STEP = { -- from, to, step, unit
    font_size = { 12, 255, 0.5 },
    line_spacing = { 50, 200, 5, "%" },
    word_expansion = { 0, 20, 1, "%" },
    cjk_width_scaling = { 100, 150, 5, "%" },
    h_page_margins = { 0, 140, 5 },
    t_page_margin = { 0, 140, 5 },
    b_page_margin = { 0, 140, 5 },
}
local CONTRAST = { 0, 5, 10, 13, 15, 18, 20, 22, 25, 28, 30, 33, 36, 41, 43, 45, 49, 56 } -- places in KOReader's table
local ALIAS = { font_fine_tune = true } -- another button for font_size
local NOT_IN_LOOKS = { rotation_mode = true, view_mode = true, visible_pages = true, nightmode_images = true }

-- KOReader's words, with a capital: "best" → "Best".
local function label(word) return (tostring(word):gsub("^%l", string.upper)) end

-- Up and down a list of values. A value between two of them goes to its neighbour.
local function ladder(values)
    return function(value, direction)
        for i = direction > 0 and 1 or #values, direction > 0 and #values or 1, direction do
            if (values[i] - value) * direction > 0 then
                return values[i]
            end
        end
    end
end
local function steps(from, to, step)
    return function(value, direction)
        local pair = type(value) == "table"
        local n = (pair and value[1] or value) / step
        local moved = (direction > 0 and math.floor(n) + 1 or math.ceil(n) - 1) * step
        if moved < from or moved > to then
            return
        end
        return pair and { moved, moved } or moved
    end
end

local function fromOption(ui, option)
    local name, settings = option.name, ui.document.configurable
    local c = { id = name, key = name, name = option.name_text, title = option.name_text }
    c.look = not NOT_IN_LOOKS[name]
    -- KOReader stores one value and sends another with some events and in profiles: 1 and true
    function c.toProfile(value)
        local i = option.args and find(option.values, value)
        if i and option.args[i] ~= nil then
            return option.args[i]
        end
        return value
    end
    function c.fromProfile(arg)
        local i = find(option.args, arg)
        if i and option.values[i] ~= nil then
            return option.values[i]
        end
        return arg
    end
    function c.get() return settings[name] end
    function c.set(value)
        ui:handleEvent(Event:new("ConfigChange", name, value))
        ui:handleEvent(Event:new(option.event, c.toProfile(value)))
    end
    function c.default()
        local value = G_reader_settings:readSetting("copt_" .. name)
        if value == nil then
            value = name == "block_rendering_mode" and 3 or option.default_value -- what ReaderTypeset gives a new book
        end
        return value
    end
    function c.setDefault(value) G_reader_settings:saveSetting("copt_" .. name, value) end

    local labels = option.toggle or option.labels
    if name == "rotation_mode" then
        labels = { "0°", "90°", "180°", "270°" }
        c.closes = true -- the screen turns under it
    end
    function c.show(value)
        local i = find(option.values, value)
        if i and labels and labels[i] ~= nil then
            return label(labels[i])
        elseif type(value) == "table" then
            return value[1] == value[2] and tostring(value[1]) or value[1] .. ", " .. value[2]
        end
        return tostring(value)
    end
    local step = STEP[name]
    if step then
        c.kind, c.move = "step", steps(step[1], step[2], step[3])
        function c.show(value)
            if type(value) == "table" then
                return value[1] == value[2] and tostring(value[1]) or value[1] .. ", " .. value[2]
            end
            return value .. (step[4] or "")
        end
    elseif name == "font_gamma" then
        c.kind, c.move, c.no_layout = "step", ladder(CONTRAST), true
        local param = option.more_options_param or {}
        function c.show(value)
            local level = param.value_table and param.value_table[value + (param.value_table_shift or 0)]
            return level and (level % 1 == 0 and level .. ".0" or tostring(level)) or tostring(value)
        end
    elseif SWITCH[name] and #option.values == 2 then
        c.kind = "switch"
    elseif #option.values <= 4 then
        c.kind, c.options = "choice", {}
        for i, value in ipairs(option.values) do
            c.options[i] = { value, label(labels and labels[i] or value) }
        end
    else
        c.kind, c.move = "step", ladder(option.values)
    end
    if c.kind == "switch" then
        c.on, c.off = option.values[2], option.values[1]
        function c.show(value) return onOff(value == c.on) end
    end
    return c
end

-- ---- 2. the font and the typography menu ----------------------------------

-- The word of the option that is chosen.
local function wordFor(control)
    return function(value)
        for _i, option in ipairs(control.options) do
            if same(option[1], value) then
                return option[2]
            end
        end
        return tostring(value)
    end
end
local function switch(c)
    c.kind, c.on, c.off, c.show = "switch", true, false, onOff
    return c
end

-- A field of ReaderTypography that is saved with the book, and has its own function in the engine.
local function typography(ui, id, title, field, engine, default_on)
    local module = ui.typography
    return switch({
        id = id,
        title = title,
        get = function() return module[field] and true or false end,
        set = function(value)
            module[field] = value
            ui.document[engine](ui.document, value)
        end,
        default = function()
            return default_on and G_reader_settings:nilOrTrue(field) or G_reader_settings:isTrue(field)
        end,
        setDefault = function(value) G_reader_settings:saveSetting(field, value) end,
    })
end

local function theRest(ui)
    local module, document = ui.typography, ui.document
    local list = {
        {
            id = "font",
            key = "set_font",
            kind = "open",
            screen = "fonts",
            title = _("Font"),
            show = tostring,
            get = function() return ui.font.font_face end,
            set = function(face)
                ui.font:onSetFont(face)
                ui.font:addToRecentlySelectedList(face)
            end,
            default = function() return G_reader_settings:readSetting("cre_font") or document.default_font end,
            setDefault = function(face) G_reader_settings:saveSetting("cre_font", face) end,
        },
        typography(ui, "hyphenation", _("Enable hyphenation"), "hyphenation", "setTextHyphenation", true),
        typography(ui, "soft_hyphens", _("Trust soft hyphens"), "hyph_trust_soft_hyphens", "setTrustSoftHyphens"),
        typography(
            ui,
            "embedded_langs",
            _("Respect embedded lang tags"),
            "text_lang_embedded_langs",
            "setTextEmbeddedLangs",
            true
        ),
        switch({
            id = "hanging_punctuation",
            title = _("Hanging punctuation"),
            get = function() return module.floating_punctuation == 1 end,
            set = function(value)
                module.floating_punctuation = value and 1 or 0
                document:setFloatingPunctuation(module.floating_punctuation)
            end,
            default = function() return G_reader_settings:isTrue("floating_punctuation") end,
            setDefault = function(value) G_reader_settings:saveSetting("floating_punctuation", value) end,
        }),
        {
            id = "text_lang",
            kind = "open",
            screen = "languages",
            title = _("Typography rules"),
            look = false, -- it belongs to the book
            get = function() return module.text_lang_tag end,
            set = function(tag) module:onSetTypographyLanguage(tag) end,
            default = function() return module.book_lang_tag or module.text_lang_tag end,
            show = function(tag)
                local tags, names = module.getLangTags()
                return names[find(tags, tag)] or tag
            end,
        },
        {
            id = "hyphenation_method",
            kind = "choice",
            title = _("Hyphenation"),
            options = { { "dictionary", _("Dictionary") }, { "rules", _("Rules") }, { "soft", _("Soft only") } },
            get = function()
                return module.hyph_soft_hyphens_only and "soft"
                    or module.hyph_force_algorithmic and "rules"
                    or "dictionary"
            end,
            set = function(value)
                module.hyph_soft_hyphens_only, module.hyph_force_algorithmic = value == "soft", value == "rules"
                document:setTextHyphenationSoftHyphensOnly(module.hyph_soft_hyphens_only)
                document:setTextHyphenationForceAlgorithmic(module.hyph_force_algorithmic)
            end,
            default = function()
                return G_reader_settings:isTrue("hyph_soft_hyphens_only") and "soft"
                    or G_reader_settings:isTrue("hyph_force_algorithmic") and "rules"
                    or "dictionary"
            end,
            setDefault = function(value)
                G_reader_settings:saveSetting("hyph_soft_hyphens_only", value == "soft")
                G_reader_settings:saveSetting("hyph_force_algorithmic", value == "rules")
            end,
        },
        {
            id = "stylesheet",
            kind = "choice",
            title = _("Render style"),
            options = { { "./data/epub.css", _("Book") }, { "./data/html5.css", _("Web") } },
            hidden = document.is_fb2,
            get = function() return ui.typeset.css end,
            set = function(css) ui.typeset:setStyleSheet(css) end,
            default = function() return G_reader_settings:readSetting("copt_css") or document.default_css end,
            setDefault = function(css) G_reader_settings:saveSetting("copt_css", css) end,
        },
    }
    -- The shortest pieces a word may be cut into: { before the hyphen, after it }, or false for what the language says.
    local PIECES = { { 1, 1 }, { 2, 2 }, { 2, 3 }, { 3, 3 }, { 3, 4 }, { 4, 4 }, { 5, 5 } }
    list[#list + 1] = {
        id = "hyphenation_pieces",
        kind = "step",
        title = _("Hyphenation limits"),
        look = false,
        all_books = true,
        get = function()
            local left = G_reader_settings:readSetting("hyph_left_hyphen_min")
            return left and { left, G_reader_settings:readSetting("hyph_right_hyphen_min") or left } or false
        end,
        set = function(value)
            local left, right = value and value[1] or nil, value and value[2] or nil
            G_reader_settings:saveSetting("hyph_left_hyphen_min", left)
            G_reader_settings:saveSetting("hyph_right_hyphen_min", right)
            document:setHyphLeftHyphenMin(left or 0)
            document:setHyphRightHyphenMin(right or 0)
        end,
        default = function() return false end,
        show = function(value) return value and value[1] .. " + " .. value[2] or _("Auto") end,
        move = function(value, direction)
            local i = value and (find(PIECES, value) or 3) or 0
            if direction < 0 and i <= 1 then
                return i == 1 and false or nil
            end
            return PIECES[i + direction]
        end,
    }
    return list
end

-- ---- 3. style tweaks -------------------------------------------------------

-- What KOReader has no tweak for. The engine can do it, with one line of CSS.
local OURS = {
    {
        id = "comfort_rare_ligatures",
        title = _("Rare ligatures"),
        css = "* { font-variant-ligatures: discretionary-ligatures; }",
    },
    -- a new paragraph is clear after a heading, so good printers don't indent it (seen in Reading Style)
    {
        id = "comfort_first_flush",
        title = _("Flush after a heading"),
        css = "h1 + p, h2 + p, h3 + p, h4 + p, h5 + p, h6 + p { text-indent: 0 !important; }",
    },
    {
        id = "comfort_wrap_code",
        title = _("Wrap long lines of code"),
        css = "pre { white-space: pre-wrap !important; }",
    },
    {
        id = "comfort_quotes_plain",
        title = _("Plain quotations"),
        css = "blockquote { margin-left: 0 !important; margin-right: 0 !important; }",
    },
    {
        id = "comfort_quotes_indent",
        title = _("Indented quotations"),
        css = "blockquote { margin-left: 2em !important; margin-right: 2em !important; }",
    },
    { id = "comfort_old_numbers", title = _("Old-style numbers"), css = "* { font-variant-numeric: oldstyle-nums; }" },
    { id = "comfort_lining_numbers", title = _("Lining numbers"), css = "* { font-variant-numeric: lining-nums; }" },
}

local LETTER_SPACES = { 1, 2, 3, 4, 6, 8, 10 } -- hundredths of the letter size
for _i, space in ipairs(LETTER_SPACES) do
    OURS[#OURS + 1] = {
        id = "comfort_letter_space_" .. space,
        title = _("Letter spacing"),
        css = ("body, p, li { letter-spacing: %.2fem !important; }"):format(space / 100),
    }
end

-- Several of KOReader's tweaks behind one control: { value, label, ids that make it }. The first one is "none of them".
local NOTE = "inpage_footnote_font-size_"
local GROUPS = {
    {
        id = "alignment",
        title = _("Text alignment"),
        { "book", _("Book") },
        { "left", _("Left"), "text_align_most_left" },
        { "justify", _("Both edges"), "text_align_most_justify" },
    },
    {
        id = "paragraphs",
        title = _("Paragraphs"),
        { "book", _("Book") },
        { "indent", _("Indent"), "paragraph_indent", "paragraph_no_whitespace" },
        { "space", _("Space"), "paragraph_no_indent", "paragraph_whitespace_half" },
    },
    {
        id = "lone_lines",
        title = _("Widows and orphans"),
        { "allow", _("Allow") },
        { "some", _("Top only"), "widows_avoid_orphans_allow" },
        { "avoid", _("Avoid"), "widows_orphans_avoid" },
    },
    {
        id = "ligatures",
        title = _("Ligatures"),
        { "normal", _("Normal") },
        { "none", _("None"), "ligature_all_no_common_ligature" },
        { "rare", _("Rare too"), "comfort_rare_ligatures" },
    },
    {
        id = "numbers",
        title = _("Numbers"),
        { "font", _("Font’s") },
        { "old", _("Old-style"), "comfort_old_numbers" },
        { "lining", _("Lining"), "comfort_lining_numbers" },
    },
    {
        id = "letter_spacing",
        title = _("Letter spacing"),
        kind = "step",
        { "font", _("Font’s") },
    },
    {
        id = "quotes",
        title = _("Quotations"),
        { "book", _("Book") },
        { "plain", _("Plain"), "comfort_quotes_plain" },
        { "indent", _("Indented"), "comfort_quotes_indent" },
    },
    {
        id = "note_size",
        title = _("In-page footnote font size"),
        kind = "step",
        { "book", _("Book") },
        { 65, "65%", NOTE .. "65" },
        { 70, "70%", NOTE .. "70" },
        { 75, "75%", NOTE .. "75" },
        { 80, "80%", NOTE .. "80", also = NOTE .. "smaller" },
        { 85, "85%", NOTE .. "85" },
        { 90, "90%", NOTE .. "90" },
        { 100, "100%", NOTE .. "100" },
    },
    {
        id = "font_line_height",
        title = _("Override font-based normal line height"),
        kind = "step",
        { "font", _("Font’s") },
    },
    {
        id = "link_colour",
        title = _("Links"),
        { "book", _("Book") },
        { "black", _("Black"), "a_black" },
        { "blue", _("Blue"), "a_blue" },
    },
    {
        id = "link_weight",
        title = _("Links"),
        { "book", _("Book") },
        { "regular", _("Regular"), "a_not_bold" },
        { "bold", _("Bold"), "a_bold" },
    },
    {
        id = "link_slant",
        title = _("Links"),
        { "book", _("Book") },
        { "upright", _("Upright"), "a_not_italic" },
        { "italic", _("Italic"), "a_italic" },
    },
    {
        id = "link_underline",
        title = _("Links"),
        { "book", _("Book") },
        { "off", _("Off"), "a_not_underline" },
        { "on", _("On"), "a_underline" },
    },
    {
        id = "notes_longer",
        title = _("In-page footnote extension"),
        { "off", _("Off") },
        { "note", _("To next note"), "extend-footnote-inpage_any" },
        { "heading", _("To heading"), "extend-footnote-inpage_until_heading" },
    },
    {
        id = "blank_pages",
        title = _("Page breaks and blank pages"),
        kind = "switch",
        { false, _("Off") },
        { true, _("On"), "titles_page-break-before_avoid ", "docfragment_page-break-before_avoid " },
    },
}
-- the ones with many steps
local function group(id)
    for _i, item in ipairs(GROUPS) do
        if item.id == id then
            return item
        end
    end
end
for _i, space in ipairs(LETTER_SPACES) do
    table.insert(group("letter_spacing"), { space, "+" .. space .. "%", "comfort_letter_space_" .. space })
end
for _i, height in ipairs({ 90, 95, 100, 105, 110, 115, 120, 125, 130, 135, 140, 145, 150 }) do
    table.insert(group("font_line_height"), { height, tostring(height / 100), "normal_line-height_" .. height })
end
local CHIPS = {
    { id = "headings_new_page", title = _("New page on headings"), "%s_page-break-before_always" },
    { id = "toc_ignore", title = _("Alternative ToC hints"), "alt_toc_ignore_%s" },
}
-- KOReader's switches for footnotes at the bottom of the page: one for each kind of book
local PAGE_NOTES = { "footnote-inpage_epub", "footnote-inpage_fb2" }

-- Reads and writes tweaks. `scope` "all" means the default for every book, else this book.
-- Nothing is laid out here: Controls.apply does that once, after the last change.
local function tweakStore(ui)
    local style = ui.styletweak
    local store = {}
    function store.has(id) return style.tweaks_by_id[id] ~= nil end
    function store.on(id, scope)
        if scope == "all" then
            return style.global_tweaks[id] and true or false
        end
        return (style:isTweakEnabled(id))
    end
    function store.put(id, value, scope)
        local tweak = style.tweaks_by_id[id]
        if not tweak or store.on(id, scope) == value then
            return
        end
        store.changed = true
        if scope == "all" then
            if value and tweak.conflicts_with and tweak.global_conflicts_with ~= false then
                style:resolveConflictsBeforeMakingDefault(id, tweak.conflicts_with)
            end
            style.global_tweaks[id], style.doc_tweaks[id] = value or nil, nil
            return
        end
        if value and tweak.conflicts_with then
            style:resolveConflictsBeforeEnabling(id, tweak.conflicts_with)
        end
        local usual = style.global_tweaks[id] and true or false
        style.doc_tweaks[id] = nil
        if value ~= usual then -- the book keeps only what differs from the default
            style.doc_tweaks[id] = value
        end
        style.enabled = true
    end
    return store
end

local function fromGroup(store, group, covered)
    local c = { id = group.id, title = group.title, kind = group.kind or "choice", options = {}, tweak = true }
    local ids = {}
    for _i, choice in ipairs(group) do
        local complete = true
        for n = 3, #choice do
            covered[choice[n]] = true
            ids[#ids + 1] = choice[n]
            complete = complete and store.has(choice[n])
        end
        if choice.also then
            covered[choice.also] = true
            ids[#ids + 1] = choice.also
        end
        if complete then
            c.options[#c.options + 1] = choice
        end
    end
    c.hidden = #c.options < 2
    local function read(scope)
        for i = #c.options, 2, -1 do
            local choice, all = c.options[i], true
            for n = 3, #choice do
                all = all and store.on(choice[n], scope)
            end
            if all or (choice.also and store.on(choice.also, scope)) then
                return choice[1]
            end
        end
        return c.options[1][1]
    end
    local function write(value, scope)
        for _i, id in ipairs(ids) do
            store.put(id, false, scope)
        end
        for _i, choice in ipairs(c.options) do
            if choice[1] == value then
                for n = 3, #choice do
                    store.put(choice[n], true, scope)
                end
            end
        end
    end
    function c.get() return read() end
    function c.set(value) write(value) end
    function c.default() return read("all") end
    function c.setDefault(value) write(value, "all") end
    function c.move(value, direction)
        for i, choice in ipairs(c.options) do
            if choice[1] == value then
                return c.options[i + direction] and c.options[i + direction][1]
            end
        end
    end
    c.on, c.off = true, false
    return c
end

local function fromChips(store, group, covered)
    local c = { id = group.id, title = group.title, kind = "chips", options = {}, tweak = true }
    for level = 1, 6 do
        local id = group[1]:format("h" .. level)
        covered[id] = true
        if store.has(id) then
            c.options[#c.options + 1] = { id, "H" .. level }
        end
    end
    c.hidden = #c.options == 0
    local function read(scope)
        local on = {}
        for i, choice in ipairs(c.options) do
            on[i] = store.on(choice[1], scope)
        end
        return on
    end
    local function write(value, scope)
        for i, choice in ipairs(c.options) do
            store.put(choice[1], value[i] or false, scope)
        end
    end
    function c.get() return read() end
    function c.set(value) write(value) end
    function c.default() return read("all") end
    function c.setDefault(value) write(value, "all") end
    function c.show(value)
        local on = {}
        for i, choice in ipairs(c.options) do
            on[#on + 1] = value[i] and choice[2] or nil
        end
        return #on > 0 and table.concat(on, ", ") or _("None")
    end
    return c
end

-- Where a note opens. Two of the three are one setting for all books; the first is a tweak of this one.
local function footnotes(store, covered)
    for _i, id in ipairs(PAGE_NOTES) do
        covered[id] = true
    end
    local function read(scope)
        return (store.on(PAGE_NOTES[1], scope) or store.on(PAGE_NOTES[2], scope)) and "page"
            or G_reader_settings:isTrue("footnote_link_in_popup") and "popup"
            or "jump"
    end
    local function write(value, scope)
        for _i, id in ipairs(PAGE_NOTES) do
            store.put(id, value == "page", scope)
        end
        if value ~= "page" then
            G_reader_settings:saveSetting("footnote_link_in_popup", value == "popup")
        end
    end
    return {
        id = "footnotes",
        tweak = true,
        title = _("In-page EPUB footnotes"),
        kind = "choice",
        options = { { "page", _("Page") }, { "popup", _("Sheet") }, { "jump", _("Jump") } },
        get = function() return read() end,
        set = function(value) write(value) end,
        default = function() return read("all") end,
        setDefault = function(value) write(value, "all") end,
    }
end

local function fromTweak(store, tweak)
    return switch({
        id = tweak.id:match("^%s*(.-)%s*$"),
        title = tweak.title,
        description = tweak.description,
        get = function() return store.on(tweak.id) end,
        set = function(value) store.put(tweak.id, value) end,
        default = function() return store.on(tweak.id, "all") end,
        setDefault = function(value) store.put(tweak.id, value, "all") end,
        tweak = true,
        single = true, -- a look keeps it only when it's on
    })
end

-- ---- all of them -------------------------------------------------------------

-- Before the book's settings are read: KOReader forgets a tweak it doesn't know.
function Controls.setup(ui)
    for _i, tweak in ipairs(OURS) do
        tweak.priority = 1
        ui.styletweak.tweaks_by_id[tweak.id] = tweak
    end
end

-- { list = controls in no special order, by = { id = control }, store = tweaks }. Made once per book.
function Controls.of(ui)
    if ui.comfort_controls then
        return ui.comfort_controls
    end
    local set = { list = {}, by = {}, store = tweakStore(ui), ui = ui }
    local function add(control)
        control.show = control.show or wordFor(control)
        if not control.hidden and not set.by[control.id] then
            set.list[#set.list + 1] = control
            set.by[control.id] = control
        end
    end
    for _i, tab in ipairs(CreOptions) do
        for _j, option in ipairs(tab.options) do
            if option.event and option.values and option.values[1] ~= nil and not ALIAS[option.name] then
                add(fromOption(ui, option))
            end
        end
    end
    for _i, control in ipairs(theRest(ui)) do
        add(control)
    end
    local covered = {}
    for _i, group in ipairs(GROUPS) do
        add(fromGroup(set.store, group, covered))
    end
    for _i, group in ipairs(CHIPS) do
        add(fromChips(set.store, group, covered))
    end
    add(footnotes(set.store, covered))
    local rest = {}
    for id, tweak in pairs(ui.styletweak.tweaks_by_id) do
        if not covered[id] then
            rest[#rest + 1] = tweak
        end
    end
    table.sort(rest, function(a, b) return a.id < b.id end)
    for _i, tweak in ipairs(rest) do
        add(fromTweak(set.store, tweak))
    end
    ui.comfort_controls = set
    return set
end

-- Every change goes through here, and into the ledger: that is how the way back is known.
function Controls.apply(set, changes)
    return Ledger.track(set.ui, function() return Controls.make(set, changes) end)
end

-- Make several changes and lay the book out once, or not at all if nothing in them moves text: { id = value }.
-- Returns whether a layout follows. It isn't done yet then: KOReader does it after the next repaint.
function Controls.make(set, changes)
    local ui, layout = set.ui, false
    set.store.changed = false
    Notification:setNotifySource(0) -- we show the new values ourselves
    ui:handleEvent(Event:new("BatchedUpdate"))
    local ok, err = pcall(function()
        for _i, control in ipairs(set.list) do -- in one fixed order: some settings push others aside
            local value = changes[control.id]
            if value ~= nil and not same(control.get(), value) then
                control.set(value)
                -- a tweak alone changes nothing yet: the style sheet below decides
                layout = layout or not (control.no_layout or control.tweak)
            end
        end
        if set.store.changed then
            local style = ui.styletweak
            local before = style:getCssText()
            style:updateCssText()
            if style:getCssText() ~= before then -- the engine reads the whole style sheet again: only if it says something new
                ui:handleEvent(Event:new("ApplyStyleSheet"))
                layout = true
            end
        end
    end)
    Notification:resetNotifySource()
    if layout then
        ui:handleEvent(Event:new("BatchedUpdateDone"))
    else -- nothing moved: leave the count as it was, and skip the layout
        ui.rolling.batched_update_count = math.max(0, (ui.rolling.batched_update_count or 1) - 1)
    end
    if not ok then
        error(err)
    end
    return layout
end

function Controls.count(changes)
    local n = 0
    for _id in pairs(changes) do
        n = n + 1
    end
    return n
end

return Controls
