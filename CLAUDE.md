# Working in this repo

## Changing a skill

A change to a skill's wording or rules is tested against the version on main before it merges. Mechanical fixes (a
broken path, frontmatter, moving text into `references/`, a script change that sends no new text to a model) skip
this.

- **A blind eval is required** for a wording change to a review skill (gauntlet, doc-gauntlet, tiering, goal-writer),
  including prompt text their scripts send to a model, and to a writing skill (one whose output is prose, such as
  humanize-writing).
- **Any other skill** gets the micro-test against main that the improving-skills skill asks for (its Step 3); a blind
  eval is optional.

For a blind eval:

1. Update your kits: in your `skills-founders` folder run `git pull`, then `./install.sh`. It pulls and installs the
   engineering kit (`skills-internal`), which carries the evals skill and its runner in `evals/scripts/`. Without the
   founders' kit, run `git pull` and `./install.sh` in your `skills-internal` folder.
2. Check you can run it: `claude` and `codex` both signed in, and `timeout` or `gtimeout` on your PATH (on a Mac, run
   `brew install coreutils` if neither is there). Run it as a user, or on a machine, with no client checkout or secret
   in reach: the models' file reads are not confined.
3. Rebase the PR on main. If it doesn't merge cleanly, fix that before the eval.
4. Write the light plan the evals skill asks for (its section 1; a merge changes a skill everyone runs), with the pass
   rule fixed as a number before any run. Commit it and have it passed before the run, as the evals skill's section 3
   says.
5. Run it on your own Claude and Codex logins, with no API keys, dry run first (it calls no model):
   - **A writing skill:** `text_eval.py`, with three variants: `none` (no skill), main's version and yours, each in
     its own folder (`git worktree add <path> main` gives you main's). About 12 fresh drafts, each rewritten by every
     variant with Opus, Sonnet and GPT; a model from the other family checks every rewrite blind for anything it added
     that the draft didn't say; then a person picks between blind pairs, yours against main's, without knowing which
     is which. Generating the drafts (`text_eval.py sources`) calls models and has no dry run, so it comes after the
     plan; or write the drafts yourself into `<suite>/sources/`.
   - **A review skill:** `skill_eval.py`, with your own cases file and rubric (the kit ships none), as the evals skill
     says. It measures `SKILL.md`, and for the gauntlet the prompt its script renders. For a wording change under
     `references/` or in another script's prompt text, render the old and new prompts and compare those, as
     improving-skills Step 4 (item 3) says.
6. The new version merges only if it passes the rule its plan fixed:
   - a writing skill reads at least as well as main in the person's picks and adds no more than main does (an "as
     good as" rule with a margin of zero, the bar of October's humanise test);
   - a review skill beats main on the criteria the change targets (improving-skills Step 4, item 6).

   If it does not pass, it does not merge as written. Commit the plan and results where the evals skill says, and link
   them in the PR.
