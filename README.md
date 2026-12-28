# Comfort for KOReader

A quiet reader, and a small type studio inside it.

- **Quiet screens** for what you do while reading: looking around the book, highlighting, following a footnote, looking up a word,
  searching, finding your way back.
- **A place for the everyday typographer**: KOReader's type settings in one place, explained in plain words, so that you can make a page
  beautiful and keep it that way.

## Two editions

| | **Comfort** | **Comfort, Typographer edition** |
|---|---|---|
| For | Readers who want the calm of a Kindle | The same, and anyone who cares how a page is set |
| Quiet screens | ✓ | ✓ |
| Looks, lessons, font cards, every type setting | | ✓ |
| **Aa** opens | KOReader's own panel | Looks and type |
| File | `comfort.tar` | `comfort-typographer.tar` |

**You can switch whenever you like**: install one over the other. Your settings, highlights and notes stay. Going back from the
Typographer, Comfort shows what it changed in your books and offers to put it back, so your device ends up as clean as it was.

![Reading bar](screenshots/reading-bar.jpg)

## Who is this for?

You, **if you moved from a Kindle to KOReader and miss the UX of the Kindle UI**. Comfort's designs are directly inspired by
the stock Kindle reader: a few icons one tap away, a sheet for a footnote, a page that stays in view.

You, **the everyday typographer.** You may know what kerning is, or only that some pages feel right and others feel grey. You don't
need a course for that. You need the right settings in one place, a word for what you see, and someone to tell you what to try.

You, if you **love what KOReader can do, but don't want to read a menu** every time you need the contents.

You, if you **mark books in colour and want to find those marks again.**

It's **probably not for you** if you want to restyle KOReader itself: themes, colours, backgrounds. Other plugins do that well.

## Made to my taste

I made this plugin for myself first and foremost, for the way I like to read, and to my own taste. Where a design had to choose, it chose
what I prefer. I'm sharing it so that others can use it too, or take inspiration from it for something of their own.

If it suits you, wonderful. If only half of it does, every part can be switched off, and the code is yours to change.

## For the everyday typographer

*This is the Typographer edition.*

A printed novel is the work of someone who chose the face, the size, the margins and the space between the lines, so that you'd
never notice. On an e-reader that someone is you. KOReader gives you nearly all of a printer's tools: hyphenation, hanging
punctuation, ligatures, old-style numbers, real weights. But they're spread over three menus, and they assume you know the words.

Comfort puts them behind one button, **Aa**, and teaches the words as you go.

![Looks and type](screenshots/looks-and-type.jpg)

| You think | Comfort helps you |
|---|---|
| "This feels grey." "This feels small." "This is sturdy." | **Words for what you feel**: what it's called, why it happens, what to change |
| "What does this setting even do?" | An **i** beside every setting: what it is, what to look for, how to set it, what it costs |
| "Which font is for me?" | **Cards for the fonts readers use most**, from EB Garamond to Source Han Serif, Amiri, Sarabun and Noto: how each feels, what it's good for, how to tune it, its history. A font it doesn't know gets the nearest cards to choose from. And for *any* font, its x-height, reach, width, stroke contrast and darkness, **measured on your own device** |
| "My books are in Thai, Arabic, Hindi, Japanese…" | Cards and advice **for the world's scripts**. Every font is shown in letters of its own, and says which languages it can write |
| "Where do I get that font?" | Each card says who made it, whether it's free, and where to find it |
| "Are my lines too long?" | The number of **characters on your line**, read from your page |
| "This book is badly made." | **Repairs** named after what you see: "the text is grey", "it ignores my font" |
| "Finally, that's it. How do I keep it?" | **Looks**: save the page under a name, put it on any book, see what drifted, put it right |

Start with one book you love. Follow the seven steps in *Make a page beautiful* (**Aa → Font → i**), save the result as a look, and
then stop. Good type is type you no longer see.

**Would you like to improve the texts?** Everything Comfort says about type is plain text in [`lessons/`](lessons/README.md). You can add a
description, correct one, or write the card for your favourite font. No programming is needed, and your contribution carries your name.
<br><sub><i>The first lessons and cards were generated with Claude.</i></sub>

## Your data is yours

Your reading life will outlast this plugin. So **Tools → More tools → Comfort → Your data** has three doors:

![Leaving, and what you take with you](screenshots/your-data.jpg)

- **Export everything.** Every highlight, note and bookmark from every book, with your colours, looks and settings. One plain
  text file for each book, and one in colour for any browser. Each highlight carries its name, its shade as `#FF70B8`, its page,
  its note, and **the words before and after it**, so that a person or a simple script can find it again in another edition,
  another app, another decade.
