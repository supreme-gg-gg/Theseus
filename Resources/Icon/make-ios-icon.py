#!/usr/bin/env python3
"""Builds the iPhone app icon from Theseus-original.jpeg: a full-bleed square (iOS rounds the corners itself).

The Mac master (AppIcon-1024.png) has transparent padding around a rounded card, which iOS shows as a
white border, so the phone needs its own. This crops the original to its card and fills the card's
rounded corners with the colour just inside them. Needs Pillow.
"""
import math
from pathlib import Path
from PIL import Image

here = Path(__file__).parent
im = Image.open(here / "Theseus-original.jpeg").convert("RGB")
inset = 6
card = im.crop((204 + inset, 205 + inset, 1844 - inset, 1844 - inset))   # the card's edges in the 2048px original
side = min(card.size)
card = card.crop((0, 0, side, side))
px = card.load()
R = 360   # the card's corner radius, in source pixels
for cx, cy in [(R, R), (side - 1 - R, R), (R, side - 1 - R), (side - 1 - R, side - 1 - R)]:
    xs = range(0, R) if cx == R else range(side - R, side)
    ys = range(0, R) if cy == R else range(side - R, side)
    for y in ys:
        for x in xs:
            dx, dy = x - cx, y - cy
            d = math.hypot(dx, dy)
            if d > R - 40:
                k = (R - 60) / d
                px[x, y] = px[int(cx + dx * k), int(cy + dy * k)]
out = here.parent.parent / "iOS/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
card.resize((1024, 1024), Image.LANCZOS).save(out)
print(f"Wrote {out}")
