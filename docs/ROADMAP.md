# Roadmap

Where Comfort is going, and what is known to need work. Contributions are welcome: see [CONTRIBUTING.md](../CONTRIBUTING.md). If you'd like to work on something here,
please open an issue first, so that nobody does it twice.

The roadmap shows direction and order. It doesn't promise dates, and everything on it has to keep the [charter](../README.md#the-charter).

## At a glance

```mermaid
flowchart LR
    subgraph first["First"]
        direction TB
        s1["Guard every gesture"]
        s2["Tests that break gestures"]
        s3["One way to override KOReader"]
        s4["Shorter functions"]
        s5["Easier bug reports"]
        s1 ~~~ s2 ~~~ s3 ~~~ s4 ~~~ s5
    end
    subgraph fix["Ready to start"]
        direction TB
        f1["Import keeps newer settings"]
        f2["Discard interrupted exports"]
        f3["Uninstall screen shows progress"]
        f4["Ghosting around menus"]
        f1 ~~~ f2 ~~~ f3 ~~~ f4
    end
    subgraph colour["Colours that mean something"]
        direction TB
        c1["Say it first in the README"]
        c2["Starter sets"]
        c3["Meaning without colour"]
        c4["One meaning, all books"]
        c1 ~~~ c2 ~~~ c3 ~~~ c4
    end
    first ~~~ fix ~~~ colour
```

```mermaid
flowchart LR
    subgraph plan["Planned"]
        direction TB
        p1["Typographer as a module"]
        p2["Internationalization"]
        p3["Monochrome builds"]
        p4["Font selection screen, revised"]
        p5["Steadier vertical scrolling"]
        p1 ~~~ p2 ~~~ p3 ~~~ p4 ~~~ p5
    end
    subgraph help["Help wanted, any time"]
        direction TB
        h1["Tests on e-readers"]
        h2["Font histories with sources"]
        h3["Advice for other scripts"]
        h1 ~~~ h2 ~~~ h3
    end
    plan ~~~ help
```

