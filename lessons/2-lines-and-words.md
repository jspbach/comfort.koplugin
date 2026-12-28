# Lines and words

## Lines and words

### Line spacing `line_spacing` ★

The gap from one line to the next.

**What to look for.** When it is too tight, your eye lands on the wrong line. When it is too loose, the page turns into stripes.

**How to set it.** Typographers like 120 to 145% of the letter size. KOReader counts from the font's own spacing, so 100 already is what the designer chose. Go up 5 or 10 for long lines or a dark font. Go down a little for a small screen.

**If nothing changes**, the book insists on its own spacing. See *Fix this book*.

### Edges `alignment` ★

**Both edges** makes the left and right side straight, like a printed novel. **Left** leaves the right side ragged, so every space has the same width.

**What to look for.** Wide gaps between words when both edges are straight.

**How to set it.** Both edges, with hyphenation on, for prose. Left for very large text, narrow columns and anything where gaps bother you. Poems keep their own shape either way.

### Hyphenation `hyphenation` ★

Whether a long word may break at the end of a line.

![Without and with hyphenation](pictures/hyphenation.png)

*Above: off. Below: on.*

**What to look for.** Without it, straight edges are paid for with wide gaps between words.

**How to set it.** Always on when both edges are straight. If words break in odd places, the book is using the rules of another language: see *Language*.

### Hanging punctuation `hanging_punctuation` ★

Commas, full stops, hyphens and quotes at the end of a line stand a little outside it.

![Off and on](pictures/hanging.png)

*Left: off. Right: on, and the comma steps outside.*

**What to look for.** Look down the right edge. Small marks are mostly white, so without this the edge looks nibbled. With it, the *letters* line up.

**How to set it.** On for text with straight edges. The marks need some side margin to stand in.

### Word spacing `word_spacing` ★

How wide the space between words is, and how far it may shrink to fit one more word on the line.

**What to look for.** White rivers running down the page mean that it is too wide. Words that touch mean that it is too narrow.

**How to set it.** Start in the middle. Small gives a dark, even page, and suits narrow fonts. Large suits wide fonts and tired eyes. If you set your own numbers in KOReader's panel, none of the three is marked here and your numbers are shown.

### Letter spacing `letter_spacing`

Adds a little air between all letters.

**What to look for.** Letters that seem to stick together, or that swim.

**How to set it.** Leave it alone for most fonts: the designer already chose the space. 2 to 4% can help with small sizes, tired eyes or dyslexia. More than that, and words fall apart into letters.

### Letter stretch `word_expansion`

When a line has too much space, this lets the letters move apart a little so that the gaps between words can be smaller.

**What to look for.** Some lines look s p a c e d next to their neighbours: too much.

**How to set it.** 0 to 5%. A few per cent can't be seen, and they make straight edges calmer.

### Steady lines `lineheight_all_normal_strut_confined` ★

Keeps every line at the same distance, even when one holds a raised note number or a bigger letter.

**What to look for.** One line in a paragraph sits lower than the rest, and there's a note number in it.

**How to set it.** On. If a decorated first letter then touches the line above, turn it off for that book.

### Smaller raised numbers `sub_sup_smaller`

Makes note numbers and chemical formulas small enough not to push lines apart.

**How to set it.** For books full of notes. *Steady lines* solves the same problem without changing the size, so try that first.

### Hyphenate everywhere `hyphenate_all_auto`

Allows hyphens even where the publisher switched them off, except in headings.

**What to look for.** Hyphenation is on, yet this book never breaks a word.

**How to set it.** Fine as a habit for novels. Turn it off for poems, where a broken word damages the line.

### Hyphenation method `hyphenation_method`

Where the breaks come from. **Dictionary** knows the patterns of each language. **Rules** counts letters and guesses. **Soft only** breaks a word only where the publisher put an invisible mark.

**How to set it.** Dictionary. Rules is for languages that have no dictionary. Soft only is for books whose publisher marked every word by hand.

### Soft hyphens `soft_hyphens`

A soft hyphen is an invisible mark that says "this word may break here". This trusts those marks where they exist, and uses the dictionary for the rest.

**How to set it.** On for books with many names or technical words that break in the wrong place. Off otherwise, because looking for them takes time.

### Shortest pieces `hyphenation_pieces`

How many letters must stay before the hyphen, and how many must go to the next line. **2 + 3** allows *re-mind* but never *a-bout*.

**What to look for.** Crumbs of two letters at the start of a line.

**How to set it.** 2 + 3 is common in English books. 3 + 3 is calmer, but gives wider gaps. This counts for all your books.

### Language `text_lang`

Which language's rules the book follows: where words break, which quotation marks may start a line, and some letter shapes.

**What to look for.** Words that break in the wrong place, such as *leg-ends* for *legends*.

**How to set it.** KOReader takes it from the book. If the book is wrong, choose the right one here. It stays with this book and never goes into a look.

### Language of quotations `embedded_langs`

A careful publisher marks a French sentence in an English book as French. This follows those marks, so that the sentence breaks by French rules.

**How to set it.** On. Turn it off if parts of a book are marked with the wrong language.

### Font's own spacing `font_line_height`

Every font says how far apart its lines should be, and some say something odd. This replaces that number, before *Line spacing* is added.

**What to look for.** You switch fonts, and lines jump together or apart although the size is the same.

**How to set it.** Leave it on *Font's* unless you often switch fonts. 1.2 is what many typographers start from.
