# Development

## Files

| File | What it holds |
|---|---|
| `main.lua` | Start-up, gestures and the menu |
| `comfort_kit.lua` | Settings, safety, sizes, buttons, cards. Everything else uses it as `K` |
| `comfort_palette.lua` | Highlight colours and their settings screen |
| `comfort_scrub.lua` | Scrubber |
| `comfort_outline.lua` | The contents as a tree, for the two screens around it |
| `comfort_toc.lua` | Contents screen |
| `comfort_dict.lua` | Dictionary sheet |
| `comfort_typeset.lua` | Dictionary entries to clean HTML. Plain functions, no KOReader |
| `comfort_list.lua` | List of highlights, notes and bookmarks |
| `comfort_highlight.lua` | Highlight bar |
| `comfort_notes.lua` | Note editor |
| `comfort_search.lua` | Search box and results |
| `comfort_footnote.lua` | Footnote sheet |
| `comfort_pin.lua` | Return button |
| `comfort_bookmark.lua` | Coloured bookmarks |

Parts hardly call each other: the list uses `K.setColor` from the highlight bar, the contents open the scrubber, and
anything showing colours uses the palette. A jump made by any part goes through KOReader's `addCurrentLocationToStack`,
which is all the return button listens to.

## Rules

**An error must never reach KOReader.** Three tools do that; use them for anything new:

- `K.needs("part", Class, "ClassName", "method", …)` at load time, for every KOReader function a part relies on.
- `K.replace(Class, "method", "part", function(original, self, …) … end)`, or `K.try("part", f, …)` around your code.
  After an error the part is off until restart, and KOReader's own function runs instead.
- `K.safePaint(Class, "part")` on every full window. A window that can't be drawn closes itself.

**Be light.** No timers, no animation, no work while reading. Ask for `"fast"` refreshes only while a finger moves.

**One look.** Sizes are written in design units and turned into pixels with `K.S(n)`; a touch target is
`K.CELL` (46) units. Text from the book uses the book's font (`K.book`), everything else `K.ui`. One filled button per
screen: the main action.

**Leave the data alone.** Highlights, notes and bookmarks stay in KOReader's format. The only additions are
`comfort_color` on a page bookmark and `comfort_pin` in the book's settings.

