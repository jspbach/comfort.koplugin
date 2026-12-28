-- Test driver: loaded by KOReader as a user patch. Waits for the book, runs one scenario, quits.
-- A scenario is `return function(D) … end`; D has taps, holds, screenshots and a log. See docs/DEVELOPMENT.md.
-- tests/run.sh starts it, and says what to do in environment variables:
--   SCNF     the scenario's file
--   OUTD     the folder for its log and screenshots
--   REMOVE   "module:method,…": KOReader functions to delete before plugins load, to act like a changed KOReader
--   LATE     seconds to wait for the book, if not 3.5

-- "ui/uimanager:show,device:info" gives "ui/uimanager" and "show", then "device" and "info"
for module, method in (os.getenv("REMOVE") or ""):gmatch("([^:,]+):([^,]+)") do
    require(module)[method] = nil
end
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local time = require("ui/time")
local ReaderUI = require("apps/reader/readerui")
local OUT = os.getenv("OUTD")

---What a scenario works with; it calls this D. A scenario runs as a coroutine: everything that waits (D.w, D.tap, D.hold, …) gives KOReader time to react, and can
---only be called from the scenario itself, not from a callback.
---@class Driver
---@field ui ReaderUI  the open book's; after a book was opened again, call D.sync
local Driver = {}

---A second book, for tests about more than one.
---@return string path  the file doesn't exist unless the scenario makes it
function Driver.other() return OUT .. "/../other.epub" end

-- ---- checks and log -------------------------------------------------------------

local passed, failed = 0, 0
---Checks one thing, and writes a line to the log if it is wrong.
---@param name string
---@param condition any  false and nil are failures
---@param shown? any     printed on failure, usually the value that was wrong
function Driver.ok(name, condition, shown)
    if condition then
        passed = passed + 1
    else
        failed = failed + 1
        Driver.log("** FAIL", name, tostring(shown))
    end
end
---Prints the score. Every scenario ends with it: a log without "FAIL 0" counts as failed.
function Driver.done() Driver.log("PASS", passed, "FAIL", failed) end
---Writes a line to log.txt.
---@param ... any  separated by spaces; at the first nil the line may end
function Driver.log(...)
    local file = io.open(OUT .. "/log.txt", "a")
    local words = { ... }
    for i = 1, #words do
        words[i] = tostring(words[i])
    end
    file:write(table.concat(words, " ") .. "\n")
    file:close()
end
---Saves the screen as a picture.
---@param name string  without ".png"
function Driver.shot(name)
    UIManager:forceRePaint()
    Screen.bb:writePNG(OUT .. "/" .. name .. ".png")
    Driver.log("shot", name)
end

-- ---- waiting, and gestures -------------------------------------------------------------

---Waits, while KOReader goes on.
---@param seconds? number  0.7 if missing
function Driver.w(seconds)
    local scenario = coroutine.running()
    UIManager:scheduleIn(seconds or 0.7, function()
        local ok, err = coroutine.resume(scenario)
        if not ok then
            Driver.log("ERR", err, debug.traceback(scenario))
            os.exit(1)
        end
    end)
    coroutine.yield()
end
---Sends one gesture, as if a finger had made it. Doesn't wait.
---@param gesture_name string  KOReader's name for it, such as "tap", "hold" or "swipe"
---@param x number
---@param y number
---@param extra? table         more fields of the gesture, such as { direction = "north" }
function Driver.g(gesture_name, x, y, extra)
    local gesture = { ges = gesture_name, pos = Geom:new({ x = x, y = y, w = 0, h = 0 }), time = time.realtime() }
    for key, value in pairs(extra or {}) do
        gesture[key] = value
    end
    UIManager:sendEvent(Event:new("Gesture", gesture))
end
---Taps, and waits.
---@param x number
---@param y number
function Driver.tap(x, y)
    Driver.g("tap", x, y)
    Driver.w(0.8)
end
---Holds at one point, drags to another, lifts the finger, and waits. This is how words are marked.
---@param from_x number  where the finger goes down
---@param from_y number
---@param to_x number  where it is lifted
---@param to_y number
function Driver.hold(from_x, from_y, to_x, to_y)
    Driver.g("hold", from_x, from_y)
    Driver.w(0.3)
    Driver.g("hold_pan", to_x, to_y, {
        relative = Geom:new({ x = to_x - from_x, y = to_y - from_y, w = 0, h = 0 }),
        distance = 100,
        direction = "east",
    })
    Driver.w(0.3)
    Driver.g("hold_release", to_x, to_y)
    Driver.w(1.2)
end

-- ---- the book -------------------------------------------------------------

---The current page.
---@return number
function Driver.page() return Driver.ui.document:getCurrentPage() end
---Goes to the beginning of a file in the EPUB, and waits.
---@param number number|string  its number in KOReader's names for them, "_doc_fragment_…"
function Driver.goxp(number)
    Driver.ui:handleEvent(Event:new("GotoXPointer", "#_doc_fragment_" .. number))
    Driver.w(0.8)
