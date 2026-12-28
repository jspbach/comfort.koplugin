# Navigation

| File | What it holds |
|---|---|
| `comfort_bar.lua` | Reading bar, and the row of icons that the contents and the list share with it |
| `comfort_scrub.lua` | Scrubber: pictures of the pages around |
| `comfort_toc.lua` | Contents screen |
| `comfort_search.lua` | Search box and results |
| `comfort_footnote.lua` | Footnote sheet |
| `comfort_pin.lua` | Return button |

The reading bar and the contents open the scrubber. All jumps go through KOReader's `addCurrentLocationToStack`, and that is all the return button listens to.
