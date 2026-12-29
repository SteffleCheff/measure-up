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


def note(start, beats, midi=60, hand="R", **fields):
    return {"start": start, "beats": beats, "midi": [midi], "hand": hand, **fields}


def check(tempo=100, changes=(), events=None, **fields):
    """Runs the check on one song, of two bars without `events`, and returns (exit code, output)."""
    song = {
        "id": "song", "title": "Song", "composer": "Nobody", "source": "Test",
        "key": "C", "timeSignature": [4, 4], "tempo": tempo, "changes": list(changes),
        "events": [note(start, 4) for start in (0, 4)] if events is None else events, **fields,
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


class PhraseTests(unittest.TestCase):
    def test_accepts_starts_on_played_notes(self):
        code, output = check(phrases=[{"start": 0, "sure": True}, {"start": 4, "sure": False}])
        self.assertEqual(code, 0, output)

    def test_refuses_wrong_phrases(self):
        first = {"start": 0, "sure": True}
        for message, phrases in [
            ("needs a start and sure", []),
            ("needs a start and sure", [{"start": 0}]),
            ("not sorted by start", [first, first]),
            ("must start on the first note", [{"start": 4, "sure": True}]),
            ("phrase at beat 2 does not start on a played note", [first, {"start": 2, "sure": True}]),
        ]:
            with self.subTest(phrases=phrases):
                code, output = check(phrases=phrases)
                self.assertEqual(code, 1, output)
                self.assertIn(message, output)

    def test_refuses_a_start_on_a_held_note(self):
        code, output = check(events=[note(0, 4), note(4, 4, tie=True)], phrases=[{"start": 0, "sure": True}, {"start": 4, "sure": True}])
        self.assertEqual(code, 1, output)
        self.assertIn("phrase at beat 4 does not start on a played note", output)


class RhythmTests(unittest.TestCase):
    def assert_accepts(self, events, **fields):
        code, output = check(events=events, **fields)
        self.assertEqual(code, 0, output)

    def assert_refuses(self, message, events, **fields):
        code, output = check(events=events, **fields)
        self.assertEqual(code, 1, output)
        self.assertIn(message, output)

    def test_accepts_triplets_with_and_without_the_tuplet(self):
        triplet = [(0, 0.33333), (0.33333, 0.33333), (0.66667, 0.33333)]
        self.assert_accepts([note(*each) for each in triplet])
        self.assert_accepts([note(*each, tuplet=[3, 2]) for each in triplet])

    def test_accepts_a_dotted_note_in_a_triplet(self):
        self.assert_accepts([note(0, 0.5, tuplet=[3, 2]), note(0.5, 0.16667, tuplet=[3, 2]), note(0.66667, 0.33333, tuplet=[3, 2])])

    def test_accepts_eleven_notes_in_a_beat(self):
        self.assert_accepts([note(round(index / 11, 5), 0.09091, tuplet=[11, 8]) for index in range(11)])

    def test_accepts_short_and_double_dotted_notes(self):
        self.assert_accepts([note(0, 1.75), note(1.75, 0.125), note(1.875, 0.0625), note(1.9375, 0.0625)])

    def test_refuses_lost_decimals(self):
        self.assert_refuses("write at least 5 decimals", [note(0, 0.33333), note(0.333, 0.33333)])

    def test_refuses_a_length_that_is_no_note(self):
        self.assert_refuses("is no note length", [note(0, 2.5)])
        self.assert_refuses("in a 3:2 group", [note(0, 1.2, tuplet=[3, 2])])

    def test_two_voices_may_overlap_and_one_may_not(self):
        self.assert_accepts([note(0, 4, 60, voice=2), note(0, 1, 72), note(1, 1, 74)])
        self.assert_refuses("overlaps at beat 1", [note(0, 4), note(1, 1, 74)])

    def test_a_tie_continues_a_note_of_the_same_hand(self):
        chord = {"start": 0, "beats": 4, "midi": [60, 64], "hand": "R"}
        self.assert_accepts([chord, note(4, 1, 64, tie=True)])
        self.assert_accepts([chord, note(4, 1, 64, tie=True, voice=2)])
        for wrong in (note(4, 1, 65, tie=True), note(4.5, 1, 64, tie=True), note(4, 1, 64, "L", tie=True)):
            self.assert_refuses("does not continue", [chord, wrong])

    def test_a_tied_chord_may_hold_keys_that_went_down_one_after_the_other(self):
        self.assert_accepts([note(0, 1, 60), note(1, 1, 64), note(1, 1, 60, tie=True, voice=2),
                             {"start": 2, "beats": 2, "midi": [60, 64], "hand": "R", "tie": True}])

    def test_accepts_large_metres(self):
        for signature, beats in (([9, 8], 3), ([6, 4], 6), ([2, 2], 4), ([9, 16], 1.5)):
            with self.subTest(signature=signature):
                self.assert_accepts([note(0, beats)], timeSignature=signature)
        self.assert_refuses("not supported", [note(0, 1)], timeSignature=[13, 4])


class SignTests(unittest.TestCase):
    def test_accepts_clefs_marks_and_names(self):
        code, output = check(events=[note(0, 4, 63, names=["D#"], staff="L")], clefs=[{"start": 0, "hand": "L", "clef": "treble"}],
                             marks=[{"kind": "p", "start": 0}, {"kind": "slur", "start": 0, "end": 4, "hand": "R"},
                                    {"kind": "grace", "start": 0, "hand": "R", "midi": [62]}])
        self.assertEqual(code, 0, output)

    def test_refuses_wrong_signs(self):
        for message, fields in {
            "unknown kind": {"marks": [{"kind": "loud", "start": 0}]},
            "needs an end": {"marks": [{"kind": "pedal", "start": 0}]},
            "outside the song": {"marks": [{"kind": "slur", "start": 0, "end": 99}]},
            "midi belongs to grace": {"marks": [{"kind": "grace", "start": 0}]},
            "clef treble or bass": {"clefs": [{"start": 0, "hand": "L", "clef": "alto"}]},
            "is no name for midi": {"events": [note(0, 4, 63, names=["D"])]},
        }.items():
            with self.subTest(message=message):
                code, output = check(**fields)
                self.assertEqual(code, 1, output)
                self.assertIn(message, output)


if __name__ == "__main__":
    unittest.main()
