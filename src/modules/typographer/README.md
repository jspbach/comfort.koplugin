# Typographer

Looks, type settings, lessons and font cards. `tools/build.sh` leaves this folder out of the standard edition, so nothing outside it may need it: ask
`Kit.typographer` first.

| File | What it holds |
|---|---|
| `comfort_type.lua` | The window and its pages |
| `comfort_rows.lua` | The painted list those pages are made of |
| `comfort_controls.lua` | Every type setting of KOReader behind one face. No screens |
| `comfort_looks.lua` | Looks, and which one a book wears. No screens |
| `comfort_lessons.lua` | Reads [`lessons/`](../../../lessons/README.md), where all the texts are |
| `comfort_measure.lua` | Measures a font |

Every change to a type setting goes through `comfort_ledger.lua` in `data/`, so that it can be undone.