end
---The links on the page.
---@return table[]  as KOReader gives them
function Driver.links() return Driver.ui.document:getPageLinks(true) or {} end
---Taps the first link on the page whose target matches, and waits. Logs all links if there is none.
---@param pattern string  a Lua pattern, such as "note%-3"
---@return true? found
function Driver.taplink(pattern)
    for _, link in ipairs(Driver.links()) do
        local target = link.section or link.uri or ""
        if target:find(pattern) then
            -- the middle between its start and its end
            local x = (link.start_x + (link.end_x or link.start_x)) / 2
            local y = (link.start_y + (link.end_y or link.start_y)) / 2
            Driver.log("tap link", target, x, y, "page", Driver.page())
            Driver.tap(x, y)
            return true
        end
    end
    Driver.log("NO LINK", pattern)
    for _, link in ipairs(Driver.links()) do
        Driver.log("  has", link.section or link.uri)
    end
end
---Takes the reader that is open now, after the book was closed and opened again.
---@return ReaderUI
function Driver.sync()
    Driver.ui = ReaderUI.instance
    return Driver.ui
end

-- ---- windows and buttons -------------------------------------------------------------

---The window on top, leaving out short messages, which let taps through.
---@return Widget window
---@return string name  its name, id or title, for the log
function Driver.top()
    local stack = UIManager._window_stack
    local position = #stack
    while position > 1 and stack[position].widget.toast do
        position = position - 1
    end
    local window = stack[position].widget
    return window,
        (window.name or window.id or (window.title and "titled:" .. tostring(window.title)) or tostring(window))
end
---An open window by its name, the topmost if there are several.
---@param name string
---@return Widget?
function Driver.find(name)
    for i = #UIManager._window_stack, 1, -1 do
        local window = UIManager._window_stack[i].widget
        if window.name == name then
            return window
        end
    end
end
---Closes every window above the book.
function Driver.closeAll()
    while Driver.top() ~= Driver.ui do
        UIManager:close((Driver.top()))
    end
end
---Calls a function for a widget and everything in it, each once, parents first.
---@param widget any       anything but a table is skipped
---@param visit fun(widget: Widget)
---@param seen? table      only for its calls to itself
function Driver.tree(widget, visit, seen)
    seen = seen or {}
    if type(widget) ~= "table" or seen[widget] then
        return
    end
    seen[widget] = true
    visit(widget)
    for i = 1, #widget do
        Driver.tree(widget[i], visit, seen)
    end
end
---Comfort's buttons in a window: those that have been drawn.
---@param window Widget
---@return Widget[]
function Driver.btns(window)
    local buttons = {}
    Driver.tree(window, function(widget)
        if widget.onTapIt and widget.dimen and widget.dimen.w > 0 then
            buttons[#buttons + 1] = widget
        end
    end)
    return buttons
end
---One of Comfort's buttons by its hint, the name that a long press shows.
---@param window Widget
---@param hint string
---@return Widget?
function Driver.named(window, hint)
    for _, button in ipairs(Driver.btns(window)) do
        if button.hint == hint then
            return button
        end
    end
end
---One of Comfort's buttons by a text in it.
---@param window Widget
---@param text string  a part of it is enough
---@return Widget?
function Driver.labelled(window, text)
    for _, button in ipairs(Driver.btns(window)) do
        local hit
        Driver.tree(button, function(widget)
            if widget.text and tostring(widget.text):find(text, 1, true) then
                hit = true
            end
        end)
        if hit then
            return button
        end
    end
end
---Taps the middle of one of Comfort's buttons, and waits.
---@param button? Widget  nil, when D.named found none, counts as a failed check
---@return nil
function Driver.press(button)
    if not button then
        return Driver.ok("button missing", false)
    end
    Driver.tap(button.dimen.x + button.dimen.w / 2, button.dimen.y + button.dimen.h / 2)
end
---Taps one of KOReader's own buttons in the window on top, and waits. Logs it if there is none.
---@param text string  its whole text
---@return true? found
function Driver.tapbtn(text)
    local window = Driver.top()
    local hit
    Driver.tree(window, function(widget)
        if widget.text == text and widget.callback and widget.dimen then
            hit = widget
        end
    end)
    if hit then
        local place = hit.dimen
        Driver.log("btn", text, place.x, place.y)
        Driver.tap(place.x + place.w / 2, place.y + place.h / 2)
        return true
    else
        Driver.log("NO BTN", text)
    end
end

-- ---- running the scenario -------------------------------------------------------------

UIManager:scheduleIn(tonumber(os.getenv("LATE") or 3.5), function()
    Driver.ui = ReaderUI.instance
    if not Driver.ui then
        Driver.log("no reader")
        os.exit(1)
    end
    local scenario_file = assert(loadfile(os.getenv("SCNF")))
    local scenario = coroutine.create(function()
        scenario_file()(Driver)
        Driver.log("DONE")
        os.exit(0)
    end)
    local ok, err = coroutine.resume(scenario)
    if not ok then
        Driver.log("ERR", err, debug.traceback(scenario))
        os.exit(1)
    end
end)
