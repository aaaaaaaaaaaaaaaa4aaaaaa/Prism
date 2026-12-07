#!/usr/bin/env python3
"""Procedurally render the Prism launcher icons.

Electric Cyan 3x3 perspective grid tunnel + Hyper Magenta prism core on
Abyssal Obsidian. Writes:

  game/icons/icon.png            256x256  (Godot project icon)
  game/icons/icon_192.png        192x192  (Android legacy launcher icon)
  game/icons/icon_fg_432.png     432x432  (Android adaptive foreground, transparent)
  game/icons/icon_bg_432.png     432x432  (Android adaptive background)

Usage: python tools/make_icon.py
"""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "game" / "icons"

VOID = np.array([0x09, 0x0A, 0x0F]) / 255.0
PANEL = np.array([0x13, 0x16, 0x22]) / 255.0
CYAN = np.array([0x00, 0xF0, 0xFF]) / 255.0
MAGENTA = np.array([0xFF, 0x2A, 0x85]) / 255.0
GOLD = np.array([0xFF, 0xE6, 0x00]) / 255.0


def _grid(size: int):
    ys, xs = np.mgrid[0:size, 0:size].astype(np.float64) + 0.5
    return xs, ys


def seg_dist(xs, ys, a, b):
    ax, ay = a
    bx, by = b
    vx, vy = bx - ax, by - ay
    wx, wy = xs - ax, ys - ay
    t = np.clip((wx * vx + wy * vy) / max(vx * vx + vy * vy, 1e-9), 0.0, 1.0)
    dx, dy = wx - t * vx, wy - t * vy
    return np.sqrt(dx * dx + dy * dy)


class Canvas:
    """Premultiplied RGB + alpha accumulator."""

    def __init__(self, size: int):
        self.size = size
        self.xs, self.ys = _grid(size)
        self.rgb = np.zeros((size, size, 3))
        self.a = np.zeros((size, size))

    def add_glow_line(self, a, b, color, width, glow, strength=1.0):
        d = seg_dist(self.xs, self.ys, a, b)
        core = np.clip(width * 0.5 - d + 0.75, 0.0, 1.0)
        halo = np.exp(-d / glow) * 0.55
        inten = np.clip(core + halo, 0.0, 1.0) * strength
        self.rgb += inten[..., None] * color[None, None, :]
        self.a = np.clip(self.a + inten, 0.0, 1.0)

    def fill_polygon(self, pts, color_top, color_bottom, alpha=1.0):
        inside = point_in_poly(self.xs, self.ys, pts)
        ys_n = (self.ys - min(p[1] for p in pts)) / max(1e-6, (max(p[1] for p in pts) - min(p[1] for p in pts)))
        ys_n = np.clip(ys_n, 0, 1)[..., None]
        col = color_top[None, None, :] * (1 - ys_n) + color_bottom[None, None, :] * ys_n
        m = inside * alpha
        self.rgb = self.rgb * (1 - m[..., None]) + col * m[..., None]
        self.a = np.clip(self.a * (1 - m) + m, 0, 1)


def point_in_poly(xs, ys, pts):
    """Anti-aliased-ish polygon coverage via signed edge distances (convex polygons)."""
    cov = np.ones_like(xs)
    n = len(pts)
    # Orientation
    area = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
    sgn = 1.0 if area > 0 else -1.0
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        ex, ey = bx - ax, by - ay
        ln = np.hypot(ex, ey)
        d = ((xs - ax) * ey - (ys - ay) * ex) / ln * -sgn
        cov = np.minimum(cov, np.clip(d + 0.5, 0, 1))
    return cov


