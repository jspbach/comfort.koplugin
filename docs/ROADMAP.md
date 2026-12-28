# Roadmap

What we know is wrong or missing, and put off on purpose. From the board's review of 28 December 2026.

**How to use it.** Bách picks an item, or asks what is next: suggest the first open one. Take it through the
[usual steps](../.claude/skills/comfort-dev/SKILL.md); the first test is named here, and has to be red before anything else. When it's done, delete the
item: git and the change file remember. Found something new that isn't today's work? Add it, with proof. Nothing here is a promise to readers,
and the [charter](../README.md#the-charter) still comes first.

## 1. Bugs

### An import overwrites newer settings · M

- **Seen:** rename a colour, export, rename it again, bring the export back: the first name returns. Same for `mark_style`. The screen says
  "Nothing you have now is deleted", which is true only of highlights, notes, bookmarks and looks.
- **Where:** `settings()` in `comfort_import.lua` sets every key. `again()` does the same with the settings for new books, and `closedBook()` with the
  type of books that Comfort hasn't touched since.
- **Cure:** decide first (Bách): fill in only what is missing, or ask "yours or the export's?" when they differ. Then the sentence on the screen and
  in `wiki/Your-data.md` has to be true.
- **First test:** in `tests/comeback.lua`: change a colour name after the export, import, expect the newer one, or the question.

### A failed export looks like a finished one · S

- **Seen:** let writing fail at the first book. The folder stays, and *Bring back an export* offers it as the newest, with no books in it. Uninstall does
  stop when the copy fails, so no book is harmed.
- **Where:** `Export.run` in `comfort_export.lua` writes `settings.txt` first; `Import.found` takes any folder that has one. The copy into `originals/`
  isn't checked either.
- **Cure:** write `settings.txt` last, and delete the folder when anything fails. Old exports stay readable: the format doesn't change.
- **First test:** in `tests/uninstall.lua`: make `util.writeToFile` fail for `/books/`, expect no new entry in `Import.found()`.

## 2. Rough edges

### The uninstall screen searches every book before it opens · S

- **Seen:** by reading. 50 ms with 1,000 made-up books on a desktop; never timed on a Kindle, where it may look stuck.
- **Where:** `anyMarks` in `comfort_uninstall.lua`, called from `Uninstall.show`.
- **Cure:** time it on the Kindle first. If it's slow, say "Looking through your books…" before searching.

### Half translated in other languages · L

- **Seen:** with KOReader in German, "Abbrechen" stands beside "Uninstall", and *Edges: Left* becomes "Links". Comfort asks KOReader for translations and
  gets those KOReader happens to have.
- **Cure:** decide first (Bách): English only, all of it, by not asking KOReader (S, and honest); or real translations of Comfort's own (L, and somebody has
  to keep them up). Until then the README says "in English".
- **Not tested at all:** KOReader's own interface in Arabic or Hebrew, where screens are mirrored.

### The histories on the font cards aren't checked · M, no code

- Makers and licences come from Google Fonts' records. Dates, stories and "good for" were written from general knowledge.
- **Cure:** one source per claim, a script or a handful of cards at a time. Cut what can't be shown. Sign what a person has checked: `<!-- by: … -->`.

### `comfort_type.lua` is too long · M

- About 1,500 lines of code, half as many again as it should be for one head. Split along its pages: the window, Type, Looks, fonts and lessons.
- **Rule:** nothing a reader sees changes, `tests/run.sh type` passes untouched, and it goes alone in its branch. Remember the list in `tools/build.sh`.

## 3. Only on a Kindle

Never tried on a real one: everything since v0.0.2. First **Export everything** with the whole library, then Aa, then the uninstall screen up to *Cancel*.

## 4. At the next release

- **Number:** `v1.0.0` (Bách). `v0.0.1` and `v0.0.2` become pre-releases.
- **Note:** bugs 1 and 2 above if they are still open. And, unless Bách decides otherwise: "Colours suddenly called Reaction and Plot? v0.0.2 did that. Highlight
  colours → Reset all."
- **After it is out:** add its tag to the list of old releases in `tools/test.sh`.
