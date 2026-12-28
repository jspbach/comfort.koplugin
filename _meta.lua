-- What KOReader shows about this plugin in its list of plugins. KOReader reads it without starting the plugin.
local _ = require("gettext")
return {
    fullname = _("Comfort"),
    description = _(
        [[Quieter, Kindle-like screens inside a book: contents, highlights, search, dictionary, footnotes.]]
    ),
}
