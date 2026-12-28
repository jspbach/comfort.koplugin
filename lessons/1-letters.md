# Letters

## Letters

### Font `font` ★

The typeface your book is set in. It decides more about how reading feels than any other setting.

**What to look for.** Read a page, then ask yourself what you noticed. If it was the letters, try another font.

**How to set it.** Tap it for the list. Each font has its own i with what it's good at and how to tune it. After a change, set the size again: the same number looks bigger in one font than in another.

### Size `font_size` ★

How big the letters are drawn.

**What to look for.** If you lean in, the letters are too small. If you lose your place on the way back to the left edge, the lines are too long, and bigger letters will cure that too.

**How to set it.** Go up half a step at a time until reading is easy, then stop. Look at the line at the top of this tab: 45 to 75 characters a line reads well.

### Boldness `font_base_weight` ★

How thick the strokes are.

**What to look for.** Pale, greyish text. Many book fonts were drawn for ink that spreads into paper. On a screen nothing spreads, so they come out thinner than their designer meant.

**How to set it.** +½ suits light fonts such as EB Garamond. Sturdy ones such as Literata need nothing. Stop when the holes in **a** and **e** start to close, or when bold words no longer stand out.

**Good to know.** If the font is a variable one, KOReader uses the real weights drawn by the designer. Otherwise it thickens the strokes itself, which is fine for small steps.

### Contrast `font_gamma` ★

How dark the soft edges of the letters are. It doesn't change their shape.

![Three contrasts](pictures/contrast.png)

*From top to bottom: 1.0, 1.45 and 4.0.*

**What to look for.** Washed-out text. Letters have grey pixels along their edges to look smooth, and a light font is mostly edge.

**How to set it.** Set boldness first. Then add contrast in small steps, up to about 1.5. Beyond that, curves turn jagged. The page doesn't have to be laid out again, so try it freely.

### Ligatures `ligatures` ★

Letters drawn as one shape because they would bump into each other, such as **fi**, **fl** and **ff**.

![Rare ligatures](pictures/ligatures.png)

**None** draws every letter apart. **Normal** joins what the font's designer wanted joined everywhere. **Rare too** adds the old ones, such as **st**, **ct** and **Th**, if the font has them. EB Garamond does.

**What to look for.** With *Rare too*, the page has either charm or a distraction. You will know which.

**How to set it.** Normal for almost everything. Rare for old books and poetry, until you catch yourself reading the ligatures instead of the words. None is for learners and for some monospace text.

**Good to know.** The font has to have them, and Kerning has to say *best*.

### Numbers `numbers`

Two kinds of digits. **Old-style** ones go up and down like small letters: they disappear into a sentence. **Lining** ones are all as tall as capitals: they stand in line.

**What to look for.** Years such as 1846 that shout in the middle of a paragraph.

**How to set it.** Old-style for novels and essays. Lining for tables, prices and science. *Font's* leaves it to the designer. Nothing changes if the font only has one kind.

### Kerning `font_kerning`

How letters are fitted together. In **AV** or **To**, equal spaces would leave a hole, so a good font says which pairs to pull closer.

**Best** reads all of the font's instructions: spacing, ligatures, and shapes that fit their neighbours. **Good** keeps the spacing and drops the ligatures. **Fast** knows simple pairs only. **Off** places letters like bricks.

**How to set it.** Best. It's also KOReader's default. Choose Good or Fast only if a very long book turns pages slowly.

### Hinting `font_hinting`

Nudging letters so that their stems land on whole pixels.

**What to look for.** Uneven stems: one **l** thick, the next one thin. That is what hinting repairs. In return, letters lose a little of their own shape.

**How to set it.** On a sharp screen (300 dots per inch) try *off* or *auto* and keep what you like: the difference is small. On an old, coarse screen *auto* usually helps. *Native* uses the instructions inside the font, and is only as good as they are.
