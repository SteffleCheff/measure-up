#!/usr/bin/env python3
"""Checks the bundled songs against docs/CONTENT.md.

Usage: python3 -I tools/check-content.py MeasureUp/Resources/Content
Exits with 1 when there are errors.
"""
import json
import re
import sys
from pathlib import Path

# Whole to 64th notes with no dot, one dot or two.
LENGTHS = [length * dots for length in (4, 2, 1, 0.5, 0.25, 0.125, 0.0625) for dots in (1, 1.5, 1.75)]
# Groups the app finds from the length alone, see `WrittenLength` in ScoreModels.swift.
COMMON_TUPLETS = [(3, 2), (5, 4), (7, 4), (9, 8)]
# The app keeps beats on a grid of this many steps, see `BeatGrid`.
TICKS = 10080
TOLERANCE = 0.001
TIME_SIGNATURES = {(2, 2), (3, 2), (4, 2), *((beats, 4) for beats in (2, 3, 4, 5, 6, 7, 9)),
                   *((beats, 8) for beats in (2, 3, 4, 5, 6, 7, 8, 9, 12)), (3, 16), (6, 16), (9, 16), (12, 16)}
DYNAMICS = {"ppp", "pp", "p", "mp", "mf", "f", "ff", "fff", "sf", "fp"}
SPANS = {"crescendo", "diminuendo", "slur", "pedal"}
ON_NOTES = {"staccato", "tenuto", "accent", "fermata", "trill", "mordent", "turn", "grace", "arpeggio"}
SUFFIXES = {"": [0, 4, 7], "m": [0, 3, 7], "7": [0, 4, 7, 10], "maj7": [0, 4, 7, 11], "m7": [0, 3, 7, 10],
            "dim": [0, 3, 6], "sus2": [0, 2, 7], "sus4": [0, 5, 7], "add9": [0, 4, 7, 2]}
LETTERS = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}

AREAS = ["technique", "reading", "rhythm", "harmony", "ear", "expression", "free", "practising"]

errors, warnings = [], []


def pitch_class(name):
    match = re.fullmatch(r"([A-G])([#b]?)", name)
    if not match:
        return None
    return (LETTERS[match[1]] + {"#": 1, "b": -1, "": 0}[match[2]]) % 12


def parse_chord(name):
    """Returns (pitch classes, bass) or None."""
    match = re.fullmatch(r"([A-G][#b]?)(maj7|m7|m|7|dim|sus2|sus4|add9|)(?:/([A-G][#b]?))?", name)
    if not match:
        return None
    root = pitch_class(match[1])
    tones = {(root + step) % 12 for step in SUFFIXES[match[2]]}
    bass = pitch_class(match[3]) if match[3] else None
    return tones | ({bass} if bass is not None else set()), bass


def load(path):
    try:
        return json.loads(path.read_text())
    except (OSError, json.JSONDecodeError) as error:
        errors.append(f"{path.name}: invalid JSON: {error}")
        return None


def need(data, fields, where):
    missing = [field for field in fields if field not in data]
    if missing:
        errors.append(f"{where}: missing {', '.join(missing)}")
    return not missing


def check_tempo(tempo, where):
    # type() and not isinstance(): true is an int in Python.
    if type(tempo) is not int or tempo <= 0:
        errors.append(f"{where}: tempo must be a positive whole number, not {json.dumps(tempo)}")


def is_length(beats):
    return any(abs(beats - length) < TOLERANCE for length in LENGTHS)


def is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def check_length(event, at):
    beats, tuplet = event["beats"], event.get("tuplet")
    if tuplet is None:
        if not is_length(beats) and not any(is_length(beats * many / time) for many, time in COMMON_TUPLETS):
            errors.append(f"{at}: beats {beats} is no note length, split it with a tie or add its tuplet")
    elif not (isinstance(tuplet, list) and len(tuplet) == 2 and all(type(part) is int and part > 0 for part in tuplet)):
        errors.append(f"{at}: tuplet must be two whole numbers like [3, 2]")
    elif not is_length(beats * tuplet[0] / tuplet[1]):
        errors.append(f"{at}: beats {beats} is no note length in a {tuplet[0]}:{tuplet[1]} group")
    # A group of 11 or 13 has no place on the grid, so only the common ones can be checked for lost decimals.
    if tuplet is None or tuplet[0] in (3, 5, 6, 7, 9):
        for field in ("start", "beats"):
            ticks = event[field] * TICKS
            if abs(ticks - round(ticks)) > 0.06:
                errors.append(f"{at}: {field} {event[field]} is off the beat, write at least 5 decimals")


