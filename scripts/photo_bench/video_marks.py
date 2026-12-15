"""Read frame presentation times from one test-device recording."""
import argparse
from decimal import Decimal
from fractions import Fraction
from pathlib import Path

import av
from PIL import Image, ImageDraw

from photo_bench import MARKS, validate_marker_order


def read_frames(clip, wanted, make_thumbnail=False):
    if not wanted or min(wanted) < 0:
        raise ValueError("frame indices must be zero or positive")
    output = {}
    with av.open(str(clip)) as container:
        if not container.streams.video:
            raise ValueError("no video stream")
        origin = None
        last = None
        for index, frame in enumerate(container.decode(video=0)):
            if frame.pts is None or frame.time_base is None:
                raise ValueError(f"missing presentation time at frame {index}")
            pts = Fraction(frame.pts) * frame.time_base
            if origin is None:
                origin = pts
            if last is not None and pts < last:
                raise ValueError(f"unordered presentation times at frame {index}")
            last = pts
            if index in wanted:
                thumbnail = None
                if make_thumbnail:
                    thumbnail = frame.to_image()
                    thumbnail.thumbnail((200, 300))
                output[index] = ((pts - origin) * 1000, thumbnail)
            if len(output) == len(wanted):
                break
    return output


def markers(clip, indices):
    if len(indices) != len(MARKS):
        raise ValueError("supply seven chronological frame indices")
    validate_marker_order(dict(zip(MARKS, indices)), "frame")
    wanted = set(indices)
    decoded = read_frames(clip, wanted)
    missing = wanted - decoded.keys()
    if missing:
        raise ValueError(f"missing requested frame(s): {sorted(missing)}")
    milliseconds = {name: Decimal(f"{float(decoded[index][0]):.3f}")
                    for name, index in zip(MARKS, indices)}
    validate_marker_order(milliseconds, "timestamp")
    return {name + "_ms": str(value) for name, value in milliseconds.items()}


def sheet(clip, start, step, count, target):
    if start < 0 or step < 1 or not 1 <= count <= 40:
        raise ValueError("use start >= 0, step >= 1 and 1–40 frames")
    frames = read_frames(clip, set(range(start, start + step * count, step)), True)
    if not frames:
        raise ValueError("start beyond end of recording")
    columns = min(4, len(frames))
    overview = Image.new("RGB", (columns * 210, ((len(frames) + columns - 1) // columns) * 325),
                         "white")
    draw = ImageDraw.Draw(overview)
    for position, (index, (elapsed, image)) in enumerate(frames.items()):
        x, y = position % columns * 210, position // columns * 325
        overview.paste(image, (x, y))
        draw.text((x + 2, y + 303), f"#{index}   {float(elapsed):.2f} ms", fill="black")
    with target.open("xb") as stream:
        overview.save(stream, format="PNG")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    mark = commands.add_parser("markers")
    mark.add_argument("clip", type=Path)
    mark.add_argument("indices", nargs=len(MARKS), type=int, help=" ".join(MARKS))
    view = commands.add_parser("sheet")
    view.add_argument("clip", type=Path)
    view.add_argument("png", type=Path)
    view.add_argument("--start", type=int, default=0)
    view.add_argument("--step", type=int, default=1)
    view.add_argument("--count", type=int, default=12)
    args = parser.parse_args()
    try:
        if args.action == "markers":
            values = markers(args.clip, args.indices)
            print(",".join(values))
            print(",".join(values.values()))
        else:
            sheet(args.clip, args.start, args.step, args.count, args.png)
    except (OSError, ValueError, av.error.FFmpegError) as error:
        parser.exit(2, str(error) + "\n")


if __name__ == "__main__":
    main()
