#!/usr/bin/env python3
"""Pull request merge gate for Traction-AI-Labs/skills.

Checks two contributor requirements (see CLAUDE.md):
  1. Review record: every pull request touching skills, scripts, workflows, or contributor rules
     carries a review record in its pull request body (either an approving/converged review,
     or a blocked review with a `FIXES CHECKED @ <sha>` line). `Review budget: 0` is accepted
     only when every changed file is documentation, tests, icons, or marketplace metadata.
  2. Eval / verification result:
     - Wording, rule, or model-prompt changes to a blind-eval skill (review skills such as
       gauntlet/doc-gauntlet/tiering/goal-writer, writing skills such as humanize-writing,
       or any plugin containing an `eval/` or `evals/` folder) require an eval result record
       in the PR body, unless an explicit `Mechanical fix:` reason explains why no wording,
       rule, or prompt text sent to a model changed.
     - Changes to other skills under `plugins/<name>/skills/` require a test/micro-test/proof
       note or an explicit `Mechanical fix:` reason.
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

BLIND_EVAL_SKILLS = frozenset({
    "gauntlet",
    "doc-gauntlet",
    "tiering",
    "goal-writer",
    "humanize-writing",
})

ZERO_ROUND_EXACT = frozenset({
    "README.md",
    "CHANGELOG.md",
    "NOTICE.md",
    "PRIVACY.md",
    "LICENSE",
    ".claude-plugin/marketplace.json",
})

PLACEHOLDER_ONLY = re.compile(
    r"^(?:todo|tbd|n/?a|none|pending|skipped|later|wip|not\s+run|untested|\.+|-+)\s*\.?$",
    re.I,
)
BUDGET_ZERO_RE = re.compile(r"^\s*review\s+budget\s*:\s*0\b", re.I | re.M)
FIXES_CHECKED_RE = re.compile(r"\bfixes\s+checked\s*@\s*`?[0-9a-f]{7,40}`?", re.I)
REVIEW_CLEAN_RE = re.compile(
    r"(?:(?:##\s*review\b|round\s+\d+|gauntlet|doc-gauntlet|review\s*:|review\s+record\s*:)"
    r"[^\n]*(?:\n[^\n]*){0,8}?\b(?:approve|approved|converged|clean)\b)",
    re.I,
)
REVIEW_BLOCK_RE = re.compile(
    r"(?:(?:##\s*review\b|round\s+\d+|gauntlet|doc-gauntlet|review\s*:|review\s+record\s*:)"
    r"[^\n]*(?:\n[^\n]*){0,8}?\bblock(?:ed)?\b)",
    re.I,
)

MECHANICAL_RE = re.compile(r"^\s*(?:\*\*|__)?mechanical\s+fix(?:\*\*|__)?\s*:\s*(.+)$", re.I | re.M)
EVAL_INLINE_RE = re.compile(
    r"^\s*(?:\*\*|__)?(?:blind\s+eval|eval\s+result|eval)(?:\*\*|__)?\s*:\s*(.+)$",
    re.I | re.M,
)
EVAL_HEADING_RE = re.compile(r"^\s*#{2,3}\s+(?:blind\s+eval|eval(?:\s+results?)?)\s*$", re.I | re.M)
PROOF_INLINE_RE = re.compile(
    r"^\s*(?:\*\*|__)?(?:micro-?test|proof|tests?|verification)(?:\*\*|__)?\s*:\s*(.+)$",
    re.I | re.M,
)
PROOF_HEADING_RE = re.compile(r"^\s*#{2,3}\s+(?:micro-?test|proof|tests?|verification)\s*$", re.I | re.M)


def is_test_path(path: str) -> bool:
    name = Path(path).name
    return (
        name.startswith("test_")
        or name.endswith("_test.py")
        or ".test." in name
        or ".spec." in name
        or "/tests/" in f"/{path}"
    )


def is_zero_round_file(path: str) -> bool:
    if path in ZERO_ROUND_EXACT:
        return True
    if path.startswith("docs/"):
        return True
    if is_test_path(path):
        return True
    name = Path(path).name
    if name in ("README.md", "LICENSE", "icon.png") or path.endswith(".png"):
        return True
    return False


def plugin_for_skill_change(path: str) -> str | None:
    """Return the plugin name if `path` changes a skill's rules, prompts, references, or non-test scripts."""
    parts = Path(path).parts
    if len(parts) < 4 or parts[0] != "plugins":
        return None
    plugin = parts[1]
    if is_test_path(path):
        return None
    if parts[2] == "skills":
        return plugin
    if parts[2] == "scripts" and not path.endswith((".md", ".png")):
        return plugin
    return None


def discover_eval_skills(repo_root: Path) -> set[str]:
    skills = set(BLIND_EVAL_SKILLS)
    plugins_dir = repo_root / "plugins"
    if plugins_dir.is_dir():
        for entry in plugins_dir.iterdir():
            if not entry.is_dir():
                continue
            for sub in ("eval", "evals", f"skills/{entry.name}/eval", f"skills/{entry.name}/evals"):
                if (entry / sub).is_dir():
                    skills.add(entry.name)
    return skills


def _section_text_after(body: str, heading_match: re.Match[str]) -> str:
    rest = body[heading_match.end():]
    next_heading = re.search(r"^\s*#{1,3}\s+", rest, re.M)
    chunk = rest[: next_heading.start()] if next_heading else rest
    return " ".join(chunk.split()).strip()


