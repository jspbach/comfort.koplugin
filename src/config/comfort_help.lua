-- What a long press says: the name of a button, and what it does. Every button in Comfort has its line here,
-- under its name; a button whose use depends on the screen brings its own text instead (`help`).
--
-- Both sides are translated: the key has to be the very text that the button passes to Kit as its name (`hint`).
-- Kit.explain looks them up here.
local _ = require("gettext")

---@type table<string, string>
return {
    -- reading bar
    [_("Library")] = _("Closes this book and shows your books."),
    [_("Contents")] = _("The parts and chapters of this book, and how far you are."),
    [_("Highlights and bookmarks")] = _("Everything you marked in this book. Pick colours to see only those."),
    [_("Search the book")] = _("Finds words in this book. Also looks up a word in the dictionary or Wikipedia."),
    [_("Text and page")] = _("How the text looks: font, size, spacing and margins."),
    [_("Light")] = _("Brightness and warmth of the screen."),
    [_("KOReader's menu")] = _("Everything else: settings, tools and plugins, and Comfort's own options."),
    [_("Back to your page")] = _("Closes this. Your place in the book hasn't changed."),
    [_("Chapter bar")] = _(
        "The book, cut into chapters. Black is what you've read; the small colours are your marks. Tap or drag to look at a page without losing your place."
    ),

    -- scrubber
    [_("One large page")] = _("Shows one page at a time, with its neighbours."),
    [_("Several pages")] = _("Shows several small pages at once. Tap one to go there."),
    [_("Previous chapter")] = _("Looks at the start of the chapter before."),
    [_("Next chapter")] = _("Looks at the start of the next chapter."),
    [_("Look around the book")] = _("See other pages without losing your place."),
    [_("Stay")] = _("Closes this and leaves you on the page you were reading."),
    [_("Go")] = _("Opens this page. A small button brings you back."),

    -- contents
    [_("Find a chapter")] = _("Finds chapters by their title, or by their first words if they only have a number."),
    [_("KOReader's own contents")] = _("KOReader's list of chapters, with its own options."),
    [_("Close all")] = _("Closes every part, so that you see the outline of the book."),
    [_("Open all")] = _("Opens every part, so that you see all chapters."),
    [_("Show all")] = _("Ends the search and shows all chapters again."),
    [_("Arrow")] = _("Opens or closes what is inside. Tap the title to go there."),
    [_("Your page")] = _("Shows the chapter you're reading."),

    -- list
    [_("Find words in this list")] = _("Searches your highlights, notes and chapter names."),
    [_("KOReader's own list")] = _("KOReader's list, for sorting, exporting or selecting several."),
    [_("No colour")] = _("Bookmarks that have no colour yet."),
    [_("Clear the words")] = _("Shows everything again, whatever its words."),

    -- highlights, notes and bookmarks
    [_("Add note")] = _("Write a note on this passage."),
    [_("Edit note")] = _("Change what you wrote."),
    [_("Dictionary")] = _("Looks these words up in your dictionaries."),
    [_("Delete note only")] = _("Removes the note and keeps the highlight."),
    [_("Search in book")] = _("Finds these words everywhere in the book."),
    [_("Delete highlight")] = _("Removes this highlight and its note. Asks first."),
    [_("Delete")] = _("Removes this from the book. Asks first."),
    [_("Remove bookmark")] = _("Takes the bookmark off this page."),
    [_("Bookmark")] = _("Tap to change its colour or remove it."),
    [_("Your note")] = _("Tap to change it."),
    [_("Cancel")] = _("Closes without saving. Asks first if you wrote something."),
    [_("Save")] = _("Keeps your note with the highlight."),

    -- search
    [_("New search")] = _("Opens the search box again."),
    [_("Previous match")] = _("Goes to the match before this one."),
    [_("Next match")] = _("Goes to the next match."),
    [_("All matches")] = _("Goes back to the list of matches."),
    [_("Match")] = _("Tap to go there. A small button brings you back."),
    [_("Clear")] = _("Empties the box."),
    [_("Search")] = _("Starts looking."),
    [_("Recent search")] = _("Searches for this again."),
    [_("Book")] = _("Searches the text of this book."),
    [_("Wikipedia")] = _("Looks the words up in Wikipedia. Needs Wi-Fi."),
    [_("Whole word")] = _("On: “all” finds only “all”. Off: it finds “small” too."),
    [_("Match case")] = _("On: “Rose” finds only “Rose”, not “rose”."),

    -- looks and type
    [_("Looks")] = _("Sets of type settings under one name. See which one this book wears, or put on another."),
    [_("Type")] = _("Font, size, spacing and the rest. Tap an i for a short lesson."),
    [_("KOReader's text settings")] = _("KOReader's own panel, with every setting."),
    [_("Wait before changing")] = _(
        "On: your changes collect here until you tap Apply, so a long book is laid out only once. Off: each change shows at once."
    ),
    [_("Apply")] = _("Makes all waiting changes together."),
    [_("Drop")] = _("Forgets the changes that wait. The book stays as it is."),
    [_("Update look")] = _("Saves this book's settings in the look, for next time."),
    [_("Save this book as a look")] = _(
        "Keeps all type settings of this book under a name. It's a KOReader profile too."
    ),
    [_("Put on")] = _("Gives this book the settings of this look. You can undo it."),
    [_("Update from this book")] = _("Makes this look the same as this book."),
    [_("Delete look")] = _("Removes this look and its KOReader profile. Asks first."),
    [_("Back to the usual ones")] = _("Shows the settings Comfort starts with."),
    [_("About typefaces")] = _("What a typeface does, and what a font can do by itself."),
    [_("Words for what you feel")] = _("Small, grey, airy, sturdy: what the feeling is called, and what to change."),
    [_("Not this font?")] = _("Choose the card that fits, if this one is about another font."),
    [_("None of these")] = _("Shows only what your device measures."),
    [_("Font settings")] = _("KOReader's menu, for fallback fonts and font families."),
    [_("Put back or keep")] = _("“Put back”: as it was before Comfort changed it. “Keep”: as it is now."),
    [_("Uninstall")] = _("Does what you chose, deletes Comfort, and reports."),
    [_("Clean up")] = _("Does what you chose, and removes what is left of the Typographer edition."),
    [_("Later")] = _("Changes nothing. You'll find this again under Comfort in KOReader's menu."),
    [_("Undo")] = _("Gives this book back what it had."),
    [_("Keep it")] = _("Closes this. The look stays on."),
    [_("Back")] = _("Goes back one page."),

    -- dictionary and footnotes
    [_("Look up another word")] = _("Type a word to look up."),
    [_("All")] = _("Every dictionary that knows this word, one under the other."),
    [_("More dictionaries")] = _("Other dictionaries that know this word."),
    [_("Translate")] = _("Translates the words with Google. Needs Wi-Fi."),
    [_("Highlight")] = _("Highlights the word in the colour you used last."),
    [_("KOReader's window")] = _("Shows the same results in KOReader's own window."),
    [_("Go to note")] = _("Opens the page the note is on. A small button brings you back."),
    [_("Return button")] = _("Goes back to the page you jumped from. The × at its end lets you stay here."),

    -- highlight colours
    [_("Move up")] = _("Moves this colour one place forward on the bars."),
    [_("On bar")] = _("This colour is offered when you highlight. Tap to hide it."),
    [_("Hidden")] = _("This colour isn't offered when you highlight. Tap to show it."),
    [_("Rename")] = _("Gives it a name of your own."),
    [_("Colour code")] = _("Type an exact colour, such as #FF70B8."),
    [_("Reset")] = _("Gives this colour KOReader's own name and code."),
    [_("Reset all")] = _("Gives every colour KOReader's own name and code. Asks first."),
    [_("Change this colour")] = _("Tap to rename it or pick another shade."),

    -- everywhere
    [_("More")] = _("Other things you can do here."),
    [_("Close")] = _("Closes this."),
    [_("Done")] = _("Closes this. Changes are already saved."),
    [_("Earlier")] = _("Shows the screen before."),
    [_("Next")] = _("Shows the next screen."),
}
