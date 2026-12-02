#!/usr/bin/env python3
"""Renders Inset's icon family from one geometric definition.

The mark: two softly offset rounded panels on a graphite base — a small
floating surface inside a larger workspace. The front panel is frosted glass:
the back panel shows through it, diffused.

Outputs (Packaging/):
  AppIcon.icns                 primary macOS app icon (all sizes)
  AppIcon-1024.png             preview
  Branding/inset-icon.svg      vector master (primary)
  Branding/inset-icon-dark.svg / -light.svg / -mono.svg   appearance variants
  Branding/icon-dark-1024.png, icon-light-1024.png      raster variants
  Branding/icon-small-*.png    simplified small-size rendition (16/32)
  Branding/menubar-template.svg + menubar-template@2x.png  monochrome menu bar glyph
  Branding/collapsed-symbol.svg  collapsed-panel symbol

Requires Pillow and NumPy:  python3 scripts/generate_icon.py
"""
import io
import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Packaging"
BRAND = OUT / "Branding"

# Geometry on a 1024 grid (macOS icon template: 824 body, 100 margin).
BODY = (100, 100, 924, 924)
BODY_R = 186
BACK = (232, 250, 700, 664)      # larger, upper-left panel
BACK_R = 72
FRONT = (382, 420, 802, 786)     # floating panel, offset down-right
FRONT_R = 64

PALETTES = {
    # base top, base bottom, back top, back bottom, front tint (rgba), rim
    "primary": dict(base=((50, 54, 61), (22, 24, 28)), back=((214, 219, 226), (150, 158, 170)),
                    front=(118, 136, 160, 150), rim=(255, 255, 255, 56)),
    "dark": dict(base=((34, 37, 43), (13, 14, 17)), back=((176, 183, 194), (112, 121, 135)),
                 front=(98, 116, 142, 160), rim=(255, 255, 255, 40)),
    "light": dict(base=((236, 238, 242), (202, 207, 214)), back=((255, 255, 255), (226, 230, 236)),
                  front=(112, 130, 154, 150), rim=(255, 255, 255, 150)),
}


def vgrad(w, h, top, bottom):
    t = np.linspace(0, 1, h)[:, None]
    top = np.array(top, dtype=float)
    bottom = np.array(bottom, dtype=float)
    rows = top[None, :] * (1 - t) + bottom[None, :] * t
    arr = np.repeat(rows[:, None, :], w, axis=1)
    return Image.fromarray(arr.astype(np.uint8), "RGBA" if len(top) == 4 else "RGB")


def rr_mask(size, rect, r, scale):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle([v * scale for v in rect], radius=r * scale, fill=255)
    return m


def render(palette, size=1024, ss=3):
    p = PALETTES[palette]
    W = size * ss
    sc = W / 1024
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))

    # Body: graphite squircle with a soft vertical gradient and a faint top light.
    body_mask = rr_mask((W, W), BODY, BODY_R, sc)
    base = vgrad(W, W, p["base"][0] + (255,), p["base"][1] + (255,))
    glow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([200 * sc, -260 * sc, 980 * sc, 520 * sc], fill=(255, 255, 255, 26))
    glow = glow.filter(ImageFilter.GaussianBlur(120 * sc))
    base.alpha_composite(glow)
    body = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    body.paste(base, (0, 0), body_mask)

    # Shadow of the body (subtle, within the template margin).
    shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([v * sc for v in (110, 124, 914, 940)], radius=BODY_R * sc, fill=(0, 0, 0, 90))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18 * sc))
    canvas.alpha_composite(shadow)
    canvas.alpha_composite(body)

    # Back panel: frosted silver.
    back_mask = rr_mask((W, W), BACK, BACK_R, sc)
    back_fill = vgrad(W, W, p["back"][0] + (255,), p["back"][1] + (255,))
    back = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    back.paste(back_fill, (0, 0), back_mask)
    # Gentle inner shading so it reads as a surface, not a flat shape.
    back_shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(back_shadow).rounded_rectangle([v * sc for v in (BACK[0], BACK[1] + 18, BACK[2], BACK[3] + 26)],
                                                  radius=BACK_R * sc, fill=(0, 0, 0, 70))
    back_shadow = back_shadow.filter(ImageFilter.GaussianBlur(26 * sc))
    canvas.alpha_composite(back_shadow)
    canvas.alpha_composite(back)

    # Front panel: soft drop shadow, then frosted glass (blurred backdrop + tint).
    fshadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(fshadow).rounded_rectangle([v * sc for v in (FRONT[0] + 6, FRONT[1] + 26, FRONT[2] + 6, FRONT[3] + 34)],
                                              radius=FRONT_R * sc, fill=(0, 0, 0, 120))
    fshadow = fshadow.filter(ImageFilter.GaussianBlur(30 * sc))
    canvas.alpha_composite(fshadow)

    front_mask = rr_mask((W, W), FRONT, FRONT_R, sc)
    backdrop = canvas.filter(ImageFilter.GaussianBlur(34 * sc))
    tint = Image.new("RGBA", (W, W), p["front"])
    frosted = Image.alpha_composite(backdrop, tint)
    # Faint vertical sheen on the glass.
    sheen = vgrad(W, W, (255, 255, 255, 46), (255, 255, 255, 0))
    frosted = Image.alpha_composite(frosted, sheen)
    front = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    front.paste(frosted, (0, 0), front_mask)
    canvas.alpha_composite(front)

    # Rims: a hairline highlight on the glass edge and on the body's top edge.
    rim = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(rim)
    d.rounded_rectangle([v * sc for v in FRONT], radius=FRONT_R * sc, outline=p["rim"], width=max(int(3 * sc), 1))
    d.rounded_rectangle([v * sc for v in BODY], radius=BODY_R * sc, outline=(255, 255, 255, 22), width=max(int(3 * sc), 1))
    fade = vgrad(W, W, (255, 255, 255, 255), (255, 255, 255, 60)).getchannel("A")
    rim.putalpha(Image.fromarray((np.array(rim.getchannel("A"), dtype=float) * np.array(fade, dtype=float) / 255).astype(np.uint8)))
    canvas.alpha_composite(rim)

    return canvas.resize((size, size), Image.LANCZOS)


