import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

import av
from PIL import Image

import video_marks


class RecordingTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.directory = Path(tmp.name)
        self.clip = self.directory / "variable-fps.mp4"
        self.write_clip(self.clip, "mpeg4", (0, 40, 92, 140, 196, 224, 350))

    @staticmethod
    def write_clip(clip, codec, timestamps):
        with av.open(str(clip), "w") as container:
            stream = container.add_stream(codec, rate=25)
            stream.codec_context.width, stream.codec_context.height = 64, 96
            stream.codec_context.time_base = Fraction(1, 1000)
            stream.codec_context.max_b_frames = 0
            for i, pts in enumerate(timestamps):
                image = Image.new("RGB", (64, 96), (i * 24, 12, 85))
                frame = av.VideoFrame.from_image(image)
                frame.pts, frame.time_base = pts, Fraction(1, 1000)
                for packet in stream.encode(frame):
                    container.mux(packet)
            for packet in stream.encode():
                container.mux(packet)

    def test_timestamp_from_real_vfr_packets(self):
        measured = video_marks.markers(self.clip, list(range(7)))
        self.assertEqual(measured["preview_ms"], "40.000")
        self.assertEqual(measured["post_ms"], "92.000")
        self.assertEqual(measured["cached_full_ms"], "350.000")

    def test_missing_and_unordered_markers_are_refused(self):
        with self.assertRaisesRegex(ValueError, "missing requested"):
            video_marks.markers(self.clip, [0, 1, 2, 3, 4, 5, 9])
        with self.assertRaisesRegex(ValueError, "chronological"):
            video_marks.markers(self.clip, [1, 0, 2, 3, 4, 5, 6])

    def test_contact_sheet_at_end_of_clip_is_readable(self):
        target = self.directory / "contact.png"
        video_marks.sheet(self.clip, 4, 1, 10, target)
        with Image.open(target) as view:
            self.assertEqual(view.size, (630, 325))
        with self.assertRaises(FileExistsError):
            video_marks.sheet(self.clip, 0, 1, 2, target)

    def test_separate_interactions_need_later_frames(self):
        for position, action in ((2, "post"), (3, "first_open"), (5, "cached_open")):
            indices = list(range(7))
            indices[position] = indices[position - 1]
            with self.subTest(action=action), self.assertRaisesRegex(ValueError, action):
                video_marks.markers(self.clip, indices)

    def test_tap_and_render_can_share_a_frame(self):
        times = video_marks.markers(self.clip, [0, 0, 1, 2, 2, 3, 3])
        for start, end in (("capture", "preview"), ("first_open", "first_full"),
                           ("cached_open", "cached_full")):
            self.assertEqual(times[start + "_ms"], times[end + "_ms"])

    def test_later_frame_with_equal_pts_cannot_start_a_new_action(self):
        clip = self.directory / "equal-pts.mkv"
        self.write_clip(clip, "ffv1", (0, 40, 40, 80, 120, 160, 200))
        with self.assertRaisesRegex(ValueError, "post"):
            video_marks.markers(clip, list(range(7)))
        times = video_marks.markers(clip, [1, 2, 3, 4, 4, 5, 6])
        self.assertEqual(times["capture_ms"], times["preview_ms"])
