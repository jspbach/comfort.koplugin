# About type

## What a typeface does

**The kinds.** *Serif* letters have small feet. In the old style, such as Garamond, they are soft and lean a little, as handwriting does. In the modern style, such as Bodoni, they are sharp, and thick is set against thin. *Slab* serifs, such as Bitter, stand on blocks and suit weak screens. *Sans* letters have no feet. They are calm, clear and a little cool.

**What changes your reading.** It is seldom the feet. Studies find little difference between serif and sans. Three other things count for more:

- **How tall the small letters are.** At the same size, Noto Serif's are about a third taller than EB Garamond's. So the page looks bigger and holds fewer words.
- **How dark it is.** E-ink isn't as black as ink on paper, so thin strokes fade first.
- **How wide it is.** A wide font puts fewer words on a line, and leaves bigger gaps when both edges are straight.

**A family** is one design in several weights and an italic. A real italic is drawn by itself: look at its **a** and **f**. If a font has none, KOReader slants the upright one.

**What the font itself can do.** A good font carries instructions. A program called HarfBuzz reads them for KOReader, if *Kerning* says *best*:

- **kern**: pulls pairs such as AV and To together. *On.*
- **liga**: joins fi, fl and ff. *On.*
- **calt**: picks shapes that fit their neighbours, as in handwriting fonts. *On.*
- **locl**: draws letters the way your language likes them. *On, if the language is right.*
- **mark**: puts accents where they belong. *On.*
- **dlig**: rare joins such as st, ct and Th. *Your choice: Ligatures.*
- **onum, lnum**: old-style or lining digits. *Your choice: Numbers.*
- **smcp**: real small capitals. *When the book asks for them.*
- **ss01 to ss20, swsh, salt**: other shapes for some letters. *Not reachable:* KOReader ignores the setting for them. That's why people make their own versions of fonts.

**How to choose.** Pick a light font for novels and a sturdy one for tired evenings, and get to know them. Two will do for years.

## Words for what you feel

You often know that a page is wrong before you know why. Find the feeling here, then its name, then the cure.

- **"This feels small."** A low *x-height*. The number says 18, but the small letters are short. *Go up 2 to 4 sizes, or choose a taller font.*
- **"This is big. It shouts."** A tall *x-height* and wide letters. *Go down a size. Give the lines more room.*
- **"This feels grey."** Light *colour*: too little ink for the space. *Boldness +½, then contrast.*
- **"This is thin on the page."** Thin strokes, or sharp *stroke contrast*: the thin parts vanish on the screen. *Boldness +½, or a font with even strokes.*
- **"This is heavy. It's black."** Dark *colour*. *More line spacing, or less boldness.*
- **"This feels airy."** Long *extenders*, a low x-height, or loose spacing: white between the lines. *Lovely for poems. For a novel, take a little line spacing away.*
- **"This is crowded."** Letters and lines close together, closed shapes. *More line spacing, wider margins.*
- **"It flies high and low."** Long *ascenders* and *descenders*. *Elegant. Don't squeeze the lines, or they touch.*
- **"This is sturdy."** Low stroke contrast, strong serifs, tall x-height. *Good for weak screens and tired eyes.*
- **"It sparkles. It dazzles."** Sharp contrast between thick and thin. *Fine on a sharp screen in short doses.*
- **"I keep mixing up letters."** Closed *apertures*, or shapes too alike: **I l 1**, **rn m**. *Choose a humanist font.*
- **"My eye stumbles."** Gaps between words, uneven edges. *Hyphenation, tighter word spacing.*
- **"I lose my line."** Lines too long, or too close. *More margin, or more line spacing.*
- **"It feels old." "It feels cold."** A slanted axis and the shapes of a pen feel old and warm. An upright axis and straight lines feel modern and cool.
- **"This isn't made for me."** That settles it. Eyes differ, and so does taste, and no study can overrule yours.

## The anatomy, for the nerds

**x-height** is how tall a small **x** is, compared with the size. Around 40% is low, around 53% is tall. It decides how big a font *looks*, because most letters in a sentence are only that tall. Learn this number first. It is why 18 in one font isn't 18 in another.

