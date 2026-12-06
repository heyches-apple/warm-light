"""Generates the placeholder app icon (1024x1024 opaque PNG, stdlib only).
A warm glow on near-black. Re-run: python3 -I scripts/make_icon.py <output.png>"""
import math, struct, sys, zlib

N = 1024
def pixel(x, y):
    dx, dy = (x - N / 2) / (N / 2), (y - N / 2) / (N / 2)
    r = math.hypot(dx, dy)
    glow = max(0.0, 1 - r / 0.62) ** 1.6          # soft disc
    core = max(0.0, 1 - r / 0.30) ** 2.2
    base = (18, 5, 2)
    warm = (255, 133, 0)                         # amber landmark
    hot = (255, 193, 106)                        # candle landmark
    c = [base[i] + (warm[i] - base[i]) * glow for i in range(3)]
    c = [c[i] + (hot[i] - c[i]) * core for i in range(3)]
    return bytes(min(255, int(v)) for v in c)

rows = b"".join(b"\x00" + b"".join(pixel(x, y) for x in range(N)) for y in range(N))
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0)) \
    + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")
open(sys.argv[1], "wb").write(png)