def draw_foreground(size: int, scale: float = 1.0) -> Canvas:
    """Tunnel + prism, centred, occupying `scale` of the canvas' safe area."""
    c = Canvas(size)
    cx = cy = size / 2
    s = size * 0.30 * scale          # half-size of the front square
    back = s * 0.28                  # half-size of the far square
    w = max(1.2, size * 0.008 * scale)
    g = size * 0.012 * scale

    def sq(h):
        return [(cx - h, cy - h), (cx + h, cy - h), (cx + h, cy + h), (cx - h, cy + h)]

    front, far = sq(s), sq(back)
    # Intermediate depth rings (perspective spacing)
    for k, depth in enumerate([0.62, 0.42]):
        h = back + (s - back) * depth
        r = sq(h)
        for i in range(4):
            c.add_glow_line(r[i], r[(i + 1) % 4], CYAN, w * 0.7, g * 0.6, 0.45 - 0.12 * k)
    # Far square
    for i in range(4):
        c.add_glow_line(far[i], far[(i + 1) % 4], CYAN, w * 0.8, g * 0.6, 0.55)
    # Rails: front grid division points converge to matching far points
    for t in (0.0, 1 / 3, 2 / 3, 1.0):
        fx = cx - s + 2 * s * t
        bx = cx - back + 2 * back * t
        c.add_glow_line((fx, cy - s), (bx, cy - back), CYAN, w * 0.7, g * 0.6, 0.5)
        c.add_glow_line((fx, cy + s), (bx, cy + back), CYAN, w * 0.7, g * 0.6, 0.5)
        fy = cy - s + 2 * s * t
        by = cy - back + 2 * back * t
        c.add_glow_line((cx - s, fy), (cx - back, by), CYAN, w * 0.7, g * 0.6, 0.5)
        c.add_glow_line((cx + s, fy), (cx + back, by), CYAN, w * 0.7, g * 0.6, 0.5)
    # Front 3x3 grid
    for i in range(4):
        c.add_glow_line(front[i], front[(i + 1) % 4], CYAN, w * 1.6, g, 1.0)
    for t in (1 / 3, 2 / 3):
        x = cx - s + 2 * s * t
        y = cy - s + 2 * s * t
        c.add_glow_line((x, cy - s), (x, cy + s), CYAN, w * 1.1, g * 0.8, 0.85)
        c.add_glow_line((cx - s, y), (cx + s, y), CYAN, w * 1.1, g * 0.8, 0.85)

    # Magenta prism core (triangular prism seen slightly from the side)
    p = s * 0.42
    apex = (cx, cy - p * 1.05)
    left = (cx - p * 0.95, cy + p * 0.7)
    right = (cx + p * 0.95, cy + p * 0.7)
    ridge = (cx + p * 0.18, cy + p * 0.7)
    # Soft magenta bloom behind the prism
    r = np.hypot(c.xs - cx, c.ys - cy)
    bloom = np.exp(-(r / (p * 1.3)) ** 2) * 0.55
    c.rgb += bloom[..., None] * MAGENTA[None, None, :]
    c.a = np.clip(c.a + bloom, 0, 1)
    dark = MAGENTA * 0.35
    c.fill_polygon([apex, left, ridge], MAGENTA * 1.0, dark)
    c.fill_polygon([apex, ridge, right], MAGENTA * 0.75, MAGENTA * 0.2)
    ew = w * 1.4
    for a_, b_ in ((apex, left), (apex, right), (left, right), (apex, ridge)):
        c.add_glow_line(a_, b_, MAGENTA + 0.25, ew, g * 0.7, 1.0)
    # Tiny gold glint at the apex (the cursor)
    d = np.hypot(c.xs - apex[0], c.ys - apex[1])
    glint = np.exp(-(d / (size * 0.012 * scale)) ** 2)
    c.rgb += glint[..., None] * GOLD[None, None, :]
    c.a = np.clip(c.a + glint, 0, 1)
    return c


def background(size: int) -> np.ndarray:
    xs, ys = _grid(size)
    cx = cy = size / 2
    r = np.hypot(xs - cx, ys - cy) / (size * 0.7)
    t = np.clip(1 - r, 0, 1)[..., None] ** 1.5
    img = VOID[None, None, :] * (1 - t) + PANEL[None, None, :] * t
    return img


def to_image(rgb: np.ndarray, alpha: np.ndarray | None = None) -> Image.Image:
    rgb = np.clip(rgb, 0, 1)
    arr = (rgb * 255 + 0.5).astype(np.uint8)
    if alpha is None:
        return Image.fromarray(arr, "RGB")
    a = (np.clip(alpha, 0, 1) * 255 + 0.5).astype(np.uint8)
    return Image.fromarray(np.dstack([arr, a]), "RGBA")


def composite(size: int, scale: float, rounded: bool) -> Image.Image:
    bg = background(size)
    fg = draw_foreground(size, scale)
    rgb = bg * (1 - fg.a[..., None]) + np.clip(fg.rgb, 0, 1.4)
    if not rounded:
        return to_image(rgb)
    xs, ys = _grid(size)
    rad = size * 0.22
    q_x = np.maximum(np.abs(xs - size / 2) - (size / 2 - rad), 0)
    q_y = np.maximum(np.abs(ys - size / 2) - (size / 2 - rad), 0)
    d = np.hypot(q_x, q_y) - rad
    alpha = np.clip(0.5 - d, 0, 1)
    return to_image(rgb, alpha)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    ss = 2  # supersample then downscale for smooth edges

    def render(size, fn):
        return fn(size * ss).resize((size, size), Image.LANCZOS)

    render(256, lambda n: composite(n, 1.25, True)).save(OUT / "icon.png")
    render(192, lambda n: composite(n, 1.25, True)).save(OUT / "icon_192.png")

    def fg(n):
        c = draw_foreground(n, 0.92)  # keep inside the adaptive-icon safe zone
        rgb = np.where(c.a[..., None] > 1e-4, np.clip(c.rgb, 0, 1) / np.maximum(c.a[..., None], 1e-4), 0)
        return to_image(np.clip(rgb, 0, 1), c.a)

    render(432, fg).save(OUT / "icon_fg_432.png")
    render(432, lambda n: to_image(background(n))).save(OUT / "icon_bg_432.png")
    print("Icons written to", OUT)


if __name__ == "__main__":
    main()
