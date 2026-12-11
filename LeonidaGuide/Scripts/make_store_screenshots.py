#!/usr/bin/env python3
"""Build App Store screenshots from real captures in Marketing/raw/.

Each slide is a neon headline over an original synthwave backdrop with a
real app capture in a device-shaped frame. Status bars are cropped out of
the raw captures (no third-party Live Activities or logos).

    python3 Scripts/make_store_screenshots.py

Writes Marketing/AppStore/iphone-67/*.png (1290x2796) and
Marketing/AppStore/ipad-129/*.png (2048x2732).
"""
from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "Marketing" / "raw"
OUT = ROOT / "Marketing" / "AppStore"
MAP = ROOT / "App" / "Assets.xcassets" / "LeonidaMap.imageset" / "LeonidaMap.jpg"
FONT_DIRS = [Path("/usr/share/fonts/opentype/inter"), Path("/Library/Fonts"), Path.home() / "Library/Fonts"]

PINK = (255, 46, 143)
CYAN = (0, 225, 255)
SUN = (255, 224, 92)
ORANGE = (255, 143, 61)
NIGHT = (13, 5, 33)

SLIDES = [
    # file, eyebrow, headline lines, subline, accent
    ("home", "THE UNOFFICIAL FIELD GUIDE", ["EVERYTHING", "LUCIA."], "286 tips, 120 hidden gems and a source for every claim", PINK),
    ("guidebook", "READ IT LIKE A PRO", ["THE STRATEGY", "GUIDE."], "25 numbered chapters, five parts and a full A–Z index", ORANGE),
    ("map", "33 SPOTS MARKED", ["FIND EVERY", "SECRET."], "Free guns, rides, radio posters and easter eggs across Leonida", CYAN),
    ("checklists", "10 CHECKLISTS · 60 ITEMS", ["MISS", "NOTHING."], "Missables, 100% completion and the best ending, step by step", (120, 255, 160)),
]


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    for d in FONT_DIRS:
        p = d / name
        if p.exists():
            return ImageFont.truetype(str(p), size)
    return ImageFont.truetype("DejaVuSans-Bold.ttf", size)


def fit(name: str, size: int, text: str, max_width: int) -> ImageFont.FreeTypeFont:
    """Largest font up to `size` that keeps `text` within `max_width`."""
    while size > 20:
        f = font(name, size)
        if f.getlength(text) <= max_width:
            return f
        size -= 4
    return font(name, size)


def wrap(text: str, fnt, max_width: int) -> list[str]:
    words, lines, line = text.split(), [], ""
    for word in words:
        trial = f"{line} {word}".strip()
        if fnt.getlength(trial) <= max_width or not line:
            line = trial
        else:
            lines.append(line)
            line = word
    return lines + [line]


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def backdrop(w: int, h: int, accent) -> Image.Image:
    img = Image.new("RGB", (w, h), NIGHT)
    d = ImageDraw.Draw(img)
    horizon = int(h * 0.80)
    sky = [NIGHT, (60, 12, 100), (190, 40, 130), ORANGE]
    for y in range(horizon):
        t = y / horizon * 3
        i = min(int(t), 2)
        d.line([(0, y), (w, y)], fill=lerp(sky[i], sky[i + 1], t - i))
    for y in range(horizon, h):
        d.line([(0, y), (w, y)], fill=lerp((40, 8, 70), NIGHT, (y - horizon) / (h - horizon)))
    # Stars.
    seed = 7
    for _ in range(140):
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
        x = seed % w
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
        y = seed % int(horizon * 0.55)
        r = 1 + (seed >> 8) % 3
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255))
    # Striped sun behind the device.
    R = int(w * 0.42)
    cx = w // 2
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([cx - R - 60, horizon - R - 60, cx + R + 60, horizon + R + 60], fill=accent + (150,))
    glow = glow.filter(ImageFilter.GaussianBlur(90))
    img.paste(glow, (0, 0), glow)
    sun = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sun)
    for y in range(horizon - R, horizon):
        t = (y - (horizon - R)) / R
        c = lerp(SUN, ORANGE, min(t * 1.6, 1)) if t < 0.62 else lerp(ORANGE, PINK, (t - 0.62) / 0.38)
        half = math.sqrt(max(R * R - (horizon - y) ** 2, 0))
        sd.line([(cx - half, y), (cx + half, y)], fill=c + (255,))
    y, band = horizon - R * 0.45, R * 0.035
    while y < horizon:
        sd.rectangle([0, y, w, y + band], fill=(0, 0, 0, 0))
        y += band * 2.6
        band *= 1.28
    img.paste(sun, (0, 0), sun)
    # Neon grid.
    grid = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grid)
    for k in range(1, 10):
        t = k / 9
        yy = horizon + (h - horizon) * t * t
        gd.line([(0, yy), (w, yy)], fill=CYAN + (200,), width=3)
    for k in range(-16, 17):
        gd.line([(cx, horizon), (cx + k * w * 0.12, h)], fill=CYAN + (200,), width=3)
    img.paste(grid.filter(ImageFilter.GaussianBlur(4)), (0, 0), grid.filter(ImageFilter.GaussianBlur(4)))
    img.paste(grid, (0, 0), grid)
    d = ImageDraw.Draw(img)
    d.line([(0, horizon), (w, horizon)], fill=(255, 255, 255), width=4)
    return img