def render_small(size):
    """Simplified rendition for 16/32 px: flat shapes, no blur, crisp edges."""
    ss = 8
    W = size * ss
    sc = W / 1024
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([v * sc for v in BODY], radius=BODY_R * sc, fill=(38, 41, 47, 255))
    d.rounded_rectangle([v * sc for v in (220, 236, 712, 676)], radius=84 * sc, fill=(206, 212, 220, 255))
    d.rounded_rectangle([v * sc for v in (360, 400, 820, 806)], radius=76 * sc, fill=(38, 41, 47, 255))
    d.rounded_rectangle([v * sc for v in (396, 436, 784, 770)], radius=60 * sc, fill=(120, 136, 158, 255))
    return img.resize((size, size), Image.LANCZOS)


def png_bytes(img):
    buf = io.BytesIO()
    img.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def write_icns(master, path):
    small16 = render_small(16)
    small32 = render_small(32)
    small64 = render_small(64)
    sizes = {16: small16, 32: small32, 64: small64}
    def at(n):
        return sizes.get(n) or master.resize((n, n), Image.LANCZOS)
    entries = [(b"icp4", 16), (b"icp5", 32), (b"icp6", 64), (b"ic07", 128), (b"ic08", 256), (b"ic09", 512),
               (b"ic10", 1024), (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512)]
    chunks = b""
    for tag, n in entries:
        data = png_bytes(at(n))
        chunks += tag + struct.pack(">I", len(data) + 8) + data
    path.write_bytes(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)


def svg_icon(palette):
    p = PALETTES[palette]
    def rgb(c):
        return "#%02X%02X%02X" % c[:3]
    fa = p["front"][3] / 255
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <title>Inset</title>
  <defs>
    <linearGradient id="base" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{rgb(p['base'][0])}"/><stop offset="1" stop-color="{rgb(p['base'][1])}"/>
    </linearGradient>
    <linearGradient id="back" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{rgb(p['back'][0])}"/><stop offset="1" stop-color="{rgb(p['back'][1])}"/>
    </linearGradient>
    <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.18"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/>
    </linearGradient>
    <filter id="frost" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="34"/></filter>
    <filter id="soft" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="28"/></filter>
    <clipPath id="frontClip"><rect x="{FRONT[0]}" y="{FRONT[1]}" width="{FRONT[2]-FRONT[0]}" height="{FRONT[3]-FRONT[1]}" rx="{FRONT_R}"/></clipPath>
  </defs>
  <rect x="{BODY[0]}" y="{BODY[1]}" width="{BODY[2]-BODY[0]}" height="{BODY[3]-BODY[1]}" rx="{BODY_R}" fill="url(#base)"/>
  <rect x="{BACK[0]}" y="{BACK[1]+20}" width="{BACK[2]-BACK[0]}" height="{BACK[3]-BACK[1]}" rx="{BACK_R}" fill="#000" opacity="0.28" filter="url(#soft)"/>
  <rect x="{BACK[0]}" y="{BACK[1]}" width="{BACK[2]-BACK[0]}" height="{BACK[3]-BACK[1]}" rx="{BACK_R}" fill="url(#back)"/>
  <rect x="{FRONT[0]+6}" y="{FRONT[1]+28}" width="{FRONT[2]-FRONT[0]}" height="{FRONT[3]-FRONT[1]}" rx="{FRONT_R}" fill="#000" opacity="0.45" filter="url(#soft)"/>
  <g clip-path="url(#frontClip)">
    <rect x="{BACK[0]}" y="{BACK[1]}" width="{BACK[2]-BACK[0]}" height="{BACK[3]-BACK[1]}" rx="{BACK_R}" fill="url(#back)" filter="url(#frost)"/>
    <rect x="{FRONT[0]}" y="{FRONT[1]}" width="{FRONT[2]-FRONT[0]}" height="{FRONT[3]-FRONT[1]}" fill="{rgb(p['front'])}" opacity="{fa:.2f}"/>
    <rect x="{FRONT[0]}" y="{FRONT[1]}" width="{FRONT[2]-FRONT[0]}" height="{FRONT[3]-FRONT[1]}" fill="url(#sheen)"/>
  </g>
  <rect x="{FRONT[0]+1.5}" y="{FRONT[1]+1.5}" width="{FRONT[2]-FRONT[0]-3}" height="{FRONT[3]-FRONT[1]-3}" rx="{FRONT_R-1.5}" fill="none" stroke="#FFFFFF" stroke-opacity="{p['rim'][3]/255:.2f}" stroke-width="3"/>
