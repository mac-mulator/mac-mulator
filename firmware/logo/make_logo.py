#!/usr/bin/env python3
"""Makes the boot logos of the firmware from an icon of MacMulator: <name>.bmp and, with a padlock, <name>Secure.bmp

Usage: make_logo.py <icon.png> <output folder> <name>
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 256
BADGE_SIZE = 112
# The shapes are drawn larger and scaled down, as Pillow has no antialiasing
SCALE = 8


def padlock():
    side = BADGE_SIZE * SCALE
    badge = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    draw = ImageDraw.Draw(badge)

    def box(left, top, right, bottom):
        return [round(value * side) for value in (left, top, right, bottom)]

    draw.ellipse(box(0, 0, 1, 1), fill=(0, 0, 0, 255))
    draw.ellipse(box(0.05, 0.05, 0.95, 0.95), fill=(46, 125, 50, 255))
    white = (255, 255, 255, 255)
    width = round(0.075 * side)
    draw.arc(box(0.34, 0.2, 0.66, 0.52), 180, 360, fill=white, width=width)
    draw.rectangle(box(0.34, 0.355, 0.415, 0.5), fill=white)
    draw.rectangle(box(0.585, 0.355, 0.66, 0.5), fill=white)
    draw.rounded_rectangle(box(0.27, 0.46, 0.73, 0.77), radius=round(0.05 * side), fill=white)
    draw.ellipse(box(0.455, 0.55, 0.545, 0.64), fill=(46, 125, 50, 255))
    draw.rectangle(box(0.48, 0.6, 0.52, 0.7), fill=(46, 125, 50, 255))
    return badge.resize((BADGE_SIZE, BADGE_SIZE), Image.Resampling.LANCZOS)


def main():
    icon_path, folder, name = sys.argv[1], Path(sys.argv[2]), sys.argv[3]
    icon = Image.open(icon_path).convert("RGBA").resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    # The firmware draws on a black screen, and its bitmaps have no transparency
    logo = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 255))
    logo.alpha_composite(icon)
    logo.convert("RGB").save(folder / f"{name}.bmp")
    logo.alpha_composite(padlock(), (SIZE - BADGE_SIZE, SIZE - BADGE_SIZE))
    logo.convert("RGB").save(folder / f"{name}Secure.bmp")


main()
