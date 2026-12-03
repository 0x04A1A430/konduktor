#!/usr/bin/env python3
"""Generate the opaque 1024x1024 app icons — a frontal railcar, no text.

The mark is the front of a passenger car on a graphite tile: one heavy rounded
body, a dark windscreen band, an accent stripe under the glass, two headlights
and two hinted wheels. No letters, no glow, no gradients inside the mark.
Everything is built on a 1024 px grid, drawn at 4x and reduced once with
LANCZOS, so reruns are byte-identical.

Geometry on the 1024 px canvas:

    tile             flat graphite #141518 with a smooth radial lift to
                     #1A1C21 toward the centre (max delta 6/255 = 2.4 %)
    body             760 x 850 rounded rect, r 199, centred on (512, 512), fill
                     #2A2C33, 2 px #3B3D45 rim (a detail, not a silhouette)
    windscreen       543 x 272 rounded rect, r 116, 98 px below the body top,
                     fill #0F1013
    accent stripe    capsule 543 long, 22 thick, 40 px under the glass,
                     painted in the set's accent colour
    headlights       diameter 84 at the body's lower corners, #EFEDE6 at 90 %
                     over the body, 4 px #43454D ring
    wheels           two 109 x 33 rounded rects, r 16, #3B3D45, 163 px either
                     side of the centre so both sit inside the body's bottom
                     corners

The whole mark is a uniform 1.81x scale of the original 420 px car (see
``SCALE``), so the silhouette keeps its proportions: the body fills 74 % of the
tile width and leaves 132 px of margin at the sides, 87 px at the top and
bottom. Nothing comes within 60 px of an edge, which is what the system mask
needs before it rounds the corners.

Why the mark reads at 40 pt (a 1024 px icon is ~40-60 pt on the springboard):
the silhouette carries #2A2C33 against #141518 and the windscreen carries
#0F1013 — both are fill-to-fill contrasts, not strokes, so they survive
downscaling. The stripe (22 px) and the wheels (33 px) are the thinnest marks
worth keeping; the optional destination-board tick is deliberately dropped
because it turns into dirt below ~80 px and the brief's own rule says nothing
thinner than 10 px. The 2 px rim and the 4 px headlight ring are texture at
1024 and vanish cleanly at icon sizes; they never define an edge.

Rendering is pure Pillow. Rounded shapes use ``ImageDraw.rounded_rectangle``;
the stripe is a true capsule (quad plus an ellipse at each cap). Translucent
paint is drawn on its own layer first and composited once, so the 90 %
headlight blends with the body and not with the layer underneath. Output is
always RGB (no alpha channel) and carries no metadata.

Alternate icons: one app-icon set per accent choice (``AppIconAmber``,
``AppIconLavender``, ...). Each set is a single 1024 px all-purpose slot
holding the same railcar with the stripe repainted. Set names match
``Theme.AccentChoice`` raw values so ``AppIconChanger`` can map them 1:1.
A custom accent (``.custom``) gets ``AppIconGrey``: the same geometry in a
flat greyscale, so the home screen keeps a neutral mark instead of a tint.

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
TILE_CENTRE = (0x1A, 0x1C, 0x21)  # radial lift, 6/255 = 2.4 % delta
BODY = (0x2A, 0x2C, 0x33)
RIM = (0x3B, 0x3D, 0x45)
GLASS = (0x0F, 0x10, 0x13)
HEADLIGHT = (0xEF, 0xED, 0xE6)
HEADLIGHT_RING = (0x43, 0x45, 0x4D)
WHEEL = (0x3B, 0x3D, 0x45)
AMBER = (0xE3, 0xB2, 0x67)

HEADLIGHT_ALPHA = 230  # 90 %

DARK_BASE = (0x0B, 0x0C, 0x0E)
DARK_BODY = (0x23, 0x25, 0x2B)
DARK_GLASS = (0x0A, 0x0B, 0x0D)
DARK_RIM = (0x2F, 0x31, 0x38)
DARK_WHEEL = (0x33, 0x35, 0x3C)
DARK_HEADLIGHT = (0xE9, 0xE7, 0xE0)
DARK_HEADLIGHT_RING = (0x35, 0x37, 0x3E)

TINT_BASE = (0xC9, 0xC9, 0xCE)
TINT_BODY = (0x6E, 0x6E, 0x75)
TINT_DETAIL = (0x2F, 0x2F, 0x34)
TINT_HEADLIGHT = (0xFF, 0xFF, 0xFF)

# Alternate sets: (accent name as in Theme.AccentChoice, stripe colour).
ACCENTS = (
    ("Amber", AMBER),
    ("Lavender", (0xAD, 0xA3, 0xDC)),
    ("Teal", (0x7E, 0xC8, 0xC0)),
    ("Rose", (0xE0, 0x8C, 0xA0)),
    ("Blue", (0x8F, 0xB3, 0xE8)),
    ("Green", (0x8F, 0xC4, 0x9B)),
)

# Grey alternate (`AppIconGrey`): the railcar in strict greyscale, for the
# custom accent. Same geometry; roles map onto the icon brief's clock palette:
# plate #2A2A2C, ring #4A4A4E (body), ticks #5E5E63 (rim, wheels),
# hour hand #E6E6E6 (headlight), minute hand #9A9A9E (stripe),
# cap #CFCFD2 (headlight ring), windscreen = plate.
GREY_TILE = (0x2A, 0x2A, 0x2C)
GREY_RING = (0x4A, 0x4A, 0x4E)
GREY_TICKS = (0x5E, 0x5E, 0x63)
GREY_HOUR = (0xE6, 0xE6, 0xE6)
GREY_MINUTE = (0x9A, 0x9A, 0x9E)
GREY_CAP = (0xCF, 0xCF, 0xD2)

GREY_NAME = "Grey"

GREY_PALETTE = {
    "flat": True,
    "tile_edge": GREY_TILE,
    "tile_centre": GREY_TILE,
    "body": GREY_RING,
    "rim": GREY_TICKS,
    "glass": GREY_TILE,
    "stripe": GREY_MINUTE,
    "headlight": GREY_HOUR,
    "headlight_alpha": HEADLIGHT_ALPHA,
    "ring": GREY_CAP,
    "wheel": GREY_TICKS,
}

# --- geometry ------------------------------------------------------------

CX = 512.0

# One factor for the whole mark: the original car was 420 px wide, so 1.81
# takes the body to 760 px and carries every offset, radius and detail with it
# (windscreen 543x272, headlights 84, stripe 22, wheels 109x33).
SCALE = 1.81

# Dead centre rather than the old "+40 so it sits low like rolling stock": at
# this size the body is 850 px tall, and a 40 px drop would leave 47 px of
# margin at the bottom — inside the 60 px the system mask eats.
BODY_CY = 512.0

BODY_W = 760.0  # 420 * SCALE, snapped to whole pixels so both edges land on
BODY_H = 850.0  # the pixel grid and the silhouette mirrors exactly
BODY_R = 110.0 * SCALE
BODY_TOP = BODY_CY - BODY_H / 2.0
BODY_BOTTOM = BODY_CY + BODY_H / 2.0
BODY_LEFT = CX - BODY_W / 2.0
BODY_RIGHT = CX + BODY_W / 2.0

GLASS_W = 300.0 * SCALE
GLASS_H = 150.0 * SCALE
GLASS_R = 64.0 * SCALE
GLASS_TOP = BODY_TOP + 54.0 * SCALE
GLASS_BOTTOM = GLASS_TOP + GLASS_H

STRIPE_LENGTH = 300.0 * SCALE
STRIPE_WIDTH = 12.0 * SCALE
STRIPE_CY = GLASS_BOTTOM + 22.0 * SCALE + STRIPE_WIDTH / 2.0
STRIPE_LEFT = CX - STRIPE_LENGTH / 2.0

HEADLIGHT_R = 23.0 * SCALE  # diameter 84
HEADLIGHT_INSET = 56.0 * SCALE  # from the body side
HEADLIGHT_CY = BODY_CY + 148.0 * SCALE
HEADLIGHT_RING_WIDTH = 2.0 * SCALE

WHEEL_W = 60.0 * SCALE
WHEEL_H = 18.0 * SCALE
WHEEL_R = 9.0 * SCALE
WHEEL_TOP = BODY_BOTTOM - 40.0 * SCALE  # 33 px of tyre above the sill
WHEEL_OFFSET = 90.0 * SCALE  # keeps both tyres inside the 199 px bottom corners

BODY_STROKE = 1.0 * SCALE

# --- helpers -------------------------------------------------------------


def _box(cx, cy, r):
    return [SS * (cx - r), SS * (cy - r), SS * (cx + r), SS * (cy + r)]


def _rect(x0, y0, x1, y1):
    return [SS * x0, SS * y0, SS * x1, SS * y1]


def _rgba(palette, key):
    return palette[key] + (palette.get(key + "_alpha", 255),)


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


def _headlight_x(index):
    """Centre of the left (0) or right (1) headlight, inset from the body."""
    inset = BODY_LEFT + HEADLIGHT_INSET
    return inset if index == 0 else SIZE - inset


def _wheel_x(index):
    """Centre of the left (0) or right (1) wheel pair, inside the body."""
    return CX - WHEEL_OFFSET if index == 0 else CX + WHEEL_OFFSET


def _compose(base, palette):
    """Stamp the railcar onto a supersampled base image."""
    image = base.convert("RGBA")

    def flush(painter):
        overlay = Image.new("RGBA", image.size, (0, 0, 0, 0))
        painter(ImageDraw.Draw(overlay))
        return Image.alpha_composite(image, overlay)

    def body(draw):
        draw.rounded_rectangle(
            _rect(BODY_LEFT, BODY_TOP, BODY_RIGHT, BODY_BOTTOM),
            radius=SS * BODY_R,
            fill=_rgba(palette, "body"),
            outline=_rgba(palette, "rim"),
            width=max(1, int(round(SS * BODY_STROKE))),
        )

    def glass(draw):
        draw.rounded_rectangle(
            _rect(
                CX - GLASS_W / 2.0,
                GLASS_TOP,
                CX + GLASS_W / 2.0,
                GLASS_BOTTOM,
            ),
            radius=SS * GLASS_R,
            fill=_rgba(palette, "glass"),
        )

    def stripe(draw):
        _bar(
            draw,
            (STRIPE_LEFT, STRIPE_CY),
            (STRIPE_LEFT + STRIPE_LENGTH, STRIPE_CY),
            STRIPE_WIDTH,
            _rgba(palette, "stripe"),
        )

    def wheels(draw):
        for index in (0, 1):
            centre = _wheel_x(index)
            draw.rounded_rectangle(
                _rect(
                    centre - WHEEL_W / 2.0,
                    WHEEL_TOP,
                    centre + WHEEL_W / 2.0,
                    WHEEL_TOP + WHEEL_H,
                ),
                radius=SS * WHEEL_R,
                fill=_rgba(palette, "wheel"),
            )

    def headlights():
        def paint(draw):
            # Ring first, then the disc: ImageDraw writes raw RGBA, so the
            # 90 % disc stays (colour, 230) and blends with the body when the
            # layer is composited once — not with the ring underneath it.
            for index in (0, 1):
                centre = _headlight_x(index)
                draw.ellipse(
                    _box(centre, HEADLIGHT_CY, HEADLIGHT_R + HEADLIGHT_RING_WIDTH),
                    fill=_rgba(palette, "ring"),
                )
                draw.ellipse(
                    _box(centre, HEADLIGHT_CY, HEADLIGHT_R),
                    fill=_rgba(palette, "headlight"),
                )

        return paint

    for painter in (body, glass, stripe, wheels, headlights()):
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
        "body": BODY,
        "rim": RIM,
        "glass": GLASS,
        "stripe": accent,
        "headlight": HEADLIGHT,
        "headlight_alpha": HEADLIGHT_ALPHA,
        "ring": HEADLIGHT_RING,
        "wheel": WHEEL,
    }


DARK_PALETTE = {
    "flat": True,
    "tile_edge": DARK_BASE,
    "tile_centre": DARK_BASE,
    "body": DARK_BODY,
    "rim": DARK_RIM,
    "glass": DARK_GLASS,
    "stripe": AMBER,
    "stripe_alpha": 230,  # 90 %
    "headlight": DARK_HEADLIGHT,
    "headlight_alpha": HEADLIGHT_ALPHA,
    "ring": DARK_HEADLIGHT_RING,
    "wheel": DARK_WHEEL,
}

TINTED_PALETTE = {
    "flat": True,
    "tile_edge": TINT_BASE,
    "tile_centre": TINT_BASE,
    "body": TINT_BODY,
    "rim": TINT_DETAIL,
    "glass": TINT_DETAIL,
    "stripe": TINT_DETAIL,
    "headlight": TINT_HEADLIGHT,
    "ring": TINT_DETAIL,
    "wheel": TINT_DETAIL,
}


def _render(palette):
    return _finish(_compose(_tile(palette), palette))


def make_default():
    return _render(default_palette())


def make_dark():
    return _render(DARK_PALETTE)


def make_tinted():
    return _render(TINTED_PALETTE)


def make_grey():
    return _render(GREY_PALETTE)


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
        _write_alternate(name, _render(alternate_palette(accent)))
    _write_alternate(GREY_NAME, make_grey())


def _write_alternate(name, image):
    directory = alternate_set_dir(name)
    directory.mkdir(parents=True, exist_ok=True)
    (directory / ALTERNATE_CONTENTS).write_text(
        json.dumps(alternate_contents(), indent=2) + "\n",
        encoding="utf-8",
    )
    _write_png(directory / ALTERNATE_PNG, image)


def _blend(over, under, alpha):
    """Flatten `over` at `alpha` onto `under`, the way the PNG ends up."""
    a = alpha / 255.0
    return tuple(int(round(a * o + (1.0 - a) * u)) for o, u in zip(over, under))


# Geometry spot checks on the primary tile: (x, y, expected colour, tolerance).
# Points are derived from the geometry so they follow any change to SCALE.
PROBES = (
    (CX, (BODY_TOP + GLASS_TOP) / 2.0, BODY, 6),  # body, roof to windscreen
    (CX, (GLASS_TOP + GLASS_BOTTOM) / 2.0, GLASS, 6),  # windscreen band
    (CX, STRIPE_CY, AMBER, 10),  # accent stripe
    (_headlight_x(0), HEADLIGHT_CY, _blend(HEADLIGHT, BODY, HEADLIGHT_ALPHA), 10),
    (_wheel_x(0), WHEEL_TOP + WHEEL_H / 2.0, WHEEL, 8),  # wheel
    (60, 60, TILE_EDGE, 6),  # open tile, outside the mark
)

# Greyscale spot checks on AppIconGrey: body, windscreen, stripe, plate.
GREY_PROBES = (
    (CX, (BODY_TOP + GLASS_TOP) / 2.0, GREY_RING, 6),
    (CX, (GLASS_TOP + GLASS_BOTTOM) / 2.0, GREY_TILE, 6),
    (CX, STRIPE_CY, GREY_MINUTE, 10),
    (60, 60, GREY_TILE, 6),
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
    for name in expected:
        if not (ICONSET_DIR / name).is_file():
            problems.append(f"missing {name}")
    if problems:
        print(f"FAIL AppIcon/Contents.json: {', '.join(problems)}")
        return False
    print("OK   AppIcon/Contents.json: default/dark/tinted 1024 slots")
    return True


def _check_geometry():
    return _check_probes(ICONSET_DIR / "icon-default.png", PROBES, "AppIcon/icon-default.png")


def _check_grey_geometry():
    return _check_probes(
        alternate_set_dir(GREY_NAME) / ALTERNATE_PNG, GREY_PROBES, f"AppIcon{GREY_NAME}"
    )


def _check_probes(path, probes, label):
    if not path.is_file():
        return False
    failures = 0
    with Image.open(path) as image:
        tile = image.convert("RGB")
        for x, y, expected, tolerance in probes:
            actual = tile.getpixel((int(round(x)), int(round(y))))
            delta = max(abs(a - b) for a, b in zip(actual, expected))
            if delta > tolerance:
                print(
                    f"FAIL geometry ({int(x)}, {int(y)}): {actual} "
                    f"vs {expected} (delta {delta})"
                )
                failures += 1
    if not failures:
        print(f"OK   {label}: {len(probes)} geometry probes")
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

    grey_directory = alternate_set_dir(GREY_NAME)
    if not _check_png(
        grey_directory / ALTERNATE_PNG, f"AppIcon{GREY_NAME}/{ALTERNATE_PNG}"
    ):
        failures += 1
    if not _check_alternate_contents(GREY_NAME):
        failures += 1
    if not _check_grey_geometry():
        failures += 1

    if failures:
        print(f"check failed: {failures} problem(s)")
        return 1
    print("check passed")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Generate or verify the app icons."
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
