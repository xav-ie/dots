#!/usr/bin/env python3
"""Print {char: advance px} for a font face at a point size, rendered at 96 dpi like hyprlock.

usage: font-advances.py FONT_FILE FAMILY POINT_SIZE
FONT_FILE may be a collection; the face named FAMILY Regular is used.
"""

import json
import sys

from fontTools.ttLib import TTCollection, TTFont

path, family, size = sys.argv[1], sys.argv[2], float(sys.argv[3])
faces = TTCollection(path).fonts if path.endswith(".ttc") else [TTFont(path)]
face = next(
    f
    for f in faces
    if f["name"].getDebugName(1) == family and f["name"].getDebugName(2) == "Regular"
)
scale = size * 96 / 72 / face["head"].unitsPerEm
hmtx = face["hmtx"]
json.dump(
    {chr(cp): round(hmtx[glyph][0] * scale, 2) for cp, glyph in face.getBestCmap().items()},
    sys.stdout,
    ensure_ascii=False,
)
