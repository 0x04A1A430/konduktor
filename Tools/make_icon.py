#!/usr/bin/env python3
"""Generate the opaque 1024x1024 Konduktor app icons.

The mark is a station clock: a graphite tile, one heavy dial ring, four tick
marks at the quarters and two hands set to 10:10. No text, no letters, no
glow. Everything is built on a 1024 px grid, drawn at 4x and reduced once with
LANCZOS, so reruns are byte-identical.

Geometry on the 1024 px canvas (all centred on 512, 512):

    dial ring        centreline radius 310 (diameter 620), stroke 18
    hairline ring    centreline radius 260 (diameter 520), stroke 4, 30 % ink
    tick marks       10 x 44 rounded bars, inner edge at radius 258
                     (they reach radius 302, i.e. flush with the ring barrel
                     whose inner edge sits at 301)
    hour hand        190 reach, 34 wide, round caps, pointing to 10 o'clock
    minute hand      300 reach, 26 wide, round caps, pointing to 2 o'clock
    collar           diameter 54 in the tile colour, behind the cap
    cap              diameter 44 in the accent colour

"Reach" is measured to the outer edge of the round cap, so the capsule body
stops one half-width short of it. The minute hand therefore ends 1 px inside
the dial ring's inner edge: the hands read against the barrel instead of
floating in the empty dial.

The tile keeps a 193 px margin to the canvas edge (the dial ring's outer edge
at radius 319), comfortably inside the system mask.

Rendering is pure Pillow. Rings use ``ImageDraw.arc(..., width=)``; bars use a
rotated quad plus an ellipse at each end, which is the same capsule shape
``pieslice`` would give but with exact control of both caps. Output is always
RGB (no alpha channel) and carries no metadata.

Alternate icons: one app-icon set per accent choice (``AppIconAmber``,
``AppIconLavender``, ...). Each set is a single 1024 px all-purpose slot
holding the same clock with the minute hand and cap repainted. Set names match
``Theme.AccentChoice`` raw values so ``AppIconChanger`` can map them 1:1.

Usage:
    python3 Tools/make_icon.py            # rewrite every icon PNG
    python3 Tools/make_icon.py --check    # verify the PNGs on disk
"""

import argparse
import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 1024
SS = 4  # supersampling factor
FRAME = SIZE * SS

ICONSET_DIR = (
    Path(__file__).resolve().parent.parent
    / "App"
    / "Assets.xcassets"
    / "AppIcon.appiconset"
)
ASSETS_DIR = ICONSET_DIR.parent
ICON_NAMES = ("icon-default.png", "icon-dark.png", "icon-tinted.png")
ALTERNATE_PNG = "icon.png"
ALTERNATE_CONTENTS = "Contents.json"

# --- palette -------------------------------------------------------------

TILE_EDGE = (0x14, 0x15, 0x18)  # graphite
TILE_CENTRE = (0x1A, 0x1C, 0x21)  # radial lift, <= 3.5 % delta
RING = (0x2F, 0x31, 0x38)
TICK = (0x43, 0x45, 0x4D)
HOUR = (0xEF, 0xED, 0xE6)
AMBER = (0xE3, 0xB2, 0x67)

DARK_BASE = (0x0B, 0x0C, 0x0E)
DARK_RING = (0x26, 0x28, 0x2E)
DARK_TICK = (0x38, 0x3A, 0x41)
DARK_HOUR = (0xE9, 0xE7, 0xE0)

TINT_BASE = (0xC9, 0xC9, 0xCE)
TINT_RING = (0x6E, 0x6E, 0x75)
TINT_HAND = (0x2F, 0x2F, 0x34)

# Alternate sets: (accent name as in Theme.AccentChoice, min hand + cap).
ACCENTS = (
    ("Amber", AMBER),
    ("Lavender", (0xAD, 0xA3, 0xDC)),
    ("Teal", (0x7E, 0xC8, 0xC0)),
    ("Rose", (0xE0, 0x8C, 0xA0)),
    ("Blue", (0x8F, 0xB3, 0xE8)),
    ("Green", (0x8F, 0xC4, 0x9B)),
)

# --- geometry ------------------------------------------------------------

CX = CY = 512.0

RING_RADIUS = 310.0  # diameter 620
RING_WIDTH = 18.0
RING_OUTER = RING_RADIUS + RING_WIDTH / 2.0  # 319

