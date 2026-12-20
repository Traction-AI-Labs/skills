#!/usr/bin/env python3
"""Pull request merge gate for Traction-AI-Labs/skills.

Checks two contributor requirements (see CLAUDE.md):
  1. Review record: every pull request touching skills, scripts, workflows, marketplace metadata,
     modified/deleted tests, or contributor rules carries a review record in its PR body
     (approving/converged review, or a blocked review followed by `FIXES CHECKED @ <sha>`
     matching the PR head SHA). `Review budget: 0` is accepted only when every changed entry
     is documentation, plugin icons, or add-only (`A`) test files.
  2. Eval / verification result:
     - Model-facing changes to a blind-eval skill (`gauntlet`, `doc-gauntlet`, `humanize-writing`,
       or any plugin containing an `eval/` or `evals/` folder on either base or head) require a
       passing eval record with a plan/results reference, unless an explicit `Mechanical fix:`
       reason explains why no wording, rule, or prompt text sent to a model changed.
     - Model-facing changes to other skills under `plugins/<name>/` require a proof/micro-test
       note or an explicit `Mechanical fix:` reason.
     - Multi-skill pull requests must name each changed skill in the evidence.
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
    "humanize-writing",
})

ZERO_ROUND_EXACT = frozenset({
    "README.md",
    "CHANGELOG.md",
    "NOTICE.md",
    "PRIVACY.md",
    "LICENSE",
})

ASSET_EXTS = frozenset({".png", ".svg", ".ico", ".webp", ".jpg", ".jpeg", ".gif"})

PLACEHOLDER_ONLY = re.compile(
    r"^(?:todo|tbd|n/?a|none|pending|skipped|later|wip|not\s+run|untested|will\s+run(?:\s+later)?|"
    r"n/?a\s*[-–—:/]\s*.*|\.+|-+)\s*\.?$",
    re.I,
)
EVAL_FAIL_RE = re.compile(
    r"\b(?:failed|did\s+not\s+pass|rejected|not\s+run|untested|pending|inconclusive)\b",
    re.I,
)
EVAL_PASS_RE = re.compile(
    r"\b(?:pass(?:ed|es|ing)?|beat(?:s)?|as\s+good\s+as|matched|met\s+(?:the\s+)?(?:bar|rule|target)|"
    r"no\s+regressions?|0\s+regressions?|better\s+than\s+main|win\s+rate|\d+/\d+)\b",
    re.I,
)
EVIDENCE_LINK_RE = re.compile(
    r"(?:https?://\S+|`?[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\.[A-Za-z0-9]+`?|"
    r"`?(?:evals?|results?|plans?|docs)/[A-Za-z0-9_./-]+`?|#\d+)",
    re.I,
)

BUDGET_ZERO_RE = re.compile(r"^[ \t]*review[ \t]+budget[ \t]*:[ \t]*0\b", re.I | re.M)
FIXES_CHECKED_RE = re.compile(r"\bfixes[ \t]+checked[ \t]*@[ \t]*`?([0-9a-f]{7,40})`?", re.I)
LINE_VERDICT_RE = re.compile(
    r"^[ \t]*(?:[-*][ \t]+)?(?:\*\*|__)?(?:round[ \t]+\d+|review(?:\s+record)?|gauntlet|doc-gauntlet|"
    r"claude|codex|grok)(?:\*\*|__)?[ \t]*:[ \t]*(APPROVE|APPROVED|CONVERGED|BLOCK|BLOCKED)\b",
    re.I | re.M,
)
TABLE_ROW_RE = re.compile(r"^[ \t]*\|(.+)\|[ \t]*$", re.M)

MECHANICAL_RE = re.compile(r"^[ \t]*(?:\*\*|__)?mechanical[ \t]+fix(?:\*\*|__)?[ \t]*:[ \t]*([^\n]+)$", re.I | re.M)
EVAL_INLINE_RE = re.compile(
    r"^[ \t]*(?:\*\*|__)?(?:blind[ \t]+eval|eval[ \t]+result|eval)(?:\*\*|__)?[ \t]*:[ \t]*([^\n]+)$",
    re.I | re.M,
)
EVAL_HEADING_RE = re.compile(r"^[ \t]*#{2,6}[ \t]+(?:blind[ \t]+eval|eval(?:\s+results?)?)[ \t]*$", re.I | re.M)
PROOF_INLINE_RE = re.compile(
    r"^[ \t]*(?:\*\*|__)?(?:micro-?test|proof|tests?|verification)(?:\*\*|__)?[ \t]*:[ \t]*([^\n]+)$",
    re.I | re.M,
)
PROOF_HEADING_RE = re.compile(r"^[ \t]*#{2,6}[ \t]+(?:micro-?test|proof|tests?|verification)[ \t]*$", re.I | re.M)


def escape_workflow_cmd(text: str) -> str:
    """Escape text for GitHub Actions workflow commands (`::error::...`) on a single line."""
    sanitized = "".join(ch if (ch >= " " or ch in "\t\n\r") else f"\\x{ord(ch):02x}" for ch in text)
    return sanitized.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def format_path_safe(path: str) -> str:
    """Render a contributor-controlled path safely on one line."""
    return repr(path)[1:-1] if any(ord(c) < 0x20 or c in "\r\n" for c in path) else path


def is_test_path(path: str) -> bool:
    name = Path(path).name
    return (
        name.startswith("test_")
        or name.endswith("_test.py")
        or ".test." in name
        or ".spec." in name
        or "/tests/" in f"/{path}"
    )


def is_zero_round_entry(status: str, path: str) -> bool:
    """Zero-round changes: root/docs documentation, plugin icons, and add-only (`A`) test files."""
    if path in ZERO_ROUND_EXACT:
        return True
    if path.startswith("docs/"):
        return True
    parts = Path(path).parts
    if len(parts) == 3 and parts[0] == "plugins" and parts[2] in ("icon.png", "README.md", "LICENSE"):
        return True
    if is_test_path(path):
        return status.upper().startswith("A")
    return False


def plugin_for_skill_change(path: str) -> str | None:
    """Return the plugin name if `path` changes a skill's model-facing rules, prompts, references, or non-test scripts."""
    parts = Path(path).parts
    if len(parts) < 4 or parts[0] != "plugins":
        return None
    plugin = parts[1]
    if is_test_path(path):
        return None
    suffix = Path(path).suffix.lower()
    name = Path(path).name
    if suffix in ASSET_EXTS or name in ("README.md", "LICENSE"):
        return None
    if parts[2] == "skills":
        return plugin
    if parts[2] == "scripts" and suffix != ".md":
        return plugin
    return None


