---
name: comfort-dev
description: How to change, fix, review or release the KOReader plugin Comfort (comfort.koplugin), from a loose idea to a tested hand-over. Use for any work on its code, lessons, tests, docs or releases, even a one-line fix or an idea that is still only a sentence.
---

# Working on Comfort

One man owns this plugin. He thinks aloud; you turn that into a tested change. No tickets, no boards, no meetings: one Markdown file per
change, and git.

If the repo's own `.claude/skills/comfort-dev/SKILL.md` differs from this text, the repo's wins.

**Read first:** the charter in `README.md`, then `docs/DEVELOPMENT.md` (files, rules, traps, tests) and
`docs/ROADMAP.md` (known bugs, what was put off and why). They decide. This file only says in
which order to work.

## Size

| | What | Path |
|---|---|---|
| **?** | "Is it…", "do we…", "have a look" | Find out, by running it if you can. Answer first, then the evidence. No branch, no file. If something is broken, propose the change |
| **S** | Words, a card, or a bug: something that doesn't do what it was meant to | 1, 4, 5, 6. No stops before the hand-over |
| **M** | Something new or different: a feature, a setting, a layout, a change in stored data | All steps, all gates |
| **L** | More than one screen, or more than about 300 lines | Split into M's first. Agree on the split at gate 1 |

In doubt, take the larger one. Anything that touches stored data, the export format or where a button sits is never S.

## The change file

Copy `docs/changes/TEMPLATE.md` to `docs/changes/<short-name>.md` (S: skip it; wish, cause, test and decisions go into
the hand-over and the commit message). It is the plan, the test list, the record and where the next session picks up. Keep it true: update
**Status** at every step.
An unfinished file on the branch? Continue there.

## Steps

**1. Understand.** Put his words in *Wish* unchanged. Write what you think he means as requirements: `R1`, `R2`…, each something a reader
can see and a test can check. Look in the code before asking; ask only what the code and the charter can't answer, three questions at most,
each with your recommendation. Say what you won't do.
**Gate 1:** he confirms the requirements, the size and what is out.

**2. Design.** The simplest thing that meets every R. For screens: a picture first (a mock-up, or the real screen with sample data), in the
existing look. Say what goes away: a new part has to replace something. Then fill in the **blast radius**: go through every line of the table
in the template and write what is affected or "no", with the grep or the reason that proves it.

**3. Test list.** Before code. At least one case per R, one for the failure, one for each "yes" in the blast radius. Say where each runs: `unit`
(no screen, under a second), `app` (real KOReader, real taps), `eyes` (a screenshot somebody looks at), `Kindle` (only he can).
Then hold the **board**.
**Gate 2:** he approves design, blast radius and test list.

**4. Build, test first.** One case at a time: write it, run it, *see it fail for the right reason*, write the least code that passes, tidy up. A
test that was never red proves nothing. Fixing a bug starts with a test that shows it. Loops:
`tests/unit.sh` · `tests/run.sh <scenario>` · for screens, look at the picture in `$WORK/<scenario>/out/`.

**5. Gap check.** `python3 tools/gate.py` does the counting: tests for every R, docs for every file, traces, the frozen export, links. Then by
hand: read the diff as someone who has never seen it, and run the tests:

- **S:** the scenarios you touched, in both editions, on one KOReader. GitHub runs the rest on the pull request.
- **M:** all of `tools/test.sh` on the oldest and the current KOReader. That is 10 to 15 minutes each, so run it in parts (listed at its top).

Then hold the board again, on the real thing.

**6. Hand over.** What changed for a reader, the pictures, what only he can test on the Kindle, what you left out, the files to commit and a
commit message. **Gate 3:** he looks, and commits.

## Gates

At a gate, stop and show something he can judge in a minute: the requirements, the picture, the result. Not the process.

"Fly solo", "just do it", "skip that": do so, take your own recommendation, and write it under *Decisions*. Stop all the same before anything that
can't be taken back: a change in how data is stored or exported, a button that moves, something removed.

**Something else broken on the way?** Report it with a recommendation, and add it to `docs/ROADMAP.md` with proof. Don't widen the branch.

Practical over perfect. A step that would tell nobody anything can go; say so in one line.

## The board

Five people read the design at step 3 and the result at step 5. Be each in turn, honestly: write only objections, with the place and the
cure. No objection, no line. An objection is met or answered in the file; the owner of the question has the last word on it, and Bách over all.

| Seat | Owns | Asks |
|---|---|---|
| **Business analyst** | The requirements | Is this what he said, or what we'd like to build? Which R has no test? What happens to someone who skipped ten versions? |
| **Senior engineer** | The code | What breaks if KOReader renames this? Can the part fail alone (`K.replace`, `K.try`)? Is there a smaller diff? Can the next person delete it? |
| **UI/UX designer** | The screen | Does anything move that people know? Is the target big enough, the way back clear, all of it on a small screen and sideways? Does a long press explain it? |
| **Knuth** | Cost and truth | How often does it run, and over how many? Is it a layout, a repaint or nothing? Measured, or believed? What is the worst input? |
| **The book lover** | The reading | Would I notice this in the middle of a chapter, and be glad? Is it still quiet? Are the words good enough to be printed? |

For an M that changes stored data, and every release, ask for a fresh reader too: another agent that gets only the diff and the change file.

## Git

- `main` is what people install: always green. Never work on it. `personal` is Bách's own; leave it alone.
- Branch from `main`: `fix/<short-name>`, `feat/<short-name>`, `docs/<short-name>`, `lesson/<short-name>`, `chore/<short-name>`. Same short name as
  the change file. One change, one branch.
- He commits, unless he says otherwise. Hand him commits as he writes them: a capital, a verb, no prefix ("Add a table of contents"). Test and code
  together; a tidy-up apart.
- Never push, merge, tag, publish or rewrite history yourself. Merging goes through a pull request, because that is what runs the tests on GitHub.
- No git here (a copy from a `.tar`)? Work in the copy, and hand over a `.tar` of the repo without `dist/` and `.git/`.

## Release

1. `git fetch --tags; git tag`: the next number, never one that exists. Fixes and lessons raise the last number, a new part the middle one.
2. All open change files are done. Step 5 in full, plus KOReader's development build, plus a fresh reader.
3. `tools/test.sh` updates from every old release. When this one is out, add its tag to that list.
4. Release note: first what moved, if anything did; then what's new; then what's fixed. For readers, not for developers.
5. He tries it on the Kindle, merges, tags. The tag makes a draft release; he publishes it.

## Known ways to get this wrong

- Testing only the source tree. That is the Typographer edition; the normal one lacks files. `tools/test.sh` tests what people install.
- A green test on an ugly screen. Look at the picture.
- A screen that fits today's sample and not the longest list, the longest title or a Paperwhite.
- A new setting nobody told the export, the uninstaller and the edition switch about.
- A check that looks for "nothing left" and quietly skips a place. Plant something there and see it found.
- Something personal of his as everybody's default.
- "Tested" when it was tested on a desktop. Say which.
- A fact about a font, a book or KOReader from memory. Look it up, or say that you didn't.
