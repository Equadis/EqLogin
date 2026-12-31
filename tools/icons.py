"""Draw the two account icons as 32x32 TGA files in src/.

    python tools/icons.py

Only the gold shape: the button under it brings the red face and the border.
"""
import os
import struct

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE, SS = 32, 4                                # drawn at 4x, averaged down
GOLD = (255, 209, 0)


def segment(x, y, ax, ay, bx, by, half):
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
    return (x - ax - t * dx) ** 2 + (y - ay - t * dy) ** 2 <= half * half


def cross(x, y):
    return segment(x, y, 9, 9, 23, 23, 1.7) or segment(x, y, 23, 9, 9, 23, 1.7)


def trash(x, y):
    lines = [(7.5, 10.5, 24.5, 10.5),                       # lid
             (13, 10.5, 13, 7.5), (13, 7.5, 19, 7.5), (19, 7.5, 19, 10.5),
             (9.5, 11, 11, 25), (11, 25, 21, 25), (21, 25, 22.5, 11),
             (14, 15, 14.3, 21), (18, 15, 17.7, 21)]        # ribs
    return any(segment(x, y, *line, 1.15) for line in lines)


def pixel(shape, x, y):
    return GOLD + (255,) if shape(x, y) else (0, 0, 0, 0)


def draw(shape):
    rows = []
    for py in range(SIZE):
        row = []
        for px in range(SIZE):
            got = [pixel(shape, px + (i + 0.5) / SS, py + (j + 0.5) / SS)
                   for i in range(SS) for j in range(SS)]
            alpha = sum(p[3] for p in got)
            colour = [sum(p[c] * p[3] for p in got) // alpha if alpha else 0 for c in range(3)]
            row.append((*colour, alpha // len(got)))
        rows.append(row)
    return rows


def tga(rows):
    # type 2, 32 bit, bottom row first: what the 1.12 client reads
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 8)
    return head + bytes(v for row in reversed(rows) for r, g, b, a in row for v in (b, g, r, a))


for name, shape in (("EqLoginClear", cross), ("EqLoginTrash", trash)):
    with open(os.path.join(ROOT, "src", name + ".tga"), "wb") as f:
        f.write(tga(draw(shape)))
