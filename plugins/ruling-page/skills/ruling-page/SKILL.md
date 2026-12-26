---
name: ruling-page
description: Use when you need the person you're working with to rule on a COMPLICATED decision (several decisions at once, or options with trade-offs that need explaining), or when asks from several threads need one answer. Builds a clickable one-file HTML ruling page with your recommendation pre-selected on every card and a "Copy my answers" button, instead of asking them to read a markdown file or a long chat message. Simple yes/no decisions stay in chat.
---
<!-- SOURCE-REVISION 42abc60a -->

# Ruling page

Complicated decisions go to the person as a page they click through, never as a document they have
to read ("see the table in plan.md", "answer K1 to K10 at the top of the spec"). Simple decisions stay
in chat: an HTML page for a yes/no is noise.

**Simple or complicated?** One yes/no, or a pick between two options whose difference fits on one
line: ask in chat, with your recommendation and a one-line why. Several decisions, or options with
real trade-offs: build a page.

**A question about changing how something works shows the problem first**, with a live example or a screenshot.
Before the options, the page says what is broken, how, and when it happens (which cases, how many), with a link to a
live example the person can open and exactly where to look, or an annotated screenshot (sensitive data masked). Each
option then shows what would change as a picture. This holds in chat too: a change question with no example or
screenshot is not sent, because without one the person can only guess.

**A design decision shows each option as a picture**, even a two-way pick that would otherwise stay in chat: a page
with a frame or screenshot per option (the card's `frames`, step 2; a `data:` URI in the Claude app, where there is
no folder beside the page), each annotated to mark what differs between the options, or a clickable mock. Never offer
visual options in words alone. The page enforces this: a card marked `design: true` with no usable picture is
refused (see `design` below).

## Build it

1. Copy `references/template.html` next to the record the decisions belong to (the plan, spec or
   status folder; a private one when a client or third party can read that folder), named for what it rules on, for example `2026-10-02-pricing-rulings.html`.
   **In the Claude app**, where there is no local folder, fill the template and show it as an HTML
   artifact instead; the rest of this skill is the same.
