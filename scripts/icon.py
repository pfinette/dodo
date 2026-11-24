"""WOPR's app icon, after hardware-ui's device_icon.py.

`wopr` (the default, the shipped icon) is an homage to WOPR's cabinet in WarGames: a lamp field
blinking through its game, over six plan lamps with two lit green.
`dark` and `paper` are the earlier plan-screen device, kept as alternatives.

Drawn at 4x on Apple's 1024 icon grid (824 pt squircle at 100 pt inset), then downsampled.

Usage: uv run --with pillow --with numpy python scripts/icon.py mac/assets/icon.png [wopr|dark|paper]
"""

import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 4
N = 1024 * S

FACE_TOP = (0xE6, 0xE3, 0xDC)
FACE_BOTTOM = (0xD2, 0xCE, 0xC5)
GREEN = (0x5C, 0xC5, 0x66)
GREEN_DARK = (0x2A, 0x74, 0x34)
KEY_EDGE = (0x3F, 0x8F, 0x48)

SCREENS = {
    # Paper: the light-mode screen. The bezel, not brightness, marks its edge.
    "paper": dict(screen=(0xF8, 0xF8, 0xF5), edge=(0x9C, 0x98, 0x8F), text=(0x2C, 0x2C, 0x2A), dim=(0xD9, 0xD7, 0xD0), outline=GREEN_DARK),
    # Dark: the backlit screen of dark mode.
    "dark": dict(screen=(0x17, 0x18, 0x1A), edge=(0x0E, 0x0E, 0x0F), text=(0xE6, 0xE4, 0xDE), dim=(0x3A, 0x3D, 0x42), outline=GREEN),
}


def px(v):
    return int(round(v * S))


def squircle_mask(size, inset, exponent=5.0):
    half = (size - 2 * inset) / 2
    c = size / 2
    ys, xs = np.mgrid[0:size, 0:size].astype(np.float32) + 0.5
    d = np.abs((xs - c) / half) ** exponent + np.abs((ys - c) / half) ** exponent
    return (d <= 1.0).astype(np.float32)


def vertical_gradient(size, top, bottom):
    t = np.linspace(0.0, 1.0, size, dtype=np.float32)[:, None, None]
    rgb = (1 - t) * np.array(top, np.float32) + t * np.array(bottom, np.float32)
    rgb = np.broadcast_to(rgb, (size, size, 3)).copy()
    rgb += np.random.default_rng(7).uniform(-0.5, 0.5, rgb.shape).astype(np.float32)
    return np.clip(np.round(rgb), 0, 255).astype(np.uint8)


def rect(draw, box, **kw):
    draw.rounded_rectangle([px(v) for v in box], **{k: (px(v) if k in ("radius", "width") else v) for k, v in kw.items()})


def main(out, variant):
    c = SCREENS[variant]
    mask = squircle_mask(N, px(100))
    face = Image.fromarray(vertical_gradient(N, FACE_TOP, FACE_BOTTOM), "RGB")
    draw = ImageDraw.Draw(face)

    # Recessed screen.
    sx0, sy0, sx1, sy1 = 196, 200, 828, 604
    rect(draw, (sx0, sy0, sx1, sy1), radius=40, fill=c["edge"])
    rect(draw, (sx0 + 6, sy0 + 8, sx1 - 6, sy1 - 5), radius=35, fill=c["screen"])
    draw.line([(px(sx0 + 40), px(sy1 + 3)), (px(sx1 - 40), px(sy1 + 3))], fill=(0xF4, 0xF2, 0xEC), width=px(3))

    # The plan: four steps, each a slot and a title bar. Done steps are lit, the next is outlined.
    rows = [("done", 0.78), ("done", 0.58), ("next", 0.70), ("open", 0.46)]
    slot, bar_h, row_h = 58, 22, 86
    x0 = 258
    y0 = (sy0 + sy1) / 2 - (len(rows) * row_h - (row_h - slot)) / 2
    bar_x0, bar_x1 = x0 + slot + 40, sx1 - 64
    for i, (state, length) in enumerate(rows):
        y = y0 + i * row_h
        box = (x0, y, x0 + slot, y + slot)
        bar = (bar_x0, y + (slot - bar_h) / 2, bar_x0 + (bar_x1 - bar_x0) * length, y + (slot + bar_h) / 2)
        if state == "done":
            rect(draw, box, radius=8, fill=GREEN)
            rect(draw, bar, radius=bar_h / 2, fill=c["dim"])
        elif state == "next":
            rect(draw, box, radius=8, outline=c["outline"], width=9)
            rect(draw, bar, radius=bar_h / 2, fill=c["text"])
        else:
            rect(draw, box, radius=8, outline=c["dim"], width=9)
            rect(draw, bar, radius=bar_h / 2, fill=c["dim"])

    # The PLAN key: the one control, lit green like a record key, with a printed label line under it.
    kx0, ky0, kx1, ky1 = 392, 676, 632, 770
    rect(draw, (kx0, ky0 + 6, kx1, ky1 + 6), radius=14, fill=(0xB9, 0xB5, 0xAC))
    rect(draw, (kx0, ky0, kx1, ky1), radius=14, fill=GREEN, outline=KEY_EDGE, width=4)
    rect(draw, (472, 806, 552, 820), radius=7, fill=(0x8F, 0x8B, 0x83))

    finish(face, mask, out, rim_color=(0x8E, 0x8A, 0x82))


