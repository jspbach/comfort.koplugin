-- The export's text format: what is written comes back, whatever is in it.
return function(is)
    local Plain = require("src/utils/comfort_plain")
    local function trip(value)
        local text = Plain.write({ { "highlight 1", "# a remark", { "text", value }, { "colour", "Plot" } } })
        return Plain.read(text)[1].facts
    end
    for name, value in pairs({
        ["one line"] = "Call me Ishmael.",
        ["several paragraphs"] = "One.\n\nTwo.\n\n\nThree.",
        ["what looks like syntax"] = "a: b\n[section]\n# no remark\nx = 1",
        ["spaces at the start of a line"] = "one\n    four spaces",
        ["other scripts"] = "人人生而自由\nĐược tự do",
        ["what looks like a setting"] = "= 5 apples",
        ["quotes and slashes"] = [["C:\new" 'x']],
    }) do
        is(name, trip(value).text, value)
        is(name .. ": the next fact", trip(value).colour, "Plot")
    end
    is("an empty fact isn't written", trip("").text, nil)
    is("Windows line ends", Plain.read("[a]\r\ntext: one\r\n    two\r\n")[1].facts.text, "one\ntwo")
    is("a byte order mark", Plain.read("\239\187\191[a]\ntext: x")[1].name, "a")
    is("an editor trimmed the empty line", Plain.read("[a]\ntext: one\n\n    two")[1].facts.text, "one\n\ntwo")

    local settings = Plain.read(Plain.write({
        { "s", { "size", 24, json = true }, { "on", false, json = true }, { "margins", { 36, 40 }, json = true } },
    }))[1].settings
    is("a number", settings.size, 24)
    is("false isn't nothing", settings.on, false)
    is("a list", settings.margins[2], 40)
    is("a broken setting is skipped", Plain.read("[s]\nsize = {oops\nother = 1")[1].settings.other, 1)
    is("text before any section", #Plain.read("hello: world\n"), 0)
end
