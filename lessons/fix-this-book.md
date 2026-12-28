# Fix this book

These stay in one book and never go into a look. Each is named after what you see.

## Fix this book

### The text is grey `pure_black_and_white`

Makes all text black and removes backgrounds. Pictures stay as they are.

**Why it happens.** Some publishers set text in dark grey, which looks soft on a phone and weak on e-ink.

**The price.** Coloured headings and shaded boxes go too.

### The text is too small or too big `font_size_most_reset`

The main text takes your size. Headings keep theirs.

**Why it happens.** A web habit: the whole book is set to "small", or to 85%.

**The price.** Letters and quotations that were set small on purpose grow with the rest.

### It ignores my font `font_family_all_inherit`

Everything takes your font, except code.

**Why it happens.** The publisher named a font on every paragraph instead of only on titles.

**The price.** Decorated titles lose their font as well. Headings are usually still bigger, so the book stays readable.

### It ignores my line spacing `lineheight_all_inherit`

Drops the publisher's spacing between lines, so that yours counts.

**Why it happens.** Many conversion programs write a fixed spacing into every paragraph.

**The price.** Titles of two lines may sit a little loose.

### The margins are too wide `margin_body_0`

Drops the margins the publisher put around the whole page. Quotations stay indented.

**Good to know.** Some books put them somewhere else, and then this does nothing.

### Some lines have big gaps `line_break_cre_loose`

Lets a line break where the publisher asked it not to.

**Why it happens.** An invisible glue keeps "Mr." and "Darcy" together. Some books glue far too much.

**The price.** A name may now be split over two lines.

### There are blank pages around chapters `blank_pages`

Chapters follow each other without starting a new page.

**Why it happens.** Two rules ask for a new page at the same place, one at the end of a chapter and one at the start of the next.

**The price.** A chapter may now begin halfway down a page.

### Code runs off the page `comfort_wrap_code`

Breaks long lines of code instead of cutting them off.

**The price.** In Python and poetry set as code, a broken line can look like a new one.
