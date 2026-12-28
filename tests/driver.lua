-- Test driver: loaded by KOReader as a user patch. Waits for the book, runs one scenario, quits.
-- A scenario is `return function(D) … end`; D has taps, holds, screenshots and a log. See docs/DEVELOPMENT.md.
-- REMOVE="module:method,…" deletes KOReader functions before plugins load, to act like a changed KOReader.
for module, method in (os.getenv("REMOVE") or ""):gmatch("([^:,]+):([^,]+)") do
    require(module)[method] = nil
end
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local Screen = require("device").screen
local time = require("ui/time")
local ReaderUI = require("apps/reader/readerui")
local ReaderRolling = require("apps/reader/modules/readerrolling")
local OUT = os.getenv("OUTD")
local D = {}
function D.other() return OUT .. "/../other.epub" end -- a second book, for tests about more than one
-- checks: D.ok(name, condition, shown on failure); D.done() prints the score
local pass, fail = 0, 0
function D.ok(n, c, x)
    if c then
        pass = pass + 1
    else
        fail = fail + 1
        D.log("** FAIL", n, tostring(x))
    end
end
function D.done() D.log("PASS", pass, "FAIL", fail) end
-- buttons made by Comfort: all of them, by hint, by visible text; and a tap on one
function D.btns(w)
    local t = {}
    D.tree(w, function(b)
        if b.onTapIt and b.dimen and b.dimen.w > 0 then
            t[#t + 1] = b
        end
    end)
    return t
end
function D.named(w, h)
    for _, b in ipairs(D.btns(w)) do
        if b.hint == h then
            return b
        end
    end
end
function D.labelled(w, t)
    for _, b in ipairs(D.btns(w)) do
        local hit
        D.tree(b, function(x)
            if x.text and tostring(x.text):find(t, 1, true) then
                hit = true
            end
        end)
        if hit then
            return b
        end
    end
end
function D.press(b)
    if not b then
        return D.ok("button missing", false)
    end
    D.tap(b.dimen.x + b.dimen.w / 2, b.dimen.y + b.dimen.h / 2)
end
function D.closeAll()
    while D.top() ~= D.ui do
        UIManager:close((D.top()))
    end
end
function D.log(...)
    local f = io.open(OUT .. "/log.txt", "a")
    local t = { ... }
    for i = 1, #t do
        t[i] = tostring(t[i])
    end
    f:write(table.concat(t, " ") .. "\n")
    f:close()
end
function D.w(s)
    local co = coroutine.running()
    UIManager:scheduleIn(s or 0.7, function()
        local ok, e = coroutine.resume(co)
        if not ok then
            D.log("ERR", e, debug.traceback(co))
            os.exit(1)
        end
    end)
    coroutine.yield()
end
function D.shot(n)
    UIManager:forceRePaint()
    Screen.bb:writePNG(OUT .. "/" .. n .. ".png")
    D.log("shot", n)
end
function D.g(ges, x, y, extra)
    local e = { ges = ges, pos = Geom:new({ x = x, y = y, w = 0, h = 0 }), time = time.realtime() }
    for k, v in pairs(extra or {}) do
        e[k] = v
    end
    UIManager:sendEvent(Event:new("Gesture", e))
end
function D.tap(x, y)
    D.g("tap", x, y)
    D.w(0.8)
end
function D.page() return D.ui.document:getCurrentPage() end
function D.goxp(id)
    local d = D.ui.document
    D.ui:handleEvent(Event:new("GotoXPointer", "#_doc_fragment_" .. id))
    D.w(0.8)
end
function D.links()
    local t = D.ui.document:getPageLinks(true) or {}
    return t
end
function D.taplink(pat)
    for _, l in ipairs(D.links()) do
        local s = l.section or l.uri or ""
        if s:find(pat) then
            local x = (l.start_x + (l.end_x or l.start_x)) / 2
            local y = (l.start_y + (l.end_y or l.start_y)) / 2
            D.log("tap link", s, x, y, "page", D.page())
            D.tap(x, y)
            return true
        end
    end
    D.log("NO LINK", pat)
    for _, l in ipairs(D.links()) do
        D.log("  has", l.section or l.uri)
    end
end
function D.top()
    local s = UIManager._window_stack
    local n = #s
    while n > 1 and s[n].widget.toast do
        n = n - 1
    end
    local w = s[n].widget
    return w, (w.name or w.id or (w.title and "titled:" .. tostring(w.title)) or tostring(w))
end
function D.hold(x1, y1, x2, y2)
    D.g("hold", x1, y1)
    D.w(0.3)
    D.g(
        "hold_pan",
        x2,
        y2,
        { relative = Geom:new({ x = x2 - x1, y = y2 - y1, w = 0, h = 0 }), distance = 100, direction = "east" }
    )
    D.w(0.3)
    D.g("hold_release", x2, y2)
    D.w(1.2)
end
function D.tree(w, cb, seen)
    seen = seen or {}
    if type(w) ~= "table" or seen[w] then
        return
    end
    seen[w] = true
    cb(w)
    for i = 1, #w do
        D.tree(w[i], cb, seen)
    end
end
function D.tapbtn(txt)
    local w = D.top()
    local hit
    D.tree(w, function(b)
        if b.text == txt and b.callback and b.dimen then
            hit = b
        end
    end)
    if hit then
        local d = hit.dimen
        D.log("btn", txt, d.x, d.y)
        D.tap(d.x + d.w / 2, d.y + d.h / 2)
        return true
    else
        D.log("NO BTN", txt)
    end
end
function D.sync()
    D.ui = ReaderUI.instance
    return D.ui
end
function D.find(n)
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w.name == n then
            return w
        end
    end
end
local started
local orig = ReaderUI.showReader
UIManager:scheduleIn(tonumber(os.getenv("LATE") or 3.5), function()
    D.ui = ReaderUI.instance
    if not D.ui then
        D.log("no reader")
        os.exit(1)
    end
    local f = assert(loadfile(os.getenv("SCNF")))
    local co = coroutine.create(function()
        f()(D)
        D.log("DONE")
        os.exit(0)
    end)
    local ok, e = coroutine.resume(co)
    if not ok then
        D.log("ERR", e, debug.traceback(co))
        os.exit(1)
    end
end)