**Ascenders** are the parts that rise above it, in **b d h k l**. **Descenders** are the parts that hang below, in **g p q y**. Together they are the *extenders*, or *reach* on the font cards. Nobody speaks of a "y-height", but this is what you would mean by it. Long extenders give words a clear outline, and they need room between the lines.

**Width** is how much space an average letter takes. It decides how many characters fit on a line, so also your margins. A narrow font at a bigger size can hold as much as a wide one at a smaller size.

**Stroke contrast** is the difference between the thick and the thin parts of a letter. Look at an **o**. It comes from the broad pen, and later from the engraver's needle. High contrast looks bright on paper and breaks on weak screens.

**Colour** has nothing to do with colour. Half close your eyes: it is how grey the paragraph looks. In good type the grey is even, without dark spots or holes.

**Axis** is the direction in which an **o** leans. Slanted means a pen was held there. Upright means a drawing board.

**Aperture** is the opening of **c**, **e**, **s** and **a**. Open ones stay readable when small or blurred.

**Counters** are the white inside the letters, and they matter as much as the black. If boldness begins to close them, you have gone too far.

**Serifs** come in kinds: *bracketed* ones flow into the stroke, *hairline* ones are thin lines, *slabs* are blocks, *wedges* are triangles.

**Optical size.** Metal type was cut again for every size: small ones came out sturdier, wider and more open. Some new fonts do this again. The rest are a compromise.

**Variable font.** An ordinary font file holds one weight: regular in one file, bold in another. A variable font holds the whole range in a single file, with every step between, and sometimes a range of widths or optical sizes too. For you it means that *Boldness* can ask for a real, slightly heavier drawing instead of thickening the strokes, which clogs small holes. If you can choose, take the variable one. Its file name often has `[wght]` or *Variable* in it.

**A short history.**

- **1470s, Venice.** *Humanist*: the pen is still visible. Slanted **e**.
- **1500s, Paris.** *Old style* or *Garalde*: Garamond, Granjon. Four hundred years of books.
- **1750s, Birmingham.** *Transitional*: Baskerville. Sharper, more upright.
- **1790s, Parma and Paris.** *Modern*: Bodoni, Didot. Hairlines, straight axis.
- **1810s, London.** Posters: *slabs*, and soon the first *sans*.
- **1920s, Germany.** *Geometric* sans: Futura.
- **1950s, Switzerland.** *Neo-grotesque*: Helvetica.
- **1990s, on screen.** Georgia and Verdana: drawn from pixels.
- **2010s, on e-ink.** Bookerly, Literata: books again.

**Measured here.** Every font card has numbers from your own device, also for fonts that nobody has written about. Comfort draws a few letters and counts the ink. *Reach* is ascender plus descender, compared with the x-height. *Darkness* is the share of a line's height, from the top of **x** to its foot, that would be black if you poured all the ink of the line into it.

## Make a page beautiful

Change one thing at a time, in this order, and stop when it's good:

1. **Font.** For the mood of the book.
2. **Size.** Until reading is easy.
3. **Side margins.** Until a line has 45 to 75 characters.
4. **Line spacing.** Until your eye finds the next line by itself.
5. **Boldness, then contrast.** Until the text is black, not grey.
6. **Edges, with hyphenation.** Straight for prose.
7. **Hanging punctuation.** For a clean right edge.

Then save it as a look, and leave it alone. Good type is type you no longer see.

## Add a font

**Comfort contains no fonts.** It tells you about the ones you have, and where to get others: see *Get it* on each card.

1. Download the font on a computer. From Google Fonts you get a `.zip`.
2. Take the `.ttf` or `.otf` files out of it. You need Regular, Italic, Bold and Bold Italic. A *variable* font is one or two files, and
   those are all you need.
3. Copy them to `koreader/fonts/` on your device. On a Kindle that is `/mnt/us/koreader/fonts/`.
4. Restart KOReader. The font is in the list, and its card comes with it.

**Free or not?** Most fonts on Google Fonts have the *SIL Open Font License*: use them, copy them, pass them on. A font that came with
your computer or your Kindle is paid for by its maker. It isn't yours to share.
