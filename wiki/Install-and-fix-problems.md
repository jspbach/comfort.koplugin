# Install and fix problems

## Install or update

1. Download `comfort` or `comfort-typographer` from [Releases](https://github.com/jspbach/comfort.koplugin/releases).
2. Unpack it: the `.zip` into `koreader/plugins/`, the `.tar` into `koreader/`. On a Kindle that is `/mnt/us/koreader/`.
3. Restart KOReader.

Your settings are kept. The very first run turns on KOReader's "Show footnotes in popup".

## Switch editions

Install the other one over it, and restart. That's all.

**To the Typographer edition**: tap **Aa**. It's there.

**Back to Comfort**: the first book you open shows what the Typographer left, and you choose what to put back:

![Back to Comfort](../screenshots/back-to-comfort.jpg)

- **This book** and **other books** get the font, size, spacing and so on that they had before.
- **New books** start with what they used to start with.
- **Looks** are KOReader profiles. Keep them, or delete the ones you made there.

What you changed yourself since, in KOReader's own menus, stays. Your place, highlights and notes are never touched. **Later** puts
it off; you'll find it again under **Tools → More tools → Comfort**. If nothing was changed, you'll see nothing at all.

## Problems

| | |
|---|---|
| **No Comfort in the menu** | It only shows with a book open. Check that the folder isn't nested (`comfort.koplugin/comfort.koplugin`). |
| **"(off: KOReader changed)" beside a part** | That part hit an error, so you have KOReader's own screen. Hold the line for the reason. Restart to try again. |
| **Swipe up opens KOReader's bottom menu** | Start higher than the very edge and nearer the middle, and check **Options → Swipe up from the bottom opens the scrubber**. |
| **The scrubber shows a number instead of a page** | KOReader is still drawing it. |
| **Colours look gray** | Turn on colour rendering in KOReader. On a black-and-white screen, use the names. |
| **Colours are called "Reaction", "Plot" or "Feeling"** | Version 0.0.2 applied these names when updating from 0.0.1. **Highlight colours → Reset all** restores KOReader's names, and removes any you set yourself. |
| **A screen looks like another plugin's** | Two plugins restyle it. Turn off that part here or there. |

If something else goes wrong, `koreader/crash.log` has lines that start with `Comfort:`. Include them, your device and your
KOReader version in the issue.

## Uninstall

**Tools → More tools → Comfort → Your data → Uninstall Comfort.** The same in both editions.

1. **Choose.** A copy of everything first (see [Your data](Your-data.md)). Then, for each thing Comfort changed: put it back, or keep it.
2. **Wait** while it goes through your books. Tapping while it copies stops it, and nothing has changed.
3. **Read the report**: what was put back, what was deleted, and what is left, with its place.
4. **Restart KOReader.**

| It takes away | It never touches |
|---|---|
| The plugin and its settings | Your highlights and their colours |
| Its notes in each book's settings, and in KOReader's safety copies | Your notes and bookmarks |
| Its actions in gestures, keys and profiles | Your place in each book |
| Font, size and so on that it changed, if you haven't changed them since | Fonts and dictionaries you added |

**What can be left:** books on a card that isn't in, lessons you wrote yourself, your copy, and files by others that mention Comfort.
The report names each one. **Updated from version 0.0.2 or older?** Those versions didn't write down whether footnote pop-ups were on before,
so the screen asks you.

**Already deleted the folder?** Your highlights are fine. To clean up the rest, install Comfort again and uninstall it from the menu.
