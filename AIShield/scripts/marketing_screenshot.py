#!/usr/bin/env python3
"""Make an App Store marketing screenshot: a headline over a branded background, with a real
app screenshot below it in a rounded device frame.

Usage: marketing_screenshot.py <app screenshot> <output.png> <width> <height> "<headline>" "<subline>"

App Store sizes: iPhone 6.9-inch 1320 x 2868, iPad 13-inch 2064 x 2752.
"""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

src, out, W, H, headline, subline = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5], sys.argv[6]
FONTS = '/usr/share/fonts/opentype/inter/'
TOP, BOTTOM = (20, 92, 52), (6, 38, 24)      # deep green, the app's "safe" colour
ACCENT = (134, 239, 172)

# Background: vertical gradient with a soft glow behind the device.
bg = Image.new('RGB', (W, H))
px = bg.load()
for y in range(H):
    t = y / (H - 1)
    c = tuple(int(TOP[i] * (1 - t) + BOTTOM[i] * t) for i in range(3))
    for x in range(W):
        px[x, y] = c
glow = Image.new('L', (W, H), 0)
ImageDraw.Draw(glow).ellipse((W * 0.1, H * 0.35, W * 0.9, H * 0.95), fill=120)
glow = glow.filter(ImageFilter.GaussianBlur(W // 8))
bg = Image.composite(Image.new('RGB', (W, H), (60, 170, 100)), bg, glow)
d = ImageDraw.Draw(bg)


def fit(text, font_file, max_w, size):
    while size > 20:
        f = ImageFont.truetype(FONTS + font_file, size)
        if d.textlength(text, font=f) <= max_w:
            return f
        size -= 4
    return f


def wrap(text, font, max_w):
    lines, line = [], ''
    for word in text.split():
        trial = (line + ' ' + word).strip()
        if d.textlength(trial, font=font) <= max_w or not line:
            line = trial
        else:
            lines.append(line)
            line = word
    return lines + [line]


margin = int(W * 0.08)
y = int(H * 0.055)
hfont = ImageFont.truetype(FONTS + 'InterDisplay-ExtraBold.otf', int(W * 0.095 if W < H * 0.6 else W * 0.07))
for line in wrap(headline, hfont, W - 2 * margin):
    w = d.textlength(line, font=hfont)
    d.text(((W - w) / 2, y), line, font=hfont, fill='white')
    y += int(hfont.size * 1.12)
y += int(H * 0.012)
sfont = ImageFont.truetype(FONTS + 'Inter-SemiBold.otf', int(hfont.size * 0.42))
for line in wrap(subline, sfont, W - 2 * margin):
    w = d.textlength(line, font=sfont)
    d.text(((W - w) / 2, y), line, font=sfont, fill=ACCENT)
    y += int(sfont.size * 1.3)
y += int(H * 0.03)

# Device: the screenshot with rounded corners, a dark bezel and a drop shadow, cropped at the bottom edge.
shot = Image.open(src).convert('RGB')
dev_w = int(W * (0.74 if W < H * 0.6 else 0.62))
shot = shot.resize((dev_w, int(shot.height * dev_w / shot.width)), Image.LANCZOS)
bezel = int(dev_w * 0.035)
radius = int(dev_w * 0.13)
fw, fh = dev_w + 2 * bezel, shot.height + 2 * bezel
frame = Image.new('RGBA', (fw, fh), (0, 0, 0, 0))
fd = ImageDraw.Draw(frame)
fd.rounded_rectangle((0, 0, fw - 1, fh - 1), radius=radius + bezel, fill=(18, 18, 20, 255))
fd.rounded_rectangle((2, 2, fw - 3, fh - 3), radius=radius + bezel - 2, outline=(90, 90, 96, 255), width=3)
mask = Image.new('L', shot.size, 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, shot.width - 1, shot.height - 1), radius=radius, fill=255)
frame.paste(shot, (bezel, bezel), mask)
x = (W - fw) // 2
shadow = Image.new('L', (W, H), 0)
ImageDraw.Draw(shadow).rounded_rectangle((x + 10, y + 30, x + fw + 10, y + fh + 30), radius=radius + bezel, fill=150)
shadow = shadow.filter(ImageFilter.GaussianBlur(40))
bg = Image.composite(Image.new('RGB', (W, H), (0, 0, 0)), bg, shadow)
bg.paste(frame, (x, y), frame)
bg.save(out)
print(out, bg.size)