Formatting is [StyLua](https://github.com/JohnnyMorganz/StyLua) with the settings in `.stylua.toml`: `stylua *.lua`.

## How the harder parts work

### Scrubber

Page pictures come from KOReader's `ReaderThumbnail:getPageThumbnail`, which draws them in a separate process and
caches them. The book is already laid out, but each picture is still drawn on demand, nearest page first.
While a finger drags, waiting requests are cancelled and only the page number and the sheet are drawn; pictures are
requested when it lifts. The two pages after the neighbours are fetched too, so the next swipe is ready.

The bar covers the whole book until it has more than 150 chapters. Then it covers the section around the current
page, one contents level at a time, and a thin strip below stands for the whole book.

It opens on a swipe up from the bottom edge. KOReader opens its bottom menu on both a fast swipe and a slow one
("pan"), so both are taken over. After a slow one the finger is still down, and `opening` ignores it until it lifts.

### Contents

`Outline.of(ui)` turns KOReader's flat list into a tree in one pass with a stack: an entry closes when the next one that is
not deeper arrives, and that is when its last page is known. It is rebuilt only when KOReader makes a new list or the page
count changes. With a closed part, `collect()` steps from the part straight to `stop`, the entry after everything in it.

"Which chapter is page 212 in" is a search by halving, `K.firstWhere`. That function answers every question of the kind
"first one at or after this page" in the plugin: chapters, marks, list rows, search hits.

Chapters called only "X" or "12." show their first words. Those are read from the book when a row is first shown, then kept.

War and Peace has 393 entries: building the tree takes 1 ms and opening the screen 2 ms on a desktop computer (KOReader's own
takes 7). Looking up one title is no faster than KOReader's scan, which is quick enough; the tree is there for the parts.

### Dictionary

KOReader still does the lookup. Comfort takes over `ReaderDictionary:showDict`, the last step, except for Wikipedia.

- Results are grouped by dictionary. Entries for the word itself go first, before other words with the same form.
- `Typeset.entry` turns an entry into a few known blocks (`say`, `pos`, `sense`, `ex`, `line`) and darkens pale colours.
  It knows the layouts of Wiktionary-based StarDict files and of EVE. Anything else keeps its own HTML.
- "All" is one HTML page. Each dictionary's stylesheet is limited to its own block, links carry the number of the
  dictionary they came from, and picture paths are made absolute.
- MuPDF draws the HTML. It gives an `inline-block` a line of its own and one CSS syntax error can cost all styling.
- A lookup from inside the sheet comes back through the same function, which finds the open sheet and adds to its history.
- `place()` decides where the sheet goes: at the bottom, at the top if the word is at the bottom, and always clear of an
  open footnote.

### Highlight colours

A *slot* is KOReader's colour id, saved with every highlight. Names and codes are only a way to show it.

- **KOReader up to 2026.07** has no setting for them. Comfort keeps its own and writes them over KOReader's name list
  and `Blitbuffer.HIGHLIGHT_COLORS` at start.
- **Newer KOReader** has `highlight_custom_colors`. There KOReader's setting is the truth: both screens edit it, and
  Comfort's stored values only fill empty slots. That is also the upgrade path, with nothing to migrate.

`BEFORE_SETTINGS` keeps the colours of installs from before the settings screen existed.

### The list

This is Comfort's own filter, not KOReader's. KOReader up to 2026.07 can filter highlights by one colour and doesn't
know about bookmark colours, so there was nothing to extend.

1. `index()` runs once when the list opens, or after an edit. It stores each item's kind and colour.
2. `filter()` makes one pass over that index. A colour is one table lookup. Text to search is built and lower-cased
   the first time it is needed, then kept.
3. Page numbers and row heights are worked out only for rows that are shown. The item nearest the open page is found
   by halving, because KOReader keeps annotations in reading order.

With 600 items on a desktop computer, a colour filter takes 0.05 ms and a colour plus words 0.1 ms (12 ms before the
index). Drawing the screen takes far longer than either.

KOReader's own list, behind "…", reopens itself through the same function we replace. `comfort_stock` lets it.

### Search

KOReader's search can't match whole words reliably: `\b` also matches inside words. Comfort asks for plain hits and
drops the ones with a letter glued to either side.

## Tests

```sh
tests/run.sh                 # everything
tests/run.sh scrub           # one scenario
KR=/path/to/koreader tests/run.sh
```

They run on Linux x86_64 and need no screen. The first run downloads KOReader and a public-domain Moby-Dick.
Each scenario opens the book in the real app, taps real coordinates and checks the outcome. Screenshots and logs are
in `/tmp/comfort_test/<scenario>/`.

| Scenario | Covers |
|---|---|
| `parts` | Footnotes, return button, highlights, notes, search, bookmarks |
| `list` | Filters, editing, KOReader's list |
| `scrub` | Scrubber, highlight colours |
| `toc` | Contents, and the tree against KOReader's own answers |
| `dict` | Dictionary sheet with made-up answers, footnotes, typesetting |
| `faults` | Broken building blocks, damaged settings, no pictures, no contents, 540 items |
| `missing` | A KOReader without functions we need |

To add one, write `return function(D) … D.done() end` in `tests/`. `D.tap(x, y)`, `D.hold(x1, y1, x2, y2)`,
`D.press(D.named(window, "hint"))`, `D.shot("name")` and `D.ok("what", condition)` cover most needs. A first-lines comment
`-- settings: …` adds KOReader settings, and `-- remove: module:method` deletes a KOReader function first.

Before a release, run them on the oldest supported, the current and the development version of KOReader, and look at the
screenshots: a check can pass on an ugly screen.
