# Data

Readers' data is theirs: this module takes it out, brings it back, and undoes what Comfort did. Changes here deserve the most care, because mistakes can cost
somebody their notes.

| File | What it holds |
|---|---|
| `comfort_export.lua` | Writes a copy of everything the reader made or set. The format is frozen: see `tests/exports/` |
| `comfort_import.lua` | Brings an export back |
| `comfort_uninstall.lua` | Undoes everything, and reports it |
| `comfort_leave.lua` | Offers to clean up after the Typographer edition. Used by the standard edition |
| `comfort_ledger.lua` | Writes down what every type setting was before Comfort changed it |

Colour names come from `marks/`.
