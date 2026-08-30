# 生成"灵动图片"启动图标：暖橙渐变圆角方 + 白色相框(山/太阳) + 星光
# 同时输出：
#   - 各密度 ic_launcher.png（传统方形图标）
#   - Android 8+ 自适应图标：mipmap-anydpi-v26/ic_launcher.xml
#     + 各密度 ic_launcher_fg.png（前景 art，安全区居中）+ values/colors.xml 背景色
import math
import os
from PIL import Image, ImageDraw

S = 1024
R = int(S * 0.225)  # 圆角半径

C_TOP = (199, 72, 36)    # 深橙
C_BOT = (243, 150, 112)  # 珊瑚粉
WHITE = (255, 255, 255, 255)

RES = r"D:\material-zcode\StyleTransfer\app\android\app\src\main\res"


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def draw_gradient_base(size):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    grad = Image.new("RGBA", (size, size))
    gd = ImageDraw.Draw(grad)
    for y in range(size):
        gd.line([(0, y), (size, y)], fill=lerp(C_TOP, C_BOT, y / (size - 1)) + (255,))
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1],
                                           radius=int(size * 0.225), fill=255)
    img.paste(grad, (0, 0), mask)
    return img


def draw_art(size):
    """画前景 art（相框+山+太阳+星光），返回 RGBA，内容居中占约 66%。"""
    art = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(art)
    fx0, fy0, fx1, fy1 = int(size*0.20), int(size*0.26), int(size*0.80), int(size*0.74)
    fw = max(2, int(size * 0.030))
    d.rounded_rectangle([fx0, fy0, fx1, fy1], radius=int(size*0.055),
                        outline=WHITE, width=fw)
    pad = fw + int(size*0.028)
    ix0, iy0, ix1, iy1 = fx0 + pad, fy0 + pad, fx1 - pad, fy1 - pad
    base = iy1
    d.polygon([(ix0, base), (ix0 + (ix1-ix0)*0.46, base), (ix0 + (ix1-ix0)*0.24, iy0 + (iy1-iy0)*0.18)],
              fill=(255, 255, 255, 235))
    d.polygon([(ix0 + (ix1-ix0)*0.22, base), (ix1, base), (ix0 + (ix1-ix0)*0.70, iy0 + (iy1-iy0)*0.34)],
              fill=(255, 255, 255, 200))
    sun_r = int(size * 0.040)
    scx, scy = ix0 + (ix1-ix0)*0.72, iy0 + (iy1-iy0)*0.22
    d.ellipse([scx - sun_r, scy - sun_r, scx + sun_r, scy + sun_r], fill=WHITE)

    def sparkle(cx, cy, r, alpha=255):
        pts = [(cx, cy - r), (cx + r*0.22, cy - r*0.22), (cx + r, cy), (cx + r*0.22, cy + r*0.22),
               (cx, cy + r), (cx - r*0.22, cy + r*0.22), (cx - r, cy), (cx - r*0.22, cy - r*0.22)]
        d.polygon(pts, fill=(255, 255, 255, alpha))

    sparkle(int(size*0.76), int(size*0.20), int(size*0.085))
    sparkle(int(size*0.24), int(size*0.82), int(size*0.045), alpha=230)
    return art


# 1) 传统图标：渐变底 + art
icon = draw_gradient_base(S)
art = draw_art(S)
icon.alpha_composite(art)
icon.resize((512, 512), Image.LANCZOS).save(r"D:\material-zcode\StyleTransfer\assets\icon_master.png")

legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
for dpi, px in legacy.items():
    icon.resize((px, px), Image.LANCZOS).save(
        os.path.join(RES, f"mipmap-{dpi}", "ic_launcher.png"))

# 2) 自适应图标：背景纯色，前景 art 按 108dp 画布输出（安全区 ~66dp 居中）
fg_canvas = 1024
scaled = art.resize((int(fg_canvas * 0.66), int(fg_canvas * 0.66)), Image.LANCZOS)
fg = Image.new("RGBA", (fg_canvas, fg_canvas), (0, 0, 0, 0))
fg.alpha_composite(scaled, ((fg_canvas - scaled.width) // 2, (fg_canvas - scaled.height) // 2))

fg_sizes = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
for dpi, px in fg_sizes.items():
    fg.resize((px, px), Image.LANCZOS).save(
        os.path.join(RES, f"mipmap-{dpi}", "ic_launcher_fg.png"))

# 3) anydpi-v26 xml + 背景色
v26 = os.path.join(RES, "mipmap-anydpi-v26")
os.makedirs(v26, exist_ok=True)
with open(os.path.join(v26, "ic_launcher.xml"), "w", encoding="utf-8") as f:
    f.write('<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/launcher_bg"/>\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_fg"/>\n'
            '</adaptive-icon>\n')

values = os.path.join(RES, "values")
os.makedirs(values, exist_ok=True)
with open(os.path.join(values, "ic_launcher_background.xml"), "w", encoding="utf-8") as f:
    f.write('<?xml version="1.0" encoding="utf-8"?>\n'
            '<resources>\n'
            '    <color name="launcher_bg">#C74824</color>\n'
            '</resources>\n')

print("icons (legacy + adaptive) written")