| Item | Kind | Readers will notice | Depends on |
|---|---|---|---|
| [Solid ground](#first-solid-ground) | Fixes, refactoring | An error in a gesture no longer closes KOReader | |
| [Known issues](#known-issues) | Fixes | Safer export and import, cleaner menus | |
| [Font selection screen](#font-selection-screen) | Design | Choosing a font is clearer | |
| [Steadier vertical scrolling](#steadier-vertical-scrolling) | Behaviour | Lists move one step for each swipe | |
| [Colours that mean something](#colours-that-mean-something) | Feature | Names for colours from the start, and marks that are easier to find again | Partly the monochrome builds |
| [Typographer as a module](#typographer-as-a-module) | Maintenance | Nothing | |
| [Internationalization](#internationalization) | Feature | Comfort in their own language | Easier after the module |
| [Monochrome builds](#monochrome-builds) | New builds | A version made for black-and-white screens | The module |

### Suggested order

```mermaid
flowchart LR
    S["Solid ground"] --> A["Known issues"] --> M["Colours that<br/>mean something"]
    A --> B["Typographer<br/>as a module"]
    M -. "meaning without colour" .-> D
    B --> C["Internationalization"]
    B --> D["Monochrome builds"]
```

Refactoring that makes errors harmless comes before anything new. The module comes early because both larger projects touch the same files and the same build script. Internationalization and the monochrome builds are independent of each
other and can be done in either order.

## First: solid ground

Small, separate pieces, in this order. Each can be one pull request.

### 1. Guard every gesture

**Serious.** [DEVELOPMENT.md](DEVELOPMENT.md#rules) says that an error must never reach KOReader. That holds for opening a screen, drawing it and tapping a button, but not for other gestures. An
error in one of these can close KOReader:

| Gesture | Where, in `src/` |
|---|---|
| Long press on a button | `Tap:onHoldIt` in `comfort_kit.lua`. `Tap:onTapIt`, just above it, is protected |
| Taps, long presses, swipes and drags on a window | The `on…` functions of each window, for example `Scrub:onScrubPan` and `Contents:onTocHold` |
| Touch zones on the page | The handlers in `comfort_bookmark.lua`, `comfort_pin.lua` and `comfort_scrub.lua` |

- **Solution:** one wrapper in `comfort_kit.lua` that all gesture handlers go through. After an error it writes to the log, tells the reader, and closes the window or switches the part off.
- [ ] No gesture handler is registered without it, and `tools/gate.py` checks that.

### 2. Tests that break gestures

`tests/faults.lua` breaks parts on purpose, but never a gesture, so it couldn't find the gap above.

- [ ] For each kind of gesture, a test makes the handler fail and shows that the page can still be read. These tests are written first, and fail before the wrapper exists.
- [ ] The check that "something is still usable" turns a page and opens a menu, instead of only asking whether some window exists.

### 3. One way to override KOReader

Most of KOReader's functions are replaced through `Kit.replace`, which falls back to the original after an error. Ten are replaced by hand. Most of those call the original first and add something,
where `Kit.replace` would be wrong: after an error it could run the original twice.

- **Solution:** a second helper, for "run the original, then add this", that protects only the addition.
- [ ] The ten use it, including the two without any protection today: `addCurrentLocationToStack` and `popFromLocationStack` in `comfort_pin.lua`.

### 4. Shorter functions

- [ ] Functions of more than about 60 lines are divided into named steps. The longest is `typographyControls` in `comfort_controls.lua`, at about 120.
- [ ] `tools/style.py` reports functions that grow too long.

### 5. Easier bug reports, smaller changes

- [ ] An issue form that asks for the device, the KOReader version, Comfort's version and the log.
- [ ] A syntax check as the first step on GitHub, so that a typing mistake shows in seconds.
- [ ] A fix and the test that failed before it are one commit. Its message gives the symptom, the cause and the fix. Large changes arrive as several commits.
- [ ] Every published version has a tag, so that a report can name the version.

## Planned

### Colours that mean something

Comfort's central idea: a colour is a name, such as "Plot" or "Motif", and that name follows the reader through the whole book. Mark with a meaning, then find it again by meaning.

```mermaid
flowchart LR
    n["Name a colour<br/>Motif"] --> m["Mark<br/>highlights, bookmarks"]
    m --> s["See where<br/>contents, scrubber bar"]
    s --> f["Find again<br/>list, filtered by colour"]
    f --> m
```

The pieces are there, but nothing introduces them, and they depend on a colour screen. In this order:

**1. Say it first.** The README opens with quiet, Kindle-like screens. Several other projects offer those too.

- [ ] The README's first lines and first pictures show the idea: the contents with their colours, and the list with its filter.
- [ ] The user guide has one page that follows a colour through a book, from its name to finding it again.

**2. Starter sets.** Naming nine colours from nothing is work, so few readers will. Offer a few sets to start from, for example *Plot, Character, Motif* for fiction and *Claim, Evidence, Question* for non-fiction.

- [ ] The sets are offered on the highlight colours screen. They are optional, and every name can still be changed.
- [ ] Choosing a set shows first what it would replace. Names a reader has given are never lost without asking.
- [ ] Old highlights keep their colour.

**3. Meaning without colour.** On a black-and-white screen the colours become similar greys, and their meaning is gone. Show it another way: the colour's name, or a small symbol for each.

- [ ] In the contents, the scrubber bar, the list and on bookmarks, two meanings can be told apart on a black-and-white screen.
- [ ] Decide this before the [monochrome builds](#monochrome-builds). Their plan leaves colours and the filter by colour out; with names or symbols, they could keep the meaning.

**4. One meaning, all books.** The list covers the open book. The next step would be every "Motif" in the library.

- **Open question:** the [charter](../README.md#the-charter) says "no library", and nothing may run in the background. Does this belong in Comfort, or in the export, which already goes through every book?
- **Has to be measured first:** how long it takes to read the marks of 1,000 books on an e-reader.

**What to protect.** Newer KOReader versions can rename and recolour highlights themselves. What Comfort adds is everything after that: colours in the contents, on the scrubber bar, on bookmarks and in the filter. Changes to
those screens should keep the loop complete.

**Open question:** what should a note do after it is written? Today it can be searched and filtered. Ideas from readers who take many notes are welcome.

### Typographer as a module

The Typographer edition has its own folder, `src/modules/typographer/`, but the rest of the code still knows its insides, and its lessons and two of its icons are kept
elsewhere. The goal is to give it a single entry point, so that it's easy to see what depends on what.

It remains part of this repository and is still bundled into the Typographer build. It is closely tied to the reading bar, the shared interface components and the settings, so it isn't
meant to become a separate plugin.

```mermaid
flowchart TB
    subgraph repo["One repository"]
        core["Core<br/>reading bar, contents, highlights,<br/>dictionary, search, your data"]
        typo["Typographer module<br/>looks, type settings,<br/>lessons, font cards"]
        typo -- "uses a small, documented interface" --> core
    end
    core --> n["Comfort"]
    core --> t["Comfort, Typographer edition"]
    typo --> t
```

**Scope**

- Move the Typographer's lessons and icons to its code.
- Let the core know the module through a single entry point, and never the other way round.
- Divide `comfort_type.lua`, by far the largest file, into the window, Type, Looks, and fonts and lessons.
- Build by folder alone, without a list of exceptions.

**Done when**

- [ ] The core runs, and passes its tests, with the module's folder removed.
- [ ] Both builds behave exactly as before, and the existing tests pass without changes to what they check.
- [ ] Updating from every earlier release, and switching editions in both directions, still works.

### Font selection screen

Revise the design of the screen where readers choose a font, in the Typographer edition.

**Done when**

- [ ] The new design has been agreed on from pictures, before any code is written.
- [ ] Everything readers can do on the screen today is still possible.
- [ ] It works on small screens, in landscape, and with a long list of fonts.

### Steadier vertical scrolling

Comfort's lists move too easily: the contents, the list of highlights, and the pages for looks and type. A swipe should do one predictable thing.

**Scope**

- One swipe moves the list once, however fast or long it is.
- Tune how far that is on each screen, so that some of the old rows stay in view and nobody loses their place.
- Decide whether rows should still follow a dragging finger. The scroll bar keeps its drag.

**Done when**

- [ ] The same swipe gives the same step every time, on a real e-reader.
- [ ] No row is ever skipped, on small screens and in landscape too.

### Internationalization

Comfort's interface and lessons are in English. This release makes them translatable and gives translators a simple way to contribute.

**Scope**

- **Interface:** a translation catalogue of Comfort's own, so that its texts no longer depend on the words KOReader happens to have.
- **Lessons and font cards:** a folder for each language. A text that hasn't been translated appears in English.
- **Layout:** room for longer words, and screens that work in right-to-left languages.
- **Contributors:** a guide for translators, and a check that reports missing and outdated translations.

**Done when**

- [ ] No screen mixes languages: a language is either offered or it isn't.
- [ ] At least one complete translation, reviewed by a native speaker, shows that the process works.
- [ ] Screens have been checked in one language with long words and one that runs from right to left.
- [ ] Exports made in any language can be imported in any other. The field names of the export format stay in English.

**Open question:** which languages come first? If you'd like to translate or review, please open an issue.

### Monochrome builds

Colour is useful on a colour screen and gets in the way on a black-and-white one, where different colours turn into similar greys. A monochrome build leaves out everything that depends on
colour. One choice remains: how dark a highlight is.

Together with the two editions, this makes four builds from one source:

| | **Colour** | **Monochrome** |
|---|---|---|
| **Comfort** | Available | Planned |
| **Typographer edition** | Available | Planned |

```mermaid
flowchart LR
    cm["Comfort<br/>Monochrome"] -- "+ colour" --> c["Comfort"]
    cm -- "+ Typographer" --> tm["Typographer<br/>Monochrome"]
    c -- "+ Typographer" --> t["Typographer"]
    tm -- "+ colour" --> t
```

| Feature | In the monochrome builds |
|---|---|
| Highlights | Grey, in a strength the reader chooses |
| Highlight colours screen | Replaced by the strength of the grey |
| Coloured bookmarks | The same flag, in black |
| List | Filters by kind and words, without colours. May change with [meaning without colour](#colours-that-mean-something) |
| Marks in the contents, reading bar and scrubber | Shown in black or grey |

**Done when**

- [ ] Highlights made in colour stay in the book unchanged, are shown in grey, and have their colours back after switching to a colour build.
- [ ] Export and import keep colour information, also when they run in a monochrome build.
- [ ] Switching between any two of the four builds loses no settings and leaves no traces.
- [ ] All four builds are built and tested automatically.
- [ ] The download page makes it easy to choose the right one.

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
- **Solution:** planned as part of [Internationalization](#internationalization).

### The uninstall screen may open slowly with a large library

- **What happens:** it looks for coloured bookmarks in every book before it opens. This takes about 50 ms for 1,000 books on a desktop computer and hasn't been measured on
  an e-reader.
- **Where:** `anyMarks` in `comfort_uninstall.lua`.
- **Possible solution:** show a message while it searches.

### Smaller issues

Each of these is a good first contribution. File names are in `src/`.

| What happens | Where |
|---|---|
| With the grid open in the scrubber, the first tap on the next arrow goes one page instead of a whole grid | `Scrub:buildButtons` in `comfort_scrub.lua`: `per_grid` isn't set yet |
| The limits for hyphenation can't be stepped back to "Auto" | `comfort_controls.lua`: `i == 1 and false or nil` is always `nil` |
| In an export, three books can get two names, and one replaces the other: "X", "X" and "X (2)" | `fileName` in `comfort_export.lua` |
| After importing into a PDF, moving the edge of a highlight may fail, because the export doesn't hold its boxes | `addMissing` in `comfort_import.lua` |
| A font card in a reader's own copy of the lessons is added instead of replacing Comfort's, and a group without a sample line causes an error | `comfort_lessons.lua`, and `Pages.which` in `comfort_type.lua` |
| Searching again while old results are kept may open the list at the old place | `comfort_first` in `comfort_search.lua` |
| Search stops at 5,000 matches, or 20,000 for whole words, without saying so | `comfort_search.lua` |
| Chapters and bookmarks in Chinese and Japanese show no opening words | `Outline:opening` in `comfort_outline.lua`, and `comfort_list.lua` |
| Some pale colours in dictionaries stay pale, and `rgb()` colours all become the same grey | `readable` in `comfort_typeset.lua` |
| Dictionary names that begin with a curly quote or end in "Ó" or "À" lose part of a letter | `shortName` in `comfort_typeset.lua` |

### Ghosting when menus open and close

- **To check:** on E Ink screens, whether opening and closing Comfort's menus leaves faint traces of what was there before.
- **How:** on a real e-reader, because the desktop build doesn't show ghosting. Open and close each menu several times, and note the device, the menu and where the traces are.
- **Where:** the refresh modes that each part passes to `UIManager:setDirty` and `UIManager:show`.

## Help wanted

- **Testing on e-readers.** Most testing is done on KOReader's desktop build. Reports from Kindle, Kobo, PocketBook and Android devices are welcome, in particular about speed.
- **Checking the font histories.** Makers and licences on the font cards come from Google Fonts' records. Dates and stories haven't been verified against sources. Corrections with a
  source are very welcome; see [lessons/README.md](../lessons/README.md#who-wrote-it).
- **Reading in other scripts.** The advice for Arabic, Indian, Southeast Asian and East Asian scripts would benefit from people who read them every day.
