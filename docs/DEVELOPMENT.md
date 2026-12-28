# Development

This document explains how Comfort is built. To get started with a contribution, see [CONTRIBUTING.md](../CONTRIBUTING.md). Known issues and planned work are in
[ROADMAP.md](ROADMAP.md).

## Files

| Where | What |
|---|---|
| `main.lua`, `_meta.lua` | What KOReader looks for by name: start-up, gestures and the menu; the plugin's title |
| [`src/`](../src/README.md) | All other code. Each folder has a README that says what it is for and what is in it |
| [`lessons/`](../lessons/README.md) | All text about type, as Markdown |
| `tests/`, `tools/` | [Tests](#tests); building and checking |
| `docs/`, `wiki/`, `screenshots/` | For developers; for readers; pictures for both |

A new file goes into the folder it fits, never next to `main.lua`, and gets a line in that folder's README.

Parts hardly call each other: the list uses `Kit.setColor` from the highlight bar, the reading bar and the contents open the
scrubber, the contents and the list show the bar's icons, and anything showing colours uses the palette. A jump made by any part goes through KOReader's `addCurrentLocationToStack`,
which is all the return button listens to.

## Two editions, one source

`tools/build.sh` makes both from this tree: `dist/comfort.tar` and `dist/comfort-typographer.tar`, and a `.zip` of each. The
Comfort edition leaves out what is in the list `TYPOGRAPHER`, and `comfort_edition.lua` says which one it is. Run from the
source tree, the plugin is the Typographer edition.

- Shared code asks `Kit.typographer`, and only `main.lua` and `comfort_bar.lua` need to.
- Both use the folder `comfort.koplugin` and the same settings. **Nothing the reader sets may ever be stored in the plugin's folder.**
- **Fill in a missing setting, never replace one.** What runs at the start must work on settings from any older version.

**The way back.** `comfort_ledger.lua` writes down, for every type setting the Typographer changes, what it was and what we made of
it: in the book's settings, and for the defaults in ours. `Controls.apply` and `Looks.update` go through it, so nothing can be
forgotten. Installed over it, the Comfort edition finds the ledger and `comfort_leave.lua` offers to clean up. A setting goes back
only if it still is what we made of it, so later changes by the reader stay. The open book is cleaned between closing and opening
again, when nothing in memory can write over it. Other books are cleaned at once; one that isn't there is cleaned when it turns up.

A new thing the Typographer edition stores needs a line in `OURS` in `comfort_leave.lua`. The switching test fails if it leaves a
trace.

## Leaving, and coming back

**Uninstall** works from the disk, not from what we believe we wrote: it finds every settings file of every book, searches each for our
words, and rewrites it in place with its old date, by which KOReader tells its safety copy (`.old`) from the real one. The top of
`comfort_uninstall.lua` lists everything we leave outside our folder. **A new kind of trace belongs in that list and in the code
below it**; `tests/uninstall.lua` searches the whole disk for our name afterwards.

`Kit.gone` is what makes it safe without a restart: every part is off, `Kit.set` writes nothing, and the book opens again as if we
weren't there. Then the folder is deleted, unless it is a link or a git checkout. If one step fails, the others still run, and the report
says so.

**The export format is a promise.** Add facts and sections. Never rename, remove or reuse one. `tests/exports/1/` is an export of
format 1 that must be readable forever: don't edit it. If you ever need a format 2, `comfort_import.lua` reads both.

**Updates are predictable.** Readers may skip any number of versions. Moving a button, changing a default or renaming a menu needs a strong
reason. New features are introduced where people can choose them, without changing the screens they already know.

**Settings are a promise too.** Read what an older version wrote. When a setting changes its meaning, give it a new name.

## Consistency check

`python3 tools/gate.py` finds what is easily forgotten: a file or test that isn't documented, a setting that the export doesn't know, data
that the uninstaller doesn't know, a setting that older versions stored and nothing reads any more, a changed reference export, and broken
links. It compares with `main`, or with a release: `python3 tools/gate.py v0.0.2`. GitHub runs it for every pull request.

## Rules

**Keep the [charter](../README.md#the-charter).** A new part or option should replace an existing screen or detour rather than add to them.

**An error must never reach KOReader.** Three tools do that; use them for anything new:

- `Kit.needs("part", Class, "ClassName", "method", …)` at load time, for every KOReader function a part relies on.
- `Kit.replace(Class, "method", "part", function(original, self, …) … end)`, or `Kit.try("part", f, …)` around your code.
  After an error the part is off until restart, and KOReader's own function runs instead.
- `Kit.safePaint(Class, "part")` on every full window. A window that can't be drawn closes itself.

**Be light.** No timers (one exception: Type waits 0.7 seconds for your last tap), no animation, no work while reading. Ask for `"fast"` refreshes only while a finger moves.

**Every button explains itself.** A button's `hint` is its name; its line of help is in `comfort_help.lua` under that name, or
in `help` when it depends on the screen. A long press shows both. The `bar` test presses open every screen and fails on a
button without help.

**One look.** Sizes are written in design units and turned into pixels with `Kit.scale(n)`; a touch target is
`Kit.CELL` (46) units. Text from the book uses the book's font (`Kit.book`), everything else `Kit.ui`. One filled button per
screen: the main action.

**Leave the data alone.** Highlights, notes and bookmarks stay in KOReader's format. The only additions are
`comfort_color` on a page bookmark, and `comfort_pin` and `comfort_look` in the book's settings.

Formatting is [StyLua](https://github.com/JohnnyMorganz/StyLua) with the settings in `.stylua.toml`: `stylua .`.

## Writing readable code

Someone who has never seen this code should be able to open a file, find the place they want to change, and change it without fear.
`python3 tools/style.py` finds what a script can find, and the consistency check runs it too. [`comfort_pin.lua`](../src/modules/navigation/comfort_pin.lua) is a short file that shows all of it.

- **Names are words.** `highlight`, not `hl`; `button_width`, not `W`. Short names are only for what everybody reads the same way: `x`, `y`,
  `w`, `h`, `i`, `bb` (KOReader's screen buffer), `ui` (KOReader's reader).
- **Every function has a description** in a `---` comment: what it does and why anyone calls it, not how.
- **A public function (`Pin.goBack`) has a contract.** `---@param` for each parameter and `---@return` for what comes back, with types, units and
  what `nil` means. Also what must be true before the call, what it changes, and what happens when something is missing.
- **An interface object has `---@class`**, with a field for everything the caller passes in or other code reads.
- **Every Lua pattern says what it catches**, in words and with an example, on the same line or just above:

  ```lua
  -- a length with its unit: "1.2em" gives "1.2" and "em"
  local number, unit = value:match("^([%d.]+)(%a+)$")
  ```

- **Drawing code names its measurements.** Each step of a calculation gets a name that says what it is on the screen (`text_left`, `gap_below_title`),
  and a comment says what is being placed, and where. A screen with several parts starts with a small sketch of it.
- **Core logic stands out.** The decisions that make a part what it is sit under a banner, `-- CORE: …`, that says what is decided there and when to
  change it. The table below lists them all.
- **Comments explain the code as it is**: a reason, a trap, a limit. How it came to be is git's business.

### Where the logic is

Search a file for `CORE` to get there.

| File | What is decided there | Go there when |
|---|---|---|
| [`main.lua`](../main.lua) | What starts when a book opens, and in which order | you add a part or a gesture |
| [`comfort_kit.lua`](../src/shared/comfort_kit.lua) | When a part is on, and what happens when it fails | a failure should be handled or shown differently |
| [`comfort_kit.lua`](../src/shared/comfort_kit.lua) | Where a card goes | cards should sit somewhere else |
| [`comfort_bar.lua`](../src/modules/navigation/comfort_bar.lua) | Which icons there are, and what each one opens | you add or change an icon |
| [`comfort_bar.lua`](../src/modules/navigation/comfort_bar.lua) | What opens the bar | other places or gestures should open it |
| [`comfort_scrub.lua`](../src/modules/navigation/comfort_scrub.lua) | What the bar covers | it should show more or less of the book at once |
| [`comfort_scrub.lua`](../src/modules/navigation/comfort_scrub.lua) | Which page pictures are asked for, and in which order | pictures should come sooner, or cost less |
| [`comfort_scrub.lua`](../src/modules/navigation/comfort_scrub.lua) | What taps, drags and swipes do | a gesture should do something else |
| [`comfort_toc.lua`](../src/modules/navigation/comfort_toc.lua) | Which entries are in the list | other chapters should be open at first, or a search should look elsewhere |
| [`comfort_toc.lua`](../src/modules/navigation/comfort_toc.lua) | What taps, holds, drags and swipes do | a gesture should do something else |
| [`comfort_search.lua`](../src/modules/navigation/comfort_search.lua) | Which matches count as a whole word | whole-word search finds too much or too little |
| [`comfort_footnote.lua`](../src/modules/navigation/comfort_footnote.lua) | What is taken out of a note before it is shown | notes show too much or too little |
| [`comfort_pin.lua`](../src/modules/navigation/comfort_pin.lua) | When a place is pinned, and when the pin is used up | the return button should come or go at another moment |
| [`comfort_highlight.lua`](../src/modules/marks/comfort_highlight.lua) | What the bar offers for a new selection | you add, remove or reorder its buttons |
| [`comfort_highlight.lua`](../src/modules/marks/comfort_highlight.lua) | What a tap on a highlight offers | you add, remove or reorder its buttons |
| [`comfort_palette.lua`](../src/modules/marks/comfort_palette.lua) | Whose name and shade a highlight colour gets | KOReader stores colours differently |
| [`comfort_bookmark.lua`](../src/modules/marks/comfort_bookmark.lua) | Where the mark goes, and how large it is | it should sit elsewhere or have another size |
| [`comfort_list.lua`](../src/modules/marks/comfort_list.lua) | What the filter lets through, and the number on each button | you add a filter |
| [`comfort_list.lua`](../src/modules/marks/comfort_list.lua) | Which list opens | Comfort's list should replace more or fewer of KOReader's |
| [`comfort_dict.lua`](../src/modules/dictionary/comfort_dict.lua) | In which order the answers appear | other dictionaries should come first |
| [`comfort_dict.lua`](../src/modules/dictionary/comfort_dict.lua) | Where the sheet goes | it covers what it shouldn't |
| [`comfort_typeset.lua`](../src/modules/dictionary/comfort_typeset.lua) | Which colours are too pale for e-ink | a dictionary's text is hard to read |
| [`comfort_typeset.lua`](../src/modules/dictionary/comfort_typeset.lua) | What a line of an entry is | senses or examples aren't recognised |
| [`comfort_typeset.lua`](../src/modules/dictionary/comfort_typeset.lua) | Which dictionaries' layouts are known | you support another dictionary |
| [`comfort_outline.lua`](../src/utils/comfort_outline.lua) | From KOReader's flat list to a tree | chapters are nested wrongly or end too early |
| [`comfort_outline.lua`](../src/utils/comfort_outline.lua) | Which entry a page belongs to | a page is given to the wrong chapter |
| [`comfort_books.lua`](../src/utils/comfort_books.lua) | Where books' settings are looked for | KOReader stores them in another place |
| [`comfort_plain.lua`](../src/utils/comfort_plain.lua) | How a line of an export is understood | the format learns something new |
| [`comfort_export.lua`](../src/modules/data/comfort_export.lua) | What an export says about a book, and about each highlight in it | you export more |
| [`comfort_export.lua`](../src/modules/data/comfort_export.lua) | Which books are exported | other books should be included |
| [`comfort_import.lua`](../src/modules/data/comfort_import.lua) | Where a highlight goes, and when that is certain | highlights land in the wrong place, or too few are placed |
| [`comfort_import.lua`](../src/modules/data/comfort_import.lua) | What counts as already there, and what is added | marks come back twice, or not at all |
| [`comfort_uninstall.lua`](../src/modules/data/comfort_uninstall.lua) | What is taken out of a book's settings | Comfort writes something new into books |
| [`comfort_uninstall.lua`](../src/modules/data/comfort_uninstall.lua) | The order of an uninstall | you add a step |
| [`comfort_leave.lua`](../src/modules/data/comfort_leave.lua) | What going back does, for each answer | the Typographer edition stores something new |
| [`comfort_leave.lua`](../src/modules/data/comfort_leave.lua) | When the question comes up | it should be asked at another moment |
| [`comfort_ledger.lua`](../src/modules/data/comfort_ledger.lua) | What is written down | another earlier value should count |
| [`comfort_ledger.lua`](../src/modules/data/comfort_ledger.lua) | What is put back | other changes by the reader should be respected |
| [`comfort_type.lua`](../src/modules/typographer/comfort_type.lua) | What the Looks tab says about this book, and what it offers | you change its wording or choices |
| [`comfort_type.lua`](../src/modules/typographer/comfort_type.lua) | Which settings show on the Type tab, and in which order | the rules for that change. Stars and order are in `lessons/` |
| [`comfort_type.lua`](../src/modules/typographer/comfort_type.lua) | When a change reaches the book | it should come sooner or later |
| [`comfort_rows.lua`](../src/modules/typographer/comfort_rows.lua) | What a touch on the list hits | two things on a row are too close |
| [`comfort_rows.lua`](../src/modules/typographer/comfort_rows.lua) | Which row goes to the top after scrolling | scrolling goes too far or not far enough |
| [`comfort_controls.lua`](../src/modules/typographer/comfort_controls.lua) | Which kind of control a setting of KOReader's bottom panel gets | a setting needs finer steps or another control |
| [`comfort_controls.lua`](../src/modules/typographer/comfort_controls.lua) | Which style tweaks share one control | tweaks should be grouped differently |
| [`comfort_controls.lua`](../src/modules/typographer/comfort_controls.lua) | When the book is laid out again | a setting lays the book out too often, or not at all |
| [`comfort_looks.lua`](../src/modules/typographer/comfort_looks.lua) | Which settings belong to a look | you keep a setting out of looks |
| [`comfort_looks.lua`](../src/modules/typographer/comfort_looks.lua) | Which look a book wears | the wrong look is recognised |
| [`comfort_lessons.lua`](../src/modules/typographer/comfort_lessons.lua) | Which heading belongs to what | the headings in `lessons/` change |
| [`comfort_lessons.lua`](../src/modules/typographer/comfort_lessons.lua) | Which card belongs to a font | a font gets the wrong card |
| [`comfort_measure.lua`](../src/modules/typographer/comfort_measure.lua) | What is measured in a font | you add a number |
| [`comfort_measure.lua`](../src/modules/typographer/comfort_measure.lua) | Which word a number gets | a word doesn't fit what you see |

## How the harder parts work

### Reading bar

KOReader has two tap areas, `ReaderMenu:onTapShowMenu` at the top and `ReaderConfig:onTapShowConfigMenu` at the bottom. Both
now open the bar. Swipes are left alone, so a swipe down still opens KOReader's menu, and so is the setting that opens menus
by swipe only.

`Bar.icons(ui, current, leave)` makes the row of icons. The contents and the list put it at their top with their own icon lit,
and give a `leave` function that closes them before the next screen opens. It returns nothing when the part is off or broken;
then those screens use a header of their own.

The chapter bar is the scrubber's `Bar`, with the same width and the same range. That is why a drag can start on one and go
on in the other: the reading bar closes, and the scrubber opens with `dragging` set.

Only the two strips are refreshed, never the page between them.

### Looks and type

**No list of settings in the code.** `Controls.of(ui)` builds one from three sources each time a book opens: KOReader's bottom
panel (`creoptions.lua`), its typography module, and its style tweaks with the reader's own `.css` files. Tweaks that exclude each
other become one control (`GROUPS`). `lessons/*.md` gives the names, the order, the stars and the texts. What KOReader adds later
shows up by itself under "New in KOReader", with KOReader's own words.

**What is slow is the layout.** A tap on a size makes the engine lay out the chapter, and later the whole book. Everything else is
about doing that less often:

- A tap changes the row at once and starts a clock of 0.7 seconds. The next tap starts it again. Six taps, one layout.
- Back where you began within that time: no layout.
- With *Wait* on, the clock never runs. *Apply* does all changes in one batch (`BatchedUpdate`).
- Contrast moves no text, so it is only a redraw.
- A style sheet is given to the engine only if its text changed.
- After a change, KOReader redraws the screen with our window on it. So we rebuild the window in memory and don't draw it ourselves.
- The length of a line is measured after the layout, never between a change and its layout: any question about the page
  makes the engine answer it by laying out on the spot.
- Our own tweaks are registered when the plugin starts, before KOReader builds the first style sheet. Later, the book would be
  laid out twice, and reloaded half a minute after opening.

**Drawing.** `comfort_rows.lua` paints rows straight onto the screen; only rows in view exist. A tap refreshes its own row and
the footer. Opening the tab reads only the headings of the lessons (all files, 2 ms, once until a file changes); the text under
one becomes HTML when you tap its i. A font is opened when its row is first seen, and measured when its card is.

War and Peace, desktop computer, in milliseconds. "Drawn" includes sending the picture to the screen:

| | Comfort | KOReader's own |
|---|---|---|
| Open the tab / the panel, drawn | 15 | 18 |
| Paint the tab again | 2 | |
| Choose what shows, all rows: build | 1 | |
| Which look does this book wear (4 looks) | 0.4 | |
| Measure a font | 5 | |
| Layouts for six quick taps on size | 1 | 6 |

**Looks.** A look is a KOReader profile plus, in Comfort's settings, what a profile can't hold. Putting one on leaves its name,
the date and its values in the book. From three comparisons follows everything the screen says: see the top of
`comfort_looks.lua`. A setting that a look doesn't mention is neither compared nor changed. Repairs from `fix-this-book.md` and
the book's language never go into a look.

**Fonts.** `comfort_measure.lua` draws x, o, d, p and a sentence and counts the ink. A variable font opens at its first weight,
often hairline thin, so `Measure.regular` finds the one named Regular.
`Lessons.font` finds a font's card by the names it goes by (KOReader's, the menu's, the file's), compared without capitals, spaces,
hyphens and weights; the longest name on a card wins. Without one, `Lessons.nearest` ranks the cards that share its script: 60%
three-letter pieces the names have in common, 40% distance between measured shapes. The reader's choice is kept in `font_cards`.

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

The list is one virtual column. `rows` holds the entries that aren't inside a closed part, `first` is the one at the top, and
only the rows on screen are ever laid out or painted. Rows are not widgets: `paintRow` puts kept texts on the screen, and
`rowAt` turns a touch back into an entry. Scrolling and opening a part repaint the rows alone (`refreshRows`), a part only
from its own row down. While a finger moves, the refresh is `"fast"`, black and white; lifting it draws the rows once more
in full quality.

"Which chapter is page 212 in" is a search by halving, `Kit.firstWhere`. That function answers every question of the kind
"first one at or after this page" in the plugin: chapters, marks, list rows, search hits.

Chapters called only "X" or "12." show their first words. Reading them was the slowest step, so each is read once, the next
screen's are read while you look at this one, and dragging the scroll bar doesn't read any.

War and Peace (393 entries) on a desktop computer, in milliseconds:

| | Comfort | KOReader's own |
|---|---|---|
| Prepare the screen | 1–3 | 13–17 |
| First drawing | 20–25 | 16–17 |
| Scroll to rows not seen before | 5–6 | |
| Scroll to rows seen before | 3 | |

About half of the first drawing is the font engine making each letter for the first time. An e-ink screen needs far
longer than any of these to change, so there is little left to gain here.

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
tests/unit.sh                # the parts without a screen, under a second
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
| `bar` | Reading bar, moving between screens, help on every button |
| `type` | Every control set and set back against KOReader, lessons, waiting, one layout for many taps, looks and their states |
| `toc` | Contents, and the tree against KOReader's own answers |
| `dict` | Dictionary sheet with made-up answers, footnotes, typesetting |
| `faults` | Broken building blocks, damaged settings, no pictures, no contents, 540 items |
| `missing` | A KOReader without functions we need |
| `uninstall` | Leaving: every trace found, everything put back, the report |
| `comeback` | After `uninstall`, on the same settings: the export brings it all back; format 1 stays readable |

To add one, write `return function(D) … D.done() end` in `tests/`. `D.tap(x, y)`, `D.hold(x1, y1, x2, y2)`,
`D.press(D.named(window, "hint"))`, `D.shot("name")` and `D.ok("what", condition)` cover most needs. A first-lines comment
`-- settings: …` adds KOReader settings, and `-- remove: module:method` deletes a KOReader function first. Make sure a new test fails
without your change: a test that can't fail proves nothing.

**Both editions.** `tools/test.sh` builds them and tests each as it will be installed, then uninstalls, comes back, updates and switches
(`tests/switch/1` to `5`). It takes 10 to 15 minutes; `tools/test.sh leave` and its other parts, listed at its top, take one to six.

**Updating.** It also starts with each old release, marks a book, and puts this version over it: `tests/update/`. After a release, add its tag to
the list in `tools/test.sh`. `KEEP=1` lets one scenario go on where another stopped, but only if the first one ends with
`G_reader_settings:flush()`. Without that, the second starts from nothing and passes for the wrong reason.

**On GitHub**, `.github/workflows/build.yml` does the same for every push to `main` and every pull request, on two KOReader versions,
and attaches the builds. Pushing a version tag prepares a draft release with all four files.

## Releasing

1. Run `tools/test.sh` on the oldest supported, the current and the development version of KOReader, and look at the screenshots: a check
   can pass on a screen that looks wrong.
2. Try the build on an e-reader.
3. Write the release note. Changes to existing screens or defaults come first, then new features, then fixes, then known issues.
4. Tag the commit on `main`, for example `v1.2.0`. GitHub builds both editions and prepares a draft release.
5. After publishing, add the tag to the list of releases in `tools/test.sh`, so that updating from it is tested from then on.
