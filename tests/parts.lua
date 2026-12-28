-- Footnotes, return button, highlights, notes, search, bookmarks
return function(D)
    local Ev = require("ui/event")
    local UI = require("ui/uimanager")
    local ui = D.ui
    local d = ui.document
    local function go(p)
        ui:handleEvent(Ev:new("GotoPage", p))
        D.w(0.6)
    end

    local ok = D.ok
    local function btns(w)
        local t = {}
        D.tree(w, function(b)
            if b.onTapIt and b.dimen then
                t[#t + 1] = b
            end
        end)
        return t
    end
    local function press(b)
        if not b then
            D.log("** missing button")
            return
        end
        D.tap(b.dimen.x + b.dimen.w / 2, b.dimen.y + b.dimen.h / 2)
    end
    local function float() return D.find("comfort_card") end
    local function named(w, hint)
        if not w then
            return
        end
        for _, b in ipairs(btns(w)) do
            if b.hint == hint then
                return b
            end
        end
    end
    if s == "pdf" then
        D.log("pages", d:getPageCount(), "paging", ui.paging ~= nil)
        ui.link:addCurrentLocationToStack()
        go(3)
        ok("pdf pin", ui.comfort_pill, "none")
        D.shot("pdf")
        if ui.comfort_pill then
            D.tap(ui.comfort_pill.x + 40, ui.comfort_pill.y + 20)
            ok("pdf back", D.page and ui:getCurrentPage() == 1, ui:getCurrentPage())
        end
        D.tap(1240, 30)
        D.w(0.5)
        ok("pdf mark", ui.view.dogear_visible)
        D.shot("pdfmark")
        D.tap(1240, 30)
        D.hold(200, 400, 800, 400)
        ok("pdf bar", float())
        D.shot("pdfsel")
        if float() then
            press(btns(float())[2])
            ok(
                "pdf hl",
                #ui.annotation.annotations == 1 and ui.annotation.annotations[1].color == "orange",
                #ui.annotation.annotations
            )
        end
        ui.search:onShowFulltextSearchInput("the")
        D.w(0.6)
        D.find("comfort_search"):go()
        D.w(5)
        D.shot("pdfres")
        local r = D.find("comfort_results")
        ok("pdf results", r)
        if r then
            r:pick(1)
            D.w(1)
            D.shot("pdfgoto")
        end
        D.done()
        return
    end
    -- footnote: real taps
    ui:handleEvent(Ev:new("GotoXPointer", "#_doc_fragment_82_ noteref-17"))
    D.w(0.8)
    ui.link.comfort_pin = nil
    ui.link.location_stack = {}
    local home = D.page()
    D.taplink("note%-17$")
    local w = D.top()
    D.tap(600, 300)
    ok("tap outside closes", D.top() == ui)
    D.taplink("note%-17$")
    w = D.top()
    local b = btns(w)
    press(b[2])
    ok("X closes", D.top() == ui)
    D.taplink("note%-17$")
    w = D.top()
    press(btns(w)[1])
    ok("go to note", D.page() ~= home, D.page())
    ok("sheet closed", D.top() == ui)
    ok("pill", ui.comfort_pill)
    D.tap(1200, 800)
    ok("page turn keeps pill", ui.comfort_pill)
    ui:handleEvent(Ev:new("SetFontSize", 24))
    D.w(14)
    ui = D.sync()
    d = ui.document
    ok("pill after font", ui.comfort_pill)
    D.shot("font24")
    local r = ui.comfort_pill
    D.tap(r.x + 40, r.y + r.h / 2)
    D.w(1)
    local truth = d:getPageFromXPointer("#_doc_fragment_82_ noteref-17")
    ok("back to exact spot after font change", D.page() == truth, D.page() .. " vs " .. tostring(truth))
    ok("pill gone", not ui.comfort_pill)
    ui:handleEvent(Ev:new("SetFontSize", 18))
    D.w(14)
    ui = D.sync()
    d = ui.document
    go(200)
    ui.link:addCurrentLocationToStack()
    go(300)
    r = ui.comfort_pill
    D.tap(r.x + r.w - 20, r.y + r.h / 2)
    ok("X dismisses, stays", D.page() == 300 and not ui.link.comfort_pin)
    D.w(0.4)
    -- highlight: real taps
    go(60)
    D.hold(300, 720, 900, 760)
    w = float()
    ok("bar", w)
    press(btns(w)[4])
    local a = ui.annotation.annotations
    ok("cyan saved", #a == 1 and a[1].color == "cyan", #a)
    ok("bar closed", not float())
    ok("selection cleared", not ui.highlight.selected_text)
    D.tap(600, 740)
    w = float()
    ok("tap hl bar", w)
    press(named(w, "Add note"))
    D.w(1)
    local ed
    for i = #UI._window_stack, 1, -1 do
        local x = UI._window_stack[i].widget
        if x.on_save then
            ed = x
        end
    end
    ok("editor", ed)
    if ed then
        ed.input:addChars("typed")
        press(btns(ed)[2])
        D.w(0.6)
        ok("note saved", a[1].note == "typed", a[1].note)
        ok("clean stack", D.top() == ui)
    end
    while D.top() ~= ui do
        UI:close((D.top()))
        D.w(0.2)
    end
    if ed == nil then
        ui.highlight:clear()
    end
    D.hold(300, 1010, 900, 1050)
    w = float()
    press(named(w, "Add note"))
    D.w(1)
    ok("new hl", #a == 2)
    ed = nil
    for i = #UI._window_stack, 1, -1 do
        local x = UI._window_stack[i].widget
        if x.on_save then
            ed = x
        end
    end
    if ed then
        press(btns(ed)[1])
        D.w(0.6)
        ok("cancel removes", #a == 1, #a)
    else
        while D.top() ~= ui do
            UI:close((D.top()))
            D.w(0.2)
        end
        if #a > 1 then
            ui.bookmark:removeItemByIndex(#a)
        end
    end
    D.hold(300, 1010, 900, 1050)
    w = float()
    press(named(w, "More"))
    D.w(0.4)
    D.shot("more")
    D.tap(600, 100)
    D.tap(600, 100)
    ok("dismiss clears", D.top() == ui and not ui.highlight.selected_text)
    D.tap(600, 740)
    w = float()
    press(named(w, "Delete highlight"))
    D.w(0.4)
    D.shot("del")
    local c = D.top()
    if c.ok_callback then
        c.ok_callback()
        UI:close(c)
    end
    D.w(0.4)
    ok("deleted", #a == 0, #a)
    -- search from selection
    D.hold(300, 720, 300, 720)
    D.w(0.5)
    D.log("one word hold ->", (select(2, D.top())))
    while D.top() ~= ui do
        UI:close((D.top()))
    end
    ui.highlight:clear()
    D.hold(300, 720, 500, 720)
    w = float()
    if w then
        press(named(w, "Search in book"))
        D.w(3)
        ok("sel search", D.find("comfort_results") or D.top() ~= ui)
        D.shot("selsearch")
    end
    while D.top() ~= ui do
        UI:close((D.top()))
    end
    ui.highlight:clear()
    -- search box: real key presses
    ui.search:onShowFulltextSearchInput()
    D.w(0.7)
    local bx = D.find("comfort_search")
    bx.input:addChars("whale")
    local bt = btns(bx)
    D.log("box buttons", #bt)
    bx.input:addChars("\n")
    D.w(4)
    w = D.find("comfort_results")
    ok("enter searches", w)
    if w then
        D.log("whale whole", #w.items)
        w:onClose()
    end
    ui.search:onShowFulltextSearchInput("xqzz")
    D.w(0.6)
    D.find("comfort_search"):go()
    D.w(3)
    D.shot("none")
    while D.top() ~= ui do
        UI:close((D.top()))
    end
    -- bookmarks
    go(61)
    D.tap(1240, 30)
    D.w(0.4)
    ok("mark on", ui.view.dogear_visible)
    D.tap(1240, 30)
    D.w(0.4)
    ok("mark off", not ui.view.dogear_visible and #a == 0, #a)
    -- all off = stock
    local t = G_reader_settings:readSetting("comfort")
    for _, k in ipairs({ "footnote", "pin", "highlight", "notes", "search", "bookmark", "list" }) do
        t[k] = false
    end
    go(60)
    D.hold(300, 720, 900, 760)
    ok("stock menu when off", not float() and D.top() ~= ui)
    D.shot("off")
    -- broken module falls back
    D.done()
end