HAIRLINE_RADIUS = 260.0  # diameter 520
HAIRLINE_WIDTH = 4.0
HAIRLINE_OUTER = HAIRLINE_RADIUS + HAIRLINE_WIDTH / 2.0  # 262

TICK_INNER = 258.0
TICK_LENGTH = 44.0
TICK_WIDTH = 10.0
TICK_ANGLES = (0.0, 90.0, 180.0, 270.0)  # 12, 3, 6, 9 o'clock

HOUR_ANGLE = 300.0  # 10 o'clock, clockwise from 12
HOUR_REACH = 190.0
HOUR_WIDTH = 34.0

MINUTE_ANGLE = 60.0  # 2 o'clock
MINUTE_REACH = 300.0
MINUTE_WIDTH = 26.0

COLLAR_R = 27.0  # diameter 54
CAP_R = 22.0  # diameter 44

HAIRLINE_ALPHA = 77  # 30 %


# --- helpers -------------------------------------------------------------


def _arc_mode():
    """Where Pillow grows an arc stroke: "in", "out" or "centre" of the box.

    Probed once on a 100 px image with a 40 px box and a 10 px stroke: an
    inward stroke lights radius 32, an outward one radius 47, neither means the
    stroke straddles the box edge. Keeps the ring radius exact across Pillow
    releases instead of relying on today's convention.
    """
    probe = Image.new("L", (100, 100), 0)
    ImageDraw.Draw(probe).arc([10, 10, 90, 90], 0, 360, fill=255, width=10)
    row = [probe.getpixel((x, 50)) for x in range(100)]
    if row[50 - 32] > 0:
        return "in"
    if row[50 - 47] > 0:
        return "out"
    return "centre"


_ARC_MODE = _arc_mode()


def _box(cx, cy, r):
    return [SS * (cx - r), SS * (cy - r), SS * (cx + r), SS * (cy + r)]


def _rgba(palette, key):
    return palette[key] + (palette.get(key + "_alpha", 255),)


def _ring(draw, outer, width, fill):
    """Full circle whose outermost pixel edge sits exactly at `outer`."""
    if _ARC_MODE == "in":
        radius = outer
    elif _ARC_MODE == "out":
        radius = outer - width
    else:
        radius = outer - width / 2.0
    draw.arc(
        _box(CX, CY, radius),
        0,
        360,
        fill=fill,
        width=max(1, int(round(SS * width))),
    )


def _bar(draw, a, b, width, fill):
    """Round-capped bar from `a` to `b`; both caps are true half circles."""
    half = width / 2.0
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = math.hypot(dx, dy)
    ux, uy = dx / length, dy / length
    nx, ny = -uy, ux
    quad = (
        (a[0] + nx * half, a[1] + ny * half),
        (b[0] + nx * half, b[1] + ny * half),
        (b[0] - nx * half, b[1] - ny * half),
        (a[0] - nx * half, a[1] - ny * half),
    )
    draw.polygon([(SS * x, SS * y) for x, y in quad], fill=fill)
    for px, py in (a, b):
        draw.ellipse(_box(px, py, half), fill=fill)


def _direction(angle):
    """Unit vector for a clock angle measured clockwise from 12 o'clock."""
    radians = math.radians(angle)
    return math.sin(radians), -math.cos(radians)


def _hand(draw, angle, reach, width, fill):
    ux, uy = _direction(angle)
    body = max(0.0, reach - width / 2.0)
    _bar(draw, (CX, CY), (CX + ux * body, CY + uy * body), width, fill)


def _tick(draw, angle, fill):
    ux, uy = _direction(angle)
    half = TICK_WIDTH / 2.0
    near = TICK_INNER + half
    far = TICK_INNER + TICK_LENGTH - half
    _bar(
        draw,
        (CX + ux * near, CY + uy * near),
        (CX + ux * far, CY + uy * far),
        TICK_WIDTH,
        fill,
    )