def check_names(event, at):
    names = event["names"]
    if len(names) != len(event["midi"]):
        errors.append(f"{at}: names must have one name for each note of midi")
        return
    for name, note in zip(names, event["midi"]):
        match = re.fullmatch(r"([A-G])(#|##|b|bb|)", name)
        if not match or (LETTERS[match[1]] + match[2].count("#") - match[2].count("b") - note) % 12:
            errors.append(f"{at}: {name!r} is no name for midi {note}")


def check_signs(score, where, end):
    """The clefs and marks."""
    for field in ("clefs", "marks"):
        starts = [sign.get("start") for sign in score.get(field, [])]
        if not all(map(is_number, starts)):
            errors.append(f"{where}: each of {field} needs a start")
            return
        if starts != sorted(starts):
            errors.append(f"{where}: {field} are not sorted by start")
    for clef in score.get("clefs", []):
        if clef.get("hand") not in ("R", "L") or clef.get("clef") not in ("treble", "bass"):
            errors.append(f"{where}: clef at beat {clef['start']} needs hand R or L, and clef treble or bass")
    for mark in score.get("marks", []):
        at, kind = f"{where}: mark at beat {mark['start']}", mark.get("kind")
        if kind not in DYNAMICS | SPANS | ON_NOTES:
            errors.append(f"{at}: unknown kind {kind!r}")
        elif (kind in SPANS) != ("end" in mark):
            errors.append(f"{at}: {kind} {'needs an end' if kind in SPANS else 'has no end'}")
        elif "end" in mark and not mark["start"] <= mark["end"] <= end + TOLERANCE:
            errors.append(f"{at}: {kind} ends at {mark['end']}, outside the song or before it starts")
        if mark.get("hand", "R") not in ("R", "L"):
            errors.append(f"{at}: hand must be R or L")
        if (kind == "grace") != ("midi" in mark):
            errors.append(f"{at}: midi belongs to grace notes, and only to them")


def check_phrases(score, where):
    phrases = score.get("phrases")
    if phrases is None:
        return
    if not (isinstance(phrases, list) and phrases and all(isinstance(phrase, dict) and is_number(phrase.get("start"))
                                                          and type(phrase.get("sure")) is bool for phrase in phrases)):
        errors.append(f"{where}: phrases needs a start and sure (true or false) for each phrase")
        return
    starts = [phrase["start"] for phrase in phrases]
    if starts != sorted(set(starts)):
        errors.append(f"{where}: phrases are not sorted by start, or one is there twice")
    played = [event["start"] for event in score["events"] if not event.get("tie")]
    if starts[0] != min(played, default=None):
        errors.append(f"{where}: the first phrase must start on the first note")
    for start in starts:
        if start not in played:
            errors.append(f"{where}: phrase at beat {start} does not start on a played note")


