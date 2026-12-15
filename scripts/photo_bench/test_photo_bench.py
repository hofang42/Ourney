import csv
import itertools
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageOps

import photo_bench as bench


class PhotoBenchTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def trial(self, number=1):
        row = dict.fromkeys(bench.FIELDS, "")
        row.update(environment="synthetic", handset="test-A", device_class="entry",
                   model="fixture", android="15", app_build="18",
                   source="import", light="bright", network="offline", status="ok",
                   trial=str(number), clip=f"sample-{number}.mp4", original_bytes="500",
                   photo_bytes="230", thumb_bytes="27", original_correct="16",
                   photo_correct="13", upright="yes", gps_absent="yes")
        for key, value in zip(bench.MARKS, (1, 1+number, 40, 60, 91, 120, 124)):
            row[key + "_ms"] = str(value)
        return row

    def sample(self, rows):
        path = self.root / "trials.csv"
        with path.open("w", newline="", encoding="utf-8") as stream:
            writer = csv.DictWriter(stream, bench.FIELDS)
            writer.writeheader()
            writer.writerows(rows)
        return bench.summarize(path)

    def test_real_jpegs_open_with_test_gps_and_nontrivial_orientation(self):
        target = self.root / "kit"
        bench.write_chart(target)
        for name in ("bright.jpg", "dim.jpg"):
            src = target / name
            metadata = bench.inspect_image(src)
            self.assertEqual(metadata["display_dimensions"], (1800, 2400))
            self.assertEqual(metadata["exif_orientation"], 6)
            self.assertTrue(metadata["exif_gps_ifd"])
            with Image.open(src) as image:
                self.assertEqual(image.getexif().get_ifd(34853)[2], (0, 0, 0))
                upright = ImageOps.exif_transpose(image)
                self.assertGreater(upright.getpixel((200, 2150))[0],
                                   upright.getpixel((200, 2150))[2])
                upright.save(self.root / "without-exif.jpg")
            self.assertFalse(bench.inspect_image(self.root / "without-exif.jpg")["exif_gps_ifd"])
        self.assertEqual(bench.summarize(target / "trials.csv")["configurations"], [])
        with self.assertRaises(FileExistsError):
            bench.write_chart(target)

    def test_percentiles_missing_cells_and_failures_remain_visible(self):
        rows = [self.trial(i) for i in range(1, 21)]
        failed = self.trial(21)
        failed.update(status="failed", reason="preview timed out", preview_ms="")
        result = self.sample([*rows, failed])
        self.assertEqual(result["physical_sample_minima_by_build"], {})
        self.assertEqual(len(result["configurations"]), 8)
        cell = next(r for r in result["configurations"] if r["attempts"])
        self.assertTrue(cell["enough_trials"])
        self.assertEqual(cell["attempts"], 21)
        self.assertEqual(cell["failures"], ["preview timed out"])
        self.assertEqual(cell["capture_to_preview_ms"], {"median": 10.5, "p95_nearest_rank": 19})
        self.assertEqual(cell["post_to_first_full_ms"]["median"], 51)
        self.assertEqual(cell["first_open_to_full_ms"]["median"], 31)
        self.assertEqual(cell["cached_open_to_full_ms"]["median"], 4)
        self.assertEqual(cell["photo_correct"], {"correct": 260, "possible": 320})

    def test_malformed_values_and_repeated_trials_are_rejected(self):
        for change in ({"trial": "0"}, {"first_full_ms": "NaN"}, {"capture_ms": "-1"},
                       {"cached_full_ms": "3"}, {"photo_correct": "17"},
                       {"gps_absent": ""}, {"status": "failed", "reason": " "}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.sample([self.trial() | change])
        with self.assertRaisesRegex(ValueError, "duplicate"):
            self.sample([self.trial(), self.trial()])
        with self.assertRaisesRegex(ValueError, "duplicate recording"):
            self.sample([self.trial(), self.trial(2) | {"clip": "sample-1.mp4"}])

    def test_each_device_and_build_has_its_own_minimum(self):
        rows = [self.trial(i) for i in range(1, 20)]
        different = self.trial(20) | {"app_build": "19"}
        result = self.sample([*rows, different])
        self.assertEqual(len(result["configurations"]), 16)
        self.assertFalse(any(r["enough_trials"] for r in result["configurations"]))

    def test_separate_interactions_need_later_timestamps(self):
        row = self.trial()
        for previous, action in (("preview", "post"), ("post", "first_open"),
                                 ("first_full", "cached_open")):
            with self.subTest(action=action), self.assertRaisesRegex(ValueError, action):
                self.sample([row | {action + "_ms": row[previous + "_ms"]}])

    def test_same_timestamp_is_valid_for_a_tap_and_its_render(self):
        row = self.trial()
        for start, end in (("capture", "preview"), ("first_open", "first_full"),
                           ("cached_open", "cached_full")):
            row[end + "_ms"] = row[start + "_ms"]
        cell = next(c for c in self.sample([row])["configurations"] if c["attempts"])
        for metric in ("capture_to_preview_ms", "first_open_to_full_ms", "cached_open_to_full_ms"):
            self.assertEqual(cell[metric]["median"], 0)

    def test_recording_alias_cannot_complete_sample_minimum(self):
        rows = [self.trial(i) for i in range(1, 21)]
        rows[0]["clip"] = "clips/a.mp4"
        for alias in ("./clips/a.mp4", "CLIPS/A.MP4", r"clips\a.mp4", r".\Clips\A.mp4"):
            with self.subTest(alias=alias), self.assertRaisesRegex(ValueError, "duplicate recording"):
                self.sample([*rows[:-1], rows[-1] | {"clip": alias}])

    def test_devices_on_different_builds_do_not_complete_either_build(self):
        a = self.trial() | {"environment": "physical"}
        b = self.trial(2) | {"environment": "physical", "handset": "test-B",
                             "device_class": "mid", "app_build": "19"}
        actual = self.sample([a, b])["physical_sample_minima_by_build"]
        self.assertEqual(actual["18"], {"missing_device_classes": ["mid"], "sample_minima_met": False})
        self.assertEqual(actual["19"], {"missing_device_classes": ["entry"], "sample_minima_met": False})

    def test_matrix_needs_two_distinct_devices_and_twenty_per_configuration(self):
        rows = []
        for group in itertools.product(bench.CLASSES, bench.SOURCES, bench.LIGHTS, bench.NETWORKS):
            category, source, light, network = group
            for number in range(1, 21):
                rows.append(self.trial(number) | {
                    "environment": "physical", "handset": f"qa-{category}",
                    "device_class": category, "source": source, "light": light,
                    "network": network, "clip": f"{'-'.join(group)}-{number}.mp4",
                })
        self.assertTrue(self.sample(rows)["physical_sample_minima_by_build"]["18"]["sample_minima_met"])
        self.assertFalse(self.sample(rows[:-1])["physical_sample_minima_by_build"]["18"]["sample_minima_met"])
        rows[-1]["handset"] = "qa-entry"
        with self.assertRaisesRegex(ValueError, "conflicting hardware"):
            self.sample(rows)


if __name__ == "__main__":
    unittest.main()