def _has_substantive_field(
    body: str,
    inline_re: re.Pattern[str],
    heading_re: re.Pattern[str] | None,
    min_len: int,
) -> bool:
    for m in inline_re.finditer(body):
        val = " ".join(m.group(1).split()).strip(" .:-*")
        if len(val) >= min_len and not PLACEHOLDER_ONLY.match(val):
            return True
    if heading_re is not None:
        for m in heading_re.finditer(body):
            val = _section_text_after(body, m).strip(" .:-*")
            if len(val) >= min_len and not PLACEHOLDER_ONLY.match(val):
                return True
    return False


def has_mechanical_exemption(body: str) -> bool:
    return _has_substantive_field(body, MECHANICAL_RE, None, min_len=15)


def has_eval_record(body: str) -> bool:
    return _has_substantive_field(body, EVAL_INLINE_RE, EVAL_HEADING_RE, min_len=20)


def has_proof_record(body: str) -> bool:
    return has_eval_record(body) or _has_substantive_field(body, PROOF_INLINE_RE, PROOF_HEADING_RE, min_len=15)


def has_review_record(body: str) -> tuple[bool, str | None]:
    """Return (ok, error_if_not_ok)."""
    if FIXES_CHECKED_RE.search(body):
        return True, None
    if REVIEW_CLEAN_RE.search(body):
        return True, None
    if REVIEW_BLOCK_RE.search(body):
        return (
            False,
            "Review record shows BLOCK without `FIXES CHECKED @ <sha>`. Fix verified material findings and record `FIXES CHECKED @ <sha>` in the PR body.",
        )
    return (
        False,
        "Missing review record in the PR body. Include a review round record with an APPROVE/CONVERGED verdict or `FIXES CHECKED @ <sha>` after addressing findings.",
    )


def check_pr(files: list[str], body: str, repo_root: Path) -> list[str]:
    errors: list[str] = []
    clean_files = [f for f in files if f]
    if not clean_files:
        return ["No changed files detected for this pull request."]

    all_zero_round = all(is_zero_round_file(f) for f in clean_files)
    budget_zero = bool(BUDGET_ZERO_RE.search(body))

    if all_zero_round and budget_zero:
        pass  # explicitly marked 0-round and only docs/tests/assets changed
    else:
        review_ok, review_err = has_review_record(body)
        if not review_ok:
            if budget_zero and not all_zero_round:
                non_zero = [f for f in clean_files if not is_zero_round_file(f)][:5]
                errors.append(
                    "PR body declares `Review budget: 0`, which applies only to docs, tests, and icons; "
                    f"this PR modifies: {', '.join(non_zero)}. Include a review record in the PR body."
                )
            elif review_err:
                errors.append(review_err)

    touched_plugins = sorted({p for f in clean_files if (p := plugin_for_skill_change(f)) is not None})
    if touched_plugins:
        eval_skills = discover_eval_skills(repo_root)
        blind_needed = [p for p in touched_plugins if p in eval_skills]
        other_skills = [p for p in touched_plugins if p not in eval_skills]

        if blind_needed and not (has_eval_record(body) or has_mechanical_exemption(body)):
            errors.append(
                f"Skill change to {', '.join(blind_needed)} requires a blind eval result in the PR body "
                "(`## Eval` or `Eval: <summary and link to plan/results>`) per CLAUDE.md, or an explicit "
                "`Mechanical fix: <why no wording, rule, or model prompt text changed>`."
            )
        if other_skills and not (has_proof_record(body) or has_mechanical_exemption(body)):
            errors.append(
                f"Skill change to {', '.join(other_skills)} requires a micro-test or proof note in the PR body "
                "(`## Proof`, `Proof:`, `Micro-test:`, or `Eval:`) per CLAUDE.md, or an explicit "
                "`Mechanical fix: <reason>`."
            )

    return errors


def git_changed_files(repo_root: Path, base: str, head: str) -> list[str]:
    p = subprocess.run(
        ["git", "-C", str(repo_root), "diff", "--name-only", "-z", f"{base}...{head}"],
        capture_output=True,
        check=True,
    )
    return [x.decode("utf-8", errors="surrogateescape") for x in p.stdout.split(b"\0") if x]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Verify PR review record and skill eval/proof record.")
    ap.add_argument("--repo-root", default=".", help="Repository root (default: current directory)")
    ap.add_argument("--base", help="Base commit SHA for git diff")
    ap.add_argument("--head", help="Head commit SHA for git diff")
    ap.add_argument("--files-file", help="Path to newline-separated changed files (alternative to --base/--head)")
    ap.add_argument("--body-file", help="Path to PR body text (falls back to PR_BODY env var)")
    args = ap.parse_args(argv)

    repo_root = Path(args.repo_root).resolve()
    if args.files_file:
        files = [line.strip() for line in Path(args.files_file).read_text(encoding="utf-8").splitlines() if line.strip()]
    elif args.base and args.head:
        files = git_changed_files(repo_root, args.base, args.head)
    else:
        print("error: provide either --files-file or both --base and --head", file=sys.stderr)
        return 2

    if args.body_file:
        body = Path(args.body_file).read_text(encoding="utf-8")
    else:
        body = os.environ.get("PR_BODY", "")

    errors = check_pr(files, body, repo_root)
    if errors:
        for err in errors:
            print(f"::error::{err}", file=sys.stderr)
        print("See CLAUDE.md for contributor review and eval requirements.", file=sys.stderr)
        return 1

    print(f"PR check passed ({len(files)} changed file{'s' if len(files) != 1 else ''}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
