"""Offline measurements for Android photo bench #475. See README.md."""
import argparse
import csv
import itertools
import json
import math
import ntpath
import random
import statistics
from collections import defaultdict
from decimal import Decimal, InvalidOperation
from pathlib import Path

CLASSES = ("entry", "mid")
SOURCES = ("camera", "import")
LIGHTS = ("bright", "dim")
NETWORKS = ("online", "offline")
DEVICE = ("environment", "handset", "device_class", "model", "android", "app_build")
CONDITION = ("source", "light", "network")
MARKS = ("capture", "preview", "post", "first_open", "first_full",
         "cached_open", "cached_full")
DURATIONS = {
    "capture_to_preview_ms": ("capture", "preview"),
    "post_to_first_full_ms": ("post", "first_full"),
    "first_open_to_full_ms": ("first_open", "first_full"),
    "cached_open_to_full_ms": ("cached_open", "cached_full"),
}
SIZES = ("original_bytes", "photo_bytes", "thumb_bytes")
SCORES = ("original_correct", "photo_correct")
CHECKS = ("upright", "gps_absent")
FIELDS = (*DEVICE, *CONDITION, "trial", "status", "reason", "clip",
          *(key + "_ms" for key in MARKS), *SIZES, *SCORES, *CHECKS)
MIN_TRIALS = 20
CHARACTERS = 16


