# Roadmap

What comes next, in this order. There are no dates. Everything here keeps the [charter](../README.md#the-charter).

Want to work on something? [Open an issue](https://github.com/jspbach/comfort.koplugin/issues) first, so that nobody does it twice. An item gets its full plan there, when its turn comes.

## Before v1.0.0

1. **Quicker checks.** One command, `./dev check`, runs what a change needs, on Linux and Mac. On GitHub the quick tests run first, and one failure doesn't hide the others.
2. **No gesture can close KOReader.** An error in a tap on a button is caught. In a long press, a swipe, a drag or a touch zone it isn't. Tests that fail come first, then one wrapper for all of them in `comfort_kit.lua`.
3. **No export overwrites another.** Books named "X", "X" and "X (2)" end up sharing a file. See `fileName` in `comfort_export.lua`.
4. **Import says what it replaces.** Settings and colour names changed since the export are lost, and the screen doesn't say so.
5. **Start-up time, measured** on an e-reader. If comments slow it down, the build leaves them out.
6. **Shorter file names.** One folder, `src/comfort/`, replaces the `comfort_` on every file. Our name has to stay in the path, because KOReader's plugins share one Lua program and equal paths clash. Names stored in books and settings never change.

## After v1.0.0

### Highlights

- **Edit in the list.** A row opens in place, with the whole passage, its note, and every colour by name. One tap changes the colour, and the list stays where it is.
- **Remember the first colour.** "Plot that became Motif" is worth knowing. The first colour is kept once, in one extra field. Ships with editing in the list, or before it.
- **Starter sets.** A few optional sets of colour names, so that nobody has to invent nine. Names a reader has given are never replaced without asking.
- **Meaning without colour.** On a black-and-white screen, names and small symbols do the work of colours. Only the display changes.
- **Second look.** Sort a book's highlights into colours in a computer's browser, over a USB cable. Nothing goes online, no port is opened, and the file that comes back can only change colours.

### Reading

- **Selection handles.** Drag either end of a selection that is a word off. Needs item 2, and an early test on a real E Ink screen. The idea comes from [Page Scrubber](https://github.com/lautaroelkin/page_scrubber.koplugin), which credits FingerTips.
- **Scrubber grids.** 2×2, with pages large enough to recognise, beside today's 3×2. 3×3 only on large screens, such as a Scribe.
- **Steadier scrolling.** One swipe moves a list by one predictable step, however fast it is.
- **A clearer font screen** in the Typographer edition. Pictures first, then code.

### Underneath

- **Typographer as a module.** One entry point, so that the core runs with its folder removed. It stays in this repository.
- **Translations.** A catalogue for the interface, and a folder of lessons for each language. A language is offered only when no screen mixes it with English.
- **One way to override KOReader.** Ten functions are still replaced by hand. Two have no protection: `addCurrentLocationToStack` and `popFromLocationStack` in `comfort_pin.lua`.
- **Shorter functions.** Those over 60 lines are divided into named steps, and `tools/style.py` reports new ones.
- **Easier bug reports.** An issue form asks for the device, both versions and the log.

## Known issues

Good places to start. Files are in `src/`.

| What happens | Where |
|---|---|
| An interrupted export is offered as a complete one | `Export.run` in `comfort_export.lua`: write `settings.txt` last |
| The uninstall screen may open slowly with many books | `anyMarks` in `comfort_uninstall.lua` |
| In the scrubber's grid, the first tap on the arrow goes one page, not a whole grid | `Scrub:buildButtons` in `comfort_scrub.lua`: `per_grid` isn't set yet |
| Hyphenation limits can't be stepped back to "Auto" | `comfort_controls.lua`: `i == 1 and false or nil` is always `nil` |
| After importing into a PDF, the edge of a highlight may not move | `addMissing` in `comfort_import.lua`: the export has no boxes |
| A reader's own font card is added instead of replacing ours, and a group without a sample line causes an error | `comfort_lessons.lua`, `Pages.which` in `comfort_type.lua` |
| A repeated search may open its list at the old place | `comfort_first` in `comfort_search.lua` |
| Search stops at 5,000 matches, or 20,000 for whole words, without saying so | `comfort_search.lua` |
| Chapters and bookmarks in Chinese and Japanese show no opening words | `Outline:opening` in `comfort_outline.lua`, `comfort_list.lua` |
| Some pale dictionary colours stay pale, and `rgb()` colours all become one grey | `readable` in `comfort_typeset.lua` |
| Dictionary names that begin with a curly quote, or end in "Ó" or "À", lose part of a letter | `shortName` in `comfort_typeset.lua` |

**To check on E Ink:** do menus leave faint traces when they close? Look at the refresh modes passed to `UIManager:setDirty` and `UIManager:show`.

## Not planned

- **More editions.** Two are enough. Anything else is a part with a switch, or adapts by itself.
- **A list of highlights from all books.** [Annotations Viewer](https://github.com/xblain/annotationsviewer.koplugin) does that.
- **Second look over Wi-Fi,** reminders, or several colours on one highlight.

## Help wanted, any time

- **Try it on your e-reader** and tell us what is slow.
- **Check a font's history** against a source. See [who wrote them](../lessons/README.md#who-wrote-it).
- **Advice for other scripts** from people who read Arabic, Indian, Southeast Asian or East Asian scripts every day.