2. In the data script, replace `RULER`, `BRIEF` and `D` (keep the `svg` helper above `D` if your
   frames use inline SVG), and the `<h1>`; the sample shows each kind of card once. JSON-encode pasted
   values inside the data `<script>` and replace literal `<` in the encoded output with `\u003C` (so
   `</script>` in pasted text cannot break out of the script element); HTML-escape text inserted into
   `<h1>`. The renderer displays every card text field literally.
   - `RULER`: the name of whoever rules. It heads Copy my answers; leave it empty and the heading is
     just "Rulings:".
   - `BRIEF` (optional): `{date, lede, body, decided: [[title, detail], ...], source: [label, href]}`:
     the line under the title, the background, the choices already made (folded, with one note box),
     and a link to the full report.
   - `RULING_BRIDGE` (optional, leave it out unless you need it): `{origin, id}`, only when a host page
     embeds the ruling page in a frame and collects the answers. Answers are posted to that exact
     origin, never to `*`.

   Fields per card:
   - `id`: short, stable and unique (`K1`, `D3`). Answers are saved under it, so never renumber a card
     they may already have answered. Answers are saved by option position: on such a card, add options
     only at the end, and give a changed question a new id (`D3b`). A repeated id is left out with a
     console error.
   - `short` (optional): the label the rail, the card head and the progress bar show, for a long `id` such as a
     tracker key (`pricing-2026-K1` shows as `K1`). Answers stay saved and copied under `id`. It is for
     cards only (a part shows its own `id`); keep each `short` unique on the page.
   - `group` (optional): a section heading, for example one per workstream.
   - `title`, `q`: plain words, one sentence for the question. No codes, lane names or jargon they
     would have to look up.
   - `opts`: `[["label", "what this does in practice, in one line", "downside (optional)"], ...]`.
   - `pick`: the index of your recommendation. It is pre-selected, drawn dashed until they confirm it.
   - `why`: one or two sentences. `flip` (optional): what would change your pick.
   - `ev`: the evidence in plain words. A file path or ticket id may follow as reference only, never
     as something they must open.
   - `text` (optional): when the card approves something going out (an email, a comment, a reply), the
     exact words, so they never have to open a file to see them. Shown collapsed under the question;
     `textLabel` renames the toggle and `textOpen: true` shows it open. Whenever the pick sends the
     words, set both `text` and `textOpen: true`, so they are on screen when the pick is accepted.
   - `frames` (optional): `[{src, cap}, ...]`, pictures of what each option looks like (design frames,
     screenshots). Thumbnails sit under the question and enlarge on click, with arrow keys between them.
     `src` is a `data:image/...` URI (keeps the file self-contained) or a plain relative path beside the
     page; anything else is dropped. Use it whenever the options are visual.
   - `design` (optional): `true` on a card that decides how something looks. It needs at least one usable picture
     in `frames`: a `data:image/` address with at least one character after its comma that is not whitespace, or a
     relative path that does not start with `#` or `?`. Without one the card is not drawn as a card: it shows its id,
     title and a line saying it has no pictures yet, with no answer controls. It is left out of the tally, the rail
     and Copy my answers, which ends with a `Needs pictures, not answerable yet:` line naming it, and the console
     logs one error naming it, so step 3's check fails until you add a picture. A design card's pictures load at
     once, and a card whose pictures fail to load logs one console error naming it, however many of them fail. The
     picture rule holds for every card: a picture whose `src` is a `data:image/` address with no payload, or starts
     with `#` or `?`, is not drawn, with or without `design`. A card's status and its Clear button go by the parts
     the page draws now, so an answer or note saved for a part it no longer draws is kept and ignored. In the
     open-questions page the flag belongs on a branch, never on a thread: a thread that carries it logs one console
     error and is drawn as usual.
   - `link` (optional): `["label", "href"]`, or a list of such pairs: links under the question, each opening
     in a new tab. The href goes through the same check as `BRIEF.source`; one it rejects is left out with a
     console error.
   - Also optional: `chip` (a short flag beside the title, "Can wait"); `context` (background: a blank
     line between paragraphs, `- ` bullets, `**bold**`); `multi: true` ("choose any"; `pick` becomes a
     list of indexes); `input: "text"` with `placeholder` (a typed answer instead of options); `parts:
     [{id, q, opts, pick, why, flip, multi, input, placeholder}]` (several questions on one card; give
     each part a stable id like `K1a`, as answers are saved under it and a missing id is taken from the
     part's position).
3. Check it before they see it. With a shell and a headless browser (for example `agent-browser`):
   open the file, then check that the number of `.tp-card` elements equals the number of cards in `D`,
   that the page and console show no errors, and that `rulingText()` (the text Copy my answers would
   copy) starts `Rulings (<RULER>): 0 of <N> answered` (`Rulings: 0 of <N>` with no `RULER`), with every
   card id after a line break. Also verify that every visual option has a loaded, annotated picture (or is visible in a working clickable mock, with at least one usable preview in `frames` so a `design: true` card renders). The `0 of` holds in a fresh browser session; a page reopened where answers were
   already saved (a page given a new state at the same path) shows the saved count instead. Copy any picture files with the page, at the same relative paths. With
   a shell but no browser, the extracted scripts must at least pass `node --check`. Without a shell,
   read the data through once for unbalanced quotes and brackets.
4. Show it. Follow any workspace page-delivery rules; for a direct local handoff, open the file (`open "<file>.html"` on macOS, `xdg-open "<file>.html"` in a Linux desktop session, `start "" "<file>.html"` in Windows Command Prompt; if opening is unavailable, give the full path when the reader can access that filesystem, or otherwise deliver via the workspace route, attach the self-contained HTML, or share a readable link) and lead your message with one line: the page is open (or where it is), and how many cards.
   In the Claude app, the artifact or standalone `.html` download is the page; say so in one line above it.

## One card per decision

- The question in one sentence.
- What each option does in practice, not what it is called.
- Your recommendation pre-selected, with one line of why.
- The evidence behind it in plain words.
- Answerable in seconds: a pre-selected pick, the alternatives as buttons, and a note box for
  their own words.

Several decisions, or asks from several threads, go on one page, not one page each.

## When the page no longer needs answers
Both templates ship with `const STATE = {status: "live"};` in the data script: keep it, and the page opens with a
"This needs you" banner (coral, "!") above the title. Once they have answered, or another page takes over, replace
that line; the page is never deleted or moved. Every field is needed except `why`, `answers_in` and the `_title`s:
- `const STATE = {status: "replaced", replaced_by: "../2026-11-12-new/rulings.html", replaced_by_title: "the new rulings", replaced_on: "12 Nov 2026", why: "One line on why."};`
- `const STATE = {status: "answered", answered_on: "12 Nov 2026", answers_in: "plan.html#rulings", answers_in_title: "the plan", why: "One line."};`

Write every field as `name: "value"`, as here; a bare name (`why,`) is a script error that stops the page drawing
its cards. Dates read like `12 Nov 2026`. Leave `answers_in` out when the answers are recorded only in markdown (a
`plan.md`); never link the `.md`.

The banner then reads "Nothing for you to answer here" with the link and date, the instructions, tally, Accept all
picks, the notes and Send your answers are hidden or switched off, Copy is switched off, and the cards fold, dimmed,
under "Show the old cards", where they can still be read (background, the text that goes out, pictures) but not
answered. Printing opens the fold. A missing field, a link that is not another page's `.html` (a `.md`, `mailto:` or
text file) or an unknown status is a console error, so step 3's check catches it. A page whose data has no `STATE`
line (made from an older template) shows no banner and works exactly as before.

