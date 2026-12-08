#!/usr/bin/env python3
"""生成 OmniFont 启动图标：渐变圆角方块 + Aa"""
from PIL import Image, ImageDraw, ImageFont
import os

BASE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'app', 'res')
SIZES = {'mipmap-mdpi': 48, 'mipmap-hdpi': 72, 'mipmap-xhdpi': 96,
         'mipmap-xxhdpi': 144, 'mipmap-xxxhdpi': 192}
C1 = (91, 140, 255)
C2 = (124, 91, 255)


def find_font(size):
    for p in ('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
              '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
              '/system/fonts/Roboto-Bold.ttf'):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def make(size):
    S = size * 4
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # 对角渐变
    for y in range(S):
        t = y / max(1, S - 1)
        d.line([(0, y), (S, y)], fill=(
            int(C1[0] + (C2[0] - C1[0]) * t),
            int(C1[1] + (C2[1] - C1[1]) * t),
            int(C1[2] + (C2[2] - C1[2]) * t), 255))
    # 圆角遮罩
    mask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.24), fill=255)
    img.putalpha(mask)
    # 文字
    d = ImageDraw.Draw(img)
    f = find_font(int(S * 0.42))
    txt = 'Aa'
    bb = d.textbbox((0, 0), txt, font=f)
    d.text(((S - (bb[2] - bb[0])) / 2 - bb[0], (S - (bb[3] - bb[1])) / 2 - bb[1]),
           txt, font=f, fill=(255, 255, 255, 255))
    return img.resize((size, size), Image.LANCZOS)


for folder, sz in SIZES.items():
    out = os.path.join(BASE, folder)
    os.makedirs(out, exist_ok=True)
    make(sz).save(os.path.join(out, 'ic_launcher.png'))
    print(f'  {folder}/ic_launcher.png  {sz}x{sz}')
print('图标生成完成')
