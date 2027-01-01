#!/usr/bin/env python3
"""Generate README installer/uninstaller mockup screenshots (Option A Midnight Teal)."""
from PIL import Image, ImageDraw, ImageFont
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs")
os.makedirs(OUT, exist_ok=True)
BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
REG = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"

def font(size, bold=False):
    return ImageFont.truetype(BOLD if bold else REG, size)

def gradient(w, h, top, bottom):
    img = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(h - 1, 1)
        d.line([(0, y), (w, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return img

def center(d, cx, y, text, f, fill):
    d.text((cx - d.textlength(text, font=f) / 2, y), text, font=f, fill=fill)

def rounded_icon(path, size, radius_ratio=0.22):
    icon = Image.open(path).convert("RGBA").resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size, size], int(size * radius_ratio), fill=255)
    icon.putalpha(mask)
    return icon

def folder(d, x, y, w=190, h=140):
    d.rounded_rectangle([x, y + 22, x + w, y + h], 14, fill=(94, 168, 224))
    d.rounded_rectangle([x, y, x + w * 0.48, y + 40], 12, fill=(126, 190, 238))
    d.rounded_rectangle([x, y + 34, x + w, y + h], 14, fill=(74, 150, 214))

def uninstaller_icon(size=150):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, size, size], int(size * 0.22), fill=(8, 84, 92))
    # cup
    cx, cy = size // 2, int(size * 0.42)
    d.pieslice([cx - 38, cy - 34, cx + 34, cy + 38], 0, 180, fill=(245, 250, 250))
    d.rectangle([cx - 38, cy - 24, cx + 34, cy + 2], fill=(245, 250, 250))
    d.arc([cx + 20, cy - 18, cx + 56, cy + 20], -70, 70, fill=(245, 250, 250), width=9)
    d.line([(cx - 40, cy + 44), (cx + 40, cy + 44)], fill=(245, 250, 250), width=7)
    # amber trash badge
    bx, by, r = int(size * 0.74), int(size * 0.74), int(size * 0.2)
    d.ellipse([bx - r, by - r, bx + r, by + r], fill=(245, 166, 35))
    d.rectangle([bx - 11, by - 8, bx + 11, by + 14], fill=(60, 42, 8))
    d.rectangle([bx - 14, by - 14, bx + 14, by - 8], fill=(60, 42, 8))
    return img

# --- Installer DMG window mockup ---
W, H = 1320, 960
img = gradient(W, H, (4, 47, 56), (7, 96, 104))
d = ImageDraw.Draw(img, "RGBA")
# window chrome
d.rounded_rectangle([40, 40, W - 40, H - 40], 28, outline=(255, 255, 255, 70), width=2)
d.rounded_rectangle([40, 40, W - 40, 128], 28, fill=(10, 60, 68, 235))
d.rectangle([40, 100, W - 40, 128], fill=(10, 60, 68, 235))
for i, c in enumerate([(255, 95, 86), (255, 189, 46), (39, 201, 63)]):
    d.ellipse([76 + i * 44, 68, 104 + i * 44, 96], fill=c)
center(d, W // 2, 66, "StayAwake 2.8.0", font(34, True), (240, 250, 250))
center(d, W // 2, 168, "Drag StayAwake to Applications", font(52, True), (255, 255, 255))
center(d, W // 2, 238, "Serious · Idle · Break — keep your Mac awake, your way", font(30), (190, 230, 228))
# capsule pill motif
d.rounded_rectangle([W // 2 - 150, 300, W // 2 + 150, 356], 28, fill=(255, 255, 255, 28), outline=(255, 255, 255, 90), width=2)
center(d, W // 2, 312, "☕  3:59:42", font(32, True), (255, 255, 255))
# app icon + folder + arrow
icon = rounded_icon(os.path.join(ROOT, "AppIcon-1024.png"), 210)
img.paste(icon, (215, 420), icon)
center(d, 320, 648, "StayAwake.app", font(30, True), (255, 255, 255))
folder(d, 880, 455)
center(d, 975, 648, "Applications", font(30, True), (255, 255, 255))
d.line([(500, 525), (800, 525)], fill=(255, 196, 86), width=14)
d.polygon([(800, 492), (862, 525), (800, 558)], fill=(255, 196, 86))
# uninstaller
u = uninstaller_icon(120)
img.paste(u, (W // 2 - 60, 700), u)
center(d, W // 2, 832, "StayAwake Uninstaller", font(26), (220, 242, 240))
center(d, W // 2, 884, "First launch: right-click → Open (ad-hoc signed, not notarized)  ·  Developed by StarterDev", font(24), (170, 215, 212))
img.save(os.path.join(OUT, "installer-midnight-teal.png"))

# --- Uninstaller window mockup ---
W, H = 980, 680
img = gradient(W, H, (6, 58, 66), (9, 105, 112))
d = ImageDraw.Draw(img, "RGBA")
d.rounded_rectangle([30, 30, W - 30, H - 30], 26, outline=(255, 255, 255, 70), width=2)
d.rounded_rectangle([30, 30, W - 30, 112], 26, fill=(10, 60, 68, 235))
d.rectangle([30, 86, W - 30, 112], fill=(10, 60, 68, 235))
for i, c in enumerate([(255, 95, 86), (255, 189, 46), (39, 201, 63)]):
    d.ellipse([62 + i * 42, 56, 88 + i * 42, 82], fill=c)
center(d, W // 2, 52, "StayAwake Uninstaller", font(30, True), (240, 250, 250))
u = uninstaller_icon(140)
img.paste(u, (W // 2 - 70, 150), u)
center(d, W // 2, 318, "Remove StayAwake?", font(44, True), (255, 255, 255))
center(d, W // 2, 382, "Quits StayAwake and removes the app from Applications.", font(27), (205, 236, 234))
# checkbox
d.rounded_rectangle([W // 2 - 190, 448, W // 2 - 152, 486], 8, outline=(255, 255, 255), width=3)
d.text((W // 2 - 132, 450), "Keep my settings", font=font(28), fill=(255, 255, 255))
# buttons
d.rounded_rectangle([W // 2 - 300, 540, W // 2 - 30, 612], 16, fill=(255, 255, 255, 36), outline=(255, 255, 255, 110), width=2)
center(d, W // 2 - 165, 560, "Cancel", font(30, True), (255, 255, 255))
d.rounded_rectangle([W // 2 + 30, 540, W // 2 + 300, 612], 16, fill=(214, 69, 65))
center(d, W // 2 + 165, 560, "Uninstall", font(30, True), (255, 255, 255))
img.save(os.path.join(OUT, "uninstaller-midnight-teal.png"))
print("wrote", os.listdir(OUT))
