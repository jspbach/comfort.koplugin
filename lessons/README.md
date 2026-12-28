# Lessons

Everything Comfort says about type is in this folder, in plain text. You don't need to know Lua, or programming.

| File | What is in it |
|---|---|
| `1-letters.md` to `9-chapters.md` | The settings of the Type tab. The files, and the headings in them, are in the order of the tab. |
| `fix-this-book.md` | Repairs for one badly made book |
| `fonts.md` | Cards for Latin fonts |
| `fonts-chinese-japanese-korean.md`, `fonts-arabic-hebrew.md`, `fonts-southeast-asian.md`, `fonts-indian.md` | Cards for fonts of other scripts |
| `fonts-many-scripts.md` | Noto, IBM Plex, system fonts and other giants |
| `typefaces.md` | What a typeface does, and how to make a page beautiful |
| `typefaces-scripts.md` | How the world's scripts work on a page, and what to set for them |
| `pictures/` | Pictures for the lessons, 1,080 pixels wide or less |

## What a lesson looks like

```
### Contrast `font_gamma` ★

How dark the soft edges of the letters are.

**What to look for.** Washed-out text.

**How to set it.** Small steps, up to about 1.5.
```

- **Contrast** is the name in the tab. Change it, and the tab changes.
- **`font_gamma`** ties the lesson to the setting. Leave it as it is.
- **★** means "show this at first". Everyone can choose their own in *Choose what shows*.
- The rest is ordinary Markdown: paragraphs, **bold**, *italics*, lists and pictures. No tables: KOReader can't show them.

To move a setting, move its whole block. To hide one from everyone, delete its ★.

## What a font card looks like

```
## Thai

> เป็นมนุษย์สุดประเสริฐเลิศคุณค่า

### Sarabun `Sarabun, TH Sarabun New`

<!-- measured: 41 141 38 8.1 3.1 32 -->

The font of Thai official papers.
```

- **Between backticks**: every name the font goes by, in any language, separated by commas. Start with the best known.
  Capitals, spaces, hyphens and *Regular* don't matter, and a name also finds the fonts that begin with it: `Noto Sans`
  finds *Noto Sans Display*. The longest name wins, so *Noto Sans Thai* goes to its own card.
- **`>`** is the line the font is shown with. Under a `##` it holds for the whole group, under a `###` for one card.
- **Get it** says who made the font, if it's free, and where to find it. Link to the maker, never to a copy of a font that isn't free.
- **`measured`** is optional and never shown. It helps to recognise a font whose name nobody knows: x-height, reach, width,
  thick stroke, thin stroke, darkness, as the card's *Measured here* gives them.
- Any file called `fonts-….md` is read, so a new script can have its own.

**Which font is this?** A font without a card gets the nearest ones to choose from: those with a similar name or shape that
have the same letters. If yours was missing, add its name to the right card, and the next reader won't be asked.

## Who wrote it

Every lesson says so at its end, in small print. The first ones say *Generated with Claude*, because they were: checked against
KOReader, but not by a type historian. If you write or rewrite one, sign it, and it carries your name instead:

```
### Sarabun `Sarabun, TH Sarabun New`

<!-- by: Your Name -->
```

## Want to add a description? Send a pull request

1. Open the file on GitHub and tap the pencil.
2. Write. Three short parts are plenty: what it is, what to look for, how to set it.
3. Propose the change. GitHub makes the pull request for you.

You can also [open an issue](https://github.com/jspbach/comfort.koplugin/issues) with your text, and we'll put it in.

**What makes a good one.** Say what a reader sees, not how it works. Use everyday words. Give one clear piece of advice, then the price of it. Don't promise what you haven't tried on a real screen.

**How we write.** Whole sentences, the kind you'd say aloud. One exact detail beats three adjectives. A dry joke is welcome, a second one
isn't. Then read it once more and take out a word. *"Light, warm and narrow, so much fits on a page"* became *"It is light, warm and
narrow, and wastes no paper."*

## When KOReader gets something new

New settings and style tweaks appear in *Choose what shows* by themselves, under **New in KOReader**, with KOReader's own
description. To give one a lesson, add a heading with its id:

- **Style tweak**: the `id` in KOReader's [css_tweaks.lua](https://github.com/koreader/koreader/blob/master/frontend/ui/data/css_tweaks.lua)
- **Bottom panel**: the `name` in [creoptions.lua](https://github.com/koreader/koreader/blob/master/frontend/ui/data/creoptions.lua)
- **Your own `.css` file** in `koreader/styletweaks/`: the file's name, such as `` `drop_caps.css` ``
- **Font**: the name in KOReader's font list, in the `fonts` file of its script

## Your own version, on your device

Copy any file from this folder to `koreader/comfort-lessons/` and change it there. Your lessons replace ours by name, and
updating Comfort doesn't touch them. Reopen the tab to see a change.

## Tricks: more from your font

KOReader reads extra instructions from small `.css` files in `koreader/styletweaks/`. Put one line in a file, restart
KOReader, and it appears as a switch in the Type tab. The font has to have the shapes, and Kerning has to say *best*.

| File | One line in it | What it does |
|---|---|---|
| `slashed_zero.css` | `* { font-variant-numeric: slashed-zero; }` | A line through 0, for code |
| `even_numbers.css` | `* { font-variant-numeric: tabular-nums; }` | Digits of one width, for tables |
| `historical.css` | `* { font-variant-ligatures: historical-ligatures; }` | Joins from old printing |
| `small_caps_headings.css` | `h1, h2 { font-variant-caps: small-caps; }` | Small capitals in headings |

Two files that set the same `font-variant-…` line don't add up: the last one wins. Put both words in one file.
`font-feature-settings` does nothing in KOReader.

## Inventory

Every setting in KOReader's second tab and bottom panel, and where it went.

| In KOReader | Here |
|---|---|
| Bottom panel, all 23 settings | `1-letters`, `2-lines-and-words`, `3-page`, `6-publisher`, `8-other-scripts` |
| Font | `1-letters`, and the list of fonts |
| Typography rules: language, hyphenation, hanging punctuation | `2-lines-and-words` |
| Style tweaks, all of them | All files. Tweaks that exclude each other share one setting. |
| Render style | `6-publisher`, "KOReader's base style" |
| Document settings: reset, save as default | The Looks tab, "Default" |

These stay in KOReader's menu, because they aren't about type or are set once: fonts for font families and fallback fonts,
your own hyphenation rules, obsolete styles, the book-specific tweak, highlighting, page overlap, and zoom for PDFs.

<sub><i>Generated with Claude</i></sub>
