#!/usr/bin/env python3
"""Unit and workflow tests for scripts/pr-check/check_pr.py and .github/workflows/pr-check.yml."""
from __future__ import annotations

import io
import os
import re
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_pr as cp  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = REPO_ROOT / ".github" / "workflows" / "pr-check.yml"


def _git(cwd: Path, *args: str) -> str:
    p = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, check=True)
    return p.stdout.strip()


class CheckPrTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "plugins" / "humanize-writing" / "skills" / "humanize-writing").mkdir(parents=True)
        (self.root / "plugins" / "call-prep" / "skills" / "call-prep").mkdir(parents=True)
        (self.root / "plugins" / "custom-eval" / "skills" / "alt-dir" / "evals").mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def test_empty_files_refused(self):
        errs = cp.check_pr([], "Round 1: APPROVE", self.root)
        self.assertEqual(len(errs), 1)
        self.assertIn("No changed files", errs[0])

    def test_zero_round_allows_docs_icons_and_add_only_tests(self):
        body = "Review budget: 0\nDocs and new test."
        self.assertEqual(cp.check_pr([("M", "README.md"), ("A", "scripts/foo/test_bar.py"), ("M", "plugins/call-prep/icon.png")], body, self.root), [])

    def test_zero_round_rejects_modified_test_and_marketplace_and_claude_md(self):
        body = "Review budget: 0\n"
        for entry in [
            ("M", "scripts/pr-check/test_check_pr.py"),
            ("D", "scripts/pr-check/test_check_pr.py"),
            ("M", ".claude-plugin/marketplace.json"),
            ("M", "CLAUDE.md"),
            ("M", "plugins/call-prep/skills/call-prep/SKILL.md"),
        ]:
            with self.subTest(entry=entry):
                errs = cp.check_pr([entry], body, self.root)
                self.assertTrue(errs, f"expected error for {entry}")

    def test_review_record_strict_verdicts_and_table(self):
        head = "abcdef1234567890abcdef1234567890abcdef12"
        # Negated or casual prose must NOT pass
        self.assertTrue(cp.check_pr([("M", "scripts/x.py")], "## Review\nRound 1: BLOCK; not yet approved\n", self.root, head_sha=head))
        self.assertTrue(cp.check_pr([("M", "scripts/x.py")], "Updates the gauntlet skill so its output is clean.", self.root, head_sha=head))
        self.assertTrue(cp.check_pr([("M", "scripts/x.py")], "Round 1: APPROVE\nRound 2: BLOCK\n", self.root, head_sha=head))
        # Valid gauntlet table with APPROVE passes
        table_ok = "| Round | Scope | Claude | Codex |\n|---|---|---|---|\n| 1 | abcdef1 | APPROVE | APPROVE |\n"
        self.assertEqual(cp.check_pr([("M", "scripts/x.py")], table_ok, self.root, head_sha=head), [])
        # Table with one BLOCK requires FIXES CHECKED matching head SHA
        table_block = "| Round | Scope | Claude | Codex |\n|---|---|---|---|\n| 1 | 1111111 | APPROVE | BLOCK (1 high) |\n"
        self.assertTrue(cp.check_pr([("M", "scripts/x.py")], table_block, self.root, head_sha=head))
        self.assertTrue(cp.check_pr([("M", "scripts/x.py")], table_block + "\nFIXES CHECKED @ 9999999\n", self.root, head_sha=head))
        self.assertEqual(cp.check_pr([("M", "scripts/x.py")], table_block + f"\nFIXES CHECKED @ {head[:9]}\n", self.root, head_sha=head), [])

    def test_blind_eval_validation_and_multi_skill_coverage(self):
        # Missing eval fails
        errs = cp.check_pr([("M", "plugins/humanize-writing/skills/humanize-writing/SKILL.md")], "Round 1: APPROVE", self.root)
        self.assertEqual(len(errs), 1)
        # Empty inline field must not swallow next line
        body_nl = "Round 1: APPROVE\nEval:\nPassed 12/12 blind pairs against main at evals/run1.md\n"
        self.assertTrue(cp.check_pr([("M", "plugins/humanize-writing/skills/humanize-writing/SKILL.md")], body_nl, self.root))
        # Placeholder, failed, and missing-link evals fail
        for bad_eval in [
            "Eval: TODO",
            "Eval: N/A - skipped for now until next week",
            "Eval: Failed blind test against main (evals/run1.md)",
            "Eval: Passed 12/12 blind pairs against main with zero regressions",
        ]:
            with self.subTest(bad_eval=bad_eval):
                self.assertTrue(cp.check_pr([("M", "plugins/humanize-writing/skills/humanize-writing/SKILL.md")], f"Round 1: APPROVE\n{bad_eval}\n", self.root))
        # Passing eval with link passes
        good_eval = "Round 1: APPROVE\nEval: Passed 12/12 blind pairs against main (0 regressions); results in evals/hw-021.md\n"
        self.assertEqual(cp.check_pr([("M", "plugins/humanize-writing/skills/humanize-writing/SKILL.md")], good_eval, self.root), [])
        # Multi-skill PR covering only one skill fails
        two_files = [
            ("M", "plugins/humanize-writing/skills/humanize-writing/SKILL.md"),
            ("M", "plugins/gauntlet/skills/gauntlet/SKILL.md"),
        ]
        self.assertTrue(cp.check_pr(two_files, good_eval, self.root))
        both_eval = "Round 1: APPROVE\nEval: humanize-writing and gauntlet both passed 12/12 blind eval against main (evals/summary.md)\n"
        self.assertEqual(cp.check_pr(two_files, both_eval, self.root), [])

    def test_differently_named_skill_eval_dir_and_artwork_exemption(self):
        # plugins/custom-eval/skills/alt-dir/evals triggers blind eval discovery
        errs = cp.check_pr([("M", "plugins/custom-eval/skills/alt-dir/SKILL.md")], "Round 1: APPROVE", self.root)
        self.assertEqual(len(errs), 1)
        self.assertIn("blind eval", errs[0].lower())
        # Artwork under skills/ does NOT require eval/proof
        self.assertEqual(cp.check_pr([("M", "plugins/humanize-writing/skills/humanize-writing/diagram.png")], "Round 1: APPROVE", self.root), [])

    def test_proof_and_mechanical_boundaries(self):
        f = [("M", "plugins/call-prep/skills/call-prep/SKILL.md")]
        # Too short / placeholder fail
        self.assertTrue(cp.check_pr(f, "Round 1: APPROVE\nProof: ok\n", self.root))
        self.assertTrue(cp.check_pr(f, "Round 1: APPROVE\nProof: N/A - none\n", self.root))
        self.assertTrue(cp.check_pr(f, "Round 1: APPROVE\nMechanical fix: typo\n", self.root))
        # Substantive heading proof and mechanical fix pass
        self.assertEqual(cp.check_pr(f, "Round 1: APPROVE\n## Proof\nMicro-tested on 3 call briefs against main; output verified.\n", self.root), [])
        self.assertEqual(cp.check_pr(f, "Round 1: APPROVE\nMechanical fix: fixed broken relative path to template script.\n", self.root), [])

    def test_git_rename_and_base_eval_deletion_cannot_bypass(self):
        repo = self.root / "gitrepo"
        repo.mkdir()
        _git(repo, "init", "-b", "main")
        _git(repo, "config", "user.name", "Test")
        _git(repo, "config", "user.email", "test@example.com")
        skill_ref = repo / "plugins" / "humanize-writing" / "skills" / "humanize-writing" / "references" / "patterns.md"
        skill_ref.parent.mkdir(parents=True)
        skill_ref.write_text("Rule 1: avoid filler words.\n" * 20, encoding="utf-8")
        custom_eval = repo / "plugins" / "extra" / "evals" / "case.json"
        custom_eval.parent.mkdir(parents=True)
        custom_eval.write_text("{}\n", encoding="utf-8")
        extra_skill = repo / "plugins" / "extra" / "skills" / "extra" / "SKILL.md"
        extra_skill.parent.mkdir(parents=True)
        extra_skill.write_text("# extra\n", encoding="utf-8")
        _git(repo, "add", ".")
        _git(repo, "commit", "-m", "base")
        base_sha = _git(repo, "rev-parse", "HEAD")

        # Rename prompt file out to docs/ and delete evals/ while editing extra SKILL.md
        (repo / "docs").mkdir()
        _git(repo, "mv", str(skill_ref.relative_to(repo)), "docs/patterns.md")
        _git(repo, "rm", "-r", "plugins/extra/evals")
        extra_skill.write_text("# extra changed wording\n", encoding="utf-8")
        _git(repo, "add", ".")
        _git(repo, "commit", "-m", "pr")
        head_sha = _git(repo, "rev-parse", "HEAD")

        entries = cp.git_changed_entries(repo, base_sha, head_sha)
        paths = [p for _st, p in entries]
        self.assertIn("plugins/humanize-writing/skills/humanize-writing/references/patterns.md", paths)
        errs = cp.check_pr(entries, "Review budget: 0\n", repo, base_sha=base_sha, head_sha=head_sha)
        self.assertTrue(any("Review budget: 0" in e for e in errs))
        self.assertTrue(any("extra" in e and "humanize-writing" in e for e in errs), errs)

    def test_cli_exit_codes_and_workflow_command_escaping(self):
        # Escapes newlines/control chars in filename into one ::error:: line
        files_f = self.root / "files.txt"
        files_f.write_text("M\tscripts/ok.py\n", encoding="utf-8")
        body_f = self.root / "body.txt"
        body_f.write_text("No review here\n", encoding="utf-8")
        err_buf, out_buf = io.StringIO(), io.StringIO()
        with redirect_stderr(err_buf), redirect_stdout(out_buf):
            rc = cp.main(["--repo-root", str(self.root), "--files-file", str(files_f), "--body-file", str(body_f)])
        self.assertEqual(rc, 1)
        self.assertIn("::error::", err_buf.getvalue())

        escaped = cp.escape_workflow_cmd("bad\n::set-env name=X::1\r%25")
        self.assertNotIn("\n", escaped)
        self.assertNotIn("\r", escaped)
        self.assertIn("%0A", escaped)
        self.assertIn("%2525", escaped)

        body_f.write_text("Round 1: APPROVE\n", encoding="utf-8")
        out_buf = io.StringIO()
        with redirect_stdout(out_buf):
            rc_ok = cp.main(["--repo-root", str(self.root), "--files-file", str(files_f), "--body-file", str(body_f)])
        self.assertEqual(rc_ok, 0)


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.text = WORKFLOW.read_text(encoding="utf-8")

    def _steps(self) -> list[str]:
        body = self.text.split("\n    steps:\n", 1)[1]
        return re.split(r"\n      - ", "\n" + body)[1:]

    def test_trusted_base_branch_trigger_and_permissions(self):
        self.assertIn("pull_request:\n    types: [labeled]", self.text)
        self.assertNotIn("synchronize", self.text)
        self.assertNotIn("pull_request_target", self.text)
        self.assertIn("\npermissions:\n  contents: read\n", self.text)
        self.assertNotIn("write", self.text.split("\njobs:\n")[0])
        self.assertIn("ref: ${{ github.event.pull_request.base.ref }}", self.text)
        self.assertIn("persist-credentials: false", self.text)
        job = self.text.split("\njobs:\n")[1].split("\n    steps:\n", 1)[0]
        self.assertNotRegex(job, r"\n    if:")
        for s in self._steps():
            self.assertNotRegex(s, r"(^|\n)        if:|^if:")
            self.assertNotIn("continue-on-error", s)

    def test_ready_label_gate_script(self):
        first = self._steps()[0]
        self.assertIn("ADDED: ${{ github.event.label.name }}", first)
        m = re.search(r"run: \|\n((?:          .*\n?)+)", first)
        self.assertIsNotNone(m)
        script = "\n".join(line[10:] for line in m.group(1).rstrip("\n").split("\n"))
        ok_r = subprocess.run(["bash", "-e", "-c", script], env={**os.environ, "ADDED": "ready"}, capture_output=True, text=True)
        self.assertEqual(ok_r.returncode, 0)
        for bad_val in ("wip", ""):
            bad_r = subprocess.run(["bash", "-e", "-c", script], env={**os.environ, "ADDED": bad_val}, capture_output=True, text=True)
            self.assertEqual(bad_r.returncode, 1)
            self.assertIn("::error::", bad_r.stdout)


if __name__ == "__main__":
    unittest.main()