def write_chart(directory, seed=475):
    from PIL import Image, ImageDraw, ImageFont

    directory.mkdir(parents=True, exist_ok=False)
    generator = random.Random(seed)
    codes = ["".join(generator.choices("23456789ABCDEFGHJKLMNPQRSTUVWXYZ", k=4))
             for _ in range(4)]
    (directory / "answer-key.txt").write_text("\n".join(codes) + "\n", encoding="utf-8")
    for light, background, ink in (("bright", 238, 20), ("dim", 86, 43)):
        image = Image.new("RGB", (1800, 2400), (background,) * 3)
        draw = ImageDraw.Draw(image)
        draw.polygon([(90, 210), (155, 65), (220, 210)], fill=(ink,) * 3)
        draw.text((260, 90), "TOP / TRÊN", font=ImageFont.load_default(size=68),
                  fill=(ink,) * 3)
        for y, size, code in zip((400, 730, 1060, 1390), (48, 34, 24, 17), codes):
            draw.text((360, y), code, font=ImageFont.load_default(size=size),
                      fill=(ink,) * 3)
            for offset in range(24):
                x = 870 + offset * max(2, size // 6)
                draw.line((x, y, x, y + 84), fill=(ink,) * 3,
                          width=max(1, size // 14))
        draw.rectangle((120, 2090, 310, 2250), fill=(125, 35, 48))
        draw.ellipse((1430, 2080, 1600, 2250), fill=(20, 85, 100))
        exif = Image.Exif()
        exif[274] = 6
        exif[34853] = {1: "N", 2: (0, 0, 0), 3: "E", 4: (0, 0, 0)}
        # Raw pixels are rotated left. EXIF orientation 6 displays them upright.
        image.transpose(Image.Transpose.ROTATE_90).save(
            directory / (light + ".jpg"), quality=96, exif=exif)
    with (directory / "trials.csv").open("x", newline="", encoding="utf-8") as stream:
        csv.writer(stream).writerow(FIELDS)


def inspect_image(path):
    from PIL import Image, ImageOps

    with Image.open(path) as image:
        image.load()
        exif = image.getexif()
        return {"file": path.name, "bytes": path.stat().st_size,
                "width": image.width, "height": image.height,
                "display_dimensions": ImageOps.exif_transpose(image).size,
                "exif_orientation": exif.get(274), "exif_gps_ifd": 34853 in exif}


def integer(value, name, minimum, maximum=None):
    if not value.isascii() or not value.isdecimal():
        raise ValueError(f"{name} must be a nonnegative integer")
    result = int(value)
    if result < minimum or maximum is not None and result > maximum:
        raise ValueError(f"{name} out of range")
    return result


def validate_marker_order(values, unit):
    for earlier, later in zip(MARKS, MARKS[1:]):
        if values[later] < values[earlier]:
            raise ValueError(f"{unit} markers must be chronological: {later} precedes {earlier}")
        if later in ("post", "first_open", "cached_open") and values[later] == values[earlier]:
            raise ValueError(f"{later} needs a later {unit} than {earlier}")


def parse_trial(row):
    if None in row or any(v is None for v in row.values()):
        raise ValueError("malformed CSV row")
    for key, choices in zip(("device_class", *CONDITION),
                            (CLASSES, SOURCES, LIGHTS, NETWORKS)):
        if row[key] not in choices:
            raise ValueError(f"{key} must be one of {choices}")
    if not all(row[k].strip() for k in DEVICE):
        raise ValueError("missing device or build information")
    if row["environment"] not in ("physical", "emulator", "synthetic"):
        raise ValueError("environment must be physical, emulator or synthetic")
    trial = integer(row["trial"], "trial", 1)
    if row["status"] == "failed" and row["reason"].strip():
        return trial, None
    if row["status"] != "ok" or row["reason"].strip() or not row["clip"].strip():
        raise ValueError("ok trials need clip and empty reason; failed trials need reason")
    values = {}
    for mark in MARKS:
        try:
            timestamp = Decimal(row[mark + "_ms"])
        except InvalidOperation as error:
            raise ValueError(f"invalid {mark}_ms") from error
        if not timestamp.is_finite() or not 0 <= timestamp <= 180_000:
            raise ValueError(f"{mark}_ms must be between 0 and 180000")
        values[mark] = timestamp
    validate_marker_order(values, "timestamp")
    result = {k: float(values[b] - values[a]) for k, (a, b) in DURATIONS.items()}
    for key in SIZES:
        result[key] = integer(row[key], key, 1)
    for key in SCORES:
        result[key] = integer(row[key], key, 0, CHARACTERS)
    for key in CHECKS:
        if row[key] not in ("yes", "no"):
            raise ValueError(f"{key} needs yes or no")
        result[key] = row[key] == "yes"
    return trial, result


def summarize(path):
    groups = defaultdict(list)
    seen = set()
    clips = set()
    handsets = {}
    with path.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        if reader.fieldnames != list(FIELDS):
            raise ValueError("CSV header differs from generated trials.csv")
        for row in reader:
            try:
                number, result = parse_trial(row)
                handset = row["environment"], row["handset"]
                hardware = row["device_class"], row["model"]
                if handsets.setdefault(handset, hardware) != hardware:
                    raise ValueError("one handset has conflicting hardware metadata")
                key = tuple(row[k] for k in (*DEVICE, *CONDITION))
                if (*key, number) in seen:
                    raise ValueError("duplicate trial number in configuration")
                seen.add((*key, number))
                if row["clip"].strip():
                    clip = ntpath.normcase(ntpath.normpath(row["clip"].strip()))
                    if clip in clips:
                        raise ValueError("duplicate recording for two trials")
                    clips.add(clip)
                groups[key].append((result, row["reason"]))
            except ValueError as error:
                raise ValueError(f"row {reader.line_num}: {error}") from error
    rows = []
    devices = sorted({k[:len(DEVICE)] for k in groups})
    for device in devices:
        for condition in itertools.product(SOURCES, LIGHTS, NETWORKS):
            key = device + condition
            attempts = groups.get(key, [])
            successes = [r for r, _ in attempts if r is not None]
            failures = [reason for r, reason in attempts if r is None]
            report = dict(zip((*DEVICE, *CONDITION), key))
            report.update(attempts=len(attempts), successes=len(successes),
                          failures=failures, enough_trials=len(successes) >= MIN_TRIALS)
            if successes:
                for metric in (*DURATIONS, *SIZES):
                    samples = sorted(r[metric] for r in successes)
                    report[metric] = {"median": statistics.median(samples),
                                      "p95_nearest_rank": samples[math.ceil(.95 * len(samples)) - 1]}
                for name in SCORES:
                    report[name] = {"correct": sum(r[name] for r in successes),
                                    "possible": CHARACTERS * len(successes)}
                for name in CHECKS:
                    report[name + "_failures"] = sum(not r[name] for r in successes)
            rows.append(report)
    physical = [r for r in rows if r["environment"] == "physical"]
    builds = sorted({r["app_build"] for r in physical})
    qualification = {}
    for build in builds:
        cells = [r for r in physical if r["app_build"] == build]
        missing = sorted(set(CLASSES) - {r["device_class"] for r in cells})
        qualification[build] = {
            "missing_device_classes": missing,
            "sample_minima_met": not missing and all(r["enough_trials"] for r in cells),
        }
    return {"configurations": rows, "physical_sample_minima_by_build": qualification}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    fixture = commands.add_parser("fixtures")
    fixture.add_argument("new_directory", type=Path)
    fixture.add_argument("--seed", type=int, default=475)
    commands.add_parser("inspect").add_argument("images", type=Path, nargs="+")
    commands.add_parser("summarize").add_argument("csv", type=Path)
    args = parser.parse_args()
    try:
        if args.action == "fixtures":
            write_chart(args.new_directory, args.seed)
        elif args.action == "inspect":
            print(json.dumps([inspect_image(p) for p in args.images], indent=2))
        else:
            print(json.dumps(summarize(args.csv), ensure_ascii=False, indent=2))
    except (OSError, csv.Error, ValueError) as error:
        parser.exit(2, str(error) + "\n")


if __name__ == "__main__":
    main()
