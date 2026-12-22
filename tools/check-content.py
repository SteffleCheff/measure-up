#!/usr/bin/env python3
"""Checks the bundled songs against docs/CONTENT.md.

Usage: python3 -I tools/check-content.py MeasureUp/Resources/Content
Exits with 1 when there are errors.
"""
import json
import re
import sys
from pathlib import Path

BEATS = {0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4}
TIME_SIGNATURES = {(4, 4), (3, 4), (2, 4), (3, 8), (6, 8), (12, 8)}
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
            continue
        if event["beats"] not in BEATS:
            errors.append(f"{at}: beats {event['beats']} not allowed")
        if event["start"] < 0 or (event["start"] * 4) % 1:
            errors.append(f"{at}: start must be a multiple of 0.25")
        if bar(event["start"]) != bar(event["start"] + event["beats"] - 0.001):
            errors.append(f"{at}: crosses a bar line, split it with a tie")
        if event["hand"] not in ("R", "L"):
            errors.append(f"{at}: hand must be R or L")
        low, high = (55, 96) if event["hand"] == "R" else (28, 67)
        if not event["midi"] or any(not low <= note <= high for note in event["midi"]):
            errors.append(f"{at}: midi {event['midi']} outside {low}-{high} for hand {event['hand']}")
        if "finger" in event and event["finger"] not in range(1, 6):
            errors.append(f"{at}: finger must be 1-5")
    for hand in ("R", "L"):
        own = sorted((event for event in events if event.get("hand") == hand and "start" in event), key=lambda event: event["start"])
        for before, after in zip(own, own[1:]):
            if after["start"] < before["start"] + before["beats"] - 1e-9:
                errors.append(f"{where}: hand {hand} overlaps at beat {after['start']}, one voice per hand")
            if after.get("tie") and (abs(after["start"] - before["start"] - before["beats"]) > 1e-9 or after["midi"] != before["midi"]):
                errors.append(f"{where}: tie at beat {after['start']} does not continue the note before it")
        if own and own[0].get("tie"):
            errors.append(f"{where}: first {hand} event cannot be tied")
    chords = score.get("chords", [])
    for index, chord in enumerate(chords):
        parsed = parse_chord(chord.get("name", ""))
        if parsed is None:
            errors.append(f"{where}: chord {chord.get('name')!r} cannot be parsed")
            continue
        left = [event for event in events if event.get("hand") == "L" and event.get("start") == chord.get("start") and not event.get("tie")]
        stray = {note % 12 for event in left for note in event["midi"]} - parsed[0]
        if stray:
            warnings.append(f"{where}: left hand at beat {chord['start']} has notes outside {chord['name']}")
    if [chord.get("start") for chord in chords] != sorted(chord.get("start", 0) for chord in chords):
        errors.append(f"{where}: chords are not sorted by start")
    return bar(max(event["start"] + event["beats"] for event in events if "start" in event) - 0.001), events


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
LENGTHS = {"w": 4, "h": 2, "": 1, "q": 1, "e": 0.5, "s": 0.25, "t": 1 / 3}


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
                length = LENGTHS[note[2]] * (1.5 if note[3] else 1)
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
