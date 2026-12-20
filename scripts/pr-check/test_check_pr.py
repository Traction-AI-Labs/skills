#!/usr/bin/env python3
"""Unit tests for scripts/pr-check/check_pr.py."""
from __future__ import annotations

import importlib.util
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("check_pr", HERE / "check_pr.py")
cp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cp)


class CheckPrTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_blind_eval_skill_requires_review_and_eval(self):
        files = ["plugins/humanize-writing/skills/humanize-writing/SKILL.md"]
        # Neither review nor eval -> 2 errors
        errs = cp.check_pr(files, "Updated wording.", self.root)
        self.assertEqual(len(errs), 2)

        # Review present, eval missing -> 1 error
        body_no_eval = "## Review\nRound 1: APPROVE\n"
        errs = cp.check_pr(files, body_no_eval, self.root)
        self.assertEqual(len(errs), 1)
        self.assertIn("humanize-writing", errs[0])
        self.assertIn("blind eval", errs[0])

        # Placeholder eval refused
        errs = cp.check_pr(files, body_no_eval + "\nEval: TODO\n", self.root)
        self.assertEqual(len(errs), 1)

        # Review + real eval passes
        body_ok = (
            "## Review\nRound 1: BLOCK, fixed and verified.\nFIXES CHECKED @ abcdef1\n\n"
            "## Eval\nBlind text_eval against main on 12 drafts: 0/36 additions vs 1/36 on main, 8/12 blind picks won (plan/results linked).\n"
        )
        self.assertEqual(cp.check_pr(files, body_ok, self.root), [])

        # Review + mechanical fix exemption passes
        body_mech = (
            "## Review\nRound 1: CONVERGED\n\n"
            "Mechanical fix: fixed broken relative link in SKILL.md; no wording or rule text changed.\n"
        )
        self.assertEqual(cp.check_pr(files, body_mech, self.root), [])

    def test_plugin_with_eval_directory_is_automatically_eval_required(self):
        (self.root / "plugins" / "custom-skill" / "evals").mkdir(parents=True)
        files = ["plugins/custom-skill/skills/custom-skill/SKILL.md"]
        errs = cp.check_pr(files, "## Review\nRound 1: APPROVE\n\nProof: ran a quick smoke check.\n", self.root)
        self.assertEqual(len(errs), 1)
        self.assertIn("custom-skill", errs[0])
        self.assertIn("blind eval", errs[0])

    def test_other_skill_requires_review_and_proof_or_mechanical(self):
        files = ["plugins/call-prep/skills/call-prep/SKILL.md"]
        # Review only, no proof -> fails
        errs = cp.check_pr(files, "## Review\nRound 1: APPROVE\n", self.root)
        self.assertEqual(len(errs), 1)
        self.assertIn("call-prep", errs[0])

        # Review + proof -> passes
        body_ok = "## Review\nRound 1: APPROVE\n\n**Proof:** Micro-test on 3 call briefs passed with zero empty pages.\n"
        self.assertEqual(cp.check_pr(files, body_ok, self.root), [])

    def test_review_block_without_fixes_checked_fails(self):
        files = ["scripts/pr-check/check_pr.py"]
        errs = cp.check_pr(files, "## Review\nRound 1: BLOCK on 2 findings.\n", self.root)
        self.assertEqual(len(errs), 1)
        self.assertIn("FIXES CHECKED", errs[0])

        errs_ok = cp.check_pr(files, "## Review\nRound 1: BLOCK, fixed.\nFIXES CHECKED @ 12345678\n", self.root)
        self.assertEqual(errs_ok, [])

    def test_zero_round_allowed_only_for_docs_tests_and_assets(self):
        self.assertEqual(
            cp.check_pr(["README.md", "plugins/call-prep/scripts/test_check_prep.py"], "Review budget: 0\n", self.root),
            [],
        )
        # Disallowed when touching SKILL.md or workflow or non-test script
        for path in [
            "plugins/gauntlet/skills/gauntlet/SKILL.md",
            ".github/workflows/pr-check.yml",
            "CLAUDE.md",
            "scripts/pr-check/check_pr.py",
        ]:
            errs = cp.check_pr([path], "Review budget: 0\n", self.root)
            self.assertTrue(errs, f"expected failure for {path}")
            self.assertIn("Review budget: 0", errs[0])

    def test_git_changed_files_handles_unicode_and_spaces(self):
        repo = self.root / "repo"
        repo.mkdir()
        subprocess.run(["git", "init", "-q", "-b", "main"], cwd=repo, check=True)
        (repo / "README.md").write_text("base\n", encoding="utf-8")
        subprocess.run(["git", "add", "README.md"], cwd=repo, check=True)
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base"], cwd=repo, check=True)
        base = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=repo, text=True).strip()
        target = repo / "docs" / "café note.md"
        target.parent.mkdir(parents=True)
        target.write_text("hi\n", encoding="utf-8")
        subprocess.run(["git", "add", "."], cwd=repo, check=True)
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "add"], cwd=repo, check=True)
        head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=repo, text=True).strip()
        self.assertEqual(cp.git_changed_files(repo, base, head), ["docs/café note.md"])


if __name__ == "__main__":
    unittest.main()
