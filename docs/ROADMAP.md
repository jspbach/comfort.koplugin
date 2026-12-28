# Roadmap

Known issues and planned work. Contributions are welcome: see [CONTRIBUTING.md](../CONTRIBUTING.md). If you'd like to work on something here, please open an
issue so that nobody does it twice.

## Known issues

### Importing an export replaces newer settings

- **What happens:** settings, colour names and the type settings of books return to what the export contains, even if they were changed after it was made.
  Highlights, notes and bookmarks are not affected. The text on the import screen doesn't make this clear.
- **Where:** `settings()`, `again()` and `closedBook()` in `comfort_import.lua`.
- **Possible solutions:** fill in only what is missing, or ask when the two differ.
- **Test:** in `tests/comeback.lua`, change a colour name after exporting, import, and check that the newer name is not lost silently.

### An interrupted export is offered as a complete one

- **What happens:** if writing fails partway, for example because storage is full, the unfinished folder remains and appears in *Bring back an export*. Uninstalling
  stops when its export fails, so no data is lost.
- **Where:** `Export.run` in `comfort_export.lua` writes `settings.txt` first, and `Import.found` accepts any folder that contains it. Copying to `originals/` isn't
  checked.
- **Possible solution:** write `settings.txt` last, and remove the folder on failure. The export format stays the same.
- **Test:** in `tests/uninstall.lua`, make `util.writeToFile` fail for a file in `books/`, and check that no new export is listed.

### Mixed languages when KOReader isn't in English

- **What happens:** Comfort is written in English but looks up translations in KOReader, which has only some of its words. The result is a mixture.
- **Possible solutions:** use English consistently, or add translations of Comfort's own.
- **Also open:** Comfort hasn't been tested with KOReader's interface in a right-to-left language.

### The uninstall screen may open slowly with a large library

- **What happens:** it looks for coloured bookmarks in every book before it opens. This takes about 50 ms for 1,000 books on a desktop computer and hasn't been measured on
  an e-reader.
- **Where:** `anyMarks` in `comfort_uninstall.lua`.
- **Possible solution:** show a message while it searches.

## Planned

- **Split `comfort_type.lua`.** At about 1,500 lines it is hard to find one's way in. It could be divided into the window, Type, Looks, and fonts and lessons, without any
  visible change. New files need to be added to the list in `tools/build.sh`.

## Help wanted

- **Testing on e-readers.** Most testing is done on KOReader's desktop build. Reports from Kindle, Kobo, PocketBook and Android devices are welcome, in particular about speed.
- **Checking the font histories.** Makers and licences on the font cards come from Google Fonts' records. Dates and stories haven't been verified against sources. Corrections with a
  source are very welcome; see [lessons/README.md](../lessons/README.md#who-wrote-it).
- **Reading in other scripts.** The advice for Arabic, Indian, Southeast Asian and East Asian scripts would benefit from people who read them every day.