A page made from an older template has no code that reads `STATE`, so adding the line does nothing. To give it a
state, copy its data script (RULER, BRIEF, D or T) and its `<h1>` into the current template, add the `STATE` line,
and save it over the old file at the same path, so answers already saved in the browser carry over. Whenever a
page's state changes, run step 3's check and show it again as step 4 says, or they keep seeing the old live page.

## What the page already does

- "Accept all picks" confirms your recommended pick on every choice not yet answered, partly answered
  cards included, never over an answer or a note. A status word per card, a live tally, a count of
  answers that differ from your pick, and note boxes per card, on the decided list and for the whole page.
- Answers save by page path and card id when browser `localStorage` is available (`file://` storage
  behaviour varies by browser, and storage can be denied or cleared). Keep the same URL and browser
  profile, edit the file in place rather than rebuilding with new ids or renaming it, and verify an
  answer survives reload before relying on it. This template uses browser `localStorage` only (not
  Claude Artifact persistent storage); when storage is unavailable, the page says "Not saved in this
  window: copy your answers before you close it" — tell them too.
- "Copy my answers" puts one block per card, led by its id and title, on the clipboard for them to
  paste into chat. Where the clipboard is blocked, the page says so and leaves the text selected on
  screen to copy by hand. From the sample, with `RULER` set:
  ```
  Rulings (<RULER>): 2 of 7 answered, 2 not your pick
  S1 Where customer emails land: A shared inbox (your pick)
  S2 How fast we promise to reply: Four working hours (NOT your pick)
  S3 Weekend cover: not answered (your pick was Nobody at the weekend) | note: Who answers on public holidays?
      Only if it's busy.
  S4 The questions customers ask most: not answered
  W1 When the new website goes live:
    W1a Which pages go live first? -> Home; Pricing (NOT your pick)
    W1b When should it go live? -> not answered (your pick was End of the month)
    W1c Anything the launch must include? -> Check the contact form on day one.
  W2 The home page layout: not answered (your pick was Layout A, one column)
  W3 Tell the team about the launch: not answered (your pick was Yes, send it)
  Already decided | note: Keep the old address for a year.
  Anything else: Do the support desk first.
  Partly answered: S3, W1
  Not answered: S4, W2, W3
  ```

## After they paste

