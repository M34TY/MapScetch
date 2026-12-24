"""Draws the app icon and Play Store graphics. Run: python3 tool/make_icons.py (needs Pillow)."""
import os
from PIL import Image, ImageDraw, ImageFont
RES = 'android/app/src/main/res'
S = 4  # supersampling
TEAL, DARK, RED = (0, 121, 107), (0, 77, 64), (229, 57, 53)

def canvas(n, bg=(0, 0, 0, 0)):
    im = Image.new('RGBA', (n * S, n * S), bg)
    return im, ImageDraw.Draw(im)

def poly(d, pts, w, col):
    d.line(pts, fill=col, width=int(w), joint='curve')
    for x, y in (pts[0], pts[-1]):
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=col)

def background(d, n):
    """Map-like street grid."""
    u = n / 108
    d.rectangle([0, 0, n, n], fill=TEAL)
    for a, b, w in [((-5, 30), (113, 12), 5), ((-5, 84), (113, 66), 7), ((26, -5), (44, 113), 5), ((78, -5), (96, 113), 5)]:
        d.line([(a[0] * u, a[1] * u), (b[0] * u, b[1] * u)], fill=(38, 146, 132), width=int(w * u))

def foreground(d, n, mono=False):
    """Hand-drawn route + pen, inside the 66/108 safe zone."""
    u = n / 108
    P = lambda *q: [((54 + (x - 54) * .9) * u, (54 + (y - 54) * .9) * u) for x, y in q]
    white = (255, 255, 255, 255)
    route = P((29, 72), (38, 60), (49, 66), (57, 55))
    if not mono:
        poly(d, route, 9 * u, white)
    poly(d, route, 5 * u, white if mono else RED)
    # pen: tip at (57,55), pointing down-left
    d.polygon(P((57, 55), (60.5, 44.5), (67.5, 51.5)), fill=white)
    d.polygon(P((62, 43), (76, 29), (83, 36), (69, 50)), fill=white)
    if not mono:
        d.polygon(P((57, 55), (58.3, 51), (61, 53.7)), fill=DARK)
        d.polygon(P((72, 33), (76, 29), (83, 36), (79, 40)), fill=(255, 193, 7))

def save(im, path, n):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.resize((n, n), Image.LANCZOS).save(path, optimize=True)

for name, k in dict(mdpi=1, hdpi=1.5, xhdpi=2, xxhdpi=3, xxxhdpi=4).items():
    a = int(108 * k)
    for layer in ('background', 'foreground', 'monochrome'):
        im, d = canvas(a)
        background(d, a * S) if layer == 'background' else foreground(d, a * S, layer == 'monochrome')
        save(im, f'{RES}/mipmap-{name}/ic_launcher_{layer}.png', a)

def full(n):
    big = int(n * 108 / 72)  # crop to the visible 72 dp
    im, d = canvas(big)
    background(d, big * S); foreground(d, big * S)
    m = (big - n) // 2 * S
    return im.crop((m, m, m + n * S, m + n * S))

for name, n in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
    im = full(n)
    mask = Image.new('L', im.size, 0)
    ImageDraw.Draw(mask).ellipse([0, 0, im.width - 1, im.height - 1], fill=255)
    im.putalpha(mask)
    save(im, f'{RES}/mipmap-{name}/ic_launcher.png', n)

full(512).resize((512, 512), Image.LANCZOS).convert('RGB').save('store/icon_512.png', optimize=True)

im, d = canvas(1024)
background(d, 1024 * S)
im = im.crop((0, 0, 1024 * S, 500 * S)); d = ImageDraw.Draw(im)
ic, dd = canvas(440)
foreground(dd, 440 * S)
im.paste(ic, (0, 30 * S), ic)
F = os.environ.get('FONTS', '/opt/flutter/bin/cache/artifacts/material_fonts')
d.text((400 * S, 165 * S), 'MapScetch', font=ImageFont.truetype(f'{F}/Roboto-Bold.ttf', 100 * S), fill='white')
d.text((404 * S, 290 * S), 'Draw and measure on real maps', font=ImageFont.truetype(f'{F}/Roboto-Regular.ttf', 38 * S), fill='white')
im.resize((1024, 500), Image.LANCZOS).convert('RGB').save('store/feature_graphic_1024x500.png', optimize=True)
