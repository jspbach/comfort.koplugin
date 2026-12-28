# Shared

| File | What it holds |
|---|---|
| `comfort_kit.lua` | The kit. Everything else uses it as `Kit` |

The kit does four things for every part of Comfort:

- **Settings:** `Kit.get`, `Kit.set`, and `Kit.on` for the switch of a part.
- **Safety:** `Kit.needs`, `Kit.replace` and `Kit.try`. If KOReader changes something a part relies on, that part switches itself off and reading goes on.
- **Sizes:** `Kit.scale` turns a design size into pixels for this screen.
- **Building blocks:** text, icons, buttons, rows, cards and the help bubble.

A new block belongs here once two modules need it.
