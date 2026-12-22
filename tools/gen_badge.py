"""The round box with the pet's level beside its XP bar (PetXP.lua): python tools/gen_badge.py
badge<width><rim>.tga: the bar's border (gen_caps.py's thin strip) closed to a circle; badge-line-<1-3>.tga: the
modern skin's plain ring; badge-fill.tga: the disc inside. 128 x 128, the line's circle has a radius of 30 texels
round the middle (BADGE_TEX in PetXP.lua). Writes a preview to tools/.cache/badge.png."""
import numpy as np
from PIL import Image, ImageDraw
import gen_caps as G   # (writes its own textures again, unchanged)

N, R = 128, 30
angles = np.linspace(0, 2 * np.pi, 3000)
circle = np.array([[N / 2 - R * np.sin(a), N / 2 - R * np.cos(a)] for a in angles])
turn = int(2 * np.pi * R)
shown = []
for suffix, k in G.WIDTHS:
    rows = round(22 * k)
    strip = np.asarray(Image.fromarray(G.STRIP.clip(0, 255).astype(np.uint8)).resize((G.SW, rows), Image.LANCZOS)).astype(float)
    # there and back along the strip, so the circle closes without a seam
    half = turn // 2 + 1
    strip = np.concatenate([strip[:, :half], strip[:, :half][:, ::-1], strip[:, :G.SW - 2 * half]], axis=1)
    img = G.render(N, N, [(circle, strip, G.CT * k)])
    for rim, im in (("", img), ("-silver", G.silver(img))):
        im.save(G.MEDIA / f"badge{suffix}{rim}.tga")
        shown.append(im)


def disc(outer, inner=0):
    s = 8
    m = Image.new("L", (N * s, N * s), 0)
    d = ImageDraw.Draw(m)
    c = N * s / 2
    d.ellipse([c - outer * s, c - outer * s, c + outer * s, c + outer * s], fill=255)
    if inner:
        d.ellipse([c - inner * s, c - inner * s, c + inner * s, c + inner * s], fill=0)
    a = m.resize((N, N), Image.LANCZOS)
    w = Image.new("L", (N, N), 255)
    return Image.merge("RGBA", (w, w, w, a))


disc(R).save(G.MEDIA / "badge-fill.tga")
for th in (1, 2, 3):
    im = disc(R + th * 3.75, R)
    im.save(G.MEDIA / f"badge-line-{th}.tga")
    shown.append(im)
sheet = Image.new("RGBA", (N * len(shown), N), (90, 90, 90, 255))
for i, im in enumerate(shown):
    d = disc(R); black = Image.new("RGBA", (N, N), (12, 11, 10, 255)); black.putalpha(d.getchannel("A"))
    sheet.alpha_composite(black, (i * N, 0)); sheet.alpha_composite(im, (i * N, 0))
sheet.save(G.CACHE.parent / "badge.png")