- **Bring back an export.** On this device or a new one. A highlight whose position means nothing any more is found by its words.
  If a place isn't certain, Comfort says so instead of guessing.
- **Uninstall Comfort.** It offers you that copy, puts back what it changed in KOReader and in each book, takes its notes
  out of every file, deletes itself, and reports what it did. If anything is left, it tells you what and where. If you ever come
  back, it finds your copy and asks.

Your highlights in their colours, your notes and your bookmarks were always in KOReader's own format. They work with Comfort,
without it, and after it.

## The charter

What this plugin promises, and what new ideas are measured against:

- **Lightweight.** Nothing runs while you read. No background work, no accounts, nothing else to install.
- **Easy to maintain.** Plain Lua, a file or a few for each part, nothing to build. A part that breaks after a KOReader update
  turns itself off and KOReader's own screen comes back. The tests drive the real KOReader.
- **Clear in purpose.** The screens you meet inside a book, and the page itself. Only those. No library, statistics, sync or themes.
- **Opinionated.** Any colour you like, as long as it's black. Comfort itself has one look and four options. The page
  of your book is the exception, and so are your highlight colours: those are yours.
- **Your data is yours, forever and always.** Whatever you make stays in KOReader's own format wherever KOReader has one. The rest
  can leave with you at any time, as plain text that needs no program of ours. Leaving is as easy as arriving, and as clean.
- **Backwards compatible, forever and always.** A new version reads the settings and exports of every version before it. Nothing
  in the export format is ever renamed or removed. The tests hold an export from the first day, and fail if it can't be read.
- **Boring, reliable updates.** Like the stock Kindle reader: an update fixes what is broken and otherwise changes almost nothing. The
  screens, the menus and what a tap does stay where you learned them, for years. Comfort never tells you to update, and you can skip
  as many as you like: any version updates straight to any later one. If something must move, the release note says so first.
- **No scope creep.** A new part has to replace a screen or a detour that readers already meet. If it doesn't, it belongs in another
  plugin.

## What it does

Thirteen parts, one of them only in the Typographer edition. Each has its own switch, except the colours.

| | |
|---|---|
| **Reading bar** | Tap the top or bottom of the page: library, contents, highlights, search, text and light as icons, and your place in the book below. KOReader's own menu is behind "…". |
| **Looks and type** (Typographer) | Tap **Aa**. Type: 18 settings that matter, each with a lesson, chosen from more than a hundred that KOReader has. Looks: sets of them under a name. Quick taps are collected, so a long book is laid out once. |
| **Scrubber** | Swipe up from the bottom edge to look around: a large page, its neighbours, and a bar cut into chapters with your highlights on it. Your place doesn't move until you choose a page. |
| **Contents** | One list that scrolls, with an arrow by each part to fold it away. It shows how long each chapter is, how far you are, and which colours you left in it. Untitled chapters show how they begin. |
| **Dictionary** | Every dictionary that knows the word in one sheet: under each other to compare, or one per tab. Hold a word in a definition to look that up too. |
| **Return button** | The first jump pins your place. "Back to 48" stays through more jumps, font changes and closing the book. |
| **Highlight bar** | Colours and a few icons beside the selected text, instead of a grid of words. |
| **Highlight colours** | Rename, recolour, reorder or hide colours on the device. Old highlights follow. |
| **List** | Every highlight, note and bookmark, filtered by colour, kind and words. |
| **Note editor** | The passage stays in view while you write. |
| **Search** | Whole words by default, so "all" doesn't find "wallow". |
| **Footnote sheet** | A sheet at the bottom in your book's font, with a button to the note itself. |
| **Coloured bookmarks** | A small flag in the side margin instead of the folded corner. |

<details>
<summary><b>More screenshots</b></summary>

![Look around the book](screenshots/scrubber.jpg)
![Contents and dictionary](screenshots/contents-dictionary.jpg)
![Highlight colours](screenshots/palette.jpg)
![List with colour filter](screenshots/list.jpg)
![Highlights and notes](screenshots/highlights-and-notes.jpg)
![Footnotes, return button and search](screenshots/footnotes-return-search.jpg)
![Bookmarks](screenshots/bookmarks.jpg)

</details>

## Install

