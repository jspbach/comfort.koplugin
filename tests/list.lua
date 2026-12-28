-- The list: colours, kinds, words, editing, KOReader's own list
-- settings: ["comfort"]={["first_run_done"]=true}
return function(D)
    local Ev = require("ui/event")
    local UI = require("ui/uimanager")
    local ui = D.ui
    local bm = ui.bookmark

    local ok = D.ok
    local btns = D.btns
    local press = D.press
    local named = D.named
    local labelled = D.labelled
    local L = function() return D.find("comfort_list") end
    local function shown()
        local t = {}
        for i, e in ipairs(L().items) do
            t[i] = e.a
        end
        return t
    end
    local function go(p)
        ui:handleEvent(Ev:new("GotoPage", p))
        D.w(0.5)
    end
    bm:onShowBookmark()
    D.w(0.5)
    D.shot("empty")
    press(named(L(), "Back to your page"))
    ok("closed", D.top() == ui)
    local cs = { "yellow", "orange", "purple", "cyan", "green", "gray" }
    for k = 1, 20 do
        go(40 + k * 9)
        D.hold(300, 720 + (k % 3) * 50, 900, 760 + (k % 4) * 50)
        local f = D.find("comfort_card")
        if f then
            UI:close(f)
        end
        if ui.highlight.selected_text then
            ui.highlight.selected_text.color = cs[k % 6 + 1]
            local i = ui.highlight:saveHighlight(true)
            if k % 4 == 0 then
                ui.annotation.annotations[i].note = "My thought number "
                    .. k
                    .. ", about the sea and what it does to a man."
            end
        end
        ui.highlight:clear()
    end
    for k = 1, 6 do
        go(45 + k * 25)
        bm:onToggleBookmark()
        D.w(0.2)
        local a = ui.annotation.annotations
        for _, x in ipairs(a) do
            if not x.drawer and not x.t then
                x.t = true
                x.comfort_color = k < 6 and ({ "orange", "cyan", "orange", "yellow", "purple" })[k] or nil
            end
        end
    end
    for _, x in ipairs(ui.annotation.annotations) do
        x.t = nil
    end
    D.log("items", #ui.annotation.annotations)
    go(41)
    bm:onShowBookmark()
    D.w(0.6)
    ok("list opens", L())
    D.shot("all")
    local n = #L().items
    ok("all shown", n == #ui.annotation.annotations, n)
    press(named(L(), "Orange"))
    D.shot("plot")
    local mix = {}
    for _, a in ipairs(shown()) do
        ok("orange only", (a.drawer and a.color or a.comfort_color) == "orange")
        mix[a.drawer and "h" or "b"] = true
    end
    ok("both kinds", mix.h and mix.b)
    local np = #L().items
    press(named(L(), "Cyan"))
    ok("two colours", #L().items > np)
    D.shot("two")
    press(named(L(), "Cyan"))
    ok("untoggle", #L().items == np)
    press(labelled(L(), "Bookmarks"))
    D.shot("plotmarks")
    ok("bookmarks+orange", #L().items == 2, #L().items)
    press(named(L(), "Orange"))
    ok("all bookmarks", #L().items == 6, #L().items)
    D.shot("marks")
    press(named(L(), "No colour"))
    ok("uncoloured", #L().items == 1, #L().items)
    press(named(L(), "No colour"))
    press(labelled(L(), "All"))
    ok("back to all", #L().items == n)
    L():onNextPage()
    D.w(0.5)
    D.shot("next")
    local f2, l2 = L().first, L().last
    L():onPrevPage()
    D.w(0.4)
    ok("prev gets to 1", L().first == 1, L().first)
    L():onNextPage()
    ok("same split", L().first == f2, L().first)
    while L().last < #L().items do
        local was = L().last
        L():onNextPage()
        ok("no skip", L().first == was + 1)
    end
    for _ = 1, 6 do
        L():onPrevPage()
    end
    ok("first", L().first == 1)
    D.w(0.4)
    -- search words
    press(named(L(), "Find words in this list"))
    D.w(0.5)
    local b = D.top()
    b:setInputText("thought number 8")
    D.tapbtn("Find")
    D.w(0.5)
    ok("text filter", #L().items == 1, #L().items)
    D.shot("text")
    press(labelled(L(), "×"))
    ok("text cleared", #L().items == n, #L().items)
    -- hold: recolour, note, delete
    press(named(L(), "Orange"))
    local a = shown()[1]
    local before = #L().items
    local rows = {}
    for _, x in ipairs(btns(L())) do
        if x.hold_callback then
            rows[#rows + 1] = x
        end
    end
    local r = rows[1].dimen
    D.g("hold", r.x + 300, r.y + 40)
    D.w(0.5)
    D.shot("edit")
    press(named(D.find("comfort_card"), "Green"))
    ok("recoloured", a.color == "green", a.color)
    ok("left the filter", #L().items == before - 1, #L().items)
    local bmk
    for _, x in ipairs(shown()) do
        if not x.drawer then
            bmk = x
        end
    end
    L():edit(bmk)
    D.w(0.5)
    press(named(D.find("comfort_card"), "Yellow"))
    ok("bookmark recoloured", bmk.comfort_color == "yellow")
    for _, y in ipairs(shown()) do
        if y.drawer then
            a = y
            break
        end
    end
    L():edit(a)
    D.w(0.5)
    press(named(D.find("comfort_card"), a.note and "Edit note" or "Add note"))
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
        ed.input:addChars("ZZ")
        for _, x in ipairs(btns(ed)) do
            D.tree(x, function(t)
                if t.text == "Save" then
                    ed.sv = x
                end
            end)
        end
        press(ed.sv)
        D.w(0.5)
        ok("note saved", a.note and a.note:find("ZZ"), a.note)
        ok("list on top", D.top() == L())
    end
    L():edit(a)
    D.w(0.4)
    press(named(D.find("comfort_card"), "Delete"))
    D.w(0.4)
    D.top().ok_callback()
    UI:close((D.top()))
    D.w(0.5)
    ok("deleted", #ui.annotation.annotations == n - 1)
    local x
    for _, y in ipairs(ui.annotation.annotations) do
        if not y.drawer then
            x = y
            break
        end
    end
    L():edit(x)
    D.w(0.4)
    press(named(D.find("comfort_card"), "Delete"))
    D.w(0.4)
    D.top().ok_callback()
    UI:close((D.top()))
    D.w(0.5)
    ok("bookmark deleted", #ui.annotation.annotations == n - 2)
    -- go, return button, filter kept
    local t = shown()[2]
    local tp = bm:getBookmarkPageNumber(t)
    rows = {}
    for _, x in ipairs(btns(L())) do
        if x.hold_callback then
            rows[#rows + 1] = x
        end
    end
    press(rows[2])
    D.w(0.6)
    ok("jumped", D.page() == tp, D.page())
    ok("pill", ui.comfort_pill)
    D.shot("jumped")
    bm:onShowBookmark()
    D.w(0.5)
    ok("filter kept", L() and L().f.colors.orange)
    D.shot("again")
    press(named(L(), "Back to your page"))
    bm:onShowBookmark()
    D.w(0.4)
    ok("X resets", not next(L().f.colors))
    -- KOReader's list
    press(named(L(), "KOReader's own list"))
    D.w(0.5)
    ok("stock", D.top() ~= ui and not L())
    D.shot("stock")
    if not bm.bookmark_menu then
        while D.top() ~= ui do
            UI:close((D.top()))
        end
        D.w(0.3)
        bm:onShowBookmark()
        D.w(0.4)
        ok("mine after stock", L())
        D.done()
        return
    end
    local m = bm.bookmark_menu[1]
    m:onClose()
    bm.match_table = { bookmark = true }
    bm:onShowBookmark()
    D.w(0.4)
    ok(
        "stock filter works",
        bm.bookmark_menu and #bm.bookmark_menu[1].item_table == 5,
        bm.bookmark_menu and #bm.bookmark_menu[1].item_table
    )
    bm.bookmark_menu[1]:onClose()
    bm:onShowBookmark()
    D.w(0.4)
    ok("stock reset stays stock", bm.bookmark_menu and not L())
    bm.bookmark_menu[1]:onClose()
    D.w(0.4)
    bm:onShowBookmark()
    D.w(0.4)
    ok("then mine again", L())
    press(named(L(), "Back to your page"))
    ok("clean", D.top() == ui)
    local leak
    for _, y in ipairs(ui.annotation.annotations) do
        if y.comfort_words then
            leak = true
        end
    end
    ok("nothing extra saved", not leak)
    D.done()
end
