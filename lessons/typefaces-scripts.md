# About type: the world's scripts

## Chinese, Japanese and Korean

**Every character fills the same square.** That makes a line easy to count, and 20 to 35 characters read well.

**Four styles, one idea.** *Song* or *Ming* (明, 宋, 明朝, 명조) is the serif: thin horizontals, thick verticals. *Hei* or *Gothic* (黑, ゴシック, 고딕) is the sans. *Kai* (楷) is careful handwriting. *FangSong* (仿宋) is between Song and Kai.

**What to change here:**

- **Line spacing**: 120 to 150. The squares are full, so the lines need more air than in English.
- **Boldness**: +½ or more for Song, or the thin horizontals vanish.
- **Language**: it decides the shapes. 直, 骨 and 今 are drawn differently in China, Taiwan, Japan and Korea, under the same code.
- **Between paragraphs**: Indent. Chinese books move the first line in by two characters, Japanese and Korean by one.
- **Whole characters** (in *Choose what shows*, *Other scripts*): makes the columns line up.

**There is no hyphen and no italic.** Emphasis is a dot beside each character, or another font.

## Arabic, Persian, Urdu and Hebrew

**Letters join, and change with their neighbours.** That needs *Kerning: Best*. With anything less, words can fall apart.

**Styles.** *Naskh* is the hand of books. *Nastaliq* hangs from right to left and belongs to Urdu and to Persian poetry. *Kufi* is square and old, today for titles.

**What to change here:**

- **Size**: go up 2 or 3. The letters are small so that marks fit above and below.
- **Line spacing**: 110 to 120. Nastaliq fonts bring their own height.
- **Letter spacing**: always 0. It would cut the joins.
- **Hyphenation**: doesn't exist. A calligrapher stretches a letter instead; KOReader widens the spaces.
- If the page starts at the wrong side, see *Right-to-left book* in *Choose what shows*.

**Persian and Urdu aren't Arabic.** They have more letters, and other digits: ۴ ۵ ۶ against ٤ ٥ ٦. Choose a font that says it knows them.

## Thai, Lao, Khmer and Burmese

**No spaces between words.** A space ends a sentence or a phrase. A typesetter reads the words and breaks the line between them. KOReader can't do that yet, and breaks only at spaces. So:

- **Edges: Left.** This is the one that matters. With both edges straight, two words stand at the two ends of a line.
- A line may be short, and a very long phrase may be cut inside a word. That's not the font's fault.
- Some books hide invisible breaks between words. Those look right.

**Marks above and below.** Vowels and tones stack up to four levels high. Give the lines room: 110 to 120, unless the font brings its own.

**Sizes don't compare.** Older Thai fonts are drawn very small. Go by your eyes, not the number.

**If letters look scrambled**, the book may use an old code. In Burmese that is *Zawgyi*, in Lao old *Saysettha* files. Convert the book rather than hunting for a font.

## The scripts of India and Sri Lanka

**Letters combine.** Two or three consonants melt into one shape, and vowels stand before, above, below or after. The font holds the rules, and *Kerning: Best* reads them. If you see a small slanted stroke under letters where a joined shape should be, the font lacks that shape.

**What to change here:**

- **Size**: 1 or 2 up. The letters carry more detail than Latin ones.
- **Line spacing**: 110 to 120, so that signs don't touch.
- **Letter spacing**: always 0 for Devanagari, Bengali and Gurmukhi. It breaks the line on top.
- **Edges: Left** for Tamil and Malayalam, whose words are long.

**Fonts that aren't Unicode.** Kruti Dev, SutonnyMJ, Bamini, AnmolLipi, FM Abhaya and ML-TT fonts draw Indian letters in the place of English ones. They only work with files made for them. With a modern book you'll see nonsense, and the other way round.

## Fonts that do everything

**No font has every letter.** A font file holds at most 65,535 shapes, and Unicode has more than twice as many characters.

**What looks like one font is a team.** When your font lacks a letter, KOReader takes it from a *fallback* font. Choose yours in KOReader's menu: **Fonts → Font settings** opens it. Hold a font there to make it the fallback.

**A good team**: the font you love for your own language, and a Noto font for each other script you meet. The *Noto Sans CJK* that comes with KOReader already covers Chinese, Japanese and Korean.

**An empty box** (tofu) or a question mark means that nobody in the team has the letter.
