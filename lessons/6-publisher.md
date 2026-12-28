# The publisher's design

## The publisher's design

### Publisher's fonts `embedded_fonts` ★

Uses fonts that come inside the book, for titles, letters, maps or the whole text.

**What to look for.** The main text ignores the font you chose. That's a publisher who set a font on everything.

**How to set it.** On. If only the main text is wrong, use *Fix this book* first: it keeps decorated titles in more cases than switching all fonts off.

### Publisher's styles `embedded_css`

The whole design of the book: sizes, spacing, indents, centring.

**How to set it.** On. Without it, poems, letters and headings lose their shape. It's the last thing to try with a broken book, not the first.

### KOReader's base style `stylesheet`

What fills in where the publisher says nothing.

**Book** gives plain paragraphs an indent and straight edges, like a novel. **Web** gives them what a browser would.

**What to look for.** With Book: titles or ornaments that sit slightly to the right, because they got an indent nobody asked for.

**How to set it.** Book. Try Web for a modern, carefully styled book that looks a little off.

### Ignore all sizes `font_size_all_inherit`

Makes *everything* the same size, headings too.

**The price.** Titles, small capitals and quotations set small lose their meaning. *Fix this book: the text is too small or too big* only touches the main text, so use that first.

### Ignore old font tags `font_no_presentational_hints`

Books from the early web put fonts and colours inside the text. This ignores them.

### Ignore all side margins `margin_horizontal_all_0`

Removes the publisher's space at the left and right of *everything*.

**The price.** Quotations, letters and verse lose their indent. For margins that are too wide, use *Fix this book* first.

### Ignore all side padding `padding_horizontal_all_0`

The same, for inner space. Publishers use margins and padding for the same things, so some books need both.

### Paragraphs: no side margins `paragraph_no_horizontal_margin`

Removes side margins from paragraphs only. Milder than *Ignore all side margins*, but quotations may still move.

### Paragraphs: no side padding `paragraph_no_horizontal_padding`

The same, for inner space.

### Ignore all gaps `margin_vertical_all_0`

Removes the publisher's space above and below *everything*.

**The price.** Headings stick to the text, and scene breaks disappear. A missing scene break can confuse a story.

### Ignore all inner gaps `padding_vertical_all_0`

The same, for inner space.

### Paragraphs: no gaps `paragraph_no_vertical_margin`

Removes the space between paragraphs only.

**The price.** Some books make their scene breaks this way. *Between paragraphs: Indent* does the same job and adds the indent you then need.

### Paragraphs: no inner gaps `paragraph_no_vertical_padding`

The same, for inner space.

### No added ornaments `no_pseudo_element_before_after`

Hides what the publisher's style adds around text, such as small ornaments or quotation marks.

**The price.** Sometimes those marks carry meaning, for example the dash before a line of dialogue.

### No large first letters `no_pseudo_element_first_letter`

Ignores special styling of the first letter of a chapter.

**What to look for.** A big first letter that overlaps the text or floats alone.

**The price.** It also removes the good ones, in the whole book.

### No special first lines `no_pseudo_element_first_line`

Ignores special styling of the first line of a chapter, such as small capitals.