def _eval_plugins_from_paths(paths: list[str]) -> set[str]:
    found: set[str] = set()
    for p in paths:
        parts = Path(p).parts
        if len(parts) >= 3 and parts[0] == "plugins":
            if any(seg in ("eval", "evals") for seg in parts[2:-1]):
                found.add(parts[1])
    return found


def discover_eval_skills(repo_root: Path, base_sha: str | None = None) -> set[str]:
    """Return blind-eval plugins from the fixed list plus eval/evals folders in base_sha and repo_root."""
    skills = set(BLIND_EVAL_SKILLS)
    plugins_dir = repo_root / "plugins"
    if plugins_dir.is_dir():
        for entry in plugins_dir.iterdir():
            if not entry.is_dir():
                continue
            for root, dirs, _files in os.walk(entry):
                if any(d in ("eval", "evals") for d in dirs):
                    skills.add(entry.name)
                    break
    if base_sha:
        p = subprocess.run(
            ["git", "-C", str(repo_root), "ls-tree", "-r", "--name-only", "-z", base_sha, "plugins"],
            capture_output=True,
            check=False,
        )
        if p.returncode == 0:
            base_paths = [x.decode("utf-8", errors="surrogateescape") for x in p.stdout.split(b"\0") if x]
            skills.update(_eval_plugins_from_paths(base_paths))
    return skills


