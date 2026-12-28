# Contributing to Comfort

Thank you for your interest. Bug reports, corrections, device tests and code are all welcome, and you don't have to be a programmer to help.

## Ways to help

| | |
|---|---|
| **Report a bug** | [Open an issue](https://github.com/jspbach/comfort.koplugin/issues). Please include your device, your KOReader version, Comfort's version (at the bottom of its menu) and any lines in `koreader/crash.log` that start with `Comfort:`. |
| **Improve the texts** | Every lesson and font card is plain Markdown. See [lessons/README.md](lessons/README.md). |
| **Test on your device** | Reports from real e-readers are especially valuable, whether something works or not. |
| **Suggest a feature** | Open an issue first, so that we can discuss whether it fits before you spend time on it. |
| **Write code** | The [roadmap](docs/ROADMAP.md) lists known issues and planned work. [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the plugin is built. |

## What fits

Comfort is deliberately small. The [charter](README.md#the-charter) describes what it promises its readers, and new ideas are measured against it. In
short: a new part should replace a screen or a detour that readers already meet, and existing screens should stay where people know them.

If an idea doesn't fit, that says nothing about the idea. It may make a good plugin of its own.

## Making a change

1. Fork the repository and create a branch from `main`.
2. For a bug, start with a test that shows it. For a feature, add at least one test for each thing it promises.
3. Keep the change focused. Unrelated improvements are easier to review as separate pull requests.
4. Write it so that a stranger can read it: see [Writing readable code](docs/DEVELOPMENT.md#writing-readable-code).
5. Run the checks:

   ```sh
   stylua .                     # formatting
   python3 tools/gate.py        # missing explanations and documentation, untracked settings, broken links
   tests/unit.sh                # fast tests, no screen needed
   tests/run.sh <scenario>      # the part you changed, in a real KOReader
   ```

6. Open a pull request that says what a reader will notice, and add a screenshot if a screen changed. GitHub runs the complete test suite.

## Before you open a pull request

Changes to a reading app can have effects in unexpected places. Please consider:

- **Both editions.** Does it work in the standard edition as well as the Typographer edition?
- **Existing readers.** Does it still work with settings from any earlier version? Does anything move, or does a default change?
- **Stored data.** Are new settings covered by export, uninstall and switching editions? The export format may be extended, but existing fields must
  not be renamed or removed.
- **Robustness.** If KOReader changes, does the part switch itself off and leave KOReader's own screen in place?
- **Performance.** Does it avoid extra page layouts, and any work while someone is reading?
- **Screens.** Does it fit a small screen and landscape, work in black and white, and explain its buttons on a long press?
- **Documentation.** Are the user guide in `wiki/` and `docs/DEVELOPMENT.md` up to date?

## Licence

By contributing, you agree that your work is published under the [AGPL-3.0](LICENSE), like the rest of the project.
