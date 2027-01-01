#!/usr/bin/env python3
"""Generates the OpenSora app icon (assets/icon/opensora_icon.png, 1024x1024).

The artwork is rendered at 3x resolution and downsampled with Lanczos for crisp
edges: a dark indigo squircle with aurora glows, a violet-pink-peach "sora" orb
with a clean white play glyph, a thin orbital arc and a small star sparkle.

Requires Pillow and NumPy:  python3 tool/make_icon.py
"""
from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 1024
SS = 3
W = S * SS

# Brand palette
VIOLET = (124, 107, 255)
PINK = (232, 107, 181)
PEACH = (255, 163, 107)
TEAL = (62, 224, 196)
INK = (13, 12, 19)


def _hex(c: tuple[int, int, int, int] | tuple[int, int, int], a: float = 1.0) -> np.ndarray:
    return np.array([c[0], c[1], c[2], (c[3] if len(c) > 3 else 255) * a], dtype=np.float32)


def linear_gradient(
    w: int,
    h: int,
    stops: list[tuple[float, tuple[int, int, int]]],
    direction: tuple[float, float] = (1.0, 1.0),
) -> np.ndarray:
    """Returns an RGBA float32 array (0..255) with a multi-stop linear gradient."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    tx = direction[0] * (xx / max(1, w - 1)) + direction[1] * (yy / max(1, h - 1))
    denom = abs(direction[0]) * (w - 1) + abs(direction[1]) * (h - 1)
    if denom > 0:
        tx = (direction[0] * xx + direction[1] * yy) / denom
    tx = np.clip(tx, 0.0, 1.0)
    out = np.zeros((h, w, 4), dtype=np.float32)
    positions = [p for p, _ in stops]
    for channel in range(3):
        out[..., channel] = np.interp(tx, positions, [c[channel] for _, c in stops])
    out[..., 3] = 255.0
    return out


def radial_glow(
    w: int,
    h: int,
    cx: float,
    cy: float,
    radius: float,
    color: tuple[int, int, int],
    alpha: float,
    power: float = 2.0,
) -> np.ndarray:
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((xx - cx) / radius) ** 2 + ((yy - cy) / radius) ** 2)
    t = np.clip(1.0 - d, 0.0, 1.0) ** power
    out = np.zeros((h, w, 4), dtype=np.float32)
    out[..., 0] = color[0]
    out[..., 1] = color[1]
    out[..., 2] = color[2]
    out[..., 3] = 255.0 * alpha * t
    return out


def alpha_composite(dst: np.ndarray, src: np.ndarray) -> np.ndarray:
    """Straight-alpha composite (src over dst), both RGBA float32 0..255."""
    sa = src[..., 3:4] / 255.0
    da = dst[..., 3:4] / 255.0
    out_a = sa + da * (1.0 - sa)
    rgb = (src[..., :3] * sa + dst[..., :3] * da * (1.0 - sa)) / np.maximum(out_a, 1e-6)
    out = np.zeros_like(dst)
    out[..., :3] = rgb
    out[..., 3:4] = out_a * 255.0
    return out


def screen(dst: np.ndarray, src: np.ndarray, strength: float = 1.0) -> np.ndarray:
    """Additive screen blend for luminous glows."""
    d = dst[..., :3] / 255.0
    s = src[..., :3] / 255.0 * (src[..., 3:4] / 255.0) * strength
    out = np.zeros_like(dst)
    out[..., :3] = (1.0 - (1.0 - d) * (1.0 - np.clip(s, 0.0, 1.0))) * 255.0
    out[..., 3] = np.maximum(dst[..., 3], src[..., 3])
    return out


def rounded_rect_mask(size: int, box: tuple[int, int, int, int], radius: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    return mask


def draw_sparkle(draw: ImageDraw.ImageDraw, cx: float, cy: float, outer: float, inner: float, fill):
    points = []
    for i in range(8):
        angle = -math.pi / 2 + i * math.pi / 4
        r = outer if i % 2 == 0 else inner
        points.append((cx + math.cos(angle) * r, cy + math.sin(angle) * r))
    draw.polygon(points, fill=fill)
    draw.line(points + [points[0]], fill=fill, width=max(2, int(inner * 0.8)), joint="curve")


def rounded_triangle(layer: Image.Image, pts: list[tuple[float, float]], corner_radius: float, fill):
    """Draws a triangle with soft rounded corners on an RGBA layer."""
    draw = ImageDraw.Draw(layer)
    draw.polygon(pts, fill=fill)
    draw.line(pts + [pts[0]], fill=fill, width=int(corner_radius * 2), joint="curve")
    for x, y in pts:
        r = corner_radius
        draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)


def build_icon() -> Image.Image:
    # --- Background squircle -------------------------------------------------
    margin = 34 * SS
    radius = 228 * SS
    mask = rounded_rect_mask(W, (margin, margin, W - margin, W - margin), radius)

    bg = linear_gradient(W, W, [(0.0, (38, 27, 86)), (0.45, (21, 16, 46)), (1.0, (8, 7, 18))], (1.0, 1.0))
    bg[..., 3] = 255.0

    # Aurora glows in the background corners.
    bg = screen(bg, radial_glow(W, W, W * 0.12, W * 0.08, W * 0.62, VIOLET, 0.62, 1.8), 0.95)
    bg = screen(bg, radial_glow(W, W, W * 0.92, W * 0.95, W * 0.58, PINK, 0.48, 1.8), 0.9)
    bg = screen(bg, radial_glow(W, W, W * 0.86, W * 0.18, W * 0.34, TEAL, 0.18, 2.2), 0.75)

    bg_img = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8), "RGBA")
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    canvas.paste(bg_img, (0, 0), mask)

    cx = cy = W / 2
    orb_r = 255 * SS

    # --- Orb glow behind the disc -------------------------------------------
    glow_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    glow = radial_glow(W, W, cx, cy, orb_r * 1.62, PINK, 0.55, 2.1)
    glow_rgb = Image.fromarray(np.clip(glow, 0, 255).astype(np.uint8), "RGBA")
    glow_layer = Image.alpha_composite(glow_layer, glow_rgb)
    glow_layer.putalpha(Image.composite(glow_layer.split()[3], Image.new("L", (W, W), 0), mask))
    canvas = Image.alpha_composite(canvas, glow_layer.filter(ImageFilter.GaussianBlur(18 * SS)))

    # --- Orb disc ------------------------------------------------------------
    orb_mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(orb_mask).ellipse([cx - orb_r, cy - orb_r, cx + orb_r, cy + orb_r], fill=255)

    orb = linear_gradient(
        W,
        W,
        [
            (0.0, (146, 130, 255)),
            (0.42, (224, 105, 188)),
            (0.78, (255, 141, 132)),
            (1.0, (255, 181, 112)),
        ],
        (1.0, 0.9),
    )
    # Highlight and gentle depth on the orb.
    orb = screen(orb, radial_glow(W, W, cx - orb_r * 0.36, cy - orb_r * 0.42, orb_r * 1.05, (255, 255, 255), 0.42, 2.0), 0.75)
    shade = radial_glow(W, W, cx + orb_r * 0.38, cy + orb_r * 0.62, orb_r * 1.05, (32, 12, 68), 0.34, 1.6)
    orb_img = Image.fromarray(np.clip(alpha_composite(orb, shade), 0, 255).astype(np.uint8), "RGBA")
    orb_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    orb_layer.paste(orb_img, (0, 0), orb_mask)
    canvas = Image.alpha_composite(canvas, orb_layer)

    # Soft rim stroke on the orb.
    rim = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rim)
    rd.ellipse(
        [cx - orb_r, cy - orb_r, cx + orb_r, cy + orb_r],
        outline=(255, 255, 255, 78),
        width=int(4.5 * SS),
    )
    canvas = Image.alpha_composite(canvas, rim)

    # --- Orbital arcs --------------------------------------------------------
    orbit_r = 332 * SS

    def polar(angle_deg: float, r: float) -> tuple[float, float]:
        a = math.radians(angle_deg)
        return cx + math.cos(a) * r, cy + math.sin(a) * r

    orbit = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    od = ImageDraw.Draw(orbit)
    bbox = [cx - orbit_r, cy - orbit_r, cx + orbit_r, cy + orbit_r]
    # Faint full ring.
    od.ellipse(bbox, outline=(255, 255, 255, 34), width=int(4 * SS))

    def arc_with_caps(start: float, end: float, width: float, color):
        od.arc(bbox, start=start, end=end, fill=color, width=int(width * SS))
        r = width * SS / 2
        for a in (start, end):
            px, py = polar(a, orbit_r)
            od.ellipse([px - r, py - r, px + r, py + r], fill=color)

    arc_with_caps(282, 350, 8.5, (255, 255, 255, 228))
    arc_with_caps(102, 168, 7.0, (255, 255, 255, 92))
    canvas = Image.alpha_composite(canvas, orbit)

    # Bright satellite dot on the orbit (upper-right).
    dot_x, dot_y = polar(312, orbit_r)
    dot = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    dd = ImageDraw.Draw(dot)
    dr = 14 * SS
    dd.ellipse([dot_x - dr * 2.2, dot_y - dr * 2.2, dot_x + dr * 2.2, dot_y + dr * 2.2], fill=(255, 255, 255, 48))
    dd.ellipse([dot_x - dr, dot_y - dr, dot_x + dr, dot_y + dr], fill=(255, 255, 255, 255))
    canvas = Image.alpha_composite(canvas, dot.filter(ImageFilter.GaussianBlur(1.2 * SS)))

    # --- Play glyph ----------------------------------------------------------
    tri = [
        (cx - 74 * SS, cy - 164 * SS),
        (cx - 74 * SS, cy + 164 * SS),
        (cx + 168 * SS, cy + 2 * SS),
    ]

    # Soft drop shadow under the glyph.
    shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    shifted = [(x, y + 24 * SS) for x, y in tri]
    rounded_triangle(shadow, shifted, 30 * SS, (36, 12, 72, 150))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(18 * SS)))

    # White glyph with a hint of warm lavender at the bottom.
    glyph_mask = Image.new("L", (W, W), 0)
    rounded_triangle(glyph_mask, tri, 30 * SS, 255)
    glyph_grad = linear_gradient(
        W,
        W,
        [(0.0, (255, 255, 255)), (0.72, (255, 252, 255)), (1.0, (241, 233, 255))],
        (0.2, 1.0),
    )
    glyph = Image.fromarray(np.clip(glyph_grad, 0, 255).astype(np.uint8), "RGBA")
    glyph_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    glyph_layer.paste(glyph, (0, 0), glyph_mask)
    canvas = Image.alpha_composite(canvas, glyph_layer)

    # --- Sparkles ------------------------------------------------------------
    sparkles = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sparkles)
    draw_sparkle(sd, 778 * SS, 226 * SS, 43 * SS, 8.5 * SS, (255, 255, 255, 250))
    draw_sparkle(sd, 846 * SS, 308 * SS, 17 * SS, 3.8 * SS, (255, 255, 255, 190))
    sd.ellipse([704 * SS - 5 * SS, 166 * SS - 5 * SS, 704 * SS + 5 * SS, 166 * SS + 5 * SS], fill=(255, 255, 255, 150))
    canvas = Image.alpha_composite(canvas, sparkles)

    # --- Rim highlight around the squircle ----------------------------------
    border = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    bd = ImageDraw.Draw(border)
    bd.rounded_rectangle(
        (margin + 2 * SS, margin + 2 * SS, W - margin - 2 * SS, W - margin - 2 * SS),
        radius=radius - 2 * SS,
        outline=(255, 255, 255, 28),
        width=int(3 * SS),
    )
    canvas = Image.alpha_composite(canvas, border)

    # Restore transparent corners (some blends may have touched outside pixels).
    out = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    out.paste(canvas, (0, 0), mask)
    return out.resize((S, S), Image.LANCZOS)


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    out_path = root / "assets/icon/opensora_icon.png"
    img = build_icon()
    img.save(out_path, optimize=True)
    print("wrote", out_path)

    packaging_path = root / "packaging/opensora.png"
    img.resize((512, 512), Image.LANCZOS).save(packaging_path, optimize=True)
    print("wrote", packaging_path)

    # Preview on the app's dark background at multiple sizes.
    preview = Image.new("RGBA", (680, 360), (*INK, 255))
    preview.alpha_composite(img.resize((300, 300), Image.LANCZOS), (24, 30))
    x = 360
    for size in (160, 112, 72, 48, 32):
        scaled = img.resize((size, size), Image.LANCZOS)
        preview.alpha_composite(scaled, (x, 30))
        preview.alpha_composite(scaled, (x, 220))
        x += size + 14
    preview.convert("RGB").save("/tmp/opensora_icon_preview.png")
    print("wrote /tmp/opensora_icon_preview.png")


if __name__ == "__main__":
    main()