def _section_text_after(body: str, heading_match: re.Match[str]) -> str:
    rest = body[heading_match.end():]
    next_heading = re.search(r"^[ \t]*#{1,6}[ \t]+", rest, re.M)
    chunk = rest[: next_heading.start()] if next_heading else rest
    return " ".join(chunk.split()).strip()


def _extract_field_values(
    body: str,
    inline_re: re.Pattern[str],
    heading_re: re.Pattern[str] | None,
) -> list[str]:
    values: list[str] = []
    for m in inline_re.finditer(body):
        val = " ".join(m.group(1).split()).strip(" .:-*")
        if val:
            values.append(val)
    if heading_re is not None:
        for m in heading_re.finditer(body):
            val = _section_text_after(body, m).strip(" .:-*")
            if val:
                values.append(val)
    return values


def _covers_required_plugins(combined: str, required_plugins: list[str]) -> bool:
    if len(required_plugins) <= 1:
        return True
    low = combined.lower()
    return all(re.search(rf"(?<![a-z0-9-]){re.escape(p.lower())}(?![a-z0-9-])", low) for p in required_plugins)


def _valid_substantive_values(values: list[str], min_len: int) -> list[str]:
    out: list[str] = []
    for val in values:
        if PLACEHOLDER_ONLY.match(val):
            continue
        if len(val) >= min_len:
            out.append(val)
    return out


def has_mechanical_exemption(body: str, required_plugins: list[str] | None = None) -> bool:
    vals = _valid_substantive_values(_extract_field_values(body, MECHANICAL_RE, None), min_len=15)
    if not vals:
        return False
    return _covers_required_plugins(" ".join(vals), required_plugins or [])


def has_eval_record(body: str, required_plugins: list[str] | None = None) -> tuple[bool, str | None]:
    vals = _valid_substantive_values(_extract_field_values(body, EVAL_INLINE_RE, EVAL_HEADING_RE), min_len=20)
    if not vals:
        return False, None
    passing: list[str] = []
    saw_fail = False
    saw_missing_link = False
    for val in vals:
        if EVAL_FAIL_RE.search(val):
            saw_fail = True
            continue
        if not EVAL_PASS_RE.search(val):
            saw_fail = True
            continue
        if not EVIDENCE_LINK_RE.search(val):
            saw_missing_link = True
            continue
        passing.append(val)
    if not passing:
        if saw_missing_link:
            return False, "Eval record must link to the eval plan/results (URL, file path, or PR reference)."
        if saw_fail:
            return False, "Eval record must show a passing result against main (not failed, pending, or unrun)."
        return False, None
    if not _covers_required_plugins(" ".join(passing), required_plugins or []):
        return (
            False,
            f"Multi-skill PR must name each blind-eval skill in its eval record: {', '.join(required_plugins or [])}.",
        )
    return True, None


def has_proof_record(body: str, required_plugins: list[str] | None = None) -> tuple[bool, str | None]:
    eval_ok, _ = has_eval_record(body, required_plugins)
    if eval_ok:
        return True, None
    vals = _valid_substantive_values(_extract_field_values(body, PROOF_INLINE_RE, PROOF_HEADING_RE), min_len=15)
    vals.extend(_valid_substantive_values(_extract_field_values(body, EVAL_INLINE_RE, EVAL_HEADING_RE), min_len=20))
    passing = [v for v in vals if not EVAL_FAIL_RE.search(v)]
    if not passing:
        return False, None
    if not _covers_required_plugins(" ".join(passing), required_plugins or []):
        return (
            False,
            f"Multi-skill PR must name each changed skill in its proof/micro-test record: {', '.join(required_plugins or [])}.",
        )
    return True, None


def _sha_matches_head(recorded_sha: str, head_sha: str | None) -> bool:
    if not head_sha:
        return True
    rec = recorded_sha.lower()
    head = head_sha.lower()
    return head.startswith(rec) or rec == head


