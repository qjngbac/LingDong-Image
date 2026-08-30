# 生成"灵动图片"启动图标：暖橙渐变圆角方 + 白色相框(山/太阳) + 星光
# 1024 超采样绘制 → 512 master → 各 mipmap 尺寸
import math
from PIL import Image, ImageDraw

S = 1024
R = int(S * 0.225)  # 圆角半径

C_TOP = (199, 72, 36)    # 深橙
C_BOT = (243, 150, 112)  # 珊瑚粉
WHITE = (255, 255, 255, 255)

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

# 1) 对角渐变底
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
grad = Image.new("RGBA", (S, S))
gd = ImageDraw.Draw(grad)
for y in range(S):
    c = lerp(C_TOP, C_BOT, y / (S - 1))
    gd.line([(0, y), (S, y)], fill=c + (255,))

mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=R, fill=255)
img.paste(grad, (0, 0), mask)

d = ImageDraw.Draw(img)

# 2) 白色相框（居中偏下）
fx0, fy0, fx1, fy1 = int(S*0.20), int(S*0.26), int(S*0.80), int(S*0.74)
fw = int(S * 0.030)
d.rounded_rectangle([fx0, fy0, fx1, fy1], radius=int(S*0.055),
                    outline=WHITE, width=fw)

# 3) 框内：山 + 太阳（裁剪在框内）
inner = Image.new("RGBA", (S, S), (0, 0, 0, 0))
di = ImageDraw.Draw(inner)
pad = fw + int(S*0.028)
ix0, iy0, ix1, iy1 = fx0 + pad, fy0 + pad, fx1 - pad, fy1 - pad
base = iy1
# 远山
di.polygon([(ix0, base), (ix0 + (ix1-ix0)*0.46, base), (ix0 + (ix1-ix0)*0.24, iy0 + (iy1-iy0)*0.18)],
           fill=(255, 255, 255, 235))
# 近山
di.polygon([(ix0 + (ix1-ix0)*0.22, base), (ix1, base), (ix0 + (ix1-ix0)*0.70, iy0 + (iy1-iy0)*0.34)],
           fill=(255, 255, 255, 200))
# 太阳
sun_r = int(S * 0.040)
scx, scy = ix0 + (ix1-ix0)*0.72, iy0 + (iy1-iy0)*0.22
di.ellipse([scx - sun_r, scy - sun_r, scx + sun_r, scy + sun_r], fill=(255, 255, 255, 255))

frame_clip = Image.new("L", (S, S), 0)
ImageDraw.Draw(frame_clip).rounded_rectangle(
    [fx0 + fw//2, fy0 + fw//2, fx1 - fw//2, fy1 - fw//2], radius=int(S*0.045), fill=255)
img.paste(inner, (0, 0), Image.composite(inner.split()[3], Image.new("L", (S, S), 0), frame_clip))

d = ImageDraw.Draw(img)

# 4) 星光（四角星）
def sparkle(draw, cx, cy, r, ratio=0.22, alpha=255):
    pts = []
    for i in range(8):
        ang = math.pi / 2 * (i / 2) - math.pi / 2
        rr = r if i % 2 == 0 else r * ratio
        # 8 点交替：尖角与腰
        pts.append((cx + rr * math.cos(math.pi * i / 4 * 2 / 2 + (0 if i % 2 == 0 else 0)) , 0))
    # 上面的极坐标写复杂了，直接用手工点集
    pts = [(cx, cy - r), (cx + r*ratio, cy - r*ratio), (cx + r, cy), (cx + r*ratio, cy + r*ratio),
           (cx, cy + r), (cx - r*ratio, cy + r*ratio), (cx - r, cy), (cx - r*ratio, cy - r*ratio)]
    draw.polygon(pts, fill=(255, 255, 255, alpha))

sparkle(d, int(S*0.76), int(S*0.20), int(S*0.085))
sparkle(d, int(S*0.24), int(S*0.82), int(S*0.045), alpha=230)

# 5) 输出
master = img.resize((512, 512), Image.LANCZOS)
master.save(r"D:\material-zcode\StyleTransfer\assets\icon_master.png")

sizes = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
for dpi, px in sizes.items():
    out = img.resize((px, px), Image.LANCZOS)
    out.save(rf"D:\material-zcode\StyleTransfer\app\android\app\src\main\res\mipmap-{dpi}\ic_launcher.png")
print("icons written")
