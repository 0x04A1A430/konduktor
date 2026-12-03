#!/usr/bin/env python3
"""Generate the opaque 1024x1024 Konduktor app icons.

The mark is a timetable "route card": a slim amber polyline running from the
bottom-left to the top-right of the tile with two rounded 90 degree elbows, two
ringed station dots riding the line and a solid terminus dot at the end.

The system applies its own rounded mask, so every drawn element keeps an inner
margin of at least 8% of the canvas (82 px at 1024).

Design grid: the geometry below is expressed in pt on a 512 grid and scaled by
`PT` (2.0) into the 1024 px canvas. That keeps the stated proportions intact
(stroke 26, station radius 16 / ring 6, terminus radius 22, hairline 2) while
staying legible when the tile is shown at 40 pt. The whole mark is recentred
from its own bounding box after the geometry is built.

Rendering is pure Pillow: everything is drawn at 4x (4096 px), then reduced with
LANCZOS to 1024 px. No randomness, no timestamps, so reruns are byte-identical.
Output is always RGB (no alpha channel).

Alternate icons: one full app-icon set per accent choice
(`AppIconAmber`, `AppIconLavender`, …). Each set is a single 1024x1024
all-purpose image (iOS 16 alternates use the plain slot) holding the same
graphite tile with the accent colour swapped in for the mark. Set names match
`Theme.AccentChoice` raw values so `AppIconChanger` can map them 1:1.

Usage:
    python3 Tools/make_icon.py            # rewrite every icon PNG
    python3 Tools/make_icon.py --check     # verify the PNGs on disk
"""

import argparse
import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 1024
SS = 4  # supersampling factor
ICONSET_DIR = (
    Path(__file__).resolve().parent.parent
    / "App"
    / "Assets.xcassets"
    / "AppIcon.appiconset"
)
ASSETS_DIR = ICONSET_DIR.parent
ICON_NAMES = ("icon-default.png", "icon-dark.png", "icon-tinted.png")

# Alternate sets: (accent name as in Theme.AccentChoice, mark colour).
# `amber` is listed too so every choice has a full set; the app itself keeps
# the primary `AppIcon` for amber (see AppIconChanger) and never links
# AppIconAmber... except as a harmless fallback.
ACCENTS = (
    ("Amber", (0xE3, 0xB6, 0x67)),
    ("Lavender", (0xA9, 0x9B, 0xE8)),
    ("Teal", (0x6F, 0xBD, 0xB4)),
    ("Rose", (0xE3, 0x9A, 0xA0)),
    ("Blue", (0x7F, 0xA8, 0xE3)),
    ("Green", (0x8F, 0xC4, 0x9B)),
)
ALTERNATE_PNG = "icon.png"
ALTERNATE_CONTENTS = "Contents.json"

# --- palette -------------------------------------------------------------

AMBER = (0xE3, 0xB6, 0x67)

GRAPHITE_HI = (0x20, 0x21, 0x28)  # top of the subtle tonal lift (3.5% delta)
GRAPHITE_LO = (0x17, 0x18, 0x1C)  # base graphite
DARK_BASE = (0x0E, 0x0F, 0x12)

TINT_BASE = (0xC9, 0xC9, 0xCE)
TINT_MARK = (0x3A, 0x3A, 0x40)
TINT_DOT = (0xFF, 0xFF, 0xFF)

# --- geometry ------------------------------------------------------------

PT = 2.0  # 512 pt design grid -> 1024 px canvas

STROKE = 26 * PT
CAP_R = STROKE / 2.0
STATION_R = 16 * PT
STATION_RING = 6 * PT
TERMINUS_R = 22 * PT
HAIRLINE = 2 * PT
CORNER_R = 60.0  # elbow sweep; > CAP_R so the inner edge stays clean
CORNER_SAMPLES = 64

# Route polyline: bottom-left -> right -> up -> right to the top-right
# terminus. Authored in canvas coordinates, then recentred below.
ROUTE = [(168.0, 786.0), (420.0, 786.0), (420.0, 232.0), (836.0, 232.0)]
STATIONS = [(292.0, 786.0), (644.0, 232.0)]
# Platform hairline, sitting clear of the bottom-left segment.
HAIRLINE_Y = 842.0
HAIRLINE_X = (168.0, 384.0)

FRAME = SIZE * SS


def _mark_bounds():
    """Bounding box of the whole mark, caps and terminus dot included."""
    xs = [x for x, _ in ROUTE]
    ys = [y for _, y in ROUTE]
    return (
        min(xs) - CAP_R,
        min(min(ys) - CAP_R, ROUTE[-1][1] - TERMINUS_R),
        max(max(xs) + CAP_R, ROUTE[-1][0] + TERMINUS_R),
        max(max(ys) + CAP_R, HAIRLINE_Y + HAIRLINE / 2.0),
    )


