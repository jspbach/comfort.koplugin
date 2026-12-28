-- Dictionary entries: readable colours, safe text, short names, and no stylesheet that leaks.
return function(is)
    local Typeset = require("src/modules/dictionary/comfort_typeset")
    is("pale grey becomes dark", Typeset.readable("#CCC"), "#444444")
    is("black stays black", Typeset.readable("#000000"), "#000000")
    is("a dark colour keeps itself", Typeset.readable("#800000"), "#800000")
    is("a name is left alone", Typeset.readable("red"), "red")
    is("escaping", Typeset.escape("a < b & c"), "a &lt; b &amp; c")
    is("languages", Typeset.shortName("fr-en"), "FR → EN")
    is("one language", Typeset.shortName("en-en"), "EN")
    is(
        "a long Vietnamese name",
        Typeset.shortName("Từ điển Trung-Việt β (trung) v1.0 (zh-vi)"),
        "Trung-Việt β"
    )
    is("a name that is all decoration", Typeset.shortName("(x)"), "(x)")
    is(
        "a stylesheet stays in its dictionary",
        Typeset.scope("body, b { color: #000 }", "d1"),
        ".d1,.d1 b{ color: #000000 }"
    )
    is("no definition at all", type(Typeset.entry({})), "string")
end
