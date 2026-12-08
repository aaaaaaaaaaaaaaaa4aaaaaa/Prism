"""Stamp a gold "DEV" badge onto the launcher icons, in place.

CI runs this only for the private Prism Dev build, so the dev app is easy to
tell apart from the normal Prism icon on the home screen. The badge sits inside
the adaptive-icon safe zone (the middle 66%), so no launcher mask crops it.

    python tools/make_dev_icons.py [game/icons]
"""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

GOLD = (255, 230, 0, 255)
VOID = (9, 10, 15, 255)
FONT = Path(__file__).resolve().parent.parent / "game" / "fonts" / "InterDisplay-Bold.ttf"


def stamp(img: Image.Image, cx: float, cy: float, height: float) -> Image.Image:
    """Draw a rounded gold pill with "DEV" centred at (cx, cy)."""
    img = img.convert("RGBA")
    ss = 4  # supersample for smooth edges
    layer = Image.new("RGBA", (img.width * ss, img.height * ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    h = height * ss
    font = ImageFont.truetype(str(FONT), int(h * 0.72))
    tw = d.textlength("DEV", font=font)
    w = tw + h * 0.9
    x0, y0 = cx * ss - w / 2, cy * ss - h / 2
    d.rounded_rectangle([x0, y0, x0 + w, y0 + h], radius=h / 2, fill=GOLD, outline=VOID, width=max(2, int(h * 0.07)))
    d.text((cx * ss, cy * ss), "DEV", font=font, fill=VOID, anchor="mm")
    layer = layer.resize(img.size, Image.LANCZOS)
    return Image.alpha_composite(img, layer)


def main() -> None:
    icons = Path(sys.argv[1] if len(sys.argv) > 1 else "game/icons")
    for name, cy, height in [("icon_192.png", 150, 40), ("icon.png", None, None), ("icon_fg_432.png", 318, 64)]:
        p = icons / name
        if not p.exists():
            continue
        img = Image.open(p)
        if cy is None:  # project icon: scale the 192 layout
            s = img.width / 192.0
            out = stamp(img, img.width / 2, 150 * s, 40 * s)
        else:
            out = stamp(img, img.width / 2, cy, height)
        out.save(p)
        print("DEV badge ->", p)
    # Darker, warmer adaptive background so the dev app stands out at a glance.
    bg = icons / "icon_bg_432.png"
    if bg.exists():
        img = Image.open(bg).convert("RGB")
        tint = Image.new("RGB", img.size, (70, 52, 0))
        Image.blend(img, tint, 0.35).save(bg)
        print("warm background ->", bg)


if __name__ == "__main__":
    main()