def _centring_offset():
    x0, y0, x1, y1 = _mark_bounds()
    return SIZE / 2.0 - (x0 + x1) / 2.0, SIZE / 2.0 - (y0 + y1) / 2.0


_DX, _DY = _centring_offset()
ROUTE = [(x + _DX, y + _DY) for x, y in ROUTE]
STATIONS = [(x + _DX, y + _DY) for x, y in STATIONS]
TERMINUS = ROUTE[-1]
HAIRLINE_Y += _DY
HAIRLINE_X = (HAIRLINE_X[0] + _DX, HAIRLINE_X[1] + _DX)


# --- helpers -------------------------------------------------------------


def _lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def _gradient(top, bottom):
    """Vertical gradient at supersampled resolution."""
    image = Image.new("RGB", (FRAME, FRAME))
    draw = ImageDraw.Draw(image)
    for y in range(FRAME):
        draw.line(
            [(0, y), (FRAME - 1, y)],
            fill=_lerp(top, bottom, y / float(FRAME - 1)),
        )
    return image


def _solid(color):
    return Image.new("RGB", (FRAME, FRAME), color)


def _box(cx, cy, r):
    return [SS * (cx - r), SS * (cy - r), SS * (cx + r), SS * (cy + r)]


def _unit(dx, dy):
    length = math.hypot(dx, dy)
    return dx / length, dy / length


def _rounded_path(points, radius, samples=CORNER_SAMPLES):
    """Polyline with each interior vertex replaced by a circular arc."""
    if len(points) < 3:
        return list(points)
    path = [points[0]]
    for i in range(1, len(points) - 1):
        prev, vertex, nxt = points[i - 1], points[i], points[i + 1]
        d_in = _unit(vertex[0] - prev[0], vertex[1] - prev[1])
        d_out = _unit(nxt[0] - vertex[0], nxt[1] - vertex[1])
        r = min(
            radius,
            0.49 * math.dist(prev, vertex),
            0.49 * math.dist(vertex, nxt),
        )
        start = (vertex[0] - d_in[0] * r, vertex[1] - d_in[1] * r)
        end = (vertex[0] + d_out[0] * r, vertex[1] + d_out[1] * r)
        centre = (start[0] + d_out[0] * r, start[1] + d_out[1] * r)
        a0 = math.atan2(start[1] - centre[1], start[0] - centre[0])
        a1 = math.atan2(end[1] - centre[1], end[0] - centre[0])
        sweep = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
        path.append(start)
        for k in range(1, samples):
            angle = a0 + sweep * k / samples
            path.append(
                (
                    centre[0] + r * math.cos(angle),
                    centre[1] + r * math.sin(angle),
                )
            )
        path.append(end)
    path.append(points[-1])
    return path


def _stroke(draw, points, width, fill):
    """Polyline with round joins and round caps."""
    scaled = [(SS * x, SS * y) for x, y in points]
    w = max(1, int(round(SS * width)))
    for a, b in zip(scaled, scaled[1:]):
        draw.line([a, b], fill=fill, width=w)
    r = w / 2.0
    for x, y in scaled:
        draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)


def _compose(base, palette):
    """Stamp the route mark onto a supersampled base image."""
    canvas = base.convert("RGBA")
    overlay = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    mark = palette["mark"] + (palette["mark_alpha"],)

    # Platform hairline first: nothing else overlaps it anyway.
    _stroke(
        draw,
        [(HAIRLINE_X[0], HAIRLINE_Y), (HAIRLINE_X[1], HAIRLINE_Y)],
        HAIRLINE,
        palette["hairline"] + (palette["hairline_alpha"],),
    )

    # Route line with the two swept elbows.
    _stroke(draw, _rounded_path(ROUTE, CORNER_R), STROKE, mark)

    # Station dots: amber ring around a punched-out centre.
    inner = STATION_R - STATION_RING
    for cx, cy in STATIONS:
        draw.ellipse(
            _box(cx, cy, STATION_R),
            outline=mark,
            width=max(1, int(round(SS * STATION_RING))),
        )
        # Slight overlap with the ring's inner edge so no seam survives scaling.
        draw.ellipse(
            _box(cx, cy, inner + 0.5),
            fill=palette["dot_fill"] + (255,),
        )

    # Terminus.
    draw.ellipse(_box(TERMINUS[0], TERMINUS[1], TERMINUS_R), fill=mark)

    return Image.alpha_composite(canvas, overlay)


def _finish(image):
    return image.convert("RGB").resize(
        (SIZE, SIZE), Image.Resampling.LANCZOS
    )


# --- variants ------------------------------------------------------------

DEFAULT_PALETTE = {
    "mark": AMBER,
    "mark_alpha": 255,
    "dot_fill": GRAPHITE_LO,
    "hairline": AMBER,
    "hairline_alpha": 102,  # 40%
}

