# Copyright Citra Emulator Project / Azahar Emulator Project
# Licensed under GPLv2 or any later version
# Refer to the license.txt file included.
"""Draws the icon of the iOS app: usage: make_ios_icon.py OUTPUT_DIR"""
import os
import sys
from PIL import Image, ImageDraw

SIZE = 160
FACTOR = 16


def line(draw, points, width, color):
    points = [(x * FACTOR, y * FACTOR) for x, y in points]
    radius = width * FACTOR / 2
    draw.line(points, fill=color, width=round(radius * 2))
    for x, y in points:
        draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=color)


icon = Image.new("RGB", (SIZE * FACTOR, SIZE * FACTOR), "#3730A3")
draw = ImageDraw.Draw(icon)
line(draw, [(36, 60), (36, 124), (102, 124)], 14, "#7DD3FC")
line(draw, [(58, 36), (124, 36), (124, 100)], 14, "#FFFFFF")
line(draw, [(80, 63), (80, 97)], 13, "#FFFFFF")
line(draw, [(63, 80), (97, 80)], 13, "#FFFFFF")

for name, size in (("AppIcon40x40@2x", 80), ("AppIcon40x40@3x", 120), ("AppIcon60x60@2x", 120),
                   ("AppIcon60x60@3x", 180), ("AppIcon40x40@2x~ipad", 80),
                   ("AppIcon76x76@2x~ipad", 152), ("AppIcon83.5x83.5@2x~ipad", 167)):
    icon.resize((size, size), Image.LANCZOS).save(os.path.join(sys.argv[1], name + ".png"))
