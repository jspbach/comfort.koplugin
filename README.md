# Comfort for KOReader

Quieter, Kindle-like screens for the things you do while reading: looking around the book, highlighting,
following a footnote, looking up a word, searching, and finding your way back.

Eleven parts, each with its own switch. No background work, no accounts, nothing else to install.

![Look around the book](screenshots/scrubber.jpg)

## What it does

| | |
|---|---|
| **Scrubber** | Swipe up from the bottom edge to look around: a large page, its neighbours, and a bar cut into chapters with your highlights on it. Your place doesn't move until you choose a page. |
| **Contents** | How long each chapter is, how far you are, and which colours you left in it. Untitled chapters show how they begin. |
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

![Contents and dictionary](screenshots/contents-dictionary.jpg)
![Highlight colours](screenshots/palette.jpg)
![List with colour filter](screenshots/list.jpg)
![Highlights and notes](screenshots/highlights-and-notes.jpg)
![Footnotes, return button and search](screenshots/footnotes-return-search.jpg)
![Bookmarks](screenshots/bookmarks.jpg)

</details>

## Install

1. Download this repository and name the folder exactly `comfort.koplugin`.
2. Copy it into `koreader/plugins/` on your device.
3. Restart KOReader and open a book.

Everything is under **Tools → More tools → Comfort**. To uninstall, delete the folder: highlights, notes and
bookmarks stay, because they are saved in KOReader's own format.

## Use

The [user guide](wiki/Home.md) covers every part. The short version:

- **Swipe up** from the bottom edge: scrubber. A tap there still opens KOReader's bottom menu.
- **Swipe up again:** the contents. **Hold** a chapter to look at its page before you go.
- **Tap** the magnifier: search. **Hold** it: KOReader's search menu.
- **Hold** any icon to see what it does.

## Compatibility

| KOReader | |
|---|---|
| 2026.03, 2026.07.1 | Tested |
| Development version (December 2026) | Tested, with KOReader's own colour setting |
| Older | Parts that can't work switch themselves off |

Tested on the desktop build with touch input. Black-and-white screens work, but the colours look gray.

Comfort replaces some of KOReader's internal functions, so an update can break a part of it. That part then
switches itself off and you get KOReader's own screen. The Comfort menu shows which part, and why.
Plugins that restyle the same screens, such as Page Scrubber, can clash: use one per screen.

## Known limits

- The list covers the open book, not the library.
- The dictionary sheet shows what KOReader finds, so you still need [dictionaries](https://github.com/koreader/koreader/wiki/Dictionary-support). Wikipedia keeps KOReader's window.
- The first look at a page in the scrubber takes a moment, because KOReader draws each picture on demand.
- Until KOReader has its own colour setting, gray follows "Gray highlight opacity" and can't be recoloured.
- Searching for one- or two-letter words can be slow.
- The scrubber's bar runs left to right in right-to-left books too.

## Contributing

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains the code, the safety rules and the tests. `tests/run.sh`
runs the plugin in a real KOReader without a screen.

## Credits

Some code is adapted from [KOReader](https://github.com/koreader/koreader).
Ideas came from [xusoo](https://github.com/xusoo/KOReader.patches), [koma52](https://github.com/koma52/koreader.patches),
[nessnos](https://github.com/nessnos/KOReader.patches) and
[Page Scrubber](https://github.com/lautaroelkin/page_scrubber.koplugin).
Written with Claude (Anthropic).

## Licence

AGPL-3.0, the same as KOReader. See `LICENSE`.
