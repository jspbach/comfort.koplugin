-- Every type setting KOReader has, behind one face: get, set, default, and how to show it. No screens here.
--
-- Three sources, read when a book opens, so that a new KOReader brings its new settings by itself:
--   1. KOReader's bottom panel (creoptions.lua)
--   2. the font, and KOReader's typography menu
--   3. style tweaks: KOReader's, the reader's own .css files, and a few that Comfort adds
local CreOptions = require("ui/data/creoptions")
local Event = require("ui/event")
local Ledger = require("src/modules/data/comfort_ledger")
local Notification = require("ui/widget/notification")
local _ = require("gettext")

---One setting. A screen needs nothing else to show it and change it.
---`value` below is whatever this setting uses: a number, a word, true or false, a pair such as { 10, 10 } for the left and
---right margin, or for "chips" a list of true and false, one for each option.
---@class Control
---@field id string             its name in Comfort, and in the headings of lessons/*.md
---@field title string          what KOReader calls it, in the reader's language
---@field name? string          the same as `title`, for settings of the bottom panel
---@field description? string   KOReader's explanation, for style tweaks
---@field kind string           how it is shown:
---                             "switch": on or off. "choice": a few words side by side. "step": less and more.
---                             "chips": several that can each be on. "open": a list of its own
---@field get fun(): any            the open book's value
---@field set fun(value: any)       changes the open book. Call it through Controls.apply only
---@field default fun(): any        the value a new book gets
---@field setDefault? fun(value: any)  nil if it has no default to set
---@field show fun(value: any): string the value in words
---@field on? any               switch: its value when on
---@field off? any              switch: its value when off
---@field options? any[][]      choice and chips: { value, word } for each
---@field move? fun(value: any, direction: number): any   step: the next value up (1) or down (-1); nil at the end
---@field screen? string        open: "fonts" or "languages"
---@field key? string           its name in a KOReader profile; nil if profiles don't know it
---@field toProfile? fun(value: any): any    the value as a profile stores it
---@field fromProfile? fun(argument: any): any  and back
---@field look? boolean         false keeps it out of looks
---@field all_books? boolean    true if it is one setting for all books
---@field closes? boolean       true if changing it turns the screen, so that the window must close
---@field no_layout? boolean    true if changing it doesn't move any text
---@field tweak? boolean        true if it is made of style tweaks
---@field single? boolean       true for a tweak with a switch of its own. A look keeps it only when it's on
---@field hidden? boolean       true if this book or this KOReader has no use for it. Such a control isn't in the set

---All controls of the open book.
---@class ControlSet
---@field list Control[]              in a fixed order, which is also the order in which changes are made
---@field by table<string, Control>   the same by id
---@field store TweakStore
---@field ui ReaderUI

---@class Controls
local Controls = {}

---Whether two values of a setting are equal. Lists are compared item by item.
---@param one any
---@param other any
---@return boolean
function Controls.same(one, other)
    if type(one) == "table" and type(other) == "table" then
        for i = 1, math.max(#one, #other) do
            if one[i] ~= other[i] then
                return false
            end
        end
        return true
    end
    return one == other
end
local same = Controls.same

---The place of a value in a list, or nil. The list may be nil.
local function find(list, value)
    for i, item in ipairs(list or {}) do
        if same(item, value) then
            return i
        end
    end
end

---The words for a switch.
local function onOff(value) return value and _("On") or _("Off") end

-- ---- 1. the bottom panel -------------------------------------------------

-- ============================================================================
-- CORE: Which kind of control a setting of KOReader's bottom panel gets
--
-- The tables name the settings that need something special; `giveKind` below looks them up and decides about all others by
-- how many values they have. To give a setting finer steps, a switch, or to keep it out of looks, change its table here.
-- ============================================================================

-- On or off. KOReader has two values for them: the first is off, the second on.
local SWITCH = {
    visible_pages = true,
    sync_t_b_page_margins = true,
    status_line = true,
    embedded_css = true,
    embedded_fonts = true,
    nightmode_images = true,
}
-- Less and more, in finer steps than the panel's own: { lowest, highest, step, unit }
local STEP = {
    font_size = { 12, 255, 0.5 },
    line_spacing = { 50, 200, 5, "%" },
    word_expansion = { 0, 20, 1, "%" },
    cjk_width_scaling = { 100, 150, 5, "%" },
    h_page_margins = { 0, 140, 5 },
    t_page_margin = { 0, 140, 5 },
    b_page_margin = { 0, 140, 5 },
}
-- The steps of the contrast: places in KOReader's table of gamma values, counted from 0. Place 15 is 1.0, "no change".
local CONTRAST = { 0, 5, 10, 13, 15, 18, 20, 22, 25, 28, 30, 33, 36, 41, 43, 45, 49, 56 }
-- Left out: it is another button for font_size
local ALIAS = { font_fine_tune = true }
local NOT_IN_LOOKS = { rotation_mode = true, view_mode = true, visible_pages = true, nightmode_images = true }

---KOReader's word with a capital: "best" gives "Best". Takes numbers too.
local function label(word)
    -- the first letter, if it is a small one
    return (tostring(word):gsub("^%l", string.upper))
end

---A pair as "10, 20", or as "10" if both sides are equal.
local function showPair(pair) return pair[1] == pair[2] and tostring(pair[1]) or pair[1] .. ", " .. pair[2] end

---Makes a `move` function that goes up and down a list of rising values. A value between two of them goes to its neighbour.
---@param values number[]
---@return fun(value: number, direction: number): number?
local function ladder(values)
    return function(value, direction)
        local first, last = 1, #values
        if direction < 0 then
            first, last = last, first
        end
        for i = first, last, direction do
            -- the first one on the wanted side of the value
            if (values[i] - value) * direction > 0 then
                return values[i]
            end
        end
    end
end

---Makes a `move` function for even steps. A value between two steps goes to the nearest one in that direction: with a step of
---5, up from 12 is 15 and down is 10. A pair moves as one, by its first number, and both sides get the same.
---@param lowest number
---@param highest number
---@param step number
---@return fun(value: number|number[], direction: number): any
local function steps(lowest, highest, step)
    return function(value, direction)
        local is_pair = type(value) == "table"
        local steps_from_zero = (is_pair and value[1] or value) / step
        local moved = (direction > 0 and math.floor(steps_from_zero) + 1 or math.ceil(steps_from_zero) - 1) * step
        if moved < lowest or moved > highest then
            return
        end
        return is_pair and { moved, moved } or moved
    end
end

---Decides how a setting is shown, and fills in what that kind needs. May replace `show`.
---@param control Control  with `show` in place
---@param option table     KOReader's description of the setting, from creoptions.lua
---@param labels? any[]    KOReader's words for the values, in the same order
local function giveKind(control, option, labels)
    local name = option.name
    local step = STEP[name]
    if step then
        control.kind, control.move = "step", steps(step[1], step[2], step[3])
        function control.show(value)
            if type(value) == "table" then
                return showPair(value)
            end
            return value .. (step[4] or "")
        end
    elseif name == "font_gamma" then
        control.kind, control.move, control.no_layout = "step", ladder(CONTRAST), true
        -- KOReader stores a place in a table and shows what is there: 15 is "1.0"
        local param = option.more_options_param or {}
        function control.show(value)
            local gamma = param.value_table and param.value_table[value + (param.value_table_shift or 0)]
            return gamma and (gamma % 1 == 0 and gamma .. ".0" or tostring(gamma)) or tostring(value)
        end
    elseif SWITCH[name] and #option.values == 2 then
        control.kind = "switch"
        control.on, control.off = option.values[2], option.values[1]
        function control.show(value) return onOff(value == control.on) end
    elseif #option.values <= 4 then
        control.kind, control.options = "choice", {}
        for i, value in ipairs(option.values) do
            control.options[i] = { value, label(labels and labels[i] or value) }
        end
    else
        control.kind, control.move = "step", ladder(option.values)
    end
end

---Makes the control for one setting of the bottom panel.
---@param ui ReaderUI
---@param option table  KOReader's description of it, from creoptions.lua
---@return Control
local function fromOption(ui, option)
    local name, settings = option.name, ui.document.configurable
    local control = { id = name, key = name, name = option.name_text, title = option.name_text }
    control.look = not NOT_IN_LOOKS[name]

    -- KOReader stores one value, and sends another with some events and in profiles: 1 and true.
    -- `values` and `args` hold the two in the same order.
    function control.toProfile(value)
        local i = option.args and find(option.values, value)
        if i and option.args[i] ~= nil then
            return option.args[i]
        end
        return value
    end
    function control.fromProfile(argument)
        local i = find(option.args, argument)
        if i and option.values[i] ~= nil then
            return option.values[i]
        end
        return argument
    end

    function control.get() return settings[name] end
    function control.set(value) -- the two events that the panel sends for a tap
        ui:handleEvent(Event:new("ConfigChange", name, value))
        ui:handleEvent(Event:new(option.event, control.toProfile(value)))
    end
    function control.default()
        local value = G_reader_settings:readSetting("copt_" .. name)
        if value == nil then
            value = name == "block_rendering_mode" and 3 or option.default_value -- what ReaderTypeset gives a new book
        end
        return value
    end
    function control.setDefault(value) G_reader_settings:saveSetting("copt_" .. name, value) end

    local labels = option.toggle or option.labels
    if name == "rotation_mode" then
        labels = { "0°", "90°", "180°", "270°" }
        control.closes = true -- the screen turns under it
    end
    function control.show(value)
        local i = find(option.values, value)
        if i and labels and labels[i] ~= nil then
            return label(labels[i])
        elseif type(value) == "table" then
            return showPair(value)
        end
        return tostring(value)
    end
    giveKind(control, option, labels)
    return control
end

-- ---- 2. the font and the typography menu ----------------------------------

---Makes a `show` function that gives the word of the chosen option.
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

---Makes a control a switch between true and false. Returns the same table.
local function switch(control)
    control.kind, control.on, control.off, control.show = "switch", true, false, onOff
    return control
end

---Makes a switch for a field of KOReader's ReaderTypography that is saved with the book.
---@param ui ReaderUI
---@param id string
---@param title string
---@param field string         the field's name, which is also the name of KOReader's default for it
---@param engine string        the function of the document that hands the value to the engine
---@param default_on? boolean  true if KOReader has it on until somebody turns it off
---@return Control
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

---Makes the controls for the font, the typography menu and the base style sheet. Each is written out, because KOReader has no
---list of them as it has for the bottom panel.
---@param ui ReaderUI
---@return Control[]
local function typographyControls(ui)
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
    -- The shortest pieces a word may be cut into: { letters before the hyphen, letters after it }.
    -- The value is false for what the language says, shown as "Auto".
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
            -- "Auto" comes before the first pair. A pair that isn't in the list counts as the third.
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
-- The ids are saved with books and in looks, so they must stay as they are.
local OUR_TWEAKS = {
    {
        id = "comfort_rare_ligatures",
        title = _("Rare ligatures"),
        css = "* { font-variant-ligatures: discretionary-ligatures; }",
    },
    -- a new paragraph is clear after a heading, so good printers don't indent it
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
    OUR_TWEAKS[#OUR_TWEAKS + 1] = {
        id = "comfort_letter_space_" .. space,
        title = _("Letter spacing"),
        css = ("body, p, li { letter-spacing: %.2fem !important; }"):format(space / 100),
    }
end

-- ============================================================================
-- CORE: Which style tweaks share one control
--
-- Tweaks that exclude each other are one question with several answers. Every group below becomes a control, and each of its
-- lines an answer: { value, word, ids of the tweaks that make it }. The first line is "none of them". An answer whose tweaks
-- this KOReader doesn't have is left out. A tweak that is in no group gets a switch of its own.
-- To put tweaks together or apart, or to add an answer, change the groups here.
-- ============================================================================

-- `also` in a line names one more tweak that reads as this answer. It is never turned on.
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

---One of the groups above, by its id.
local function groupById(id)
    for _i, group in ipairs(GROUPS) do
        if group.id == id then
            return group
        end
    end
end
-- the answers of the two groups with many steps
for _i, space in ipairs(LETTER_SPACES) do
    table.insert(groupById("letter_spacing"), { space, "+" .. space .. "%", "comfort_letter_space_" .. space })
end
for _i, height in ipairs({ 90, 95, 100, 105, 110, 115, 120, 125, 130, 135, 140, 145, 150 }) do
    table.insert(groupById("font_line_height"), { height, tostring(height / 100), "normal_line-height_" .. height })
end
-- Tweaks that come once for each level of heading: %s stands for "h1" to "h6"
local CHIPS = {
    { id = "headings_new_page", title = _("New page on headings"), "%s_page-break-before_always" },
    { id = "toc_ignore", title = _("Alternative ToC hints"), "alt_toc_ignore_%s" },
}
-- KOReader's switches for footnotes at the bottom of the page: one for each kind of book
local PAGE_NOTES = { "footnote-inpage_epub", "footnote-inpage_fb2" }

---Reads and writes style tweaks. Nothing is laid out here: Controls.make does that once, after the last change.
---A `scope` of "all" means the default for every book, nil the open book.
---An id that this KOReader doesn't have counts as off, and turning it on does nothing.
---@class TweakStore
---@field changed? boolean  put() sets it to true when it changes something
---@field has fun(id: string): boolean                 whether this KOReader has the tweak
---@field on fun(id: string, scope?: string): boolean  whether it is on
---@field put fun(id: string, value: boolean, scope?: string)  turns it on or off. Does nothing if it is so already

---@param ui ReaderUI
---@return TweakStore
local function tweakStore(ui)
    local style = ui.styletweak
    local store = {}
    function store.has(id) return style.tweaks_by_id[id] ~= nil end
    function store.on(id, scope)
        if scope == "all" then
            return style.global_tweaks[id] and true or false
        end
        return (style:isTweakEnabled(id)) -- the brackets keep the first of its two results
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

---Makes the control for one of the GROUPS.
---@param store TweakStore
---@param group table                    one of GROUPS
---@param covered table<string, boolean>  gets the ids of the group's tweaks, so that they don't get a switch of their own
---@return Control
local function fromGroup(store, group, covered)
    local control = { id = group.id, title = group.title, kind = group.kind or "choice", options = {}, tweak = true }
    local FIRST_ID = 3 -- in an answer, after its value and its word

    -- the answers that this KOReader can give, and the ids of all tweaks in the group
    local ids = {}
    for _i, answer in ipairs(group) do
        local complete = true
        for position = FIRST_ID, #answer do
            covered[answer[position]] = true
            ids[#ids + 1] = answer[position]
            complete = complete and store.has(answer[position])
        end
        if answer.also then
            covered[answer.also] = true
            ids[#ids + 1] = answer.also
        end
        if complete then
            control.options[#control.options + 1] = answer
        end
    end
    control.hidden = #control.options < 2

    ---The value of the last answer whose tweaks are all on, else of the first answer: "none of them".
    local function read(scope)
        for i = #control.options, 2, -1 do
            local answer, all_on = control.options[i], true
            for position = FIRST_ID, #answer do
                all_on = all_on and store.on(answer[position], scope)
            end
            if all_on or (answer.also and store.on(answer.also, scope)) then
                return answer[1]
            end
        end
        return control.options[1][1]
    end
    ---Turns the whole group off, then the tweaks of one answer on.
    local function write(value, scope)
        for _i, id in ipairs(ids) do
            store.put(id, false, scope)
        end
        for _i, answer in ipairs(control.options) do
            if answer[1] == value then
                for position = FIRST_ID, #answer do
                    store.put(answer[position], true, scope)
                end
            end
        end
    end
    function control.get() return read() end
    function control.set(value) write(value) end
    function control.default() return read("all") end
    function control.setDefault(value) write(value, "all") end
    function control.move(value, direction)
        for i, answer in ipairs(control.options) do
            if answer[1] == value then
                return control.options[i + direction] and control.options[i + direction][1]
            end
        end
    end
    control.on, control.off = true, false -- for the group that is a switch
    return control
end

---Makes the control for one of the CHIPS: a chip for each level of heading, H1 to H6.
---@param store TweakStore
---@param group table                    one of CHIPS
---@param covered table<string, boolean>  gets the ids of its tweaks, as in fromGroup
---@return Control
local function fromChips(store, group, covered)
    local control = { id = group.id, title = group.title, kind = "chips", options = {}, tweak = true }
    for level = 1, 6 do
        local id = group[1]:format("h" .. level)
        covered[id] = true
        if store.has(id) then
            control.options[#control.options + 1] = { id, "H" .. level }
        end
    end
    control.hidden = #control.options == 0
    local function read(scope)
        local states = {}
        for i, chip in ipairs(control.options) do
            states[i] = store.on(chip[1], scope)
        end
        return states
    end
    local function write(value, scope)
        for i, chip in ipairs(control.options) do
            store.put(chip[1], value[i] or false, scope)
        end
    end
    function control.get() return read() end
    function control.set(value) write(value) end
    function control.default() return read("all") end
    function control.setDefault(value) write(value, "all") end
    function control.show(value) -- the ones that are on: "H1, H2"
        local words = {}
        for i, chip in ipairs(control.options) do
            words[#words + 1] = value[i] and chip[2] or nil
        end
        return #words > 0 and table.concat(words, ", ") or _("None")
    end
    return control
end

---Makes the control for where a footnote opens. "Page" is a tweak of this book. The other two are one KOReader setting for all
---books, which counts only while the tweak is off.
---@param store TweakStore
---@param covered table<string, boolean>  gets the ids of its tweaks, as in fromGroup
---@return Control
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

---Makes a switch for a tweak that is in no group: one that KOReader added, or a .css file of the reader's own.
---@param store TweakStore
---@param tweak table  KOReader's description of it: id, title, description
---@return Control
local function fromTweak(store, tweak)
    return switch({
        -- without spaces around it: KOReader's "publisher_page-breaks_avoid " has one at its end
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

---Adds Comfort's own tweaks to KOReader's. Call it for each opened book, before the book's settings are read: KOReader forgets
---a tweak that it doesn't know by then.
---@param ui ReaderUI
function Controls.setup(ui)
    for _i, tweak in ipairs(OUR_TWEAKS) do
        tweak.priority = 1
        ui.styletweak.tweaks_by_id[tweak.id] = tweak
    end
end

---The controls of the open book. They are made at the first call and kept with the book; later calls return the same set.
---Requires a book that flows (EPUB, not PDF).
---@param ui ReaderUI
---@return ControlSet
function Controls.of(ui)
    if ui.comfort_controls then
        return ui.comfort_controls
    end
    local set = { list = {}, by = {}, store = tweakStore(ui), ui = ui }
    ---Takes a control into the set, unless it is hidden or its id is already there.
    local function add(control)
        control.show = control.show or wordFor(control)
        if not control.hidden and not set.by[control.id] then
            set.list[#set.list + 1] = control
            set.by[control.id] = control
        end
    end
    -- 1. the bottom panel: only what has values and an event to set them
    for _i, tab in ipairs(CreOptions) do
        for _j, option in ipairs(tab.options) do
            if option.event and option.values and option.values[1] ~= nil and not ALIAS[option.name] then
                add(fromOption(ui, option))
            end
        end
    end
    -- 2. the font and the typography menu
    for _i, control in ipairs(typographyControls(ui)) do
        add(control)
    end
    -- 3. style tweaks: first the groups, then a switch for every tweak that is in none, in the order of their ids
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
    table.sort(rest, function(one, other) return one.id < other.id end)
    for _i, tweak in ipairs(rest) do
        add(fromTweak(set.store, tweak))
    end
    ui.comfort_controls = set
    return set
end

-- ============================================================================
-- CORE: When the book is laid out again
--
-- A layout can take seconds in a long book, so many changes share one, and a change that moves no text gets none.
-- To change what causes a layout, start here.
-- ============================================================================

---Changes settings of the open book and writes down in the ledger what they were before. This is the way to change a setting:
---without the ledger, leaving Comfort couldn't put it back.
---@param set ControlSet
---@param changes table<string, any>  the new values by control id, such as { font_size = 21, ligatures = "rare" }
---@return boolean layout  whether a layout follows, as in Controls.make
function Controls.apply(set, changes)
    return Ledger.track(set.ui, function() return Controls.make(set, changes) end)
end

---Makes the changes for Controls.apply, without the ledger. Lays the book out once, or not at all if nothing in them moves
---text. Ids that the set doesn't have are ignored, and so are values that are in use already. If a change fails, the ones
---before it stay, KOReader is left ready for the next, and the error is raised again.
---@param set ControlSet
---@param changes table<string, any>  as in Controls.apply
---@return boolean layout  true if a layout follows. It isn't done yet then: KOReader does it after the next repaint
function Controls.make(set, changes)
    local ui, layout = set.ui, false
    set.store.changed = false
    Notification:setNotifySource(0) -- we show the new values ourselves
    ui:handleEvent(Event:new("BatchedUpdate")) -- KOReader now waits with the layout until BatchedUpdateDone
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

---How many changes there are.
---@param changes table<string, any>  as in Controls.apply
---@return number
function Controls.count(changes)
    local count = 0
    for _id in pairs(changes) do
        count = count + 1
    end
    return count
end

return Controls
