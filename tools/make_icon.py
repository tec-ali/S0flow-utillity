#!/usr/bin/env python3
"""Generates the Scooter Control app icon (1024x1024 PNG, no alpha). Pure standard library."""
import math, struct, sys, zlib

S = 1024
BG = (3, 6, 12)
PRIMARY = (0, 136, 255)
LIGHT = (150, 215, 255)

def seg(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
    t = 0.0 if t < 0 else 1.0 if t > 1 else t
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))

MAIN = [
    ("ring", 285, 705, 118, 15),
    ("ring", 785, 705, 118, 15),
    ("line", 285, 705, 785, 705, 15),
    ("line", 785, 705, 735, 250, 16),
    ("line", 665, 232, 815, 232, 17),
]
SPEED = [
    ("line", 120, 400, 330, 400, 9),
    ("line", 90, 470, 300, 470, 9),
    ("line", 150, 540, 300, 540, 9),
]

def dist(shapes, x, y):
    best = 1e9
    for s in shapes:
        if s[0] == "ring":
            d = abs(math.hypot(x - s[1], y - s[2]) - s[3]) - s[4]
        else:
            d = seg(x, y, s[1], s[2], s[3], s[4]) - s[5]
        if d < best:
            best = d
    return best

def clamp(v):
    return 0 if v < 0 else 255 if v > 255 else int(v)

rows = []
for y in range(S):
    row = bytearray([0])
    for x in range(S):
        gd = math.hypot((x - S / 2) / (S * 0.75), y / (S * 0.8))
        g = max(0.0, 1.0 - gd) ** 2 * 0.42
        r = BG[0] + PRIMARY[0] * g
        gg = BG[1] + PRIMARY[1] * g
        b = BG[2] + PRIMARY[2] * g
        if y % 4 == 0:
            r += 4; gg += 4; b += 4
        for shapes, strength in ((MAIN, 1.0), (SPEED, 0.55)):
            d = dist(shapes, x, y)
            if d < 420:
                glow = 0.75 * math.exp(-max(d, 0) / 20.0) + 0.35 * math.exp(-max(d, 0) / 70.0)
                core = 1.0 if d < -1 else (0.5 - d / 2.0 if d < 1 else 0.0)
                core = max(0.0, min(1.0, core))
                inner = 1.0 if d < -6 else 0.0
                k = glow * strength
                r += PRIMARY[0] * k; gg += PRIMARY[1] * k; b += PRIMARY[2] * k
                cr = PRIMARY[0] + (LIGHT[0] - PRIMARY[0]) * inner
                cg = PRIMARY[1] + (LIGHT[1] - PRIMARY[1]) * inner
                cb = PRIMARY[2] + (LIGHT[2] - PRIMARY[2]) * inner
                r += (cr - r) * core * strength
                gg += (cg - gg) * core * strength
                b += (cb - b) * core * strength
        row += bytes((clamp(r), clamp(gg), clamp(b)))
    rows.append(bytes(row))

raw = b"".join(rows)

def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(raw, 9))
png += chunk(b"IEND", b"")

out = sys.argv[1] if len(sys.argv) > 1 else "icon.png"
with open(out, "wb") as f:
    f.write(png)
print("wrote", out, len(png), "bytes")
