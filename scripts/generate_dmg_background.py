#!/usr/bin/env python3
"""Renders the DMG installer window background (1x and 2x PNGs).

Layout (660x520 points, matching scripts/make_dmg.sh): app icon at (170, 150),
Applications shortcut at (490, 150), "Read Me First" at (330, 290).
Requires Pillow (+ NumPy).
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 660, 520
APP_X, LINK_X, ICON_Y = 170, 490, 150

FONT_DIRS = ["/usr/share/fonts/opentype/inter", "/usr/share/fonts/truetype/inter", "/Library/Fonts",
             "/System/Library/Fonts", str(Path.home() / "Library/Fonts")]


def font(weight, size):
    names = {"bold": ["Inter-SemiBold.otf", "Inter-Bold.otf", "SFNS.ttf"],
             "medium": ["Inter-Medium.otf", "SFNS.ttf"], "regular": ["Inter-Regular.otf", "SFNS.ttf"]}[weight]
    for d in FONT_DIRS:
        for n in names:
            p = Path(d) / n
            if p.exists():
                return ImageFont.truetype(str(p), size)
    fallback = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if weight == "bold" else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
    return ImageFont.truetype(fallback, size)


def render(scale):
    w, h = W * scale, H * scale
    s = lambda v: int(v * scale)
    # Dark navy base with a subtle vertical gradient.
    t = np.linspace(0, 1, h)[:, None, None]
    top = np.array([16, 26, 46], dtype=float)
    bottom = np.array([9, 15, 29], dtype=float)
    arr = np.repeat(top * (1 - t) + bottom * t, w, axis=1)
    img = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")

    # Ambient light blobs (the same hollow-centre idea as the app background).
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((s(-140), s(-180), s(320), s(240)), outline=(62, 155, 224, 70), width=s(70))
    gd.ellipse((s(430), s(300), s(860), s(700)), outline=(60, 207, 166, 60), width=s(70))
    gd.ellipse((s(380), s(-160), s(760), s(160)), outline=(240, 116, 24, 34), width=s(60))
    glow = glow.filter(ImageFilter.GaussianBlur(s(55)))
    img = Image.alpha_composite(img, glow)
    d = ImageDraw.Draw(img)

    d.text((w // 2, s(40)), "Install Inset", font=font("bold", s(22)), fill=(232, 238, 246), anchor="mm")
    d.text((w // 2, s(64)), "Drag Inset onto the Applications folder", font=font("regular", s(13)), fill=(142, 156, 178), anchor="mm")

    # Dotted arrow between the icons.
    ax0, ax1, ay = s(APP_X + 70), s(LINK_X - 70), s(ICON_Y)
    for i in range(ax0, ax1 - s(14), s(12)):
        d.rounded_rectangle((i, ay - s(2), i + s(6), ay + s(2)), radius=s(2), fill=(111, 214, 230))
    d.polygon([(ax1, ay), (ax1 - s(16), ay - s(10)), (ax1 - s(16), ay + s(10))], fill=(111, 214, 230))

    # Light chips behind Finder's (dark) icon labels.
    for cx, cy in ((APP_X, ICON_Y), (LINK_X, ICON_Y), (330, 290)):
        d.rounded_rectangle((s(cx - 58), s(cy + 54), s(cx + 58), s(cy + 75)), radius=s(10), fill=(226, 231, 239))

    card = (s(36), s(372), w - s(36), h - s(22))
    d.rounded_rectangle(card, radius=s(14), fill=(8, 13, 25, 235), outline=(40, 54, 80), width=max(1, s(1)))
    steps = [
        ("1", "Drag Inset into Applications."),
        ("2", "This build isn’t Apple-signed: open Read Me First for the one-line"),
        ("", "command that opens it without the security warning."),
        ("3", "Press  ⌘ ⇧ Space  any time to show or hide Inset."),
    ]
    y = card[1] + s(18)
    for num, text in steps:
        cx, cy = card[0] + s(26), y + s(9)
        if num:
            d.ellipse((cx - s(10), cy - s(10), cx + s(10), cy + s(10)), fill=(240, 116, 24))
            d.text((cx, cy), num, font=font("bold", s(11)), fill=(255, 255, 255), anchor="mm")
        d.text((card[0] + s(46), y + s(1)), text, font=font("medium", s(12)), fill=(214, 222, 234))
        y += s(24) if num != "2" else s(18)
    return img.convert("RGB")


if __name__ == "__main__":
    out = Path(__file__).resolve().parent.parent / "Packaging"
    render(1).save(out / "dmg-background.png")
    render(2).save(out / "dmg-background@2x.png")
    print("wrote", out / "dmg-background.png")