def finish(face, mask, out, rim_color):
    """Clips the face to the squircle and adds Apple's soft shadow and a thin rim."""
    alpha = Image.fromarray((mask * 255).astype(np.uint8), "L")
    shadow_alpha = alpha.filter(ImageFilter.GaussianBlur(px(14))).point(lambda v: int(v * 0.32))
    shadow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 255), (0, px(10)), shadow_alpha)

    device = face.convert("RGBA")
    device.putalpha(alpha)

    # A thin rim so the faceplate holds its edge on any background.
    rim = alpha.filter(ImageFilter.MinFilter(px(2) * 2 + 1))
    edge = Image.fromarray(np.clip(np.asarray(alpha, np.int16) - np.asarray(rim, np.int16), 0, 255).astype(np.uint8), "L")
    rim_layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    rim_layer.paste((*rim_color, 255), (0, 0), edge.point(lambda v: int(v * 0.55)))

    icon = Image.alpha_composite(Image.alpha_composite(shadow, device), rim_layer)
    icon.resize((1024, 1024), Image.LANCZOS).save(out)


# The homage: WOPR's cabinet from WarGames, a dark face covered in a field of lamps blinking
# through its game. The bottom row holds six bigger lamps, the day plan, two lit green.

CABINET_TOP = (0x3A, 0x3A, 0x39)
CABINET_BOTTOM = (0x24, 0x24, 0x23)
PANEL = (0x0F, 0x0F, 0x10)
LAMP_OFF = (0x2C, 0x2B, 0x29)
LAMPS = [((0xFF, 0xE6, 0xB0), 5), ((0xFF, 0x9E, 0x2C), 4), ((0xEE, 0x44, 0x36), 3)]


def homage(out):
    mask = squircle_mask(N, px(100))
    face = Image.fromarray(vertical_gradient(N, CABINET_TOP, CABINET_BOTTOM), "RGB")
    draw = ImageDraw.Draw(face)
    glow = Image.new("RGB", (N, N), (0, 0, 0))
    gdraw = ImageDraw.Draw(glow)

    # The lamp field, behind a recessed black panel.
    rect(draw, (170, 176, 854, 642), radius=34, fill=(0x08, 0x08, 0x09))
    rect(draw, (176, 182, 848, 638), radius=30, fill=PANEL)
    cols, rows, lamp, gap = 12, 8, 36, 16
    x0 = 512 - (cols * lamp + (cols - 1) * gap) / 2
    y0 = 410 - (rows * lamp + (rows - 1) * gap) / 2
    rng = np.random.default_rng(1983)
    colors, weights = zip(*LAMPS)
    p = np.array(weights, np.float32) / sum(weights)
    for r in range(rows):
        for k in range(cols):
            box = (x0 + k * (lamp + gap), y0 + r * (lamp + gap))
            box = (*box, box[0] + lamp, box[1] + lamp)
            if rng.random() < 0.45:
                color = colors[rng.choice(len(colors), p=p)]
                rect(draw, box, radius=13, fill=color)
                rect(gdraw, box, radius=13, fill=color)
            else:
                rect(draw, box, radius=13, fill=LAMP_OFF)

    # The day plan: six lamps on the cabinet, two done, the next outlined.
    slot, sgap = 64, 26
    sx0 = 512 - (6 * slot + 5 * sgap) / 2
    for i in range(6):
        box = (sx0 + i * (slot + sgap), 712, sx0 + i * (slot + sgap) + slot, 712 + slot)
        if i < 2:
            rect(draw, box, radius=11, fill=GREEN)
            rect(gdraw, box, radius=11, fill=GREEN)
        elif i == 2:
            rect(draw, box, radius=11, fill=(0x16, 0x1A, 0x16), outline=GREEN, width=8)
        else:
            rect(draw, box, radius=11, fill=(0x16, 0x16, 0x16), outline=(0x48, 0x48, 0x46), width=4)

    # Lit lamps bloom, as the dark-mode overdue lamp does.
    bloom = glow.filter(ImageFilter.GaussianBlur(px(12)))
    face = Image.fromarray(np.clip(np.asarray(face, np.int16) + (np.asarray(bloom, np.int16) * 0.32).astype(np.int16), 0, 255).astype(np.uint8))
    finish(face, mask, out, rim_color=(0x6A, 0x6A, 0x67))


if __name__ == "__main__":
    style = sys.argv[2] if len(sys.argv) > 2 else "wopr"
    homage(sys.argv[1]) if style == "wopr" else main(sys.argv[1], style)
