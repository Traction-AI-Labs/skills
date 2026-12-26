---
name: reading-page
description: Use whenever the person you work with is meant to READ something longer than a chat message, in any project - a research report, plan, brief, handoff, review, summary, status write-up or investigation. Builds a polished, self-contained interactive HTML page (contents rail, bottom-line box, callouts, sortable tables, folded evidence, light and dark) from markdown with one command and opens it for them. Never hand them a .md file to read. Decisions they must rule on go to the ruling-page skill instead. Not for an answer or explanation to a question they asked: that stays in chat unless they ask for a page.
---
<!-- SOURCE-REVISION 4233bbd3 -->

# Reading page

People read long agent output far better as a designed page than as raw markdown. Anything longer
than a chat message that the reader is meant to read goes out as one self-contained HTML page: a
contents rail, the bottom line first, callouts, sortable tables, folded evidence, light and dark.
The markdown can stay the agent's record beside it; the page is how the reader reads it.

**Use it for:** research reports, plans, briefs, handoffs, reviews, summaries, investigations,
anything longer than a chat message that they are meant to read.
**Not for:** chat replies, and an answer or explanation to a question the reader asked (chat, in plain words; a page only
when they ask for one); decisions they must rule on (`ruling-page`; a report that
also needs rulings links to its ruling page from a decision callout); call prep (`call-prep`).

## Build it

1. Write the report as markdown beside where it belongs (the project's repo: `research/`, the
   plan or status folder; use a private repo or folder when a client or third party can read that repo). The markdown stays the agent record and goes in git.
   Open it with front matter that says whether the page needs the reader (below): `status: reference`, or
   `status: live` with `what_you_do: <one line>`.
2. Build the page beside it, same name, `.html`:
   ```bash
   uv run <skill-dir>/scripts/build.py <report>.md --author "Claude"
   ```
   `<skill-dir>` is the folder holding this SKILL.md. Output defaults to `<report>.html`. Dependencies are pinned in the script header (PEP 723),
   so `uv run` needs nothing installed. Optional `--title`, `--date YYYY-MM-DD`, `--template`;
   front matter (`title`, `date`, `author`, `status`) works too. Only front matter sets the page state that every new
   page needs: the `--status` option is a plain label in the header, so `--status live` gives no banner.
3. Check it before they see it (below), commit both files there, then follow any workspace page-delivery rules for opening or queueing it; for a direct local handoff, open it (`open "<report>.html"` on macOS, `xdg-open "<report>.html"` in a Linux desktop session, `start "" "<report>.html"` in Windows Command Prompt) and say in
   the message which page is open. If opening is unavailable or disallowed, give the full path when the reader can access that filesystem, or otherwise deliver via the workspace delivery route, attach the self-contained HTML, or provide a link the reader can open. They never get "read X.md".

