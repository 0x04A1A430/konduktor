#!/usr/bin/env python3
"""Generate the opaque 1024x1024 Konduktor app icons.

No arguments. Writes icon-default.png, icon-dark.png and icon-tinted.png into
App/Assets.xcassets/AppIcon.appiconset/. Output is deterministic (no random
values, no timestamps) and fully opaque RGB.
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
ICONSET_DIR = (
    Path(__file__).resolve().parent.parent
    / "App"
    / "Assets.xcassets"
    / "AppIcon.appiconset"
)

WHITE = (255, 255, 255)
ACCENT = (0xF2, 0xB2, 0x5C)

DEFAULT_TOP = (0x23, 0x29, 0x38)
DEFAULT_BOTTOM = (0x14, 0x18, 0x21)
DARK_TOP = (0x0E, 0x11, 0x17)
DARK_BOTTOM = (0x0A, 0x0C, 0x11)

# Geometry shared by every variant.
RAIL_LEFT = 160
RAIL_RIGHT = 864
RAIL_HEIGHT = 14
RING_DIAMETER = 64
RING_STROKE = 10
RING_LEFT_CENTER = (200, 512)
RING_RIGHT_CENTER = (824, 512)
ACCENT_DIAMETER = 180
GLOW_RADIUS = 60
GLOW_OPACITY = 0.35


def vertical_gradient(top, bottom):
    """Return an RGB image filled with a top-to-bottom linear gradient."""
    image = Image.new("RGB", (SIZE, SIZE))
    draw = ImageDraw.Draw(image)
    for y in range(SIZE):
        t = y / float(SIZE - 1)
        color = tuple(
            int(round(top[i] + (bottom[i] - top[i]) * t)) for i in range(3)
        )
        draw.line([(0, y), (SIZE - 1, y)], fill=color)
    return image


def draw_geometry(image, rail_alpha, ring_alpha):
    """Stamp the rail, the two rings and the glowing accent disc on `image`."""
    canvas = image.convert("RGBA")

    # Glow: blur a solid accent disc, then scale its alpha down to 35%.
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    r = ACCENT_DIAMETER // 2
    cx, cy = SIZE // 2, SIZE // 2
    glow_draw.ellipse(
        [cx - r, cy - r, cx + r, cy + r], fill=ACCENT + (255,)
    )
    glow = glow.filter(ImageFilter.GaussianBlur(GLOW_RADIUS))
    glow.putalpha(
        glow.getchannel("A").point(lambda v: int(round(v * GLOW_OPACITY)))
    )
    canvas = Image.alpha_composite(canvas, glow)

    # Semi-transparent white details live on their own layer so they are
    # alpha-composited over the gradient instead of replacing pixels.
    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    overlay_draw = ImageDraw.Draw(overlay)

    # Horizontal rail line (14 px tall, vertically centred on y=512).
    rail_top = SIZE // 2 - RAIL_HEIGHT // 2
    overlay_draw.rectangle(
        [RAIL_LEFT, rail_top, RAIL_RIGHT, rail_top + RAIL_HEIGHT - 1],
        fill=WHITE + (rail_alpha,),
    )

    # Two rings, outer diameter 64, stroke 10.
    for center in (RING_LEFT_CENTER, RING_RIGHT_CENTER):
        half_path = RING_DIAMETER // 2 - RING_STROKE // 2
        overlay_draw.ellipse(
            [
                center[0] - half_path,
                center[1] - half_path,
                center[0] + half_path,
                center[1] + half_path,
            ],
            outline=WHITE + (ring_alpha,),
            width=RING_STROKE,
        )

    canvas = Image.alpha_composite(canvas, overlay)

    # Accent disc on top of the rail.
    draw = ImageDraw.Draw(canvas)
    draw.ellipse(
        [cx - r, cy - r, cx + r, cy + r], fill=ACCENT + (255,)
    )

    return canvas.convert("RGB")


def make_default():
    base = vertical_gradient(DEFAULT_TOP, DEFAULT_BOTTOM)
    return draw_geometry(base, rail_alpha=56, ring_alpha=115)


def make_dark():
    base = vertical_gradient(DARK_TOP, DARK_BOTTOM)
    # Same geometry, white alphas lowered by roughly 30%.
    return draw_geometry(base, rail_alpha=39, ring_alpha=80)


def make_tinted(default_icon):
    return default_icon.convert("L").convert("RGB")


def main():
    ICONSET_DIR.mkdir(parents=True, exist_ok=True)

    default_icon = make_default()
    icons = {
        "icon-default.png": default_icon,
        "icon-dark.png": make_dark(),
        "icon-tinted.png": make_tinted(default_icon),
    }

    for name, icon in icons.items():
        icon.convert("RGB").save(ICONSET_DIR / name, format="PNG")
        print("wrote", ICONSET_DIR / name)


if __name__ == "__main__":
    main()
