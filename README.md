# Comfort for KOReader

Quieter in-book screens for KOReader. Six parts, each with its own switch.

![Highlights and notes](screenshots/highlights-and-notes.jpg)
![Footnotes, return button and search](screenshots/footnotes-return-search.jpg)
![Bookmarks](screenshots/bookmarks.jpg)

- **Footnote sheet:** a bottom sheet in your book font, with a "Go to note" button.
- **Return button:** the first jump pins your place. It stays through more jumps, font changes and closing the book, until you use or dismiss it.
- **Highlight bar:** four colours and a few icons beside the selected text.
- **Note editor:** the passage stays in view while you write.
- **Search:** tap the magnifier to open the box; hold it for KOReader's list. Whole words by default.
- **Coloured bookmarks:** a flag in the side margin instead of the folded corner.

## Install

1. Download this repository and name the folder exactly `comfort.koplugin`.
2. Copy it into `koreader/plugins/` on your device.
3. Restart KOReader.

Switches: Tools → More tools → Comfort.
To uninstall, delete the folder. Highlights and notes are stored in KOReader's own format.

The first run turns on KOReader's "Show footnotes in popup" setting.
If notes also appear at the bottom of the page, turn off Style tweaks → In-page footnotes.

## Compatibility

Tested in desktop KOReader 2026.03 and 2026.07.1, touch input only.

This plugin replaces some of KOReader's internal functions, so an update can break a part of it.
Each part then switches itself off and KOReader's own screen is used. The Comfort menu shows which.

Other plugins that restyle the same screens, such as Page Scrubber, can clash: use one or the other per screen.

## Known limits

- The four colours are fixed: yellow, orange, purple and cyan. Edit `K.colors` in `comfort_kit.lua` to change them.
- Bookmark colours don't appear in KOReader's bookmark list.
- Searching for one- or two-letter words can be slow.

## Credits

Some code is adapted from [KOReader](https://github.com/koreader/koreader).
Ideas came from [xusoo](https://github.com/xusoo/KOReader.patches), [koma52](https://github.com/koma52/koreader.patches)
and [nessnos](https://github.com/nessnos/KOReader.patches).
Written with Claude (Anthropic).

## Licence

AGPL-3.0, the same as KOReader. See `LICENSE`.