def _collect_verdicts(body: str) -> list[tuple[int, str]]:
    """Return ordered list of (offset, 'APPROVE' | 'BLOCK') from structured review lines and review tables."""
    events: list[tuple[int, str]] = []
    for m in LINE_VERDICT_RE.finditer(body):
        tok = m.group(1).upper()
        kind = "BLOCK" if tok.startswith("BLOCK") else "APPROVE"
        events.append((m.start(), kind))
    for m in TABLE_ROW_RE.finditer(body):
        cells = [c.strip() for c in m.group(1).split("|")]
        if all(re.fullmatch(r":?-+:?", c) for c in cells if c):
            continue
        saw_block = False
        saw_approve = False
        for cell in cells:
            clean = cell.strip("*`_ ")
            if re.match(r"^BLOCK(?:ED)?(?:\b|\s|\()", clean, re.I):
                saw_block = True
            elif re.match(r"^(?:APPROVE(?:D)?|CONVERGED)(?:\b|\s|\()", clean, re.I):
                saw_approve = True
        if saw_block:
            events.append((m.start(), "BLOCK"))
        elif saw_approve:
            events.append((m.start(), "APPROVE"))
    events.sort(key=lambda item: item[0])
    return events


def has_review_record(body: str, head_sha: str | None = None) -> tuple[bool, str | None]:
    """Return (ok, error_if_not_ok)."""
    verdicts = _collect_verdicts(body)
    fixes = [(m.start(), m.group(1)) for m in FIXES_CHECKED_RE.finditer(body)]

    block_offsets = [pos for pos, kind in verdicts if kind == "BLOCK"]
    approve_offsets = [pos for pos, kind in verdicts if kind == "APPROVE"]

    if block_offsets:
        last_block = block_offsets[-1]
        after_block = [(pos, sha) for pos, sha in fixes if pos > last_block]
        if not after_block:
            return (
                False,
                "Review record shows BLOCK without a subsequent `FIXES CHECKED @ <sha>`. Fix verified material findings and record `FIXES CHECKED @ <head-sha>` in the PR body.",
            )
        latest_sha = after_block[-1][1]
        if not _sha_matches_head(latest_sha, head_sha):
            return (
                False,
                f"`FIXES CHECKED @ {latest_sha}` does not match PR head `{head_sha[:12] if head_sha else ''}`. Re-verify fixes on the current head and update `FIXES CHECKED @ <head-sha>`.",
            )
        return True, None

    if approve_offsets:
        return True, None

    if fixes:
        latest_sha = fixes[-1][1]
        if not _sha_matches_head(latest_sha, head_sha):
            return (
                False,
                f"`FIXES CHECKED @ {latest_sha}` does not match PR head `{head_sha[:12] if head_sha else ''}`.",
            )
        return True, None

    return (
        False,
        "Missing review record in the PR body. Include a structured review verdict (`Round 1: APPROVE`, a review table, or `Round 1: BLOCK` followed by `FIXES CHECKED @ <head-sha>`).",
    )


def _normalize_entries(files_or_entries: list[str] | list[tuple[str, str]]) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    for item in files_or_entries:
        if isinstance(item, tuple):
            status, path = item
            if path:
                out.append((status, path))
        elif item:
            out.append(("M", item))
    return out


