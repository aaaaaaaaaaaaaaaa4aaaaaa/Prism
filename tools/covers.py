"""Cover artwork helpers: optimise extracted osu! backgrounds and generate
procedural neon covers when a song has no image. Needs Pillow + numpy."""
from __future__ import annotations

import hashlib
import io

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

MAX_SIDE = 512
QUALITY = 80
VOID = (9, 10, 15)
CYAN = (0, 240, 255)
MAGENTA = (255, 42, 133)
GOLD = (255, 230, 0)
VIOLET = (165, 75, 255)


def optimize_cover(data: bytes) -> bytes | None:
    """Any image bytes -> RGB JPEG that fits in 512x512 (aspect kept), quality 80."""
    try:
        img = Image.open(io.BytesIO(data))
        img.load()
    except Exception:
        return None
    if img.mode not in ("RGB", "L"):
        bg = Image.new("RGB", img.size, VOID)
        img = img.convert("RGBA")
        bg.paste(img, mask=img.split()[-1])
        img = bg
    img = img.convert("RGB")
    img.thumbnail((MAX_SIDE, MAX_SIDE), Image.LANCZOS)
    out = io.BytesIO()
    img.save(out, "JPEG", quality=QUALITY, optimize=True, progressive=True)
    return out.getvalue()


def procedural_cover(seed_text: str, size: int = MAX_SIDE) -> bytes:
    """Clean geometric neon cover in Prism's palette, stable for a given seed."""
    h = hashlib.sha1(seed_text.encode("utf-8")).digest()
    accents = [CYAN, MAGENTA, GOLD, VIOLET]
    a = accents[h[0] % 4]
    b = accents[(h[0] // 4 + 1 + (h[0] % 4)) % 4]
    if a == b:
        b = MAGENTA if a != MAGENTA else CYAN
    ys, xs = np.mgrid[0:size, 0:size].astype(np.float32) / size
    angle = (h[1] / 255.0) * np.pi
    t = np.clip(xs * np.cos(angle) + ys * np.sin(angle), 0, 1)[..., None]
    base = np.array(VOID, np.float32)
    grad = base + (np.array(a, np.float32) * (1 - t) + np.array(b, np.float32) * t - base) * 0.22
    r = np.hypot(xs - 0.5, ys - 0.55)[..., None]
    grad += np.array(b, np.float32) * np.exp(-(r / 0.28) ** 2) * 0.25
    img = Image.fromarray(np.clip(grad, 0, 255).astype(np.uint8), "RGB")

    glow = Image.new("RGB", (size, size), (0, 0, 0))
    d = ImageDraw.Draw(glow)
    w = max(2, size // 90)
    # Concentric squares receding (the 3x3 tunnel motif)
    for k in range(5):
        m = size * (0.08 + k * 0.075)
        col = tuple(int(c * (0.55 - k * 0.09)) for c in a)
        d.rectangle([m, m, size - m, size - m], outline=col, width=max(1, w // 2))
    # Split prism outline
    cx, top, bot, hw = size / 2, size * 0.30, size * 0.72, size * 0.24
    d.line([(cx, top), (cx - hw, bot), (cx, bot)], fill=MAGENTA, width=w)
    d.line([(cx, top), (cx + hw, bot), (cx, bot)], fill=CYAN, width=w)
    d.line([(cx, top), (cx, bot)], fill=GOLD, width=w)
    blurred = glow.filter(ImageFilter.GaussianBlur(size / 80))
    img = Image.fromarray(np.clip(np.asarray(img, np.float32) + np.asarray(blurred, np.float32) * 0.9
                                  + np.asarray(glow, np.float32), 0, 255).astype(np.uint8), "RGB")
    out = io.BytesIO()
    img.save(out, "JPEG", quality=QUALITY, optimize=True)
    return out.getvalue()