def _radial_tile(centre, edge):
    """Flat graphite with a smooth radial lift toward `centre`."""
    reach = SIZE * 0.5 * math.sqrt(2.0)  # radial_gradient stops at the corner
    lut = []
    for i in range(256):
        t = min(1.0, (i / 255.0) * reach / (SIZE * 0.5))
        lift = 1.0 - (t * t * (3.0 - 2.0 * t))  # smoothstep, 1 at the centre
        lut.append(int(round(255 * lift)))
    mask = Image.radial_gradient("L").resize(
        (SIZE, SIZE), Image.Resampling.BICUBIC
    )
    return Image.composite(
        Image.new("RGB", (SIZE, SIZE), centre),
        Image.new("RGB", (SIZE, SIZE), edge),
        mask.point(lut),
    )


def _tile(palette):
    """Supersampled base plate for a palette (flat or gently radial)."""
    if palette["flat"]:
        return Image.new("RGB", (FRAME, FRAME), palette["tile_edge"])
    return _radial_tile(palette["tile_centre"], palette["tile_edge"]).resize(
        (FRAME, FRAME), Image.Resampling.BICUBIC
    )


def _compose(base, palette):
    """Stamp the clock onto a supersampled base image."""
    image = base.convert("RGBA")

    def flush(painter):
        overlay = Image.new("RGBA", image.size, (0, 0, 0, 0))
        painter(ImageDraw.Draw(overlay))
        return Image.alpha_composite(image, overlay)

    def dial(draw):
        _ring(draw, RING_OUTER, RING_WIDTH, _rgba(palette, "ring"))
        _ring(draw, HAIRLINE_OUTER, HAIRLINE_WIDTH, _rgba(palette, "hairline"))
        for angle in TICK_ANGLES:
            _tick(draw, angle, _rgba(palette, "tick"))

    def hour(draw):
        _hand(draw, HOUR_ANGLE, HOUR_REACH, HOUR_WIDTH, _rgba(palette, "hour"))

    def minute(draw):
        _hand(
            draw, MINUTE_ANGLE, MINUTE_REACH, MINUTE_WIDTH,
            _rgba(palette, "minute"),
        )

    def collar(draw):
        draw.ellipse(_box(CX, CY, COLLAR_R), fill=_rgba(palette, "collar"))

    def cap(draw):
        draw.ellipse(_box(CX, CY, CAP_R), fill=_rgba(palette, "cap"))

    # Separate layers so a translucent hand blends with the tile, not with the
    # hand underneath it, and a translucent cap blends with the collar.
    for painter in (dial, hour, minute, collar, cap):
        image = flush(painter)
    return image


def _finish(image):
    return image.convert("RGB").resize((SIZE, SIZE), Image.Resampling.LANCZOS)


# --- variants ------------------------------------------------------------


def default_palette(accent=AMBER):
    return {
        "flat": False,
        "tile_edge": TILE_EDGE,
        "tile_centre": TILE_CENTRE,
        "ring": RING,
        "hairline": TICK,
        "hairline_alpha": HAIRLINE_ALPHA,
        "tick": TICK,
        "hour": HOUR,
        "minute": accent,
        "collar": TILE_CENTRE,
        "cap": accent,
    }


DARK_PALETTE = {
    "flat": True,
    "tile_edge": DARK_BASE,
    "tile_centre": DARK_BASE,
    "ring": DARK_RING,
    "hairline": DARK_TICK,
    "hairline_alpha": HAIRLINE_ALPHA,
    "tick": DARK_TICK,
    "hour": DARK_HOUR,
    "minute": AMBER,
    "minute_alpha": 230,  # 90 %
    "collar": DARK_BASE,
    "cap": AMBER,
    "cap_alpha": 230,
}

TINTED_PALETTE = {
    "flat": True,
    "tile_edge": TINT_BASE,
    "tile_centre": TINT_BASE,
    "ring": TINT_RING,
    "hairline": TINT_RING,
    "hairline_alpha": HAIRLINE_ALPHA,
    "tick": TINT_RING,
    "hour": TINT_HAND,
    "minute": TINT_HAND,
    "collar": TINT_BASE,
    "cap": TINT_HAND,
}


def _render(palette):
    return _finish(_compose(_tile(palette), palette))


def make_default():
    return _render(default_palette())


def make_dark():
    return _render(DARK_PALETTE)


def make_tinted():
    return _render(TINTED_PALETTE)


def alternate_palette(accent):
    return default_palette(accent)