DARK_PALETTE = {
    "mark": AMBER,
    "mark_alpha": 230,  # 90%
    "dot_fill": DARK_BASE,
    "hairline": AMBER,
    "hairline_alpha": 92,  # 36% = 40% of the 90% mark
}

TINTED_PALETTE = {
    "mark": TINT_MARK,
    "mark_alpha": 255,
    "dot_fill": TINT_DOT,
    "hairline": TINT_MARK,
    "hairline_alpha": 102,
}


def make_default():
    return _finish(
        _compose(_gradient(GRAPHITE_HI, GRAPHITE_LO), DEFAULT_PALETTE)
    )


def make_dark():
    return _finish(_compose(_solid(DARK_BASE), DARK_PALETTE))


def make_tinted():
    return _finish(_compose(_solid(TINT_BASE), TINTED_PALETTE))


# --- alternates ----------------------------------------------------------


def alternate_palette(mark):
    """Default-tile palette with the accent colour on mark and hairline."""
    return {
        "mark": mark,
        "mark_alpha": 255,
        "dot_fill": GRAPHITE_LO,
        "hairline": mark,
        "hairline_alpha": 102,  # 40%
    }


def make_alternate(mark):
    return _finish(_compose(_gradient(GRAPHITE_HI, GRAPHITE_LO), alternate_palette(mark)))


def alternate_set_dir(name):
    return ASSETS_DIR / f"AppIcon{name}.appiconset"


def alternate_contents():
    """Single-size iOS app-icon catalog: one 1024 px all-purpose slot."""
    return {
        "images": [
            {
                "filename": ALTERNATE_PNG,
                "idiom": "universal",
                "platform": "ios",
                "size": "1024x1024",
            }
        ],
        "info": {"author": "xcode", "version": 1},
    }


# --- CLI -----------------------------------------------------------------


def _write_png(path, image):
    image.save(path, format="PNG")
    print(f"wrote {path} ({SIZE}x{SIZE} RGB, {path.stat().st_size} bytes)")


def generate():
    ICONSET_DIR.mkdir(parents=True, exist_ok=True)
    icons = {
        "icon-default.png": make_default(),
        "icon-dark.png": make_dark(),
        "icon-tinted.png": make_tinted(),
    }
    for name, icon in icons.items():
        _write_png(ICONSET_DIR / name, icon)

    for name, mark in ACCENTS:
        directory = alternate_set_dir(name)
        directory.mkdir(parents=True, exist_ok=True)
        (directory / ALTERNATE_CONTENTS).write_text(
            json.dumps(alternate_contents(), indent=2) + "\n",
            encoding="utf-8",
        )
        _write_png(directory / ALTERNATE_PNG, make_alternate(mark))


def _check_png(path, label):
    if not path.is_file():
        print(f"FAIL {label}: missing")
        return False
    with Image.open(path) as image:
        size, mode = image.size, image.mode
    problems = []
    if size != (SIZE, SIZE):
        problems.append(f"size {size[0]}x{size[1]}")
    if mode != "RGB":
        problems.append(f"mode {mode}")
    if problems:
        print(f"FAIL {label}: {', '.join(problems)}")
        return False
    print(f"OK   {label}: {SIZE}x{SIZE} RGB, {path.stat().st_size} bytes")
    return True


def check():
    failures = 0
    for name in ICON_NAMES:
        if not _check_png(ICONSET_DIR / name, name):
            failures += 1

    for name, _ in ACCENTS:
        directory = alternate_set_dir(name)
        if not _check_png(directory / ALTERNATE_PNG, f"AppIcon{name}/{ALTERNATE_PNG}"):
            failures += 1
        contents_path = directory / ALTERNATE_CONTENTS
        if not contents_path.is_file():
            print(f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: missing")
            failures += 1
            continue
        try:
            contents = json.loads(contents_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as error:
            print(f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: {error}")
            failures += 1
            continue
        images = contents.get("images") or []
        if len(images) != 1:
            print(
                f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: "
                f"{len(images)} image entr(ies)"
            )
            failures += 1
            continue
        entry = images[0]
        expected = {"filename": ALTERNATE_PNG, "idiom": "universal",
                    "platform": "ios", "size": "1024x1024"}
        wrong = {k: entry.get(k) for k, v in expected.items() if entry.get(k) != v}
        if wrong or "appearances" in entry:
            print(f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: {wrong or 'appearances'}")
            failures += 1
        else:
            print(f"OK   AppIcon{name}/{ALTERNATE_CONTENTS}: single 1024 slot")

    if failures:
        print(f"check failed: {failures} problem(s)")
        return 1
    print("check passed")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Generate or verify the Konduktor app icons."
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="verify the three PNGs are 1024x1024 RGB instead of writing them",
    )
    args = parser.parse_args(argv)
    if args.check:
        return check()
    generate()
    return 0


if __name__ == "__main__":
    sys.exit(main())