def check_pr(
    files_or_entries: list[str] | list[tuple[str, str]],
    body: str,
    repo_root: Path,
    *,
    base_sha: str | None = None,
    head_sha: str | None = None,
) -> list[str]:
    errors: list[str] = []
    entries = _normalize_entries(files_or_entries)
    if not entries:
        return ["No changed files detected for this pull request."]

    all_zero_round = all(is_zero_round_entry(st, p) for st, p in entries)
    budget_zero = bool(BUDGET_ZERO_RE.search(body))

    if all_zero_round and budget_zero:
        pass  # explicitly marked 0-round and only docs, icons, or add-only tests changed
    else:
        review_ok, review_err = has_review_record(body, head_sha=head_sha)
        if not review_ok:
            if budget_zero and not all_zero_round:
                non_zero = [format_path_safe(p) for st, p in entries if not is_zero_round_entry(st, p)][:5]
                errors.append(
                    "PR body declares `Review budget: 0`, which applies only to docs, plugin icons, and add-only tests; "
                    f"this PR changes: {', '.join(non_zero)}. Include a review record in the PR body."
                )
            elif review_err:
                errors.append(review_err)

    touched_plugins = sorted({p for _st, f in entries if (p := plugin_for_skill_change(f)) is not None})
    if touched_plugins:
        eval_skills = discover_eval_skills(repo_root, base_sha=base_sha)
        blind_needed = [p for p in touched_plugins if p in eval_skills]
        other_skills = [p for p in touched_plugins if p not in eval_skills]

        if blind_needed:
            if not has_mechanical_exemption(body, blind_needed):
                eval_ok, eval_err = has_eval_record(body, blind_needed)
                if not eval_ok:
                    errors.append(
                        eval_err
                        or f"Skill change to {', '.join(blind_needed)} requires a passing blind eval result in the PR body "
                        "(`## Eval` or `Eval: <passing summary and link to plan/results>`) per CLAUDE.md, or an explicit "
                        "`Mechanical fix: <why no wording, rule, or model prompt text changed>`."
                    )
        if other_skills:
            if not has_mechanical_exemption(body, other_skills):
                proof_ok, proof_err = has_proof_record(body, other_skills)
                if not proof_ok:
                    errors.append(
                        proof_err
                        or f"Skill change to {', '.join(other_skills)} requires a micro-test or proof note in the PR body "
                        "(`## Proof`, `Proof:`, `Micro-test:`, or `Eval:`) per CLAUDE.md, or an explicit "
                        "`Mechanical fix: <reason>`."
                    )

    return errors


def git_changed_entries(repo_root: Path, base: str, head: str) -> list[tuple[str, str]]:
    """Return (status, path) pairs from `git diff --name-status --no-renames -z base...head`."""
    p = subprocess.run(
        ["git", "-C", str(repo_root), "diff", "--name-status", "--no-renames", "-z", f"{base}...{head}"],
        capture_output=True,
        check=True,
    )
    tokens = [x.decode("utf-8", errors="surrogateescape") for x in p.stdout.split(b"\0") if x]
    entries: list[tuple[str, str]] = []
    i = 0
    while i + 1 < len(tokens):
        entries.append((tokens[i], tokens[i + 1]))
        i += 2
    return entries


def git_changed_files(repo_root: Path, base: str, head: str) -> list[str]:
    return [path for _status, path in git_changed_entries(repo_root, base, head)]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Verify PR review record and skill eval/proof record.")
    ap.add_argument("--repo-root", default=".", help="Repository root (default: current directory)")
    ap.add_argument("--base", help="Base commit SHA for git diff")
    ap.add_argument("--head", help="Head commit SHA for git diff")
    ap.add_argument("--files-file", help="Path to newline-separated changed files (alternative to --base/--head)")
    ap.add_argument("--body-file", help="Path to PR body text (falls back to PR_BODY env var)")
    args = ap.parse_args(argv)

    repo_root = Path(args.repo_root).resolve()
    base_sha = args.base
    head_sha = args.head
    if args.files_file:
        entries: list[tuple[str, str]] = []
        for raw_line in Path(args.files_file).read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line:
                continue
            if "\t" in line:
                st, p = line.split("\t", 1)
                entries.append((st, p))
            else:
                entries.append(("M", line))
    elif base_sha and head_sha:
        entries = git_changed_entries(repo_root, base_sha, head_sha)
    else:
        print("error: provide either --files-file or both --base and --head", file=sys.stderr)
        return 2

    if args.body_file:
        body = Path(args.body_file).read_text(encoding="utf-8")
    else:
        body = os.environ.get("PR_BODY", "")

    errors = check_pr(entries, body, repo_root, base_sha=base_sha, head_sha=head_sha)
    if errors:
        for err in errors:
            print(f"::error::{escape_workflow_cmd(err)}", file=sys.stderr)
        print("See CLAUDE.md for contributor review and eval requirements.", file=sys.stderr)
        return 1

    print(f"PR check passed ({len(entries)} changed file{'s' if len(entries) != 1 else ''}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