def neon_text(canvas: Image.Image, xy, text, fnt, colors=(SUN, PINK), anchor="ma", glow=PINK):
    w, h = canvas.size
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(layer).text(xy, text, font=fnt, fill=(255, 255, 255, 255), anchor=anchor)
    bbox = layer.getbbox()
    if not bbox:
        return
    # Vertical gradient fill clipped to the glyphs.
    grad = Image.new("RGBA", (w, h))
    gd = ImageDraw.Draw(grad)
    top, bottom = bbox[1], bbox[3]
    for y in range(top, bottom + 1):
        gd.line([(bbox[0], y), (bbox[2], y)], fill=lerp(colors[0], colors[1], (y - top) / max(bottom - top, 1)) + (255,))
    fill = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fill.paste(grad, (0, 0), layer)
    halo = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    halo.paste(Image.new("RGBA", (w, h), glow + (255,)), (0, 0), layer)
    for r, a in ((40, 0.55), (14, 0.9)):
        g = halo.filter(ImageFilter.GaussianBlur(r))
        g.putalpha(g.getchannel("A").point(lambda v: int(v * a)))
        canvas.alpha_composite(g)
    canvas.alpha_composite(fill)


def device(shot: Image.Image, width: int) -> Image.Image:
    """Real capture in a rounded, bezelled frame with a soft shadow."""
    scale = width / shot.width
    shot = shot.resize((width, int(shot.height * scale)), Image.LANCZOS)
    bezel = int(width * 0.035)
    radius = int(width * 0.12)
    fw, fh = width + bezel * 2, shot.height + bezel * 2
    frame = Image.new("RGBA", (fw + 160, fh + 160), (0, 0, 0, 0))
    shadow = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([80, 100, 80 + fw, 100 + fh], radius + bezel, fill=(0, 0, 0, 170))
    frame.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(40)))
    body = Image.new("RGBA", (fw, fh), (0, 0, 0, 0))
    bd = ImageDraw.Draw(body)
    bd.rounded_rectangle([0, 0, fw - 1, fh - 1], radius + bezel, fill=(18, 12, 30, 255))
    bd.rounded_rectangle([3, 3, fw - 4, fh - 4], radius + bezel - 3, outline=(120, 100, 160, 255), width=3)
    mask = Image.new("L", shot.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, shot.width - 1, shot.height - 1], radius, fill=255)
    body.paste(shot, (bezel, bezel), mask)
    frame.alpha_composite(body, (80, 80))
    return frame


