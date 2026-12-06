#!/usr/bin/env python3
# Zeichnet das App-Icon (Neon-Scooter mit Blitz) als 1024x1024 PNG, nur mit der Standardbibliothek.
import math, struct, sys, zlib

N = 1024
S = N / 80.0          # 80 Einheiten des Entwurfs fuellen das Icon
OX, OY = 15.0, 15.5   # Ausschnitt-Ursprung im Entwurf

def P(x, y):
    return ((x - OX) * S, (y - OY) * S)

SEGS = [(P(36, 71), P(41, 63)), (P(41, 63), P(67, 63)), (P(67, 63), P(74, 71)),
        (P(67, 63), P(62, 34)), (P(56, 33), P(68, 33))]
RINGS = [(P(36, 71), 7 * S), (P(74, 71), 7 * S)]
BOLT = [P(55, 38), P(46, 52), P(52, 52), P(49, 60), P(60, 45), P(54, 45)]

def seg_dist(px, py, a, b):
    ax, ay = a; bx, by = b
    dx, dy = bx - ax, by - ay
    t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
    t = 0.0 if t < 0 else 1.0 if t > 1 else t
    return math.hypot(px - ax - t * dx, py - ay - t * dy)

def in_poly(px, py, poly):
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]; xj, yj = poly[j]
        if (yi > py) != (yj > py) and px < (xj - xi) * (py - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside

def mix(c1, c2, a):
    return tuple(c1[k] + (c2[k] - c1[k]) * a for k in range(3))

HW = 2.1 * S      # halbe Linienbreite
CORE = 0.7 * S    # heller Kern
GLOW = 3.2 * S    # Leuchten
NEON = (0, 136, 255); CORE_C = (159, 214, 255); BOLT_C = (92, 184, 255)
C_IN = (12, 45, 82); C_OUT = (3, 6, 12)
xs = [p[0] for s in SEGS for p in s] + [c[0][0] for c in RINGS]
ys = [p[1] for s in SEGS for p in s] + [c[0][1] for c in RINGS]
pad = 7 * S + HW + 4 * GLOW
bx0, bx1 = int(min(xs) - pad), int(max(xs) + pad)
by0, by1 = int(min(ys) - pad), int(max(ys) + pad)

rows = []
cx, cy, R = N / 2, N * 0.54, N * 0.6
for y in range(N):
    row = bytearray([0])
    for x in range(N):
        g = min(math.hypot(x - cx, y - cy) / R, 1.0)
        col = mix(C_IN, C_OUT, g)
        if bx0 <= x <= bx1 and by0 <= y <= by1:
            px, py = x + 0.5, y + 0.5
            d = min(seg_dist(px, py, a, b) for a, b in SEGS)
            for (rx, ry), rr in RINGS:
                d = min(d, abs(math.hypot(px - rx, py - ry) - rr))
            if d > HW:
                col = mix(col, NEON, 0.55 * math.exp(-(d - HW) / GLOW))
            else:
                col = mix(col, NEON, min(1.0, HW - d + 0.5) if d > HW - 1 else 1.0)
                if d < CORE + 1:
                    col = mix(col, CORE_C, max(0.0, min(1.0, CORE + 0.5 - d)))
            if in_poly(px, py, BOLT):
                col = BOLT_C
        row += bytes(int(max(0, min(255, v))) for v in col)
    rows.append(bytes(row))

def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")
with open(sys.argv[1], "wb") as f:
    f.write(png)
print("icon written", sys.argv[1], len(png), "bytes")
