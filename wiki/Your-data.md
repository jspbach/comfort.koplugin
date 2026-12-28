# Your data

**Tools → More tools → Comfort → Your data.**

![Leaving, and what you take with you](../screenshots/your-data.jpg)

## Export everything

Makes a folder with today's date in `koreader/comfort-export/`. On a Kindle that is `/mnt/us/koreader/comfort-export/`. Connect the
device and copy it to a computer now and then.

| In it | |
|---|---|
| `books/….html` | A book's highlights in their colours, with notes and bookmarks. Open it in any browser. |
| `books/….txt` | The same and more, as plain text. The one to keep. |
| `settings.txt` | Comfort's settings, your colours, your looks |
| `originals/` | KOReader's own file for each book, as it was |
| `READ ME.txt` | How to read all this without Comfort, and without KOReader |

A highlight looks like this:

```
[highlight 3]
colour: Feeling
colour code: #FF70B8
KOReader colour: purple
chapter: VIII: The Pulpit
page: 60 of 616
date: 2026-12-28 09:24:32
before: There were certain engrafted clerical peculiarities about him, imputable to that
text: adventurous maritime life he had led.
after: When he entered I observed that he carried no umbrella,
note: What I thought of it
start: /body/DocFragment[14]/body/section/p[1]/text().1031
```

It reads every book that has highlights, bookmarks or anything of Comfort's: about a second each for most. A tap stops it. A book that
isn't on the device any more is exported too, without the words around its highlights.

## Bring back an export

Choose one by its date. Highlights, notes and bookmarks are only ever added. **Settings, colour names and the type of your books go back to what the
export says**, even if you changed them since: make a new export first if you want to keep both.

- **Settings, colours and looks** are as they were in the export. A look with a name you already use stays as yours is.
- **Books on this device** get the type and the bookmark colours they had.
- **This book** gets back every highlight, note and bookmark it has lost. For another book, open it and do this again.

It works in another copy or edition of a book too. Comfort looks for the words, and for the words around them. If the same words are in
several places and nothing tells them apart, it leaves the highlight out and says so. It's still in the export.

On a new device, copy the export into `koreader/comfort-export/` and install Comfort. It asks by itself.

## Leave

See [Uninstall](Install-and-fix-problems.md#uninstall).