**In the Claude app** (claude.ai or Claude Desktop, with no project folder on the reader's computer), the steps are:

1. Write the markdown to a working file, with the same `status` front matter. There is no repository, so nothing is
   committed.
2. Install the packages the script header lists with `pip install`, then build with
   `python3 <skill-dir>/scripts/build.py <report>.md --author "Claude"`. If the packages can't be installed, fill
   the template by hand instead ("Hand-built pages", below).
3. Read the built page's text once against the markdown, since the browser check below needs a tool the app doesn't
   have. Then show the page as an HTML artifact, or as a file to download where artifacts are off, and say in one line
   that it is the page to read. Don't run `open`, and don't tell the reader to run anything.

To replace a page there, show the new version and say in one line which page it replaces. The `replaced` states below
link to a file beside the page, which the app doesn't have.

## Say whether the page needs the reader

Every new page says whether it needs the reader: `status: live` with `what_you_do` when it asks anything of them (a
reply, a check, or a ruling on a linked ruling page), `status: reference` when it does not. Front matter `status` sets a banner above the
title, written into the HTML so it shows without scripts:

| `status` | Banner | Also needs |
|---|---|---|
| `live` | "This needs you" (coral, "!") | `what_you_do`: one line, what they must do |
| `reference` | "Nothing needed from you" (teal, tick) | `why` (optional) |
| `replaced` | "Nothing needed from you here", folded into the link on the date; the whole old body, opening paragraph included, folds under "Read the old version anyway" | `replaced_by` (the replacement's `.html`, never a `.md`), `replaced_on`; optional `replaced_by_title`, `why` |
| `partly-replaced` | The same, listing the sections that still stand; each section, folded ones such as Sources included, gets a "Still stands" or "Replaced" pill, and replaced ones fold | as `replaced`, plus `still_stands`: section numbers or title starts, comma-separated |

The build stops with a message, before writing anything, on a missing field, a `live` page whose `what_you_do` opens with a clause saying nothing is asked ("Nothing asked of you.", "No action needed.", "None"), a `replaced_by` that is not another
page's `.html` (a `.md`, `mailto:` or text file) or a `still_stands` entry that names no section. Any other `status`
value stays the free-text label in the header, as before; a page with no `status` gets no banner. The four state
words are reserved in any case (`status: Live` is `live`): an older page that used one as a label needs the new fields
when it is rebuilt. When a page is
replaced, rebuild it with the new front matter in the same commit as its replacement and show it again as step 3
says, or they keep seeing the old page. When the reader completes what a `live` page asked, rebuild it at the same path with `status: reference` and `why` noting what was done and when, drop `what_you_do`, and deliver it again as step 3 says.

On a `partly-replaced` page the opening (everything above the first `##`) is a section called `Opening` and footnotes
are `Notes`; name them in `still_stands` to keep them. Each entry must name exactly one section (use its number when a
title start fits several), and at least one section must be replaced; otherwise the build stops and says which.
Two sections with the same title and no number (a `## Notes` heading beside footnotes, two `## Risks`) cannot be told
apart: number or rename one heading.
Printing opens every fold, the replaced ones included.

## Write the markdown so the page comes out right

The script reads the patterns agents already write. Use them on purpose:

| Write this | Get this |
|---|---|
| `# Title` (a leading H1) | Page title. Always consumed; `--title` or front matter `title` overrides its text |
| First paragraph starting `Date: 2026-10-07.` | Date moves into the header; the rest of that paragraph becomes the standfirst. Anything else before the first `##` opens the article |
| `## Recommendation` / `Bottom line` / `Summary` / `TL;DR` / `Verdict` / `Answer` | The section's opening paragraph becomes the bottom-line box. Put the answer first: open the first paragraph with one bold sentence and carry on in the same paragraph (a short bold sentence alone becomes a sub-heading). A section that opens with a list, a heading or a bold label gets no box |
| `## Sources` / `Evidence` / `References` / `Appendix` / `Method` / `Notes` | A folded section, closed by default |
| `## 2. Buy options` (a number, a full stop, a space) | Numbered section; the number shows in the contents. `## 2026 roadmap`, `## 3 risks` and `## 2.0 notes` stay plain titles |
| `**Main risks:**` then a list | Risk callout with the list inside (labels with risk, caveat, concern) |
| `**Smallest version worth having:**` / `**Recommendation:**` / `**Next steps:**` | Recommendation callout |
| `**Decision needed:**` / `**Open question:**` | Decision callout; link the ruling page from it |
| `**When X would be right instead:**` / `**Note:**` / `**Alternative:**` | Note callout |
| A paragraph that is only a short bold label, e.g. `**Authz model.**` | An H3 sub-heading in the contents. Label means up to eight words, no ending `!` or `?`, and no sentence words (not, must, should, is, are, we, you, it, this...): `**Do not ship before Friday.**` stays a bold paragraph |
| `> [!RECOMMENDATION]` `[!RISK]` `[!DECISION]` `[!NOTE]` `[!VERIFIED]` `[!INFERRED]` `[!BOTTOMLINE]` | The matching callout (GitHub's `[!TIP]` `[!WARNING]` `[!IMPORTANT]` `[!CAUTION]` map too) |
| `[V]`, `[V, source]`, `[V: how]`, `[I]`, `[I, why]` | Inline Verified / Inferred marks with the source beside them (never inside code, so `` `[V]` `` stays literal) |
| `Claim.[^1]` with `[^1]: https://source` (or a prose note) anywhere | Superscript `1` linking to a Notes section at the end of the page; each note links back to where it was cited. Prefer this or a `## Sources` list for citations |
| Tables | Styled tables; four or more rows sort by header click; cards on a phone |
| Code fences | Blocks with a Copy button |
| Bare `https://` URLs | Links; external links open in a new tab |
| `[Jump](#1-options)` (GitHub-style anchor; `#risk-1` for the second `## Risk`) | A working in-page link to that heading |
| `![alt](diagram.png)` in the markdown's folder (or a subfolder) | Embedded in the page (data: URI), so the HTML travels alone. Absolute paths, `../` and symlinks leading outside the folder are never read: they show the alt text |
| `![alt](https://...)` remote image | Never loaded (it would need the network and tells the host the page was opened): alt text and the URL show as text. Save the image beside the markdown to show it. A missing file shows its alt text |
| Raw HTML (`<details>`, `<script>`, `<!--`) | Shown as text, never run. Only http(s), mailto, relative and `#` links become links |

Lead with the answer. Keep paragraphs short. Prefer a table for any comparison of three or more
things. Put raw evidence under a Sources or Evidence heading so it folds away.

## Check before they see it

Headless only, never on the reader's screen. Include at least one H2 or H3 section heading so the build produces a non-empty contents list (`browser_check.sh` requires a non-empty contents list). `scripts/browser_check.sh <page>.html` (needs
`agent-browser`) loads the page at phone width with JavaScript off and on, loads it at desktop
width and resizes it to phone width without a reload (nothing may cover the title or standfirst while
the window narrows or after), and checks the contents, links, ids, the phone bar, sideways overflow,
the console, and fit and readability (no text spilling its box, touching or overlapping a neighbouring box, or under
11px at phone width). Each check reads ok, FAIL or INCONCLUSIVE; INCONCLUSIVE means the capture broke (the browser
could not open the page or run the check, or the page showed no text to judge), which is neither a pass nor a design
fault. Run it once more; if it is inconclusive again, the page goes to the reader with that check named as not
checked, never as passed. It exits 0 only when every check passes, 1 on any FAIL, and otherwise 2.
Headless browsers are heavy: if the reader's machine is busy, run it on another machine. When you
change the template or `build.py`, also build `scripts/fixtures/long-tokens.md` with the copy you
changed and check that page.

Then read it as they will: the bottom line answers the question without scrolling. Fix what looks
off; if the template is the problem, fix the template, not the one page.

After changing `build.py` or the template, run its tests from the copy you changed (one plain test
file, no browser): `uv run <skill-dir>/scripts/test_build.py`. The look is shared with the
`ruling-page` and `call-prep` templates. The house rule: no one-sided accents, never a border, shadow
or bar down one side of a box (or moved to its top or bottom); show state with a tinted fill, a full
outline, a label or a filled marker, never colour alone. In a clone of this skill's repository,
`ruling-page`'s `scripts/house-check/edges.py` fails on any one-sided edge in the templates ("Changing
the templates" in that skill).

## What the page does

- Header with title, standfirst, date, author, status, and theme / open-evidence / print tools.
- Sticky contents rail with scroll-spy on desktop; on narrower screens a sticky bar showing the
  current section that opens the contents as a sheet. The contents list is written into the HTML,
  so without JavaScript (iOS Quick Look of a file) it shows as a plain list above the page and the
  bar and tool buttons are hidden.
- Bottom-line box, callouts (recommendation, risk, decision needed, note, verified, inferred) as tinted
  panels named by a label chip, provenance marks, sortable tables that stack into cards on a phone, code copy
  buttons, collapsible evidence, a link on every heading, footnote previews on hover or focus, a hairline
  reading-progress bar.
- Light and dark follow the system; the toggle overrides and is remembered.
- Print or save as PDF opens every fold, drops the chrome and prints external URLs.
- Typography: Charter body and section titles, Avenir Next for smaller headings and the interface (both ship with macOS and iOS; fallbacks
  elsewhere), measure about 68 characters. No external assets, no network, works from `file://`.
- No time estimates anywhere: no reading-time badge.

## Hand-built pages

For something markdown cannot express, copy `references/template.html` and replace only the
marked regions (`<title>`, `@title`, `@standfirst`, `@meta`, `@toc`, `@body`, and `@state`). Every new page needs a
state. A hand-built page takes only `live` or `reference`: put this between the `@state` markers, and the same
`data-page-state="reference"` on the `<html>` tag. For `live`, change both to `live`, the mark to `!`, the heading to
"This needs you" and the detail to what they must do.

```html
<section class="tp-pstate" id="tp-pstate" data-state="reference" aria-labelledby="tp-pstate-head"><span class="tp-pstate-glyph" aria-hidden="true">✓</span><div class="tp-pstate-text"><p class="tp-pstate-head" id="tp-pstate-head">Nothing needed from you</p><p class="tp-pstate-detail">Here for reference only.</p></div></section>
```

Nothing escapes the text for you here: write `&`, `<` and `>` from the report as `&amp;`, `&lt;` and `&gt;`, link only
to http(s), mailto, relative or `#` addresses, and never load a remote image or paste HTML from a source. A
`replaced` or `partly-replaced` page folds its old body and marks its sections, which only `build.py` does: rebuild
it from markdown with `build.py`. Fill `@toc` with the
same static list `build.py` writes (one link per h2 and h3, in order), so the contents still show
where scripts do not run, such as an iPhone Quick Look preview; an empty `@toc` is filled by the
script only when JavaScript runs. Prefer `build.py` whenever markdown can express the page. The demo body in the
template shows every component's markup; the script at the bottom builds the contents,
scroll-spy, copy buttons, sorting and phone cards from whatever is in the article.

Outside facts checked: 2026-12-26, https://docs.astral.sh/uv/guides/scripts/, https://portland.freedesktop.org/doc/xdg-open.html, https://support.claude.com/en/articles/17153992-what-are-artifacts-and-how-do-i-use-them, https://support.claude.com/en/articles/12111783-create-and-edit-files-with-claude
