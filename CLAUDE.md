# Working in this repo

## Changing a skill

Before a change to a skill in this repo merges, run a blind eval of it against the version on main:

1. Update your kits: in your `skills-founders` folder run `git pull`, then `./install.sh`. It pulls and installs the
   engineering kit (`skills-internal`), which carries the evals skill and its runner in `evals/scripts/`. Without the
   founders' kit, run `git pull` and `./install.sh` in your `skills-internal` folder.
2. Check you can run it: `claude` and `codex` both signed in, and `timeout` or `gtimeout` on your PATH (on a Mac, run
   `brew install coreutils` if neither is there).
3. Rebase the PR on main. If it doesn't merge cleanly, fix that before the eval.
4. Follow the evals skill: write the short plan it asks for, do the dry run that spends nothing, then do the real run
   on your own Claude and Codex logins, with no API keys.
5. For a writing skill, use `text_eval.py`: about 12 fresh drafts, each rewritten by both versions with Opus, Sonnet
   and GPT; a model from the other family checks every rewrite blind for anything it added that the draft didn't say;
   then a person picks between the blind pairs, new against old, without knowing which is which. For a review skill,
   use `skill_eval.py`, as the evals skill says.
6. The new version merges only if it reads at least as well as main and adds no more than main does. Commit the plan
   and results where the evals skill says, and link them in the PR.
