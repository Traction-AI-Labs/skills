---
name: call-prep
description: Use BEFORE writing any talking track, call prep, meeting prep, standup prep, briefing script or "what do I say on the call" doc, for any counterpart (client, candidate, recruiter, cofounder, vendor). Produces a verbatim script as one interactive HTML page the caller reads live off a second window, with a guard line of what not to say, numbered beats with the exact lines in quotes, fallbacks for pushback and answers to the hardest questions, not a list of points to cover.
---
<!-- SOURCE-REVISION 42abc60a -->

# Call prep

A call prep is a **verbatim script**: the exact sentences to say, in the order to say them, in quotes,
plus short italic stage directions. The caller reads it live, on the call, off a second window. A
"points to cover" list makes them compose sentences while talking and sort what to say from what not
to say in the moment, which is exactly when they can't.

**Format: one interactive HTML page per call.** Copy `references/prep-template.html` and replace every
`{{…}}` between its PREP markers and in `<title>` (the comment at its top lists the classes); HTML-escape all inserted text (`&` as `&amp;`, `<` as `&lt;`, `>` as `&gt;`, and quotes inside attributes), copy boxes included, and never paste raw HTML from a source: a sticky
header with the guard line and key legend (update it to the real beat count), the clock's `data-start`
(an ISO time with the UTC offset in force on the call's date) and `data-mins`, one section per beat.
The page's script marks the current beat in the nav and gives single keys: digits for beats, `s` send,
`d` decide, `a` answers, `j`/`k` next and back, `x` beat done, `f` focus (dims the other beats),
`-`/`=` script size, `t` call clock, `g` hides the guard line. Large serif quoted lines, persistent
checkboxes for a decision rule, status pills for a multi-part call. Delete the sections the call does
not use, with their nav links and keys. Before handing it over, run
`python3 scripts/check_prep.py <prep>.html` from this skill's folder: it must print `ok` and exit 0. It flags `{{` placeholders and common send mistakes from rule 7 under "Everything the call promises is ready before the call" and lists sends during the call by beat for the handover; after it passes, still match every live send to its cue, exact item, destination and panel entry, verify visibility in the rendered page, and verify every `data-sent-before` against the original send. In the Claude app, run the checker in Claude's code environment when available; otherwise make the same checks by reading the page. The look is shared with `ruling-page` and `reading-page`: no
one-sided accents (never a border, shadow or bar down one side of a box); after a template change, run
the checks in `ruling-page` ("Changing the templates"). In Claude Code, write the file and open it for
the caller. **In the Claude app**, deliver the filled template as an HTML artifact or standalone `.html` download (if the app cannot deliver it, state that limitation). The HTML is the only copy:
no markdown mirror, because mirrors drift.

**The prep window is never screen-shared.** The guard line names what the counterpart must not see.
If the caller has to share, they share a different window or tab; `g` hides only the guard line,
which never makes this window safe to share.

## Before drafting

1. **Confirm the date and time from the calendar and a clock**, never from memory of the
   conversation. Pull the event: its length, medium and link, attendees, who is driving, what the caller comes
   from and goes to. Counterpart in another time zone: both zones in the title. No calendar event: ask
   for the time and medium before drafting.
2. **Gather the facts from their sources of truth**: the notes from the last call with this
   counterpart, the tracker or ticket state, the last email or chat thread, anything already sent to
   them. Every number that will appear in a quoted line has a source, or carries the *unverified* label
   set out under the shape below. Nothing comes from an earlier
   prep alone. The counterpart's own number can be quoted as theirs ("in your email you proposed 10%"); stating it as fact needs your own record that agrees. Anything said on an earlier call (a quote, a figure, "you agreed") is read from that call's raw transcript, never from a summary of it: summaries turn "that would be a great outcome" into "the target you agreed". First call with this
   counterpart: anchor the first beat on what put the call in the diary, in their words.
   **Before the prep asks the counterpart to do anything, match every earlier ask to their replies.** List what
   your earlier messages to them asked (every chat message, email and piece of homework, not only the last one),
   then find their reply to each. A bare "3 - Done", a screenshot or a "Done" under a numbered message is a reply:
   match the number back to the item it answers. Never ask again for something they have reported done, and check
   any summary or status record that says it isn't done against their replies before the prep repeats it. A prep
   that makes "set up a budget alert" a beat, weeks after they posted "3 - Done" to that ask, because an older
   record said there was no alert, costs the caller credibility in the first minute.
3. **Save it where the call's notes live**, somewhere the counterpart cannot see: next to the
   client's internal notes, or in the call's own dated folder. Never in a folder shared with them.
4. **If the call hands the counterpart a task, try the task as them first.** Open what they will
   receive (the sheet, the form, the folder) and attempt the first row or step using only their
   access and instructions. Don't submit, send or change anything live; use a copy or a preview. Fix
   each stall you can; otherwise record it as a blocker in the prep and tell the caller. Then the
   first beat after the opener says what to do, where, how many are in scope, and by when.

## Everything the call promises is ready before the call

The prep is not done until the caller's only remaining actions are to talk and to press send. A script
that promises "I'll email you the scorecard this afternoon" while the scorecard is unwritten leaves the
caller exposed on the call and with work to do after it.

1. **Every artefact the script sends, shares, pastes or shows is finished before the call:** written for
   the counterpart (no internal labels, notes or analysis), independently reviewed, and sitting in
   send-ready form (a draft email on the right thread, attachments on it). "After the call: send X" is
   allowed only for the part that genuinely depends on what is said; the rest is drafted, and the open
   part is named.
2. **A "What you send" panel at the top of the page**, under the guard line: each item, where it is (the
   draft's subject, or a copy button for text sent before or after the call; for a send during the call, the beat
   that holds it, under rule 7), and the one action the caller takes. If nothing is sent, say so.
3. **Every ask and follow-up in plain words, in the beat that raises it:** what it is, why the
   counterpart wants it, what happens next. No shorthand the caller has to decode mid-call.
4. **A figure framed as agreed names who said it and when**, from the transcript.
5. **A slip is the caller's only if the thread shows they owed the next step.** Read the thread before
   writing an apology into the opener.
6. **Not ready by call time:** the panel and the handover (straight after its list of sends during the call) say
   what isn't ready, as a count ("2 of 3 ready; the email is in review"). Never call an unwritten or unreviewed artefact ready.
7. **Anything the caller sends, pastes or shares during the call is a send action in the beat where they do
   it.** A script that says "press c, copy the message, paste it into the chat", then has the caller read "I've
   put everything for today in the chat", with the message in a section at the bottom, leaves them saying it has
   gone when it hasn't, and stopping mid-call to find it. A panel at the top listing it does not help at that
   moment. So:
   - The send is a `.act` block in that beat (template: the "Send now" pill, where it goes and the one action,
     then the content in a copy box with its own Copy button), placed before any quoted line that assumes it has
     gone. Never behind a key, in a separate prompts section or only in the panel. An email draft sent live is a
     `.act` with `data-draft` holding the draft's subject, and its `.act-what` line names that subject so the
     caller can find the draft ("Open the draft 'Notes from today' and press Send"). An answer under "Answer if
     asked" that needs a send carries its own send action directly above the line.
   - A quoted line that says something has gone ("I've put it in the chat", "I've just emailed you") comes after
     a send action by the same route (an email draft for an email, a copy box for a chat or channel) in the same
     beat, and a direction telling the caller to paste or send something somewhere is followed straight away by its
     send action. Fallback lines quoted in a direction ("If pushed: ...") and the "If they..." table count as lines
     the caller says. A line about something sent before the call carries `data-sent-before`
     saying where and when it went, checked in the channel or sent mail, never assumed.
   - The panel lists each send during the call too, by beat ("During the call, beat 3"), pointing at the beat.
   - `scripts/check_prep.py` flags placeholders and common send mistakes it recognises (a sent line with no send action before it, a send action outside a beat or "Answer if asked", one with no content, Copy button or "Send now" line, a direction to send with no send action straight after it, and a pointer to a key for content). After it passes, manually match every live send to its cue, exact item, destination and panel entry, check visibility in the rendered page, and verify every `data-sent-before` against the original send.

## The shape

**Two sizes.** A routine internal or briefing call gets the core: header, guard line if anything is
off limits, "What you send" panel, script, "Answer if asked" when beats overflow into it, "After the call". A client call, a
pricing or negotiation call, or a counterpart who pushed back last time gets the full shape: the core,
every section below whose condition the call meets, and the backing detail.

**Header, five lines at most.** Title with day, date and time in 24-hour local time with its zone
label (and the counterpart's zone). Who is on it and their roles, who drives, the medium and link, the
length. One sentence on the job of the call. An audience note if the numbers are internal.

**A call with a yes/no outcome** (a hiring screen, a go/no-go, a vendor pick) gets a **Decide**
section after the script: the must-passes and bad signs as checkboxes, then one line stating the rule
("both must-passes and at most one bad row means yes"), so the caller can call it at the close.

**With more than one counterpart, one line per person under the header:** what they care about right
now, what they said last time that has to be answered, and what would lose their confidence. Each beat
is then aimed at someone by name in its italic cue.

**The guard line.** One italic paragraph at the top naming everything the caller must not say: names
not yet shared, internal rates or caps, a position the team has not settled, a number that is someone
else's to give. Named in full once here, never repeated beat by beat; at most a short italic label
(*not the cap*) on the one beat where it is most likely to surface. Omit it if nothing is off limits.

**The script comes next, before any backing detail.** Heading: "Script (read the quoted lines;
italics are for you)". Then the beats:

- **Five to seven beats for twenty minutes or less, at most eight for anything longer.** Done beats
  kept on a part-2 page do not count. If there are more, the call is overloaded; cut, or move the rest to "Answer if asked".
- **A beat is a few sentences.** Past about a minute spoken, split it or move the back half to "Answer
  if asked". The caller has to find their place while someone is talking to them.
- **A beat with more than one ask or answer gets visible sub-items, never "First… Second…" inside
  quoted prose.** Each sub-item is its own bold line (`7a. Tools access`), then its quoted line, then
  its own italic fallback directly beneath it, before the next sub-item starts. Open the beat with one
  italic line listing the sub-items (*7a tools access · 7b write permissions · 7c sharing*) so the
  caller can see where they are and what is left.
- **When someone else drives the call** (a client's standup, a recruiter's intro), say so in the
  header, key each beat's cue to the moment it fires ("when she gets to the estimate", "if timeline
  comes up"), and write each beat so it works whenever the floor reaches the caller, not only in
  sequence. Mark the beats that must land whatever happens; the close becomes "before we drop off".
- Each beat: a bold numbered heading, an optional italic cue in brackets (why this beat, who to look
  at, what to get before moving on), then the lines in quotes.
- **Quoted lines are how the caller talks across a table, not a pitch.** If a recording or transcript
  of the caller on an earlier call exists, read a few minutes of it first and imitate how they join
  their sentences. Whole sentences joined the way people talk ("so", "and", "because"), saying what the
  caller did, what they'd do next and why. Plain facts and plain questions, in the counterpart's own
  terms from the last exchange. Warm where they would be warm. No jargon they wouldn't use aloud. No em
  dashes.
- **Quote a beat in short blocks**, two or three sentences each, every block its own quoted paragraph,
  so the caller can find their place while someone talks. A whole beat as one run-on paragraph is as
  hard to read live as a list of fragments.
- **Numbers as the caller would type them in a message.** Times, dates, money, measures and addresses
  in digits and as written: "7am", "by 4", "14 Oct", "30 minutes", "a 6-digit code", an email address
  exactly as written. Small counts can stay words ("two things", "for a month"). Rewrite only notation
  nobody says as written ("78–125h" becomes "78 to 125 hours").
- **None of these in a quoted line**, because nobody talks this way:
  - a colon between clauses, which cannot be spoken (use a full stop or "so"); a colon inside a
    time, link or other literal value ("3:30", a URL) is fine;
  - a line that announces what is coming instead of saying it ("What this adds is two things.", "The
    one habit that makes it repeatable: ...");
  - a headline fragment with no verb ("By four o'clock, a page that lands every weekday morning.");
  - a run of short punchy sentences ("The page runs on its own. The skill only changes when you want it
    to. Give it two weeks.");
  - an aphorism ("Reading is the safe first step.");
  - a validation or flattery opener ("Fair question.", "You could, and you'd be good at it.").
- **Write the lines first, then check them against that list.** Writing while dodging rules is what
  makes lines stiff; colons creep in where a dash was avoided.
- **Instructions to the caller are italic and on their own line, never inside a quoted line.** "Don't
  say the cap" is a stage direction; it does not live in the sentence they read out.
- **A number with no source stays out of a quoted line.** If there is no way around it, an italic
  *unverified, do not commit to this figure* sits directly above it in the page, because the caller
  reads the page during the call, not the chat.
- **An italic "if pushed" fallback under any beat likely to meet resistance**, the fallback itself in
  quotes, the person named.
- The first beat anchors on something concrete both sides know (a document, yesterday's message, what
  was agreed last time). **A slip, a miss or a bad number goes in an early beat, in the caller's own
  words**, never held back for their question. The last beat is the close: what the caller will do,
  what they need from the counterpart, dated, and "anything I've missed?".

**`Answer if asked`.** Likely questions, most likely first, each question in bold on its own line so
the caller can scan, with the quoted answer and, where needed, an italic limit on how far to go.
**Write each question in its hardest phrasing, the way it lands when they are annoyed** ("You said
Friday, it's Wednesday, what happened?"). The polite version needs no script; the hostile one is the
one people freeze on. Overflow from the beats lives here.

**`If they...`, when the call carries a slip to own, a number they may dispute, a boundary to hold, or
a counterpart who pushed back last time.** A two-column table, one row per reaction (defensive,
deflects, goes quiet, counterattacks, brings up the thing you cut), with the quoted line that keeps it
moving. The per-beat fallback covers the reaction you expect there; this table covers the one that
arrives somewhere else.

**Backing detail below the script**, in the order the caller would need it if the call goes
off-script: where things stand going in, the state table (tickets, terms, commitments), open questions
with a recommended reading attached, then `After the call` (what the caller does after, dated) and a
sources line.

## Example beat

```
**1. What we're building first** *(first, before the estimate; get agreement before moving on)*
"Before the numbers, one thing from this morning. In the demo it came across as the full tool being
built now, with the lighter version still an idea."

"What we agreed last week is the other way round. The lighter, customer-facing version is what we
build first, and your team keeps using the current tool internally. Are we aligned on that?"

*If pushed: "That's fine, but then the estimate I'm about to share is for the wrong thing, so let's
settle it now rather than after I send it."*
```

## Review

A client negotiation, a pricing conversation, or anything where a wrong number costs money, gets one
review round by two fresh reviewers with no access to your drafting conversation, one job each. The
first gets the source files and a list of every figure, count and quotation of someone's words in the
quoted lines, saying what each one is and never its value, so it checks the source rather than your
answer. It derives each one from the sources; set the script to what it derived, and treat one it could
not derive as a number with no source (see "A number with no source stays out of a quoted line"). The
second gets the draft alone, no sources and no conversation, and reads it cold as the person about to
take the call, naming any line they couldn't say as written and any instruction that has leaked into a
quoted line. If the call's material may only go to certain AI providers, both reviewers run on a
provider it allows. Apply what they find and note it on the sources line.

A call inside the hour: do the cold read yourself and say so (a late script is worse than an unread
one), but never the figures check; a figure it has not cleared by call time is a number with no source.
Any client call whose quoted lines carry a figure or an estimate, a standup included, gets the first
reviewer's figures check even when it needs no adversarial pass, because nobody verifies their own
figures. A routine internal call gets no review.

**Whatever the call's topic, everything the call hands over gets its own independent review before the
call:** a scorecard, a report, a draft email, by a reviewer who did not produce it and works from the
source, not from the author's answer. Instructions or a prompt the counterpart will paste into their own
tool get an adversarial run against the real cases they will be used on. An author re-checking their
own counts is not a review.

## Handing it over

First, every send during the call, one line per send in beat order ("Beat 3: paste the session message into the
meeting chat; the copy box is in the beat"), from `check_prep.py` plus manual verification (when the checker is unavailable, build the list from the verified `.act` send actions in the page), or "No sends during the call" only when that list is empty.
Next, what the caller sends and whether it is ready, as a count. Then the path (and confirm it is open) or the artifact, the guard line (or that nothing is off
limits), the beat headings, and whether a review ran. Not the whole script; they open the page. Flag
anything you could not verify against a source, and anything the caller still owes that the call
depends on (a message they said they'd send, a decision not yet made).

## Common mistakes

| Mistake | Fix |
|---|---|
| A numbered list of topics with "confirm it", "ask them to drop it" in the same line | A quoted sentence per topic, the instruction in italics on its own line |
| Several asks in one beat as "First… Second…" in a quoted paragraph, fallbacks interleaved | Bold sub-items (7a, 7b, 7c), each with its own fallback beneath, listed in one italic line at the top of the beat |
| Script buried under context tables | Script first; only the header, per-person lines, guard line and "What you send" panel above it |
| Ten beats for a twenty-minute call | Five to seven; overflow to "Answer if asked" |
| "15:00 today" written from conversation memory | Clock plus the calendar event, every time |
| Times, dates or addresses spelled out ("seven o'clock", "the fourteenth", "name at example dot com") | Write them as in a message; expand only notation nobody says as written |
| Pitch rhetoric in a conversation: colons, lines that announce before they say, verbless headlines, punchy runs, aphorisms | Whole sentences the way the caller talks, in short quoted blocks; write first, check after |
| An estimate invented live in a quoted line ("this will take about two weeks") | Never. An agreed, sourced estimate can be quoted |
| "Answer if asked" in the polite phrasing | The hostile phrasing, with an answer the caller can say to it |
| A slip held back until they raise it | An early beat, in the caller's words |
| An apology for a slip that was the counterpart's to act on | Read the thread for who owed the next step first |
| "Press c, copy it and paste it in the chat", then "I've put it in the chat", with the message in a section at the bottom | A send action in that beat, before the line: the "Send now" pill, where it goes, the content and its Copy button |
| "After the call: email them X" when X could be written now | X drafted, reviewed and ready to send before the call; the "What you send" panel says where |
| A follow-up named in shorthand ("the half hour on the logging") | One plain sentence in the beat: what it is, why they want it, what happens |
| A linear script for a call someone else drives | Beats keyed to their trigger, must-land beats marked |
| The full shape, state table and all, for a fifteen-minute internal sync | Core only |
| A markdown prep, or an HTML one plus a markdown mirror | One HTML page from the template |
| Updating a prep for part 2 by rewriting it | Keep part 1's beats, turning each of part 1's send actions into a plain line saying when it went (and `data-sent-before` on any quoted line about it), so the check and the handover list only tonight's sends; add status pills (`done`, `now`, `part`) and a note of what part 1 covered; put tonight's section first in both the page and the nav, and move the digit keys (`data-key`) to tonight's beats; give tonight's beats new section ids so part 1's ticks stay on part 1, and set tonight's `data-start` (the clock starts afresh) |

Outside facts checked: 2026-12-26, https://support.claude.com/en/articles/12512198-how-to-create-custom-skills, https://support.claude.com/en/articles/12111783-create-and-edit-files-with-claude, https://support.claude.com/en/articles/17153992-what-are-artifacts-and-how-do-i-use-them
