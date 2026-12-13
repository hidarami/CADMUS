"""Regenerates every app icon from one drawing (tool/cadmus_icon.py).

Run from the repo root:  python3 tool/generate_icons.py
Needs Pillow:            pip install pillow

The calligraphic C ends in a split pen nib. Adaptive foregrounds fit
inside Android's safe area.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(__file__))
from PIL import Image
from cadmus_icon import draw_c, PAPER, INK

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def p(*a): return os.path.join(ROOT, *a)
def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)

WHITE = (255, 255, 255, 255)

# Masters
save(draw_c(1024, bg=PAPER).convert('RGB'), p('assets/icon/app_icon.png'))
save(draw_c(1024, bg=None), p('assets/icon/app_icon_foreground.png'))
save(draw_c(1024, bg=None, color=WHITE), p('assets/icon/app_icon_monochrome.png'))

# Android legacy launcher icons (rounded square), adaptive foreground, monochrome
for d, legacy in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
    save(draw_c(legacy, bg=PAPER, rounded=0.22), p(f'android/app/src/main/res/mipmap-{d}/ic_launcher.png'))
for d, fg in (('mdpi', 108), ('hdpi', 162), ('xhdpi', 216), ('xxhdpi', 324), ('xxxhdpi', 432)):
    save(draw_c(fg, scale=.86, bg=None), p(f'android/app/src/main/res/drawable-{d}/ic_launcher_foreground.png'))
    save(draw_c(fg, scale=.86, bg=None, color=WHITE), p(f'android/app/src/main/res/drawable-{d}/ic_launcher_monochrome.png'))

# iOS: opaque squares (the system rounds them)
ios = p('ios/Runner/Assets.xcassets/AppIcon.appiconset')
for f in os.listdir(ios):
    m = re.match(r'Icon-App-([\d.]+)x[\d.]+@(\d)x\.png', f)
    if m:
        px = int(round(float(m.group(1)) * int(m.group(2))))
        save(draw_c(px, bg=PAPER).convert('RGB'), os.path.join(ios, f))

# macOS
mac = p('macos/Runner/Assets.xcassets/AppIcon.appiconset')
for f in os.listdir(mac):
    m = re.match(r'app_icon_(\d+)\.png', f)
    if m:
        save(draw_c(int(m.group(1)), bg=PAPER, rounded=0.22), os.path.join(mac, f))

# Web
fav = Image.open(p('web/favicon.png')).size[0]
save(draw_c(fav, bg=PAPER, rounded=0.2), p('web/favicon.png'))
for n in (192, 512):
    save(draw_c(n, bg=PAPER, rounded=0.2), p(f'web/icons/Icon-{n}.png'))
    save(draw_c(n, bg=PAPER, scale=0.8), p(f'web/icons/Icon-maskable-{n}.png'))

# Windows
ico = draw_c(256, bg=PAPER, rounded=0.2)
ico.save(p('windows/runner/resources/app_icon.ico'),
         sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print('icons written')