Record their pasted answers verbatim, with the time, wherever the decisions are written down (the
plan, spec or requirements file; a private one when others can read it), then act on the answered lines only. A line that reads "not answered
(your pick was ...)", and every id under "Partly answered" or "Not answered", is still open: never act
on your own pick for it; ask about those ids once, in chat. If another thread owns some cards, pass its
lines on.

A line whose note asks a question is not yet a go, whatever option it picks: answer the question in plain
words, saying what it means for the decision (that this is new work, what it costs, that the earlier work
did not cover it), and act only after they reply. A line passed on to another thread carries its question,
and that thread waits too. For an outward message card, a pick confirmed via "Accept all picks" is always draft approval only — ask once in chat with the exact text and recipient before sending; an individually clicked card with `textOpen: true` showing the exact words and recipient authorises sending only if the workspace's own send rules allow it (otherwise confirm in chat first).

## Threads variant: open questions with answers

When the page carries answers to questions they asked, not only decisions, use
`references/template-threads.html`. Each card is a thread: their question verbatim with when and where
they asked it, the answer, what is still owed and by whom, a **Got it** button (saved like a choice),
then one or more branch decisions with the same pick buttons. Replace only the data script (`RULER`,
`BRIEF` with `date` and `lede`, `T`) and the `<h1>`. Thread fields: `id`, `short` (optional, as above), `group`, `title`, `asked`,
`when`, `answer`, `owed` (empty hides it), `ev`, `branches: [{id, q, opts, pick, why, flip, multi, design, frames}]`.
A branch that decides how something looks is marked `design: true` and carries its own `frames`, drawn under its
question; a branch gets `frames` only when it is a design branch, and one with no usable picture is refused inside
its thread as the `design` field above describes.
Branch ids are stable (`Q1a`, `Q1b`). Check it as in step 3: the card count equals the number of
threads in `T`, and `rulingText()` starts `Open questions: 0 of <N> answers read, 0 of <B> decisions
answered` (B is the number of branches). "Copy my answers" gives one line per thread (got it or not
read yet) with its decisions indented below.

## Changing the templates

The look is shared with `reading-page` and `call-prep`. No one-sided accents: never a border, shadow
or bar down one side of a box (or moved to its top or bottom); show state with a tinted fill, a full
outline, a label or a filled marker, never colour alone. The two ruling templates share their engine
(the script from "Ruling page engine. Authors never edit below this line.") word for word: change both.
After any template change, from this skill's folder in a clone of its repository:

```bash
python3 -I scripts/house-check/edges.py references/template.html references/template-threads.html \
  ../../../reading-page/skills/reading-page/references/template.html \
  ../../../call-prep/skills/call-prep/references/prep-template.html
python3 -I scripts/house-check/same.py references/template.html references/template-threads.html \
  ../../../reading-page/skills/reading-page/references/template.html \
  ../../../call-prep/skills/call-prep/references/prep-template.html
```

`edges.py` exits 1 on a one-sided edge in the CSS as written; `same.py` exits 1 if the two engines
differ or a shared `--tp-*` token has two values. Then run the plugin's `scripts/template.test.mjs`
(see the README) and look at the pages at phone and desktop width, light and dark.

## Common mistakes

| Mistake | Fix |
|---|---|
| A page for a single yes/no | Ask in chat |
| "Please read plan.md and answer the questions at the top" | Build the page; the file stays the record |
| Option labels that name the thing ("Option B: lane two") | Say what it does in practice |
| Evidence as a path they have to open | Plain-words evidence; the path below it for reference |
| New ids when adding cards to a page they've started | Keep existing ids; add new ones |
| Acting on your own pick for a card they left unanswered | Ask about the open ids once, in chat |
| One page per thread when several threads need answers today | One page, grouped |

Outside facts checked: 2026-12-26, https://html.spec.whatwg.org/multipage/scripting.html, https://developer.mozilla.org/en-US/docs/Web/API/Window/localStorage, https://portland.freedesktop.org/doc/xdg-open.html, https://support.claude.com/en/articles/17153992-what-are-artifacts-and-how-do-i-use-them