# --- alternates ----------------------------------------------------------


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

    for name, accent in ACCENTS:
        directory = alternate_set_dir(name)
        directory.mkdir(parents=True, exist_ok=True)
        (directory / ALTERNATE_CONTENTS).write_text(
            json.dumps(alternate_contents(), indent=2) + "\n",
            encoding="utf-8",
        )
        _write_png(directory / ALTERNATE_PNG, _render(alternate_palette(accent)))


# Geometry spot checks on the primary tile: (x, y, expected colour, tolerance).
PROBES = (
    (512, 202, RING, 8),  # dial ring barrel, 12 o'clock
    (792, 512, TICK, 8),  # tick mark, 3 o'clock
    (408, 452, HOUR, 10),  # hour hand, 10 o'clock
    (728, 387, AMBER, 10),  # minute hand, 2 o'clock
    (512, 512, AMBER, 8),  # centre cap
    (160, 160, TILE_EDGE, 5),  # open tile, outside the dial
)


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


def _check_primary_contents():
    path = ICONSET_DIR / "Contents.json"
    if not path.is_file():
        print("FAIL AppIcon/Contents.json: missing")
        return False
    try:
        contents = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        print(f"FAIL AppIcon/Contents.json: {error}")
        return False

    expected = {
        "icon-default.png": None,
        "icon-dark.png": "dark",
        "icon-tinted.png": "tinted",
    }
    seen = {}
    for entry in contents.get("images") or []:
        appearances = entry.get("appearances") or []
        if not appearances:
            value = None
        elif len(appearances) == 2:
            value = "?"
        else:
            value = appearances[0].get("value")
        seen[entry.get("filename")] = value

    problems = []
    if seen != expected:
        problems.append(f"slots {seen}")
    if (contents.get("info") or {}).get("author") != "xcode":
        problems.append("info.author")
    for name, value in expected.items():
        if not (ICONSET_DIR / name).is_file():
            problems.append(f"missing {name}")
    if problems:
        print(f"FAIL AppIcon/Contents.json: {', '.join(problems)}")
        return False
    print("OK   AppIcon/Contents.json: default/dark/tinted 1024 slots")
    return True


def _check_geometry():
    path = ICONSET_DIR / "icon-default.png"
    if not path.is_file():
        return False
    failures = 0
    with Image.open(path) as image:
        tile = image.convert("RGB")
        for x, y, expected, tolerance in PROBES:
            actual = tile.getpixel((x, y))
            delta = max(abs(a - b) for a, b in zip(actual, expected))
            if delta > tolerance:
                print(
                    f"FAIL geometry ({x}, {y}): {actual} "
                    f"vs {expected} (delta {delta})"
                )
                failures += 1
    if not failures:
        print(f"OK   AppIcon/icon-default.png: {len(PROBES)} geometry probes")
    return failures == 0


def _check_alternate_contents(name):
    directory = alternate_set_dir(name)
    path = directory / ALTERNATE_CONTENTS
    if not path.is_file():
        print(f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: missing")
        return False
    try:
        contents = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        print(f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: {error}")
        return False
    images = contents.get("images") or []
    if len(images) != 1:
        print(
            f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: "
            f"{len(images)} image entr(ies)"
        )
        return False
    entry = images[0]
    expected = {
        "filename": ALTERNATE_PNG,
        "idiom": "universal",
        "platform": "ios",
        "size": "1024x1024",
    }
    wrong = {k: entry.get(k) for k, v in expected.items() if entry.get(k) != v}
    if wrong or "appearances" in entry:
        print(f"FAIL AppIcon{name}/{ALTERNATE_CONTENTS}: {wrong or 'appearances'}")
        return False
    print(f"OK   AppIcon{name}/{ALTERNATE_CONTENTS}: single 1024 slot")
    return True


def check():
    failures = 0

    for name in ICON_NAMES:
        if not _check_png(ICONSET_DIR / name, name):
            failures += 1

    if not _check_primary_contents():
        failures += 1
    if not _check_geometry():
        failures += 1

    for name, _ in ACCENTS:
        directory = alternate_set_dir(name)
        if not _check_png(
            directory / ALTERNATE_PNG, f"AppIcon{name}/{ALTERNATE_PNG}"
        ):
            failures += 1
        if not _check_alternate_contents(name):
            failures += 1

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
        help="verify the icon PNGs and Contents.json instead of writing them",
    )
    args = parser.parse_args(argv)
    if args.check:
        return check()
    generate()
    return 0


if __name__ == "__main__":
    sys.exit(main())