def check_score(score, where):
    if not need(score, ["id", "title", "composer", "source", "key", "timeSignature", "tempo", "events"], where):
        return None
    if "difficulty" in score and not (isinstance(score["difficulty"], (int, float)) and 1 <= score["difficulty"] <= 4):
        errors.append(f"{where}: difficulty must be a number from 1 to 4")
    if "stage" in score and (type(score["stage"]) is not int or not 1 <= score["stage"] <= 8):
        errors.append(f"{where}: stage must be a whole number from 1 to 8")
    check_tempo(score["tempo"], where)
    for change in score.get("changes", []):
        if "tempo" in change:
            check_tempo(change["tempo"], f"{where}: change at beat {change['start']}")
    keys = [score["key"]] + [change["key"] for change in score.get("changes", []) if "key" in change]
    for key in keys:
        if pitch_class(key[:-1] if key.endswith("m") else key) is None:
            errors.append(f"{where}: unknown key {key}")
    if [change["start"] for change in score.get("changes", [])] != sorted(change["start"] for change in score.get("changes", [])):
        errors.append(f"{where}: changes are not sorted by start")
        return None
    # Each time signature with the beat and bar it starts at.
    meters = []
    for change in [{"start": 0, "timeSignature": score["timeSignature"]}] + score.get("changes", []):
        if meters and ((change["start"] - meters[-1][0]) / meters[-1][2]) % 1 > 1e-9:
            errors.append(f"{where}: change at beat {change['start']} is not on a bar line")
            return None
        signature = tuple(change.get("timeSignature", []))
        if not signature:
            continue
        if signature not in TIME_SIGNATURES:
            errors.append(f"{where}: time signature {list(signature)} not supported")
            return None
        first = meters[-1][1] + round((change["start"] - meters[-1][0]) / meters[-1][2]) if meters else 1
        meters.append((change["start"], first, signature[0] * 4 / signature[1]))

    def bar(beat):
        start, first, per_bar = [meter for meter in meters if meter[0] <= beat + 1e-9][-1]
        return first + int((beat - start) // per_bar + 1e-9)

    events = score["events"]
    if not events:
        errors.append(f"{where}: no events")
        return None
    for index, event in enumerate(events):
        at = f"{where}: event {index} (start {event.get('start')})"
        if not need(event, ["start", "beats", "midi", "hand"], at):
            return None
        if not (is_number(event["start"]) and is_number(event["beats"]) and event["start"] >= 0 and event["beats"] > 0):
            errors.append(f"{at}: start and beats must be numbers, start from 0 and beats above 0")
            return None
        check_length(event, at)
        if bar(event["start"] + TOLERANCE) != bar(event["start"] + event["beats"] - TOLERANCE):
            errors.append(f"{at}: crosses a bar line, split it with a tie")
        if event["hand"] not in ("R", "L"):
            errors.append(f"{at}: hand must be R or L")
        if not event["midi"] or any(type(note) is not int or not 21 <= note <= 108 for note in event["midi"]):
            errors.append(f"{at}: midi {event['midi']} outside the piano, 21-108")
            return None
        if len(set(event["midi"])) != len(event["midi"]):
            errors.append(f"{at}: midi {event['midi']} has a note twice")
        if event.get("voice", 1) not in (1, 2, 3):
            errors.append(f"{at}: voice must be 1, 2 or 3")
        if event.get("staff", "R") not in ("R", "L"):
            errors.append(f"{at}: staff must be R or L")
        if "names" in event:
            check_names(event, at)
        if "finger" in event and event["finger"] not in range(1, 6):
            errors.append(f"{at}: finger must be 1-5")
    for hand, voice in ((hand, voice) for hand in ("R", "L") for voice in (1, 2, 3)):
        own = sorted((event for event in events if event.get("hand") == hand and event.get("voice", 1) == voice), key=lambda event: event["start"])
        name = f"hand {hand}" + (f" voice {voice}" if voice > 1 else "")
        for before, after in zip(own, own[1:]):
            if after["start"] < before["start"] + before["beats"] - TOLERANCE:
                errors.append(f"{where}: {name} overlaps at beat {after['start']}, write the held note as another voice")
    for event in events:
        held = {note for other in events if other["hand"] == event["hand"]
                and abs(other["start"] + other["beats"] - event["start"]) < TOLERANCE for note in other["midi"]} if event.get("tie") else set()
        if event.get("tie") and not set(event["midi"]) <= held:
            errors.append(f"{where}: hand {event['hand']}, tie at beat {event['start']} does not continue the note before it")
    end = max(event["start"] + event["beats"] for event in events)
    check_signs(score, where, end)
    check_phrases(score, where)
    chords = score.get("chords", [])
    for index, chord in enumerate(chords):
        parsed = parse_chord(chord.get("name", ""))
        if parsed is None:
            errors.append(f"{where}: chord {chord.get('name')!r} cannot be parsed")
            continue
        left = [event for event in events if event.get("hand") == "L" and abs(event["start"] - chord.get("start", 0)) < TOLERANCE and not event.get("tie")]
        stray = {note % 12 for event in left for note in event["midi"]} - parsed[0]
        if stray:
            warnings.append(f"{where}: left hand at beat {chord['start']} has notes outside {chord['name']}")
    if [chord.get("start") for chord in chords] != sorted(chord.get("start", 0) for chord in chords):
        errors.append(f"{where}: chords are not sorted by start")
    return bar(end - TOLERANCE), events


def check_map(data, where):
    if not need(data, ["stages", "things"], where):
        return
    if [stage.get("number") for stage in data["stages"]] != list(range(1, 9)):
        errors.append(f"{where}: stages must be numbered 1 to 8, in order")
    seen, was, order = set(), set(), []
    for thing in data["things"]:
        at = f"{where}: thing {thing.get('id')}"
        if not need(thing, ["id", "stage", "area", "title", "why", "check"], at):
            continue
        if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", thing["id"]):
            errors.append(f"{at}: id must be lower-case words joined by hyphens")
        if thing["id"] in seen:
            errors.append(f"{at}: id is used twice")
        seen.add(thing["id"])
        if thing["area"] not in AREAS:
            errors.append(f"{at}: unknown area {thing['area']}")
            continue
        if thing["check"] not in ("full", "partly", "self"):
            errors.append(f"{at}: check must be full, partly or self")
        if thing.get("found", "notes") not in ("notes", "marks"):
            errors.append(f"{at}: found must be notes or marks")
        for skill in thing.get("was", []):
            if skill in was:
                errors.append(f"{at}: old skill {skill} is used twice")
            was.add(skill)
        order.append((thing["stage"], AREAS.index(thing["area"])))
    if order != sorted(order):
        errors.append(f"{where}: things must be sorted by stage, then by area")


NOTE = re.compile(r"(-|[A-G][#b]?\d(?:\+[A-G][#b]?\d)*)([whqest]?)(\.?)(?::([1-5]))?")
DRILL_LENGTHS = {"w": 4, "h": 2, "": 1, "q": 1, "e": 0.5, "s": 0.25, "t": 1 / 3}


def check_steps(data, things, where):
    ids = [step.get("id") for step in data.get("things", [])]
    if ids != things:
        errors.append(f"{where}: needs one entry for each thing of the map, in the same order")
    for step in data.get("things", []):
        at = f"{where}: thing {step.get('id')}"
        if not step.get("how"):
            errors.append(f"{at}: how is missing")
        demo = step.get("demo")
        if demo is None or not need(demo, ["key", "timeSignature", "tempo", "right"], at):
            continue
        beats, unit = demo["timeSignature"]
        bar, ends = beats * 4 / unit, set()
        for hand in ("right", "left"):
            time = 0
            for token in demo.get(hand, "").split():
                note = NOTE.fullmatch(token)
                if not note:
                    errors.append(f"{at}: cannot read {token}")
                    break
                length = DRILL_LENGTHS[note[2]] * (1.5 if note[3] else 1)
                if time % bar + length > bar + 0.01 and bar - time % bar > 0.01:
                    errors.append(f"{at}: {token} goes over a bar line")
                time += length
            if time:
                ends.add(round(time, 2))
        if len(ends) != 1 or abs(max(ends) / bar - round(max(ends) / bar)) > 0.01:
            errors.append(f"{at}: both hands must fill the same whole bars")


def main(root):
    root = Path(root)
    map_path = root / "learning-map.json"
    if map_path.exists():
        data = load(map_path)
        if data is not None:
            check_map(data, map_path.name)
            steps = load(root / "learning-steps.json")
            if steps is not None:
                check_steps(steps, [thing.get("id") for thing in data.get("things", [])], "learning-steps.json")
    songs = 0
    for path in sorted((root / "Scores").glob("*.json")):
        data = load(path)
        if data is None:
            continue
        if data.get("id") != path.stem:
            errors.append(f"{path.name}: id must match the file name")
        check_score(data, f"Scores/{path.name}")
        songs += 1
    for line in errors:
        print("ERROR", line)
    for line in warnings:
        print("WARN ", line)
    print(f"{songs} songs: {len(errors)} errors, {len(warnings)} warnings")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "MeasureUp/Resources/Content"))