1. Download `comfort` or `comfort-typographer` from [Releases](https://github.com/jspbach/comfort.koplugin/releases).
2. Unpack it on your device. The `.zip` goes into `koreader/plugins/`; the `.tar` into `koreader/` itself.
3. Restart KOReader and open a book.

**To update, or to switch editions**, do the same again over the old one. Nothing you've set is in the plugin's folder, so nothing
is lost.

Everything is under **Tools → More tools → Comfort**. To uninstall, choose **Your data → Uninstall
Comfort** there. If you only delete the folder, your highlights, notes and bookmarks stay too, but so do Comfort's changes.

## Use

The [user guide](wiki/Home.md) covers every part. The short version:

- **Tap** the top or bottom of the page: the reading bar. Tap or drag its chapter bar to look around the book.
- **Long-press** any button in Comfort to see what it is and what it does.
- **Tap Aa** in the reading bar: looks and type (Typographer edition). Tap an **i** for a lesson.
- **Swipe up** from the bottom edge: scrubber. Swipe up again: contents.
- **Swipe down** from the top edge: KOReader's own menu, as always.

## Compatibility

| KOReader | |
|---|---|
| 2026.03, 2026.07.1 | Tested, both editions |
| Development version (December 2026) | Tested, with KOReader's own colour setting |
| Older | Parts that can't work switch themselves off |

These tests run on KOReader's desktop build with touch input. Reports from e-readers are welcome. Black-and-white screens work, but the
colours look gray.

Comfort replaces some of KOReader's internal functions, so an update can break a part of it. That part then
switches itself off and you get KOReader's own screen. The Comfort menu shows which part, and why.
Plugins that restyle the same screens, such as Page Scrubber, can clash: use one per screen.

## Known limits

- Comfort is written in English. If KOReader speaks another language, a few words are translated and the rest aren't.
- Bringing back an export replaces settings and colours you've changed since. Highlights, notes and bookmarks are only ever added.
- The list covers the open book, not the library.
- The dictionary sheet shows what KOReader finds, so you still need [dictionaries](https://github.com/koreader/koreader/wiki/Dictionary-support). Wikipedia keeps KOReader's window.
- The first look at a page in the scrubber takes a moment, because KOReader draws each picture on demand.
- Until KOReader has its own colour setting, gray follows "Gray highlight opacity" and can't be recoloured.
- Searching for one- or two-letter words can be slow.
- Looks and type is for books that flow, such as EPUB. In a PDF, **Aa** opens KOReader's own panel.
- A look is a KOReader profile. Hyphenation, hanging punctuation and style tweaks don't fit in one, so Comfort keeps
  those beside it: running the profile from KOReader's menu leaves them out.
- The scrubber's bar runs left to right in right-to-left books too.

## Contributing

Contributions are welcome, with or without code: corrections to the texts, reports from your device, bug reports and pull requests.
[CONTRIBUTING.md](CONTRIBUTING.md) explains how to start, and the [roadmap](docs/ROADMAP.md) lists known issues and planned work.

## Credits

**Design.** The screens are directly inspired by the stock Kindle reader, which got the feel of reading right: one tap,
simple icons, and nothing that makes you stop and read the interface. Comfort is not made or endorsed by Amazon.

**Code.** The code, tests and documentation were written with Claude, Anthropic's AI model, under the direction of the project's
maintainer.

**Foundation.** [KOReader](https://github.com/koreader/koreader) and the people behind it. Comfort only changes the
surface: the page, the search, the dictionary lookup and the page pictures are all theirs, and some code is adapted from
their screens.

**Ideas**, each worth a look if you'd like just that one thing:

| From | What it inspired |
|---|---|
| [xusoo's patches](https://github.com/xusoo/KOReader.patches) | The floating button that takes you back after a jump |
| [koma52's patches](https://github.com/koma52/koreader.patches) | Footnotes in a window of their own |
| [nessnos's patches](https://github.com/nessnos/KOReader.patches) | Highlighting with colour dots and icons in place of words |
| [Page Scrubber](https://github.com/lautaroelkin/page_scrubber.koplugin) | Looking around with page pictures, and contents that show progress. It does far more than Comfort. |
| [Reading Style](https://github.com/omer-faruq/readingstyle.koplugin) | Waiting until you stop tapping before the book is laid out, and the first paragraph under a heading without an indent. It can also preview a page before you change it. |

**Fonts.** Comfort contains no font files, in either edition. The Typographer edition describes fonts, and draws the ones on your device.
Their makers are named on each card, under *Get it*. Names and licences come from the records of
[Google Fonts](https://github.com/google/fonts) where available. The descriptions, advice and history were generated with Claude, and
dates and stories have not all been verified. [Corrections](lessons/README.md) are welcome.

The tests and pictures use books from [Standard Ebooks](https://standardebooks.org/), set in EB Garamond.

## Licence

AGPL-3.0, the same as KOReader. See `LICENSE`.
