#!/usr/bin/env python3
"""Tests tools/check-content.py with small songs it must accept or refuse.

Usage: python3 -I tools/test-check-content.py
"""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CHECK = Path(__file__).with_name("check-content.py")
WRONG_TEMPOS = [0, -60, 92.5, "120", True, None]


def check(tempo=100, changes=()):
    """Runs the check on one song of two bars and returns (exit code, output)."""
    song = {
        "id": "song", "title": "Song", "composer": "Nobody", "source": "Test",
        "key": "C", "timeSignature": [4, 4], "tempo": tempo, "changes": list(changes),
        "events": [{"start": start, "beats": 4, "midi": [60], "hand": "R"} for start in (0, 4)],
    }
    with tempfile.TemporaryDirectory() as root:
        scores = Path(root) / "Scores"
        scores.mkdir()
        (scores / "song.json").write_text(json.dumps(song))
        result = subprocess.run([sys.executable, "-I", str(CHECK), root], capture_output=True, text=True)
    return result.returncode, result.stdout + result.stderr


class TempoTests(unittest.TestCase):
    def test_accepts_a_positive_whole_number(self):
        code, output = check(tempo=100, changes=[{"start": 4, "tempo": 120}])
        self.assertEqual(code, 0, output)

    def test_accepts_a_change_without_a_tempo(self):
        code, output = check(changes=[{"start": 4, "key": "G"}])
        self.assertEqual(code, 0, output)

    def test_refuses_a_wrong_tempo_change(self):
        for tempo in WRONG_TEMPOS:
            with self.subTest(tempo=tempo):
                code, output = check(changes=[{"start": 4, "tempo": tempo}])
                self.assertEqual(code, 1, output)
                self.assertIn("change at beat 4: tempo must be a positive whole number", output)

    def test_refuses_a_wrong_tempo_at_the_start(self):
        for tempo in WRONG_TEMPOS:
            with self.subTest(tempo=tempo):
                code, output = check(tempo=tempo)
                self.assertEqual(code, 1, output)
                self.assertIn("song.json: tempo must be a positive whole number", output)


if __name__ == "__main__":
    unittest.main()
