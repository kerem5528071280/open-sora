#!/usr/bin/env python3
"""Generates the OpenSora app icon (assets/icon/opensora_icon.png, 1024x1024).

Requires Pillow:  python3 tool/make_icon.py
"""
from PIL import Image, ImageDraw, ImageFilter

S = 1024
C1 = (124, 107, 255)   # violet
C2 = (232, 107, 181)   # pink
C3 = (255, 163, 107)   # peach
MARGIN = 36
RADIUS = 232


def build_base() -> Image.Image:
    grad = Image.new("RGBA", (S, S))
    px = grad.load()
    for y in range(S):
        fy = y / (S - 1)
        for x in range(S):
            t = (x / (S - 1)) * 0.62 + fy * 0.38
            if t < 0.5:
                k = t / 0.5
                col = tuple(int(C1[i] * (1 - k) + C2[i] * k) for i in range(3))
            else:
                k = (t - 0.5) / 0.5
                col = tuple(int(C2[i] * (1 - k) + C3[i] * k) for i in range(3))
            px[x, y] = col + (255,)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([MARGIN, MARGIN, S - MARGIN, S - MARGIN], radius=RADIUS, fill=255)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(grad, (0, 0), mask)
    return out


def rounded_mask() -> Image.Image:
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([MARGIN, MARGIN, S - MARGIN, S - MARGIN], radius=RADIUS, fill=255)
    return mask


def main() -> None:
    mask = rounded_mask()
    img = build_base()

    # Soft diagonal gloss in the top-left corner.
    gloss = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(gloss)
    gd.ellipse([-420, -600, 720, 320], fill=(255, 255, 255, 52))
    gloss.putalpha(Image.composite(gloss.split()[3], Image.new("L", (S, S), 0), mask))
    img = Image.alpha_composite(img, gloss.filter(ImageFilter.GaussianBlur(70)))

    # Concentric "vinyl" rings.
    rings = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rings)
    cx = cy = S // 2
    for r, a, w in [(318, 74, 26), (392, 52, 24), (466, 32, 22)]:
        rd.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(255, 255, 255, a), width=w)
    rings.putalpha(Image.composite(rings.split()[3], Image.new("L", (S, S), 0), mask))
    img = Image.alpha_composite(img, rings)

    # Play triangle with a soft shadow.
    tri = [(cx - 92, cy - 168), (cx - 92, cy + 168), (cx + 172, cy)]
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.polygon([(x, y + 26) for x, y in tri], fill=(36, 14, 80, 130))
    shadow = shadow.filter(ImageFilter.GaussianBlur(26))
    img = Image.alpha_composite(img, shadow)

    play = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    pd = ImageDraw.Draw(play)
    pd.polygon(tri, fill=(255, 255, 255, 255))
    pd.line(tri + [tri[0]], fill=(255, 255, 255, 255), width=54, joint="curve")
    img = Image.alpha_composite(img, play)

    out_path = "assets/icon/opensora_icon.png"
    img.save(out_path)
    print("wrote", out_path)

    # Preview on the app's dark background.
    prev = Image.new("RGBA", (512, 512), (13, 12, 19, 255))
    prev.alpha_composite(img.resize((440, 440), Image.LANCZOS), (36, 36))
    prev.convert("RGB").save("/tmp/opensora_icon_preview.png")
    print("wrote /tmp/opensora_icon_preview.png")


if __name__ == "__main__":
    main()
