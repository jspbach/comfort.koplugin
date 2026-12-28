# Source

All of Comfort's code. Only what KOReader looks for by name, `main.lua` and `_meta.lua`, is outside this folder. The texts about type are in
[`lessons/`](../lessons/README.md), because they are for writers, not for programmers.

| Folder | What it is |
|---|---|
| [`config/`](config/README.md) | Which edition this is, and the texts of the help bubbles |
| [`shared/`](shared/README.md) | The kit: settings, safety, sizes, and the building blocks of every screen |
| [`utils/`](utils/README.md) | Helpers without a screen of their own |
| [`modules/`](modules/README.md) | What readers see, one folder for each subject |
| `icons/` | The pictures on the buttons. `Kit.icon("search", 20)` draws `icons/search.svg` |

**What may use what.** Modules use `shared/`, `utils/` and `config/`. A module may use another one; its README says which.

**Finding a file from code:** `require("src/shared/comfort_kit")`, always with the whole path from the plugin's folder.

**Why every name starts with `comfort_`:** KOReader keeps the files of all plugins in one common list, by path. Two plugins with a `src/shared/kit.lua` would get
each other's. The prefix rules that out.