</svg>
"""


MONO_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <title>Inset (monochrome)</title>
  <path fill="#000" fill-rule="evenodd" d="M286 250h340a74 74 0 0 1 74 74v96H446a64 64 0 0 0-64 64v180h-96a74 74 0 0 1-74-74V324a74 74 0 0 1 74-74Z"/>
  <rect x="382" y="420" width="420" height="366" rx="64" fill="#000"/>
</svg>
"""

MENUBAR_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 18 18" width="18" height="18">
  <title>Inset menu bar template</title>
  <path fill="none" stroke="#000" stroke-width="1.35" d="M6.4 12.6H4.6a2.4 2.4 0 0 1-2.4-2.4V5.4A2.4 2.4 0 0 1 4.6 3h5.4a2.4 2.4 0 0 1 2.4 2.4V6"/>
  <rect x="7.4" y="7" width="8.6" height="8.2" rx="2.2" fill="#000"/>
</svg>
"""

COLLAPSED_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 64" width="24" height="64">
  <title>Inset collapsed panel</title>
  <rect x="7" y="2" width="10" height="60" rx="5" fill="#000" opacity="0.85"/>
  <rect x="10.5" y="24" width="3" height="16" rx="1.5" fill="#FFF" opacity="0.7"/>
</svg>
"""


def menubar_png(scale):
    """Rasterised template glyph (black on transparent) mirroring MenuBarIcon in the app."""
    ss = 8
    W = 18 * scale * ss
    k = W / 18
    img = Image.new("L", (W, W), 0)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([2.2 * k, 3.0 * k, 12.4 * k, 12.6 * k], radius=2.4 * k, outline=255, width=max(int(1.35 * k), 1))
    d.rounded_rectangle([6.4 * k, 6.0 * k, 17.0 * k, 16.2 * k], radius=3 * k, fill=0)
    d.rounded_rectangle([7.4 * k, 7.0 * k, 16.0 * k, 15.2 * k], radius=2.2 * k, fill=255)
    a = img.resize((18 * scale, 18 * scale), Image.LANCZOS)
    out = Image.new("RGBA", a.size, (0, 0, 0, 0))
    out.putalpha(a)
    return out


def main():
    BRAND.mkdir(parents=True, exist_ok=True)
    primary = render("primary")
    primary.save(OUT / "AppIcon-1024.png")
    write_icns(primary, OUT / "AppIcon.icns")
    render("dark").save(BRAND / "icon-dark-1024.png")
    render("light").save(BRAND / "icon-light-1024.png")
    for n in (16, 32):
        render_small(n).save(BRAND / f"icon-small-{n}.png")
    (BRAND / "inset-icon.svg").write_text(svg_icon("primary"))
    (BRAND / "inset-icon-dark.svg").write_text(svg_icon("dark"))
    (BRAND / "inset-icon-light.svg").write_text(svg_icon("light"))
    (BRAND / "inset-icon-mono.svg").write_text(MONO_SVG)
    (BRAND / "menubar-template.svg").write_text(MENUBAR_SVG)
    (BRAND / "collapsed-symbol.svg").write_text(COLLAPSED_SVG)
    menubar_png(2).save(BRAND / "menubar-template@2x.png")
    menubar_png(1).save(BRAND / "menubar-template.png")
    # Contact sheet for review.
    sheet = Image.new("RGBA", (1024 * 3 + 80, 1024 + 40), (128, 128, 128, 255))
    for i, name in enumerate(["primary", "dark", "light"]):
        img = primary if name == "primary" else Image.open(BRAND / f"icon-{name}-1024.png")
        sheet.alpha_composite(img, (20 + i * (1024 + 20), 20))
    sheet.convert("RGB").resize((sheet.width // 4, sheet.height // 4), Image.LANCZOS).save(BRAND / "contact-sheet.png")
    print("wrote", OUT / "AppIcon.icns")


if __name__ == "__main__":
    main()
