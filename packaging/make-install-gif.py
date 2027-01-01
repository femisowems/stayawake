#!/usr/bin/env python3
"""Animated README install GIF — Midnight Teal DMG drag-to-Applications."""
from PIL import Image, ImageDraw, ImageFont
import os, math

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
REG = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
W, H = 960, 600

def font(s, b=False):
    return ImageFont.truetype(BOLD if b else REG, s)

def gradient():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    top, bot = (4, 47, 56), (7, 96, 104)
    for y in range(H):
        t = y / (H - 1)
        d.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)))
    return img

def center(d, cx, y, text, f, fill):
    d.text((cx - d.textlength(text, font=f) / 2, y), text, font=f, fill=fill)

def rounded_icon(size):
    icon = Image.open(os.path.join(ROOT, "AppIcon-1024.png")).convert("RGBA").resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size, size], int(size * 0.22), fill=255)
    icon.putalpha(mask)
    return icon

def folder(d, x, y, w=170, h=125):
    d.rounded_rectangle([x, y + 20, x + w, y + h], 13, fill=(94, 168, 224))
    d.rounded_rectangle([x, y, x + w * 0.48, y + 36], 11, fill=(126, 190, 238))
    d.rounded_rectangle([x, y + 30, x + w, y + h], 13, fill=(74, 150, 214))

icon = rounded_icon(150)
frames, durations = [], []
# phases: hold, drag (ease), success hold, menu-bar finale
steps = []
steps += [(0.0, 700)] * 1
for i in range(1, 21):
    t = i / 20
    steps.append((t * t * (3 - 2 * t), 55))
steps += [(1.0, 900)]
for prog, dur in steps:
    img = gradient()
    d = ImageDraw.Draw(img, "RGBA")
    d.rounded_rectangle([24, 24, W - 24, H - 24], 24, outline=(255, 255, 255, 70), width=2)
    d.rounded_rectangle([24, 24, W - 24, 96], 24, fill=(10, 60, 68, 235))
    d.rectangle([24, 72, W - 24, 96], fill=(10, 60, 68, 235))
    for i, c in enumerate([(255, 95, 86), (255, 189, 46), (39, 201, 63)]):
        d.ellipse([52 + i * 40, 48, 78 + i * 40, 74], fill=c)
    center(d, W // 2, 46, "StayAwake 2.8.0", font(28, True), (240, 250, 250))
    if prog < 1.0:
        center(d, W // 2, 128, "Drag StayAwake to Applications", font(40, True), (255, 255, 255))
    else:
        center(d, W // 2, 128, "Installed ✓  Find the cup in your menu bar", font(36, True), (255, 255, 255))
    # arrow
    if prog < 1.0:
        d.line([(370, 330), (560, 330)], fill=(255, 196, 86), width=12)
        d.polygon([(560, 302), (616, 330), (560, 358)], fill=(255, 196, 86))
    folder(d, 640, 272)
    center(d, 725, 412, "Applications", font(26, True), (255, 255, 255))
    # moving app icon along slight arc
    x = 160 + (655 - 160) * prog
    y = 255 - math.sin(prog * math.pi) * 46 + (282 - 255) * prog
    if prog >= 1.0:
        small = rounded_icon(96)
        img.paste(small, (677, 288), small)
    else:
        img.paste(icon, (int(x), int(y)), icon)
        center(d, 235, 412, "StayAwake.app", font(26, True), (255, 255, 255))
    center(d, W // 2, 512, "First launch: right-click → Open  ·  Developed by StarterDev", font(23), (170, 215, 212))
    frames.append(img.convert("P", palette=Image.ADAPTIVE, colors=128))
    durations.append(dur)

out = os.path.join(ROOT, "docs", "install-midnight-teal.gif")
frames[0].save(out, save_all=True, append_images=frames[1:], duration=durations, loop=0, optimize=True)
print(out, os.path.getsize(out))
