#!/usr/bin/env python3
"""Render the Leonida map artwork (App/Assets.xcassets/LeonidaMap.imageset).

Original, procedurally drawn illustration in a neon-night style: no game
art is used. Geography is schematic and lives in a unit square (x right,
y down, aspect 0.8) shared with the pins in guide.json, so areas, labels
and pins line up with what is drawn here.

Needs numpy and Pillow. Deterministic: the same seed draws the same map.

    python3 Scripts/render_map.py [--preview out.png]
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "App" / "Assets.xcassets" / "LeonidaMap.imageset"
# The map is drawn at SCALE x the base size and cut into tiles for deep zoom;
# the base image is the same drawing scaled down, so both always match.
BASE_W, BASE_H = 2400, 3000
SCALE = 2.5
W, H = int(BASE_W * SCALE), int(BASE_H * SCALE)
TILE_COLS, TILE_ROWS = 8, 10
TILES = ROOT / "App" / "Resources" / "MapTiles"
RNG = np.random.default_rng(1986)


def px(v: float) -> int:
    """A size in base-map pixels, at the render scale."""
    return max(1, int(round(v * SCALE)))


def odd(v: float) -> int:
    n = px(v)
    return n if n % 2 else n + 1


def P(x: float, y: float) -> tuple[float, float]:
    return (x * W, y * H)


# --- Geography (unit coordinates) --------------------------------------------

# Mainland: the land runs off the top edge (the state continues north), with
# the panhandle's gulf coast on the left and the peninsula on the right.
MAINLAND = [
    (-0.02, -0.02), (0.30, -0.02), (0.60, -0.02), (0.79, -0.02),
    (0.80, 0.06), (0.815, 0.15), (0.83, 0.24), (0.848, 0.33), (0.862, 0.42),
    (0.874, 0.50), (0.882, 0.57), (0.880, 0.63), (0.872, 0.69), (0.856, 0.75),
    (0.832, 0.80), (0.800, 0.840), (0.762, 0.862), (0.728, 0.860), (0.700, 0.842),
    (0.672, 0.815), (0.640, 0.790), (0.612, 0.760), (0.585, 0.722), (0.560, 0.680),
    (0.535, 0.630), (0.512, 0.575), (0.493, 0.515), (0.478, 0.455), (0.468, 0.400),
    (0.462, 0.350), (0.445, 0.315), (0.410, 0.292), (0.360, 0.282), (0.300, 0.268),
    (0.245, 0.246), (0.190, 0.236), (0.130, 0.240), (0.070, 0.250), (-0.02, 0.262),
]
# Barrier islands off the east coast; the long one is Vice City's beach.
BARRIERS = [
    [(0.893, 0.470), (0.905, 0.466), (0.921, 0.560), (0.917, 0.690), (0.905, 0.702), (0.897, 0.600)],
    [(0.868, 0.300), (0.874, 0.300), (0.888, 0.420), (0.882, 0.440), (0.876, 0.420)],
]
LAKE = (0.700, 0.470, 0.050, 0.036)          # centre x, y, radius x, y
KEYS_ARC = ((0.738, 0.875), (0.560, 0.995), (0.300, 0.958))

SETTLEMENTS = [  # x, y, spread, lights, warmth (0 cool .. 1 warm)
    (0.835, 0.590, 0.045, 1500, 0.6),   # Vice City
    (0.905, 0.585, 0.010, 520, 0.2),    # Vice City Beach strip
    (0.220, 0.212, 0.035, 900, 0.9),    # Port Gellhorn
    (0.765, 0.775, 0.020, 420, 0.8),    # Hamlet
    (0.630, 0.352, 0.020, 260, 0.9),    # Ambrosia
    (0.835, 0.300, 0.018, 260, 0.5),
    (0.818, 0.150, 0.016, 200, 0.5),
    (0.520, 0.560, 0.016, 160, 0.7),
    (0.470, 0.420, 0.014, 140, 0.8),
    (0.400, 0.120, 0.016, 150, 0.8),
    (0.080, 0.180, 0.014, 120, 0.9),
]

ROADS = {  # (width px, glow colour, core colour, points)
    "route1": (7, (255, 60, 150), (255, 210, 235), [
        (0.795, -0.02), (0.80, 0.10), (0.815, 0.22), (0.835, 0.34), (0.850, 0.45), (0.858, 0.52),
        (0.860, 0.60), (0.850, 0.68), (0.810, 0.740), (0.770, 0.790), (0.745, 0.840), (0.738, 0.875)]),
    "interstate": (7, (255, 140, 40), (255, 230, 190), [
        (0.560, -0.02), (0.575, 0.10), (0.600, 0.22), (0.630, 0.35), (0.700, 0.420),
        (0.760, 0.470), (0.800, 0.530), (0.830, 0.585)]),
    "panhandle": (6, (255, 140, 40), (255, 230, 190), [
        (-0.02, 0.170), (0.10, 0.190), (0.220, 0.205), (0.330, 0.180), (0.450, 0.150),
        (0.575, 0.100), (0.700, 0.080), (0.800, 0.070)]),
    "alley": (6, (255, 60, 150), (255, 210, 235), [
        (0.505, 0.560), (0.580, 0.585), (0.660, 0.605), (0.740, 0.600), (0.800, 0.598), (0.835, 0.592)]),
    "westcoast": (4, (0, 220, 255), (200, 250, 255), [
        (0.330, 0.180), (0.420, 0.270), (0.470, 0.330), (0.485, 0.420), (0.500, 0.500),
        (0.520, 0.570), (0.560, 0.650), (0.620, 0.740), (0.700, 0.800), (0.765, 0.775)]),
    "ambrosia": (4, (0, 220, 255), (200, 250, 255), [
        (0.470, 0.420), (0.550, 0.390), (0.630, 0.352), (0.700, 0.300), (0.835, 0.300)]),
    "northlink": (4, (0, 220, 255), (200, 250, 255), [
        (0.400, 0.120), (0.480, 0.200), (0.600, 0.220), (0.700, 0.200), (0.818, 0.150)]),
}


# --- Helpers -------------------------------------------------------------------

def chaikin(points, iterations=3, closed=True):
    pts = [np.array(p, dtype=float) for p in points]
    for _ in range(iterations):
        out = []
        n = len(pts)
        rng = range(n) if closed else range(n - 1)
        if not closed:
            out.append(pts[0])
        for i in rng:
            a, b = pts[i], pts[(i + 1) % n]
            out += [0.75 * a + 0.25 * b, 0.25 * a + 0.75 * b]
        if not closed:
            out.append(pts[-1])
        pts = out
    return [tuple(p) for p in pts]


def fractal(shape, octaves=6, base=4, persistence=0.55):
    """Value noise in [0, 1] from upsampled random grids (bicubic)."""
    h, w = shape
    total = np.zeros(shape, dtype=np.float32)
    amp, norm = 1.0, 0.0
    for o in range(octaves):
        cells = base * 2 ** o
        grid = RNG.random((cells + 1, int(cells * w / h) + 1)).astype(np.float32)
        # Float resampling: 8-bit noise turns into stripes under hillshade.
        img = Image.fromarray(grid, mode="F").resize((w, h), Image.BICUBIC)
        total += amp * np.asarray(img, dtype=np.float32)
        norm += amp
        amp *= persistence
    return total / norm


def gauss(cx, cy, sx, sy):
    ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
    return np.exp(-(((xs / W - cx) / sx) ** 2 + ((ys / H - cy) / sy) ** 2))


def mask_from(polys, blur=0):
    img = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(img)
    for poly in polys:
        d.polygon([P(*p) for p in poly], fill=255)
    if blur:
        img = img.filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(img, dtype=np.float32) / 255


def quad(a, c, b, t):
    u = 1 - t
    return (u * u * a[0] + 2 * u * t * c[0] + t * t * b[0], u * u * a[1] + 2 * u * t * c[1] + t * t * b[1])


def blend(base, color, alpha):
    a = alpha[..., None]
    return base * (1 - a) + np.asarray(color, dtype=np.float32)[None, None, :] * a


def add_glow(rgb, layer: Image.Image, radii=(4, 14, 40), gains=(1.0, 0.8, 0.6)):
    arr = np.zeros_like(rgb)
    for r, k in zip(radii, gains):
        arr += np.asarray(layer.filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) * k
    arr += np.asarray(layer, dtype=np.float32)
    return np.clip(rgb + arr, 0, 255)


# --- Render --------------------------------------------------------------------

def render() -> Image.Image:
    keys_islands = []
    for i in range(19):
        t = i / 18
        x, y = quad(*KEYS_ARC, t)
        w = 0.024 - 0.011 * t + 0.006 * math.sin(i * 1.7)
        ang = math.atan2(*(np.subtract(quad(*KEYS_ARC, min(t + 0.02, 1)), quad(*KEYS_ARC, max(t - 0.02, 0)))[::-1]))
        pts = []
        for k in range(10):
            a = 2 * math.pi * k / 10
            ex, ey = w / 2 * math.cos(a), w * 0.30 * math.sin(a) * (1 + 0.25 * math.sin(3 * a + i))
            pts.append((x + ex * math.cos(ang) - ey * math.sin(ang), y + (ex * math.sin(ang) + ey * math.cos(ang)) / 0.8))
        keys_islands.append(chaikin(pts, 3))

    land_polys = [chaikin(MAINLAND, 3)] + [chaikin(b, 3) for b in BARRIERS] + keys_islands
    land = mask_from(land_polys)

    # Rough up the coastline with noise so it reads as a real shore.
    n = fractal((H, W), octaves=8, base=10, persistence=0.6)
    soft = mask_from(land_polys, blur=px(26))
    land = ((soft - 0.5) + (n - 0.5) * 0.55 > 0).astype(np.float32)
    # Offshore islets in the shallows.
    shallows = mask_from(land_polys, blur=px(70))
    islets = (shallows > 0.18) & (shallows < 0.42) & (n > 0.70)
    land = np.maximum(land, islets.astype(np.float32))
    # Thin islands would be eaten by the noise: keep their drawn shape.
    land = np.maximum(land, mask_from([chaikin(b, 3) for b in BARRIERS] + keys_islands))
    lx, ly, lrx, lry = LAKE
    lake = gauss(lx, ly, lrx, lry) + (n - 0.5) * 0.9
    lake = (lake > 0.5).astype(np.float32)
    land = land * (1 - lake)
    land_img = Image.fromarray((land * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2 * SCALE))
    land = np.asarray(land_img, dtype=np.float32) / 255

    # Ocean: depth from blurred land, bathymetry contours, faint chart grid.
    near = np.asarray(land_img.filter(ImageFilter.GaussianBlur(px(60))), dtype=np.float32) / 255
    mid = np.asarray(land_img.filter(ImageFilter.GaussianBlur(px(160))), dtype=np.float32) / 255
    depth = np.clip(near * 1.4 + mid * 0.8, 0, 1)
    ys = np.linspace(0, 1, H, dtype=np.float32)[:, None]
    rgb = np.zeros((H, W, 3), dtype=np.float32)
    rgb[:] = np.array([5, 8, 34], np.float32)
    rgb = blend(rgb, (24, 6, 60), np.broadcast_to(ys * 0.6, (H, W)))
    rgb = blend(rgb, (0, 70, 110), depth * 0.85)
    rgb = blend(rgb, (0, 150, 170), np.clip(near * 1.8 - 0.9, 0, 1) * 0.7)
    wobble = depth + (fractal((H, W), octaves=4, base=8) - 0.5) * 0.10
    for level, alpha in ((0.10, 0.18), (0.22, 0.24), (0.40, 0.30)):
        band = (np.abs(wobble - level) < 0.004 / SCALE ** 0.5) & (land < 0.5)
        rgb[band] = rgb[band] * (1 - alpha) + np.array([0, 200, 255], np.float32) * alpha
    grid = np.zeros((H, W), bool)
    for gx in range(0, W, px(150)):
        grid[:, gx:gx + px(2)] = True
    for gy in range(0, H, px(150)):
        grid[gy:gy + px(2), :] = True
    rgb[grid] = rgb[grid] * 0.75 + np.array([60, 40, 160], np.float32) * 0.25
    # Sea sparkle.
    sparkle = (RNG.random((H, W)) > 1 - 0.0007 / SCALE) & (land < 0.5)
    rgb[sparkle] = np.array([140, 220, 255], np.float32)

    # Land: height, hillshade and biomes.
    height = fractal((H, W), octaves=7, base=5) * 0.6
    ridges = 1 - np.abs(fractal((H, W), octaves=6, base=9) - 0.5) * 2
    height += gauss(0.58, 0.12, 0.13, 0.08) * (0.7 + ridges ** 3 * 0.9)   # Mount Kalaga
    height += gauss(0.30, 0.10, 0.20, 0.06) * 0.35
    gy_, gx_ = np.gradient(height)
    shade = np.clip(0.55 + (-gx_ * 0.7 - gy_ * 0.7) * 900 * SCALE, 0, 1)
    tex = fractal((H, W), octaves=5, base=40)

    terrain = np.zeros((H, W, 3), np.float32)
    terrain[:] = np.array([14, 78, 70], np.float32)                           # lowland teal
    terrain = blend(terrain, (40, 110, 60), np.clip(tex * 1.4 - 0.4, 0, 1) * 0.6)
    north = np.broadcast_to(np.clip(0.45 - ys, 0, 0.45) / 0.45, (H, W))
    terrain = blend(terrain, (36, 70, 96), north * 0.45)
    hi = np.clip(height - 0.55, 0, 1) * 1.6
    terrain = blend(terrain, (96, 56, 128), np.clip(hi, 0, 1))                # highlands
    terrain = blend(terrain, (255, 200, 235), np.clip(height - 1.12, 0, 1) * 1.4)  # peaks
    # Ambrosia farmland patchwork.
    farm = gauss(0.64, 0.36, 0.10, 0.07)
    jit = (fractal((H, W), octaves=3, base=6) - 0.5) * px(30)
    rows_, cols_ = np.mgrid[0:H, 0:W].astype(np.float32)
    cx_ = np.floor((cols_ + jit) / px(30))
    cy_ = np.floor((rows_ - jit) / px(22))
    del rows_, cols_
    cells = (cx_ * 3 + cy_ * 7 + (cx_ * cy_) % 3) % 5
    farm_cols = np.array([[70, 90, 40], [96, 84, 46], [52, 96, 60], [110, 70, 80], [60, 70, 100]], np.float32)
    terrain = blend(terrain, (0, 0, 0), farm * 0)  # keeps dtype
    farm = np.clip(farm * 1.3, 0, 1) * 0.6
    terrain = terrain * (1 - farm[..., None]) + farm_cols[cells.astype(int)] * farm[..., None]
    # Grassrivers wetland: dark marsh with glinting channels.
    marsh = np.clip(gauss(0.66, 0.68, 0.11, 0.09) * 1.4, 0, 1)
    chan = fractal((H, W), octaves=6, base=14)
    terrain = blend(terrain, (10, 70, 44), marsh * 0.85)
    water_ch = ((np.abs(chan - 0.5) < 0.022) | (fractal((H, W), octaves=5, base=30) > 0.72)) & (marsh > 0.30)
    terrain[water_ch] = np.array([20, 150, 170], np.float32)
    terrain *= (0.45 + 0.95 * shade)[..., None]
    # Fine grain (scrub, fields, tree cover) for the deep-zoom tiles.
    grain = fractal((H, W), octaves=3, base=220, persistence=0.6)
    terrain *= (0.90 + 0.20 * grain)[..., None]
    # Beaches: a bright rim along the shore.
    rim = np.clip(land - np.asarray(land_img.filter(ImageFilter.MinFilter(odd(9))), dtype=np.float32) / 255, 0, 1)
    terrain = blend(terrain, (230, 200, 150), rim * 0.9)
    rgb = rgb * (1 - land[..., None]) + terrain * land[..., None]

    # Rivers from the highlands.
    river = Image.new("L", (W, H), 0)
    rd = ImageDraw.Draw(river)
    for start, end in [((0.58, 0.14), (0.465, 0.36)), ((0.60, 0.16), (0.700, 0.46)),
                       ((0.700, 0.50), (0.700, 0.80)), ((0.45, 0.08), (0.36, 0.28)), ((0.20, 0.05), (0.16, 0.236))]:
        pts, (x, y) = [], start
        steps = 60
        for s in range(steps + 1):
            t = s / steps
            x = start[0] + (end[0] - start[0]) * t + 0.012 * math.sin(t * 17 + start[0] * 9)
            y = start[1] + (end[1] - start[1]) * t + 0.006 * math.cos(t * 13 + start[1] * 7)
            pts.append(P(x, y))
        rd.line(pts, fill=255, width=px(5), joint="curve")
    rv = np.asarray(river, dtype=np.float32) / 255 * land
    rgb = blend(rgb, (30, 170, 200), rv)

    # Lake shimmer.
    lake_m = np.clip(gauss(lx, ly, lrx, lry) * 1.0, 0, 1) * (1 - land)
    rgb = blend(rgb, (0, 110, 150), np.clip(lake_m * 1.2 - 0.3, 0, 1) * 0.6)

    # Coastline neon.
    edge_arr = np.clip(np.abs(np.asarray(land_img.filter(ImageFilter.FIND_EDGES), dtype=np.float32)) * 3 * min(SCALE, 2), 0, 255)
    b = px(6)
    edge_arr[:b, :] = 0; edge_arr[-b:, :] = 0; edge_arr[:, :b] = 0; edge_arr[:, -b:] = 0
    edge = Image.fromarray(edge_arr.astype(np.uint8))
    coast = Image.merge("RGB", [edge.point(lambda v: v), edge.point(lambda v: int(v * 0.25)), edge.point(lambda v: int(v * 0.6))])
    rgb = add_glow(rgb, coast, radii=(px(3), px(10), px(30)), gains=(0.9, 0.7, 0.5))

    # City lights and street grids.
    lights = Image.new("RGB", (W, H), (0, 0, 0))
    ld = ImageDraw.Draw(lights)
    landmask = land > 0.5
    for x, y, s, count, warm in SETTLEMENTS:
        count = int(count * SCALE)        # more, finer lights at higher resolution
        xs = RNG.normal(x, s * 0.55, count)
        ys2 = RNG.normal(y, s * 0.55 / 0.8, count)
        for ux, uy in zip(xs, ys2):
            ix, iy = int(ux * W), int(uy * H)
            if 0 <= ix < W and 0 <= iy < H and landmask[iy, ix]:
                r = RNG.choice([1, 1, 1, 1, 2, 2]) * SCALE * 0.8
                col = (255, int(150 + 80 * (1 - warm)), int(90 + 140 * (1 - warm))) if RNG.random() > 0.25 else (255, 70, 170)
                ld.ellipse([ix - r, iy - r, ix + r, iy + r], fill=col)
    # Vice City street grid (slightly rotated) and Downtown towers.
    vc = (0.835, 0.590)
    grid_img = Image.new("RGB", (W, H), (0, 0, 0))
    gd = ImageDraw.Draw(grid_img)
    ang = math.radians(-8)
    for k in range(-40, 41):
        for horiz in (True, False):
            pts = []
            for t in (-1, 1):
                u, v = (t * 0.16, k * 0.0045) if horiz else (k * 0.0035, t * 0.20)
                pts.append(P(vc[0] + u * math.cos(ang) - v * math.sin(ang) * 0.8, vc[1] + (u * math.sin(ang) + v * math.cos(ang)) / 0.8 * 0.8))
            gd.line(pts, fill=(0, 190, 230) if k % 5 else (255, 70, 190), width=px(2) if k % 5 else px(4))
    # Side streets between the avenues: only legible once zoomed in.
    for k in range(-80, 81, 2):
        for horiz in (True, False):
            pts = []
            for t in (-1, 1):
                u, v = (t * 0.16, (k + 1) * 0.00225) if horiz else ((k + 1) * 0.00175, t * 0.20)
                pts.append(P(vc[0] + u * math.cos(ang) - v * math.sin(ang) * 0.8, vc[1] + (u * math.sin(ang) + v * math.cos(ang)) / 0.8 * 0.8))
            gd.line(pts, fill=(70, 90, 170), width=px(1))
    city_mask = np.clip(gauss(vc[0], vc[1], 0.045, 0.080) * 1.5 - 0.15, 0, 1) * land
    rgb = blend(rgb, (34, 14, 58), np.clip(city_mask * 1.3, 0, 1) * 0.85)
    rgb = blend(rgb, (34, 14, 58), np.clip(gauss(0.906, 0.585, 0.010, 0.12) * land * 1.4, 0, 1) * 0.8)
    grid_arr = np.asarray(grid_img, dtype=np.float32) * city_mask[..., None]
    beach_grid = gauss(0.906, 0.585, 0.008, 0.12) * land
    rgb = np.clip(rgb + grid_arr * 0.9, 0, 255)
    for i in range(70):
        tx, ty = RNG.normal(0.852, 0.008), RNG.normal(0.590, 0.010)
        ix, iy = int(tx * W), int(ty * H)
        q = px(3)
        ld.rectangle([ix - q, iy - q, ix + q, iy + q], fill=(255, 240, 200) if i % 3 else (0, 240, 255))
    for i in range(160):
        ty = RNG.uniform(0.48, 0.70)
        ix, iy = int(RNG.normal(0.907, 0.002) * W), int(ty * H)
        q = px(2)
        ld.rectangle([ix - q, iy - q, ix + q, iy + q], fill=(255, 120, 200) if i % 2 else (120, 255, 255))
    # Airport runways (VC International) and an air station on the Keys.
    for (ax, ay, a_deg, length) in [(0.784, 0.580, -20, 0.030), (0.786, 0.574, 70, 0.022), (0.312, 0.9565, -8, 0.010)]:
        a = math.radians(a_deg)
        dx, dy = math.cos(a) * length / 2, math.sin(a) * length / 2 / 0.8
        ld.line([P(ax - dx, ay - dy), P(ax + dx, ay + dy)], fill=(255, 255, 255), width=px(5))
        for s in range(9):
            t = s / 8 - 0.5
            lx_, ly_ = P(ax + dx * 2 * t, ay + dy * 2 * t)
            q = px(3)
            ld.ellipse([lx_ - q, ly_ - q, lx_ + q, ly_ + q], fill=(255, 240, 160))
    # Speedway oval near Hamlet.
    sx, sy = P(0.782, 0.762)
    ld.ellipse([sx - px(34), sy - px(20), sx + px(34), sy + px(20)], outline=(255, 200, 80), width=px(5))
    rgb = add_glow(rgb, lights, radii=(px(3), px(9), px(26)), gains=(0.5, 0.35, 0.25))

    # Roads: glow pass then bright core.
    road_glow = Image.new("RGB", (W, H), (0, 0, 0))
    road_core = Image.new("RGB", (W, H), (0, 0, 0))
    gdraw, cdraw = ImageDraw.Draw(road_glow), ImageDraw.Draw(road_core)
    for width, glow, core, pts in ROADS.values():
        line = [P(*p) for p in chaikin(pts, 3, closed=False)]
        gdraw.line(line, fill=glow, width=px(width * 3), joint="curve")
        cdraw.line(line, fill=core, width=px(max(2, width // 2)), joint="curve")
    keys_line = [P(*quad(*KEYS_ARC, s / 80)) for s in range(81)]
    gdraw.line(keys_line, fill=(255, 60, 150), width=px(16), joint="curve")
    cdraw.line(keys_line, fill=(255, 210, 235), width=px(3), joint="curve")
    for y0 in (0.535, 0.585, 0.640):        # causeways to the beach
        gdraw.line([P(0.875, y0), P(0.902, y0 - 0.004)], fill=(0, 220, 255), width=px(10))
        cdraw.line([P(0.875, y0), P(0.902, y0 - 0.004)], fill=(220, 255, 255), width=px(3))
    glow_arr = np.asarray(road_glow.filter(ImageFilter.GaussianBlur(px(10))), dtype=np.float32)
    rgb = np.clip(rgb + glow_arr * 0.9, 0, 255)
    core = np.asarray(road_core, dtype=np.float32)
    core_a = core.max(axis=2, keepdims=True) / 255
    rgb = rgb * (1 - core_a) + core * core_a

    # Compass rose in the gulf.
    rose = Image.new("RGB", (W, H), (0, 0, 0))
    rdw = ImageDraw.Draw(rose)
    cx, cy, R = W * 0.13, H * 0.86, px(120)
    for k in range(8):
        a = k * math.pi / 4 - math.pi / 2
        r = R if k % 2 == 0 else R * 0.55
        tip = (cx + math.cos(a) * r, cy + math.sin(a) * r)
        l = (cx + math.cos(a - 0.35) * r * 0.25, cy + math.sin(a - 0.35) * r * 0.25)
        rr = (cx + math.cos(a + 0.35) * r * 0.25, cy + math.sin(a + 0.35) * r * 0.25)
        rdw.polygon([tip, l, (cx, cy), rr], fill=(255, 60, 150) if k == 0 else (0, 200, 255))
    rdw.ellipse([cx - R * 0.8, cy - R * 0.8, cx + R * 0.8, cy + R * 0.8], outline=(0, 200, 255), width=px(3))
    font = None
    for f in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf"):
        try:
            font = ImageFont.truetype(f, px(54))
            break
        except OSError:
            pass
    if font:
        rdw.text((cx, cy - R - px(40)), "N", font=font, fill=(255, 220, 240), anchor="mm")
    rgb = add_glow(rgb, rose, radii=(px(4), px(16)), gains=(0.8, 0.5))

    # Vignette.
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    v = 1 - 0.45 * np.clip(((xx / W - 0.5) ** 2 + (yy / H - 0.5) ** 2) * 2.2 - 0.15, 0, 1)
    rgb *= v[..., None]

    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB")


def write_tiles(img: Image.Image) -> int:
    """Cuts the full-resolution drawing into TILE_COLS x TILE_ROWS JPEGs
    named LeonidaMap-r{row}-c{col}.jpg, read by MapTiles.swift."""
    TILES.mkdir(parents=True, exist_ok=True)
    for old in TILES.glob("LeonidaMap-*.jpg"):
        old.unlink()
    tw, th = W // TILE_COLS, H // TILE_ROWS
    total = 0
    for r in range(TILE_ROWS):
        for c in range(TILE_COLS):
            path = TILES / f"LeonidaMap-r{r}-c{c}.jpg"
            img.crop((c * tw, r * th, (c + 1) * tw, (r + 1) * th)).save(path, quality=84, optimize=True)
            total += path.stat().st_size
    return total


def main() -> int:
    full = render()
    tiles_bytes = write_tiles(full)
    img = full.resize((BASE_W, BASE_H), Image.LANCZOS)
    OUT.mkdir(parents=True, exist_ok=True)
    img.save(OUT / "LeonidaMap.jpg", quality=88, optimize=True, progressive=True)
    (OUT / "Contents.json").write_text(json.dumps({
        "images": [{"idiom": "universal", "filename": "LeonidaMap.jpg"}],
        "info": {"author": "xcode", "version": 1},
    }, indent=2) + "\n")
    if "--preview" in sys.argv:
        img.resize((BASE_W // 3, BASE_H // 3), Image.LANCZOS).save(sys.argv[sys.argv.index("--preview") + 1])
    if "--crop" in sys.argv:   # a full-resolution detail, e.g. Vice City
        cx, cy = 0.835, 0.590
        full.crop((int(cx * W) - 600, int(cy * H) - 600, int(cx * W) + 600, int(cy * H) + 600)).save(sys.argv[sys.argv.index("--crop") + 1])
    print(f"wrote {OUT / 'LeonidaMap.jpg'} ({(OUT / 'LeonidaMap.jpg').stat().st_size // 1024} KB) "
          f"and {TILE_COLS * TILE_ROWS} tiles of {W // TILE_COLS}x{H // TILE_ROWS} ({tiles_bytes // 1024} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
