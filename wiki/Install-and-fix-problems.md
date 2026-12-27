# Install and fix problems

## Install or update

1. Download the repository and name the folder exactly `comfort.koplugin`.
2. Copy it into `koreader/plugins/`, replacing the old one. On a Kindle that is `/mnt/us/koreader/plugins/`.
3. Restart KOReader.

Your settings are kept. The first run turns on KOReader's "Show footnotes in popup".

## Problems

| | |
|---|---|
| **No Comfort in the menu** | It only shows with a book open. Check that the folder isn't nested (`comfort.koplugin/comfort.koplugin`). |
| **"(off: KOReader changed)" beside a part** | That part hit an error, so you have KOReader's own screen. Hold the line for the reason. Restart to try again. |
| **Swipe up opens KOReader's bottom menu** | Start higher than the very edge and nearer the middle, and check **Options → Swipe up from the bottom opens the scrubber**. |
| **The scrubber shows a number instead of a page** | KOReader is still drawing it. |
| **Colours look gray** | Turn on colour rendering in KOReader. On a black-and-white screen, use the names. |
| **A screen looks like another plugin's** | Two plugins restyle it. Turn off that part here or there. |

If something else goes wrong, `koreader/crash.log` has lines that start with `Comfort:`. Include them, your device and your
KOReader version in the issue.

## Uninstall

Delete `koreader/plugins/comfort.koplugin`. Highlights, notes and bookmarks stay. Bookmarks go back to the folded corner.