def map_capture(size) -> Image.Image:
    """The in-app map artwork, filling the screen as when zoomed in the Map tab."""
    w, h = size
    art = Image.open(MAP).convert("RGB")
    scale = max(w / art.width, h / art.height)
    art = art.resize((int(art.width * scale), int(art.height * scale)), Image.LANCZOS)
    left = min(art.width - w, max(0, int(art.width * 0.66) - w // 2))  # centre on the peninsula
    img = art.crop((left, 0, left + w, h))
    d = ImageDraw.Draw(img)
    d.text((70, 120), "STATE OF", font=font("Inter-ExtraBold.otf", 44), fill=CYAN)
    d.text((70, 168), "Leonida", font=font("InterDisplay-BlackItalic.otf", 110), fill=SUN)
    return img


def slide(size, raw_name, eyebrow, lines, sub, accent, device_width):
    w, h = size
    canvas = backdrop(w, h, accent).convert("RGBA")
    y = int(h * 0.045)
    ImageDraw.Draw(canvas).text((w // 2, y), eyebrow, font=font("Inter-ExtraBold.otf", int(w * 0.034)),
                                fill=CYAN, anchor="ma")
    y += int(w * 0.07)
    size = min(fit("InterDisplay-BlackItalic.otf", int(w * 0.125), line, int(w * 0.88)).size for line in lines)
    head = font("InterDisplay-BlackItalic.otf", size)
    for line in lines:
        neon_text(canvas, (w // 2, y), line, head)
        y += int(size * 1.04)
    subf = font("Inter-SemiBold.otf", int(w * 0.040))
    y += int(w * 0.012)
    for line in wrap(sub, subf, int(w * 0.84)):
        ImageDraw.Draw(canvas).text((w // 2, y), line, font=subf, fill=(255, 255, 255), anchor="ma")
        y += int(w * 0.052)
    shot = map_capture((1125, 2318)) if raw_name == "map" else Image.open(RAW / f"{raw_name}.png").convert("RGB")
    frame = device(shot, device_width)
    top = y + int(w * 0.05)
    canvas.alpha_composite(frame, ((w - frame.width) // 2, top))
    return canvas.convert("RGB")


def main():
    (OUT / "iphone-67").mkdir(parents=True, exist_ok=True)
    (OUT / "ipad-129").mkdir(parents=True, exist_ok=True)
    for i, (name, eyebrow, lines, sub, accent) in enumerate(SLIDES, 1):
        img = slide((1290, 2796), name, eyebrow, lines, sub, accent, device_width=1000)
        img.save(OUT / "iphone-67" / f"{i:02d}-{name}.png", optimize=True)
        print("wrote", OUT / "iphone-67" / f"{i:02d}-{name}.png")
    # iPad: one wide slide with two captures side by side.
    w, h = 2048, 2732
    canvas = backdrop(w, h, PINK).convert("RGBA")
    ImageDraw.Draw(canvas).text((w // 2, 150), "THE UNOFFICIAL LUCIA FIELD GUIDE", font=font("Inter-ExtraBold.otf", 64), fill=CYAN, anchor="ma")
    head = font("InterDisplay-BlackItalic.otf", 190)
    neon_text(canvas, (w // 2, 260), "EVERYTHING LUCIA.", head)
    ImageDraw.Draw(canvas).text((w // 2, 500), "Guidebook · Map · Checklists · Hidden gems", font=font("Inter-SemiBold.otf", 68), fill=(255, 255, 255), anchor="ma")
    left = device(Image.open(RAW / "home.png").convert("RGB"), 860)
    right = device(map_capture((1125, 2318)), 860)
    canvas.alpha_composite(left, (w // 2 - left.width + 40, 660))
    canvas.alpha_composite(right, (w // 2 - 40, 660))
    canvas.convert("RGB").save(OUT / "ipad-129" / "01-overview.png", optimize=True)
    print("wrote", OUT / "ipad-129" / "01-overview.png")


if __name__ == "__main__":
    main()
